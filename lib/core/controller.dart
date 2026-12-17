// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show Color, Offset, Rect;

import 'package:flutter/foundation.dart';

import '../bridge/keyboard_api.g.dart';
import 'layout.dart';
import 'spec.g.dart';

enum _Zone { none, strip, key, emojiTab, emojiGrid, clipHeader, clipCards, undoBar, menu }

enum PopupAction { commit, settings, paste }

class PopupItem {
  const PopupItem(this.label, {this.commit, this.action = PopupAction.commit, this.icon, this.base});
  final String label;
  final String? commit;
  final PopupAction action;
  final String? icon;

  /// Set for skin-tone choices: the emoji this is a variant of.
  final String? base;
  bool get isEmoji => base != null;
}

class PopupState {
  PopupState({
    required this.items,
    required this.cell,
    required this.perRow,
    required this.rect,
    required this.index,
  });
  final List<PopupItem> items;
  final double cell;
  final int perRow;
  final Rect rect;
  int index;
  static const double rowHeight = 46;
  int get rows => (items.length / perRow).ceil();
}

class PreviewState {
  const PreviewState(this.key, this.text);
  final KeyRect key;
  final String text;
}

class EmojiEntry {
  const EmojiEntry(this.base, this.variants);
  final String base;
  final List<String> variants;
}

class ClipMenu {
  const ClipMenu(this.item, this.rect);
  final ClipItem item;
  final Rect rect;
  Rect get pinRect => Rect.fromLTWH(rect.left, rect.top, rect.width, rect.height / 2);
  Rect get deleteRect =>
      Rect.fromLTWH(rect.left, rect.top + rect.height / 2, rect.width, rect.height / 2);
}

class _Ptr {
  _Ptr(this.id, this.start, this.zone, this.seq) : pos = start;
  final int id;
  final int seq; // press order, oldest first
  bool fired = false; // its character was already typed (see _releaseOlder)
  final Offset start;
  Offset pos;
  final _Zone zone;
  KeyRect? key;
  Timer? hold;
  Timer? repeat;
  bool consumed = false;
  bool sliding = false;
  double slideX = 0;
  PopupState? popup;
  bool scrolling = false;
  double scrollStart = 0;
  int? cell;
}

