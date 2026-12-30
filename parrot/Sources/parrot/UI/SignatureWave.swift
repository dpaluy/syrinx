import AppKit
import SwiftUI

/// The app icon's waveform. It appears only while Syrinx is listening.
enum SignatureWave {
    static let edge = dynamic(
        light: NSColor(srgbRed: 0.03, green: 0.40, blue: 1, alpha: 1),
        dark: NSColor(srgbRed: 0, green: 0.60, blue: 1, alpha: 1)
    )
    static let core = NSColor(srgbRed: 0, green: 0.96, blue: 1, alpha: 1)
    /// One color for the menu bar, where two would blur together.
    static let menuBar = dynamic(
        light: NSColor(srgbRed: 0.02, green: 0.42, blue: 1, alpha: 1),
        dark: NSColor(srgbRed: 0.16, green: 0.86, blue: 1, alpha: 1)
    )

    static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        }
    }

    /// The icon's shape: tall in the middle, flat at both ends.
    static func path(
        in rect: CGRect,
        level: CGFloat,
        phase: CGFloat,
        cycle: CGFloat = 0.235
    ) -> CGPath {
        let path = CGMutablePath()
        let steps = 96
        for step in 0...steps {
            let position = CGFloat(step) / CGFloat(steps) - 0.5
            let distance = abs(position)
            let edge = min(1, max(0, (distance - 0.20) / 0.16))
            let envelope = (1 - edge * edge * (3 - 2 * edge)) * (1 - 1.9 * distance)
            let height = envelope * cos(2 * .pi * position / cycle - phase)
            let point = CGPoint(
                x: rect.minX + (position + 0.5) * rect.width,
                y: rect.midY - height * level * rect.height / 2
            )
            if step == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        return path
    }
}

struct SignatureWaveView: View {
    var level: CGFloat
    var phase: CGFloat

    var body: some View {
        ZStack {
            wave(color: SignatureWave.edge, width: 5)
            wave(color: SignatureWave.core, width: 2)
        }
        .padding(3)
    }

    private func wave(color: NSColor, width: CGFloat) -> some View {
        WaveShape(level: level, phase: phase).stroke(
            Color(nsColor: color),
            style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
        )
    }
}

private struct WaveShape: Shape {
    var level: CGFloat
    var phase: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(SignatureWave.path(in: rect, level: level, phase: phase))
    }
}

/// The app icon's microphone, redrawn for the menu bar. The waveform crosses
/// it while Syrinx is recording.
enum MicrophoneGlyph {
    static func image(recording: Bool, side: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.scaleBy(x: side / 18, y: side / 18)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            drawMicrophone(in: context, recording: recording)
            if recording {
                context.setStrokeColor(SignatureWave.menuBar.cgColor)
                context.setLineWidth(1.8)
                context.addPath(wave)
                context.strokePath()
            }
            return true
        }
        image.isTemplate = !recording
        // The menu bar can be light or dark independently of the system setting.
        image.cacheMode = .never
        return image
    }

    private static let wave = SignatureWave.path(
        in: CGRect(x: 0.9, y: 3.8, width: 16.2, height: 5.4),
        level: 1,
        phase: 0,
        cycle: 0.42
    )

    private static func drawMicrophone(in context: CGContext, recording: Bool) {
        let label = NSColor.labelColor.usingColorSpace(.sRGB) ?? .black
        let ink = recording ? label.withAlphaComponent(1).cgColor : NSColor.black.cgColor
        context.saveGState()
        if recording { context.setAlpha(label.alphaComponent) }
        // One layer, so overlapping strokes do not darken a translucent color.
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.setFillColor(ink)
        context.setStrokeColor(ink)

        context.addPath(CGPath(
            roundedRect: CGRect(x: 5.75, y: 0.9, width: 6.5, height: 11.2),
            cornerWidth: 3.25,
            cornerHeight: 3.25,
            transform: nil
        ))
        context.fillPath()

        let center = CGPoint(x: 9, y: 8.75)
        let radius: CGFloat = 5.1
        context.setLineWidth(1.3)
        if recording {
            // The cradle starts lower, so it does not touch the wave.
            let angle = asin((9.9 - center.y) / radius)
            context.move(to: CGPoint(x: center.x - radius * cos(angle), y: 9.9))
            context.addArc(center: center, radius: radius, startAngle: .pi - angle, endAngle: angle, clockwise: true)
        } else {
            context.move(to: CGPoint(x: 3.9, y: 8.4))
            context.addLine(to: CGPoint(x: 3.9, y: 8.75))
            context.addArc(center: center, radius: radius, startAngle: .pi, endAngle: 0, clockwise: true)
            context.addLine(to: CGPoint(x: 14.1, y: 8.4))
        }
        context.strokePath()

        context.move(to: CGPoint(x: 9, y: 13.9))
        context.addLine(to: CGPoint(x: 9, y: 16.2))
        context.strokePath()
        context.setLineWidth(1.4)
        context.move(to: CGPoint(x: 6.1, y: 16.5))
        context.addLine(to: CGPoint(x: 11.9, y: 16.5))
        context.strokePath()

        if recording {
            context.setBlendMode(.clear)
            context.setLineWidth(3.1)
            context.addPath(wave)
            context.strokePath()
        }
        context.endTransparencyLayer()
        context.restoreGState()
    }
}
