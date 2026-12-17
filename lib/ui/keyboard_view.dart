import 'package:flutter/widgets.dart';

import '../core/controller.dart';
import 'keyboard_painter.dart';

/// Raw pointer events, one tracked finger per pointer id.
class KeyboardView extends StatefulWidget {
  const KeyboardView({super.key, required this.controller});
  final KeyboardController controller;

  @override
  State<KeyboardView> createState() => _KeyboardViewState();
}

class _KeyboardViewState extends State<KeyboardView> {

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) => c.pointerDown(e.pointer, e.localPosition),
      onPointerMove: (e) => c.pointerMove(e.pointer, e.localPosition),
      onPointerUp: (e) => c.pointerUp(e.pointer, e.localPosition),
      onPointerCancel: (e) => c.pointerCancel(e.pointer),
      // A new painter only when the keys change, so TalkBack labels follow the page.
      child: ValueListenableBuilder<int>(
        valueListenable: c.layoutVersion,
        builder: (_, _, _) => RepaintBoundary(
          child: CustomPaint(
            painter: KeyboardPainter(c),
            size: Size.infinite,
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}
