import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/core/utils/late_copy_stub.dart'
    if (dart.library.js_interop) 'package:inteshar/core/utils/late_copy_web.dart' as platform;

/// PROD-185: a copy that starts inside a tap and gets its text later.
///
/// Safari lets a page copy only as part of a tap, and a tap counts for about a second. «بيع ونسخ» has its text only once
/// the sale is answered: later than that, Safari refused and the customer got whatever was copied before.
abstract interface class LateCopy {
  /// The text is there. True when it is on the clipboard.
  Future<bool> fill(String text);

  /// There will be no text: the clipboard keeps what it has.
  void cancel();
}

/// Starts one; call it in the tap itself, before anything is awaited. Null where it isn't needed (the installed app) or
/// not known (an old browser): copy the plain way there.
final startCopyProvider = Provider<LateCopy? Function()>((_) => platform.startCopy);
