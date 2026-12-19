# Handoff: Public Open-Source v1 Release Prep

## Branch
`orch/cea785fd-dictation-app-public-v1-prep-onb`

## Status
Complete — verified, committed, rebased on `origin/main`, and pushed.

## Completed Milestones
- **60-Second Onboarding Wizard (`Sources/DictationApp/OnboardingView.swift`, `Sources/DictationCore/GroqClient.swift`, `Sources/DictationApp/AppDelegate.swift`)**:
  - Auto-opens on launch when Groq API key is missing or any required permission is not granted, and reachable anytime from menu bar (`Setup Wizard…`).
  - Step 1: Button opening `https://console.groq.com/keys`, Groq API Key field (with Show/Hide + env key detection), and "Test Key" button verifying against `GET /openai/v1/models` with green checkmark or clear error.
  - Step 2: Live 3-permission checklist (Microphone, Input Monitoring, Accessibility) with Request + System Settings deep-link buttons and automatic live refresh.
  - Step 3: Interactive "Try it now" text editor for testing hold-to-talk dictation + paste live.
- **Prompt Mode Presets (`Sources/DictationCore/Config.swift`, `Sources/DictationCore/PromptBuilder.swift`, `Sources/DictationCore/DictationCoordinator.swift`, `Sources/DictationApp/SettingsView.swift`, `Sources/DictationApp/AppDelegate.swift`)**:
  - Added `PromptPreset` enum (`.clean`, `.bilingualEnKr`, `.coding`) with backward-compatible config decoding.
  - Added preset-specific cleanup system prompts in `PromptBuilder` (while keeping custom prompt override and vocabulary support).
  - Exposed quick `Mode` submenu in the menu bar (`Clean / Bilingual EN-KR / Coding`) and preset selector in Settings (`Prompt & Dictionary`).
- **Distribution & Public Polish (`scripts/package_dmg.sh`, `LICENSE`, `README.md`)**:
  - Added `scripts/package_dmg.sh` to build `DictationApp.app`, package `dist/DictationApp.dmg` with `/Applications` symlink via `hdiutil`, and print SHA256.
  - Added MIT `LICENSE`.
  - Upgraded `README.md` with "$0/mo Wispr Flow alternative" pitch, demo GIF slot, feature highlights, DMG install + Gatekeeper note for unsigned builds, and build-from-source instructions.
- **Unit Tests (`Tests/DictationCoreTests/DictationCoreTests.swift`)**:
  - Added tests for `PromptPreset` defaults/persistence, `PromptBuilder` preset prompts + custom override, and `GroqClient.verifyAPIKey` against `GET /openai/v1/models`.

## Verification Status
- `swift build`: passed cleanly (0 warnings).
- `swift test`: passed (8/8 tests).
- `bash -n scripts/package_dmg.sh`: passed.
