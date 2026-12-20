import 'package:flutter/widgets.dart';

import 'net_picture_provider_web.dart' if (dart.library.io) 'net_picture_provider_io.dart';

export 'net_picture_provider_web.dart' if (dart.library.io) 'net_picture_provider_io.dart'
    show netPictureProvider;

/// PROD-135 (20 Dec): a picture from the network that the device KEEPS.
///
/// A drop-in for `Image.network` — the same options, the same look, the same error and loading builders. The one
/// difference is on a POS (Android): the first time a picture is shown it is saved to the app's cache folder, and
/// from then on it is read from there — no download, also with no connection.
///
/// Why: `Image.network` keeps a picture in memory only. Every time the app was opened again, or Android took it out
/// of memory, every picture on the screen was downloaded again — 25–31 MB and about 350 pictures per shop per day on
/// production, which took the month's data past the plan by 18 Dec and is paid for a second time by each shop on its
/// own line. The server already says a picture never changes (each upload gets its own address,
/// `cache-control: immutable`); the app had nowhere to keep it.
///
/// On the web nothing changes: the browser already keeps pictures. Not for upload previews or anything behind a
/// signed address — see [netPictureProvider].
class NetPicture extends StatelessWidget {
  const NetPicture(
    this.url, {
    super.key,
    this.width,
    this.height,
    this.fit,
    this.cacheWidth,
    this.cacheHeight,
    this.errorBuilder,
    this.loadingBuilder,
    this.semanticLabel,
    this.excludeFromSemantics = false,
    this.opacity,
    this.filterQuality = FilterQuality.medium,
  });

  final String url;
  final double? width;
  final double? height;
  final BoxFit? fit;

  /// Decode size, as on `Image.network` — a tile decodes at tile size, not at the picture's full size.
  final int? cacheWidth;
  final int? cacheHeight;
  final ImageErrorWidgetBuilder? errorBuilder;
  final ImageLoadingBuilder? loadingBuilder;
  final String? semanticLabel;
  final bool excludeFromSemantics;
  final Animation<double>? opacity;
  final FilterQuality filterQuality;

  @override
  Widget build(BuildContext context) => Image(
        image: ResizeImage.resizeIfNeeded(cacheWidth, cacheHeight, netPictureProvider(url)),
        width: width,
        height: height,
        fit: fit,
        errorBuilder: errorBuilder,
        loadingBuilder: loadingBuilder,
        semanticLabel: semanticLabel,
        excludeFromSemantics: excludeFromSemantics,
        opacity: opacity,
        filterQuality: filterQuality,
      );
}
