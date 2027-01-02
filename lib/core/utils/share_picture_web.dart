import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';
import 'package:web/web.dart' show URL;

/// PROD-213: in a browser the picture is handed over from memory and nothing is saved on the device. The page forgets it
/// afterwards: a shop's page stays open for days.
Future<bool> withPictureFile(Uint8List picture, Future<bool> Function(XFile file) share) async {
  final file = XFile.fromData(picture, mimeType: 'image/jpeg', name: 'card.jpg');
  try {
    return await share(file);
  } finally {
    URL.revokeObjectURL(file.path);
  }
}
