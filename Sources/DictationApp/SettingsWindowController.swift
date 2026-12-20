import AppKit
import DictationCore
import SwiftUI

@MainActor
final class SettingsNavigationState: ObservableObject {
    @Published var selectedTab: SettingsTab = .home
}

@MainActor
final class SettingsWindowController {
    private let coordinator: DictationCoordinator
    private let navigation = SettingsNavigationState()
    private let account = AccountStore()
    private var window: NSWindow?

    init(coordinator: DictationCoordinator) {
        self.coordinator = coordinator
    }

    func show(tab: SettingsTab = .home) {
        navigation.selectedTab = tab
        coordinator.refreshPermissionsAndListener()

        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let hostingController = NSHostingController(
            rootView: SettingsView(coordinator: coordinator, navigation: navigation, account: account)
        )

        let window = NSWindow(contentViewController: hostingController)
        window.title = "Wren"
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.center()

        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
