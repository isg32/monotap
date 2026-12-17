import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app/screens.dart';
import 'app/settings_model.dart';

// The keyboard itself starts in keyboardMain (lib/keyboard/keyboard_main.dart).
// The IME service runs it with `keyboardMain` as its entry point.
export 'keyboard/keyboard_main.dart' show keyboardMain;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
      ['Android keyboard (LineageOS LatinIME)'],
      await rootBundle.loadString('assets/licenses/LINEAGEOS_NOTICE'),
    );
  });
  final model = await SettingsModel.load();
  runApp(MonotapApp(model: model));
}
