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
        onboardingController.onFinished = { [weak self] in
            // Wait one turn of the run loop so the wizard window finishes closing first.
            DispatchQueue.main.async { self?.settingsController.show(tab: .home) }
        }

        setupStatusItem()
        bindCoordinator()

        coordinator.start()
        voiceNudge.start()

        // First launch shows the full setup. After that, only reopen it when something is missing.
        if !coordinator.config.hasCompletedOnboarding
            || coordinator.effectiveAPIKey == nil
            || !coordinator.permissions.allGranted {
            onboardingController.show()
        } else {
            RestartHelper.discardResumeStep()
            settingsController.show(tab: .home)
        }
    }

    /// Opening Wren again from Finder or Spotlight while it runs in the menu bar brings Home back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { settingsController.show(tab: .home) }
        return true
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

        let permissionsMissing = !coordinator.permissions.allGranted
        let keyMissing = coordinator.effectiveAPIKey == nil

        // Status header
        let statusTitle: String
        let statusSymbol: String
        switch coordinator.state {
        case .idle:
            if permissionsMissing {
                statusTitle = "Needs permission: \(coordinator.permissions.missingSummary.joined(separator: ", "))"
                statusSymbol = "exclamationmark.shield"
            } else if keyMissing {
                statusTitle = "Add your Groq API key to start"
                statusSymbol = "key"
            } else {
                let gestureHint = coordinator.config.enableDoubleTapHandsFree
                    ? "hold or double-tap \(coordinator.config.hotkey.shortName)"
                    : "hold \(coordinator.config.hotkey.shortName)"
                statusTitle = "Ready, \(gestureHint)"
                statusSymbol = "waveform"
            }
        case .recording(let handsFree):
            statusTitle = handsFree ? "Recording hands-free" : "Listening"
            statusSymbol = handsFree ? "lock.fill" : "waveform.circle.fill"
        case .processing(let stage):
            statusTitle = stage
            statusSymbol = "sparkles"
        case .error(let message):
            statusTitle = "Error: \(truncate(message, maxLength: 42))"
            statusSymbol = "exclamationmark.triangle"
        }
        let header = NSMenuItem(title: statusTitle, action: nil, keyEquivalent: "")
        header.isEnabled = false
        header.image = NSImage(systemSymbolName: statusSymbol, accessibilityDescription: nil)
        menu.addItem(header)

        if let lastError = coordinator.lastError, case .idle = coordinator.state {
            let errorItem = NSMenuItem(title: "Last error: \(truncate(lastError, maxLength: 44))", action: nil, keyEquivalent: "")
            errorItem.isEnabled = false
            menu.addItem(errorItem)
        }

        menu.addItem(.separator())

        // Open and copy
        addItem(to: menu, title: "Open Wren", symbol: "macwindow", key: "o", action: #selector(openHome))
        if !coordinator.lastTranscript.isEmpty {
            addItem(
                to: menu,
                title: "Copy last dictation",
                symbol: "doc.on.doc",
                key: "c",
                action: #selector(copyLastTranscript),
                toolTip: coordinator.lastTranscript
            )
        }

        menu.addItem(.separator())

        // Mode, one tap away
        menu.addItem(NSMenuItem.sectionHeader(title: "Mode"))
        let usingCustom = !coordinator.config.customPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        for preset in PromptPreset.allCases {
            let presetItem = NSMenuItem(title: preset.displayName, action: #selector(selectPromptPreset(_:)), keyEquivalent: "")
            presetItem.target = self
            presetItem.representedObject = preset.rawValue
            presetItem.state = (!usingCustom && coordinator.config.promptPreset == preset) ? .on : .off
            presetItem.image = NSImage(systemSymbolName: preset.iconName, accessibilityDescription: nil)
            menu.addItem(presetItem)
        }
        if usingCustom {
            let custom = NSMenuItem(title: "Custom prompt", action: nil, keyEquivalent: "")
            custom.state = .on
            custom.isEnabled = false
            custom.image = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: nil)
            menu.addItem(custom)
        }

        let cleanupItem = NSMenuItem(title: "Clean up with AI", action: #selector(toggleCleanup), keyEquivalent: "")
        cleanupItem.target = self
        cleanupItem.state = coordinator.config.enableLLMCleanup ? .on : .off
        cleanupItem.image = NSImage(systemSymbolName: "wand.and.stars", accessibilityDescription: nil)
        menu.addItem(cleanupItem)

        menu.addItem(.separator())

        // Only show fix-it rows when something needs fixing.
        if permissionsMissing {
            addItem(to: menu, title: "Grant permissions…", symbol: "exclamationmark.shield", action: #selector(openPermissions))
        }
        if permissionsMissing || keyMissing {
            addItem(to: menu, title: "Setup wizard…", symbol: "sparkles.rectangle.stack", action: #selector(openOnboarding))
        }
        addItem(to: menu, title: "Settings…", symbol: "gearshape", key: ",", action: #selector(openSettings))

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit Wren", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    private func addItem(
        to menu: NSMenu,
        title: String,
        symbol: String,
        key: String = "",
        action: Selector,
        toolTip: String? = nil
    ) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        if let toolTip { item.toolTip = String(toolTip.prefix(300)) }
        menu.addItem(item)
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
