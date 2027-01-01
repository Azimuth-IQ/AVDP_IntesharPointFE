import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// PROD-185: pasting into a field that already has text, on an iPhone. Only a real (or simulated) iPhone shows whether the
/// menu comes; what stands here is the part that made it come (1 Jan 2027, iOS 26.5), and the limits it must keep.
void main() {
  final start = File('web/flutter_bootstrap.js').readAsStringSync();

  test('a tap on the field being typed in is kept from the engine, only while the keyboard is up', () {
    expect(start, contains("document.addEventListener('click'"));
    expect(start, contains('event.stopImmediatePropagation()'));
    expect(start, contains("field.classList.contains('flt-text-editing')"), reason: "Flutter's own field and nothing else");
    expect(start, contains('field === document.activeElement'));
    expect(start, contains('view.height * view.scale < window.innerHeight - 120'), reason: 'else the page jumps');
    expect(start, contains('/iPhone|iPad|iPod|Macintosh/'), reason: 'an Android phone and a computer have their menu');
  });

  // The engine must still call its field that way, or the lines above do nothing.
  test("the engine's field still has that name", () {
    final root = Platform.environment['FLUTTER_ROOT'];
    final engine = File('$root/bin/cache/flutter_web_sdk/lib/_engine/engine/text_editing/text_editing.dart');
    if (root == null || !engine.existsSync()) return markTestSkipped("Flutter's website engine is not on this computer");
    expect(engine.readAsStringSync(), contains("'flt-text-editing'"));
  });

  test('the site still starts after these lines', () => expect(start.trimRight(), endsWith('_flutter.loader.load();')));
}
