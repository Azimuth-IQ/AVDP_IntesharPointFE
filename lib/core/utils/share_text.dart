import 'package:inteshar/core/utils/hand_off.dart';
import 'package:share_plus/share_plus.dart';

/// Opens the phone's share window (WhatsApp, SMS…) with [text]. The app sends the cashier there itself, so coming back
/// asks for no code and leaves the page as it was ([HandOff]).
///
/// False when the window was closed without choosing an app. Android's own «Copy» inside the window reads the same, so
/// say «if it wasn't sent», not «it wasn't sent». Throws when the device has nothing to share with, or when a browser no
/// longer counts the tap (Safari, some seconds later); without the switch below it would open an e-mail with the text.
Future<bool> shareText(String text) async {
  HandOff.mark();
  final done = await SharePlus.instance.share(ShareParams(text: text, mailToFallbackEnabled: false));
  return done.status != ShareResultStatus.dismissed;
}