/// The keyboard's brain. Pure Dart: no widgets, no platform channel of its own,
/// so it can be driven by tests with a fake [KeyboardHost].
///
/// It never stores what is typed. Characters go straight to [host].
class KeyboardController extends ChangeNotifier {
  KeyboardController({
    required this.host,
    required FieldInfo field,
    required Settings settings,
    required Environment env,
    Future<String> Function()? loadEmojiJson,
    int Function()? nowMs,
  })  : _field = field,
        _settings = settings,
        _env = env,
        _loadEmojiJson = loadEmojiJson,
        _now = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch) {
    _shift = _autoShiftWanted(field.autoCaps) ? 1 : 0;
    _pushHeight();
  }

  final KeyboardHost host;
  final Future<String> Function()? _loadEmojiJson;
  final int Function() _now;

  // ------------------------------------------------------------ state

  FieldInfo _field;
  Settings _settings;
  Environment _env;
  KeyboardPage _page = KeyboardPage.letters;
  int _shift = 0; // 0 off, 1 once, 2 caps lock
  double _width = 0;
  PageGeom? _geom;

  /// Bumps whenever the set of keys or their places changes (for TalkBack).
  final ValueNotifier<int> layoutVersion = ValueNotifier<int>(0);
  void _invalidateGeom() {
    _geom = null;
    layoutVersion.value++;
  }

  int _lastShiftTapMs = 0;
  bool _symbolTyped = false;
  String? _chip;
  PopupState? _popup;
  PreviewState? _preview;
  Timer? _previewTimer;
  bool _disposed = false;

  final Map<int, _Ptr> _ptrs = {};
  int _seq = 0;

  FieldInfo get field => _field;
  Settings get settings => _settings;
  Environment get env => _env;
  KeyboardPage get page => _page;
  int get shift => _shift;
  String? get chip => (_settings.pasteChip && _field.kind != FieldKind.password) ? _chip : null;
  PopupState? get popup => _popup;
  PreviewState? get preview => _preview;
  bool get sliding => _ptrs.values.any((p) => p.sliding);
  LayoutOptions get options =>
      LayoutOptions(field: _field, settings: _settings, landscape: _env.isLandscape);

  ThemeColors get colors {
    switch (_settings.theme) {
      case ThemeChoice.charcoal:
        return themeCharcoal;
      case ThemeChoice.paper:
        return themePaper;
      case ThemeChoice.black:
        return themeBlack;
      case ThemeChoice.wallpaper:
        return themeFromWallpaper(_env.wallpaperColors) ?? themeCharcoal;
      case ThemeChoice.automatic:
        return _env.isNight ? themeCharcoal : themePaper;
    }
  }

  int get _baseRows => buildRows(options, KeyboardPage.letters).length;
  double get totalHeight => fretKeyboardHeight(options, _baseRows);

  PageGeom get geom {
    final g = _geom;
    if (g != null && g.width == _width) return g;
    return _geom = layoutPage(options, _page, _width, baseRowCount: _baseRows);
  }

  void setWidth(double w) {
    if (w == _width) return;
    _width = w;
    _geom = null;
    // Called while painting, so the version bump waits until the frame is done.
    scheduleMicrotask(() {
      if (!_disposed) layoutVersion.value++;
    });
  }

  bool isPressed(KeyRect k) => _ptrs.values.any((p) => p.key == k && p.zone == _Zone.key && p.popup == null);

  bool isPressedDef(KeyDef d) => _ptrs.values.any((p) => p.key?.def == d);

  /// How much of the fret above [row] is lit, 0 to 1.
  double fretLit(int row) {
    final g = geom;
    if (_page == KeyboardPage.emoji || _page == KeyboardPage.clipboard) return 0;
    if (sliding && row == g.rows.length - 1) return 1;
    if (_page == KeyboardPage.letters &&
        !options.isPad &&
        _shift != 0 &&
        row == g.rows.length - 2) {
      return _shift == 2 ? 1 : 0.15;
    }
    return 0;
  }

  // ------------------------------------------------------------ inputs from Kotlin

  void startInput(FieldInfo info) {
    _cancelAll();
    _field = info;
    _page = KeyboardPage.letters;
    _symbolTyped = false;
    _popup = null;
    _preview = null;
    _clipMenu = null;
    _undo = null;
    _shift = _autoShiftWanted(info.autoCaps) ? 1 : 0;
    _invalidateGeom();
    _pushHeight();
    _notify();
  }

  void finishInput() {
    _cancelAll();
    _popup = null;
    _preview = null;
    _clipMenu = null;
    _notify();
  }

  void autoCaps(bool on) {
    if (!_autoCapsAllowed || _shift == 2) return;
    final want = on ? 1 : 0;
    if (_shift != want) {
      _shift = want;
      _notify();
    }
  }

  bool get _autoCapsAllowed => _settings.autoCaps && _field.kind == FieldKind.text;
  bool _autoShiftWanted(bool asked) => asked && _autoCapsAllowed;

  void updateChip(String? text) {
    _chip = text;
    _notify();
  }

  void updateSettings(Settings s) {
    _settings = s;
    _invalidateGeom();
    _pushHeight();
    _notify();
  }

  void updateEnvironment(Environment e) {
    _env = e;
    _invalidateGeom();
    _pushHeight();
    _notify();
  }

  void clipboardChanged() {
    if (_page == KeyboardPage.clipboard) _loadClips();
  }

  int _lastNav = 0;
  void _pushNavColor() {
    final c = colors.functionKey.toARGB32();
    if (c == _lastNav) return;
    _lastNav = c;
    _safe(() => host.setNavigationColor(c));
  }

  double _lastHeight = 0;
  void _pushHeight() {
    _pushNavColor();
    final h = totalHeight;
    if (h == _lastHeight) return;
    _lastHeight = h;
    _safe(() => host.setHeightDp(h));
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _safe(Future<Object?> Function() f) {
    try {
      f().catchError((Object _) => null);
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelAll();
    _previewTimer?.cancel();
    _undoTimer?.cancel();
    layoutVersion.dispose();
    super.dispose();
  }

  void _cancelAll() {
    for (final p in _ptrs.values) {
      p.hold?.cancel();
      p.repeat?.cancel();
    }
    _ptrs.clear();
  }

  // ------------------------------------------------------------ hit testing

  _Zone _zoneAt(Offset p) {
    final g = geom;
    final emojiOrClip = _page == KeyboardPage.emoji || _page == KeyboardPage.clipboard;
    if (_clipMenu != null && _page == KeyboardPage.clipboard) {
      final m = _clipMenu!;
      if (m.rect.contains(p)) return _Zone.menu;
    }
    if (p.dy < sizeStrip) {
      if (_page == KeyboardPage.emoji) return _Zone.emojiTab;
      if (_page == KeyboardPage.clipboard) return _Zone.clipHeader;
      return _Zone.strip;
    }
    if (emojiOrClip) {
      final bottom = g.rows[0].top - sizeFret;
      if (p.dy >= bottom) return _Zone.key;
      if (_undo != null && p.dy >= bottom - _undoBarHeight) return _Zone.undoBar;
      return _page == KeyboardPage.emoji ? _Zone.emojiGrid : _Zone.clipCards;
    }
    return _Zone.key;
  }

  KeyRect? _keyAt(Offset p) {
    final g = geom;
    if (g.rows.isEmpty) return null;
    RowGeom row = g.rows.last;
    for (final r in g.rows) {
      if (p.dy < r.top + r.height) {
        row = r;
        break;
      }
    }
    for (final k in row.keys) {
      if (p.dx < k.rect.right) return k;
    }
    return row.keys.last;
  }

  // ------------------------------------------------------------ pointers

  void pointerDown(int id, Offset pos) {
    if (_ptrs.containsKey(id)) return;
    final zone = _zoneAt(pos);
    final p = _Ptr(id, pos, zone, _seq++);
    _ptrs[id] = p;
    switch (zone) {
      case _Zone.key:
        final k = _keyAt(pos);
        p.key = k;
        if (k != null) _keyDown(p, k);
      case _Zone.emojiGrid:
        p.scrollStart = _emojiScroll;
        final i = _emojiIndexAt(pos);
        p.cell = i;
        final list = _emojiList;
        if (i != null && i < list.length && list[i].variants.isNotEmpty) {
          p.hold = Timer(Duration(milliseconds: _settings.longPressMs), () => _openSkinPopup(p, list[i]));
        }
      case _Zone.clipCards:
        p.scrollStart = _clipScroll;
        p.cell = _clipIndexAt(pos);
        if (p.cell != null) {
          p.hold = Timer(Duration(milliseconds: _settings.longPressMs), () => _openClipMenu(p));
        }
      case _Zone.strip:
      case _Zone.emojiTab:
      case _Zone.clipHeader:
      case _Zone.undoBar:
      case _Zone.menu:
      case _Zone.none:
        break;
    }
    _notify();
  }

  void pointerMove(int id, Offset pos) {
    final p = _ptrs[id];
    if (p == null) return;
    p.pos = pos;
    final d = pos - p.start;
    if (p.popup != null) {
      _updatePopup(p);
      _notify();
      return;
    }
    if (p.sliding) {
      final n = ((pos.dx - p.slideX) / gestureCursorStep).truncate();
      if (n != 0) {
        p.slideX += n * gestureCursorStep;
        _safe(() => host.moveCursor(n));
      }
      return;
    }
    if (d.distance > 14 && p.zone != _Zone.emojiGrid && p.zone != _Zone.clipCards) {
      if (p.key?.def.kind != KeyKind.delete) p.hold?.cancel();
    }
    if (p.zone == _Zone.key) {
      final k = _keyAt(pos);
      if (k != p.key && !p.consumed) {
        p.key = k;
        if (k != null && _previewWanted(k.def)) {
          _showPreview(k);
        } else {
          _hidePreview();
        }
        _notify();
      }
    } else if (p.zone == _Zone.emojiGrid || p.zone == _Zone.clipCards) {
      if (!p.scrolling && d.dy.abs() > 10 && d.dy.abs() > d.dx.abs()) {
        p.scrolling = true;
        p.hold?.cancel();
      }
      if (p.scrolling) {
        if (p.zone == _Zone.emojiGrid) {
          _emojiScroll = (p.scrollStart - d.dy).clamp(0.0, _emojiMaxScroll);
        } else {
          _clipScroll = (p.scrollStart - d.dy).clamp(0.0, _clipMaxScroll);
        }
        _notify();
      } else if (d.distance > 14) {
        p.hold?.cancel();
      }
    }
    _checkTwoFingerHide();
  }

  void _checkTwoFingerHide() {
    if (!_settings.twoFingerHide || _ptrs.length < 2) return;
    final down = _ptrs.values.where((p) {
      final d = p.pos - p.start;
      return d.dy > gestureSwipeDownSymbols && d.dy > d.dx.abs() * 1.5;
    }).length;
    if (down >= 2) {
      for (final p in _ptrs.values) {
        p.consumed = true;
        p.hold?.cancel();
        p.repeat?.cancel();
      }
      _hidePreview();
      _safe(() => host.hideKeyboard());
    }
  }

  void pointerUp(int id, Offset pos) {
    final p = _ptrs.remove(id);
    if (p == null) return;
    p.pos = pos;
    p.hold?.cancel();
    p.repeat?.cancel();
    _releaseOlder(p);
    if (p.fired) {
      _notify();
      return;
    }
    final d = pos - p.start;
    if (p.popup != null) {
      _commitPopup(p);
      _notify();
      return;
    }
    _lingerPreview();
    if (p.sliding || p.consumed) {
      _notify();
      return;
    }
    // Swipes, anywhere on the keys.
    final swipeable = p.zone == _Zone.key || p.zone == _Zone.strip;
    final keysPage = _page == KeyboardPage.letters ||
        _page == KeyboardPage.symbols ||
        _page == KeyboardPage.moreSymbols;
    final horizontal = d.dx.abs() > d.dy.abs() * 1.5;
    if (swipeable && keysPage && p.key?.def.kind != KeyKind.delete) {
      if (_settings.swipeDeleteWord && d.dx < -gestureSwipeLeftDeleteWord && horizontal) {
        _safe(() => host.deleteWord());
        _notify();
        return;
      }
      if (_settings.swipeDeleteWord && d.dx > gestureSwipeLeftDeleteWord && horizontal) {
        _safe(() => host.restoreWord());
        _notify();
        return;
      }
      if (_settings.swipeDownSymbols &&
          !options.isPad &&
          d.dy > gestureSwipeDownSymbols &&
          d.dy > d.dx.abs() * 1.5) {
        _cyclePage();
        _notify();
        return;
      }
    }
    if (p.zone == _Zone.emojiGrid) {
      _emojiUp(p, d);
    } else if (p.zone == _Zone.clipCards) {
      _clipUp(p, d);
    } else if (d.dx.abs() <= (p.zone == _Zone.key ? gestureSwipeLeftDeleteWord : 30) &&
        d.dy.abs() <= (p.zone == _Zone.key ? gestureSwipeDownSymbols : 30)) {
      // On the keys, sliding up to a swipe's distance still types the key under the
      // finger, so a miss can be fixed by sliding before lifting.
      switch (p.zone) {
        case _Zone.key:
          final k = _keyAt(pos) ?? p.key;
          if (k != null) _activate(k);
        case _Zone.strip:
          _stripTap(pos);
        case _Zone.emojiTab:
          _emojiTab = (pos.dx / (_width / 9)).floor().clamp(0, 8);
          _emojiScroll = 0;
          if (_emojiTab == 0 || _emojiGroups.isNotEmpty) {} else {
            _ensureEmoji();
          }
        case _Zone.clipHeader:
          if (pos.dx > _width - 64) _clearAll();
        case _Zone.undoBar:
          _undoNow();
        case _Zone.menu:
          _menuTap(pos);
        default:
          break;
      }
    } else if (p.zone == _Zone.emojiTab) {
      // swipe in the tab bar: nothing
    }
    if (_clipMenu != null && p.zone != _Zone.menu && p.zone != _Zone.clipCards) {
      _clipMenu = null;
    }
    _notify();
  }

  /// Keys type on lift. If a later thumb lifts first, letters still held by earlier
  /// fingers are typed first, in press order, so "th" never comes out "ht".
  void _releaseOlder(_Ptr lifting) {
    final older = _ptrs.values
        .where((q) =>
            q.seq < lifting.seq &&
            q.zone == _Zone.key &&
            !q.fired &&
            !q.consumed &&
            q.popup == null &&
            !q.sliding &&
            q.key?.def.kind == KeyKind.char &&
            (q.pos - q.start).distance <= 14)
        .toList()
      ..sort((a, b) => a.seq.compareTo(b.seq));
    for (final q in older) {
      q.fired = true;
      q.hold?.cancel();
      _activate(q.key!);
    }
    if (older.isNotEmpty) _hidePreview();
  }

  void pointerCancel(int id) {
    final p = _ptrs.remove(id);
    if (p == null) return;
    p.hold?.cancel();
    p.repeat?.cancel();
    _popup = null;
    _hidePreview();
    _notify();
  }

  // ------------------------------------------------------------ keys

  bool _previewWanted(KeyDef d) =>
      options.previewOn && d.kind == KeyKind.char && d.label.isNotEmpty && d.output.length <= 2 && d.output != ' ';

  void _keyDown(_Ptr p, KeyRect k) {
    final d = k.def;
    _safe(() => host.keyFeedback());
    switch (d.kind) {
      case KeyKind.delete:
        _deleteOnce();
        p.consumed = true;
        p.hold = Timer(const Duration(milliseconds: msDeleteRepeatStart), () {
          p.repeat = Timer.periodic(const Duration(milliseconds: msDeleteRepeatEvery), (_) => _deleteOnce());
        });
      case KeyKind.shift:
        p.hold = Timer(const Duration(milliseconds: msCapsHold), () {
          p.consumed = true;
          _shift = 2;
          _notify();
        });
      case KeyKind.space:
        if (_settings.spaceSlide) {
          p.hold = Timer(Duration(milliseconds: _settings.longPressMs), () {
            p.sliding = true;
            p.slideX = p.pos.dx;
            _notify();
          });
        }
      case KeyKind.char:
        if (_previewWanted(d)) _showPreview(k);
        if (d.popup != PopupKind.none) {
          p.hold = Timer(Duration(milliseconds: _settings.longPressMs), () => _openKeyPopup(p));
        }
      default:
        break;
    }
  }

  void _showPreview(KeyRect k) {
    _previewTimer?.cancel();
    _preview = PreviewState(k, _charFor(k.def));
  }

  void _hidePreview() {
    _previewTimer?.cancel();
    _preview = null;
  }

  void _lingerPreview() {
    if (_preview == null) return;
    _previewTimer?.cancel();
    _previewTimer = Timer(const Duration(milliseconds: msPreviewLinger), () {
      _preview = null;
      _notify();
    });
  }

  String _charFor(KeyDef d) {
    if (d.isLetter && _page == KeyboardPage.letters) {
      return _shift != 0 ? d.output : d.output.toLowerCase();
    }
    return d.output;
  }

  void _deleteOnce() => _safe(() => host.deleteBackward());

  /// Runs a key's action as if tapped. Also used by TalkBack.
  void activateKey(KeyRect k) {
    _activate(k);
    _notify();
  }

  void _activate(KeyRect k) {
    final d = k.def;
    switch (d.kind) {
      case KeyKind.char:
        _commit(_charFor(d));
        if (_shift == 1) _shift = 0;
        if (_page == KeyboardPage.symbols || _page == KeyboardPage.moreSymbols) _symbolTyped = true;
      case KeyKind.space:
        _safe(() => host.typeSpace());
        if (_symbolTyped && (_page == KeyboardPage.symbols || _page == KeyboardPage.moreSymbols)) {
          _setPage(KeyboardPage.letters);
        }
      case KeyKind.enter:
        _safe(() => host.performEnter());
      case KeyKind.shift:
        _tapShift();
      case KeyKind.delete:
        break; // handled on down
      case KeyKind.toLetters:
        _setPage(KeyboardPage.letters);
      case KeyKind.toSymbols:
        _setPage(KeyboardPage.symbols);
      case KeyKind.toMoreSymbols:
        _setPage(KeyboardPage.moreSymbols);
      case KeyKind.toPhoneSymbols:
        _setPage(KeyboardPage.phoneSymbols);
    }
  }

  void _commit(String s) => _safe(() => host.commitText(s));

  void _tapShift() {
    final n = _now();
    if (_shift == 2) {
      _shift = 0;
      _lastShiftTapMs = 0;
      return;
    }
    if (_lastShiftTapMs != 0 && n - _lastShiftTapMs < msDoubleTapShift) {
      _shift = 2;
      _lastShiftTapMs = 0;
      return;
    }
    _lastShiftTapMs = n;
    _shift = _shift == 0 ? 1 : 0;
  }

  void _setPage(KeyboardPage p) {
    if (_page == p) return;
    _page = p;
    _symbolTyped = false;
    _invalidateGeom();
    _popup = null;
    _clipMenu = null;
    if (p == KeyboardPage.emoji) {
      _emojiScroll = 0;
      _ensureEmoji();
    } else if (p == KeyboardPage.clipboard) {
      _clipScroll = 0;
      _loadClips();
    }
  }

  void _cyclePage() {
    switch (_page) {
      case KeyboardPage.letters:
        _setPage(KeyboardPage.symbols);
      case KeyboardPage.symbols:
        _setPage(KeyboardPage.moreSymbols);
      default:
        _setPage(KeyboardPage.letters);
    }
  }

  void showPage(KeyboardPage p) {
    _setPage(p);
    _notify();
  }

  void _stripTap(Offset pos) {
    final o = options;
    if (pos.dx < 64 && o.hasClipboard) {
      _setPage(KeyboardPage.clipboard);
      return;
    }
    if (pos.dx > _width - 64 && o.hasEmoji) {
      _setPage(KeyboardPage.emoji);
      return;
    }
    final r = chipRect;
    if (r != null && r.contains(pos)) {
      _safe(() => host.pasteChip());
      _chip = null;
    }
  }

  /// Where the paste chip sits on the strip, or null when there is none.
  Rect? get chipRect {
    final c = chip;
    if (c == null || c.isEmpty) return null;
    final w = math.min(_width - 160, 40.0 + math.min(c.length, 18) * 12.0);
    if (w <= 60) return null;
    return Rect.fromLTWH((_width - w) / 2, 6, w, sizeStrip - 12);
  }

  // ------------------------------------------------------------ popups

  void _openKeyPopup(_Ptr p) {
    final k = p.key;
    if (k == null) return;
    final d = k.def;
    List<PopupItem> items;
    double cell = 40;
    switch (d.popup) {
      case PopupKind.more:
        items = [
          for (final c in d.more.runes.map(String.fromCharCode))
            PopupItem(_popupText(d, c), commit: _popupText(d, c)),
        ];
      case PopupKind.fullStop:
        items = [
          for (final c in fullStopMarks.runes.map(String.fromCharCode)) PopupItem(c, commit: c),
        ];
      case PopupKind.settingsPaste:
        items = const [
          PopupItem('', action: PopupAction.settings, icon: 'gear'),
          PopupItem('Paste', action: PopupAction.paste),
        ];
        cell = 84;
      case PopupKind.urlEndings:
        items = [for (final e in urlEndings) PopupItem(e, commit: e)];
        cell = 60;
      case PopupKind.none:
        return;
    }
    if (items.isEmpty) return;
    _hidePreview();
    _openPopup(p, items, cell);
  }

  String _popupText(KeyDef d, String c) {
    if (d.isLetter && _page == KeyboardPage.letters && _shift != 0 && c != 'ß') {
      return c.toUpperCase();
    }
    return c;
  }

  void _openPopup(_Ptr p, List<PopupItem> items, double cell) {
    final per = math.min(items.length, 8);
    final c = math.min(cell, (_width - 8) / per);
    final w = c * per;
    final rows = (items.length / per).ceil();
    final x = (p.pos.dx - c / 2).clamp(4.0, math.max(4.0, _width - 4 - w)).toDouble();
    final y = math.max(0.0, p.pos.dy - PopupState.rowHeight * rows - 34);
    final rect = Rect.fromLTWH(x, y, w, PopupState.rowHeight * rows);
    final col = ((p.pos.dx - x) / c).floor().clamp(0, per - 1);
    final st = PopupState(
      items: items,
      cell: c,
      perRow: per,
      rect: rect,
      index: math.min(items.length - 1, (rows - 1) * per + col),
    );
    p.popup = st;
    _popup = st;
    _notify();
  }

  void _updatePopup(_Ptr p) {
    final q = p.popup!;
    final col = ((p.pos.dx - q.rect.left) / q.cell).floor().clamp(0, q.perRow - 1);
    final row = ((p.pos.dy - q.rect.top) / PopupState.rowHeight).floor().clamp(0, q.rows - 1);
    q.index = math.min(q.items.length - 1, row * q.perRow + col);
  }

  void _commitPopup(_Ptr p) {
    final q = p.popup!;
    _popup = null;
    final it = q.items[q.index];
    switch (it.action) {
      case PopupAction.settings:
        _safe(() => host.openSettings());
      case PopupAction.paste:
        _safe(() => host.pasteSystemClipboard());
      case PopupAction.commit:
        if (_page == KeyboardPage.emoji) {
          _pickEmoji(it.commit!, base: it.base ?? it.label);
        } else {
          _commit(it.commit!);
          if (_shift == 1) _shift = 0;
        }
    }
  }

  // ------------------------------------------------------------ emoji

  int _emojiTab = 1;
  double _emojiScroll = 0;
  List<List<EmojiEntry>> _emojiGroups = const [];
  List<String> _recent = [];
  Map<String, String> _skins = {};
  bool _emojiLoading = false;

  int get emojiTab => _emojiTab;
  double get emojiScroll => _emojiScroll;
  bool get emojiReady => _emojiGroups.isNotEmpty;
  Map<String, String> get skins => _skins;

  double get _contentTop => sizeStrip + sizeFret;
  double get _contentHeight => geom.rows[0].top - sizeFret - _contentTop;
  double get contentTop => _contentTop;
  double get contentHeight => _contentHeight;

  List<EmojiEntry> get _emojiList {
    if (_emojiTab == 0) return [for (final r in _recent) EmojiEntry(r, const [])];
    final g = _emojiTab - 1;
    return g < _emojiGroups.length ? _emojiGroups[g] : const [];
  }

  List<EmojiEntry> get emojiList => _emojiList;
  double get _emojiMaxScroll =>
      math.max(0.0, (_emojiList.length / sizeEmojiColumns).ceil() * sizeEmojiRow - _contentHeight);

  String shownEmoji(EmojiEntry e) => _skins[e.base] ?? e.base;

  int? _emojiIndexAt(Offset pos) {
    final cw = _width / sizeEmojiColumns;
    final col = (pos.dx / cw).floor().clamp(0, 7);
    final row = ((pos.dy - _contentTop + _emojiScroll) / sizeEmojiRow).floor();
    if (row < 0) return null;
    final i = row * 8 + col;
    return i < _emojiList.length ? i : null;
  }

  Future<void> _ensureEmoji() async {
    try {
      final s = await host.getEmojiState();
      _recent = List.of(s.recent);
      _skins = Map.of(s.skins);
    } catch (_) {}
    // Open on Recent when there is something there, else on Smileys.
    if (_page == KeyboardPage.emoji) _emojiTab = _recent.isNotEmpty ? 0 : 1;
    _notify();
    if (_emojiGroups.isNotEmpty || _emojiLoading || _loadEmojiJson == null) return;
    _emojiLoading = true;
    try {
      final json = jsonDecode(await _loadEmojiJson()) as Map<String, dynamic>;
      final raw = <List<List<Object>>>[];
      final all = <String>[];
      for (final g in (json['groups'] as List)) {
        final list = <List<Object>>[];
        for (final e in (g['emoji'] as List)) {
          final base = e[0] as String;
          final vars = (e[1] as List).cast<String>();
          list.add([base, vars]);
          all.add(base);
          all.addAll(vars);
        }
        raw.add(list);
      }
      final ok = <bool>[];
      for (var i = 0; i < all.length; i += 400) {
        final chunk = all.sublist(i, math.min(all.length, i + 400));
        final r = await host.emojiSupported(chunk);
        ok.addAll(r);
      }
      var n = 0;
      final groups = <List<EmojiEntry>>[];
      for (final g in raw) {
        final out = <EmojiEntry>[];
        for (final e in g) {
          final base = e[0] as String;
          final vars = e[1] as List<String>;
          final baseOk = ok[n++];
          final keep = <String>[];
          for (final v in vars) {
            if (ok[n++]) keep.add(v);
          }
          if (baseOk) out.add(EmojiEntry(base, keep));
        }
        groups.add(out);
      }
      _emojiGroups = groups;
    } catch (_) {
      // No emoji asset or host: the page shows its empty state.
    } finally {
      _emojiLoading = false;
      _notify();
    }
  }

  void _openSkinPopup(_Ptr p, EmojiEntry e) {
    final items = [
      for (final v in [e.base, ...e.variants]) PopupItem(v, commit: v, base: e.base),
    ];
    _openPopup(p, items, 44);
  }

  void _emojiUp(_Ptr p, Offset d) {
    if (p.scrolling) return;
    if (d.dx.abs() > 48 && d.dx.abs() > d.dy.abs() * 1.5) {
      _emojiTab = (_emojiTab + (d.dx < 0 ? 1 : -1)).clamp(0, 8);
      _emojiScroll = 0;
      return;
    }
    if (d.distance > 30) return;
    final i = _emojiIndexAt(p.pos);
    final list = _emojiList;
    if (i == null || i >= list.length) return;
    _pickEmoji(shownEmoji(list[i]), base: list[i].base);
  }

  void _pickEmoji(String chosen, {required String base}) {
    _commit(chosen);
    if (chosen != base || _skins.containsKey(base)) {
      final hasVariants = _emojiGroups.any((g) => g.any((e) => e.base == base && e.variants.isNotEmpty));
      if (hasVariants) {
        _skins[base] = chosen;
        _safe(() => host.setSkin(base, chosen));
      }
    }
    _recent = [chosen, ..._recent.where((x) => x != chosen)].take(48).toList();
    _safe(() => host.addRecentEmoji(chosen));
  }

  // ------------------------------------------------------------ clipboard

  List<ClipItem> _clips = [];
  double _clipScroll = 0;
  ClipMenu? _clipMenu;
  String? _undo;
  Timer? _undoTimer;
  static const double _undoBarHeight = 40;

  List<ClipItem> get clips => _clips;
  double get clipScroll => _clipScroll;
  ClipMenu? get clipMenu => _clipMenu;
  String? get undoMessage => _undo;
  double get undoBarHeight => _undoBarHeight;

  static const double clipMargin = 9;
  static const double clipGap = 7;
  static const double clipCardHeight = 74;

  Rect clipCardRect(int i) {
    final cw = (_width - clipMargin * 2 - clipGap) / 2;
    final col = i % 2;
    final row = i ~/ 2;
    return Rect.fromLTWH(
      clipMargin + col * (cw + clipGap),
      _contentTop + clipGap + row * (clipCardHeight + clipGap) - _clipScroll,
      cw,
      clipCardHeight,
    );
  }

  double get _clipMaxScroll {
    final rows = (_clips.length / 2).ceil();
    final h = clipGap + rows * (clipCardHeight + clipGap);
    return math.max(0.0, h - _contentHeight);
  }

  int? _clipIndexAt(Offset pos) {
    for (var i = 0; i < _clips.length; i++) {
      if (clipCardRect(i).contains(pos)) return i;
    }
    return null;
  }

  Future<void> _loadClips() async {
    try {
      final list = await host.getClipboard();
      list.sort((a, b) {
        if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
        return b.timeMs.compareTo(a.timeMs);
      });
      _clips = list;
    } catch (_) {
      _clips = [];
    }
    _notify();
  }

  void _openClipMenu(_Ptr p) {
    final i = p.cell;
    if (i == null || i >= _clips.length) return;
    p.consumed = true;
    final c = clipCardRect(i);
    const w = 160.0;
    const h = 92.0;
    final left = (c.right - w).clamp(4.0, _width - 4 - w);
    final top = (c.bottom - 24).clamp(_contentTop, geom.rows[0].top - sizeFret - h);
    _clipMenu = ClipMenu(_clips[i], Rect.fromLTWH(left, top, w, h));
    _notify();
  }

  void _menuTap(Offset pos) {
    final m = _clipMenu;
    if (m == null) return;
    _clipMenu = null;
    if (m.pinRect.contains(pos)) {
      _safe(() => host.setPinned(m.item.id, !m.item.pinned));
      Future<void>.delayed(const Duration(milliseconds: 30), _loadClips);
    } else if (m.deleteRect.contains(pos)) {
      _safe(() => host.deleteClip(m.item.id));
      _showUndo('Deleted');
      _clips = _clips.where((c) => c.id != m.item.id).toList();
    }
  }

  void _clipUp(_Ptr p, Offset d) {
    if (p.scrolling || p.consumed) return;
    if (_clipMenu != null) {
      _clipMenu = null;
      return;
    }
    if (d.distance > 14) return;
    final i = _clipIndexAt(p.pos);
    if (i == null) return;
    _safe(() => host.pasteClip(_clips[i].id));
  }

  void _clearAll() {
    final n = _clips.where((c) => !c.pinned).length;
    if (n == 0) return;
    _safe(() => host.clearUnpinned());
    _clips = _clips.where((c) => c.pinned).toList();
    _clipScroll = 0;
    _showUndo('$n item${n == 1 ? '' : 's'} cleared. Pinned kept.');
  }

  void _showUndo(String message) {
    _undo = message;
    _undoTimer?.cancel();
    _undoTimer = Timer(const Duration(seconds: 5), () {
      _undo = null;
      _notify();
    });
  }

  void _undoNow() {
    _undoTimer?.cancel();
    _undo = null;
    _safe(() => host.undoClipboard());
    Future<void>.delayed(const Duration(milliseconds: 30), _loadClips);
  }
}

/// Keyboard height for the given options; see [totalHeight] in layout.dart.
double fretKeyboardHeight(LayoutOptions o, int rows) => totalHeight(o, rowCount: rows);

/// Builds a theme from the Android 12 system tones Kotlin sent, or null.
ThemeColors? themeFromWallpaper(List<int> c) {
  if (c.length != 9) return null;
  Color k(int i) => Color(c[i]);
  return ThemeColors(
    key: k(0),
    functionKey: k(1),
    fret: k(2),
    divider: k(3),
    text: k(4),
    hint: k(5),
    accent: k(6),
    onAccent: k(7),
    pressed: k(8),
  );
}
