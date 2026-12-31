import AppKit
import SwiftUI

/// Sits on the System Settings window while the user drags Syrinx into the
/// Accessibility list.
@MainActor
final class AccessibilityGuide {
    static let size = CGSize(width: 530, height: 112)
    private static let settingsBundleID = "com.apple.systempreferences"

    private var panel: NSPanel?
    private var timer: Timer?
    private var hasAttached = false
    private var onAttach: () -> Void = {}
    private var onLeave: () -> Void = {}

    var isActive: Bool { timer != nil }

    /// Waits for System Settings to come to the front, then follows its window.
    /// `onLeave` runs when the user goes back or closes System Settings.
    func start(onAttach: @escaping () -> Void, onLeave: @escaping () -> Void) {
        stop()
        self.onAttach = onAttach
        self.onLeave = onLeave
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.follow() }
        }
        // Common modes keep the panel in place while the row is dragged.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        hasAttached = false
        panel?.orderOut(nil)
        panel = nil
    }

    private func leave() {
        let onLeave = self.onLeave
        stop()
        onLeave()
    }

    private func follow() {
        let settings = NSRunningApplication
            .runningApplications(withBundleIdentifier: Self.settingsBundleID).first
        guard let settings else {
            // Closing its window quits System Settings.
            if hasAttached { leave() }
            return
        }
        guard settings.isActive,
              let window = Self.windowBounds(of: settings.processIdentifier),
              let primaryScreen = NSScreen.screens.first
        else {
            panel?.orderOut(nil)
            return
        }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let frame = Self.frame(onWindow: window, primaryScreenHeight: primaryScreen.frame.height)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
        if !hasAttached {
            hasAttached = true
            onAttach()
        }
    }

    /// The bottom right of the window, over the end of the list. Window bounds
    /// are measured down from the top of the primary screen; frames go up.
    static func frame(onWindow window: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: window.maxX - size.width - 10,
            y: primaryScreenHeight - window.maxY + 10,
            width: size.width,
            height: size.height
        )
    }

    /// Window bounds need no permission, unlike titles and contents.
    private static func windowBounds(of processID: pid_t) -> CGRect? {
        let windows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) as? [[CFString: Any]] ?? []
        return windows
            .filter {
                $0[kCGWindowOwnerPID] as? pid_t == processID && $0[kCGWindowLayer] as? Int == 0
            }
            .compactMap { window in
                (window[kCGWindowBounds] as? NSDictionary).flatMap {
                    CGRect(dictionaryRepresentation: $0)
                }
            }
            .max { $0.width * $0.height < $1.width * $1.height }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = FirstMouseHostingView(
            rootView: AccessibilityGuideView(app: Bundle.main.bundleURL) { [weak self] in
                self?.leave()
            }
        )
        return panel
    }
}

/// System Settings stays active, so every click here is a first click.
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct AccessibilityGuideView: View {
    var app: URL
    var goBack: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isRaised = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 16) {
            Button(action: goBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 28, height: 28)
                    .background(.quaternary, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to setup")
            .padding(.bottom, 7)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: "arrowshape.up.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(Color(nsColor: MajesticTokens.Color.accent))
                        .offset(y: isRaised ? -3 : 2)
                        .accessibilityHidden(true)
                    Text("Drag **Syrinx** into the list above")
                        .foregroundStyle(.secondary)
                }
                .frame(height: 30)
                .padding(.leading, 8)
                DraggableApp(app: app)
                    .frame(height: 42)
            }
        }
        .padding(.horizontal, 16)
        .frame(width: AccessibilityGuide.size.width, height: AccessibilityGuide.size.height)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: MajesticTokens.Radius.panel, style: .continuous))
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) {
                isRaised = true
            }
        }
    }
}

private struct DraggableApp: View {
    var app: URL

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                .resizable()
                .frame(width: 28, height: 28)
            Text("Syrinx")
            Spacer()
        }
        .padding(.horizontal, 8)
        .frame(maxHeight: .infinity)
        .background(.background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.separator)
        }
        .overlay { AppDragSource(app: app) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Syrinx")
        .accessibilityHint("Drag into the list, or press the list’s Add button and choose Syrinx.")
    }
}

private struct AppDragSource: NSViewRepresentable {
    var app: URL

    func makeNSView(context: Context) -> AppDragSourceView { AppDragSourceView(app: app) }
    func updateNSView(_ view: AppDragSourceView, context: Context) {}
}

/// Drags the app itself, as Finder does.
final class AppDragSourceView: NSView, NSDraggingSource {
    private let app: URL

    init(app: URL) {
        self.app = app
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        fatalError("AppDragSourceView does not support storyboards")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}

    override func mouseDragged(with event: NSEvent) {
        let item = NSDraggingItem(pasteboardWriter: app as NSURL)
        let point = convert(event.locationInWindow, from: nil)
        item.setDraggingFrame(
            NSRect(x: point.x - 24, y: point.y - 24, width: 48, height: 48),
            contents: NSWorkspace.shared.icon(forFile: app.path)
        )
        beginDraggingSession(with: [item], event: event, source: self)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        .copy
    }
}
