# Dictation App

Lightweight, native macOS menu-bar AI dictation app built with SwiftPM (zero third-party dependencies). Designed for low memory overhead on both **Intel (x86_64) iMac** and **Apple Silicon (arm64) M1 MacBook Air 8GB** running macOS 14+.

Hold a modifier key (default: **Caps Lock ⇪**, with **Right Option ⌥**, **Fn/Globe**, etc. selectable in Settings), speak naturally, release — your speech is transcribed via Groq Whisper (`whisper-large-v3-turbo`), optionally cleaned up with Llama (`llama-3.1-8b-instant`), and safely pasted into your active app while preserving your clipboard.

## Features

- **Menu Bar Native (`LSUIElement`)**: No Dock icon; live SF Symbol states for Idle, Recording, Processing, and Error.
- **Non-Activating Floating Pill**: Compact `NSPanel` overlay with live audio level bars that never steals focus from your active app.
- **Global Hold-to-Talk Hotkey (`CGEventTap`)**: Configurable modifier key (Caps Lock default, Right Option, Fn/Globe, Left Option, Right Command, Right Control). Caps Lock events are suppressed and its lock state is automatically cleared on release so typing stays lowercase. Accidental taps shorter than `0.25s` are ignored.
- **16kHz Mono PCM Audio Capture (`AVAudioEngine`)**: Converts hardware input on the fly to 16kHz mono 16-bit PCM WAV in memory.
- **Groq Cloud-First Pipeline**:
  1. `POST /openai/v1/audio/transcriptions` (`whisper-large-v3-turbo`) with optional language & custom vocabulary hints.
  2. Toggleable `POST /openai/v1/chat/completions` (`llama-3.1-8b-instant`) to fix punctuation, strip filler words (`um`, `uh`), resolve self-corrections, and preserve technical terms.
- **Clipboard-Safe Paste**: Backs up existing `NSPasteboard` items, injects cleaned text, simulates `Cmd+V`, and restores your original clipboard ~150ms later.
- **Portable JSON Config + Optional iCloud Sync**: Saved to `~/.config/dictation-app/config.json` (`0600` permissions), with `GROQ_API_KEY` env var fallback and optional iCloud Drive sync.

## Requirements

- macOS 14.0+ (Sonoma / Sequoia)
- Swift 5.10+ / Xcode Command Line Tools
- A [Groq API key](https://console.groq.com/keys)

## Build & Run

### Option 1: Build `.app` bundle (recommended)

```bash
./scripts/build_app.sh
open dist/DictationApp.app
```

To build a universal binary (`arm64` + `x86_64`) for sharing between Intel and Apple Silicon Macs:

```bash
./scripts/build_app.sh --universal
```

You can also move `dist/DictationApp.app` into `/Applications`.

### Option 2: Run directly with SwiftPM (development)

```bash
export GROQ_API_KEY="gsk_your_key_here"
swift run DictationApp
```

### Run Unit Tests

```bash
swift test
```

## Permissions Setup

On first launch, Dictation App opens **Settings → Permissions** if any macOS permission is missing. Grant all three in **System Settings → Privacy & Security**:

1. **Microphone**: Required to record audio via `AVAudioEngine`.
2. **Input Monitoring**: Required for `CGEventTap` to detect the global hold-to-talk modifier key from any app.
3. **Accessibility**: Required to simulate `Cmd+V` into the active app.

> **Caps Lock Note:** Hold-to-talk with Caps Lock works best when macOS **System Settings → Keyboard → Keyboard Shortcuts → Modifier Keys** keeps Caps Lock set to its default (**Caps Lock**). If you remap Caps Lock to another key (e.g. Escape or Control), select Right Option or Fn/Globe in **Settings → General**.

> **Tip:** If you rebuild `dist/DictationApp.app` with an ad-hoc signature, macOS may require toggling Accessibility / Input Monitoring off and back on (or removing and re-adding `DictationApp.app` in System Settings), then clicking **Refresh Status** or relaunching the app.

## Configuration

Settings are stored at:

```text
~/.config/dictation-app/config.json
```

When **Sync config via iCloud Drive** is enabled in Settings, the configuration also syncs to:

```text
~/Library/Mobile Documents/com~apple~CloudDocs/DictationApp/config.json
```

If `groqAPIKey` is left empty in `config.json`, the app automatically falls back to the `GROQ_API_KEY` environment variable.

## Architecture

- `Sources/DictationCore/` — Core library (`ConfigStore`, `PromptBuilder`, `WAVEncoder`, `AudioRecorder`, `HotkeyListener`, `GroqClient`, `PermissionsManager`, `ClipboardPaster`, `DictationCoordinator`).
- `Sources/DictationApp/` — AppKit/SwiftUI menu bar lifecycle (`AppDelegate`, `RecordingIndicatorPanel`, `SettingsView`, `SettingsWindowController`).
- `Tests/DictationCoreTests/` — Fast unit tests for WAV encoding, config persistence/env fallback/iCloud sync, and prompt/vocabulary formatting.
- `scripts/build_app.sh` — Release build and `.app` bundle packager.
