import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(PigeonOptions(
  dartOut: 'lib/bridge/keyboard_api.g.dart',
  kotlinOut:
      'android/app/src/main/kotlin/com/isg32/fret_keyboard/KeyboardApi.g.kt',
  kotlinOptions: KotlinOptions(package: 'com.isg32.fret_keyboard'),
))

// ---------------------------------------------------------------- data

enum FieldKind { text, email, url, password, number, phone, date, time, dateTime }

enum EnterAction { newline, go, search, send, next, done }

enum ThemeChoice { automatic, charcoal, paper, black, wallpaper }

/// What the focused text box asks for. Sent by Kotlin on every show.
class FieldInfo {
  FieldInfo({
    required this.kind,
    required this.enter,
    required this.autoCaps,
    required this.privateField,
    required this.multiLine,
  });
  FieldKind kind;
  EnterAction enter;

  /// The app asked for capitals and the cursor is at a sentence start.
  bool autoCaps;

  /// Password, or the app asked that nothing be learned (private browsing).
  bool privateField;
  bool multiLine;
}

class Settings {
  Settings({
    required this.autoCaps,
    required this.numberRow,
    required this.numberRowPasswords,
    required this.cornerMarks,
    required this.doubleSpacePeriod,
    required this.swipeDeleteWord,
    required this.swipeDownSymbols,
    required this.twoFingerHide,
    required this.spaceSlide,
    required this.vibrate,
    required this.sound,
    required this.preview,
    required this.longPressMs,
    required this.pasteChip,
    required this.keepHistory,
    required this.clearAutomatically,
    required this.clearAfterMinutes,
    required this.theme,
    required this.heightPercent,
  });
  bool autoCaps;
  bool numberRow;
  bool numberRowPasswords;
  bool cornerMarks;
  bool doubleSpacePeriod;
  bool swipeDeleteWord;
  bool swipeDownSymbols;
  bool twoFingerHide;
  bool spaceSlide;
  bool vibrate;
  bool sound;
  bool preview;
  int longPressMs;
  bool pasteChip;
  bool keepHistory;
  bool clearAutomatically;
  int clearAfterMinutes;
  ThemeChoice theme;
  int heightPercent;
}

class Environment {
  Environment({
    required this.isNight,
    required this.isLandscape,
    required this.sdkInt,
    required this.wallpaperColors,
  });
  bool isNight;
  bool isLandscape;
  int sdkInt;

  /// Android 12+ system tones, ARGB, in the order: key, functionKey, fret,
  /// divider, text, hint, accent, onAccent, pressed. Empty before Android 12.
  List<int> wallpaperColors;
}

class ClipItem {
  ClipItem({
    required this.id,
    required this.text,
    required this.pinned,
    required this.sensitive,
    required this.timeMs,
  });
  int id;

  /// Empty for sensitive items: that text never leaves Kotlin.
  String text;
  bool pinned;
  bool sensitive;
  int timeMs;
}

class EmojiState {
  EmojiState({required this.recent, required this.skins});
  List<String> recent;

  /// Base emoji -> the variant the user picked last.
  Map<String, String> skins;
}

class SetupStatus {
  SetupStatus({required this.enabled, required this.selected});
  bool enabled;
  bool selected;
}

// ---------------------------------------------------------------- Flutter -> Kotlin, keyboard

@HostApi()
abstract class KeyboardHost {
  FieldInfo getFieldInfo();
  Settings getSettings();
  Environment getEnvironment();

  void commitText(String text);

  /// Space, with the double-space full stop when enabled. Kotlin decides.
  void typeSpace();
  void deleteBackward();
  void deleteWord();

  /// Brings back the word the last swipe removed, if it was under 4 s ago.
  bool restoreWord();
  void moveCursor(int delta);
  void performEnter();
  void hideKeyboard();
  void keyFeedback();
  void setHeightDp(double dp);

  /// Colour behind the system navigation bar, so the keyboard looks like one piece.
  void setNavigationColor(int argb);
  void openSettings();

  /// Text the phone clipboard holds now. For password-manager pastes only.
  void pasteSystemClipboard();

  String? getChip();
  void pasteChip();

  List<ClipItem> getClipboard();
  void pasteClip(int id);
  void setPinned(int id, bool pinned);
  void deleteClip(int id);
  void clearUnpinned();

  /// Restores the last delete or clear, if it was under 5 s ago.
  void undoClipboard();

  List<bool> emojiSupported(List<String> emoji);
  EmojiState getEmojiState();
  void addRecentEmoji(String emoji);
  void setSkin(String base, String variant);
}

// ---------------------------------------------------------------- Kotlin -> Flutter, keyboard

@FlutterApi()
abstract class KeyboardFlutter {
  void onStartInput(FieldInfo info);
  void onFinishInput();
  void onAutoCaps(bool on);
  void onChipChanged(String? text);
  void onClipboardChanged();
  void onSettingsChanged(Settings settings);
  void onEnvironmentChanged(Environment env);
}

// ---------------------------------------------------------------- Flutter -> Kotlin, settings app

@HostApi()
abstract class AppHost {
  Settings getSettings();
  void saveSettings(Settings settings);
  Environment getEnvironment();
  SetupStatus getSetupStatus();
  void openImeSettings();
  void showImePicker();
  void clearClipboardHistory();
}
