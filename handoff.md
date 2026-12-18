# Handoff: Add Caps Lock Default Hold-to-Talk Hotkey

## Branch
`orch/117d67e0-add-caps-lock-default-hold-to-ta`

## Status
Complete — verified, committed, and pushed.

## Completed Milestones
- Added `.capsLock` (`kVK_CapsLock` / keyCode 57, `.maskAlphaShift`) to `HotkeyOption` and made it the default hotkey in `AppConfig` and `HotkeyListener` while retaining Right Option, Fn/Globe, Left Option, Right Command, and Right Control.
- Linked `IOKit` in `Package.swift`.
- Updated `HotkeyListener.swift` with active `CGEventTap` (`.defaultTap` with `.listenOnly` fallback), physical Caps Lock press/release tracking via `IOHIDManager` + `CGEventTap` fallback, Caps Lock event suppression, and alpha-shift lock-state reset via `IOHIDSetModifierLockState`.
- Updated `DictationCoordinator.swift` to upgrade a `.listenOnly` tap to an active `.defaultTap` once Accessibility permission is granted.
- Added Caps Lock guidance in `SettingsView.swift` and `README.md`.
- Added unit tests for Caps Lock default config and `HotkeyListener` behavior in `Tests/DictationCoreTests/DictationCoreTests.swift`.
- Fixed `@Sendable` default parameter warning in `HotkeyListener.init`.

## Changed Files
- `Package.swift`
- `Sources/DictationCore/Config.swift`
- `Sources/DictationCore/HotkeyListener.swift`
- `Sources/DictationCore/DictationCoordinator.swift`
- `Sources/DictationApp/SettingsView.swift`
- `README.md`
- `Tests/DictationCoreTests/DictationCoreTests.swift`

## Verification Status
- `swift test`: passed (5/5 tests, 0 warnings)
- `./scripts/build_app.sh`: passed (`dist/DictationApp.app` built cleanly, `dist/` remains gitignored)
