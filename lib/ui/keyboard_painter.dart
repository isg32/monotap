import 'dart:math' as math;
import 'package:flutter/rendering.dart';

import '../core/controller.dart';
import '../core/layout.dart';
import '../core/spec.g.dart';
import 'icons.dart';

/// Caches laid-out text so a key press never re-measures the labels.
class _Text {
  /// Tests set this to render with a bundled font; on the phone it stays null (Roboto).
  static String? fontFamily;

  final Map<String, TextPainter> _cache = {};

  TextPainter get(String text, double size, Color color,
      {FontWeight weight = FontWeight.w400, double? maxWidth, int maxLines = 1}) {
    final key = '$text|$fontFamily|$size|${color.toARGB32()}|${weight.value}|${maxWidth?.round()}|$maxLines';
    var tp = _cache[key];
    if (tp == null) {
      if (_cache.length > 600) _cache.clear();
      tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: color,
            fontSize: size,
            fontWeight: weight,
            decoration: TextDecoration.none,
            fontFamily: fontFamily,
            fontFamilyFallback: const ['Noto Color Emoji', 'sans-serif'],
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: maxLines,
        ellipsis: '…',
      )..layout(maxWidth: maxWidth ?? double.infinity);
      _cache[key] = tp;
    }
    return tp;
  }
}

/// One painter draws every key, so a press repaints one layer and rebuilds nothing.
/// Overrides the font family used for all key text (tests only).
void setKeyboardFontFamily(String? family) => _Text.fontFamily = family;

class KeyboardPainter extends CustomPainter {
  KeyboardPainter(this.c)
      : version = c.layoutVersion.value,
        super(repaint: c);
  final KeyboardController c;
  final int version;
  final _Text _t = _Text();
  final Paint _p = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    c.setWidth(size.width);
    final th = c.colors;
    final g = c.geom;
    _p.style = PaintingStyle.fill;
    // Whole background: function colour shows through behind the strip.
    _p.color = th.fret;
    canvas.drawRect(Offset.zero & size, _p);

