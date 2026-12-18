import AppKit
import Combine
import DictationCore
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let coordinator = DictationCoordinator()
    private var statusItem: NSStatusItem!
    private var statusMenu: NSMenu!
    private var indicatorController: FloatingIndicatorController!
    private var settingsController: SettingsWindowController!
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        indicatorController = FloatingIndicatorController(coordinator: coordinator)
        settingsController = SettingsWindowController(coordinator: coordinator)

        setupStatusItem()
        bindCoordinator()

        coordinator.start()

        if !coordinator.permissions.allGranted {
            settingsController.show(tab: .permissions)
        } else if coordinator.effectiveAPIKey == nil {
            settingsController.show(tab: .general)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator.stop()
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusMenu = NSMenu()
        statusMenu.delegate = self
        statusItem.menu = statusMenu
        updateStatusIcon(for: coordinator.state)
    }

    private func bindCoordinator() {
        coordinator.$state
            .receive(on: RunLoop.main)
            .sink { [weak self] state in
                self?.updateStatusIcon(for: state)
                self?.indicatorController.update(for: state)
            }
            .store(in: &cancellables)
    }

    private func updateStatusIcon(for state: DictationState) {
        guard let button = statusItem.button else { return }

        let symbolName: String
        let description: String
        var symbolColor: NSColor? = nil

        switch state {
        case .idle:
            symbolName = "mic"
            description = "Dictation Ready"
        case .recording:
            symbolName = "mic.fill"
            description = "Recording"
            symbolColor = .systemRed
        case .processing:
            symbolName = "ellipsis.circle"
            description = "Processing"
        case .error:
            symbolName = "exclamationmark.triangle"
            description = "Dictation Error"
            symbolColor = .systemOrange
        }

        if let baseImage = NSImage(systemSymbolName: symbolName, accessibilityDescription: description) {
            if let symbolColor {
                let config = NSImage.SymbolConfiguration(paletteColors: [symbolColor])
                let tinted = baseImage.withSymbolConfiguration(config) ?? baseImage
                tinted.isTemplate = false
                button.image = tinted
            } else {
                baseImage.isTemplate = true
                button.image = baseImage
            }
        }
        button.toolTip = description
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        coordinator.refreshPermissionsAndListener()
        menu.removeAllItems()

        let statusTitle: String
        switch coordinator.state {
        case .idle:
            if !coordinator.permissions.allGranted {
                statusTitle = "Permissions Needed (\(coordinator.permissions.missingSummary.joined(separator: ", ")))"
            } else if coordinator.effectiveAPIKey == nil {
                statusTitle = "API Key Needed — Open Settings"
            } else {
                statusTitle = "Ready — Hold \(coordinator.config.hotkey.shortName)"
            }
        case .recording:
            statusTitle = "Recording…"
        case .processing(let stage):
            statusTitle = stage
        case .error(let message):
            statusTitle = "Error: \(message)"
        }

        let statusLine = NSMenuItem(title: statusTitle, action: nil, keyEquivalent: "")
        statusLine.isEnabled = false
        menu.addItem(statusLine)

        if let lastError = coordinator.lastError, case .idle = coordinator.state {
            let errorItem = NSMenuItem(title: "Last Error: \(truncate(lastError, maxLength: 48))", action: nil, keyEquivalent: "")
            errorItem.isEnabled = false
            menu.addItem(errorItem)
        }

        if !coordinator.lastTranscript.isEmpty {
            menu.addItem(.separator())
            let copyItem = NSMenuItem(
                title: "Copy Last: \"\(truncate(coordinator.lastTranscript, maxLength: 36))\"",
                action: #selector(copyLastTranscript),
                keyEquivalent: ""
            )
            copyItem.target = self
            menu.addItem(copyItem)
        }

        menu.addItem(.separator())

        let cleanupItem = NSMenuItem(
            title: "LLM Cleanup (\(coordinator.config.cleanupModel))",
            action: #selector(toggleCleanup),
            keyEquivalent: ""
        )
        cleanupItem.target = self
        cleanupItem.state = coordinator.config.enableLLMCleanup ? .on : .off
        menu.addItem(cleanupItem)

        let permissionsTitle = coordinator.permissions.allGranted
            ? "Permissions (All Granted)"
            : "Permissions (Action Needed)…"
        let permissionsItem = NSMenuItem(
            title: permissionsTitle,
            action: #selector(openPermissions),
            keyEquivalent: ""
        )
        permissionsItem.target = self
        menu.addItem(permissionsItem)

        let settingsItem = NSMenuItem(
            title: "Settings…",
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit Dictation App",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func copyLastTranscript() {
        coordinator.copyLastTranscript()
    }

    @objc private func toggleCleanup() {
        coordinator.toggleLLMCleanup()
    }

    @objc private func openPermissions() {
        settingsController.show(tab: .permissions)
    }

    @objc private func openSettings() {
        settingsController.show(tab: .general)
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    private func truncate(_ text: String, maxLength: Int) -> String {
        let singleLine = text.replacingOccurrences(of: "\n", with: " ")
        guard singleLine.count > maxLength else { return singleLine }
        return String(singleLine.prefix(maxLength - 1)) + "…"
    }
}
