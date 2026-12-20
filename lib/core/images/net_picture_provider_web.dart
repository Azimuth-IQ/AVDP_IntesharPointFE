import 'package:flutter/painting.dart';

/// On the web the browser keeps pictures itself (the server marks them as never changing), so this is the plain
/// network picture. The device-side store lives in `net_picture_provider_io.dart`.
ImageProvider<Object> netPictureProvider(String url) => NetworkImage(url);
