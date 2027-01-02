import 'dart:typed_data';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:inteshar/core/utils/hand_off.dart';
import 'package:inteshar/core/utils/share_picture_web.dart'
    if (dart.library.io) 'package:inteshar/core/utils/share_picture_io.dart';
import 'package:share_plus/share_plus.dart';

/// An iPhone. Two things are different there (PROD-213): WhatsApp takes the text and drops the picture when it gets both,
/// so the picture goes alone and the text waits on the clipboard; and the share window opens only right after a tap, so the
/// picture has to be ready before it.
bool get onIPhone => defaultTargetPlatform == TargetPlatform.iOS;

/// Opens the phone's share window (WhatsApp, SMS…) with [text], and with [picture] (a JPEG) when there is one. The app
/// sends the cashier there itself, so coming back asks for no code and leaves the page as it was ([HandOff]).
///
/// False when the window was closed without choosing an app. Android's own «Copy» inside the window reads the same, so
/// say «if it wasn't sent», not «it wasn't sent». Throws when the device has nothing to share with, or when a browser no
/// longer counts the tap (Safari, some seconds later); without the switches below it would open an e-mail with the text, or
/// save the picture on the device.
Future<bool> shareText(String text, {Uint8List? picture}) async {
  if (picture != null) {
    try {
      return await withPictureFile(
        picture,
        (file) => _open(ShareParams(
          files: [file],
          text: onIPhone ? null : text,
          downloadFallbackEnabled: false,
          mailToFallbackEnabled: false,
        )),
      );
    } catch (_) {
      // This device shares no pictures: the text alone, as before.
    }
  }
  return _open(ShareParams(text: text, mailToFallbackEnabled: false));
}

/// False when the phone refused: a browser takes a copy only from a tap.
Future<bool> copyText(String text) async {
  try {
    await Clipboard.setData(ClipboardData(text: text));
    return true;
  } catch (_) {
    return false;
  }
}

/// [shareText], with the text on the clipboard where that is needed: on an iPhone beside the picture, and on a device that
/// opens no share window (shared: null then).
Future<({bool? shared, bool copied})> shareOrCopy(
  String text, {
  Uint8List? picture,
  Future<bool> Function(String text) copy = copyText,
}) async {
  Future<bool>? copying = picture != null && onIPhone ? copy(text) : null;
  bool? shared;
  try {
    shared = await shareText(text, picture: picture);
  } catch (_) {
    copying ??= copy(text);
  }
  return (shared: shared, copied: await copying ?? false);
}

Future<bool> _open(ShareParams what) async {
  HandOff.mark();
  final done = await SharePlus.instance.share(what);
  return done.status != ShareResultStatus.dismissed;
}
