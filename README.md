<div align="center">

<img src="assets/icon/icon.png" alt="Monotap: a keyboard in perspective with an m on the front key" width="120">

# Monotap

**A quiet Android keyboard with frets. No suggestions, no tracking, nothing but typing.**

![Release](https://img.shields.io/github/v/release/isg32/monotap?style=flat-square&color=111111&label=release)
![Flutter](https://img.shields.io/badge/Flutter-3.47-111111?style=flat-square&logo=flutter&logoColor=white)
![Android](https://img.shields.io/badge/Android-10%2B-111111?style=flat-square&logo=android&logoColor=white)
![Network](https://img.shields.io/badge/network-update%20check%20only-111111?style=flat-square)

</div>

<p align="center">
  <img src="docs/screenshots/keyboard-letters.png" alt="Monotap's letter keys: a clipboard button and an emoji button on the strip, four rows of keys, and a gap above the system bar" width="100%">
</p>

---

## Why Monotap

Most keyboards want to be an assistant: suggestions, autocorrect, swipe typing, voice, stickers, GIFs, an account. Monotap
is the opposite. It types what you press, on keys that are easy to hit, and it keeps its hands off your text.

### Principles

| Principle | What it means in practice |
| --- | --- |
| **Just keys** | No suggestions, autocorrect, swipe typing, voice, stickers or GIFs. Never. |
| **Private by construction** | What you type is never logged or stored. The keyboard service and its UI never use the network. The only time the app goes online is when you tap *Check for updates* in About. |
| **Clipboard that behaves** | Text copied from a password field, or marked sensitive, is never saved and never offered. |
| **Fast and light** | One painter draws every key; each finger is tracked on its own, so two thumbs never trip over each other. |

Monotap is a personal, sideloaded app, not distributed through the Play Store.

## Features

| Area | What it does |
| --- | --- |
| **Letters** | The familiar layout from the Android keyboard, with long-press for accents and symbols, one-shot shift, caps lock (double tap or hold) and automatic capitals after a full stop. |
| **Typing help that is not guessing** | Double space types a full stop, a delete key that repeats when held, and an Enter key that becomes Next, Go, Search or Done as the app asks. |
| **Gestures** | Swipe left on the keyboard to delete a word (swipe right brings it back); swipe down on a key for the symbols page; slide on the space bar to move the cursor. |
| **Field types** | Email (`@` and `.com`), URL (`/` and `.com`), number, phone and password fields get their own layouts. Password fields add the number row and hide the clipboard and emoji buttons. |
| **Emoji** | Every emoji from Unicode's data, in groups, with skin tones on long press and a Recent tab. |
| **Clipboard** | A paste chip for what you just copied, and a history page with pinning, a few minutes of undo, and automatic clearing. |
| **Height** | Short, Medium or Tall, in Settings. |
| **Themes** | Automatic, Charcoal, Paper, Black or Wallpaper colours. |
| **Touch** | Vibration, key sound and key preview, each optional. |
| **Accessibility** | TalkBack reads every key. |
| **Updates** | *Settings > About > Check for updates* reads the latest GitHub release, downloads it, checks its size, SHA-256 and signer, and hands it to Android. Only when you tap. |

## Screenshots

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/keyboard-chip.png" alt="The paste chip on the strip, showing the text you just copied"></td>
    <td width="50%"><img src="docs/screenshots/keyboard-longpress.png" alt="Long press on E: the number 3 and the accents é è ê ë ē"></td>
  </tr>
  <tr>
    <td align="center"><sub>Paste chip for what you just copied</sub></td>
    <td align="center"><sub>Long press for accents and numbers</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/screenshots/keyboard-symbols.png" alt="The symbols page"></td>
    <td width="50%"><img src="docs/screenshots/keyboard-emoji.png" alt="The emoji page with its group tabs"></td>
  </tr>
  <tr>
    <td align="center"><sub>Swipe down on a key for symbols</sub></td>
    <td align="center"><sub>Emoji, with groups and a Recent tab</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/screenshots/keyboard-clipboard.png" alt="The clipboard page with one saved clip"></td>
    <td width="50%"><img src="docs/screenshots/keyboard-email.png" alt="The email layout with @ and .com keys and a Next key"></td>
  </tr>
  <tr>
    <td align="center"><sub>Clipboard history</sub></td>
    <td align="center"><sub>Email fields get @ and .com</sub></td>
  </tr>
</table>

<p align="center">
  <img src="docs/screenshots/keyboard-number.png" alt="The number pad" width="50%">
</p>
<p align="center"><sub>Number fields get a number pad</sub></p>

---

## Install

1. Download `app-arm64-v8a-release.apk` from the [latest release](https://github.com/isg32/monotap/releases/latest) (most phones) and install it.
2. Open Monotap and follow Setup: turn the keyboard on, then pick it as the active one.
3. Later, update from *Settings > About > Check for updates*.

## Architecture

Monotap is a Kotlin `InputMethodService` hosting a Flutter UI, joined by Pigeon. A separate Flutter entry point runs the
settings app.

```mermaid
flowchart TB
    subgraph IME["Keyboard (the IME service)"]
        service["MonotapImeService.kt: text, clipboard, haptics, sound"]
        stores["Stores.kt: settings, recent emoji, clipboard history"]
    end
    subgraph Dart["Flutter UI (keyboardMain)"]
        listener["Listener: one tracked finger per pointer"]
        controller["KeyboardController: gestures, pages, popups (pure Dart)"]
        painter["One CustomPainter draws every key"]
    end
    subgraph App["Settings app (main)"]
        screens["Setup, Settings, About"]
        updater["Updater: tap to check GitHub Releases"]
    end
    listener --> controller --> painter
    controller <-->|Pigeon| service --> stores
    screens <-->|Pigeon| stores
    updater -->|PackageInstaller| service
```

**Why it is built this way.**

- The controller is plain Dart with no widgets, so gestures, pages, popups and the clipboard are unit tested with a fake host.
- Keys type on lift, and when two fingers are down the older one is released first, so fast two-thumb typing keeps its order.
- Layouts, sizes, colours and long-press characters come from `design/spec.json` and `layouts/en_US.json`, turned into Dart by `tool/gen_spec.py`.
- The sensitive-clip rule lives on the Kotlin side: those clips stay in memory only and never reach `clipboard.json`.

### Tested

- **Unit tests** for the controller (gestures, shift states, two-thumb ordering), panels (emoji, clipboard), layouts, height modes and the update parser.
- **A render test** that draws key states to PNGs.
- **An adb end-to-end suite** (`tool/e2e.py`, 33 checks) that drives a real phone: typing, shift, swipes, space slide, every field type and its action key, emoji, clipboard, and that a sensitive clip is never written.

## Build and test

```
flutter pub get
flutter analyze
flutter test                       # controller, gestures, layouts, emoji, clipboard
flutter test test/render --update-goldens   # draws key states to test/render/out/*.png
flutter build apk --debug
flutter install                    # needs a phone with USB debugging on
```

Then turn the keyboard on in Settings, or open the app and follow Setup.

## Where things are

| Path | What |
|---|---|
| `pigeons/keyboard.dart` | The bridge. Regenerate with `dart run pigeon --input pigeons/keyboard.dart` |
| `design/spec.json`, `layouts/en_US.json` | Sizes, colours, rows, long-press data. `python3 -I tool/gen_spec.py` turns them into `lib/core/spec.g.dart` |
| `tool/gen_emoji.py` | Builds `assets/emoji/emoji.json` from Unicode's `emoji-test.txt` |
| `lib/core/` | Layouts and the keyboard state machine. No widgets, so it is testable |
| `lib/ui/` | One painter draws every key; a `Listener` tracks each finger |
| `lib/keyboard/keyboard_main.dart` | Entry point the IME service runs |
| `lib/app/` | Setup, settings and the "Try the keyboard" page |
| `android/.../MonotapImeService.kt` | The keyboard service: text, clipboard, feedback |
| `android/.../Stores.kt` | Settings, recent emoji, clipboard history (in `noBackupFilesDir`) |

## Licence notice

Layout data and several icons come from the LineageOS Android keyboard (Apache 2.0).
The notice is in `assets/licenses/LINEAGEOS_NOTICE` and shows under Settings, Open source licences.

## Releases and updates

- Every push to `main` runs `.github/workflows/release.yml`: analyse, test, build signed APKs (one per ABI),
  check the manifest's permissions, and publish a GitHub release with an `update.json`.
- **Bump `version:` in `pubspec.yaml` on every push**, or the release is refused (the versionCode must go up).
- Secrets (environment `deployment`): `MONOTAP_KEYSTORE_BASE64` (`base64 -w0 release-key.jks`),
  `MONOTAP_KEYSTORE_PASSWORD`, `MONOTAP_KEY_PASSWORD`, optional `MONOTAP_KEY_ALIAS` (default `upload`).
- Local signed build: copy `.env.example` to `.env`, fill it in, run `./build_signed.sh`.
- OTA: Settings > About > Check for updates reads the latest release's `update.json`, downloads the APK, checks
  size, SHA-256 and that it is signed by the same key, then hands it to Android. Only when tapped.
  A copy signed with a different key (e.g. a debug build) cannot update itself; install a release APK once.
