import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// PROD-213: [picture] as a file of our own for the time of [share]. Given the bytes alone, the share package writes a new
/// file for every share and never removes it; each would hold a sold card's code. (The copy it makes for the other app goes
/// with the next share.)
Future<bool> withPictureFile(Uint8List picture, Future<bool> Function(XFile file) share) async {
  final file = File('${(await getTemporaryDirectory()).path}/card.jpg')..writeAsBytesSync(picture);
  try {
    return await share(XFile(file.path, mimeType: 'image/jpeg'));
  } finally {
    try {
      file.deleteSync();
    } catch (_) {}
  }
}
