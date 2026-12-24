@TestOn('mac-os || linux')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// PROD-155: after an update the website drew nothing where a NEW icon should be, for up to a week. Every build has
/// its own icon font under one and the same name, and browsers were told to keep it for 7 days.
void main() {
  late Directory assets;
  File manifest() => File('${assets.path}/FontManifest.json');

  void build({required String icons, bool withIcons = true}) {
    File('${assets.path}/fonts/MaterialIcons-Regular.otf')
      ..createSync(recursive: true)
      ..writeAsStringSync(icons);
    manifest().writeAsStringSync('[{"family":"JetBrainsMono","fonts":[{"weight":400,"asset":"assets/fonts/mono/JetBrainsMono-Regular.ttf"}]}'
        '${withIcons ? ',{"family":"MaterialIcons","fonts":[{"asset":"fonts/MaterialIcons-Regular.otf"}]}' : ''}]');
  }

  ProcessResult stamp() => Process.runSync('sh', ['tool/stamp_web_fonts.sh', assets.path]);
  String? address() => RegExp(r'"(fonts/MaterialIcons-Regular\.otf[^"]*)"').firstMatch(manifest().readAsStringSync())?.group(1);

  setUp(() => assets = Directory.systemTemp.createTempSync('web_assets'));
  tearDown(() => assets.deleteSync(recursive: true));

  test('another icon font gets another address; the same font keeps its address', () {
    build(icons: 'the icons of build 1');
    expect(stamp().exitCode, 0);
    final first = address();
    expect(first, matches(r'^fonts/MaterialIcons-Regular\.otf\?v=\d+$'));

    build(icons: 'the icons of build 2, with a lorry');
    stamp();
    expect(address(), isNot(first));

    build(icons: 'the icons of build 1');
    stamp();
    expect(address(), first);
  });

  test('the other fonts keep their plain address, and stamping twice changes nothing', () {
    build(icons: 'x');
    stamp();
    final once = manifest().readAsStringSync();
    expect(once, contains('"assets/fonts/mono/JetBrainsMono-Regular.ttf"'));
    expect(stamp().exitCode, 0);
    expect(manifest().readAsStringSync(), once);
  });

  test('a build whose icon font cannot be found does not pass', () {
    build(icons: 'x', withIcons: false);
    expect(stamp().exitCode, isNot(0));
  });

  test('the image stamps the fonts, and the server lets no browser keep what is under /assets/', () {
    expect(File('Dockerfile').readAsStringSync(), contains('stamp_web_fonts.sh /usr/share/nginx/html/assets'));
    final rule = RegExp(r'location \^~ /assets/ \{([^}]*)\}').firstMatch(File('nginx.conf').readAsStringSync())?.group(1);
    expect(rule, contains('expires -1;'));
  });
}
