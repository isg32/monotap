import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'updater_channel.dart';

/// The latest GitHub release's `update.json` (see .github/workflows/release.yml).
/// A build can point elsewhere with --dart-define=MONOTAP_UPDATE_URL (a local test server).
const updateManifestUrl = String.fromEnvironment(
  'MONOTAP_UPDATE_URL',
  defaultValue: 'https://github.com/isg32/monotap/releases/latest/download/update.json',
);

/// The releases page, for a phone that has to reinstall once by hand.
const releasesPageUrl = 'https://github.com/isg32/monotap/releases/latest';

const monotapPackage = 'com.isg32.monotap';

/// A newer Monotap, for this phone's ABI.
class UpdateRelease {
  const UpdateRelease({
    required this.version,
    required this.notes,
    required this.url,
    required this.sha256,
    required this.size,
    required this.versionCode,
  });

  final String version;
  final List<String> notes;
  final String url;
  final String sha256;
  final int size;
  final int versionCode;

  /// The release in an `update.json` for [abi], or null when it has no APK for it (or isn't readable).
  ///
  /// [allowInsecure] accepts plain http, for testing against a local server in non-release builds.
  static UpdateRelease? fromManifest(Map<String, Object?> j, String? abi, {bool allowInsecure = false}) {
    final apks = j['apks'];
    if (apks is! Map) return null;
    final apk = apks[abi ?? 'arm64-v8a'] ?? apks['arm64-v8a'];
    if (apk is! Map) return null;
    final url = apk['url'], sha = apk['sha256'], size = apk['size'], code = apk['versionCode'];
    if (url is! String || sha is! String || size is! num || code is! num) return null;
    // Only ever fetch from GitHub over HTTPS: a tampered manifest must not point elsewhere.
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.scheme == 'https' || (allowInsecure && uri.scheme == 'http'))) return null;
    return UpdateRelease(
      version: (j['version'] as String?) ?? '',
      notes: [
        for (final n in (j['notes'] as List?) ?? const [])
          if (n is String && n.trim().isNotEmpty) n.trim(),
      ],
      url: url,
      sha256: sha.toLowerCase(),
      size: size.toInt(),
      versionCode: code.toInt(),
    );
  }

  String get sizeLabel {
    final mb = size / (1024 * 1024);
    return mb >= 10 ? '${mb.round()} MB' : '${mb.toStringAsFixed(1)} MB';
  }
}

/// Where an update is.
sealed class UpdateState {
  const UpdateState();
  UpdateRelease? get release => null;
}

class UpdateIdle extends UpdateState {
  const UpdateIdle();
}

class UpdateChecking extends UpdateState {
  const UpdateChecking();
}

class UpdateUpToDate extends UpdateState {
  const UpdateUpToDate();
}

class UpdateAvailable extends UpdateState {
  const UpdateAvailable(this.release);
  @override
  final UpdateRelease release;
}

class UpdateDownloading extends UpdateState {
  const UpdateDownloading(this.release, this.received);
  @override
  final UpdateRelease release;
  final int received;
  double get progress => release.size == 0 ? 0 : (received / release.size).clamp(0.0, 1.0);
}

/// Downloaded and checked; installing is one tap.
class UpdateReady extends UpdateState {
  const UpdateReady(this.release, this.path);
  @override
  final UpdateRelease release;
  final String path;
}

/// Android needs "Install unknown apps" allowed for Monotap first.
class UpdateNeedsPermission extends UpdateState {
  const UpdateNeedsPermission(this.release, this.path);
  @override
  final UpdateRelease release;
  final String path;
}

class UpdateInstalling extends UpdateState {
  const UpdateInstalling(this.release, {this.confirming = false});
  @override
  final UpdateRelease release;

  /// Android's confirm screen is up.
  final bool confirming;
}

class UpdateFailed extends UpdateState {
  const UpdateFailed(this.message, {this.release, this.reinstall = false});
  final String message;
  @override
  final UpdateRelease? release;

