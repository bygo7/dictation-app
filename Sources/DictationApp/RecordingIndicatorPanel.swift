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
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 42),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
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
        let width = max(140, min(500, ceil(fittingSize.width)))
        let height = max(36, ceil(fittingSize.height))

        let targetScreen = screenContainingMouse() ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen = targetScreen else { return }

        let visible = screen.visibleFrame
        let x = visible.midX - (width / 2)
        let y = visible.minY + 36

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

    var body: some View {
        HStack(spacing: 10) {
            switch coordinator.state {
            case .idle:
                EmptyView()

            case .recording(let handsFree):
                if handsFree {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.red)
                } else {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 9, height: 9)
                }
                AudioBarsView(level: coordinator.audioLevel)
                Text(handsFree ? "Hands-Free · tap to finish" : "Listening")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)

                if handsFree {
                    Button {
                        coordinator.stopHandsFreeRecording()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 9))
                            Text("Stop")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.red.opacity(0.9), in: Capsule())
                        .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .help("Stop and paste (or tap hotkey)")

                    Button {
                        coordinator.cancelRecording()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(5)
                            .background(Color.primary.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Cancel without pasting (Esc)")
                }

            case .processing(let stage):
                ProgressView()
                    .controlSize(.small)
                Text(stage)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)

            case .error(let message):
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.system(size: 13))
                Text(message)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
        )
        .fixedSize(horizontal: true, vertical: true)
    }
}

private struct AudioBarsView: View {
    let level: Float
    private let multipliers: [CGFloat] = [0.45, 0.8, 1.0, 0.75, 0.5]

    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(0..<multipliers.count, id: \.self) { idx in
                let scaled = max(0.18, min(1.0, CGFloat(level) * multipliers[idx] + 0.15))
                Capsule()
                    .fill(Color.red.opacity(0.9))
                    .frame(width: 3, height: 4 + (14 * scaled))
                    .animation(.easeOut(duration: 0.08), value: level)
            }
        }
        .frame(height: 18)
    }
}
