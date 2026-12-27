import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/file_download.dart';
import '../../core/import_file.dart';
import '../../data/ledger_import.dart';
import '../../data/ledger_import_template.dart';
import '../../data/local_store.dart';
import '../../models/category.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/delayed_spinner.dart';
import 'ledger_import_mapping.dart';
import 'ledger_import_preview.dart';

class LedgerImportScreen extends StatefulWidget {
  const LedgerImportScreen({super.key, LocalStore? store})
    : _storeOverride = store;

  final LocalStore? _storeOverride;

  @override
  State<LedgerImportScreen> createState() => _LedgerImportScreenState();
}

class _LedgerImportScreenState extends State<LedgerImportScreen> {
  LocalStore get _store => widget._storeOverride ?? LocalStore.instance;

  ImportTable? _table;
  ColumnMapping _mapping = const ColumnMapping();
  List<Category> _categories = const [];
  LedgerSnapshot? _snapshot;
  List<ImportRow>? _rows;
  ({int added, int skipped, int invalid})? _result;
  String? _error;
  bool _busy = false;
  bool _canUndo = false;
  List<ImportRow> _errorRows = const [];
  int _page = 0;
  final _approvedSimilar = <int>{};

  @override
  void initState() {
    super.initState();
    _run(() async {
      final available = await _store.hasLedgerImportUndo();
      if (mounted) setState(() => _canUndo = available);
    }, '이전 가져오기 상태를 확인하지 못했어요.');
  }

  Future<void> _run(Future<void> Function() work, String failure) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _download(String name, Uint8List bytes, String mime) async {
    if (kIsWeb) {
      downloadBytesFile(name, bytes, mime);
    } else {
      final origin = context.findRenderObject();
      await Share.shareXFiles(
        [XFile.fromData(bytes, mimeType: mime)],
        fileNameOverrides: [name],
        sharePositionOrigin: origin is RenderBox
            ? origin.localToGlobal(Offset.zero) & origin.size
            : null,
      );
    }
  }

  Future<void> _template() => _run(
    () => _download(
      'sangsang-import-template.xlsx',
      ledgerImportTemplate(),
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    ),
    '양식을 내려받지 못했어요. 다시 시도해 주세요.',
  );

  Future<void> _downloadErrors() => _run(
    () => _download(
      'sangsang-import-errors.csv',
      utf8.encode(LedgerImport.errorCsv(_errorRows)),
      'text/csv;charset=utf-8',
    ),
    '오류 파일을 내려받지 못했어요. 다시 시도해 주세요.',
  );

  Future<void> _pick() => _run(() async {
    final file = await pickImportFile(['xlsx', 'csv']);
    if (!mounted || file == null) return;
    setState(() {
      _table = null;
      _rows = null;
      _result = null;
      _errorRows = const [];
      _page = 0;
    });
    final bytes = await readImportFile(
      file,
      LedgerImport.maxBytes,
      LedgerImport.tooLarge,
    );
    final store = _store;
    final categories = (await store.listCategories())
        .map(Category.fromJson)
        .toList();
    final snapshot = await store.ledgerSnapshot();
    final extension = file.extension ?? '';
    final table = LedgerImport.readTable(bytes, extension);
    if (!mounted) return;
    _categories = categories;
    _snapshot = snapshot;
    _connect(table, LedgerImport.guessMapping(table.headers));
  }, '파일을 열지 못했어요. 다시 선택해 주세요.');

  /// Applies a column choice. Numeric Excel dates depend on the date column,
  /// so the sheet is read again when that column changes.
  void _connect(ImportTable table, ColumnMapping mapping) {
    final dateColumn = mapping[ImportField.date];
    var next = table;
    if (!table.isCsv && dateColumn != table.dateColumn) {
      next = LedgerImport.readTable(
        table.bytes,
        table.extension,
        dateColumn: dateColumn,
      );
    }
    final rows = mapping.complete
        ? LedgerImport.parseTable(next, mapping, _categories, _snapshot!.keys)
        : null;
    setState(() {
      _error = null;
      _table = next;
      _mapping = mapping;
      _rows = rows;
      _approvedSimilar.clear();
      _page = 0;
      _errorRows = [...?rows?.where((r) => r.error != null)];
    });
  }

  Future<void> _remap(ColumnMapping mapping) async {
    final table = _table;
    if (table == null) return;
    try {
      _connect(table, mapping);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    }
  }

  Future<bool> _confirm(
    String title,
    String description,
    String action,
  ) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(description),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _save(List<ImportRow> rows) async {
    final LedgerConfirmation confirmation;
    try {
      confirmation = _snapshot!.confirm(rows, _approvedSimilar);
    } on LedgerPreviewConflict {
      await _run(_refreshAfterConflict, '미리보기를 다시 만들지 못했어요.');
      return;
    }
    if (confirmation.count == 0) return;
    final confirmed = await _confirm(
      '새 기록 ${confirmation.count}건을 추가할까요?',
      '중복과 고칠 행은 빼고 이 기기에만 저장해요. 가장 최근 가져오기만 되돌릴 수 있어요.',
      '확정하고 저장',
    );
    if (!confirmed || !mounted) return;
    await _run(() async {
      final ({int added, int skipped, int invalid}) result;
      try {
        result = await _store.importLedger(confirmation);
      } on LedgerPreviewConflict {
        await _refreshAfterConflict();
        return;
      }
      if (!mounted) return;
      setState(() {
        _rows = null;
        _table = null;
        _result = result;
        _canUndo = result.added > 0 || _canUndo;
      });
    }, '기록을 저장하지 못했어요. 장부에 반영하지 않았으니 다시 시도해 주세요.');
  }

