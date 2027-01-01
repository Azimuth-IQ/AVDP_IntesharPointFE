import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:inteshar/core/utils/late_copy.dart';
import 'package:web/web.dart' as web;

LateCopy? startCopy() {
  try {
    return _WebCopy();
  } catch (_) {
    return null; // this browser knows no copy that is filled later
  }
}

class _WebCopy implements LateCopy {
  final _text = Completer<web.Blob>();
  late final Future<bool> _written;

  _WebCopy() {
    final item = web.ClipboardItem(JSObject()..['text/plain'] = _text.future.toJS);
    _written = web.window.navigator.clipboard.write([item].toJS).toDart.then((_) => true, onError: (_) => false);
  }

  @override
  Future<bool> fill(String text) {
    if (!_text.isCompleted) _text.complete(web.Blob([text.toJS].toJS, web.BlobPropertyBag(type: 'text/plain')));
    return _written.timeout(const Duration(seconds: 2), onTimeout: () => false);
  }

  @override
  void cancel() {
    if (!_text.isCompleted) _text.completeError('nothing to copy');
  }
}
