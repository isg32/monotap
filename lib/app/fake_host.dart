import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show BinaryMessenger;
import 'package:characters/characters.dart';

import '../bridge/keyboard_api.g.dart';

/// A text box in memory, standing in for the phone. Used by the "Try the keyboard"
/// page so the keyboard can be tried without switching to it. Text here lives only
/// as long as the page and is never saved.
class FakeHost extends ChangeNotifier implements KeyboardHost {
  FakeHost({required this.settings, required this.env});

  final Settings settings;
  final Environment env;
  FieldInfo field = FieldInfo(
    kind: FieldKind.text,
    enter: EnterAction.newline,
    autoCaps: true,
    privateField: false,
    multiLine: true,
  );
  String text = '';
  int cursor = 0;
  String? _deleted;
  int _deletedAt = 0;
  int _lastSpace = 0;
  double height = 276;
  String? chip;
  final List<ClipItem> clips = [
    ClipItem(id: 1, text: '12 MG Road, near the bakery', pinned: true, sensitive: false, timeMs: 0),
    ClipItem(id: 2, text: 'https://example.com/notes', pinned: false, sensitive: false, timeMs: 1),
  ];
  EmojiState emoji = EmojiState(recent: [], skins: {});
  final List<String> sent = [];

  void _insert(String s) {
    text = text.substring(0, cursor) + s + text.substring(cursor);
    cursor += s.length;
    notifyListeners();
  }

  @override
  Future<void> commitText(String s) async {
    _lastSpace = 0;
    _insert(s);
  }

  @override
  Future<void> typeSpace() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (settings.doubleSpacePeriod &&
        field.kind == FieldKind.text &&
        now - _lastSpace < 1100 &&
        cursor >= 2 &&
        text[cursor - 1] == ' ' &&
        RegExp(r'[\w)"]').hasMatch(text[cursor - 2])) {
      text = '${text.substring(0, cursor - 1)}. ${text.substring(cursor)}';
      cursor += 1;
      _lastSpace = 0;
      notifyListeners();
      return;
    }
    _insert(' ');
    _lastSpace = now;
  }

  @override
  Future<void> deleteBackward() async {
    if (cursor == 0) return;
    final before = text.substring(0, cursor).characters.skipLast(1).toString();
    text = before + text.substring(cursor);
    cursor = before.length;
    notifyListeners();
  }

  @override
  Future<void> deleteWord() async {
    final before = text.substring(0, cursor);
    final m = RegExp(r'\S+\s*$').firstMatch(before);
    if (m == null) return;
    _deleted = m.group(0);
    _deletedAt = DateTime.now().millisecondsSinceEpoch;
    text = before.substring(0, m.start) + text.substring(cursor);
    cursor = m.start;
    notifyListeners();
  }

  @override
  Future<bool> restoreWord() async {
    final w = _deleted;
    if (w == null || DateTime.now().millisecondsSinceEpoch - _deletedAt > 4000) return false;
    _deleted = null;
    _insert(w);
    return true;
  }

  @override
  Future<void> moveCursor(int delta) async {
    cursor = (cursor + delta).clamp(0, text.length);
    notifyListeners();
  }

  @override
  Future<void> performEnter() async {
    if (field.enter == EnterAction.newline) {
      _insert('\n');
      return;
    }
    if (text.trim().isEmpty) return;
    sent.add(field.kind == FieldKind.password ? '•' * text.characters.length : text);
    if (sent.length > 3) sent.removeAt(0);
    text = '';
    cursor = 0;
    notifyListeners();
  }

  @override
  Future<void> setHeightDp(double dp) async {
    height = dp;
    notifyListeners();
  }

  @override
  Future<void> setNavigationColor(int argb) async {}
  @override
  Future<FieldInfo> getFieldInfo() async => field;
  @override
  Future<Settings> getSettings() async => settings;
  @override
  Future<Environment> getEnvironment() async => env;
  int hides = 0;
  @override
  Future<void> hideKeyboard() async => hides++;
  @override
  Future<void> keyFeedback() async {}
  @override
  Future<void> openSettings() async {}
  @override
  Future<void> pasteSystemClipboard() async => _insert(clips.first.text);
  @override
  Future<String?> getChip() async => chip;
  @override
  Future<void> pasteChip() async {
    if (chip != null) _insert(chip!);
    chip = null;
  }

  @override
  Future<List<ClipItem>> getClipboard() async => List.of(clips);
  @override
  Future<void> pasteClip(int id) async => _insert(clips.firstWhere((c) => c.id == id).text);
  @override
  Future<void> setPinned(int id, bool pinned) async =>
      clips.firstWhere((c) => c.id == id).pinned = pinned;
  @override
  Future<void> deleteClip(int id) async => clips.removeWhere((c) => c.id == id);
  @override
  Future<void> clearUnpinned() async => clips.removeWhere((c) => !c.pinned);
  @override
  Future<void> undoClipboard() async {}
  @override
  Future<List<bool>> emojiSupported(List<String> emoji) async => List.filled(emoji.length, true);
  @override
  Future<EmojiState> getEmojiState() async => emoji;
  @override
  Future<void> addRecentEmoji(String e) async =>
      emoji.recent = [e, ...emoji.recent.where((x) => x != e)];
  @override
  Future<void> setSkin(String base, String variant) async => emoji.skins[base] = variant;

  @override
  // ignore: non_constant_identifier_names
  String get pigeonVar_messageChannelSuffix => '';
  @override
  // ignore: non_constant_identifier_names
  BinaryMessenger? get pigeonVar_binaryMessenger => null;
}
