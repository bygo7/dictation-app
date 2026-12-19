import AppKit
import SwiftUI

// MARK: - Card Surface

struct CardSurface: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = 12
    var highlight: Color? = nil

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.045) : Color.white.opacity(0.85))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        highlight ?? (colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.08)),
                        lineWidth: highlight == nil ? 1 : 1.5
                    )
            )
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.25 : 0.06), radius: 6, y: 2)
    }
}

extension View {
    func cardSurface(cornerRadius: CGFloat = 12, highlight: Color? = nil) -> some View {
        modifier(CardSurface(cornerRadius: cornerRadius, highlight: highlight))
    }
}

// MARK: - Section Card

struct SectionCard<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }
}

// MARK: - Keycap

struct KeycapView: View {
    let label: String
    var accent: Color = BrandPalette.indigo
    var pressed: Bool = false
    var width: CGFloat = 54
    var height: CGFloat = 46

    var body: some View {
        Text(label)
            .font(.system(size: 18, weight: .bold, design: .rounded))
            .foregroundStyle(.white.opacity(0.95))
            .frame(width: width, height: height)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 52 / 255, green: 60 / 255, blue: 90 / 255), Color(red: 24 / 255, green: 28 / 255, blue: 46 / 255)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.35), accent.opacity(0.9)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.2
                    )
            )
            .shadow(color: accent.opacity(pressed ? 0.6 : 0.25), radius: pressed ? 10 : 5, y: pressed ? 0 : 3)
            .offset(y: pressed ? 2 : 0)
    }
}

// MARK: - Status Pill

struct StatusPill: View {
    let text: String
    let systemImage: String
    let color: Color

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.12), in: Capsule())
    }
}

// MARK: - Permission Card (shared by Settings & Onboarding)

struct PermissionCard: View {
    let title: String
    let systemImage: String
    let detail: String
    let isGranted: Bool
    let onRequest: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill((isGranted ? BrandPalette.emerald : BrandPalette.amber).opacity(0.15))
                Image(systemName: isGranted ? "checkmark" : systemImage)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isGranted ? BrandPalette.emerald : BrandPalette.amber)
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            if isGranted {
                StatusPill(text: "Granted", systemImage: "checkmark.circle.fill", color: BrandPalette.emerald)
                    .transition(.scale.combined(with: .opacity))
            } else {
                Button("Request", action: onRequest).controlSize(.small)
                Button("Open Settings", action: onOpenSettings).controlSize(.small)
            }
        }
        .padding(12)
        .cardSurface(cornerRadius: 12, highlight: isGranted ? BrandPalette.emerald.opacity(0.35) : nil)
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: isGranted)
    }
}
