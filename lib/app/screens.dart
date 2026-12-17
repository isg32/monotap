import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../bridge/keyboard_api.g.dart';
import 'settings_model.dart';
import 'try_page.dart';
import 'updater.dart';

/// The three keyboard heights, as a percent of the design height.
const heightShort = 88;
const heightMedium = 100;
const heightTall = 112;

int nearestHeight(int percent) {
  const all = [heightShort, heightMedium, heightTall];
  return all.reduce((a, b) => (a - percent).abs() <= (b - percent).abs() ? a : b);
}

const _ink = Color(0xFF1F2A30);
const _green = Color(0xFF1E7A3C);

ThemeData appTheme() => ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: _green, brightness: Brightness.light).copyWith(
        primary: _green,
        surface: Colors.white,
      ),
      scaffoldBackgroundColor: Colors.white,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: _ink,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? Colors.white : const Color(0xFF566067)),
        trackColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? _green : const Color(0xFFDADEE0)),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
    );

class MonotapApp extends StatefulWidget {
  const MonotapApp({super.key, required this.model});
  final SettingsModel model;

  @override
  State<MonotapApp> createState() => _MonotapAppState();
}

class _MonotapAppState extends State<MonotapApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Coming back from Android's keyboard list: re-check what is switched on.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) widget.model.refreshStatus();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Monotap',
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
        home: ListenableBuilder(
          listenable: widget.model,
          builder: (_, _) => widget.model.status.enabled && widget.model.status.selected
              ? SettingsScreen(model: widget.model)
              : SetupScreen(model: widget.model),
        ),
      );
}

// ---------------------------------------------------------------- setup

class SetupScreen extends StatelessWidget {
  const SetupScreen({super.key, required this.model});
  final SettingsModel model;

  @override
  Widget build(BuildContext context) {
    final st = model.status;
    return Scaffold(
      appBar: AppBar(title: const Text('Set up your keyboard', style: TextStyle(fontWeight: FontWeight.w700))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _Step(1, 'Turn it on', 'Android opens its keyboard list. Switch this keyboard on and come back.', st.enabled),
          _Step(2, 'Choose it', 'Pick this keyboard as the one you type with.', st.selected),
          const _Step(3, 'Learn two swipes', 'Left deletes a word. Down opens symbols.', false, tick: false),
          const SizedBox(height: 8),
          const Text(
            'Android will warn that a keyboard can read what you type. That is true of every keyboard. '
            'This one has no internet permission, so it cannot send your typing anywhere itself.',
            style: TextStyle(color: Color(0xFF566067), height: 1.4),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: st.enabled ? model.showImePicker : model.openImeSettings,
            style: FilledButton.styleFrom(
                shape: const RoundedRectangleBorder(), minimumSize: const Size.fromHeight(52)),
            child: Text(st.enabled ? 'Choose keyboard' : 'Open keyboard list'),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => TryPage(model: model))),
            style: OutlinedButton.styleFrom(
                shape: const RoundedRectangleBorder(), minimumSize: const Size.fromHeight(48)),
            child: const Text('Try the keyboard here'),
          ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step(this.n, this.title, this.body, this.done, {this.tick = true});
  final int n;
  final String title;
  final String body;
  final bool done;
  final bool tick;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            color: done && tick ? _green : _ink,
            child: done && tick
                ? const Icon(Icons.check, color: Colors.white, size: 20)
                : Text('$n', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: _ink)),
              const SizedBox(height: 2),
              Text(body, style: const TextStyle(color: Color(0xFF566067), height: 1.35)),
            ]),
          ),
        ]),
      );
}

