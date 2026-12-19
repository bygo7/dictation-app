import AppKit
import DictationCore
import SwiftUI

private final class NonActivatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class FloatingIndicatorController {
    private let panel: NonActivatingPanel
    private let hostingView: NSHostingView<RecordingPillView>

    init(coordinator: DictationCoordinator) {
        let rootView = RecordingPillView(coordinator: coordinator)
        let hostingView = NSHostingView(rootView: rootView)
        self.hostingView = hostingView

        let panel = NonActivatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: 280, height: 56),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false // SwiftUI pill draws its own tinted glow & shadow
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.contentView = hostingView
        self.panel = panel
    }

    func update(for state: DictationState) {
        switch state {
        case .idle:
            panel.ignoresMouseEvents = true
            panel.orderOut(nil)
        case .recording(let handsFree):
            panel.ignoresMouseEvents = !handsFree
            repositionAndShow()
        case .processing, .error:
            panel.ignoresMouseEvents = true
            repositionAndShow()
        }
    }

    private func repositionAndShow() {
        hostingView.layoutSubtreeIfNeeded()
        let fittingSize = hostingView.fittingSize
        let width = max(180, min(580, ceil(fittingSize.width)))
        let height = max(52, ceil(fittingSize.height))

        let targetScreen = screenContainingMouse() ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen = targetScreen else { return }

        let visible = screen.visibleFrame
        let x = visible.midX - (width / 2)
        let y = visible.minY + 28

        panel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
        panel.orderFrontRegardless()
    }

    private func screenContainingMouse() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouseLocation, $0.frame, false) }
    }
}

struct RecordingPillView: View {
    @ObservedObject var coordinator: DictationCoordinator
    @State private var recordingStartDate: Date?
    @State private var pulsePhase: Bool = false

    var body: some View {
        Group {
            if coordinator.state != .idle {
                pillContent
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: coordinator.state)
        .onChange(of: coordinator.state) { oldState, newState in
            if newState.isRecording {
                if !oldState.isRecording || recordingStartDate == nil {
                    recordingStartDate = Date()
                }
            } else {
                recordingStartDate = nil
            }
            if case .processing = newState {
                withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                    pulsePhase = true
                }
            } else {
                pulsePhase = false
            }
        }
    }

    private var pillContent: some View {
        HStack(spacing: 11) {
            switch coordinator.state {
            case .idle:
                EmptyView()

            case .recording(let handsFree):
                // Status indicator dot / lock
                if handsFree {
                    HStack(spacing: 4) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(BrandPalette.amber)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(BrandPalette.amber.opacity(0.16), in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(BrandPalette.amber.opacity(0.35), lineWidth: 0.75)
                    )
                } else {
                    ZStack {
                        Circle()
                            .fill(BrandPalette.cyan.opacity(0.28))
                            .frame(width: 14, height: 14)
                        Circle()
                            .fill(BrandPalette.flowGradient)
                            .frame(width: 7, height: 7)
                    }
                }

                // 9-bar symmetric fluid gradient waveform
                FluidWaveformView(level: coordinator.audioLevel, handsFree: handsFree)

                // Live elapsed duration counter (0:04)
                ElapsedTimerBadge(startDate: recordingStartDate)

                // Compact mode badge (Clean, EN·KR, Code)
                ModePillBadge(preset: coordinator.config.promptPreset)

                // Hands-Free interactive controls
                if handsFree {
                    Divider()
                        .frame(height: 16)
                        .overlay(Color.white.opacity(0.14))

                    HUDStopButton {
                        coordinator.stopHandsFreeRecording()
                    }

                    HUDCancelButton {
                        coordinator.cancelRecording()
                    }
                }

            case .processing(let stage):
                ProcessingOrbView(pulse: pulsePhase)

                Text(stage == "Cleaning up…" ? "Polishing…" : stage)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.94))

                ModePillBadge(preset: coordinator.config.promptPreset)

            case .error(let message):
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(BrandPalette.amber)
                    .font(.system(size: 12.5, weight: .semibold))

                Text(message)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background {
            ZStack {
                Capsule().fill(.ultraThinMaterial)
                Capsule().fill(BrandPalette.obsidianSurface.opacity(0.88))
            }
        }
        .overlay {
            Capsule()
                .strokeBorder(rimGradient, lineWidth: 1.25)
                .opacity(rimOpacity)
        }
        .shadow(color: glowColor.opacity(0.34), radius: 12, y: 4)
        .shadow(color: .black.opacity(0.45), radius: 10, y: 6)
        .fixedSize(horizontal: true, vertical: true)
    }

