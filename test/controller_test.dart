import 'dart:ui';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fret_keyboard/app/fake_host.dart';
import 'package:fret_keyboard/bridge/keyboard_api.g.dart';
import 'package:fret_keyboard/core/controller.dart';
import 'package:fret_keyboard/core/layout.dart';

Settings _settings({bool numberRow = false}) => Settings(
      autoCaps: true,
      numberRow: numberRow,
      numberRowPasswords: true,
      cornerMarks: false,
      doubleSpacePeriod: true,
      swipeDeleteWord: true,
      swipeDownSymbols: true,
      twoFingerHide: true,
      spaceSlide: true,
      vibrate: false,
      sound: false,
      preview: true,
      longPressMs: 300,
      pasteChip: true,
      keepHistory: true,
      clearAutomatically: false,
      clearAfterMinutes: 60,
      theme: ThemeChoice.charcoal,
      heightPercent: 100,
    );

final _env = Environment(isNight: true, isLandscape: false, sdkInt: 34, wallpaperColors: []);

FieldInfo _field(FieldKind k, {EnterAction e = EnterAction.newline, bool caps = false}) =>
    FieldInfo(kind: k, enter: e, autoCaps: caps, privateField: k == FieldKind.password, multiLine: false);

class _Rig {
  _Rig({FieldKind kind = FieldKind.text, Settings? settings, EnterAction enter = EnterAction.newline, bool caps = false}) {
    final s = settings ?? _settings();
    host = FakeHost(settings: s, env: _env);
    host.field = _field(kind, e: enter, caps: caps);
    c = KeyboardController(host: host, field: host.field, settings: s, env: _env, nowMs: () => now);
    c.setWidth(390);
  }
  late final FakeHost host;
  late final KeyboardController c;
  int now = 1000;
  int _id = 0;

  Offset key(String label, {int occurrence = 0}) {
    final all = [
      for (final r in c.geom.rows)
        for (final k in r.keys)
          if (k.def.label == label || k.def.output == label) k
    ];
    return all[occurrence].rect.center;
  }

  void tap(Offset p) {
    final id = _id++;
    c.pointerDown(id, p);
    c.pointerUp(id, p);
  }

  void type(String s) {
    for (final ch in s.split('')) {
      tap(key(ch.toUpperCase()));
    }
  }
}

