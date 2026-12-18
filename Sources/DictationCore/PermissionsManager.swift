import AppKit
import ApplicationServices
import AVFoundation
import CoreGraphics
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
            inputMonitoring: CGPreflightListenEventAccess()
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

    @discardableResult
    public static func requestAccessibilityPrompt() -> Bool {
        // Use the literal key for kAXTrustedCheckOptionPrompt so this remains concurrency-safe in Swift 6.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    @discardableResult
    public static func requestInputMonitoring() -> Bool {
        CGRequestListenEventAccess()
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
