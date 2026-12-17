import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../bridge/keyboard_api.g.dart';
import '../core/controller.dart';
import '../ui/keyboard_view.dart';
import 'fake_host.dart';
import 'settings_model.dart';

/// The keyboard on a fake text box: lets you try every field type and gesture
/// without switching keyboards, and works on a desktop.
class TryPage extends StatefulWidget {
  const TryPage({super.key, required this.model});
  final SettingsModel model;

  @override
  State<TryPage> createState() => _TryPageState();
}

class _TryPageState extends State<TryPage> {
  late final FakeHost host;
  late final KeyboardController c;
  String fieldName = 'Text';

  static const fields = ['Text', 'Email', 'Web', 'Number', 'Password', 'Phone'];

  @override
  void initState() {
    super.initState();
    host = FakeHost(settings: widget.model.settings, env: widget.model.env);
    c = KeyboardController(
      host: host,
      field: host.field,
      settings: widget.model.settings,
      env: widget.model.env,
      loadEmojiJson: () => rootBundle.loadString('assets/emoji/emoji.json'),
    );
    host.addListener(() {
      if (mounted) setState(() {});
    });
    widget.model.addListener(_settingsChanged);
  }

  void _settingsChanged() => c.updateSettings(widget.model.settings);

  @override
  void dispose() {
    widget.model.removeListener(_settingsChanged);
    c.dispose();
    host.dispose();
    super.dispose();
  }

  void _pick(String n) {
    final (kind, enter) = switch (n) {
      'Email' => (FieldKind.email, EnterAction.next),
      'Web' => (FieldKind.url, EnterAction.go),
      'Number' => (FieldKind.number, EnterAction.done),
      'Password' => (FieldKind.password, EnterAction.done),
      'Phone' => (FieldKind.phone, EnterAction.done),
      _ => (FieldKind.text, EnterAction.newline),
    };
    host.field = FieldInfo(
      kind: kind,
      enter: enter,
      autoCaps: kind == FieldKind.text,
      privateField: kind == FieldKind.password,
      multiLine: kind == FieldKind.text,
    );
    host.text = '';
    host.cursor = 0;
    setState(() => fieldName = n);
    c.startInput(host.field);
  }

  @override
  Widget build(BuildContext context) {
    final masked = host.field.kind == FieldKind.password;
    String show(String s) => masked ? '•' * s.characters.length : s;
    final before = show(host.text.substring(0, host.cursor));
    final after = show(host.text.substring(host.cursor));
    return Scaffold(
      appBar: AppBar(title: const Text('Try the keyboard', style: TextStyle(fontWeight: FontWeight.w700))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            for (final f in fields)
              ChoiceChip(
                label: Text(f),
                selected: fieldName == f,
                onSelected: (_) => _pick(f),
                shape: const RoundedRectangleBorder(),
              ),
          ]),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(16), children: [
            for (final s in host.sent)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                color: const Color(0xFFEEF0F1),
                child: Text(s),
              ),
            Text.rich(
              TextSpan(children: [
                TextSpan(text: before),
                const WidgetSpan(
                    child: SizedBox(width: 2, height: 22, child: ColoredBox(color: Color(0xFF1E7A3C)))),
                TextSpan(text: after),
              ]),
              style: const TextStyle(fontSize: 20, color: Color(0xFF1F2A30)),
            ),
          ]),
        ),
        SizedBox(
          height: host.height,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: KeyboardView(controller: c),
          ),
        ),
      ]),
    );
  }
}