// ---------------------------------------------------------------- settings

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.model});
  final SettingsModel model;

  @override
  Widget build(BuildContext context) {
    void open(Widget w) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => w));
    return Scaffold(
      appBar: AppBar(title: const Text('Keyboard settings', style: TextStyle(fontWeight: FontWeight.w700))),
      body: ListView(children: [
        _nav('Typing', 'Capitals, number row, double-space full stop', () => open(TypingScreen(model: model))),
        _nav('Swipes and touch', 'Gestures, vibration, sound, preview', () => open(TouchScreen(model: model))),
        _nav('Clipboard', 'Paste chip, history, automatic clearing', () => open(ClipboardScreen(model: model))),
        _nav('Theme', 'Automatic, Charcoal, Paper, Black, Wallpaper', () => open(ThemeScreen(model: model))),
        ListenableBuilder(
          listenable: model,
          builder: (_, _) => ListTile(
            title: const Text('Keyboard height'),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: heightShort, label: Text('Short')),
                  ButtonSegment(value: heightMedium, label: Text('Medium')),
                  ButtonSegment(value: heightTall, label: Text('Tall')),
                ],
                selected: {nearestHeight(model.settings.heightPercent)},
                onSelectionChanged: (v) => model.change((s) => s.heightPercent = v.first),
              ),
            ),
          ),
        ),
        _nav('Try the keyboard', 'Type here without switching', () => open(TryPage(model: model))),
        _nav('About', 'Version, updates, licences, developer', () => open(const AboutScreen())),
      ]),
    );
  }

  Widget _nav(String t, String s, VoidCallback f) => ListTile(
        title: Text(t, style: const TextStyle(fontWeight: FontWeight.w500)),
        subtitle: Text(s),
        trailing: const Icon(Icons.chevron_right),
        onTap: f,
      );
}

class _Page extends StatelessWidget {
  const _Page({required this.title, required this.model, required this.children});
  final String title;
  final SettingsModel model;
  final List<Widget> Function(Settings s) children;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700))),
        body: ListenableBuilder(
          listenable: model,
          builder: (_, _) => ListView(children: children(model.settings)),
        ),
      );
}

SwitchListTile _sw(String t, String s, bool v, ValueChanged<bool> f) =>
    SwitchListTile(title: Text(t), subtitle: Text(s), value: v, onChanged: f);

class TypingScreen extends StatelessWidget {
  const TypingScreen({super.key, required this.model});
  final SettingsModel model;
  @override
  Widget build(BuildContext context) => _Page(title: 'Typing', model: model, children: (s) => [
        _sw('Automatic capitals', 'At the start of each sentence', s.autoCaps, (v) => model.change((x) => x.autoCaps = v)),
        _sw('Number row', 'Always show digits on top', s.numberRow, (v) => model.change((x) => x.numberRow = v)),
        _sw('Number row for passwords', 'Digits on top in password fields', s.numberRowPasswords,
            (v) => model.change((x) => x.numberRowPasswords = v)),
        _sw('Corner marks', 'Show what a long press types', s.cornerMarks, (v) => model.change((x) => x.cornerMarks = v)),
        _sw('Double-space full stop', 'Two spaces type a full stop and a space', s.doubleSpacePeriod,
            (v) => model.change((x) => x.doubleSpacePeriod = v)),
      ]);
}

class TouchScreen extends StatelessWidget {
  const TouchScreen({super.key, required this.model});
  final SettingsModel model;
  @override
  Widget build(BuildContext context) => _Page(title: 'Swipes and touch', model: model, children: (s) => [
        _sw('Swipe left to delete a word', 'Swipe right to bring it back', s.swipeDeleteWord,
            (v) => model.change((x) => x.swipeDeleteWord = v)),
        _sw('Swipe down for symbols', 'Letters, symbols, more symbols', s.swipeDownSymbols,
            (v) => model.change((x) => x.swipeDownSymbols = v)),
        _sw('Two fingers down to hide', 'Hides the keyboard', s.twoFingerHide, (v) => model.change((x) => x.twoFingerHide = v)),
        _sw('Slide on space', 'Move the cursor', s.spaceSlide, (v) => model.change((x) => x.spaceSlide = v)),
        _sw('Vibrate on key press', '', s.vibrate, (v) => model.change((x) => x.vibrate = v)),
        _sw('Sound on key press', '', s.sound, (v) => model.change((x) => x.sound = v)),
        _sw('Letter preview', 'Show the letter above your finger', s.preview, (v) => model.change((x) => x.preview = v)),
        ListTile(
          title: const Text('Long-press delay'),
          subtitle: Slider(
            value: s.longPressMs.toDouble(),
            min: 100,
            max: 700,
            divisions: 12,
            label: '${s.longPressMs} ms',
            onChanged: (v) => model.change((x) => x.longPressMs = v.round()),
          ),
          trailing: Text('${s.longPressMs} ms'),
        ),
      ]);
}

