import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Foundation

public enum ClipboardPasterError: LocalizedError {
    case accessibilityPermissionRequired
    case syntheticEventCreationFailed

    public var errorDescription: String? {
        switch self {
        case .accessibilityPermissionRequired:
            return "Accessibility permission is required to paste into the active app. Text was copied to your clipboard."
        case .syntheticEventCreationFailed:
            return "Could not simulate Cmd+V. Text was copied to your clipboard."
        }
    }
}

@MainActor
public final class ClipboardPaster {
    private struct PasteboardItemSnapshot {
        let representations: [(NSPasteboard.PasteboardType, Data)]
    }

    nonisolated public init() {}

    public func paste(text: String, restoreDelayMs: Int = AppConfig.defaultPasteRestoreDelayMs) async throws {
        let pasteboard = NSPasteboard.general
        let backup = captureSnapshot(from: pasteboard)

        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        let injectedChangeCount = pasteboard.changeCount

        guard PermissionsManager.currentStatus().accessibility else {
            throw ClipboardPasterError.accessibilityPermissionRequired
        }

        try simulateCommandV()

        let clampedDelayMs = max(50, min(restoreDelayMs, 2_000))
        try? await Task.sleep(nanoseconds: UInt64(clampedDelayMs) * 1_000_000)

        // Only restore if no other application modified the clipboard in the meantime.
        if pasteboard.changeCount == injectedChangeCount {
            restoreSnapshot(backup, to: pasteboard)
        }
    }

    public func copyToClipboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    private func captureSnapshot(from pasteboard: NSPasteboard) -> [PasteboardItemSnapshot] {
        guard let items = pasteboard.pasteboardItems else { return [] }
        return items.compactMap { item in
            var reps: [(NSPasteboard.PasteboardType, Data)] = []
            for type in item.types {
                if let data = item.data(forType: type) {
                    reps.append((type, data))
                }
            }
            return reps.isEmpty ? nil : PasteboardItemSnapshot(representations: reps)
        }
    }

    private func restoreSnapshot(_ snapshots: [PasteboardItemSnapshot], to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        guard !snapshots.isEmpty else { return }

        let restoredItems: [NSPasteboardItem] = snapshots.map { snapshot in
            let item = NSPasteboardItem()
            for (type, data) in snapshot.representations {
                item.setData(data, forType: type)
            }
            return item
        }
        pasteboard.writeObjects(restoredItems)
    }

    private func simulateCommandV() throws {
        guard let source = CGEventSource(stateID: .combinedSessionState) else {
            throw ClipboardPasterError.syntheticEventCreationFailed
        }

        let vKeyCode = CGKeyCode(kVK_ANSI_V)
        guard
            let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true),
            let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false)
        else {
            throw ClipboardPasterError.syntheticEventCreationFailed
        }

        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand

        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }
}
