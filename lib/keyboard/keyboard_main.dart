import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';

import '../bridge/keyboard_api.g.dart';
import '../core/controller.dart';
import '../ui/keyboard_view.dart';

/// Entry point run by the Kotlin InputMethodService's engine.
@pragma('vm:entry-point')
Future<void> keyboardMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  final host = KeyboardHost();
  final receiver = _Receiver();
  KeyboardFlutter.setUp(receiver); // first, so no push from Kotlin is missed
  final field = await host.getFieldInfo();
  final settings = await host.getSettings();
  final env = await host.getEnvironment();
  final controller = KeyboardController(
    host: host,
    field: receiver.field ?? field,
    settings: receiver.settings ?? settings,
    env: receiver.env ?? env,
    loadEmojiJson: () => rootBundle.loadString('assets/emoji/emoji.json'),
  );
  receiver.attach(controller);
  final chip = await host.getChip();
  controller.updateChip(receiver.chipSet ? receiver.chip : chip);
  runApp(Directionality(
    textDirection: TextDirection.ltr,
    child: KeyboardView(controller: controller),
  ));
}

/// Kotlin pushes can arrive before the controller exists; the latest are kept.
class _Receiver implements KeyboardFlutter {
  KeyboardController? _c;
  FieldInfo? field;
  Settings? settings;
  Environment? env;
  String? chip;
  bool chipSet = false;

  void attach(KeyboardController c) => _c = c;

  @override
  void onStartInput(FieldInfo info) {
    field = info;
    _c?.startInput(info);
  }

  @override
  void onFinishInput() => _c?.finishInput();

  @override
  void onAutoCaps(bool on) => _c?.autoCaps(on);

  @override
  void onChipChanged(String? text) {
    chip = text;
    chipSet = true;
    _c?.updateChip(text);
  }

  @override
  void onClipboardChanged() => _c?.clipboardChanged();

  @override
  void onSettingsChanged(Settings s) {
    settings = s;
    _c?.updateSettings(s);
  }

  @override
  void onEnvironmentChanged(Environment e) {
    env = e;
    _c?.updateEnvironment(e);
  }
}
