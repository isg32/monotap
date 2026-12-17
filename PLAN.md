
# A quiet keyboard with frets

The LineageOS keyboard’s layouts and timings, drawn in Flutter, with BlackBerry 10’s best ideas: rows split by frets and swipes across the whole keyboard. It types, does emoji and keeps a clipboard. Nothing else.

## How it is built

Flutter cannot be a keyboard on its own, so a small Kotlin layer does the Android part. That layer is the first thing to prove.

| Part | Written in | Its job |
|---|---|---|
| Keyboard service | Kotlin | Android requires a native InputMethodService. It receives the field type, inserts text, moves the cursor and reads the clipboard. |
| Bridge | Pigeon | Typed messages. Flutter sends “insert a”; Kotlin sends “email field, enter means Next”. |
| Keyboard screen | Flutter | Every key, page, swipe and popup. One painter draws all keys, so a press never rebuilds the whole keyboard. |
| Settings app | Flutter | Setup and settings. Both sides read the same saved settings. |
| Layouts | JSON | Converted from the LineageOS layout files, under Apache 2.0. Adding a layout needs no code. |

## What comes from where

BlackBerry’s flick typing depends on predicting words, which you asked to remove. Upward swipes stay free in case you want it later.

| Feature | Source | Decision |
|---|---|---|
| Key order, symbols, long-press characters | LineageOS | Keep |
| Long press 300 ms, delete repeat 400 then 50 ms | LineageOS | Keep |
| Slide on space to move the cursor | LineageOS | Keep |
| Paste chip with code detection | LineageOS | Keep |
| Frets, full-width rows, capital letters on keys | BlackBerry 10 | Adapt, with our own colours and lit frets |
| Swipe left deletes a word, swipe down opens symbols | BlackBerry 10 | Keep |
| Enter key that says Next, Done or Go | Your reference | Keep |
| Clipboard history with pins | New | Add |
| Suggestions, autocorrect, personal dictionary | Both | Remove |
| Swipe typing, voice, stickers, GIFs, accounts, sync, usage logging | LineageOS and others | Remove |
| Flicking predicted words up | BlackBerry 10 | Leave out; it needs prediction |

## Build order

| Step | Build | Finished when |
|---|---|---|
| 1. Prove it | Kotlin service with one Flutter key | “a” types into WhatsApp, Chrome and Settings search; opening speed and lag are measured |
| 2. Typing | Letters, shift, caps, symbols, delete, enter | You can write a full message with two fast thumbs and lose no letters |
| 3. Swipes | Delete word, undo, symbols, cursor, hide | Ten minutes of normal typing triggers no accidental swipe |
| 4. Fields | Email, web, number, phone, password | Each opens the right keyboard, and enter says the right thing |
| 5. Emoji | Groups, recent, skin tones | No empty boxes on your oldest test phone |
| 6. Clipboard | Chip, history, pins, clearing | Password and sensitive text never appear in saved history |
| 7. Finish | Themes, settings, setup, landscape, TalkBack | You use it as your only keyboard for a week |

## Limits to hit

These are goals I set, not measurements. Flutter’s own guide puts engine start at several hundred milliseconds, so step 1 decides whether the rest goes ahead as planned.

| Check | Target | If it misses |
|---|---|---|
| Key press to letter on screen | Under 50 ms | Move drawing of the letters page to Kotlin |
| Opening after the first time | Under 150 ms | Keep the Flutter engine alive between uses |
| First opening after restart | Under 1 second | Start the engine when the service starts |
| Memory while typing | Under 120 MB | Load emoji and clipboard only when opened |
| Missed taps in fast typing | None in 500 letters | Use raw touch events, one per finger |

## Privacy rules

- Internet permission is in the release build for one reason: About's "Check for updates" (OTA from GitHub Releases), run only when tapped. The keyboard service never uses the network. CI fails the release if any permission beyond INTERNET, REQUEST_INSTALL_PACKAGES and UPDATE_PACKAGES_WITHOUT_USER_ACTION appears.
- Never save anything typed. Only clipboard history and recent emoji are stored, on the phone.
- Skip history in password fields, in private-browsing fields and for text marked sensitive.
- Leave this app’s data out of cloud backup.
- Keep the stock keyboard installed. It is the fallback before the first unlock after a restart.


# Screen behaviour

## Letters (`design/screens/Letters.png`)

- Every row fills the full width, so A and L get wider keys.
- Frets between rows give your thumbs a little slack.
- Letters always show as capitals; the shift key tells you the case.
- Clipboard and emoji sit on the top strip. No suggestions, no autocorrect.

## Shift, one letter (`design/screens/Shift.png`)

- Tap shift: the arrow fills and the fret above it lights up.
- Turns off after one letter.
- Comes on by itself at the start of a sentence, if the app asks.

## Caps lock (`design/screens/CapsLock.png`)

- Double tap shift, or hold it for 1.2 seconds.
- The whole fret lights, so you notice before typing a line in capitals.
- Tap shift once to leave.

## Numbers and symbols (`design/screens/Symbols.png`)

