# Handoff: Groq 429 Auto-Fallback & Trailing Space

## Branch
`orch/bd1cdf08-add-groq-429-auto-fallback-backu`

## Status
Complete — verified, committed, and pushed.

## Completed Milestones
- Added STT HTTP 429 fallback in `Sources/DictationCore/GroqClient.swift`: retries once with `whisper-large-v3` when the configured model is different.
- Added LLM cleanup fallback chain in `Sources/DictationCore/GroqClient.swift` and wired it into `Sources/DictationCore/DictationCoordinator.swift`:
  - Primary model (default `qwen/qwen3.8-27b`, sending `reasoning_effort: "none"` for `qwen/` models).
  - Automatic fallback to `openai/gpt-oss-20b` (with `reasoning_effort: "low"` and `max_tokens: 512`) on HTTP 429/400/404, empty/null response, or request error.
  - Silent fallback to the raw Whisper transcript if cleanup still fails, so dictation never fails after Whisper succeeds.
- Added `appendTrailingSpace: Bool = true` to `AppConfig` (`Sources/DictationCore/Config.swift`) with `textForPaste(_:)` helper and Settings UI toggle in `Sources/DictationApp/SettingsView.swift`.
- Added unit tests in `Tests/DictationCoreTests/DictationCoreTests.swift` covering STT 429 fallback, non-retry when already on `whisper-large-v3`, LLM cleanup fallback chain (429, 404, empty -> raw transcript), and trailing space config/paste formatting.

## Changed Files
- `Sources/DictationCore/GroqClient.swift`
- `Sources/DictationCore/DictationCoordinator.swift`
- `Sources/DictationCore/Config.swift`
- `Sources/DictationApp/SettingsView.swift`
- `Tests/DictationCoreTests/DictationCoreTests.swift`
- `handoff.md`

## Verification Status
- `swift test`: passed (6/6 tests, 0 warnings, `DictationApp` built cleanly).
