import Carbon.HIToolbox
import CoreGraphics
import Foundation
import IOKit
import IOKit.hid
import IOKit.hidsystem

public enum HotkeyGestureAction: Equatable, Sendable {
    case startHoldRecording
    case stopRecording
    case enterHandsFreeRecording
    case stopHandsFreeRecording
    case cancelRecording
}

public struct HotkeyGestureStateMachine: Sendable {
    public enum Mode: Equatable, Sendable {
        case idle
        case holding(startedAt: TimeInterval)
        case handsFree(awaitingEntryRelease: Bool)
        case stoppingHandsFree
    }

    public var enableDoubleTapHandsFree: Bool
    public var holdThreshold: TimeInterval
    public var doubleTapWindow: TimeInterval

    public private(set) var mode: Mode = .idle
    private var lastQuickTapUpAt: TimeInterval?

    public init(
        enableDoubleTapHandsFree: Bool = true,
        holdThreshold: TimeInterval = 0.25,
        doubleTapWindow: TimeInterval = 0.40
    ) {
        self.enableDoubleTapHandsFree = enableDoubleTapHandsFree
        self.holdThreshold = holdThreshold
        self.doubleTapWindow = doubleTapWindow
    }

    public var isRecordingActive: Bool {
        switch mode {
        case .holding, .handsFree:
            return true
        case .idle, .stoppingHandsFree:
            return false
        }
    }

    public var isHandsFreeActive: Bool {
        if case .handsFree = mode {
            return true
        }
        return false
    }

    public mutating func handleKeyDown(at timestamp: TimeInterval) -> HotkeyGestureAction? {
        switch mode {
        case .idle:
            if enableDoubleTapHandsFree,
               let lastTap = lastQuickTapUpAt,
               (timestamp - lastTap) <= doubleTapWindow {
                lastQuickTapUpAt = nil
                mode = .handsFree(awaitingEntryRelease: true)
                return .enterHandsFreeRecording
            }
            lastQuickTapUpAt = nil
            mode = .holding(startedAt: timestamp)
            return .startHoldRecording

        case .holding:
            return nil

        case .handsFree(let awaitingEntryRelease):
            if awaitingEntryRelease {
                return nil
            }
            mode = .stoppingHandsFree
            lastQuickTapUpAt = nil
            return .stopHandsFreeRecording

        case .stoppingHandsFree:
            return nil
        }
    }

    public mutating func handleKeyUp(at timestamp: TimeInterval) -> HotkeyGestureAction? {
        switch mode {
        case .idle:
            return nil

        case .holding(let startedAt):
            let duration = timestamp - startedAt
            mode = .idle
            if enableDoubleTapHandsFree && duration < holdThreshold {
                lastQuickTapUpAt = timestamp
            } else {
                lastQuickTapUpAt = nil
            }
            return .stopRecording

        case .handsFree(let awaitingEntryRelease):
            if awaitingEntryRelease {
                mode = .handsFree(awaitingEntryRelease: false)
            }
            return nil

        case .stoppingHandsFree:
            mode = .idle
            lastQuickTapUpAt = nil
            return nil
        }
    }

    public mutating func handleEscape() -> HotkeyGestureAction? {
        switch mode {
        case .holding, .handsFree:
            mode = .idle
            lastQuickTapUpAt = nil
            return .cancelRecording
        case .idle, .stoppingHandsFree:
            return nil
        }
    }

    public mutating func reset() {
        mode = .idle
        lastQuickTapUpAt = nil
    }
}

public final class HotkeyListener: @unchecked Sendable {
    public typealias CapsLockStateResetter = @Sendable () -> Void

    private static let hidFlagsEchoWindowSeconds: TimeInterval = 0.35

    private let lock = NSLock()
    private var hotkey: HotkeyOption
    private var gestureMachine: HotkeyGestureStateMachine
    private var isHotkeyPressed = false
    private var pressedViaHID = false
    private var lastHIDCapsLockTimestamp: TimeInterval?
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var activeEventTap = false
    private var hidManager: IOHIDManager?
    private let capsLockStateResetter: CapsLockStateResetter

    public var onKeyDown: (@Sendable () -> Void)?
    public var onKeyUp: (@Sendable () -> Void)?
    public var onGestureAction: (@Sendable (HotkeyGestureAction) -> Void)?

    public init(
        hotkey: HotkeyOption = .capsLock,
        enableDoubleTapHandsFree: Bool = true,
        capsLockStateResetter: @escaping CapsLockStateResetter = { HotkeyListener.resetCapsLockState() }
    ) {
        self.hotkey = hotkey
        self.gestureMachine = HotkeyGestureStateMachine(enableDoubleTapHandsFree: enableDoubleTapHandsFree)
        self.capsLockStateResetter = capsLockStateResetter
    }

