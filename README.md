<p align="center">
  <img src="assets/hero-banner.png" alt="Wren: Hold Caps Lock. Talk. Wren types." width="100%" />
</p>

# Wren

> Formerly **CapsFlow**. Version 1.1.0 renamed the app; your settings move over by themselves. Version 1.2.0 adds the Home window and dictation history.

**Hold Caps Lock. Talk. Wren types.** The $0/mo open-source Wispr Flow alternative for macOS.

Native Swift menu-bar AI dictation with **zero third-party dependencies** and **0 MB local model RAM**, built as a Universal binary for both **Apple Silicon** and **Intel Macs** (macOS 14+). **Hold Caps Lock ⇪** for quick dictation or **double-tap Caps Lock ⇪** for Hands-Free mode — your voice is transcribed with Groq Whisper, cleaned up with an LLM, and pasted straight into your cursor without clobbering your clipboard.

---

## Why Wren?

- **Fast on any Mac, including Intel:** Transcription runs on Groq, not on your Mac. In one test on a 2018 Intel Core i3 Mac, Groq returned a 10-second clip in about 0.4 s. Whisper large-v3-turbo running locally on the same Mac took about 40 s. That was one machine and clean synthetic speech, so treat it as a rough guide. Apple Silicon Macs run local models much faster, so the gap there is smaller.
- **Home and History:** A native window shows how many words you dictated, time saved, your day streak, and a searchable history. History stays on your Mac in `~/.config/wren/history.json`.
- **$0/mo BYOK (Bring Your Own Key):** Connects directly to [Groq](https://console.groq.com/keys) (generous free tier). No subscriptions, no Electron bloat, 0 MB local model RAM.
- **Hold-to-Talk & Double-Tap Hands-Free Mode:**
  - **Hold-to-Talk:** Press & hold **Caps Lock ⇪** (>0.25s) → speak → release to transcribe & paste.
  - **Double-Tap Hands-Free:** Double-tap **Caps Lock ⇪** (two quick taps within 0.4s) to lock recording hands-free without holding any key. Tap the hotkey again or click **Stop** on the floating pill to transcribe & paste, or press **Esc** / click **✕** to cancel without pasting.
  - Supports Caps Lock (with automatic lock-state reset), Right Option ⌥, Fn / Globe 🌐, Left Option, Right Command, and Right Control.
- **60-Second Onboarding Wizard:** Guided first-launch setup — get a free Groq key, verify it with one click, grant the 3 macOS permissions with live status checks (Input Monitoring has its own page, because it needs a restart), and test dictation immediately.
- **4 Built-in Modes (Clean, Message, Email, Coding):** Switch anytime from the menu bar or Settings:
  - **Clean** — Everyday dictation: fixes punctuation, strips filler words (`um`, `uh`), and resolves self-corrections.
  - **Coding** — Built for talking to Claude Code, Cursor, and terminals: preserves `camelCase`, `snake_case`, file paths, and CLI flags (`--universal`, `-rf`).
- **Automatic 429 & Cleanup Fallback Chain:** If `whisper-large-v3-turbo` hits a rate limit, automatically retries with `whisper-large-v3`. If the primary cleanup model (`qwen/qwen3.8-27b`) fails, falls back to `openai/gpt-oss-20b`, then raw transcript — dictation never drops your words.
- **Clipboard-Safe Paste:** Saves your clipboard, pastes cleaned text via `Cmd+V`, and restores your original clipboard ~150ms later.
- **Tiny & Native:** Pure Swift + AppKit/SwiftUI (`LSUIElement` menu-bar app) with a non-activating floating audio pill and optional iCloud Drive config sync.

---

## Quick Install (DMG)

1. Download **`Wren.dmg`** from [GitHub Releases](../../releases/latest).
2. Open the `.dmg` and drag **Wren** into **Applications**.
3. Launch **Wren** — the **60-Second Setup Wizard** will walk you through adding your free Groq API key and macOS permissions.

> **macOS Gatekeeper Note (Unsigned Open-Source Build):**
> Because this open-source release is ad-hoc signed rather than notarized with a paid Apple Developer certificate, macOS may show *"Wren cannot be opened"* or *"unidentified developer"* on first launch.
>
> **Fix (pick either):**
> - **System Settings:** Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to Wren (macOS 15 and later). On macOS 14, right-click `Wren.app` → **Open** → **Open**.
> - **Terminal:** `xattr -cr /Applications/Wren.app` then open the app normally.

> **Input Monitoring:** macOS applies this permission only to apps that start afterward, so Wren asks you to restart it once. If Wren is missing from the Input Monitoring list, click **+**, choose Wren in Applications, and switch it on. The setup wizard shows these steps.

---

## Build From Source

### Requirements
- macOS 14.0+ (Sonoma / Sequoia)
- Swift 5.10+ / Xcode Command Line Tools (`xcode-select --install`)
- A free [Groq API key](https://console.groq.com/keys)

### Build `.app` Bundle

```bash
./scripts/build_app.sh              # current arch
./scripts/build_app.sh --universal  # universal arm64 + x86_64
open dist/Wren.app
```

### Package `.dmg` for Release

```bash
./scripts/package_dmg.sh            # builds universal arm64 + x86_64 by default
```

Produces `dist/Wren.dmg` (with `/Applications` symlink) and prints its `SHA256` checksum for GitHub Releases / Homebrew Cask.

### Google sign-in (optional)

Sign-in is optional and never needed for dictation. To include it in your own build, create a Google Cloud OAuth client of type **Desktop app**, then either export `WREN_GOOGLE_CLIENT_ID` and `WREN_GOOGLE_CLIENT_SECRET` before running `build_app.sh`, or save `{"clientID": "...", "clientSecret": "..."}` in `~/.config/wren/google_oauth.json`. The values go into that build's `Info.plist` and are never written to the repository. Without them, the Sign in button stays off.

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

Wren requires three macOS permissions (guided in the Setup Wizard and **Settings → Permissions**):

1. **Microphone** — Captures 16kHz mono PCM audio while dictating.
2. **Input Monitoring** — Detects your global hotkey (hold-to-talk, double-tap Hands-Free, and Esc cancel) across apps.
3. **Accessibility** — Pastes cleaned text into your active app via `Cmd+V`.

> **Caps Lock Tip:** Works best when **System Settings → Keyboard → Keyboard Shortcuts → Modifier Keys** keeps Caps Lock set to **Caps Lock**. If you remap Caps Lock to Escape or Control, pick **Right Option ⌥** or **Fn / Globe** in Settings.

---

## Configuration

Stored locally at `~/.config/wren/config.json` (`0600` permissions), with automatic migration from the CapsFlow location `~/.config/capsflow/config.json` and the older `~/.config/dictation-app/config.json`, `GROQ_API_KEY` environment variable fallback, and optional iCloud Drive sync (`~/Library/Mobile Documents/com~apple~CloudDocs/Wren/config.json`, which falls back to the CapsFlow folder on first launch).

---

## Architecture

- `Sources/DictationCore/` — Core library (`ConfigStore`, `PromptBuilder`, `WAVEncoder`, `AudioRecorder`, `HotkeyListener` + `HotkeyGestureStateMachine`, `GroqClient`, `PermissionsManager`, `ClipboardPaster`, `HistoryStore`, `DictationCoordinator`).
- `Sources/DictationApp/` — Native menu-bar app (`AppDelegate`, `OnboardingView`, `HomeView`, `InputMonitoringGuide`, `AccountStore`, `RecordingIndicatorPanel`, `SettingsView`, `SettingsWindowController`).
- `Tests/DictationCoreTests/` — Fast unit tests for WAV encoding, config/migration/presets, prompt builder, hold vs double-tap hotkey state machine, and Groq client fallbacks.
- `scripts/` — `build_app.sh` (`.app` bundle) and `package_dmg.sh` (Universal `.dmg` + SHA256).

## License

[MIT](LICENSE)
