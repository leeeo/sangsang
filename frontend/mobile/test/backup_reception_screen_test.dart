// Verified on the VM (file export). The web build's QR export branch is
// unverified: `flutter test --platform chrome` never finishes loading on the
// build PC, and the real web build hangs in the ledger database (also on main).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sangbu_sangjo/data/backup_qr.dart';
import 'package:sangbu_sangjo/data/local_store.dart';
import 'package:sangbu_sangjo/data/reception_store.dart';
import 'package:sangbu_sangjo/data/wedding_guests.dart';
import 'package:sangbu_sangjo/providers/auth_provider.dart';
import 'package:sangbu_sangjo/screens/backup/backup_qr_screen.dart';
import 'package:sangbu_sangjo/screens/backup/backup_screen.dart';

import 'fixtures/reception_fixture.dart';

class _Ledger implements LocalStore {
  @override
  Future<Map<String, dynamic>> exportBackup() async => {
    'app': 'sangbu-sangjo',
    'schema': 1,
    'profile': <Object>[],
    'categories': <Object>[],
    'relationships': <Object>[],
    'transactions': <Object>[],
  };

  @override
  Future<({int added, int overwritten})> previewBackup(
    Map<String, dynamic> data,
  ) async => (added: 0, overwritten: 0);

  @override
  Future<int> importBackup(Map<String, dynamic> data) async => 0;

  @override
  Future<bool> hasTransactions() async => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Auth extends AuthProvider {
  @override
  Future<void> fetchMe() async {}
}

Widget _app(Widget screen) => ChangeNotifierProvider<AuthProvider>(
  create: (_) => _Auth(),
  child: MaterialApp(
    home: screen,
    routes: {'/home': (_) => const Scaffold()},
  ),
);

Uint8List _backupFile() => Uint8List.fromList(
  utf8.encode(
    jsonEncode({
      'app': 'sangbu-sangjo',
      'schema': 2,
      'profile': <Object>[],
      'categories': <Object>[],
      'relationships': <Object>[],
      'transactions': <Object>[],
      'reception': desk(),
      'wedding_guests': guests(),
    }),
  ),
);

void main() {
  testWidgets('복원 확인창이 축의대·하객 건수를 보여주고 확인 뒤에 저장한다', (tester) async {
    await seedDevice();
    await tester.pumpWidget(
      _app(BackupScreen(sharedBackup: _backupFile(), store: _Ledger())),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('축의대 접수 2건을 추가하고, 0건을 덮어써요'), findsOneWidget);
    expect(find.textContaining('하객 2명을 추가하고, 0명을 덮어써요'), findsOneWidget);
    expect(find.textContaining('PIN은 백업할 때의 번호'), findsOneWidget);
    expect(await ReceptionStore.load(), isNull);

    await tester.tap(find.text('덮어쓰고 가져오기'));
    await tester.pumpAndSettle();
    expect((await ReceptionStore.load())!.entries, hasLength(2));
    expect((await WeddingGuests.load()).rows, hasLength(2));
    expect(find.textContaining('축의대 접수 2건, 하객 2명'), findsOneWidget);
  });

  testWidgets('취소하면 축의대·하객 기록을 쓰지 않는다', (tester) async {
    await seedDevice();
    await tester.pumpWidget(
      _app(BackupScreen(sharedBackup: _backupFile(), store: _Ledger())),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(await ReceptionStore.load(), isNull);
  });

  testWidgets('다른 축의대가 있으면 넣지 않는다고 알려준다', (tester) async {
    await seedDevice(
      desk: desk()..['id'] = 'desk-other',
      guests: guests()..['eventId'] = 'other-event',
    );
    await tester.pumpWidget(
      _app(BackupScreen(sharedBackup: _backupFile(), store: _Ledger())),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('백업의 접수 2건은 넣지 않아요'), findsOneWidget);
    expect(find.textContaining('백업의 하객 2명은 넣지 않아요'), findsOneWidget);
  });

  testWidgets(
    '화면에서 만든 백업에 축의대·하객 기록이 담긴다 '
    '(${kIsWeb ? '웹 QR' : 'JSON 파일'})',
    (tester) async {
      await seedDevice(desk: desk(), guests: guests());
      Directory? temp;
      if (!kIsWeb) {
        temp = Directory.systemTemp.createTempSync('sangsang-backup-');
        addTearDown(() => temp!.deleteSync(recursive: true));
        for (final (channel, reply) in [
          ('plugins.flutter.io/path_provider', temp.path),
          ('dev.fluttercommunity.plus/share', 'shared'),
        ]) {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            MethodChannel(channel),
            (_) async => reply,
          );
        }
      }
      await tester.pumpWidget(_app(BackupScreen(store: _Ledger())));
      await tester.pumpAndSettle();
      final tile = find.text(kIsWeb ? '백업 QR 보여주기' : '기록 백업 파일 만들기');
      await tester.scrollUntilVisible(
        tile,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();

      final Uint8List bytes;
      if (kIsWeb) {
        await tester.tap(tile);
        await tester.pumpAndSettle();
        final parts = tester
            .widget<BackupQrDisplay>(find.byType(BackupQrDisplay))
            .parts;
        final receiver = BackupQrReceiver();
        Uint8List? scanned;
        for (final part in parts) {
          scanned = receiver.accept(part);
        }
        bytes = scanned!;
      } else {
        // The file write is real I/O, outside the fake clock.
        await tester.runAsync(() async {
          final written = temp!.watch(events: FileSystemEvent.modify).first;
          await tester.tap(tile);
          await written.timeout(const Duration(seconds: 10));
        });
        bytes = (temp!.listSync().single as File).readAsBytesSync();
      }
      final data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      expect(data['schema'], 2);
      expect(data['reception']['entries'], hasLength(2));
      expect(data['wedding_guests']['rows'], hasLength(2));
    },
  );
}
