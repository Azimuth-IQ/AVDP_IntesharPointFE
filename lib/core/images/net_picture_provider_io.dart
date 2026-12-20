import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';

/// The picture at [url], kept on the device once it has been shown (PROD-135). See `NetPicture`.
ImageProvider<Object> netPictureProvider(String url) => KeptNetworkImage(url);

/// Where shown pictures are kept: one file per address in the app's cache folder.
///
/// - **Never out of date:** an uploaded picture gets its own address and the server serves it as unchanging, so a
///   file kept under an address is that picture for good. A changed logo or card picture is a new address.
/// - **Only plain addresses are kept.** An address with a query string is a signed, short-lived link (private
///   documents are served that way): it is shown and not kept.
/// - **It can only help.** Every failure here — no storage, a full disk, a damaged file — ends in the picture being
///   downloaded exactly as before.
/// - **It stays small.** Files not shown for [maxAge] go, and the oldest go first when the folder passes
///   [maxBytes]. The folder is the app's cache folder, which Android may also empty when the device is short of
///   space.
class PictureStore {
  PictureStore._();
  static final PictureStore instance = PictureStore._();

  static const int maxBytes = 150 * 1024 * 1024;
  static const Duration maxAge = Duration(days: 60);
  static const String folderName = 'pictures-v1';

  /// Tests point the store at a folder of their own (the plugin that finds the app's cache folder is not there).
  @visibleForTesting
  Future<Directory?> Function()? debugBaseDirectory;

  // The folder once found (or found missing). The VALUE is remembered, not the future that produced it: a finished
  // future delivers in the zone it was made in, and each test runs in a zone of its own.
  Directory? _folder;
  bool _folderKnown = false;
  Future<Directory?>? _opening;

  @visibleForTesting
  void debugReset() {
    _folder = null;
    _folderKnown = false;
    _opening = null;
  }

  /// Whether a picture at [uri] is one to keep.
  static bool keeps(Uri uri) => (uri.scheme == 'https' || uri.scheme == 'http') && !uri.hasQuery;

  Future<Directory?> _directory() async {
    if (_folderKnown) return _folder;
    final dir = await (_opening ??= _open());
    _folder = dir;
    _folderKnown = true;
    _opening = null;
    return dir;
  }

  Future<Directory?> _open() async {
    try {
      // Under `flutter test` nothing is kept unless the test gives a folder of its own: a test must not leave
      // files in — or read pictures from — the machine's real cache folder.
      if (debugBaseDirectory == null && Platform.environment.containsKey('FLUTTER_TEST')) return null;
      final base = debugBaseDirectory != null ? await debugBaseDirectory!() : await getApplicationCacheDirectory();
      if (base == null) return null;
      final dir = Directory('${base.path}${Platform.pathSeparator}$folderName');
      await dir.create(recursive: true);
      unawaited(trim(dir));
      return dir;
    } catch (_) {
      return null; // nowhere to keep pictures: they are downloaded as before
    }
  }

  File _fileFor(Directory dir, Uri uri) =>
      File('${dir.path}${Platform.pathSeparator}${sha1.convert(utf8.encode(uri.toString()))}');

  /// The kept bytes of [uri], or null when it is not kept (or cannot be read).
  Future<Uint8List?> read(Uri uri) async {
    if (!keeps(uri)) return null;
    try {
      final dir = await _directory();
      if (dir == null) return null;
      final file = _fileFor(dir, uri);
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;
      unawaited(_markShown(file));
      return bytes;
    } catch (_) {
      return null;
    }
  }

  /// Keeps [bytes] as the picture at [uri]. Written beside the final name and moved into place, so a picture that
  /// was cut off half-way is never read back as a whole one.
  Future<void> write(Uri uri, Uint8List bytes) async {
    if (!keeps(uri) || bytes.isEmpty) return;
    try {
      final dir = await _directory();
      if (dir == null) return;
      final file = _fileFor(dir, uri);
      final part = File('${file.path}.part');
      await part.writeAsBytes(bytes, flush: true);
      await part.rename(file.path);
    } catch (_) {
      // Not kept this time; nothing else changes.
    }
  }

