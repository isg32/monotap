import 'dart:ui';

import 'package:path_drawing/path_drawing.dart';

import '../core/spec.g.dart';

/// Icon paths from design/spec.json, parsed once and scaled on draw.
class IconSet {
  IconSet._();
  static final IconSet instance = IconSet._();

  final Map<String, Path> _paths = {};
  final Map<String, double> _sizes = {};

  void _load(String name) {
    final e = iconPaths[name];
    if (e == null) return;
    _sizes[name] = e[0] as double;
    _paths[name] = parseSvgPathData(e[1] as String);
  }

  void draw(Canvas c, String name, Rect box, Paint paint) {
    if (!_paths.containsKey(name)) _load(name);
    final p = _paths[name];
    final s = _sizes[name];
    if (p == null || s == null) return;
    c.save();
    c.translate(box.left, box.top);
    final k = box.width / s;
    c.scale(k, k);
    c.drawPath(p, paint);
    c.restore();
  }
}

/// Emoji tab icons, drawn as strokes in a 24 x 24 box.
const List<String> emojiTabPaths = [
  'M12 7v5l3 2M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0z',
  'M9 10h.01M15 10h.01M8 14.5c2 2.6 6 2.6 8 0M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0z',
  'M5 20C4 10 10 4 20 4c0 10-6 16-15 16zM5 20l8-9',
  'M5 9h12v6a5 5 0 0 1-5 5h-2a5 5 0 0 1-5-5zM17 10h2a2 2 0 0 1 0 5h-2M9 3v3M13 3v3',
  'M5 16V10l2-5h10l2 5v6zM5 11h14M7 16v3M17 16v3',
  'M8 4h8v6a4 4 0 0 1-8 0zM8 6H4c0 3 2 5 4 5M16 6h4c0 3-2 5-4 5M12 14v6M8 20h8',
  'M9 18h6M10 21h4M12 3a6 6 0 0 0-3 11v1h6v-1a6 6 0 0 0-3-11z',
  'M12 20S4 15 4 9a4 4 0 0 1 8-1 4 4 0 0 1 8 1c0 6-8 11-8 11z',
  'M6 21V4h12l-3 4 3 4H6',
];
const List<String> emojiTabNames = [
  'Recent',
  'Smileys and people',
  'Animals and nature',
  'Food and drink',
  'Travel and places',
  'Activity',
  'Objects',
  'Symbols',
  'Flags',
];

final List<Path> emojiTabIcons = [for (final d in emojiTabPaths) parseSvgPathData(d)];