void main() {
  main2();
  heightModes();
  test('letters are lower case, first letter follows shift', () {
    final r = _Rig(caps: true);
    expect(r.c.shift, 1);
    r.type('hi');
    expect(r.host.text, 'Hi');
    expect(r.c.shift, 0);
  });

  test('shift tap, double tap for caps lock, tap to leave', () {
    final r = _Rig();
    final shift = r.c.geom.rows[2].keys.first.rect.center;
    r.tap(shift);
    expect(r.c.shift, 1);
    r.now += 100;
    r.tap(shift);
    expect(r.c.shift, 2);
    r.type('ab');
    expect(r.host.text, 'AB');
    expect(r.c.shift, 2);
    r.now += 1000;
    r.tap(shift);
    expect(r.c.shift, 0);
  });

  test('holding shift for 1.2 s turns caps lock on', () {
    fakeAsync((fa) {
      final r = _Rig();
      final shift = r.c.geom.rows[2].keys.first.rect.center;
      r.c.pointerDown(1, shift);
      fa.elapse(const Duration(milliseconds: 1300));
      r.c.pointerUp(1, shift);
      expect(r.c.shift, 2);
    });
  });

  test('two thumbs: overlapping presses lose no letters', () {
    final r = _Rig();
    r.c.pointerDown(1, r.key('A'));
    r.c.pointerDown(2, r.key('L'));
    r.c.pointerUp(1, r.key('A'));
    r.c.pointerDown(3, r.key('S'));
    r.c.pointerUp(2, r.key('L'));
    r.c.pointerUp(3, r.key('S'));
    expect(r.host.text, 'als');
  });

  test('sliding to the next key before lifting types the key under the finger', () {
    final r = _Rig();
    r.c.pointerDown(1, r.key('F'));
    r.c.pointerMove(1, r.key('G'));
    r.c.pointerUp(1, r.key('G'));
    expect(r.host.text, 'g');
  });

  test('swipe left deletes a word, swipe right brings it back', () {
    final r = _Rig();
    r.host.text = 'see you tomorow';
    r.host.cursor = r.host.text.length;
    final p = r.key('G');
    r.c.pointerDown(1, p);
    r.c.pointerMove(1, p.translate(-60, 4));
    r.c.pointerUp(1, p.translate(-60, 4));
    expect(r.host.text, 'see you ');
    r.c.pointerDown(2, p);
    r.c.pointerUp(2, p.translate(60, 2));
    expect(r.host.text, 'see you tomorow');
  });

  test('a short slide is still a tap, never a swipe', () {
    final r = _Rig();
    r.host.text = 'abc def';
    r.host.cursor = 7;
    final p = r.key('G');
    r.c.pointerDown(1, p);
    r.c.pointerUp(1, p.translate(-28, 3));
    expect(r.host.text.length, 8);
  });

  test('swipe down cycles letters, symbols, more symbols, letters', () {
    final r = _Rig();
    final p = r.key('G');
    void down() {
      r.c.pointerDown(9, p);
      r.c.pointerUp(9, p.translate(2, 60));
    }

    down();
    expect(r.c.page, KeyboardPage.symbols);
    down();
    expect(r.c.page, KeyboardPage.moreSymbols);
    down();
    expect(r.c.page, KeyboardPage.letters);
    expect(r.host.text, '');
  });

  test('long press E opens accents, lift types the one under the finger', () {
    fakeAsync((fa) {
      final r = _Rig();
      final e = r.key('E');
      r.c.pointerDown(1, e);
      fa.elapse(const Duration(milliseconds: 350));
      expect(r.c.popup, isNotNull);
      final q = r.c.popup!;
      final target = Offset(q.rect.left + q.cell * 1.5, q.rect.center.dy);
      r.c.pointerMove(1, target);
      r.c.pointerUp(1, target);
      expect(r.host.text, 'é');
    });
  });

  test('full stop popup has sixteen marks', () {
    fakeAsync((fa) {
      final r = _Rig();
      r.c.pointerDown(1, r.key('.'));
      fa.elapse(const Duration(milliseconds: 350));
      expect(r.c.popup!.items.length, 16);
      r.c.pointerCancel(1);
    });
  });

  test('delete repeats after 400 ms every 50 ms', () {
    fakeAsync((fa) {
      final r = _Rig();
      r.host.text = 'abcdefghij';
      r.host.cursor = 10;
      final d = r.c.geom.rows[2].keys.last.rect.center;
      r.c.pointerDown(1, d);
      expect(r.host.text.length, 9);
      fa.elapse(const Duration(milliseconds: 400));
      fa.elapse(const Duration(milliseconds: 160));
      r.c.pointerUp(1, d);
      expect(r.host.text.length, lessThan(9 - 2));
    });
  });

  test('space slide moves the cursor one character per 10 dp', () {
    fakeAsync((fa) {
      final r = _Rig();
      r.host.text = 'hello world';
      r.host.cursor = 11;
      final space = [for (final k in r.c.geom.rows.last.keys) if (k.def.kind == KeyKind.space) k].first.rect.center;
      r.c.pointerDown(1, space);
      fa.elapse(const Duration(milliseconds: 350));
      expect(r.c.sliding, isTrue);
      r.c.pointerMove(1, space.translate(-35, 0));
      expect(r.host.cursor, 8);
      r.c.pointerUp(1, space.translate(-35, 0));
      expect(r.host.text, 'hello world'); // no space typed
    });
  });

  test('two fingers down hides the keyboard', () {
    final r = _Rig();
    final a = r.key('A');
    final b = r.key('L');
    r.c.pointerDown(1, a);
    r.c.pointerDown(2, b);
    r.c.pointerMove(1, a.translate(0, 60));
    r.c.pointerMove(2, b.translate(0, 60));
    expect(r.host.hides, 1);
    r.c.pointerUp(1, a.translate(0, 60));
    r.c.pointerUp(2, b.translate(0, 60));
    expect(r.host.text, '');
  });

  test('double space makes a full stop; symbol then space returns to letters', () {
    final r = _Rig();
    r.type('hi');
    final space = [for (final k in r.c.geom.rows.last.keys) if (k.def.kind == KeyKind.space) k].first.rect.center;
    r.tap(space);
    r.tap(space);
    expect(r.host.text, 'hi. ');
    r.c.showPage(KeyboardPage.symbols);
    r.tap(r.key('?'));
    r.tap([for (final k in r.c.geom.rows.last.keys) if (k.def.kind == KeyKind.space) k].first.rect.center);
    expect(r.c.page, KeyboardPage.letters);
  });

  group('field types', () {
    test('email: comma becomes @ and .com appears', () {
      final r = _Rig(kind: FieldKind.email, enter: EnterAction.next);
      final bottom = r.c.geom.rows.last.keys;
      expect(bottom.map((k) => k.def.label), containsAll(['@', '.com', 'Next']));
      r.tap(r.key('.com'));
      expect(r.host.text, '.com');
    });

    test('url: comma becomes /', () {
      final r = _Rig(kind: FieldKind.url, enter: EnterAction.go);
      expect(r.c.geom.rows.last.keys.map((k) => k.def.label), containsAll(['/', '.com', 'Go']));
    });

    test('password: number row on, no emoji or clipboard in the strip, no preview', () {
      final r = _Rig(kind: FieldKind.password, enter: EnterAction.done);
      expect(r.c.geom.rows.length, 5);
      expect(r.c.options.hasEmoji, isFalse);
      expect(r.c.options.hasClipboard, isFalse);
      expect(r.c.options.previewOn, isFalse);
      r.tap(const Offset(20, 20));
      r.tap(Offset(370, 20));
      expect(r.c.page, KeyboardPage.letters);
    });

    test('number pad has three digit columns and Done', () {
      final r = _Rig(kind: FieldKind.number, enter: EnterAction.done);
      expect(r.c.geom.rows.length, 4);
      expect(r.c.geom.rows[3].keys.last.def.label, 'Done');
      r.tap(r.key('7'));
      r.tap(r.key('0'));
      expect(r.host.text, '70');
    });

    test('date and time fields swap in / and :', () {
      expect(_Rig(kind: FieldKind.date).c.geom.rows[3].keys.first.def.output, '/');
      expect(_Rig(kind: FieldKind.time).c.geom.rows[3].keys.first.def.output, ':');
    });

    test('phone pad: letters beside digits, 0 holds +', () {
      final r = _Rig(kind: FieldKind.phone, enter: EnterAction.done);
      final two = r.c.geom.rows[0].keys[1].def;
      expect(two.sub, 'ABC');
      expect(r.c.geom.rows[3].keys[1].def.more, '+');
    });
  });

  group('sizes', () {
    test('letters 276 dp, number row 294 dp, landscape 224 dp', () {
      expect(_Rig().c.totalHeight, 276);
      expect(_Rig(settings: _settings(numberRow: true)).c.totalHeight, 294);
      final r = _Rig();
      r.c.updateEnvironment(Environment(isNight: true, isLandscape: true, sdkInt: 34, wallpaperColors: []));
      expect(r.c.totalHeight, 224);
    });

    test('emoji and clipboard pages are as tall as the letters', () {
      final r = _Rig();
      final h = r.c.geom.total;
      r.c.showPage(KeyboardPage.emoji);
      expect(r.c.geom.total, h);
      r.c.showPage(KeyboardPage.clipboard);
      expect(r.c.geom.total, h);
    });
  });

  test('strip: clipboard button opens history, emoji button opens emoji', () {
    final r = _Rig();
    r.tap(const Offset(26, 22));
    expect(r.c.page, KeyboardPage.clipboard);
    r.c.showPage(KeyboardPage.letters);
    r.tap(const Offset(365, 22));
    expect(r.c.page, KeyboardPage.emoji);
  });

  test('paste chip appears on the strip and pastes once', () {
    final r = _Rig();
    r.host.chip = '482913';
    r.c.updateChip('482913');
    final chip = r.c.chipRect!;
    r.tap(chip.center);
    expect(r.host.text, '482913');
    expect(r.c.chip, isNull);
  });
}

void main2() {
  test('second thumb lifting first still types in press order', () {
    final r = _Rig();
    r.c.pointerDown(1, r.key('T'));
    r.c.pointerDown(2, r.key('H'));
    r.c.pointerUp(2, r.key('H')); // newer thumb lifts first
    r.c.pointerUp(1, r.key('T'));
    expect(r.host.text, 'th');
  });
}

void heightModes() {
  test('three keyboard heights: short, medium, tall', () {
    double h(int pct) {
      final s = _settings()..heightPercent = pct;
      return _Rig(settings: s).c.totalHeight;
    }

    expect(h(88), lessThan(h(100)));
    expect(h(100), 276);
    expect(h(112), greaterThan(h(100)));
  });
}
