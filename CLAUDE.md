# Monotap

An Android keyboard (IME). Kotlin `InputMethodService` hosting a Flutter UI, with Pigeon between them.

Read before coding:
- `PLAN.md`: architecture, build order, limits, privacy rules, and how every screen behaves.
- `design/spec.json`: exact colours, sizes, timings, rows, long-press characters and icon paths. Use these values; do not guess from pictures.
- `design/screens/*.png`: what each screen must look like.
- `design/html/Main.dc.html`: reference logic for taps, swipes, long press and cursor sliding, in its script block. Port the behaviour, not the code.

Rules:
- Work one build step at a time. Do not start the next until its "Finished when" check passes on a real phone.
- Step 1 is only a Kotlin service hosting one Flutter key that types "a". Measure opening time, key lag and memory. If it misses the limits, stop and discuss.
- Handle touches with raw pointer events (`Listener`), tracking each finger separately.
- No suggestions, autocorrect, swipe typing, voice, stickers or GIFs.
- `INTERNET` is allowed in the release manifest only for the tap-to-run update check in About (`lib/app/updater.dart`). The keyboard service and its Flutter entrypoint (`keyboardMain`) must never use the network, and nothing runs in the background. CI rejects any other permission. Never log or store typed text.
- Never save clipboard text from password fields or text marked sensitive.

Layout data and several icons come from the LineageOS/Android keyboard (Apache 2.0). Keep the licence notice in the app.