class ClipboardScreen extends StatelessWidget {
  const ClipboardScreen({super.key, required this.model});
  final SettingsModel model;
  @override
  Widget build(BuildContext context) => _Page(title: 'Clipboard', model: model, children: (s) => [
        _sw('Paste chip', 'Offer recently copied text and codes', s.pasteChip, (v) => model.change((x) => x.pasteChip = v)),
        _sw('Keep history', 'Last 20 copies, on this phone only', s.keepHistory, (v) => model.change((x) => x.keepHistory = v)),
        _sw('Clear automatically', 'Pinned items stay', s.clearAutomatically,
            (v) => model.change((x) => x.clearAutomatically = v)),
        if (s.clearAutomatically)
          ListTile(
            title: const Text('Clear after'),
            trailing: DropdownButton<int>(
              value: const [15, 60, 360, 1440].contains(s.clearAfterMinutes) ? s.clearAfterMinutes : 60,
              items: const [
                DropdownMenuItem(value: 15, child: Text('15 minutes')),
                DropdownMenuItem(value: 60, child: Text('1 hour')),
                DropdownMenuItem(value: 360, child: Text('6 hours')),
                DropdownMenuItem(value: 1440, child: Text('1 day')),
              ],
              onChanged: (v) => model.change((x) => x.clearAfterMinutes = v ?? 60),
            ),
          ),
        ListTile(
          title: const Text('Clear history now'),
          subtitle: const Text('Removes everything, pinned cards too'),
          onTap: () async {
            await model.clearHistory();
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Clipboard history cleared')));
            }
          },
        ),
      ]);
}

class ThemeScreen extends StatelessWidget {
  const ThemeScreen({super.key, required this.model});
  final SettingsModel model;

  @override
  Widget build(BuildContext context) {
    const rows = [
      (ThemeChoice.automatic, 'Automatic', 'Charcoal at night, Paper by day'),
      (ThemeChoice.charcoal, 'Charcoal', ''),
      (ThemeChoice.paper, 'Paper', ''),
      (ThemeChoice.black, 'Black', 'For OLED screens'),
      (ThemeChoice.wallpaper, 'Wallpaper', 'Android 12 and later'),
    ];
    return _Page(title: 'Theme', model: model, children: (s) => [
          for (final r in rows)
            ListTile(
              title: Text(r.$2),
              subtitle: r.$3.isEmpty ? null : Text(r.$3),
              enabled: r.$1 != ThemeChoice.wallpaper || model.env.sdkInt >= 31,
              trailing: s.theme == r.$1 ? const Icon(Icons.check, color: _green) : null,
              onTap: () => model.change((x) => x.theme = r.$1),
            ),
        ]);
  }
}

// ---------------------------------------------------------------- about

/// Licences of what is bundled. The Android keyboard's NOTICE is registered in main.dart.
const _licences = [
  ('Android keyboard layouts and icons (LineageOS LatinIME)', 'Apache 2.0'),
  ('Flutter', 'BSD-3'),
  ('Pigeon', 'BSD-3'),
  ('http, crypto, path_provider, url_launcher', 'BSD-3'),
  ('path_drawing, characters', 'BSD-3'),
  ('Unicode emoji data', 'Unicode licence'),
];

