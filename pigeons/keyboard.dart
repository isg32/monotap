import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(PigeonOptions(
  dartOut: 'lib/bridge/keyboard_api.g.dart',
  kotlinOut:
      'android/app/src/main/kotlin/com/isg32/fret_keyboard/KeyboardApi.g.kt',
  kotlinOptions: KotlinOptions(package: 'com.isg32.fret_keyboard'),
))

/// Flutter -> Kotlin. Step 1 only needs to insert text.
@HostApi()
abstract class KeyboardHost {
  void insertText(String text);
}
