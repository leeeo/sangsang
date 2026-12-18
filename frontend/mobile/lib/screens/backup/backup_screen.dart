import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/file_download.dart';
import '../../core/app_config.dart';
import '../../core/browser_storage.dart';
import '../../core/import_file.dart';
import '../../data/backup_format.dart';
import '../../data/backup_qr.dart';
import '../../data/local_store.dart';
import '../../data/reception_backup.dart';
import '../../data/reception_store.dart' show ReceptionSession;
import '../../data/web_backup_reminder.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/android_app_card.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/delayed_spinner.dart';
import 'backup_qr_screen.dart';
import 'ledger_import_screen.dart';

/// 데이터 백업/복원 화면 (로컬 모드 전용).
/// - 전체 백업(JSON): 재설치·기기변경 대비 복원 가능한 파일
/// - 거래 CSV: 엑셀에서 열어보기용
/// - 가져오기(JSON): 백업 파일로 복원
class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key, this.sharedBackup, LocalStore? store})
    : _storeOverride = store;

  final Uint8List? sharedBackup;
  final LocalStore? _storeOverride;

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  LocalStore get _store => widget._storeOverride ?? LocalStore.instance;

  bool _busy = false;
  Future<bool>? _webBackupReminder;

  bool get _showWebStorage => kIsWeb && AppConfig.isLocal;

  @override
  void initState() {
    super.initState();
    if (_showWebStorage) _webBackupReminder = _loadWebBackupReminder();
    final bytes = widget.sharedBackup;
    if (bytes != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _importJson(bytes);
      });
    }
  }

  Future<bool> _loadWebBackupReminder() async {
    final lastBackup = readLastWebBackup();
    bool hasRecords = false;
    try {
      hasRecords = await _store.hasTransactions();
    } catch (_) {
      // Don't show a reminder unless the ledger is known to have records.
    }
    return shouldRemindWebBackup(
      hasRecords: hasRecords, lastBackup: await lastBackup, now: DateTime.now(),
    );
  }

  String _todayStamp() {
    final n = DateTime.now();
    return '${n.year}${n.month.toString().padLeft(2, '0')}${n.day.toString().padLeft(2, '0')}';
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg, style: error
          ? TextStyle(color: Theme.of(context).colorScheme.onError)
          : null),
      backgroundColor: error ? Theme.of(context).colorScheme.error : null,
    ));
  }

  /// The backup file: the ledger plus this device's reception records.
  Future<Uint8List> _backupBytes() async => BackupFormat.encode(
    await ReceptionBackup.addTo(await _store.exportBackup()),
  );

  Future<void> _exportJson() async {
    setState(() => _busy = true);
    try {
      final bytes = await _backupBytes();
      final fileName = 'sangsang-backup-${_todayStamp()}.json';
      if (kIsWeb) {
        downloadBytesFile(fileName, bytes, 'application/json');
        if (_showWebStorage) {
          await noteWebBackupDownload();
          if (mounted) {
            setState(() => _webBackupReminder = _loadWebBackupReminder());
          }
        }
        _snack('백업 파일을 내려받았습니다. 안전한 곳에 보관하세요.');
        return;
      }
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$fileName');
      await file.writeAsBytes(bytes);
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/json')],
        subject: '상부상조 백업',
        text: '상부상조 백업 파일입니다. 안전한 곳(드라이브/파일 앱)에 보관하세요.',
      );
    } on FormatException catch (e) {
      _snack('백업 파일을 만들지 못했어요. ${e.message}', error: true);
    } catch (e) {
      debugPrint('Backup export failed: ${e.runtimeType}');
      _snack('백업 파일을 만들지 못했어요. 저장 공간을 확인하고 다시 시도해 주세요.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportCsv() async {
    setState(() => _busy = true);
    try {
      final csv = await _store.exportTransactionsCsv();
      if (kIsWeb) {
        downloadTextFile('sangsang-거래내역-${_todayStamp()}.csv', '\uFEFF$csv', 'text/csv;charset=utf-8');
        return;
      }
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/sangsang-마음기록-${_todayStamp()}.csv');
      // BOM 추가 → 엑셀이 한글을 깨짐 없이 인식
      await file.writeAsString('\uFEFF$csv');
      await Share.shareXFiles(
        [XFile(file.path)],
        subject: '상부상조 주고받은 기록',
      );
    } catch (e) {
      debugPrint('CSV export failed: ${e.runtimeType}');
      _snack('기록 파일을 만들지 못했어요. 다시 시도해 주세요.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showQr() async {
    setState(() => _busy = true);
    try {
      final parts = BackupQr.encode(await _backupBytes());
      if (!mounted) return;
      await Navigator.push<void>(context, MaterialPageRoute(
        builder: (_) => BackupQrDisplay(parts: parts),
      ));
    } on FormatException catch (e) {
      _snack(e.message, error: true);
    } catch (_) {
      _snack('QR을 만들지 못했어요. JSON 백업 파일로 옮겨 주세요.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scanQr() async {
    final bytes = await Navigator.push<Uint8List>(context, MaterialPageRoute(
      builder: (_) => const BackupQrScanner(),
    ));
    if (bytes != null && mounted) await _importJson(bytes);
  }

  Future<void> _importJson([Uint8List? sharedBackup]) async {
    setState(() => _busy = true);
    try {
      final Uint8List bytes;
      if (sharedBackup != null) {
        bytes = sharedBackup;
      } else {
        final file = await pickImportFile(['json']);
        if (file == null || !mounted) return;
        bytes = await readImportFile(file, BackupFormat.maxBytes, BackupFormat.tooLarge);
      }
      await _restoreBackup(bytes);
    } on FormatException catch (e) {
      _snack(e.message, error: true);
    } catch (_) {
      _snack('복원하지 못했어요. 백업 파일을 확인하고 다시 시도해 주세요.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreBackup(Uint8List bytes) async {
    final data = BackupFormat.decode(bytes);
    final preview = await _store.previewBackup(data);
    final reception = await ReceptionBackup.plan(data);
    if (!mounted) return;
    final ReceptionBackup(:entries, :guests, :skippedEntries, :skippedGuests) =
        reception;
    final receptionNotes = [
      if (data.containsKey('reception') && skippedEntries == 0)
        '축의대 접수 ${entries.added}건을 추가하고, ${entries.overwritten}건을 덮어써요. '
            '${reception.needsNewPin ? '축의대 PIN은 백업 파일에 담지 않아요. 이 기기에서 쓸 새 PIN을 정해 주세요.' : '축의대 PIN은 이 기기의 번호 그대로예요.'}',
      if (data.containsKey('wedding_guests') && skippedGuests == 0)
        '하객 ${guests.added}명을 추가하고, ${guests.overwritten}명을 덮어써요.',
      if (skippedEntries > 0)
        '이 기기에 다른 축의대 기록이 있어 백업의 접수 $skippedEntries건은 넣지 않아요. '
            '넣으려면 지금 기록의 CSV를 저장하고 축의대 기록을 지운 뒤 다시 복원해 주세요.',
      if (skippedGuests > 0)
        '이 기기의 하객 명단이 다른 예식이거나 합치면 500명을 넘어 '
            '백업의 하객 $skippedGuests명은 넣지 않아요.',
    ];
    final confirmed = await showDialog<({String pin})>(
      context: context,
      builder: (_) => _RestoreDialog(
        message: [
          '새 기록 ${preview.added}건을 추가하고, 같은 기록 ${preview.overwritten}건을 덮어써요.',
          ...receptionNotes,
          '백업에 있는 프로필도 바뀔 수 있어요. 계속할까요?',
        ].join('\n'),
        needsPin: reception.needsNewPin,
      ),
    );
    if (confirmed == null || !mounted) return;
    final newPin = confirmed.pin;

    // async gap 전에 context 의존 객체를 미리 확보
    final auth = context.read<AuthProvider>();
    final navigator = Navigator.of(context);
    final count = await _store.importBackup(data);
    try {
      await reception.apply(pin: reception.needsNewPin ? newPin : null);
    } catch (_) {
      // 장부는 이미 들어갔다. 다시 복원하면 같은 기록은 덮어쓰므로 이어서 넣을 수 있다.
      await auth.fetchMe();
      _snack('장부 기록 $count건은 복원했어요. 축의대·하객 기록은 저장하지 못했어요. '
          '같은 파일로 다시 복원하면 이어서 넣어요.', error: true);
      return;
    }
    await auth.fetchMe();
    if (!mounted) return;
    final entryCount = entries.added + entries.overwritten;
    final guestCount = guests.added + guests.overwritten;
    _snack(entryCount + guestCount == 0
        ? '기록 $count건을 복원했어요.'
        : '기록 $count건, 축의대 접수 $entryCount건, 하객 $guestCount명을 복원했어요.');
    navigator.pushNamedAndRemoveUntil('/home', (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('기록 보관'),
      ),
      body: PageBody(maxWidth: 640, child: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_showWebStorage)
                FutureBuilder(
                  future: _webBackupReminder,
                  builder: (context, snapshot) {
                    return _WebStorageNotice(
                      remind: snapshot.data ?? false,
                      onExport: _busy ? null : _exportJson,
                    );
                  },
                )
              else
                const _Notice(),
              const SizedBox(height: 16),
              const _Section(
                title: '다른 기기로 옮기기',
                children: [
                  Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      '1. 원래 기기에서 JSON 백업을 만들어요.\n'
                      '2. 그 파일을 새 기기로 옮겨요.\n'
                      '3. 새 기기의 기록 보관에서 백업 파일로 복원해요.\n\n'
                      '웹과 Android 앱에서 같은 파일을 써요. '
                      '웹 화면의 백업 QR을 Android 앱으로 찍어 옮길 수도 있어요. '
                      '축의대·하객 기록이 담긴 백업은 최신 버전 앱에서 복원해 주세요.',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const AndroidAppCard(),
              if (kIsWeb || defaultTargetPlatform == TargetPlatform.android)
                _Section(title: 'QR로 옮기기', children: [
                  _ActionTile(
                    icon: Icons.qr_code_2,
                    color: Theme.of(context).colorScheme.primary,
                    title: kIsWeb ? '백업 QR 보여주기' : '백업 QR 찍기',
                    subtitle: kIsWeb ? 'Android 앱으로 찍어 옮겨요' : '웹에 표시된 QR을 찍어요',
                    onTap: _busy ? null : kIsWeb ? _showQr : _scanQr,
                  ),
                ]),
              const SizedBox(height: 16),
              _Section(title: '내보내기', children: [
                _ActionTile(
                  icon: Icons.backup_outlined,
                  color: Theme.of(context).colorScheme.primary,
                  title: '기록 백업 파일 만들기',
                  subtitle: '기기를 바꿔도 복원할 수 있는 JSON 파일',
                  onTap: _busy ? null : _exportJson,
                ),
                const Divider(height: 1),
                _ActionTile(
                  icon: Icons.table_chart_outlined,
                  color: Theme.of(context).colorScheme.primary,
                  title: '주고받은 기록 내려받기',
                  subtitle: '엑셀에서 보는 CSV 파일 · 앱 복원용은 아니에요',
                  onTap: _busy ? null : _exportCsv,
                ),
              ]),
              const SizedBox(height: 16),
              _Section(title: '가져오기', children: [
                _ActionTile(
                  icon: Icons.playlist_add_outlined,
                  color: Theme.of(context).colorScheme.primary,
                  title: '엑셀·CSV로 기록 추가하기',
                  subtitle: '한꺼번에 추가할 기록과 중복·오류를 먼저 확인',
                  onTap: _busy ? null : () async {
                    await Navigator.push<void>(context, MaterialPageRoute(
                      builder: (_) => LedgerImportScreen(store: _store),
                    ));
                  },
                ),
                const Divider(height: 1),
                _ActionTile(
                  icon: Icons.restore_outlined,
                  color: Theme.of(context).colorScheme.primary,
                  title: '백업 파일로 복원하기',
                  subtitle: '8MB 이하의 백업(.json) · 최대 20,000개 항목',
                  onTap: _busy ? null : _importJson,
                ),
              ]),
            ],
          ),
          if (_busy)
            Container(
              color: Colors.black.withAlpha(30),
              child: const Center(child: Card(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('백업 파일을 처리하는 중이에요.'),
                      SizedBox(height: 16),
                      DelayedSpinner(),
                    ],
                  ),
                ),
              )),
            ),
        ],
      )),
    );
  }
}