  Future<void> _refreshAfterConflict() async {
    final snapshot = await _store.ledgerSnapshot();
    if (!mounted) return;
    _snapshot = snapshot;
    _connect(_table!, _mapping);
    setState(() => _error = '장부가 바뀌어 저장하지 않았어요. 새 미리보기를 확인해 주세요.');
  }

  Future<void> _undo() async {
    await _run(() async {
      final preview = await _store.previewLedgerUndo();
      if (!mounted) return;
      if (preview == null) {
        setState(() => _canUndo = false);
        return;
      }
      final confirmed = await _confirm(
        '가장 최근 가져오기를 되돌릴까요?',
        '가져온 기록 ${preview.count}건을 지워요. 가져온 뒤 이 기록을 수정한 내용도 함께 지워져요. 그때 만든 사람 중 수정되지 않았고 남은 거래가 없는 사람도 지워져요.',
        '되돌리기',
      );
      if (!confirmed || !mounted) return;
      final int removed;
      try {
        removed = await _store.undoLedgerImport(expected: preview);
      } on LedgerPreviewConflict {
        if (mounted) setState(() => _error = '장부가 바뀌어 지우지 않았어요. 되돌리기를 다시 눌러 확인해 주세요.');
        return;
      }
      if (!mounted) return;
      setState(() {
        _canUndo = false;
        _result = null;
        _rows = null;
        _table = null;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('가져온 기록 $removed건을 되돌렸어요.')));
    }, '가져오기를 되돌리지 못했어요. 다시 시도해 주세요.');
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final result = _result;
    final theme = Theme.of(context);
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('엑셀·CSV 가져오기')),
        body: PageBody(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('파일로 기록 옮기기', style: theme.textTheme.titleLarge),
                      const SizedBox(height: 8),
                      const Text('파일은 이 기기에서만 읽어요. 내용을 확인한 뒤 장부에 저장할 수 있어요.'),
                      const SizedBox(height: 8),
                      const Text(
                        '첫 시트의 첫 행에 열 제목이 있으면 가지고 있던 장부도 그대로 가져올 수 있어요. '
                        '날짜·금액·받은/보낸은 꼭 필요하고, 이름·관계·분류·메모는 비워도 돼요.\n'
                        '날짜는 2026-11-28처럼, 방향은 보냄 또는 받음으로 적어 주세요.\n'
                        '보낸 금액에 붙은 빼기(-)는 빼고 저장해요.',
                      ),
                      const SizedBox(height: 8),
                      const Text('엑셀(.xlsx) 또는 CSV · 최대 5MB, 5,000행'),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _busy ? null : _template,
                            icon: const Icon(Icons.download_outlined),
                            label: const Text('엑셀 양식 받기'),
                          ),
                          FilledButton.icon(
                            onPressed: _busy ? null : _pick,
                            icon: const Icon(Icons.file_open_outlined),
                            label: const Text('파일 선택'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (_busy)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: DelayedSpinner()),
                ),
              if (_error case final message?)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      message,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                ),
              if (_canUndo && rows == null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _busy ? null : _undo,
                    icon: const Icon(Icons.undo),
                    label: const Text('가져오기 되돌리기'),
                  ),
                ),
              if (result != null) ...[
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Semantics(
                      liveRegion: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('가져오기 결과', style: theme.textTheme.titleLarge),
                          const SizedBox(height: 8),
                          Text(
                            '추가 ${result.added}건 · 중복 건너뜀 ${result.skipped}건 · 오류 제외 ${result.invalid}건',
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
              if (_table case final table?) ...[
                const SizedBox(height: 16),
                LedgerImportMapping(
                  table: table,
                  mapping: _mapping,
                  onChanged: _remap,
                ),
              ],
              if (rows != null) ...[
                const SizedBox(height: 24),
                LedgerImportPreview(
                  rows: rows,
                  approvedSimilar: _approvedSimilar,
                  onSimilar: (row, enabled) => setState(() {
                    if (enabled) {
                      _approvedSimilar.add(row);
                    } else {
                      _approvedSimilar.remove(row);
                    }
                  }),
                  page: _page,
                  busy: _busy,
                  onPage: (page) => setState(() => _page = page),
                  onSave: () => _save(rows),
                ),
              ],
              if (_errorRows.isNotEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _downloadErrors,
                    icon: const Icon(Icons.download_outlined),
                    label: const Text('오류 행 CSV 받기'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
