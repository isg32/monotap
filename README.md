# Fret keyboard

An Android keyboard: a Kotlin `InputMethodService` hosting a Flutter UI, joined by Pigeon.
Read `PLAN.md` for the design and `CLAUDE.md` for the working rules.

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
| `android/.../FretImeService.kt` | The keyboard service: text, clipboard, feedback |
| `android/.../Stores.kt` | Settings, recent emoji, clipboard history (in `noBackupFilesDir`) |

## Licence notice

Layout data and several icons come from the LineageOS Android keyboard (Apache 2.0).
The notice is in `assets/licenses/LINEAGEOS_NOTICE` and shows under Settings, Open source licences.