/// 복원 확인창. 축의대가 새로 들어오면 이 기기에서 쓸 새 PIN을 받는다.
class _RestoreDialog extends StatefulWidget {
  const _RestoreDialog({required this.message, required this.needsPin});

  final String message;
  final bool needsPin;

  @override
  State<_RestoreDialog> createState() => _RestoreDialogState();
}

class _RestoreDialogState extends State<_RestoreDialog> {
  final _pin = TextEditingController();

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ready = !widget.needsPin || ReceptionSession.pinPattern.hasMatch(_pin.text);
    return AlertDialog(
      title: const Text('백업 복원'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.message),
          if (widget.needsPin)
            TextField(
              controller: _pin,
              obscureText: true,
              keyboardType: TextInputType.number,
              maxLength: 6,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: '새 축의대 PIN (숫자 4~6자리)'),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
            foregroundColor: Theme.of(context).colorScheme.onError,
          ),
          onPressed: ready ? () => Navigator.pop(context, (pin: _pin.text)) : null,
          child: const Text('덮어쓰고 가져오기'),
        ),
      ],
    );
  }
}

class _WebStorageNotice extends StatelessWidget {
  const _WebStorageNotice({
    required this.remind,
    required this.onExport,
  });

  final bool remind;
  final VoidCallback? onExport;

