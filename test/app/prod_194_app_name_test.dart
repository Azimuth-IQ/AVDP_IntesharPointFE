import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// PROD-194 (the client, 31 Dec): «انتشار بالعربي اسم التطبيق»: the name under the icon is Arabic everywhere, while what
/// makes it the same app for the phone (its package) stays: it goes out as an update like any other.
void main() {
  String read(String path) => File(path).readAsStringSync();

  test('Android: the name under the icon', () {
    expect(read('android/app/src/main/AndroidManifest.xml'), contains('android:label="انتشار"'));
    expect(read('android/app/build.gradle.kts'), contains('applicationId = "com.azimuthiraq.inteshar"'));
  });

  test('the website kept on a home screen, and its browser tab', () {
    final manifest = jsonDecode(read('web/manifest.json')) as Map<String, dynamic>;
    expect(manifest['name'], 'انتشار');
    expect(manifest['short_name'], 'انتشار');
    final page = read('web/index.html');
    expect(page, contains('<meta name="apple-mobile-web-app-title" content="انتشار">'));
    expect(page, contains('<title>انتشار</title>'));
    expect(read('lib/app/app.dart'), contains("title: 'انتشار'"));
  });

  test('the iPhone app', () {
    expect(read('ios/Runner/Info.plist'),
        matches(RegExp(r'<key>CFBundleDisplayName</key>\s*<string>انتشار</string>')));
  });
}
