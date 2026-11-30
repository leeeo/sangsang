import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sangbu_sangjo/data/backup_format.dart';
import 'package:sangbu_sangjo/data/backup_qr.dart';
import 'package:sangbu_sangjo/screens/backup/backup_qr_screen.dart';

import 'backup_transfer_test.dart' show ledger;

void main() {
  for (final count in [36, 200]) {
    for (final width in [390, 1440]) {
      testWidgets(
        '$count records: readable modules and page controls at $width px',
        (tester) async {
          await tester.binding.setSurfaceSize(Size(width.toDouble(), 960));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final data = BackupFormat.encode(ledger(count));
          final parts = BackupQr.encode(data);
          expect(parts, hasLength(count == 36 ? 2 : 5));
          final key = GlobalKey();
          await tester.pumpWidget(
            MaterialApp(
              home: RepaintBoundary(
                key: key,
                child: BackupQrDisplay(parts: parts),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final receiver = BackupQrReceiver();
          Uint8List? restored;
          for (var i = 0; i < parts.length; i++) {
            final page = find.text('백업 QR ${i + 1} / ${parts.length}장');
            expect(page.hitTestable(), findsOneWidget);
            // Read the first black finder run (exactly seven modules) from
            // the painted widget so a smaller layout or denser symbol fails.
            if (i == 0) {
              final qr = find.descendant(
                of: find.bySemanticsLabel('백업 QR 1 / ${parts.length}장'),
                matching: find.byType(CustomPaint),
              );
              final rect = tester.getRect(qr);
              final boundary =
                  key.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary;
              final geometry = await tester.runAsync(() async {
                final picture = await boundary.toImage();
                try {
                  final pixels = (await picture.toByteData())!;
                  bool black(int x, int y) =>
                      pixels.getUint32(4 * (y * picture.width + x)) ==
                      0x000000ff;
                  final y = Iterable<int>.generate(rect.height.toInt())
                      .map((dy) => rect.top.toInt() + dy)
                      .firstWhere(
                        (y) =>
                            black(rect.center.dx.toInt(), y) ||
                            Iterable<int>.generate(
                              rect.width.toInt(),
                            ).any((dx) => black(rect.left.toInt() + dx, y)),
                      );
                  final first = Iterable<int>.generate(rect.width.toInt())
                      .map((dx) => rect.left.toInt() + dx)
                      .firstWhere((x) => black(x, y));
                  var end = first;
                  while (black(end, y)) {
                    end++;
                  }
                  return (
                    pitch: (end - first) ~/ 7,
                    quietX: first - rect.left,
                    quietY: y - rect.top,
                  );
                } finally {
                  picture.dispose();
                }
              });
              expect(
                geometry!.pitch,
                greaterThanOrEqualTo(width == 390 ? 3 : 5),
              );
              expect(geometry.quietX, greaterThanOrEqualTo(geometry.pitch * 4));
              expect(geometry.quietY, greaterThanOrEqualTo(geometry.pitch * 4));
            }
            restored = receiver.accept(parts[i]);
            if (i + 1 < parts.length) {
              await tester.tap(find.text('다음'));
              await tester.pumpAndSettle();
            }
          }
          expect(restored, data);
          expect(
            BackupFormat.decode(restored!)['transactions'],
            hasLength(count),
          );
          await tester.tap(find.text('이전'));
          await tester.pumpAndSettle();
          expect(
            find.text('백업 QR ${parts.length - 1} / ${parts.length}장'),
            findsOneWidget,
          );
        },
      );
    }
  }

  test('original SS1 single-page backup still imports', () {
    const old =
        'SS1:f56bac94:1:1:'
        'eAGdkd9qwjAUxl9Fcm1HEm2nfY7dDSmxjdphm5LUsSIDt3mxPYDDGwUvxv7ghXohu9gT2fYddiqF2W2oWwmUnHPy5'
        'fvl6yMWBMhEivntZk_LfhcClZGyO9xjyCRlxK8CIUPuWCyEQYqpoRGi0foZoSbGsE4wxnAkkKLldjkyz_vIdWC0K2'
        'zW1XqKS-j6zIMWSkevyXBZSqZP8XoAZVtydlD7ugGDMNYW0uUKLoC95F0WusJXHTfIS6FkvmL2tvrlghpNXD2t'
        '2lrmMVeJrG1LRUojOpSZJ3o-OKA4-0ApCjKzrm8LcF1QthyQ2PGKSSabHecyYDKMrCIpjlf3MOFxT0AxWY_S0R'
        'j2_JL7oZXfs1kt0vHH0a9RzsmIrTt126hp5Hey6g6ZXgCDSLmvDpHR_WSkSPZ8A6GW4reXZDr8DpjMFvH8_c-At'
        'OYYlWZL1-jh6Mg_oqvsB6QFwM1ikMyWpfTxIbmd_wC8myST4xNsXH8Cz3grFw==';
    expect(
      BackupFormat.decode(BackupQrReceiver().accept(old)!)['transactions'],
      hasLength(3),
    );
  });
}
