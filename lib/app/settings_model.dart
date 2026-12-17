import 'package:flutter/foundation.dart';

import '../bridge/keyboard_api.g.dart';

/// Settings are owned by Kotlin so the settings app and the keyboard read the same
/// values. This holds a copy and writes every change straight back.
class SettingsModel extends ChangeNotifier {
  SettingsModel(this._host, this.settings, this.env);

  final AppHost _host;
  Settings settings;
  Environment env;
  SetupStatus status = SetupStatus(enabled: false, selected: false);

  static Future<SettingsModel> load() async {
    final host = AppHost();
    final m = SettingsModel(host, await host.getSettings(), await host.getEnvironment());
    await m.refreshStatus();
    return m;
  }

  Future<void> refreshStatus() async {
    status = await _host.getSetupStatus();
    notifyListeners();
  }

  void change(void Function(Settings s) edit) {
    edit(settings);
    _host.saveSettings(settings);
    notifyListeners();
  }

  void openImeSettings() => _host.openImeSettings();
  void showImePicker() => _host.showImePicker();
  Future<void> clearHistory() => _host.clearClipboardHistory();
}
