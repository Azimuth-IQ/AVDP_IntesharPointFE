import 'package:flutter/material.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/features/pos/presentation/pos_brand.dart';

/// The POS app-bar title: the owning agent's logo and the shop's own name.
///
/// PROD-011: the client found the bar untidy ("what is this text under the shop name?") and the
/// name cut to "العقل …" on a Sunmi V2. The second line ("العداد المباشر · حُدّث الآن", a freshness
/// stamp) is gone — a failed refresh still shows its own banner on the page — and the name may use
/// two lines, so a normal shop name is shown in full on a 5" screen. The bell beside it (PROD-208) took a button's width
/// from it: a name too long for the two lines is drawn smaller until it stands whole.
class PosAppBarTitle extends StatelessWidget {
  const PosAppBarTitle({
    super.key,
    required this.shopName,
    this.leading = const PosBrandMark(size: 26),
    this.onLongPress,
  });

  final String shopName;

  /// White-label: the owning agent's logo (falls back to the shop's initial), never the Inteshar
  /// star (B-083). Replaceable so the title can be tested without the session providers.
  final Widget leading;

  /// Long-press opens diagnostics (support's way in on a locked-down terminal).
  final VoidCallback? onLongPress;

  static const double _size = 17, _smallest = 12;

  static TextStyle _style(double size, Color color) => IntesharType.codec(
      size: size, w: FontWeight.w800, color: color, letterSpacing: -0.2, height: 1.15);

  /// The largest size at which the whole name stands on two lines.
  TextStyle _fitted(BuildContext context, double width, Color color) {
    final base = DefaultTextStyle.of(context).style;
    for (var size = _size; size > _smallest; size -= 1) {
      final style = _style(size, color);
      final p = TextPainter(
        text: TextSpan(text: shopName, style: base.merge(style)),
        maxLines: 2,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: width);
      final whole = !p.didExceedMaxLines;
      p.dispose();
      if (whole) return style;
    }
    return _style(_smallest, color);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      onLongPress: onLongPress,
      child: Row(
        children: [
          leading,
          const SizedBox(width: 12),
          // Expanded so the name wraps and then ellipsises inside the bar instead of overflowing.
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) => Text(
                shopName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: _fitted(context, box.maxWidth, cs.onSurface),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
