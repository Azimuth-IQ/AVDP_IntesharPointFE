import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:inteshar/core/images/net_picture.dart';
import 'package:inteshar/core/images/net_picture_provider_io.dart';

/// PROD-135 (20 Dec): every POS downloaded the same pictures again each time the app was opened — 25–31 MB and
/// about 350 pictures per shop per day, which took the month's data past the plan. A picture is now kept on the
/// device the first time it is shown and read from there afterwards.
///
/// These run the real store on a folder of their own, with a counting stand-in for the network.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  late _CountingHttp http;
  final png = Uint8List.fromList(img.encodePng(img.Image(width: 4, height: 3)));
  const logo = 'https://inteshar.example/media/logos/2f6c9d1e/asiacell.png';

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('prod135-');
    PictureStore.instance
      ..debugBaseDirectory = (() async => tmp)
      ..debugReset();
    http = _CountingHttp({logo: png});
    debugNetworkImageHttpClientProvider = () => http;
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  tearDown(() {
    debugNetworkImageHttpClientProvider = null;
    PictureStore.instance
      ..debugBaseDirectory = null
      ..debugReset();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  /// What a second run of the app starts with: nothing in memory, the folder as it was left.
  void restartApp() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    PictureStore.instance.debugReset();
  }

  List<File> keptFiles() => Directory('${tmp.path}/${PictureStore.folderName}').existsSync()
      ? Directory('${tmp.path}/${PictureStore.folderName}').listSync().whereType<File>().toList()
      : <File>[];

  /// Waits for the write that follows a download (it does not hold the picture up) to reach the disk. On a busy
  /// machine that takes longer than any fixed pause — an Android build failed on it on 24 Dec — so this looks until
  /// the whole file is there. If it never comes, the test's own expectation says so.
  Future<void> untilKept([bool Function(File)? and]) async {
    final giveUp = DateTime.now().add(const Duration(seconds: 15));
    while (DateTime.now().isBefore(giveUp)) {
      final files = keptFiles();
      if (files.length == 1 && !files.single.path.endsWith('.part') && (and == null || and(files.single))) return;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  group('a picture is downloaded once', () {
    test('the first showing downloads it and keeps it', () async {
      final image = await _show(const KeptNetworkImage(logo));
      expect((image.width, image.height), (4, 3));
      expect(http.requests, [logo]);
      await untilKept();
      expect(keptFiles(), hasLength(1));
      expect(keptFiles().single.readAsBytesSync(), png, reason: 'the bytes as they came, not a re-encoding');
    });

    test('the next run of the app reads it from the device — no request', () async {
      await _show(const KeptNetworkImage(logo));
      await untilKept();
      restartApp();

      final image = await _show(const KeptNetworkImage(logo));
      expect((image.width, image.height), (4, 3));
      expect(http.requests, [logo], reason: 'still the one download of the first run');
    });

    test('it shows with no connection at all', () async {
      await _show(const KeptNetworkImage(logo));
      await untilKept();
      restartApp();
      http.offline = true;

      final image = await _show(const KeptNetworkImage(logo));
      expect(image.width, 4);
    });

    test('through the widget, with a decode size, like Image.network', () async {
      const widget = NetPicture(logo, cacheWidth: 2);
      final provider = (widget.build(_NoContext()) as Image).image;
      expect(provider, isA<ResizeImage>());
      expect((provider as ResizeImage).imageProvider, const KeptNetworkImage(logo));
      final image = await _show(provider);
      expect(image.width, 2, reason: 'decoded at the size asked for');
      await untilKept();
      expect(keptFiles().single.readAsBytesSync(), png, reason: 'kept at full size, whatever size it was shown at');
    });
  });

  group('what is not kept', () {
    test('a signed, short-lived address (it has a query string) is shown and not kept', () async {
      const signed = 'https://inteshar.example/private/kyc/id-card.png?X-Amz-Signature=abc&X-Amz-Expires=300';
      http.files[signed] = png;
      await _show(const KeptNetworkImage(signed));
      await _settle();
      expect(keptFiles(), isEmpty);

      restartApp();
      await _show(const KeptNetworkImage(signed));
      expect(http.requests, [signed, signed], reason: 'asked for again each time');
      expect(PictureStore.keeps(Uri.parse(signed)), isFalse);
      expect(PictureStore.keeps(Uri.parse(logo)), isTrue);
      expect(PictureStore.keeps(Uri.parse('file:///sdcard/x.png')), isFalse);
    });

    test('an answer that is not a picture fails as before and is not kept', () async {
      const page = 'https://inteshar.example/media/not-a-picture.png';
      http.files[page] = Uint8List.fromList('<html>blocked</html>'.codeUnits);
      await expectLater(_show(const KeptNetworkImage(page)), throwsA(anything));
      await _settle();
      expect(keptFiles(), isEmpty);
    });

    test('a missing picture fails as before, is not kept, and is tried again next time', () async {
      const gone = 'https://inteshar.example/media/gone.png';
      await expectLater(_show(const KeptNetworkImage(gone)), throwsA(isA<NetworkImageLoadException>()));
      await _settle();
      expect(keptFiles(), isEmpty);

      http.files[gone] = png; // it is there now
      final image = await _show(const KeptNetworkImage(gone));
      expect(image.width, 4);
      expect(http.requests, [gone, gone]);
    });
  });

  group('when the folder lets it down, the picture is downloaded as before', () {
    test('a damaged file is thrown away and fetched again', () async {
      await _show(const KeptNetworkImage(logo));
      await untilKept();
      keptFiles().single.writeAsBytesSync('half a pic'.codeUnits);
      restartApp();

      final image = await _show(const KeptNetworkImage(logo));
      expect(image.width, 4);
      expect(http.requests, [logo, logo]);
      await untilKept((f) => f.lengthSync() == png.length);
      expect(keptFiles().single.readAsBytesSync(), png, reason: 'and the good one is kept in its place');
    });

    test('no folder at all: shown, simply not kept', () async {
      PictureStore.instance
        ..debugBaseDirectory = (() async => null)
        ..debugReset();
      final image = await _show(const KeptNetworkImage(logo));
      expect(image.width, 4);
      restartApp();
      await _show(const KeptNetworkImage(logo));
      expect(http.requests, [logo, logo]);
    });

    test('a folder that cannot be written: shown, simply not kept', () async {
      final blocked = File('${tmp.path}/a-file-not-a-folder')..writeAsStringSync('x');
      PictureStore.instance
        ..debugBaseDirectory = (() async => Directory(blocked.path))
        ..debugReset();
      final image = await _show(const KeptNetworkImage(logo));
      expect(image.width, 4);
    });
  });

  group('the folder stays small', () {
    test('what was not shown for 60 days goes; what is shown stays', () async {
      final dir = Directory('${tmp.path}/trim')..createSync();
      final now = DateTime(2026, 12, 21);
      final fresh = File('${dir.path}/fresh')..writeAsBytesSync(List.filled(10, 1));
      final stale = File('${dir.path}/stale')..writeAsBytesSync(List.filled(10, 1));
      final cutOff = File('${dir.path}/cut.part')..writeAsBytesSync(List.filled(10, 1));
      fresh.setLastModifiedSync(now.subtract(const Duration(days: 3)));
      stale.setLastModifiedSync(now.subtract(const Duration(days: 61)));
      cutOff.setLastModifiedSync(now.subtract(const Duration(hours: 2)));

      await PictureStore.instance.trim(dir, now: now);
      expect(fresh.existsSync(), isTrue);
      expect(stale.existsSync(), isFalse);
      expect(cutOff.existsSync(), isFalse, reason: 'a half-written file left by a crash');
    });

    test('past the limit the longest unseen go first', () async {
      final dir = Directory('${tmp.path}/trim2')..createSync();
      final now = DateTime(2026, 12, 21);
      final files = <File>[];
      for (var i = 0; i < 10; i++) {
        final f = File('${dir.path}/p$i')..writeAsBytesSync(List.filled(100, 1));
        f.setLastModifiedSync(now.subtract(Duration(days: 10 - i))); // p0 is the oldest
        files.add(f);
      }
      await PictureStore.instance.trim(dir, now: now, maxBytes: 600); // 1,000 bytes kept, room for 600
      final left = [for (final f in files) if (f.existsSync()) f.uri.pathSegments.last];
      expect(left, ['p6', 'p7', 'p8', 'p9'], reason: 'down to four fifths of the limit, newest kept');
    });

    test('showing a kept picture marks it as shown today', () async {
      await _show(const KeptNetworkImage(logo));
      await untilKept();
      final file = keptFiles().single..setLastModifiedSync(DateTime.now().subtract(const Duration(days: 30)));
      restartApp();
      await _show(const KeptNetworkImage(logo));
      await untilKept((f) => DateTime.now().difference(f.lastModifiedSync()).inHours < 1);
      expect(DateTime.now().difference(file.lastModifiedSync()).inHours, lessThan(1));
    });
  });

  test('two pictures at the same address are the same picture to the memory cache', () {
    expect(const KeptNetworkImage(logo), const KeptNetworkImage(logo));
    expect(const KeptNetworkImage(logo).hashCode, const KeptNetworkImage(logo).hashCode);
    expect(const KeptNetworkImage(logo), isNot(const KeptNetworkImage('$logo.other')));
  });
}

/// Resolves [provider] the way a widget does and returns the decoded picture (or the load's error).
Future<ui.Image> _show(ImageProvider provider) {
  final done = Completer<ui.Image>();
  final stream = provider.resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      if (!done.isCompleted) done.complete(info.image);
      stream.removeListener(listener);
    },
    onError: (error, stack) {
      if (!done.isCompleted) done.completeError(error, stack);
      stream.removeListener(listener);
    },
  );
  stream.addListener(listener);
  return done.future;
}

/// A pause in which a picture that must NOT be kept would have been written.
Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 150));

class _NoContext implements BuildContext {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// ── A stand-in for the network that counts what it is asked for ─────────────────────────────────

class _CountingHttp implements HttpClient {
  _CountingHttp(this.files);
  final Map<String, Uint8List> files;
  final requests = <String>[];
  bool offline = false;

  @override
  bool autoUncompress = false;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    if (offline) throw const SocketException('Failed host lookup');
    requests.add(url.toString());
    return _Request(files[url.toString()]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Request implements HttpClientRequest {
  _Request(this.bytes);
  final Uint8List? bytes;

  @override
  HttpHeaders get headers => _Headers();

  @override
  Future<HttpClientResponse> close() async => _Response(bytes);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Headers implements HttpHeaders {
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  _Response(this.bytes);
  final Uint8List? bytes;

  @override
  int get statusCode => bytes == null ? HttpStatus.notFound : HttpStatus.ok;

  @override
  int get contentLength => bytes?.length ?? 0;

  @override
  HttpClientResponseCompressionState get compressionState => HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream<List<int>>.fromIterable([?bytes])
          .listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