    private var rimGradient: LinearGradient {
        switch coordinator.state {
        case .recording(let handsFree):
            return handsFree ? BrandPalette.handsFreeGradient : BrandPalette.flowGradient
        case .processing:
            return BrandPalette.processingGradient
        case .error:
            return LinearGradient(colors: [BrandPalette.amber, BrandPalette.coral], startPoint: .leading, endPoint: .trailing)
        case .idle:
            return BrandPalette.flowGradient
        }
    }

    private var rimOpacity: Double {
        if case .processing = coordinator.state {
            return pulsePhase ? 0.95 : 0.45
        }
        return 0.85
    }

    private var glowColor: Color {
        switch coordinator.state {
        case .recording(let handsFree):
            return handsFree ? BrandPalette.coral : BrandPalette.indigo
        case .processing:
            return BrandPalette.violet
        case .error:
            return BrandPalette.amber
        case .idle:
            return .clear
        }
    }
}

// MARK: - 9-Bar Symmetric Fluid Gradient Waveform

private struct FluidWaveformView: View {
    let level: Float
    let handsFree: Bool

    private let multipliers: [CGFloat] = [0.30, 0.52, 0.78, 0.96, 1.0, 0.96, 0.78, 0.52, 0.30]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.06)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2.5) {
                ForEach(0..<multipliers.count, id: \.self) { idx in
                    let waveRipple = CGFloat(sin(t * 7.5 + Double(idx) * 0.75)) * 0.10
                    let base = CGFloat(level) * multipliers[idx]
                    let normalized = max(0.16, min(1.0, base + 0.14 + waveRipple * (0.35 + CGFloat(level))))
                    let barHeight = 4.0 + (15.0 * normalized)

                    Capsule()
                        .fill(barColor(for: idx))
                        .frame(width: 2.6, height: barHeight)
                        .animation(.spring(response: 0.14, dampingFraction: 0.75), value: level)
                }
            }
        }
        .frame(height: 20)
    }

    private func barColor(for index: Int) -> Color {
        if handsFree {
            let t = Double(index) / Double(multipliers.count - 1)
            return t < 0.5 ? BrandPalette.amber : BrandPalette.coral
        }
        switch index {
        case 0, 1, 2:
            return BrandPalette.indigo
        case 3, 4, 5:
            return BrandPalette.violet
        default:
            return BrandPalette.cyan
        }
    }
}

// MARK: - Elapsed Duration Counter

private struct ElapsedTimerBadge: View {
    let startDate: Date?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { timeline in
            let elapsed = max(0, Int(timeline.date.timeIntervalSince(startDate ?? timeline.date)))
            let minutes = elapsed / 60
            let seconds = elapsed % 60
            Text(String(format: "%d:%02d", minutes, seconds))
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.68))
        }
    }
}

// MARK: - Compact Mode Badge

private struct ModePillBadge: View {
    let preset: PromptPreset

    var body: some View {
        Text(preset.compactBadge)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .foregroundStyle(preset.accentColor)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(preset.accentColor.opacity(0.16), in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(preset.accentColor.opacity(0.32), lineWidth: 0.75)
            )
    }
}

// MARK: - Processing Shimmer Orb

private struct ProcessingOrbView: View {
    let pulse: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(BrandPalette.violet.opacity(pulse ? 0.42 : 0.16))
                .frame(width: 18, height: 18)
                .scaleEffect(pulse ? 1.15 : 0.85)
            Image(systemName: "sparkles")
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(BrandPalette.processingGradient)
        }
    }
}

// MARK: - Hands-Free Action Buttons with Hover States

private struct HUDStopButton: View {
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "stop.fill")
                    .font(.system(size: 8.5, weight: .bold))
                Text("Stop")
                    .font(.system(size: 11, weight: .semibold))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(
                BrandPalette.handsFreeGradient.opacity(isHovering ? 1.0 : 0.88),
                in: Capsule()
            )
            .foregroundStyle(.white)
            .scaleEffect(isHovering ? 1.04 : 1.0)
            .animation(.spring(response: 0.2, dampingFraction: 0.75), value: isHovering)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help("Stop and paste (or tap hotkey)")
    }
}

private struct HUDCancelButton: View {
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                Text("Esc")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
            }
            .foregroundStyle(.white.opacity(isHovering ? 0.95 : 0.65))
            .padding(.horizontal, 7)
            .padding(.vertical, 4.5)
            .background(
                Color.white.opacity(isHovering ? 0.18 : 0.09),
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .strokeBorder(Color.white.opacity(isHovering ? 0.26 : 0.12), lineWidth: 0.75)
            )
            .animation(.easeOut(duration: 0.15), value: isHovering)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help("Cancel without pasting (Esc)")
    }
}
