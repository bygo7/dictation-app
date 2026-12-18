import CoreGraphics
import Foundation

public final class HotkeyListener: @unchecked Sendable {
    private let lock = NSLock()
    private var hotkey: HotkeyOption
    private var isHotkeyPressed = false
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    public var onKeyDown: (@Sendable () -> Void)?
    public var onKeyUp: (@Sendable () -> Void)?

    public init(hotkey: HotkeyOption = .rightOption) {
        self.hotkey = hotkey
    }

    deinit {
        stop()
    }

    public var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return eventTap != nil
    }

    public func updateHotkey(_ newHotkey: HotkeyOption) {
        lock.lock()
        let wasPressed = isHotkeyPressed
        hotkey = newHotkey
        isHotkeyPressed = false
        lock.unlock()

        if wasPressed {
            onKeyUp?()
        }
    }

    @discardableResult
    public func start() -> Bool {
        lock.lock()
        if eventTap != nil {
            lock.unlock()
            return true
        }
        lock.unlock()

        let mask = CGEventMask(1 << CGEventType.flagsChanged.rawValue)
        let userInfo = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon -> Unmanaged<CGEvent>? in
                guard let refcon else {
                    return Unmanaged.passUnretained(event)
                }
                let listener = Unmanaged<HotkeyListener>.fromOpaque(refcon).takeUnretainedValue()
                listener.handleEvent(type: type, event: event)
                return Unmanaged.passUnretained(event)
            },
            userInfo: userInfo
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)

        lock.lock()
        self.eventTap = tap
        self.runLoopSource = source
        self.isHotkeyPressed = false
        lock.unlock()

        if let source {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    public func stop() {
        lock.lock()
        let tap = eventTap
        let source = runLoopSource
        let wasPressed = isHotkeyPressed
        eventTap = nil
        runLoopSource = nil
        isHotkeyPressed = false
        lock.unlock()

        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if wasPressed {
            onKeyUp?()
        }
    }

    private func handleEvent(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            lock.lock()
            let tap = eventTap
            lock.unlock()
            if let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return
        }

        guard type == .flagsChanged else { return }

        let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags

        lock.lock()
        let target = hotkey
        let currentlyPressed = isHotkeyPressed
        var triggerDown = false
        var triggerUp = false

        let hasModifier = flags.contains(target.modifierFlag)

        if keyCode == target.keyCode {
            if hasModifier && !currentlyPressed {
                isHotkeyPressed = true
                triggerDown = true
            } else if !hasModifier && currentlyPressed {
                isHotkeyPressed = false
                triggerUp = true
            }
        } else if currentlyPressed && !hasModifier {
            // Safety fallback if modifier state cleared without matching keyCode.
            isHotkeyPressed = false
            triggerUp = true
        }
        lock.unlock()

        if triggerDown {
            onKeyDown?()
        } else if triggerUp {
            onKeyUp?()
        }
    }
}
