import 'package:inteshar/core/utils/hand_off.dart';
import 'package:share_plus/share_plus.dart';

/// Opens the phone's share window (WhatsApp, SMS…) with [text]. The app sends the cashier there itself, so coming back
/// asks for no code and leaves the page as it was ([HandOff]). Throws when the device has nothing to share with.
Future<void> shareText(String text) async {
  HandOff.mark();
  await SharePlus.instance.share(ShareParams(text: text));
}
