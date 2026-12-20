import AppKit
import DictationCore
import SwiftUI

// MARK: - Brand Palette

enum BrandPalette {
    // Wren brand (app icon, brand mark, menu bar)
    static let ink = Color(red: 30 / 255, green: 26 / 255, blue: 23 / 255)          // #1E1A17
    static let wrenOrange = Color(red: 255 / 255, green: 122 / 255, blue: 69 / 255) // #FF7A45

    static let obsidian = Color(red: 11 / 255, green: 13 / 255, blue: 20 / 255)
    static let obsidianSurface = Color(red: 13 / 255, green: 15 / 255, blue: 23 / 255)
    static let obsidianElevated = Color(red: 22 / 255, green: 27 / 255, blue: 46 / 255)

    static let indigo = Color(red: 99 / 255, green: 102 / 255, blue: 241 / 255)   // #6366F1
    static let violet = Color(red: 139 / 255, green: 92 / 255, blue: 246 / 255)  // #8B5CF6
    static let cyan = Color(red: 34 / 255, green: 211 / 255, blue: 238 / 255)    // #22D3EE
    static let coral = Color(red: 244 / 255, green: 63 / 255, blue: 94 / 255)    // #F43F5E
    static let amber = Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255)   // #F59E0B
    static let emerald = Color(red: 16 / 255, green: 185 / 255, blue: 129 / 255) // #10B981

    static let flowGradient = LinearGradient(
        colors: [indigo, violet, cyan],
        startPoint: .leading,
        endPoint: .trailing
    )

    static let handsFreeGradient = LinearGradient(
        colors: [amber, coral],
        startPoint: .leading,
        endPoint: .trailing
    )

    static let processingGradient = LinearGradient(
        colors: [indigo, violet, Color(red: 192 / 255, green: 132 / 255, blue: 252 / 255)],
        startPoint: .leading,
        endPoint: .trailing
    )
}

// MARK: - PromptPreset UI Presentation

extension PromptPreset {
    var compactBadge: String {
        switch self {
        case .clean:
            return "Clean"
        case .message:
            return "Chat"
        case .email:
            return "Mail"
        case .coding:
            return "Code"
        }
    }

    var iconName: String {
        switch self {
        case .clean:
            return "sparkles"
        case .message:
            return "bubble.left.fill"
        case .email:
            return "envelope.fill"
        case .coding:
            return "chevron.left.forwardslash.chevron.right"
        }
    }

    var accentColor: Color {
        switch self {
        case .clean:
            return BrandPalette.indigo
        case .message:
            return BrandPalette.emerald
        case .email:
            return BrandPalette.amber
        case .coding:
            return BrandPalette.cyan
        }
    }

    var exampleBefore: String {
        switch self {
        case .clean:
            return "um let's ship it tomorrow no actually Friday"
        case .message:
            return "um yeah that works for me i'll be there at like five"
        case .email:
            return "hi sam um can we move the deadline to friday thanks"
        case .coding:
            return "run swift build dash c release on main"
        }
    }

    var exampleAfter: String {
        switch self {
        case .clean:
            return "Let's ship it Friday."
        case .message:
            return "Yeah that works for me, I'll be there around 5"
        case .email:
            return "Hi Sam, can we move the deadline to Friday? Thanks."
        case .coding:
            return "Run `swift build -c release` on `main`."
        }
    }
}

// MARK: - Wren "W" Geometry

/// The Wren mark: one rounded stroke that draws a W and reads as a sound wave.
enum WrenMark {
    /// Icon points in a 96-unit square, origin top-left, y down.
    static let iconPoints: [CGPoint] = [
        CGPoint(x: 20, y: 34), CGPoint(x: 33, y: 64), CGPoint(x: 48, y: 42),
        CGPoint(x: 63, y: 64), CGPoint(x: 76, y: 34)
    ]
    /// Menu bar glyph points in a 100-unit square, origin top-left, y down. Wider, so it reads at 18 pt.
    static let glyphPoints: [CGPoint] = [
        CGPoint(x: 14, y: 30), CGPoint(x: 32, y: 72), CGPoint(x: 50, y: 46),
        CGPoint(x: 68, y: 72), CGPoint(x: 86, y: 30)
    ]
}

struct WrenWShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for (i, p) in WrenMark.iconPoints.enumerated() {
            let point = CGPoint(x: rect.minX + p.x / 96 * rect.width, y: rect.minY + p.y / 96 * rect.height)
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}

// MARK: - SwiftUI Brand Mark (Onboarding & Settings Hero)

struct WrenBrandMark: View {
    var size: CGFloat = 48

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
                .fill(BrandPalette.ink)
                // A faint edge keeps the tile visible on dark backgrounds; it disappears on light ones.
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: max(1, size * 0.012))
                )
            WrenWShape()
                .stroke(
                    BrandPalette.wrenOrange,
                    // A thicker stroke at small sizes keeps the W legible.
                    style: StrokeStyle(lineWidth: size * (size < 40 ? 0.125 : 0.104), lineCap: .round, lineJoin: .round)
                )
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Custom Menu Bar Vector Icon Renderer (18x18 pt)

enum MenuBarIconRenderer {
    static func image(for state: DictationState) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let isTemplate: Bool
        switch state {
        case .idle:
            isTemplate = true
        case .recording, .processing, .error:
            isTemplate = false
        }

        let image = NSImage(size: size, flipped: false) { rect in
            drawMark(in: rect, state: state)
            return true
        }
        image.isTemplate = isTemplate
        return image
    }

    private static func drawMark(in rect: NSRect, state: DictationState) {
        let orange = NSColor(srgbRed: 255 / 255, green: 122 / 255, blue: 69 / 255, alpha: 1)
        let amber = NSColor(srgbRed: 245 / 255, green: 158 / 255, blue: 11 / 255, alpha: 1)
        let coral = NSColor(srgbRed: 244 / 255, green: 63 / 255, blue: 94 / 255, alpha: 1)

        let strokeColor: NSColor
        let badgeColor: NSColor?
        switch state {
        case .idle:
            strokeColor = .black
            badgeColor = nil
        case .recording(let handsFree):
            strokeColor = handsFree ? amber : orange
            badgeColor = coral
        case .processing:
            strokeColor = orange.withAlphaComponent(0.55)
            badgeColor = nil
        case .error:
            strokeColor = amber
            badgeColor = coral
        }

        // The W, mapped from its 100-unit square (y down) to this 18 pt rect (y up).
        let scale = rect.width / 100
        let path = NSBezierPath()
        for (i, p) in WrenMark.glyphPoints.enumerated() {
            let point = NSPoint(x: rect.minX + p.x * scale, y: rect.maxY - p.y * scale)
            if i == 0 { path.move(to: point) } else { path.line(to: point) }
        }
        path.lineWidth = 2.5
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        strokeColor.setStroke()
        path.stroke()

        // Status dot above the W's middle peak while recording or after an error.
        if let badgeColor {
            let dot = NSBezierPath(ovalIn: NSRect(x: rect.midX - 1.7, y: 13.2, width: 3.4, height: 3.4))
            badgeColor.setFill()
            dot.fill()
        }
    }
}
