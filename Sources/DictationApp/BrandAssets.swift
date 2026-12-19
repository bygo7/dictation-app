import AppKit
import DictationCore
import SwiftUI

// MARK: - Brand Palette

enum BrandPalette {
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
        case .bilingualEnKr:
            return "EN·KR"
        case .coding:
            return "Code"
        }
    }

    var iconName: String {
        switch self {
        case .clean:
            return "sparkles"
        case .bilingualEnKr:
            return "globe"
        case .coding:
            return "chevron.left.forwardslash.chevron.right"
        }
    }

    var accentColor: Color {
        switch self {
        case .clean:
            return BrandPalette.indigo
        case .bilingualEnKr:
            return BrandPalette.violet
        case .coding:
            return BrandPalette.cyan
        }
    }

    var exampleBefore: String {
        switch self {
        case .clean:
            return "um let's ship it tomorrow no actually Friday"
        case .bilingualEnKr:
            return "그거 피알 머지하고 디플로이 해줘"
        case .coding:
            return "run swift build dash c release on main"
        }
    }

    var exampleAfter: String {
        switch self {
        case .clean:
            return "Let's ship it Friday."
        case .bilingualEnKr:
            return "그거 PR merge하고 deploy 해줘."
        case .coding:
            return "Run `swift build -c release` on `main`."
        }
    }
}

// MARK: - SwiftUI Brand Mark (Onboarding & Settings Hero)

