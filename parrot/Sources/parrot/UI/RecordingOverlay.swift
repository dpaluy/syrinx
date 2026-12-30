import AppKit
import SwiftUI

/// Borderless, click-through pill near the bottom of the active screen.
/// Driven by the daemon's hotkey + transcription lifecycle.
@MainActor
public final class RecordingOverlay {
    public enum State: Equatable {
        case hidden
        case recording
        case transcribing
    }

    private var window: NSPanel?
    private let model = OverlayModel()
    private var pendingHide: DispatchWorkItem?

    public func show(_ state: State) {
        pendingHide?.cancel()
        pendingHide = nil
        ensureWindow()
        guard let window else { return }
        model.show(state)
        positionAtBottomCenter(window)
        window.orderFrontRegardless()
    }

    public func hide() {
        pendingHide?.cancel()
        model.show(.hidden)
        // Let the fade play out before removing the window. A later show
        // cancels this work item.
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.model.state == .hidden else { return }
            self.window?.orderOut(nil)
            self.pendingHide = nil
        }
        pendingHide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
    }

    /// Feeds the microphone's RMS level to the waveform. Safe from any thread.
    public nonisolated func pushLevel(_ rms: Float) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.model.hear(rms: rms) }
        }
    }

    internal var isVisibleForTesting: Bool { window?.isVisible == true }

    internal func hideImmediatelyForTesting() {
        pendingHide?.cancel()
        pendingHide = nil
        model.show(.hidden)
        window?.orderOut(nil)
    }

    private func ensureWindow() {
        if window != nil { return }
        let host = NSHostingView(rootView: OverlayPill(model: model))
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: host.fittingSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // The pill draws its own shadow, which stays put while it fades.
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.contentView = host
        window = panel
    }

    private func positionAtBottomCenter(_ window: NSPanel) {
        guard let screen = NSScreen.main else { return }
        let frame = window.frame
        let visible = screen.visibleFrame
        let x = visible.midX - frame.width / 2
        let y = visible.minY + 32 - OverlayPill.margin
        window.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

/// Observable state for the SwiftUI pill.
@MainActor
final class OverlayModel: ObservableObject {
    /// Small enough to read as silence, tall enough to still read as a wave.
    static let quietLevel: CGFloat = 0.14

    @Published private(set) var state: RecordingOverlay.State = .hidden
    /// What the pill shows, kept while it fades out.
    @Published private(set) var content: RecordingOverlay.State = .recording
    /// Changes only when speech starts or stops, for Reduce Motion.
    @Published private(set) var isHearingSpeech = false

    private var targetLevel = quietLevel
    private var shownLevel = quietLevel
    private var lastFrame: Date?

    /// Maps RMS to wave height: -50 dB or less is silence, -20 dB is full speech.
    static func waveLevel(rms: Float) -> CGFloat {
        let decibels = 20 * log10(max(CGFloat(rms), 0.000_01))
        let loudness = min(1, max(0, (decibels + 50) / 30))
        return quietLevel + (0.95 - quietLevel) * loudness
    }

    func show(_ state: RecordingOverlay.State) {
        if state == .recording {
            targetLevel = Self.quietLevel
            shownLevel = Self.quietLevel
            lastFrame = nil
            isHearingSpeech = false
        }
        if state != .hidden { content = state }
        self.state = state
    }

    func hear(rms: Float) {
        guard state == .recording else { return }
        targetLevel = Self.waveLevel(rms: rms)
        let isHearingSpeech = targetLevel > 0.4
        if self.isHearingSpeech != isHearingSpeech {
            self.isHearingSpeech = isHearingSpeech
        }
    }

    /// Eases the wave toward the latest level, so it does not jump per buffer.
    func level(at date: Date) -> CGFloat {
        let elapsed = lastFrame.map { date.timeIntervalSince($0) } ?? 0
        lastFrame = date
        shownLevel += (targetLevel - shownLevel) * (1 - exp(-CGFloat(elapsed) / 0.08))
        return shownLevel
    }
}

struct OverlayPill: View {
    /// Room around the pill for its shadow.
    static let margin: CGFloat = 22

    @ObservedObject var model: OverlayModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content
            .frame(width: 140, height: 40)
            .background(Capsule().fill(Color(nsColor: Self.surface)))
            .overlay(Capsule().strokeBorder(
                Color.primary.opacity(colorScheme == .dark ? 0.22 : 0.14),
                lineWidth: 1
            ))
            .compositingGroup()
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.55 : 0.22), radius: 10, y: 4)
            .padding(Self.margin)
            .scaleEffect(model.state == .hidden && !reduceMotion ? 0.92 : 1)
            .opacity(model.state == .hidden ? 0 : 1)
            .animation(.easeOut(duration: 0.15), value: model.state == .hidden)
    }

    private static let surface = SignatureWave.dynamic(
        light: NSColor(white: 1, alpha: 0.96),
        dark: NSColor(white: 0.17, alpha: 0.96)
    )

    @ViewBuilder
    private var content: some View {
        if model.content == .transcribing {
            HStack(spacing: 7) {
                ProgressView().controlSize(.small)
                Text("Transcribing…").font(.system(size: 13, weight: .medium))
            }
            .accessibilityElement(children: .combine)
        } else {
            HStack(spacing: 8) {
                Image(systemName: "mic.fill")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                wave.frame(width: 88, height: 30)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Recording")
        }
    }

    @ViewBuilder
    private var wave: some View {
        if reduceMotion {
            SignatureWaveView(
                level: model.isHearingSpeech ? 0.95 : OverlayModel.quietLevel,
                phase: 0
            )
        } else {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: model.state != .recording)) { timeline in
                SignatureWaveView(
                    level: model.level(at: timeline.date),
                    phase: CGFloat(timeline.date.timeIntervalSinceReferenceDate
                        .truncatingRemainder(dividingBy: 1.2) / 1.2) * 2 * .pi
                )
            }
        }
    }
}
