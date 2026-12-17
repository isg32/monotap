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
  late KeyboardPainter _painter = KeyboardPainter(widget.controller);

  @override
  void didUpdateWidget(KeyboardView old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) _painter = KeyboardPainter(widget.controller);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) => c.pointerDown(e.pointer, e.localPosition),
      onPointerMove: (e) => c.pointerMove(e.pointer, e.localPosition),
      onPointerUp: (e) => c.pointerUp(e.pointer, e.localPosition),
      onPointerCancel: (e) => c.pointerCancel(e.pointer),
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _painter,
          size: Size.infinite,
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}