struct CapsFlowBrandMark: View {
    var size: CGFloat = 48

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(
                    RadialGradient(
                        colors: [BrandPalette.obsidianElevated, BrandPalette.obsidian],
                        center: UnitPoint(x: 0.34, y: 0.28),
                        startRadius: size * 0.05,
                        endRadius: size * 0.85
                    )
                )
                .overlay(
                    RadialGradient(
                        colors: [BrandPalette.indigo.opacity(0.32), BrandPalette.cyan.opacity(0.10), .clear],
                        center: UnitPoint(x: 0.75, y: 0.5),
                        startRadius: 1,
                        endRadius: size * 0.55
                    )
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.28), BrandPalette.violet.opacity(0.22), Color.white.opacity(0.06)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: max(1, size * 0.025)
                        )
                )

            HStack(spacing: size * 0.075) {
                // Tactile keycap
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.11, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 46 / 255, green: 54 / 255, blue: 82 / 255), Color(red: 22 / 255, green: 26 / 255, blue: 42 / 255)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: size * 0.11, style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [Color.white.opacity(0.32), BrandPalette.indigo.opacity(0.85)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: max(0.9, size * 0.022)
                                )
                        )

                    Image(systemName: "capslock.fill")
                        .font(.system(size: size * 0.21, weight: .bold))
                        .foregroundStyle(.white.opacity(0.95))
                }
                .frame(width: size * 0.44, height: size * 0.44)
                .shadow(color: .black.opacity(0.45), radius: size * 0.06, y: size * 0.03)

                // 3 Glowing Wave Bars
                HStack(spacing: size * 0.045) {
                    Capsule()
                        .fill(BrandPalette.indigo)
                        .frame(width: size * 0.068, height: size * 0.28)
                        .shadow(color: BrandPalette.indigo.opacity(0.65), radius: size * 0.06)
                    Capsule()
                        .fill(BrandPalette.violet)
                        .frame(width: size * 0.068, height: size * 0.46)
                        .shadow(color: BrandPalette.violet.opacity(0.7), radius: size * 0.06)
                    Capsule()
                        .fill(BrandPalette.cyan)
                        .frame(width: size * 0.068, height: size * 0.32)
                        .shadow(color: BrandPalette.cyan.opacity(0.7), radius: size * 0.06)
                }
            }
        }
        .frame(width: size, height: size)
        .shadow(color: BrandPalette.indigo.opacity(0.28), radius: size * 0.18, y: size * 0.06)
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
        let primaryColor: NSColor
        let barColors: [NSColor]
        let badgeColor: NSColor?

        switch state {
        case .idle:
            primaryColor = .black
            barColors = [.black, .black, .black]
            badgeColor = nil
        case .recording(let handsFree):
            primaryColor = .labelColor
            if handsFree {
                barColors = [
                    NSColor(srgbRed: 245 / 255, green: 158 / 255, blue: 11 / 255, alpha: 1),
                    NSColor(srgbRed: 244 / 255, green: 63 / 255, blue: 94 / 255, alpha: 1),
                    NSColor(srgbRed: 251 / 255, green: 113 / 255, blue: 133 / 255, alpha: 1)
                ]
                badgeColor = NSColor(srgbRed: 245 / 255, green: 158 / 255, blue: 11 / 255, alpha: 1)
            } else {
                barColors = [
                    NSColor(srgbRed: 99 / 255, green: 102 / 255, blue: 241 / 255, alpha: 1),
                    NSColor(srgbRed: 139 / 255, green: 92 / 255, blue: 246 / 255, alpha: 1),
                    NSColor(srgbRed: 34 / 255, green: 211 / 255, blue: 238 / 255, alpha: 1)
                ]
                badgeColor = NSColor(srgbRed: 244 / 255, green: 63 / 255, blue: 94 / 255, alpha: 1)
            }
        case .processing:
            primaryColor = .labelColor
            barColors = [
                NSColor(srgbRed: 99 / 255, green: 102 / 255, blue: 241 / 255, alpha: 1),
                NSColor(srgbRed: 139 / 255, green: 92 / 255, blue: 246 / 255, alpha: 1),
                NSColor(srgbRed: 192 / 255, green: 132 / 255, blue: 252 / 255, alpha: 1)
            ]
            badgeColor = nil
        case .error:
            primaryColor = NSColor(srgbRed: 245 / 255, green: 158 / 255, blue: 11 / 255, alpha: 1)
            barColors = [primaryColor, primaryColor, primaryColor]
            badgeColor = NSColor(srgbRed: 244 / 255, green: 63 / 255, blue: 94 / 255, alpha: 1)
        }

        // Left: Crisp keycap frame (9.5 x 10.5 pt)
        let keycapRect = NSRect(x: 1.0, y: 3.75, width: 9.2, height: 10.5)
        let keycapPath = NSBezierPath(roundedRect: keycapRect, xRadius: 2.4, yRadius: 2.4)
        keycapPath.lineWidth = 1.35
        primaryColor.setStroke()
        keycapPath.stroke()

        // Inner Caps Lock arrow (⇪)
        let cx = keycapRect.midX
        let arrow = NSBezierPath()
        arrow.move(to: NSPoint(x: cx, y: keycapRect.maxY - 2.1))
        arrow.line(to: NSPoint(x: cx + 2.7, y: keycapRect.midY + 0.1))
        arrow.line(to: NSPoint(x: cx + 1.25, y: keycapRect.midY + 0.1))
        arrow.line(to: NSPoint(x: cx + 1.25, y: keycapRect.minY + 3.7))
        arrow.line(to: NSPoint(x: cx - 1.25, y: keycapRect.minY + 3.7))
        arrow.line(to: NSPoint(x: cx - 1.25, y: keycapRect.midY + 0.1))
        arrow.line(to: NSPoint(x: cx - 2.7, y: keycapRect.midY + 0.1))
        arrow.close()
        primaryColor.setFill()
        arrow.fill()

        // Base bar of ⇪
        let baseBar = NSBezierPath(
            roundedRect: NSRect(x: cx - 1.5, y: keycapRect.minY + 1.9, width: 3.0, height: 1.05),
            xRadius: 0.45,
            yRadius: 0.45
        )
        baseBar.fill()

        // Right: 3 Audio Wave Bars
        let barHeights: [CGFloat] = [5.4, 9.6, 6.4]
        let barWidth: CGFloat = 1.6
        let startX: CGFloat = 11.7
        let gap: CGFloat = 0.95

        for idx in 0..<3 {
            let bh = barHeights[idx]
            let bx = startX + CGFloat(idx) * (barWidth + gap)
            let by = rect.midY - (bh / 2.0)
            let barPath = NSBezierPath(
                roundedRect: NSRect(x: bx, y: by, width: barWidth, height: bh),
                xRadius: barWidth / 2.0,
                yRadius: barWidth / 2.0
            )
            barColors[idx].setFill()
            barPath.fill()
        }

        // Optional status dot badge in upper-right corner during active/error states
        if let badgeColor {
            let dotRect = NSRect(x: 13.6, y: 13.0, width: 3.6, height: 3.6)
            let dot = NSBezierPath(ovalIn: dotRect)
            badgeColor.setFill()
            dot.fill()
        }
    }
}
