// Renders the keyboard to PNG files so the result can be compared with design/screens.
// Run: flutter test test/render --update-goldens   (images land in test/render/out)
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fret_keyboard/app/fake_host.dart';
import 'package:fret_keyboard/bridge/keyboard_api.g.dart';
import 'package:fret_keyboard/core/controller.dart';
import 'package:fret_keyboard/core/layout.dart';
import 'package:fret_keyboard/ui/keyboard_painter.dart';
import 'package:fret_keyboard/ui/keyboard_view.dart';

Settings _s({bool numberRow = false}) => Settings(
      autoCaps: true, numberRow: numberRow, numberRowPasswords: true, cornerMarks: false,
      doubleSpacePeriod: true, swipeDeleteWord: true, swipeDownSymbols: true,
      twoFingerHide: true, spaceSlide: true, vibrate: false, sound: false, preview: true,
      longPressMs: 300, pasteChip: true, keepHistory: true, clearAutomatically: false,
      clearAfterMinutes: 60, theme: ThemeChoice.charcoal, heightPercent: 100,
    );
final _env = Environment(isNight: true, isLandscape: false, sdkInt: 34, wallpaperColors: []);

Future<void> _loadFonts() async {
  final dir = '${Platform.environment['HOME']}/Development/flutter/bin/cache/artifacts/material_fonts';
  final l = FontLoader('Roboto');
  for (final f in ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']) {
    final file = File('$dir/$f');
    if (file.existsSync()) l.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
  }
  await l.load();
}

void main() {
  testWidgets('render key states', (tester) async {
    await tester.runAsync(_loadFonts);
    setKeyboardFontFamily('Roboto');
    final key = GlobalKey();
    Future<void> shot(KeyboardController c, String name) async {
      await tester.binding.setSurfaceSize(Size(390, c.totalHeight));
      await tester.pumpWidget(RepaintBoundary(
        key: key,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: DefaultTextStyle(
            style: const TextStyle(fontFamily: 'Roboto'),
            child: KeyboardView(controller: c),
          ),
        ),
      ));
      await tester.pump();
      await tester.runAsync(() async {
        final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 2);
        final data = await img.toByteData(format: ui.ImageByteFormat.png);
        Directory('test/render/out').createSync(recursive: true);
        File('test/render/out/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
      });
    }

    KeyboardController make(FieldInfo f, {Settings? s}) {
      final host = FakeHost(settings: s ?? _s(), env: _env)..field = f;
      return KeyboardController(
        host: host, field: f, settings: s ?? _s(), env: _env,
        loadEmojiJson: () async => File('assets/emoji/emoji.json').readAsString(),
      );
    }

    FieldInfo field(FieldKind k, [EnterAction e = EnterAction.newline]) =>
        FieldInfo(kind: k, enter: e, autoCaps: false, privateField: k == FieldKind.password, multiLine: false);

    var c = make(field(FieldKind.text));
    await shot(c, 'letters');
    c.pointerDown(1, const Offset(26, 160));
    c.pointerUp(1, const Offset(26, 160));
    await shot(c, 'letters_shift');
    c.showPage(KeyboardPage.symbols);
    await shot(c, 'symbols');
    c.showPage(KeyboardPage.moreSymbols);
    await shot(c, 'more_symbols');
    c = make(field(FieldKind.text), s: _s(numberRow: true));
    await shot(c, 'number_row');
    c = make(field(FieldKind.email, EnterAction.next));
    await shot(c, 'email');
    c = make(field(FieldKind.password, EnterAction.done));
    await shot(c, 'password');
    c = make(field(FieldKind.number, EnterAction.done));
    c.updateChip('482913');
    await shot(c, 'number_chip');
    c = make(field(FieldKind.phone, EnterAction.done));
    await shot(c, 'phone');
    c = make(field(FieldKind.text));
    c.setWidth(390);
    c.pointerDown(1, c.geom.rows[0].keys[2].rect.center);
    await shot(c, 'preview');
    c.pointerCancel(1);
    // Hold timers run on the test clock: pump past them.
    Future<void> hold(KeyboardController k, Offset at, String name) async {
      k.pointerDown(7, at);
      await tester.pump(const Duration(milliseconds: 400));
      await shot(k, name);
      k.pointerCancel(7);
    }

    await hold(c, c.geom.rows[3].keys[3].rect.center, 'popup_period');
    await hold(c, c.geom.rows[0].keys[2].rect.center, 'popup_e');
    await hold(c, c.geom.rows[3].keys[1].rect.center, 'popup_comma');

    await tester.runAsync(() async {
      c.showPage(KeyboardPage.emoji);
      await Future<void>.delayed(const Duration(milliseconds: 600));
    });
    await shot(c, 'emoji');
    final idx = c.emojiList.indexWhere((e) => e.variants.isNotEmpty);
    expect(idx, greaterThanOrEqualTo(0));
    if (idx < 32) {
      final at = Offset((idx % 8) * 390 / 8 + 390 / 16, c.contentTop + (idx ~/ 8) * 42.0 + 21);
      await hold(c, at, 'emoji_skin');
    }
    await tester.runAsync(() async {
      c.showPage(KeyboardPage.clipboard);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await shot(c, 'clipboard');
    c.pointerDown(8, c.clipCardRect(1).center);
    await tester.pump(const Duration(milliseconds: 400));
    await shot(c, 'clipboard_hold');
    c.pointerCancel(8);
  });
}
