import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr/qr.dart';

import '../../data/backup_qr.dart';
import '../../widgets/app_shell.dart';

class BackupQrDisplay extends StatefulWidget {
  const BackupQrDisplay({super.key, required this.parts});

  final List<String> parts;

  @override
  State<BackupQrDisplay> createState() => _BackupQrDisplayState();
}

class _BackupQrDisplayState extends State<BackupQrDisplay> {
  int _index = 0;
  late QrImage _image = _makeImage();

  QrImage _makeImage() {
    final payload = QrPayload.fromString(widget.parts[_index]);
    final medium = QrCode(payload: payload);
    // Released Android readers require full 1,200-character non-final
    // chunks. Keep the wire format; reduce the symbol size for dense pages.
    return QrImage(medium.typeNumber <= 25
        ? medium
        : QrCode(payload: payload, errorCorrectLevel: QrErrorCorrectLevel.low));
  }

  void _show(int index) => setState(() {
    _index = index;
    _image = _makeImage();
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('백업 QR 보여주기')),
    body: PageBody(
      maxWidth: 640,
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Android 앱의 기록 보관에서 ‘백업 QR 찍기’를 눌러 주세요.'),
                const SizedBox(height: 8),
                const Text('QR에 장부가 들어 있어요. 다른 사람에게 보여주지 마세요.'),
                if (widget.parts.length > 1) ...[
                  const SizedBox(height: 8),
                  const Text('앱의 읽은 장 수가 늘면 ‘다음’을 눌러 주세요. 안 읽힌 장은 ‘이전’으로 돌아갈 수 있어요.'),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          Center(child: Text('백업 QR ${_index + 1} / ${widget.parts.length}장')),
          if (widget.parts.length > 1)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton(
                  onPressed: _index > 0 ? () => _show(_index - 1) : null,
                  child: const Text('이전'),
                ),
                TextButton(
                  onPressed: _index + 1 < widget.parts.length
                      ? () => _show(_index + 1)
                      : null,
                  child: const Text('다음'),
                ),
              ],
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: AspectRatio(
              aspectRatio: 1,
              child: Semantics(
                image: true,
                label: '백업 QR ${_index + 1} / ${widget.parts.length}장',
                child: CustomPaint(painter: _QrPainter(_image)),
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('닫기'),
          ),
        ],
      ),
    ),
  );
}

class _QrPainter extends CustomPainter {
  const _QrPainter(this.image);

  final QrImage image;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = (size.width / (image.moduleCount + 8)).floorToDouble();
    if (unit < 1) return;
    final offset = ((size.width - unit * image.moduleCount) / 2).floorToDouble();
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final ink = Paint()..color = Colors.black;
    for (var row = 0; row < image.moduleCount; row++) {
      for (var col = 0; col < image.moduleCount; col++) {
        if (image.isDark(row, col)) {
          canvas.drawRect(
            Rect.fromLTWH(offset + col * unit, offset + row * unit, unit, unit),
            ink,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter oldDelegate) => oldDelegate.image != image;
}

class BackupQrScanner extends StatefulWidget {
  const BackupQrScanner({super.key});

  @override
  State<BackupQrScanner> createState() => _BackupQrScannerState();
}

class _BackupQrScannerState extends State<BackupQrScanner> {
  final _camera = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.normal,
    returnImage: false,
  );
  var _receiver = BackupQrReceiver();
  bool _finished = false;
  String? _error;

  @override
  void dispose() {
    _camera.dispose();
    super.dispose();
  }

  void _read(BarcodeCapture capture) {
    if (_finished || !mounted || ModalRoute.of(context)?.isCurrent != true) return;
    for (final code in capture.barcodes) {
      final text = code.rawValue;
      if (text == null) continue;
      try {
        final bytes = _receiver.accept(text);
        if (bytes != null) {
          _finished = true;
          Navigator.pop<Uint8List>(context, bytes);
          return;
        }
        setState(() => _error = null);
      } on FormatException catch (e) {
        setState(() {
          // If the complete sequence was damaged, let the user retry.
          if (_receiver.received == _receiver.total) _receiver = BackupQrReceiver();
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = _receiver.total;
    return Scaffold(
      appBar: AppBar(title: const Text('백업 QR 찍기')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(total == null
                  ? '웹 화면의 백업 QR을 비춰 주세요.'
                  : '$total장 중 ${_receiver.received}장을 읽었어요.'),
            ),
            Expanded(
              child: MobileScanner(
                controller: _camera,
                onDetect: _read,
                errorBuilder: (_, _) => const Center(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('카메라를 열 수 없어요. 카메라 권한을 확인하거나 JSON 파일로 옮겨 주세요.'),
                  ),
                ),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
          ],
        ),
      ),
    );
  }
}
