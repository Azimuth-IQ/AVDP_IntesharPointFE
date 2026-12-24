import 'package:flutter/painting.dart';

/// On the web the browser keeps pictures itself (the server marks them as never changing), so this is the plain
/// network picture. The device-side store lives in `net_picture_provider_io.dart`.
///
/// `fallback`: a page may only read another site's picture when that site allows it. Nojoom's picture address does
/// not, so its cards showed the grey «no picture» box on the website while the POS app drew them (24 Dec). When
/// reading fails, the browser shows the picture itself, as on any web page. Our own pictures are read as before.
ImageProvider<Object> netPictureProvider(String url) =>
    NetworkImage(url, webHtmlElementStrategy: WebHtmlElementStrategy.fallback);
