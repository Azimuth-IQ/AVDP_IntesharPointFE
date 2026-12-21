import 'dart:convert';

import 'package:dio/dio.dart';

/// PROD-139: asks the web server which build of the website it serves now.
///
/// CI writes a small `build.json` beside the site (`{"build": 412, "commit": "9ebca38"}`); nginx serves it
/// `no-cache`. Any trouble — no file, no connection, not a number — answers null: «unknown», never an error, so a
/// site without the file simply never offers an update.
class WebReleaseSource {
  WebReleaseSource({Dio? dio, Uri? base})
      : _dio = dio ??
            Dio(BaseOptions(connectTimeout: const Duration(seconds: 6), receiveTimeout: const Duration(seconds: 6))),
        _base = base ?? Uri.base;

  final Dio _dio;
  final Uri _base;

  /// The address of `build.json` next to the page, with the minute in the query so nothing on the way answers
  /// with an older copy.
  Uri addressAt(DateTime now) =>
      _base.resolve('build.json').replace(queryParameters: {'t': '${now.millisecondsSinceEpoch ~/ 60000}'});

  /// The build the server serves now, or null when it cannot be told.
  Future<int?> latestBuild() async {
    try {
      final r = await _dio.getUri<String>(addressAt(DateTime.now()), options: Options(responseType: ResponseType.plain));
      return parseBuild(r.data);
    } catch (_) {
      return null;
    }
  }

  /// The build number in the text of `build.json`; null for anything that is not a positive whole number.
  static int? parseBuild(Object? data) {
    Object? d = data;
    if (d is String) {
      try {
        d = jsonDecode(d);
      } catch (_) {
        return null;
      }
    }
    if (d is! Map) return null;
    final b = d['build'];
    final n = switch (b) {
      int v => v,
      double v when v == v.roundToDouble() => v.toInt(),
      String v => int.tryParse(v.trim()),
      _ => null,
    };
    return (n != null && n > 0) ? n : null;
  }
}
