import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:leeeo_app_core/leeeo_app_core.dart';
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
import '../../data/web_backup_reminder.dart';
import '../../providers/auth_provider.dart';
import '../../providers/category_provider.dart';
import '../../widgets/android_app_card.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/delayed_spinner.dart';
import '../../widgets/word_wrap_text.dart';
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
      hasRecords: hasRecords,
      lastBackup: await lastBackup,
      now: DateTime.now(),
    );
  }

  String _todayStamp() {
    final n = DateTime.now();
    return '${n.year}${n.month.toString().padLeft(2, '0')}${n.day.toString().padLeft(2, '0')}';
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          msg,
          style: error
              ? TextStyle(color: Theme.of(context).colorScheme.onError)
              : null,
        ),
        backgroundColor: error ? Theme.of(context).colorScheme.error : null,
      ),
    );
  }

  Future<void> _exportJson() async {
    setState(() => _busy = true);
    try {
      final data = await _store.exportBackup();
      final bytes = BackupFormat.encode(data);
      if (!mounted || !await _confirmReceiverVersion(data)) return;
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

  Future<bool> _confirmReceiverVersion(Map<String, dynamic> data) async {
    if (!BackupFormat.needsUpdatedReceiver(data)) return true;
    return await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('긴 메모가 들어 있어요'),
        content: const Text('두 기기에서 장부를 옮길 때는 두 기기 모두 1.1.11 이상으로 업데이트해 주세요. 이전 버전에서는 이 백업을 열 수 없어요.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('계속'),
          ),
        ],
      ),
    ) ?? false;
  }

  Future<void> _exportCsv() async {
    setState(() => _busy = true);
    try {
      final csv = await _store.exportTransactionsCsv();
      if (kIsWeb) {
        downloadTextFile(
          'sangsang-거래내역-${_todayStamp()}.csv',
          '\uFEFF$csv',
          'text/csv;charset=utf-8',
        );
        return;
      }
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/sangsang-마음기록-${_todayStamp()}.csv');
      // BOM 추가 → 엑셀이 한글을 깨짐 없이 인식
      await file.writeAsString('\uFEFF$csv');
      await Share.shareXFiles([XFile(file.path)], subject: '상부상조 주고받은 기록');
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
      final data = await _store.exportBackup();
      if (!mounted || !await _confirmReceiverVersion(data)) return;
      final parts = BackupQr.encode(BackupFormat.encode(data));
      if (!mounted) return;
      await Navigator.push<void>(
        context,
        MaterialPageRoute(builder: (_) => BackupQrDisplay(parts: parts)),
      );
    } on FormatException catch (e) {
      _snack(e.message, error: true);
    } catch (_) {
      _snack('QR을 만들지 못했어요. JSON 백업 파일로 옮겨 주세요.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scanQr() async {
    final bytes = await Navigator.push<Uint8List>(
      context,
      MaterialPageRoute(builder: (_) => const BackupQrScanner()),
    );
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
        bytes = await readImportFile(
          file,
          BackupFormat.maxBytes,
          BackupFormat.tooLarge,
        );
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
    final fileProfiles = data['profile'] as List;
    final fileProfile = (fileProfiles.firstOrNull as Map?)?['name'] as String?;
    var changed = false;
    while (mounted) {
      final preview = await _store.prepareBackupRestore(data);
      if (!mounted) return;
      if (!await _confirmRestore(preview, fileProfile, changed: changed) ||
          !mounted) {
        return;
      }
      try {
        await _applyRestore(data, preview);
        return;
      } on BackupRestoreConflict {
        changed = true;
      }
    }
  }

  Future<bool> _confirmRestore(
    BackupPreview preview,
    String? fileProfile, {
    required bool changed,
  }) async {
    final currentProfile = preview.currentProfile;
    final changesProfile = fileProfile != null && fileProfile != currentProfile;
    final overwrites = preview.overwritten > 0 || changesProfile;
    final nothing = preview.added == 0 && !overwrites && !preview.addsMetadata;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: const Text('백업 복원'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (changed) ...[
              const Text('장부가 다른 곳에서 바뀌었어요. 가져올 내용을 다시 확인해 주세요.'),
              const SizedBox(height: LeeeoSpace.sm),
            ],
            if (nothing) const Text('추가할 내용이 없어요.'),
            Text('새로 추가: ${preview.added}건'),
            Text('이미 있는 기록 덮어쓰기: ${preview.overwritten}건'),
            const SizedBox(height: LeeeoSpace.sm),
            const WordWrapText('파일에 없는 기존 기록은 그대로 남아요.'),
            const SizedBox(height: LeeeoSpace.sm),
            Text('현재 프로필: ${currentProfile ?? '없음'}'),
            Text('파일 프로필: ${fileProfile ?? '없음'}'),
            if (changesProfile)
              const WordWrapText('프로필 이름이 파일에 있는 이름으로 바뀌어요.')
            else
              const Text('프로필 이름은 그대로예요.'),
            if (preview.overwritten > 0) ...[
              const SizedBox(height: LeeeoSpace.sm),
              const WordWrapText('파일에 같은 기록이 있으면 파일에 저장된 내용으로 덮어써요.'),
            ],
          ],
        ),
        actions: [
          if (!nothing)
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('취소'),
            ),
          FilledButton(
            style: overwrites
                ? FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.error,
                    foregroundColor: Theme.of(context).colorScheme.onError,
                  )
                : null,
            onPressed: () => Navigator.pop(dialogContext, !nothing),
            child: Text(
              nothing
                  ? '닫기'
                  : overwrites
                  ? '덮어쓰고 가져오기'
                      : preview.added > 0 ? '${preview.added}건 추가하기' : '가져오기',
            ),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _applyRestore(
    Map<String, dynamic> data,
    BackupPreview preview,
  ) async {
    // async gap 전에 context 의존 객체를 미리 확보
    final auth = context.read<AuthProvider>();
    final categories = context.read<CategoryProvider>();
    final navigator = Navigator.of(context);
    final count = await _store.importBackup(data, expected: preview);
    try {
      await categories.reloadAfterRestore();
    } catch (_) {
      // The write succeeded; the home screen can retry the empty cache.
    }
    await auth.fetchMe();
    if (!mounted) return;
    _snack('기록 $count건을 복원했어요.');
    navigator.pushNamedAndRemoveUntil('/home', (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    return AppFrame(
      secondary: true,
      utilityRoute: '/backup',
      maxContentWidth: 640,
      child: Scaffold(
        appBar: AppBar(title: const Text('기록 보관')),
        body: PageBody(
          maxWidth: 640,
          child: Stack(
            children: [
              ListView(
                padding: const EdgeInsets.all(LeeeoSpace.lg),
                children: [
                  _Section(
                    title: '백업 및 복원',
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(LeeeoSpace.md),
                        child: SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: LeeeoSpace.sm,
                              ),
                            ),
                            onPressed: _busy ? null : _exportJson,
                            icon: const Icon(Icons.backup_outlined),
                            label: const Text('백업 파일 만들기'),
                          ),
                        ),
                      ),
                      const Divider(height: 1),
                      _ActionTile(
                        icon: Icons.restore_outlined,
                        title: '백업 파일로 복원하기',
                        subtitle: 'JSON · 8MB 이하 · 최대 20,000개 항목',
                        onTap: _busy ? null : _importJson,
                      ),
                    ],
                  ),
                  const SizedBox(height: LeeeoSpace.lg),
                  if (_showWebStorage)
                    FutureBuilder(
                      future: _webBackupReminder,
                      builder: (context, snapshot) {
                        return _WebStorageNotice(
                          remind: snapshot.data ?? false,
                        );
                      },
                    )
                  else
                    const _Notice(),
                  const SizedBox(height: LeeeoSpace.lg),
                  _Section(
                    title: '엑셀·CSV',
                    children: [
                      _ActionTile(
                        icon: Icons.table_chart_outlined,
                        title: '주고받은 기록 내려받기',
                        subtitle: '엑셀용 CSV · 앱 복원 불가',
                        onTap: _busy ? null : _exportCsv,
                      ),
                      const Divider(height: 1),
                      _ActionTile(
                        icon: Icons.playlist_add_outlined,
                        title: '엑셀·CSV로 기록 추가하기',
                        subtitle: '한꺼번에 추가할 기록과 중복·오류를 먼저 확인',
                        onTap: _busy
                            ? null
                            : () async {
                                await Navigator.push<void>(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        LedgerImportScreen(store: _store),
                                  ),
                                );
                              },
                      ),
                    ],
                  ),
                  const SizedBox(height: LeeeoSpace.lg),
                  _Section(
                    title: '다른 기기로 옮기기',
                    children: [
                      const Padding(
                        padding: EdgeInsets.all(LeeeoSpace.md),
                        child: WordWrapText(
                          '원래 기기에서 만든 JSON 파일을 새 기기에 옮긴 뒤 복원하세요. '
                          '웹과 Android에서 같은 파일을 쓸 수 있어요.',
                        ),
                      ),
                      if (kIsWeb ||
                          defaultTargetPlatform == TargetPlatform.android) ...[
                        const Divider(height: 1),
                        _ActionTile(
                          icon: Icons.qr_code_2,
                          title: kIsWeb ? '백업 QR 보여주기' : '백업 QR 찍기',
                          subtitle: kIsWeb
                              ? 'Android 앱으로 찍어 옮겨요'
                              : '웹에 표시된 QR을 찍어요',
                          onTap: _busy
                              ? null
                              : kIsWeb
                              ? _showQr
                              : _scanQr,
                        ),
                      ],
                    ],
                  ),
                  const AndroidAppCard(),
                ],
              ),
              if (_busy)
                Container(
                  color: Colors.black.withAlpha(30),
                  child: const Center(
                    child: Card(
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
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WebStorageNotice extends StatelessWidget {
  const _WebStorageNotice({required this.remind});

  final bool remind;

  @override
  Widget build(BuildContext context) {
    final guide = browserInstallGuide;
    return _Section(
      title: '이 브라우저의 기록',
      children: [
        Padding(
          padding: const EdgeInsets.all(LeeeoSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const WordWrapText(
                '장부는 이 브라우저에만 있어요. 다른 기기, 브라우저, '
                '시크릿 창에서는 열 수 없어요.',
              ),
              const SizedBox(height: 8),
              const WordWrapText(
                '브라우저 데이터를 지우면 JSON 백업 없이는 복구할 수 없어요. '
                '이름과 금액이 담긴 백업 파일은 안전하게 보관하세요.',
              ),
              if (remind)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: WordWrapText('시간이 날 때 JSON 백업을 만들어 두세요.'),
                ),
              if (guide != null) ...[
                const SizedBox(height: LeeeoSpace.sm),
                TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('홈 화면에 추가하기'),
                      content: Text(
                        '$guide\n\n이 기능은 다시 열기 쉽게 해 줘요. 장부를 옮길 때는 JSON 백업을 써 주세요.',
                      ),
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
        borderRadius: BorderRadius.circular(LeeeoRadius.medium),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline,
            color: Theme.of(context).colorScheme.onPrimaryContainer,
            size: 22,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: DefaultTextStyle.merge(
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onPrimaryContainer,
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  WordWrapText('기록은 이 기기나 브라우저에만 저장돼요.'),
                  SizedBox(height: LeeeoSpace.xs),
                  WordWrapText(
                    '휴대폰 분실, 앱 삭제, 브라우저 데이터 삭제 시 '
                    'JSON 백업 없이는 복구할 수 없어요.',
                  ),
                  SizedBox(height: LeeeoSpace.xs),
                  WordWrapText('이름과 금액이 담긴 백업 파일은 안전하게 보관하세요.'),
                ],
              ),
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
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ],
    );
  }
}

class _ActionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  const _ActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ListTile(
      minTileHeight: LeeeoSpace.touch,
      minLeadingWidth: LeeeoSpace.lg,
      horizontalTitleGap: LeeeoSpace.sm,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: LeeeoSpace.md,
        vertical: LeeeoSpace.xs,
      ),
      leading: Icon(icon, color: colors.primary),
      title: WordWrapText(title, style: theme.textTheme.titleSmall),
      subtitle: WordWrapText(
        subtitle,
        style: theme.textTheme.bodySmall?.copyWith(
          color: colors.onSurfaceVariant,
        ),
      ),
      trailing: Icon(Icons.chevron_right, color: colors.onSurfaceVariant),
      onTap: onTap,
    );
  }
}