    deinit {
        stop()
    }

    public var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return eventTap != nil
    }

    public var isActiveEventTap: Bool {
        lock.lock()
        defer { lock.unlock() }
        return eventTap != nil && activeEventTap
    }

    public func updateHotkey(_ newHotkey: HotkeyOption) {
        lock.lock()
        let wasPressed = isHotkeyPressed
        let wasRecording = gestureMachine.isRecordingActive
        let previousHotkey = hotkey
        let running = eventTap != nil
        hotkey = newHotkey
        isHotkeyPressed = false
        pressedViaHID = false
        lastHIDCapsLockTimestamp = nil
        gestureMachine.reset()
        lock.unlock()

        if running {
            if newHotkey == .capsLock {
                startCapsLockHIDMonitorIfNeeded()
            } else {
                stopCapsLockHIDMonitor()
            }
        }

        if wasPressed && previousHotkey == .capsLock {
            capsLockStateResetter()
        }
        if wasPressed {
            onKeyUp?()
        }
        if wasRecording {
            onGestureAction?(.cancelRecording)
        }
    }

    public func updateDoubleTapHandsFree(_ enabled: Bool) {
        lock.lock()
        gestureMachine.enableDoubleTapHandsFree = enabled
        if !enabled && gestureMachine.isHandsFreeActive {
            gestureMachine.reset()
        }
        lock.unlock()
    }

    public func resetGestureState() {
        lock.lock()
        gestureMachine.reset()
        lock.unlock()
    }

    @discardableResult
    public func start() -> Bool {
        lock.lock()
        if eventTap != nil {
            let needsHID = hotkey == .capsLock
            lock.unlock()
            if needsHID {
                startCapsLockHIDMonitorIfNeeded()
            }
            return true
        }
        lock.unlock()

        let mask = CGEventMask(1 << CGEventType.flagsChanged.rawValue)
            | CGEventMask(1 << CGEventType.keyDown.rawValue)
            | CGEventMask(1 << CGEventType.keyUp.rawValue)
        let userInfo = Unmanaged.passUnretained(self).toOpaque()

        let tap: CFMachPort
        let isActive: Bool
        if let activeTap = createEventTap(options: .defaultTap, mask: mask, userInfo: userInfo) {
            tap = activeTap
            isActive = true
        } else if let listenTap = createEventTap(options: .listenOnly, mask: mask, userInfo: userInfo) {
            tap = listenTap
            isActive = false
        } else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)

        lock.lock()
        self.eventTap = tap
        self.runLoopSource = source
        self.activeEventTap = isActive
        self.isHotkeyPressed = false
        self.pressedViaHID = false
        self.lastHIDCapsLockTimestamp = nil
        let needsHID = self.hotkey == .capsLock
        lock.unlock()

        if let source {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
        CGEvent.tapEnable(tap: tap, enable: true)

        if needsHID {
            startCapsLockHIDMonitorIfNeeded()
        }
        return true
    }

    public func stop() {
        lock.lock()
        let tap = eventTap
        let source = runLoopSource
        let manager = hidManager
        let wasPressed = isHotkeyPressed
        let wasRecording = gestureMachine.isRecordingActive
        let previousHotkey = hotkey
        eventTap = nil
        runLoopSource = nil
        activeEventTap = false
        hidManager = nil
        isHotkeyPressed = false
        pressedViaHID = false
        lastHIDCapsLockTimestamp = nil
        gestureMachine.reset()
        lock.unlock()

        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let manager {
            teardownHIDManager(manager)
        }
        if wasPressed && previousHotkey == .capsLock {
            capsLockStateResetter()
        }
        if wasPressed {
            onKeyUp?()
        }
        if wasRecording {
            onGestureAction?(.cancelRecording)
        }
    }

    public static func resetCapsLockState() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
        guard service != IO_OBJECT_NULL else { return }
        defer { IOObjectRelease(service) }

        var connect: io_connect_t = IO_OBJECT_NULL
        let openResult = IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connect)
        guard openResult == KERN_SUCCESS, connect != IO_OBJECT_NULL else { return }
        defer { IOServiceClose(connect) }

        var isLocked = false
        if IOHIDGetModifierLockState(connect, Int32(kIOHIDCapsLockState), &isLocked) == KERN_SUCCESS, !isLocked {
            return
        }
        IOHIDSetModifierLockState(connect, Int32(kIOHIDCapsLockState), false)
    }

    private func createEventTap(
        options: CGEventTapOptions,
        mask: CGEventMask,
        userInfo: UnsafeMutableRawPointer
    ) -> CFMachPort? {
        CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: options,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon -> Unmanaged<CGEvent>? in
                guard let refcon else {
                    return Unmanaged.passUnretained(event)
                }
                let listener = Unmanaged<HotkeyListener>.fromOpaque(refcon).takeUnretainedValue()
                let shouldSuppress = listener.handleEvent(type: type, event: event)
                return shouldSuppress ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: userInfo
        )
    }

    private func startCapsLockHIDMonitorIfNeeded() {
        lock.lock()
        let shouldStart = eventTap != nil && hotkey == .capsLock && hidManager == nil
        lock.unlock()
        guard shouldStart else { return }

        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let deviceMatching: [[String: Any]] = [
            [
                kIOHIDDeviceUsagePageKey: Int(kHIDPage_GenericDesktop),
                kIOHIDDeviceUsageKey: Int(kHIDUsage_GD_Keyboard)
            ],
            [
                kIOHIDDeviceUsagePageKey: Int(kHIDPage_GenericDesktop),
                kIOHIDDeviceUsageKey: Int(kHIDUsage_GD_Keypad)
            ]
        ]
        IOHIDManagerSetDeviceMatchingMultiple(manager, deviceMatching as CFArray)

        let inputMatching: [String: Any] = [
            kIOHIDElementUsagePageKey: Int(kHIDPage_KeyboardOrKeypad),
            kIOHIDElementUsageKey: Int(kHIDUsage_KeyboardCapsLock)
        ]
        IOHIDManagerSetInputValueMatching(manager, inputMatching as CFDictionary)

        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterInputValueCallback(
            manager,
            { context, _, _, value in
                guard let context else { return }
                let element = IOHIDValueGetElement(value)
                let usagePage = IOHIDElementGetUsagePage(element)
                let usage = IOHIDElementGetUsage(element)
                guard usagePage == UInt32(kHIDPage_KeyboardOrKeypad),
                      usage == UInt32(kHIDUsage_KeyboardCapsLock) else {
                    return
                }
                let isPressed = IOHIDValueGetIntegerValue(value) != 0
                let listener = Unmanaged<HotkeyListener>.fromOpaque(context).takeUnretainedValue()
                listener.processHIDCapsLock(isPressed: isPressed)
            },
            userInfo
        )

        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        let openStatus = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        guard openStatus == kIOReturnSuccess else {
            IOHIDManagerRegisterInputValueCallback(manager, nil, nil)
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            return
        }

        lock.lock()
        let keepManager = eventTap != nil && hotkey == .capsLock && hidManager == nil
        if keepManager {
            hidManager = manager
        }
        lock.unlock()

        if !keepManager {
            teardownHIDManager(manager)
        }
    }

    private func stopCapsLockHIDMonitor() {
        lock.lock()
        let manager = hidManager
        hidManager = nil
        lock.unlock()

        if let manager {
            teardownHIDManager(manager)
        }
    }

    private func teardownHIDManager(_ manager: IOHIDManager) {
        IOHIDManagerRegisterInputValueCallback(manager, nil, nil)
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    private func handleEvent(type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            lock.lock()
            let tap = eventTap
            lock.unlock()
            if let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return false
        }

        if type == .keyDown || type == .keyUp {
            let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
            lock.lock()
            let target = hotkey
            lock.unlock()
            // A regular key (such as F5) as the hotkey: press and release arrive as key events.
            if !target.isModifier && keyCode == target.keyCode {
                // Holding a key repeats keyDown. Swallow the repeats without restarting the gesture.
                if type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
                    return true
                }
                return processHotkeyKey(isDown: type == .keyDown)
            }
            return type == .keyDown ? processKeyDown(keyCode: keyCode) : false
        }

        guard type == .flagsChanged else { return false }

        let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        return processFlagsChanged(keyCode: keyCode, flags: event.flags)
    }

    @discardableResult
    internal func processKeyDown(keyCode: CGKeyCode) -> Bool {
        guard keyCode == CGKeyCode(kVK_Escape) else { return false }

        lock.lock()
        let action = gestureMachine.handleEscape()
        lock.unlock()

        if let action {
            onGestureAction?(action)
            return true
        }
        return false
    }

    /// Press and release of a regular-key hotkey. Always swallows the key so it does not type.
    @discardableResult
    internal func processHotkeyKey(
        isDown: Bool,
        timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) -> Bool {
        lock.lock()
        guard !hotkey.isModifier else {
            lock.unlock()
            return false
        }
        var triggerDown = false
        var triggerUp = false
        var gestureAction: HotkeyGestureAction?
        if isDown && !isHotkeyPressed {
            isHotkeyPressed = true
            triggerDown = true
            gestureAction = gestureMachine.handleKeyDown(at: timestamp)
        } else if !isDown && isHotkeyPressed {
            isHotkeyPressed = false
            triggerUp = true
            gestureAction = gestureMachine.handleKeyUp(at: timestamp)
        }
        lock.unlock()

        if triggerDown {
            onKeyDown?()
        } else if triggerUp {
            onKeyUp?()
        }
        if let gestureAction {
            onGestureAction?(gestureAction)
        }
        return true
    }

    internal func processHIDCapsLock(
        isPressed: Bool,
        timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) {
        lock.lock()
        guard hotkey == .capsLock else {
            lock.unlock()
            return
        }

        lastHIDCapsLockTimestamp = timestamp
        var triggerDown = false
        var triggerUp = false
        var shouldResetCapsLock = false
        var gestureAction: HotkeyGestureAction?

        if isPressed && !isHotkeyPressed {
            isHotkeyPressed = true
            pressedViaHID = true
            triggerDown = true
            gestureAction = gestureMachine.handleKeyDown(at: timestamp)
        } else if !isPressed && isHotkeyPressed {
            isHotkeyPressed = false
            pressedViaHID = false
            triggerUp = true
            shouldResetCapsLock = true
            gestureAction = gestureMachine.handleKeyUp(at: timestamp)
        }
        lock.unlock()

        if shouldResetCapsLock {
            capsLockStateResetter()
        }
        if triggerDown {
            onKeyDown?()
        } else if triggerUp {
            onKeyUp?()
        }
        if let gestureAction {
            onGestureAction?(gestureAction)
        }
    }

    @discardableResult
    internal func processFlagsChanged(
        keyCode: CGKeyCode,
        flags: CGEventFlags,
        timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) -> Bool {
        lock.lock()
        let target = hotkey
        let currentlyPressed = isHotkeyPressed
        let wasPressedViaHID = pressedViaHID
        let recentHIDActivity = lastHIDCapsLockTimestamp.map {
            (timestamp - $0) < Self.hidFlagsEchoWindowSeconds
        } ?? false
        var triggerDown = false
        var triggerUp = false
        var shouldSuppress = false
        var shouldResetCapsLock = false
        var gestureAction: HotkeyGestureAction?

        let hasModifier = flags.contains(target.modifierFlag)

        if target == .capsLock {
            if keyCode == target.keyCode {
                shouldSuppress = true
                if wasPressedViaHID || recentHIDActivity {
                    if hasModifier {
                        shouldResetCapsLock = true
                    }
                } else if hasModifier && !currentlyPressed {
                    isHotkeyPressed = true
                    triggerDown = true
                    gestureAction = gestureMachine.handleKeyDown(at: timestamp)
                } else if !hasModifier && currentlyPressed {
                    isHotkeyPressed = false
                    triggerUp = true
                    shouldResetCapsLock = true
                    gestureAction = gestureMachine.handleKeyUp(at: timestamp)
                }
            } else if currentlyPressed && !wasPressedViaHID && !hasModifier {
                // Safety fallback if modifier state cleared without matching keyCode.
                isHotkeyPressed = false
                triggerUp = true
                shouldResetCapsLock = true
                gestureAction = gestureMachine.handleKeyUp(at: timestamp)
            }
        } else {
            if keyCode == target.keyCode {
                if hasModifier && !currentlyPressed {
                    isHotkeyPressed = true
                    triggerDown = true
                    gestureAction = gestureMachine.handleKeyDown(at: timestamp)
                } else if !hasModifier && currentlyPressed {
                    isHotkeyPressed = false
                    triggerUp = true
                    gestureAction = gestureMachine.handleKeyUp(at: timestamp)
                }
            } else if currentlyPressed && !hasModifier {
                // Safety fallback if modifier state cleared without matching keyCode.
                isHotkeyPressed = false
                triggerUp = true
                gestureAction = gestureMachine.handleKeyUp(at: timestamp)
            }
        }
        lock.unlock()

        if shouldResetCapsLock {
            capsLockStateResetter()
        }
        if triggerDown {
            onKeyDown?()
        } else if triggerUp {
            onKeyUp?()
        }
        if let gestureAction {
            onGestureAction?(gestureAction)
        }
        return shouldSuppress
    }
}