    _strip(canvas, size, th);
    final emojiOrClip = c.page == KeyboardPage.emoji || c.page == KeyboardPage.clipboard;
    if (emojiOrClip) {
      _p.color = th.key;
      final top = c.contentTop;
      canvas.drawRect(Rect.fromLTWH(0, top, size.width, c.contentHeight), _p);
      if (c.page == KeyboardPage.emoji) {
        _emoji(canvas, size, th);
      } else {
        _clipboard(canvas, size, th);
      }
    }
    for (final row in g.rows) {
      for (final k in row.keys) {
        _key(canvas, k, th);
      }
    }
    // Frets, drawn over the seams between rows.
    for (var i = 0; i < g.fretTops.length; i++) {
      final top = g.fretTops[i];
      _p.color = th.fret;
      canvas.drawRect(Rect.fromLTWH(0, top, size.width, sizeFret), _p);
      final lit = emojiOrClip ? 0.0 : c.fretLit(i);
      if (lit > 0) {
        _p.color = th.accent;
        canvas.drawRect(Rect.fromLTWH(0, top, size.width * lit, sizeFret), _p);
      }
    }
    if (c.page == KeyboardPage.emoji) _emojiTabLine(canvas, size, th);
    _previewBubble(canvas, size, th);
    _popup(canvas, size, th);
    if (c.page == KeyboardPage.clipboard) {
      _undoBar(canvas, size, th);
      _clipMenu(canvas, th);
    }
  }

  void _drawText(Canvas canvas, String s, Offset center, double size, Color color,
      {FontWeight weight = FontWeight.w400, double? maxWidth}) {
    final tp = _t.get(s, size, color, weight: weight, maxWidth: maxWidth);
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }

  void _icon(Canvas canvas, String name, Offset center, double size, Color color) {
    _p.color = color;
    IconSet.instance.draw(
      canvas,
      name,
      Rect.fromCenter(center: center, width: size, height: size),
      _p,
    );
  }

  // ------------------------------------------------------------ strip

  void _strip(Canvas canvas, Size size, ThemeColors th) {
    final isFn = c.page == KeyboardPage.emoji || c.page == KeyboardPage.clipboard;
    _p.color = isFn ? th.functionKey : th.key;
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, sizeStrip), _p);
    if (c.page == KeyboardPage.emoji) {
      final w = size.width / 9;
      for (var i = 0; i < 9; i++) {
        final on = i == c.emojiTab;
        _p
          ..color = on ? th.accent : th.text
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        canvas.save();
        canvas.translate(w * i + w / 2 - 11, sizeStrip / 2 - 11);
        canvas.scale(22 / 24);
        canvas.drawPath(emojiTabIcons[i], _p);
        canvas.restore();
        _p.style = PaintingStyle.fill;
      }
      return;
    }
    if (c.page == KeyboardPage.clipboard) {
      _drawText(canvas, 'Clipboard', Offset(16 + _t.get('Clipboard', 18, th.text, weight: FontWeight.w500).width / 2, sizeStrip / 2), 18, th.text, weight: FontWeight.w500);
      _icon(canvas, 'trash', Offset(size.width - 32, sizeStrip / 2), 24, th.text);
      return;
    }
    final o = c.options;
    if (o.hasClipboard) _icon(canvas, 'clip', const Offset(26, sizeStrip / 2), 24, th.text);
    if (o.hasEmoji) _icon(canvas, 'emoji', Offset(size.width - 26, sizeStrip / 2), 24, th.text);
    final r = c.chipRect;
    if (r != null) {
      _p.color = th.pressed;
      canvas.drawRect(r, _p);
      _icon(canvas, 'clip', Offset(r.left + 20, r.center.dy), 18, th.accent);
      _drawText(canvas, c.chip!, Offset(r.left + 34 + (r.width - 44) / 2, r.center.dy), 17, th.text,
          maxWidth: r.width - 44);
    }
  }

  // ------------------------------------------------------------ keys

  void _key(Canvas canvas, KeyRect k, ThemeColors th) {
    final d = k.def;
    final pressed = c.isPressed(k);
    _p.color = pressed ? th.pressed : (d.fn ? th.functionKey : th.key);
    final r = k.rect;
    canvas.drawRect(r, _p);
    if (!d.end) {
      _p.color = th.divider;
      canvas.drawRect(Rect.fromLTWH(r.right - sizeDivider, r.top + 10, sizeDivider, r.height - 20), _p);
    }
    final fade = c.sliding && d.kind != KeyKind.space ? 0.3 : 1.0;
    final text = th.text.withValues(alpha: fade);
    final hint = th.hint.withValues(alpha: fade);
    final center = r.center;
    String? icon = d.icon;
    if (d.kind == KeyKind.shift) {
      icon = c.shift == 2 ? 'lock' : c.shift == 1 ? 'shifton' : 'shift';
    }
    if (icon != null) {
      final s = d.kind == KeyKind.space ? 28.0 : 26.0;
      final accent = d.kind == KeyKind.shift && c.shift != 0;
      _icon(canvas, icon, d.kind == KeyKind.space ? center.translate(0, 6) : center, s,
          accent ? th.accent.withValues(alpha: fade) : text);
    } else if (d.label.isNotEmpty) {
      if (d.sub != null) {
        final big = _t.get(d.label, d.fontSize, text);
        final small = _t.get(d.sub!, 13, hint);
        final total = big.width + 5 + small.width;
        var x = center.dx - total / 2;
        big.paint(canvas, Offset(x, center.dy - big.height / 2));
        x += big.width + 5;
        small.paint(canvas, Offset(x, center.dy - small.height / 2 + 2));
      } else {
        final dy = (d.label == ',' || d.label == '.') && d.kind == KeyKind.char ? 0.0 : 0.0;
        final shown = d.isLetter && c.page == KeyboardPage.letters ? d.label : d.label;
        _drawText(canvas, shown, center.translate(0, dy), d.fontSize, text,
            weight: d.fn && d.label.length > 1 ? FontWeight.w500 : FontWeight.w400,
            maxWidth: r.width - 4);
      }
    }
    if (d.hint != null && !pressed) {
      _drawText(canvas, d.hint!, Offset(r.right - 9, r.top + 11), 11, hint);
    }
    if (d.dots) {
      _p.color = hint;
      for (var i = 0; i < 3; i++) {
        canvas.drawCircle(Offset(r.right - 8, r.top + 10 + i * 5.5), 1.4, _p);
      }
    }
  }

  // ------------------------------------------------------------ overlays

  void _previewBubble(Canvas canvas, Size size, ThemeColors th) {
    final pv = c.preview;
    if (pv == null || c.popup != null) return;
    final k = pv.key.rect;
    final w = math.max(k.width + 14, 52.0);
    const h = 58.0;
    final left = (k.center.dx - w / 2).clamp(2.0, size.width - w - 2);
    final top = math.max(0.0, k.top - h + 6);
    final rr = RRect.fromRectAndRadius(Rect.fromLTWH(left, top, w, h), const Radius.circular(8));
    canvas.drawShadow(Path()..addRRect(rr), const Color(0xFF000000), 4, true);
    _p.color = th.fret;
    canvas.drawRRect(rr, _p);
    _drawText(canvas, pv.text, rr.outerRect.center, 32, th.text);
  }

  void _popup(Canvas canvas, Size size, ThemeColors th) {
    final q = c.popup;
    if (q == null) return;
    final rr = RRect.fromRectAndRadius(q.rect, const Radius.circular(4));
    canvas.drawShadow(Path()..addRRect(rr), const Color(0xFF000000), 6, true);
    _p.color = th.fret;
    canvas.drawRRect(rr, _p);
    for (var i = 0; i < q.items.length; i++) {
      final row = i ~/ q.perRow;
      final col = i % q.perRow;
      final cell = Rect.fromLTWH(q.rect.left + col * q.cell, q.rect.top + row * PopupState.rowHeight,
          q.cell, PopupState.rowHeight);
      final on = i == q.index;
      if (on) {
        _p.color = th.accent;
        canvas.drawRect(cell, _p);
      }
      final fg = on ? th.onAccent : th.text;
      final it = q.items[i];
      if (it.icon != null) {
        _icon(canvas, it.icon!, cell.center, 24, fg);
      } else {
        _drawText(canvas, it.label, cell.center, !it.isEmoji && it.label.runes.length > 3 ? 15 : 23, fg,
            maxWidth: cell.width - 4);
      }
    }
  }

  // ------------------------------------------------------------ emoji

  void _emojiTabLine(Canvas canvas, Size size, ThemeColors th) {
    final w = size.width / 9;
    _p.color = th.accent;
    canvas.drawRect(Rect.fromLTWH(w * c.emojiTab, sizeStrip, w, sizeFret), _p);
  }

  void _emoji(Canvas canvas, Size size, ThemeColors th) {
    final list = c.emojiList;
    final top = c.contentTop;
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, top, size.width, c.contentHeight));
    if (list.isEmpty) {
      final msg = c.emojiTab == 0 ? 'Nothing used yet' : (c.emojiReady ? 'Nothing here' : 'Loading…');
      _drawText(canvas, msg, Offset(size.width / 2, top + c.contentHeight / 2 - 12), 18, th.text,
          weight: FontWeight.w500);
      if (c.emojiTab == 0) {
        _drawText(canvas, 'Emoji you use will show up here.',
            Offset(size.width / 2, top + c.contentHeight / 2 + 14), 14, th.hint);
      }
    } else {
      final cw = size.width / sizeEmojiColumns;
      final first = math.max(0, ((c.emojiScroll) / sizeEmojiRow).floor());
      final last = math.min((list.length / 8).ceil(), first + (c.contentHeight / sizeEmojiRow).ceil() + 2);
      for (var r = first; r < last; r++) {
        for (var col = 0; col < 8; col++) {
          final i = r * 8 + col;
          if (i >= list.length) break;
          final ctr = Offset(cw * col + cw / 2, top + r * sizeEmojiRow - c.emojiScroll + sizeEmojiRow / 2);
          _drawText(canvas, c.shownEmoji(list[i]), ctr, 28, th.text);
        }
      }
    }
    canvas.restore();
  }

  // ------------------------------------------------------------ clipboard

  void _clipboard(Canvas canvas, Size size, ThemeColors th) {
    final top = c.contentTop;
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, top, size.width, c.contentHeight));
    final items = c.clips;
    if (items.isEmpty) {
      _drawText(canvas, 'Nothing copied', Offset(size.width / 2, top + c.contentHeight / 2 - 12), 18,
          th.text, weight: FontWeight.w500);
      _drawText(canvas, 'Text you copy will show up here.',
          Offset(size.width / 2, top + c.contentHeight / 2 + 14), 14, th.hint);
    }
    for (var i = 0; i < items.length; i++) {
      final r = c.clipCardRect(i);
      if (r.bottom < top || r.top > top + c.contentHeight) continue;
      final it = items[i];
      _p.color = th.divider.withValues(alpha: 1);
      canvas.drawRect(r, _p);
      _p.color = Color.alphaBlend(th.text.withValues(alpha: 0.05), th.key);
      canvas.drawRect(r, _p);
      _p.color = it.pinned ? th.accent : th.fret;
      canvas.drawRect(Rect.fromLTWH(r.left, r.top, r.width, 3), _p);
      final body = it.sensitive ? '••••••••' : it.text.replaceAll(RegExp(r'\s+'), ' ');
      final tp = _t.get(body, 16, th.text, maxWidth: r.width - 24 - (it.pinned ? 18 : 0), maxLines: 2);
      tp.paint(canvas, Offset(r.left + 12, r.top + 10));
      final sub = it.sensitive ? 'Hidden, not saved' : (it.pinned ? 'Pinned' : _ago(it.timeMs));
      final st = _t.get(sub, 13, th.hint);
      st.paint(canvas, Offset(r.left + 12, r.bottom - 8 - st.height));
      if (it.pinned) _icon(canvas, 'pin', Offset(r.right - 18, r.top + 20), 18, th.accent);
    }
    canvas.restore();
  }

  String _ago(int ms) {
    final m = ((DateTime.now().millisecondsSinceEpoch - ms) / 60000).floor();
    if (m < 1) return 'Just now';
    if (m < 60) return '$m min ago';
    final h = m ~/ 60;
    if (h < 24) return '$h h ago';
    return '${h ~/ 24} d ago';
  }

  void _undoBar(Canvas canvas, Size size, ThemeColors th) {
    final msg = c.undoMessage;
    if (msg == null) return;
    final bottom = c.geom.rows[0].top - sizeFret;
    final r = Rect.fromLTWH(0, bottom - c.undoBarHeight, size.width, c.undoBarHeight);
    _p.color = th.fret;
    canvas.drawRect(r, _p);
    final tp = _t.get(msg, 15, th.text, maxWidth: size.width - 100);
    tp.paint(canvas, Offset(14, r.center.dy - tp.height / 2));
    final u = _t.get('Undo', 15, th.accent, weight: FontWeight.w700);
    u.paint(canvas, Offset(size.width - 16 - u.width, r.center.dy - u.height / 2));
  }

  void _clipMenu(Canvas canvas, ThemeColors th) {
    final m = c.clipMenu;
    if (m == null) return;
    final rr = RRect.fromRectAndRadius(m.rect, const Radius.circular(4));
    canvas.drawShadow(Path()..addRRect(rr), const Color(0xFF000000), 6, true);
    _p.color = th.fret;
    canvas.drawRRect(rr, _p);
    _icon(canvas, 'pin', Offset(m.rect.left + 28, m.pinRect.center.dy), 22, th.text);
    void label(String t, Rect row) {
      final tp = _t.get(t, 18, th.text);
      tp.paint(canvas, Offset(m.rect.left + 60, row.center.dy - tp.height / 2));
    }

    label(m.item.pinned ? 'Unpin' : 'Pin', m.pinRect);
    _icon(canvas, 'trash', Offset(m.rect.left + 28, m.deleteRect.center.dy), 22, th.text);
    label('Delete', m.deleteRect);
  }

  // ------------------------------------------------------------ semantics (TalkBack)

  @override
  SemanticsBuilderCallback get semanticsBuilder => (Size size) {
        final out = <CustomPainterSemantics>[];
        final g = c.geom;
        for (final row in g.rows) {
          for (final k in row.keys) {
            final label = k.def.semantics ?? (k.def.label.isNotEmpty ? k.def.label : k.def.output);
            out.add(CustomPainterSemantics(
              rect: k.rect,
              properties: SemanticsProperties(
                label: label,
                textDirection: TextDirection.ltr,
                button: true,
                onTap: () => c.activateKey(k),
              ),
            ));
          }
        }
        return out;
      };

  @override
  bool shouldRebuildSemantics(KeyboardPainter oldDelegate) => oldDelegate.version != version;

  @override
  bool shouldRepaint(KeyboardPainter oldDelegate) => oldDelegate.c != c;
}
