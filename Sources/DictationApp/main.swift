import AppKit
import Foundation

MainActor.assumeIsolated {
    let app = NSApplication.shared
    #if DEBUG
    if let dir = ProcessInfo.processInfo.environment["WREN_SNAPSHOT_DIR"] {
        OnboardingSnapshots.render(to: dir)
        exit(0)
    }
    #endif
    let delegate = AppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) {
        app.run()
    }
}
