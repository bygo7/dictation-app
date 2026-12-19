#if DEBUG
import AppKit
import DictationCore
import SwiftUI

/// Debug builds only: `WREN_SNAPSHOT_DIR=/some/dir swift run DictationApp` renders every
/// onboarding step to PNG (light and dark) and exits. Uses a throwaway config, never yours.
@MainActor
enum OnboardingSnapshots {
    static func render(to directory: String) {
        let dir = URL(fileURLWithPath: directory, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let configURL = dir.appendingPathComponent("snapshot-config/config.json")
        let store = ConfigStore(localConfigURL: configURL, legacyLocalConfigURLs: [], iCloudDriveRootURL: dir)
        try? store.save(AppConfig(groqAPIKey: "gsk_snapshot", languages: ["en", "ko"]))
        let coordinator = DictationCoordinator(configStore: store)

        for scheme in [ColorScheme.light, .dark] {
            for step in OnboardingStep.allCases {
                let view = OnboardingView(coordinator: coordinator, initialStep: step, onFinish: {})
                    .environment(\.colorScheme, scheme)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 1
                guard let image = renderer.nsImage,
                      let tiff = image.tiffRepresentation,
                      let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
                    continue
                }
                let name = String(format: "%02d-%@-%@.png", step.rawValue + 1, "\(step)", scheme == .dark ? "dark" : "light")
                try? png.write(to: dir.appendingPathComponent(name))
            }
        }
    }
}
#endif
