import 'dart:typed_data';

void downloadTextFile(String fileName, String content, String mimeType) {
  throw UnsupportedError('downloadTextFile is only available on web');
}

void downloadBytesFile(String fileName, Uint8List bytes, String mimeType) {
  throw UnsupportedError('downloadBytesFile is only available on web');
}
