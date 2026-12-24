import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/images/net_picture_provider_web.dart' as web;

void main() {
  // 24 Dec: the website showed Nojoom's cards with the grey «no picture» box. Their picture address answers without
  // `Access-Control-Allow-Origin`, so the page may show the picture but not read it.
  test('on the website a picture another site does not let us read is still shown', () {
    final p = web.netPictureProvider('https://supplier.example/card.webp') as NetworkImage;
    expect(p.url, 'https://supplier.example/card.webp');
    expect(p.webHtmlElementStrategy, WebHtmlElementStrategy.fallback);
    expect(p.headers, isNull, reason: 'with headers the browser is never asked to show it itself');
  });
}
