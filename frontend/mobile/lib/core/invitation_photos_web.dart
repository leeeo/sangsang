import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:web/web.dart' as web;

Future<List<Uint8List>> pickInvitationPhotos(int available) async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = 'image/jpeg,image/png,image/webp'
    ..multiple = available > 1;
  final done = Completer<List<Uint8List>>();
  input.oncancel = ((web.Event _) => done.complete([])).toJS;
  input.onchange = ((web.Event _) {
    unawaited(
      _read(
        input.files,
        available,
      ).then(done.complete, onError: done.completeError),
    );
  }).toJS;
  input.click();
  return done.future;
}

Future<List<Uint8List>> _read(web.FileList? files, int available) async {
  if (files == null) return [];
  if (files.length > available) {
    throw const FormatException('사진은 최대 3장까지 넣을 수 있어요.');
  }
  return [
    for (var i = 0; i < files.length; i++) await _reencode(files.item(i)!),
  ];
}

Future<Uint8List> _reencode(web.File file) async {
  const types = {'image/jpeg', 'image/png', 'image/webp'};
  if (!types.contains(file.type) || file.size > 12 * 1024 * 1024) {
    throw const FormatException('12MB 이하의 JPG, PNG, WebP 사진을 골라 주세요.');
  }
  final bitmap = await web.window.createImageBitmap(file).toDart;
  try {
    final longest = math.max(bitmap.width, bitmap.height);
    if (longest == 0 || bitmap.width * bitmap.height > 50 * 1000 * 1000) {
      throw const FormatException('해상도가 너무 높아요. 작은 사진을 골라 주세요.');
    }
    final ratio = math.min(1.0, 1280 / longest);
    final canvas = web.HTMLCanvasElement()
      ..width = math.max(1, (bitmap.width * ratio).round())
      ..height = math.max(1, (bitmap.height * ratio).round());
    final context = canvas.getContext('2d')! as web.CanvasRenderingContext2D;
    context.fillStyle = '#fff'.toJS;
    context.fillRect(0, 0, canvas.width, canvas.height);
    context.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    // Canvas encodes pixels only; the selected File never goes to the network.
    final result = Completer<web.Blob?>();
    canvas.toBlob(
      ((web.Blob? blob) => result.complete(blob)).toJS,
      'image/jpeg',
      .81.toJS,
    );
    final blob = await result.future;
    if (blob == null || blob.type != 'image/jpeg' || blob.size > 650000) {
      throw const FormatException('사진을 줄이지 못했어요. 작은 사진을 골라 주세요.');
    }
    return (await blob.arrayBuffer().toDart).toDart.asUint8List();
  } finally {
    bitmap.close();
  }
}
