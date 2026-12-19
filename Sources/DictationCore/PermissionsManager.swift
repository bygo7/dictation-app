import AppKit
import ApplicationServices
import AVFoundation
import CoreGraphics
import IOKit.hid
import Foundation

public struct PermissionSnapshot: Equatable, Sendable {
    public let microphone: AVAuthorizationStatus
    public let accessibility: Bool
    public let inputMonitoring: Bool

    public var isMicrophoneGranted: Bool {
        microphone == .authorized
    }

    public var allGranted: Bool {
        isMicrophoneGranted && accessibility && inputMonitoring
    }

    public var missingSummary: [String] {
        var missing: [String] = []
        if !isMicrophoneGranted { missing.append("Microphone") }
        if !accessibility { missing.append("Accessibility") }
        if !inputMonitoring { missing.append("Input Monitoring") }
        return missing
    }
}

public enum PermissionsManager {
    public static func currentStatus() -> PermissionSnapshot {
        PermissionSnapshot(
            microphone: AVCaptureDevice.authorizationStatus(for: .audio),
            accessibility: AXIsProcessTrusted(),
            inputMonitoring: isInputMonitoringGranted()
        )
    }

    public static func requestMicrophone() async -> Bool {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        switch status {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .audio)
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }

    /// Like Input Monitoring, macOS shows the Accessibility prompt only once per app.
    /// If access is still missing afterwards, open the Accessibility pane.
    @discardableResult
    public static func requestAccessibilityPrompt() -> Bool {
        if AXIsProcessTrusted() {
            return true
        }
        // Use the literal key for kAXTrustedCheckOptionPrompt so this remains concurrency-safe in Swift 6.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        let granted = AXIsProcessTrustedWithOptions(options)
        if !granted {
            openAccessibilitySettings()
        }
        return granted
    }

    /// Input Monitoring as the keyboard (IOHID) API sees it. Wren reads Caps Lock presses
    /// through IOHIDManager, which needs this. The event-tap check
    /// (CGPreflightListenEventAccess) can report true for an app that has Accessibility
    /// while IOHID access is still missing, so it is the wrong check for Wren.
    public static func isInputMonitoringGranted() -> Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    /// Asks for Input Monitoring with the IOHID request, which also adds Wren to the
    /// Input Monitoring list in System Settings. macOS shows the prompt only once per app,
    /// so if access is still missing afterwards, open the Input Monitoring pane.
    @discardableResult
    public static func requestInputMonitoring(openSettingsIfDenied: Bool = true) -> Bool {
        if isInputMonitoringGranted() {
            return true
        }
        let granted = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        if !granted && openSettingsIfDenied {
            openInputMonitoringSettings()
        }
        return granted
    }

    public static func openMicrophoneSettings() {
        openPrivacyPane("Privacy_Microphone")
    }

    public static func openAccessibilitySettings() {
        openPrivacyPane("Privacy_Accessibility")
    }

    public static func openInputMonitoringSettings() {
        openPrivacyPane("Privacy_ListenEvent")
    }

    private static func openPrivacyPane(_ anchor: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") else {
            return
        }
        NSWorkspace.shared.open(url)
    }
}
