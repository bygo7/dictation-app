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
    private var onboardingController: OnboardingWindowController!
    private var voiceNudge: VoiceNudgeScheduler!
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        installEditMenu()
        NSApp.setActivationPolicy(.accessory)

        indicatorController = FloatingIndicatorController(coordinator: coordinator)
        settingsController = SettingsWindowController(coordinator: coordinator)
        onboardingController = OnboardingWindowController(coordinator: coordinator)
        voiceNudge = VoiceNudgeScheduler(coordinator: coordinator)
        onboardingController.onFinished = { [weak self] in self?.settingsController.show(tab: .home) }

        setupStatusItem()
        bindCoordinator()

        coordinator.start()
        voiceNudge.start()

        // First launch shows the full setup. After that, only reopen it when something is missing.
        if !coordinator.config.hasCompletedOnboarding
            || coordinator.effectiveAPIKey == nil
            || !coordinator.permissions.allGranted {
            onboardingController.show()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        voiceNudge.stop()
        coordinator.stop()
    }

    /// A menu-bar app has no main menu, and text fields in its own windows only handle
    /// Cmd+V, Cmd+C, Cmd+X, Cmd+A and Cmd+Z through Edit menu shortcuts. Without this menu,
    /// Wren's own paste (and the user's) does nothing in the setup wizard and Settings.
    /// The menu never shows, because the app has no menu bar of its own.
    private func installEditMenu() {
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Wren", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit

        NSApp.mainMenu = mainMenu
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

        let description: String
        switch state {
        case .idle:
            description = "Wren — Ready"
        case .recording(let handsFree):
            description = handsFree ? "Wren — Hands-Free Recording" : "Wren — Listening"
        case .processing(let stage):
            description = "Wren — \(stage)"
        case .error:
            description = "Wren — Error"
        }

        let icon = MenuBarIconRenderer.image(for: state)
        icon.accessibilityDescription = description
        button.image = icon
        button.toolTip = description
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        coordinator.refreshPermissionsAndListener()
        menu.removeAllItems()

        // Status Header
        let statusTitle: String
        let statusSymbol: String
        switch coordinator.state {
        case .idle:
            if !coordinator.permissions.allGranted {
                statusTitle = "Permissions Needed (\(coordinator.permissions.missingSummary.joined(separator: ", ")))"
                statusSymbol = "exclamationmark.shield"
            } else if coordinator.effectiveAPIKey == nil {
                statusTitle = "API Key Needed — Open Setup Wizard"
                statusSymbol = "key"
            } else {
                let gestureHint = coordinator.config.enableDoubleTapHandsFree
                    ? "Hold or 2× Tap \(coordinator.config.hotkey.shortName)"
                    : "Hold \(coordinator.config.hotkey.shortName)"
                statusTitle = "Ready · \(gestureHint)"
                statusSymbol = "waveform"
            }
        case .recording(let handsFree):
            statusTitle = handsFree ? "Hands-Free Recording…" : "Listening…"
            statusSymbol = handsFree ? "lock.fill" : "waveform.circle.fill"
        case .processing(let stage):
            statusTitle = stage
            statusSymbol = "sparkles"
        case .error(let message):
            statusTitle = "Error: \(truncate(message, maxLength: 42))"
            statusSymbol = "exclamationmark.triangle"
        }

        let statusItemRow = NSMenuItem(title: statusTitle, action: nil, keyEquivalent: "")
        statusItemRow.isEnabled = false
        statusItemRow.image = NSImage(systemSymbolName: statusSymbol, accessibilityDescription: nil)
        menu.addItem(statusItemRow)

        if let lastError = coordinator.lastError, case .idle = coordinator.state {
            let errorItem = NSMenuItem(title: "Last Error: \(truncate(lastError, maxLength: 44))", action: nil, keyEquivalent: "")
            errorItem.isEnabled = false
            menu.addItem(errorItem)
        }

        if !coordinator.lastTranscript.isEmpty {
            menu.addItem(.separator())
            let copyItem = NSMenuItem(
                title: "Copy Last: \"\(truncate(coordinator.lastTranscript, maxLength: 34))\"",
                action: #selector(copyLastTranscript),
                keyEquivalent: ""
            )
            copyItem.target = self
            copyItem.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)
            menu.addItem(copyItem)
        }

        menu.addItem(.separator())

        // Dictation Mode Submenu
        let modeItem = NSMenuItem(
            title: "Mode · \(coordinator.config.promptPreset.displayName)",
            action: nil,
            keyEquivalent: ""
        )
        modeItem.image = NSImage(systemSymbolName: coordinator.config.promptPreset.iconName, accessibilityDescription: nil)
        let modeSubmenu = NSMenu()
        for preset in PromptPreset.allCases {
            let presetItem = NSMenuItem(
                title: preset.displayName,
                action: #selector(selectPromptPreset(_:)),
                keyEquivalent: ""
            )
            presetItem.target = self
            presetItem.representedObject = preset.rawValue
            presetItem.state = coordinator.config.promptPreset == preset ? .on : .off
            presetItem.image = NSImage(systemSymbolName: preset.iconName, accessibilityDescription: nil)
            modeSubmenu.addItem(presetItem)
        }
        modeItem.submenu = modeSubmenu
        menu.addItem(modeItem)

        let cleanupItem = NSMenuItem(
            title: "LLM Cleanup",
            action: #selector(toggleCleanup),
            keyEquivalent: ""
        )
        cleanupItem.target = self
        cleanupItem.state = coordinator.config.enableLLMCleanup ? .on : .off
        cleanupItem.image = NSImage(systemSymbolName: "wand.and.stars", accessibilityDescription: nil)
        menu.addItem(cleanupItem)

        menu.addItem(.separator())

        let homeItem = NSMenuItem(
            title: "Open Wren",
            action: #selector(openHome),
            keyEquivalent: ""
        )
        homeItem.target = self
        homeItem.image = NSImage(systemSymbolName: "house", accessibilityDescription: nil)
        menu.addItem(homeItem)

        let setupWizardItem = NSMenuItem(
            title: "Setup Wizard…",
            action: #selector(openOnboarding),
            keyEquivalent: ""
        )
        setupWizardItem.target = self
        setupWizardItem.image = NSImage(systemSymbolName: "sparkles.rectangle.stack", accessibilityDescription: nil)
        menu.addItem(setupWizardItem)

        let permissionsTitle = coordinator.permissions.allGranted
            ? "Permissions · All Granted"
            : "Permissions · Action Needed"
        let permissionsItem = NSMenuItem(
            title: permissionsTitle,
            action: #selector(openPermissions),
            keyEquivalent: ""
        )
        permissionsItem.target = self
        permissionsItem.image = NSImage(
            systemSymbolName: coordinator.permissions.allGranted ? "checkmark.shield" : "exclamationmark.shield",
            accessibilityDescription: nil
        )
        menu.addItem(permissionsItem)

        let settingsItem = NSMenuItem(
            title: "Settings…",
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        settingsItem.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit Wren",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func copyLastTranscript() {
        coordinator.copyLastTranscript()
    }

    @objc private func selectPromptPreset(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let preset = PromptPreset(rawValue: rawValue) else {
            return
        }
        coordinator.setPromptPreset(preset)
    }

    @objc private func toggleCleanup() {
        coordinator.toggleLLMCleanup()
    }

    @objc private func openOnboarding() {
        onboardingController.show()
    }

    @objc private func openHome() {
        settingsController.show(tab: .home)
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
