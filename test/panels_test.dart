import 'dart:io';
import 'dart:ui';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fret_keyboard/app/fake_host.dart';
import 'package:fret_keyboard/bridge/keyboard_api.g.dart';
import 'package:fret_keyboard/core/controller.dart';
import 'package:fret_keyboard/core/layout.dart';

Settings _s() => Settings(
      autoCaps: true, numberRow: false, numberRowPasswords: true, cornerMarks: false,
      doubleSpacePeriod: true, swipeDeleteWord: true, swipeDownSymbols: true,
      twoFingerHide: true, spaceSlide: true, vibrate: false, sound: false, preview: true,
      longPressMs: 300, pasteChip: true, keepHistory: true, clearAutomatically: false,
      clearAfterMinutes: 60, theme: ThemeChoice.charcoal, heightPercent: 100,
    );

final _env = Environment(isNight: true, isLandscape: false, sdkInt: 34, wallpaperColors: []);

Future<(FakeHost, KeyboardController)> _rig() async {
  final host = FakeHost(settings: _s(), env: _env);
  final c = KeyboardController(
    host: host,
    field: host.field,
    settings: _s(),
    env: _env,
    loadEmojiJson: () async => File('assets/emoji/emoji.json').readAsString(),
  );
  c.setWidth(390);
  return (host, c);
}

void main() {
  test('emoji page: opens on Smileys when nothing is recent, tap types, recent fills', () async {
    final (host, c) = await _rig();
    c.showPage(KeyboardPage.emoji);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(c.emojiReady, isTrue);
    expect(c.emojiTab, 1);
    expect(c.emojiList.length, greaterThan(100));
    final first = c.emojiList.first.base;
    final cell = Offset(390 / 16, c.contentTop + 21);
    c.pointerDown(1, cell);
    c.pointerUp(1, cell);
    expect(host.text, first);
    expect(host.emoji.recent.first, first);
  });

  test('emoji: swipe sideways changes group, drag scrolls', () async {
    final (_, c) = await _rig();
    c.showPage(KeyboardPage.emoji);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final p = Offset(200, c.contentTop + 80);
    c.pointerDown(1, p);
    c.pointerUp(1, p.translate(-80, 3));
    expect(c.emojiTab, 2);
    c.pointerDown(2, p);
    c.pointerMove(2, p.translate(0, -90));
    c.pointerUp(2, p.translate(0, -90));
    expect(c.emojiScroll, greaterThan(50));
  });

  test('emoji tab bar: tapping the 4th icon opens that group', () async {
    final (_, c) = await _rig();
    c.showPage(KeyboardPage.emoji);
    final p = Offset(390 / 9 * 3.5, 20);
    c.pointerDown(1, p);
    c.pointerUp(1, p);
    expect(c.emojiTab, 3);
  });

  test('skin tone: hold shows variants, the pick becomes the default', () async {
    final (host, c) = await _rig();
    c.showPage(KeyboardPage.emoji);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final idx = c.emojiList.indexWhere((e) => e.variants.isNotEmpty);
    expect(idx, greaterThanOrEqualTo(0));
    // Bring that row into view with a drag, then hold it.
    final row = idx ~/ 8;
    c.pointerDown(9, Offset(200, c.contentTop + 100));
    c.pointerMove(9, Offset(200, c.contentTop + 100 - row * 42.0));
    c.pointerUp(9, Offset(200, c.contentTop + 100 - row * 42.0));
    final y = c.contentTop + row * 42.0 - c.emojiScroll + 21;
    final p = Offset((idx % 8) * 390 / 8 + 390 / 16, y);
    c.pointerDown(1, p);
    await Future<void>.delayed(const Duration(milliseconds: 380));
    final q = c.popup!;
    expect(q.items.length, greaterThan(2));
    final target = Offset(q.rect.left + q.cell * 2.5, q.rect.center.dy);
    c.pointerMove(1, target);
    c.pointerUp(1, target);
    final chosen = q.items[2].commit!;
    expect(host.text, chosen);
    expect(c.skins[q.items[2].label], chosen);
  });

  test('clipboard: cards paste on tap, hold opens Pin/Delete, delete has undo', () async {
    final (host, c) = await _rig();
    c.showPage(KeyboardPage.clipboard);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(c.clips.length, 2);
    final card = c.clipCardRect(0).center;
    c.pointerDown(1, card);
    c.pointerUp(1, card);
    expect(host.text, c.clips.first.text);

    fakeAsync((fa) {
      final p = c.clipCardRect(1).center;
      c.pointerDown(2, p);
      fa.elapse(const Duration(milliseconds: 350));
      expect(c.clipMenu, isNotNull);
      c.pointerUp(2, p);
      final del = c.clipMenu!.deleteRect.center;
      c.pointerDown(3, del);
      c.pointerUp(3, del);
      expect(c.undoMessage, 'Deleted');
      expect(c.clips.length, 1);
    });
  });

  test('clipboard: bin clears everything except pinned, with undo', () async {
    final (host, c) = await _rig();
    c.showPage(KeyboardPage.clipboard);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    c.pointerDown(1, const Offset(360, 20));
    c.pointerUp(1, const Offset(360, 20));
    expect(host.clips.length, 1);
    expect(host.clips.single.pinned, isTrue);
    expect(c.undoMessage, '1 item cleared. Pinned kept.');
  });
}
