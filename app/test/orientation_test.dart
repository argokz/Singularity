import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/main.dart';

void main() {
  test('игра только вертикальная: Android и iPhone — портрет, iOS ещё и перевёрнутый', () {
    expect(portraitOrientations(TargetPlatform.android), [DeviceOrientation.portraitUp]);
    expect(portraitOrientations(TargetPlatform.iOS),
        [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]);
    for (final p in TargetPlatform.values) {
      expect(portraitOrientations(p), isNot(contains(DeviceOrientation.landscapeLeft)));
      expect(portraitOrientations(p), isNot(contains(DeviceOrientation.landscapeRight)));
    }
  });

  test('нативные настройки совпадают с кодом: портрет в манифесте и Info.plist', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:screenOrientation="portrait"'));

    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    List<String> orientations(String key) {
      final start = plist.indexOf('<key>$key</key>');
      expect(start, isNonNegative, reason: key);
      final array = plist.substring(start, plist.indexOf('</array>', start));
      return RegExp(r'<string>(\w+)</string>').allMatches(array).map((m) => m[1]!).toList();
    }

    expect(orientations('UISupportedInterfaceOrientations'), ['UIInterfaceOrientationPortrait']);
    expect(orientations('UISupportedInterfaceOrientations~ipad'),
        ['UIInterfaceOrientationPortrait', 'UIInterfaceOrientationPortraitUpsideDown']);
  });
}