  @override
  Widget build(BuildContext context) {
    final guide = browserInstallGuide;
    return _Section(
      title: '이 브라우저의 기록',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '장부는 지금 쓰는 브라우저에만 있어요. 다른 브라우저·기기나 '
                '시크릿 창에서는 같은 장부가 열리지 않아요.',
              ),
              const SizedBox(height: 8),
              const Text(
                '브라우저 데이터를 지우면 JSON 백업 없이는 복구할 수 없어요. '
                '백업 파일에는 이름과 금액이 들어 있으니 안전한 곳에 보관해 주세요.',
              ),
              if (remind)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('시간이 날 때 JSON 백업을 한 번 만들어 두면 좋아요.'),
                ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  OutlinedButton(onPressed: onExport, child: const Text('JSON 백업 만들기')),
                  if (guide != null)
                    TextButton(
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: const Text('홈 화면에 추가하기'),
                          content: Text('$guide\n\n이 기능은 다시 열기 쉽게 해 줘요. 장부를 옮길 때는 JSON 백업을 써 주세요.'),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('닫기'),
                            ),
                          ],
                        ),
                      ),
                      child: const Text('홈 화면 설치 안내'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, color: Theme.of(context).colorScheme.onPrimaryContainer, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '기록은 이 기기·브라우저에만 저장돼요. '
              '백업한 JSON 파일로 복원할 수 있어요.\n'
              '휴대폰 분실·앱 삭제·브라우저 데이터 삭제 시 '
              '백업 없이는 복구할 수 없어요.\n'
              '파일에는 이름과 금액 등 기록이 들어 있으니 안전한 곳에 보관해 주세요.',
              style: TextStyle(fontSize: 15, color: Theme.of(context).colorScheme.onPrimaryContainer, height: 1.5),
            ),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _Section({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(title,
              style: TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.onSurface)),
        ),
        Container(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(children: children),
        ),
      ],
    );
  }
}

class _ActionTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  const _ActionTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(color: color.withAlpha(28), borderRadius: BorderRadius.circular(12)),
        child: Icon(icon, color: color),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 17)),
      subtitle: Text(subtitle, style: TextStyle(fontSize: 14, color: Theme.of(context).colorScheme.onSurfaceVariant)),
      trailing: Icon(Icons.chevron_right, color: Theme.of(context).colorScheme.onSurfaceVariant),
      onTap: onTap,
    );
  }
}
