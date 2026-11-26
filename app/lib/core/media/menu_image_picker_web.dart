import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:app/core/media/picked_menu_image.dart';

const int _kMenuImageSize = 400;

/// Opens a browser file picker (`image/webp,image/jpeg,image/png`), center-crops
/// and resizes the chosen image onto an offscreen `400×400` `<canvas>`, encodes
/// it as `image/webp` (quality `0.82`) with fallback to `image/jpeg` (quality
/// `0.85`), and returns a [PickedMenuImage].
Future<PickedMenuImage?> pickMenuImageImpl() {
  final completer = Completer<PickedMenuImage?>();
  final doc = globalContext['document']! as JSObject;
  final input = doc.callMethod<JSObject>('createElement'.toJS, 'input'.toJS)
    ..['type'] = 'file'.toJS
    ..['accept'] = 'image/webp,image/jpeg,image/png'.toJS;

  void finish(PickedMenuImage? result) {
    if (!completer.isCompleted) {
      completer.complete(result);
    }
  }

  input['oncancel'] = ((JSAny? _) => finish(null)).toJS;
  input['onchange'] = ((JSAny? _) {
    final files = input['files'] as JSObject?;
    final len = (files?['length'] as JSNumber?)?.toDartInt ?? 0;
    if (files == null || len == 0) {
      finish(null);
      return;
    }
    final file = files.callMethod<JSObject>('item'.toJS, 0.toJS);
    final readerCtor = globalContext['FileReader']! as JSFunction;
    final reader = readerCtor.callAsConstructor<JSObject>();
    reader['onerror'] = ((JSAny? _) => finish(null)).toJS;
    reader['onload'] = ((JSAny? _) {
      final rawUrl = (reader['result'] as JSString?)?.toDart;
      if (rawUrl == null || rawUrl.isEmpty) {
        finish(null);
        return;
      }
      unawaited(_normalizeMenuImageViaCanvas(doc, rawUrl).then(finish));
    }).toJS;
    reader.callMethod<JSAny?>('readAsDataURL'.toJS, file);
  }).toJS;

  input.callMethod<JSAny?>('click'.toJS);
  return completer.future;
}

Future<PickedMenuImage?> _normalizeMenuImageViaCanvas(
  JSObject doc,
  String srcDataUrl,
) {
  final completer = Completer<PickedMenuImage?>();
  final imgCtor = globalContext['Image']! as JSFunction;
  final img = imgCtor.callAsConstructor<JSObject>();
  img['onerror'] = ((JSAny? _) {
    if (!completer.isCompleted) completer.complete(null);
  }).toJS;
  img['onload'] = ((JSAny? _) {
    try {
      final nw = ((img['naturalWidth'] as JSNumber?)?.toDartInt ?? 400).clamp(
        1,
        8192,
      );
      final nh = ((img['naturalHeight'] as JSNumber?)?.toDartInt ?? 400).clamp(
        1,
        8192,
      );
      final side = math.min(nw, nh);
      final sx = (nw - side) / 2.0;
      final sy = (nh - side) / 2.0;

      final canvas =
          doc.callMethod<JSObject>('createElement'.toJS, 'canvas'.toJS)
            ..['width'] = _kMenuImageSize.toJS
            ..['height'] = _kMenuImageSize.toJS;
      canvas.callMethod<JSObject>('getContext'.toJS, '2d'.toJS)
        ..['fillStyle'] = '#FFFFFF'.toJS
        ..callMethod<JSAny?>(
          'fillRect'.toJS,
          0.toJS,
          0.toJS,
          _kMenuImageSize.toJS,
          _kMenuImageSize.toJS,
        )
        ..callMethodVarArgs<JSAny?>('drawImage'.toJS, <JSAny?>[
          img,
          sx.toJS,
          sy.toJS,
          side.toJS,
          side.toJS,
          0.toJS,
          0.toJS,
          _kMenuImageSize.toJS,
          _kMenuImageSize.toJS,
        ]);

      var out = canvas
          .callMethod<JSString>('toDataURL'.toJS, 'image/webp'.toJS, 0.82.toJS)
          .toDart;
      var mimeType = 'image/webp';
      var ext = 'webp';
      if (!out.startsWith('data:image/webp')) {
        out = canvas
            .callMethod<JSString>(
              'toDataURL'.toJS,
              'image/jpeg'.toJS,
              0.85.toJS,
            )
            .toDart;
        mimeType = 'image/jpeg';
        ext = 'jpg';
      }
      final bytes = _decodeDataUrlBytes(out);
      if (bytes == null || bytes.isEmpty) {
        if (!completer.isCompleted) completer.complete(null);
        return;
      }
      if (!completer.isCompleted) {
        completer.complete(
          PickedMenuImage(
            bytes: bytes,
            mimeType: mimeType,
            ext: ext,
            previewDataUrl: out,
          ),
        );
      }
    } on Object {
      if (!completer.isCompleted) completer.complete(null);
    }
  }).toJS;
  img['src'] = srcDataUrl.toJS;
  return completer.future;
}

Uint8List? _decodeDataUrlBytes(String dataUrl) {
  final comma = dataUrl.indexOf(',');
  if (comma < 0) return null;
  final b64 = dataUrl.substring(comma + 1).trim();
  if (b64.isEmpty) return null;
  try {
    return base64Decode(b64);
  } on Object {
    return null;
  }
}