  /// This copy can't be updated in place (signed differently): reinstall it once from GitHub.
  final bool reinstall;
}

/// Over-the-air updates: asks GitHub for a newer Monotap when told to, downloads it, checks
/// its size, hash and signer, and hands it to Android to install. Nothing runs by itself.
class Updater extends ChangeNotifier {
  Updater({UpdatePlatform? platform, http.Client? client, Future<Directory> Function()? dir})
      : _platform = platform ?? ChannelUpdatePlatform(),
        _client = client ?? http.Client(),
        _dir = dir ?? getTemporaryDirectory {
    _results = _platform.results.listen(_onResult);
  }

  final UpdatePlatform _platform;
  final http.Client _client;
  final Future<Directory> Function() _dir;
  StreamSubscription<InstallResult>? _results;
  bool _disposed = false;
  bool _busy = false;

  /// This copy's version, as Android has it.
  Future<Installed> installed() => _platform.info();

  UpdateState _state = const UpdateIdle();
  UpdateState get state => _state;

  set state(UpdateState v) {
    _state = v;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _results?.cancel();
    _client.close();
    super.dispose();
  }

  /// Looks for a newer Monotap.
  Future<void> check() async {
    if (_busy || state is UpdateDownloading || state is UpdateInstalling) return;
    _busy = true;
    state = const UpdateChecking();
    try {
      final me = await _platform.info();
      final res = await _client
          .get(Uri.parse(updateManifestUrl), headers: {'cache-control': 'no-cache'})
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 404) {
        state = const UpdateUpToDate(); // no release yet
        return;
      }
      if (res.statusCode != 200) throw HttpException('${res.statusCode}');
      final release = UpdateRelease.fromManifest(
        jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, Object?>,
        me.abi,
        allowInsecure: !kReleaseMode,
      );
      if (release == null || release.versionCode <= me.versionCode) {
        state = const UpdateUpToDate();
        return;
      }
      final done = File(await _apkPath(release));
      state = done.existsSync() && done.lengthSync() == release.size
          ? UpdateReady(release, done.path)
          : UpdateAvailable(release);
    } on Object {
      state = const UpdateFailed("Couldn't reach GitHub. Check your connection and try again.");
    } finally {
      _busy = false;
    }
  }

  Future<String> _apkPath(UpdateRelease r) async {
    final d = Directory('${(await _dir()).path}/updates');
    if (!d.existsSync()) d.createSync(recursive: true);
    return '${d.path}/${r.versionCode}.apk';
  }

  /// Downloads the available release, resuming a partial download, then checks its size, hash and signer.
  Future<void> download() async {
    final release = state.release;
    if (release == null || _busy) return;
    _busy = true;
    final path = await _apkPath(release);
    final part = File('$path.part');
    var have = part.existsSync() ? part.lengthSync() : 0;
    if (have > release.size) {
      part.deleteSync();
      have = 0;
    }
    state = UpdateDownloading(release, have);
    IOSink? sink;
    try {
      final res = await _get(Uri.parse(release.url), from: have);
      if (res.statusCode == 200) {
        have = 0; // the server sent it all again
        sink = part.openWrite();
      } else if (res.statusCode == 206) {
        sink = part.openWrite(mode: FileMode.append);
      } else if (res.statusCode == 416 && have == release.size) {
        // Already all here.
      } else {
        throw HttpException('${res.statusCode}');
      }
      if (sink != null) {
        var shown = DateTime.fromMillisecondsSinceEpoch(0);
        await for (final chunk in res.stream.timeout(const Duration(seconds: 30))) {
          sink.add(chunk);
          have += chunk.length;
          final now = DateTime.now();
          if (now.difference(shown) > const Duration(milliseconds: 120)) {
            shown = now;
            state = UpdateDownloading(release, have);
          }
        }
        await sink.flush();
        await sink.close();
        sink = null;
      }
      state = UpdateDownloading(release, have);
      if (part.lengthSync() != release.size) throw const _Damaged();
      if ((await sha256.bind(part.openRead()).first).toString() != release.sha256) {
        part.deleteSync();
        throw const _Damaged();
      }
      final apk = part.renameSync(path);
      final me = await _platform.info();
      final c = await _platform.check(apk.path);
      if (!c.valid || c.package != monotapPackage || c.versionCode <= me.versionCode) {
        apk.deleteSync();
        throw const _Damaged();
      }
      if (!c.sameSigner) {
        apk.deleteSync();
        state = UpdateFailed(
          "This copy of Monotap was installed another way, so it can't update itself. "
          'Uninstall it once and install the latest from GitHub; after that, updates come right here.',
          release: release,
          reinstall: true,
        );
        return;
      }
      state = UpdateReady(release, apk.path);
    } on _Damaged {
      state = UpdateFailed('The download was damaged. Try again.', release: release);
    } on Object {
      // Kept: the next try carries on where this one stopped.
      state = UpdateFailed('The download stopped. Try again to carry on.', release: release);
    } finally {
      await sink?.close();
      _busy = false;
    }
  }

  /// Follows GitHub's redirects by hand, so the Range header goes along. Only HTTPS hops.
  Future<http.StreamedResponse> _get(Uri url, {required int from}) async {
    var at = url;
    for (var hop = 0; hop < 6; hop++) {
      final req = http.Request('GET', at)..followRedirects = false;
      if (from > 0) req.headers['range'] = 'bytes=$from-';
      final res = await _client.send(req).timeout(const Duration(seconds: 30));
      if (res.statusCode >= 300 && res.statusCode < 400) {
        final next = res.headers['location'];
        await res.stream.drain<void>();
        if (next == null) break;
        at = at.resolve(next);
        if (at.scheme != 'https' && kReleaseMode) break;
        continue;
      }
      return res;
    }
    throw const HttpException('bad redirect');
  }

  /// Installs the downloaded release, asking for "Install unknown apps" first if needed.
  Future<void> install() async {
    final s = state;
    final (release, path) = switch (s) {
      UpdateReady(:final release, :final path) => (release, path),
      UpdateNeedsPermission(:final release, :final path) => (release, path),
      _ => (null, null),
    };
    if (release == null || path == null) return;
    try {
      if (!File(path).existsSync()) {
        state = UpdateAvailable(release);
        return;
      }
      if (!(await _platform.info()).canInstall) {
        state = UpdateNeedsPermission(release, path);
        return;
      }
      state = UpdateInstalling(release);
      await _platform.install(path);
    } on Object {
      state = UpdateFailed("Couldn't start the install. Try again.", release: release);
    }
  }

  Future<void> allowInstalls() async {
    try {
      await _platform.openInstallSettings();
    } on Object {
      // Nothing to open.
    }
  }

  /// Back from "Install unknown apps": carry on with the install if it was allowed.
  Future<void> resumed() async {
    if (state is UpdateNeedsPermission) await install();
  }

  void clearFailure() {
    final s = state;
    if (s is! UpdateFailed) return;
    state = s.release != null ? UpdateAvailable(s.release!) : const UpdateIdle();
  }

  void _onResult(InstallResult r) {
    final s = state;
    if (s is! UpdateInstalling) return;
    switch (r.code) {
      case InstallResult.pendingUser:
        state = UpdateInstalling(s.release, confirming: true);
      case InstallResult.success:
        break; // Android replaces Monotap and closes it
      case InstallResult.aborted:
        unawaited(_backToReady(s.release));
      default:
        state = UpdateFailed(
          r.code == 7
              ? "This update doesn't fit this phone."
              : r.code == 6
                  ? 'Not enough space on the phone to install it.'
                  : "Couldn't install it${r.message == null ? '' : ' (${r.message})'}. Try again.",
          release: s.release,
        );
    }
  }

  Future<void> _backToReady(UpdateRelease r) async => state = UpdateReady(r, await _apkPath(r));
}

class _Damaged implements Exception {
  const _Damaged();
}
