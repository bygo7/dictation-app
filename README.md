# Dictation App

**The $0/mo open-source Wispr Flow alternative for macOS.**

Native Swift menu-bar dictation with **zero third-party dependencies**, built to run effortlessly on both **Apple Silicon (M1 8GB)** and **Intel Macs** (macOS 14+). Hold **Caps Lock ⇪**, speak naturally, release — your voice is transcribed with Groq Whisper, cleaned up with an LLM, and pasted right into your cursor without clobbering your clipboard.

<!-- Demo GIF Slot: drop your recorded demo at docs/demo.gif -->
![Dictation App Demo](docs/demo.gif)

---

## Why Dictation App?

- **$0/mo BYOK (Bring Your Own Key):** Connects directly to [Groq](https://console.groq.com/keys) (generous free tier). No subscriptions, no Electron bloat, no proxy servers.
- **60-Second Onboarding Wizard:** Guided first-launch setup — get a free Groq key, verify it with one click, grant the 3 macOS permissions with live status checks, and test dictation immediately.
- **3 Built-in Prompt Mode Presets:** Switch anytime from the menu bar or Settings:
  - **Clean** — Everyday dictation: fixes punctuation, strips filler words (`um`, `uh`), and resolves self-corrections.
  - **Bilingual EN-KR** — Natural Korean + English code-switching that keeps English tech/product terms intact inside Korean sentences.
  - **Coding** — Built for talking to Claude Code, Cursor, and terminals: preserves `camelCase`, `snake_case`, file paths, and CLI flags (`--universal`, `-rf`).
- **Caps Lock Hold-to-Talk (`CGEventTap`):** Hold Caps Lock (or Right Option ⌥, Fn/Globe, Left Option, Right Command, Right Control) from any app. Caps Lock state is automatically cleared on release so typing stays lowercase.
- **Automatic 429 & Cleanup Fallback Chain:** If `whisper-large-v3-turbo` hits a rate limit, automatically retries with `whisper-large-v3`. If the primary cleanup model (`qwen/qwen3.8-27b`) fails, falls back to `openai/gpt-oss-20b`, then raw transcript — dictation never drops your words.
- **Clipboard-Safe Paste:** Saves your clipboard, pastes cleaned text via `Cmd+V`, and restores your original clipboard ~150ms later.
- **Tiny & Native:** Pure Swift + AppKit/SwiftUI (`LSUIElement` menu-bar app) with a non-activating floating audio pill and optional iCloud Drive config sync.

---

## Quick Install (DMG)

1. Download **`DictationApp.dmg`** from [GitHub Releases](../../releases/latest).
2. Open the `.dmg` and drag **Dictation App** into **Applications**.
3. Launch **Dictation App** — the **60-Second Setup Wizard** will walk you through adding your free Groq API key and macOS permissions.

> **macOS Gatekeeper Note (Unsigned Open-Source Build):**
> Because this open-source release is ad-hoc signed rather than notarized with a paid Apple Developer certificate, macOS may show *"DictationApp cannot be opened"* or *"unidentified developer"* on first launch.
>
> **Fix (pick either):**
> - **Terminal:** `xattr -cr /Applications/DictationApp.app` then open the app normally, **or**
> - **Finder:** Right-click `DictationApp.app` → **Open** → **Open** (or allow it in **System Settings → Privacy & Security**).

---

## Build From Source

### Requirements
- macOS 14.0+ (Sonoma / Sequoia)
- Swift 5.10+ / Xcode Command Line Tools (`xcode-select --install`)
- A free [Groq API key](https://console.groq.com/keys)

### Build `.app` Bundle

```bash
./scripts/build_app.sh
open dist/DictationApp.app
```

Build a Universal binary (`arm64` + `x86_64`):

```bash
./scripts/build_app.sh --universal
```

### Package `.dmg` for Release

```bash
./scripts/package_dmg.sh            # current arch
./scripts/package_dmg.sh --universal # universal arm64 + x86_64
```

Produces `dist/DictationApp.dmg` (with `/Applications` symlink) and prints its `SHA256` checksum for GitHub Releases / Homebrew Cask.

### Run Directly via SwiftPM (Development)

```bash
export GROQ_API_KEY="gsk_your_key_here"
swift run DictationApp
```

### Run Unit Tests

```bash
swift test
```

---

## Permissions

Dictation App requires three macOS permissions (guided in the Setup Wizard and **Settings → Permissions**):

1. **Microphone** — Captures 16kHz mono PCM audio while holding your hotkey.
2. **Input Monitoring** — Detects your global hold-to-talk modifier key across apps.
3. **Accessibility** — Pastes cleaned text into your active app via `Cmd+V`.

> **Caps Lock Tip:** Works best when **System Settings → Keyboard → Keyboard Shortcuts → Modifier Keys** keeps Caps Lock set to **Caps Lock**. If you remap Caps Lock to Escape or Control, pick **Right Option ⌥** or **Fn / Globe** in Settings.

---

## Configuration

Stored locally at `~/.config/dictation-app/config.json` (`0600` permissions), with automatic `GROQ_API_KEY` environment variable fallback and optional iCloud Drive sync (`~/Library/Mobile Documents/com~apple~CloudDocs/DictationApp/config.json`).

---

## Architecture

- `Sources/DictationCore/` — Core library (`ConfigStore`, `PromptBuilder`, `WAVEncoder`, `AudioRecorder`, `HotkeyListener`, `GroqClient`, `PermissionsManager`, `ClipboardPaster`, `DictationCoordinator`).
- `Sources/DictationApp/` — Native menu-bar app (`AppDelegate`, `OnboardingView`, `RecordingIndicatorPanel`, `SettingsView`, `SettingsWindowController`).
- `Tests/DictationCoreTests/` — Fast unit tests for WAV encoding, config/presets, prompt builder, hotkey listener, and Groq client fallbacks.
- `scripts/` — `build_app.sh` (`.app` bundle) and `package_dmg.sh` (`.dmg` + SHA256).

## License

[MIT](LICENSE)
