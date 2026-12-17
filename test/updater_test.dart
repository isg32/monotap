import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:monotap/app/updater.dart';

Map<String, Object?> manifest({String url = 'https://github.com/x/y/releases/download/v1/app-arm64-v8a-release.apk'}) => {
      'version': '1.2.0',
      'notes': ['One', '  ', 'Two'],
      'apks': {
        'arm64-v8a': {'url': url, 'sha256': 'ABCD', 'size': 1000, 'versionCode': 3002},
      },
    };

void main() {
  test('update.json is read for the phone\'s ABI, falling back to arm64', () {
    final r = UpdateRelease.fromManifest(manifest(), 'armeabi-v7a')!;
    expect(r.version, '1.2.0');
    expect(r.versionCode, 3002);
    expect(r.sha256, 'abcd');
    expect(r.notes, ['One', 'Two']);
  });

  test('a manifest pointing at a non-HTTPS url is refused', () {
    expect(UpdateRelease.fromManifest(manifest(url: 'http://example.com/a.apk'), 'arm64-v8a'), isNull);
    expect(UpdateRelease.fromManifest({'apks': 5}, 'arm64-v8a'), isNull);
  });

  test('plain http is accepted only when explicitly allowed (local test server)', () {
    final m = manifest(url: 'http://127.0.0.1:8765/a.apk');
    expect(UpdateRelease.fromManifest(m, 'arm64-v8a'), isNull);
    expect(UpdateRelease.fromManifest(m, 'arm64-v8a', allowInsecure: true), isNotNull);
  });

  test('the update URL points at the Monotap repo', () {
    expect(updateManifestUrl, contains('/monotap/releases/latest/download/update.json'));
  });

  test('pubspec version has a build number above 0 (the versionCode CI compares)', () {
    final v = RegExp(r'^version: (\d+\.\d+\.\d+)\+(\d+)', multiLine: true).firstMatch(File('pubspec.yaml').readAsStringSync())!;
    expect(int.parse(v.group(2)!), greaterThan(0));
  });
}