  Future<void> remove(Uri uri) async {
    try {
      final dir = await _directory();
      if (dir == null) return;
      final file = _fileFor(dir, uri);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  /// A file's date is the last day it was shown — what [trim] goes by. Moved at most once a day per file.
  Future<void> _markShown(File file) async {
    try {
      final now = DateTime.now();
      if (now.difference(await file.lastModified()) > const Duration(days: 1)) await file.setLastModified(now);
    } catch (_) {}
  }

  /// Drops what has not been shown for [maxAge], half-written files, and — past [maxBytes] — the oldest first.
  /// Runs once when the folder is first opened in a run of the app.
  @visibleForTesting
  Future<void> trim(Directory dir, {DateTime? now, int maxBytes = PictureStore.maxBytes}) async {
    try {
      final at = now ?? DateTime.now();
      final kept = <({File file, DateTime shown, int size})>[];
      await for (final entry in dir.list(followLinks: false)) {
        if (entry is! File) continue;
        final stat = await entry.stat();
        final age = at.difference(stat.modified);
        final halfWritten = entry.path.endsWith('.part') && age > const Duration(hours: 1);
        if (halfWritten || age > maxAge) {
          try {
            await entry.delete();
          } catch (_) {}
          continue;
        }
        if (!entry.path.endsWith('.part')) kept.add((file: entry, shown: stat.modified, size: stat.size));
      }
      var total = kept.fold<int>(0, (sum, k) => sum + k.size);
      if (total <= maxBytes) return;
      kept.sort((a, b) => a.shown.compareTo(b.shown)); // the longest unseen first
      for (final k in kept) {
        if (total <= maxBytes * 0.8) break;
        try {
          await k.file.delete();
          total -= k.size;
        } catch (_) {}
      }
    } catch (_) {}
  }
}

/// A network picture that is read from the device when it has been shown before, and downloaded — then kept — when
/// it has not. Everything else is `NetworkImage`: the same client, the same errors, the same retry after a failure.
@immutable
class KeptNetworkImage extends ImageProvider<KeptNetworkImage> {
  const KeptNetworkImage(this.url, {this.scale = 1.0});

  final String url;
  final double scale;

  @override
  Future<KeptNetworkImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture<KeptNetworkImage>(this);

  @override
  ImageStreamCompleter loadImage(KeptNetworkImage key, ImageDecoderCallback decode) {
    final chunkEvents = StreamController<ImageChunkEvent>();
    return MultiFrameImageStreamCompleter(
      codec: _load(key, decode, chunkEvents),
      chunkEvents: chunkEvents.stream,
      scale: key.scale,
      debugLabel: key.url,
      informationCollector: () => <DiagnosticsNode>[
        DiagnosticsProperty<ImageProvider>('Image provider', this),
        DiagnosticsProperty<KeptNetworkImage>('Image key', key),
      ],
    );
  }

  static final HttpClient _sharedHttpClient = HttpClient()..autoUncompress = false;

  /// The client `NetworkImage` uses, including its test hook, so a test that feeds pictures to `Image.network`
  /// feeds this too.
  static HttpClient get _httpClient {
    HttpClient? client;
    assert(() {
      if (debugNetworkImageHttpClientProvider != null) client = debugNetworkImageHttpClientProvider!();
      return true;
    }());
    return client ?? _sharedHttpClient;
  }

  Future<ui.Codec> _load(
      KeptNetworkImage key, ImageDecoderCallback decode, StreamController<ImageChunkEvent> chunkEvents) async {
    try {
      final uri = Uri.base.resolve(key.url);
      final store = PictureStore.instance;

      final kept = await store.read(uri);
      if (kept != null) {
        try {
          return await decode(await ui.ImmutableBuffer.fromUint8List(kept));
        } catch (_) {
          await store.remove(uri); // a damaged file: fetch the picture again, below
        }
      }

      final bytes = await _download(uri, chunkEvents);
      final codec = await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
      // Kept only once it has decoded: something that is not a picture is never stored.
      unawaited(store.write(uri, bytes));
      return codec;
    } catch (_) {
      // As NetworkImage does: forget the failed load so the next time the picture is shown it is tried again.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    } finally {
      unawaited(chunkEvents.close());
    }
  }

  static Future<Uint8List> _download(Uri uri, StreamController<ImageChunkEvent> chunkEvents) async {
    final request = await _httpClient.getUrl(uri);
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      // Drain, so the connection can be used again.
      await response.drain<List<int>>(<int>[]);
      throw NetworkImageLoadException(statusCode: response.statusCode, uri: uri);
    }
    final bytes = await consolidateHttpClientResponseBytes(
      response,
      onBytesReceived: (int cumulative, int? total) =>
          chunkEvents.add(ImageChunkEvent(cumulativeBytesLoaded: cumulative, expectedTotalBytes: total)),
    );
    if (bytes.lengthInBytes == 0) throw Exception('The picture at $uri is an empty file');
    return bytes;
  }

  @override
  bool operator ==(Object other) =>
      other.runtimeType == runtimeType && other is KeptNetworkImage && other.url == url && other.scale == scale;

  @override
  int get hashCode => Object.hash(url, scale);

  @override
  String toString() => '${objectRuntimeType(this, 'KeptNetworkImage')}("$url", scale: ${scale.toStringAsFixed(1)})';
}
