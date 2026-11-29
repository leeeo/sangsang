import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'backup_format.dart';

abstract final class BackupQr {
  static const chunkSize = 1200;
  static const maxParts = 64;
  static const tooLarge = '장부가 QR로 옮기기에는 커요. JSON 백업 파일로 옮겨 주세요.';
  static final _frame = RegExp(r'^SS1:([0-9a-f]{8}):([1-9][0-9]?):([1-9][0-9]?):([A-Za-z0-9_-]+={0,2})$');

  static List<String> encode(Uint8List bytes) {
    final compressed = const ZLibEncoderWeb().encodeBytes(bytes);
    final checksum = getCrc32(compressed).toRadixString(16).padLeft(8, '0');
    final text = base64Url.encode(compressed);
    final total = (text.length + chunkSize - 1) ~/ chunkSize;
    if (total > maxParts) throw const FormatException(tooLarge);
    return List.generate(total, (i) {
      final end = (i + 1) * chunkSize;
      return 'SS1:$checksum:${i + 1}:$total:${text.substring(i * chunkSize, end < text.length ? end : text.length)}';
    });
  }
}

class BackupQrReceiver {
  String? _checksum;
  int? _total;
  final _parts = <int, String>{};

  int get received => _parts.length;
  int? get total => _total;

  /// Receives out of order; duplicates do not advance progress.
  Uint8List? accept(String text) {
    if (text.length > BackupQr.chunkSize + 20) throw BackupFormat.invalid;
    final frame = BackupQr._frame.firstMatch(text);
    if (frame == null) throw BackupFormat.invalid;
    final checksum = frame[1]!;
    final number = int.parse(frame[2]!);
    final total = int.parse(frame[3]!);
    final part = frame[4]!;
    if (total > BackupQr.maxParts || number > total ||
        part.length > BackupQr.chunkSize || part.length % 4 != 0 ||
        (number != total && (part.length != BackupQr.chunkSize || part.contains('=')))) {
      throw BackupFormat.invalid;
    }
    if (_checksum != null && (_checksum != checksum || _total != total)) {
      throw const FormatException('다른 백업의 QR이에요. 같은 화면에 나온 번호만 찍어 주세요.');
    }
    if (_parts[number] != null && _parts[number] != part) throw BackupFormat.invalid;
    _checksum = checksum;
    _total = total;
    _parts[number] = part;
    if (_parts.length != total) return null;
    try {
      final compressed = base64Url.decode(
        List.generate(total, (i) => _parts[i + 1]!).join(),
      );
      if (getCrc32(compressed) != int.parse(checksum, radix: 16)) {
        throw BackupFormat.invalid;
      }
      return const ZLibDecoder().decodeBytes(
        compressed,
        verify: true,
        throwOnError: true,
        maxOutputSize: BackupFormat.maxBytes,
      );
    } catch (_) {
      throw const FormatException('QR 백업을 열 수 없어요. JSON 백업 파일로 옮겨 주세요.');
    }
  }
}
