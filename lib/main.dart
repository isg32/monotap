import 'package:flutter/material.dart';

// The settings app comes in step 7. Until then the launcher activity is a stub.
void main() => runApp(const _SettingsStub());

class _SettingsStub extends StatelessWidget {
  const _SettingsStub();

  @override
  Widget build(BuildContext context) => const Directionality(
        textDirection: TextDirection.ltr,
        child: ColoredBox(color: Color(0xFF222527)),
      );
}