- Swipe down on the letters, or tap ?123.
- ₹ comes first for Indian English.
- Swipe down again, or tap =\<, for the second page.
- A symbol followed by space returns to letters.

## More symbols (`design/screens/MoreSymbols.png`)

- Swipe down once more to return to letters.
- Comma and full stop become < and >.
- Hold = for ≠ ≈ ∞, hold ^ for arrows.

## Number row on (`design/screens/NumberRow.png`)

- Optional, off by default.
- Five shorter rows; the keyboard grows by only 18 dp.

## Email (`design/screens/Email.png`)

- Comma becomes @, with .com beside it.
- Enter says what it does: Next, Done, Go, Search or Send.
- No automatic capitals.

## Web address (`design/screens/Url.png`)

- Comma becomes /.
- Hold .com for other endings.
- No automatic capitals, no double-space full stop.

## Password (`design/screens/Password.png`)

- Number row on by default here.
- Letter previews are off.
- Emoji and clipboard history are hidden; nothing is saved.
- Hold the comma to paste from a password manager.

## Number (`design/screens/Number.png`)

- Three wide digit columns and one for actions.
- Hold - for +.
- Date and time fields swap in / and :

## Phone (`design/screens/Phone.png`)

- Same grid, with letters beside the digits.
- Hold 0 for +.
- * # ( opens Pause, Wait, brackets and *.

## Swipe left to delete a word (`design/screens/SwipeDelete.png`)

- Start anywhere on the letters; one swipe removes one word.
- Needs about 48 dp of sideways travel, so normal taps are safe.
- Swipe right within 4 seconds to bring the word back.

## Swipe down for symbols (`design/screens/SwipeDown.png`)

- Letters, then symbols, then more symbols, then letters.
- Use any part of the keyboard.
- Two fingers down hides the keyboard.

## Key preview (`design/screens/KeyPreview.png`)

- Shows the letter above your finger, in its real case.
- Appears in 17 ms and lingers for 70 ms.
- The letter is typed on lift, so you can slide to fix a miss.

## Hold a letter for more (`design/screens/LongPress.png`)

- Opens after 300 ms; you can choose 100 to 700 ms.
- Slide to a character and lift to type it.
- The top row also holds digits, 1 to 0.

## Hold the full stop or comma (`design/screens/Punctuation.png`)

- Full stop: sixteen marks, in the LineageOS order.
- Comma: keyboard settings, and paste.
- Three small dots mark keys that open like this.

## Slide on space to move the cursor (`design/screens/SpaceSlide.png`)

- Hold space for 300 ms, then slide left or right.
- One character for every 10 dp.
- Letters fade and the fret lights while you move.

## Emoji (`design/screens/Emoji.png`)

- Same height as the letters, so nothing jumps.
- Eight per row. Tap a tab or swipe sideways to change group.
- Stays open while you add several; ABC goes back.
- No stickers and no GIFs to hit by accident.

## Recent emoji (`design/screens/EmojiRecent.png`)

- The first tab, filled by what you use, newest first.
- Stored only on the phone.

## Skin tones (`design/screens/EmojiSkin.png`)

- Hold an emoji to see its variants.
- The last one you picked becomes the default for that emoji.

## Nothing used yet (`design/screens/EmojiEmpty.png`)

- Shown if you open Recent before using any emoji.
- Emoji your Android version cannot draw are left out.

## Paste chip (`design/screens/PasteChip.png`)

- Offers text copied in the last 3 minutes. Tap to paste.
- If the text holds a 4 to 8 digit code, it offers just the code.
- Disappears once used.

## Clipboard history (`design/screens/Clipboard.png`)

- Opens from the clipboard button on the strip.
- Last 20 copies, newest first, pinned on top.
- Tap a card to paste. ABC goes back.
- New for this keyboard: LineageOS only has the chip.

## Hold a card (`design/screens/ClipboardHold.png`)

- Pin keeps it out of automatic clearing.
- Delete removes it, with Undo for 5 seconds.

## Private text (`design/screens/ClipboardHidden.png`)

- Text an app marks as sensitive shows as dots.
- You can paste it, but it is never written to history.
- Gone when the clipboard changes or the phone locks.

## Nothing copied (`design/screens/ClipboardEmpty.png`)

- The first-time state, and after clearing everything.

## Clear all (`design/screens/ClipboardCleared.png`)

- The bin clears everything except pinned cards.
- Undo stays for 5 seconds.

## Charcoal (`design/screens/ThemeDark.png`)

- The main look: charcoal keys, black function keys, steel frets.
- Green only ever means "this is on".

## Paper (`design/screens/ThemeLight.png`)

- The same structure on light grey.
- Automatic follows the phone between Charcoal and Paper.

## Black (`design/screens/ThemeBlack.png`)

- Pure black behind every key; only frets and letters are lit.
- Saves battery on OLED screens.

## Wallpaper (`design/screens/ThemeWallpaper.png`)

- Tints keys, frets and highlights from your wallpaper, on Android 12 and later.
- Blue here is an example.

## Landscape (`design/screens/Landscape.png`)

- Same keys, shorter rows, 224 dp in all.
- The app stays visible above; no full-screen text box.