class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> with WidgetsBindingObserver {
  late final Updater _updater = Updater();
  String? _version;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _updater.installed().then((i) {
      if (mounted) setState(() => _version = i.versionName);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _updater.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _updater.resumed();
  }

  Future<void> _open(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    return Scaffold(
      appBar: AppBar(title: const Text('About', style: TextStyle(fontWeight: FontWeight.w700))),
      body: ListView(children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Column(children: [
            Image.asset('assets/icon/icon.png', width: 132, height: 132),
            const SizedBox(height: 14),
            const Text('Monotap', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(_version == null ? '' : 'Version $_version', style: small),
            const SizedBox(height: 6),
            Text('A quiet keyboard with frets.', style: small),
          ]),
        ),
        _heading('Updates'),
        ListenableBuilder(listenable: _updater, builder: (_, _) => _UpdateTile(updater: _updater)),
        _heading('Licences'),
        for (final (name, licence) in _licences) ListTile(dense: true, title: Text(name), trailing: Text(licence, style: small)),
        ListTile(
          dense: true,
          title: const Text('All licence texts'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => showLicensePage(context: context, applicationName: 'Monotap'),
        ),
        _heading('Developer'),
        ListTile(
          leading: ClipOval(child: Image.asset('assets/images/developer.jpg', width: 44, height: 44, fit: BoxFit.cover)),
          title: const Text('Sapan Gajjar'),
          subtitle: const Text("You've probably guessed who made this app"),
        ),
        ListTile(
          title: const Text('GitHub'),
          trailing: Text('isg32', style: small),
          onTap: () => _open('https://github.com/isg32'),
        ),
        ListTile(
          title: const Text('LinkedIn'),
          trailing: Text('sapangajjar101105', style: small),
          onTap: () => _open('https://www.linkedin.com/in/sapangajjar101105/'),
        ),
        Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            'What you type never leaves your phone and is never stored. '
            'The only time Monotap goes online is when you tap "Check for updates".',
            textAlign: TextAlign.center,
            style: small,
          ),
        ),
      ]),
    );
  }

  Widget _heading(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text(t.toUpperCase(),
            style: TextStyle(fontSize: 12, letterSpacing: 1.2, fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.primary)),
      );
}

class _UpdateTile extends StatelessWidget {
  const _UpdateTile({required this.updater});
  final Updater updater;

  @override
  Widget build(BuildContext context) {
    final s = updater.state;
    Widget button(String label, VoidCallback f) => FilledButton(onPressed: f, child: Text(label));
    final (String title, String? sub, Widget? trailing) = switch (s) {
      UpdateIdle() => ('Check for updates', 'Asks GitHub, only when you tap', null),
      UpdateChecking() => ('Checking…', null, const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))),
      UpdateUpToDate() => ('Monotap is up to date', 'Tap to check again', null),
      UpdateAvailable(:final release) => (
          'Version ${release.version} is available',
          [if (release.notes.isNotEmpty) release.notes.take(4).map((n) => '• $n').join('\n'), release.sizeLabel].join('\n'),
          button('Download', updater.download),
        ),
      UpdateDownloading(:final release, :final progress) => (
          'Downloading ${release.version}',
          null,
          SizedBox.square(dimension: 28, child: CircularProgressIndicator(value: progress, strokeWidth: 3)),
        ),
      UpdateReady(:final release) => ('Ready to install ${release.version}', 'Downloaded and checked', button('Install', updater.install)),
      UpdateNeedsPermission() => (
          'Allow installs first',
          'Turn on "Install unknown apps" for Monotap, then come back',
          button('Open', updater.allowInstalls),
        ),
      UpdateInstalling(:final confirming) => (confirming ? 'Confirm on the next screen' : 'Installing…', null, null),
      UpdateFailed(:final message, :final reinstall) => (
          message,
          reinstall ? releasesPageUrl : 'Tap to try again',
          null,
        ),
    };
    final tappable = s is UpdateIdle || s is UpdateUpToDate || s is UpdateFailed;
    return ListTile(
      title: Text(title),
      subtitle: sub == null ? null : Text(sub),
      trailing: trailing,
      onTap: !tappable
          ? null
          : s is UpdateFailed
              ? (s.reinstall ? () => launchUrl(Uri.parse(releasesPageUrl), mode: LaunchMode.externalApplication) : () {
                  updater.clearFailure();
                  if (s.release == null) updater.check();
                })
              : updater.check,
    );
  }
}
