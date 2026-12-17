import 'package:flutter/widgets.dart';

import '../bridge/keyboard_api.g.dart';

/// Entry point run by the Kotlin InputMethodService's engine.
@pragma('vm:entry-point')
void keyboardMain() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _Step1Keyboard());
}

class _Step1Keyboard extends StatelessWidget {
  const _Step1Keyboard();

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.ltr,
        child: ColoredBox(
          color: const Color(0xFF222527),
          child: Center(child: _AKey(host: KeyboardHost())),
        ),
      );
}

/// One key, drawn with raw pointer events (one pointer, one tracked finger).
class _AKey extends StatefulWidget {
  const _AKey({required this.host});
  final KeyboardHost host;

  @override
  State<_AKey> createState() => _AKeyState();
}

class _AKeyState extends State<_AKey> {
  int? _pointer;
  bool _down = false;

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          if (_pointer != null) return;
          _pointer = e.pointer;
          setState(() => _down = true);
        },
        onPointerUp: (e) {
          if (e.pointer != _pointer) return;
          _pointer = null;
          setState(() => _down = false);
          widget.host.insertText('a'); // typed on lift, as in the spec
        },
        onPointerCancel: (e) {
          if (e.pointer != _pointer) return;
          _pointer = null;
          setState(() => _down = false);
        },
        child: Container(
          width: 120,
          height: 54,
          alignment: Alignment.center,
          color: _down ? const Color(0xFF3A4044) : const Color(0xFF222527),
          child: const Text(
            'A',
            style: TextStyle(
              color: Color(0xFFFFFFFF),
              fontSize: 27,
              decoration: TextDecoration.none,
            ),
          ),
        ),
      );
}
