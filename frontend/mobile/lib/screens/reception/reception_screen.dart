import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/file_download.dart';
import '../../core/import_file.dart';
import '../../data/backup_format.dart';
import '../../data/backup_qr.dart';
import '../../data/local_store.dart';
import '../../data/reception_store.dart';
import '../../data/reception_wedding.dart';
import '../../data/wedding_guests.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/text_share_dialog.dart';
import '../backup/backup_qr_screen.dart';

class ReceptionScreen extends StatefulWidget {
  const ReceptionScreen({super.key, LocalStore? store})
    : _storeOverride = store;

  final LocalStore? _storeOverride;

  @override
  State<ReceptionScreen> createState() => _ReceptionScreenState();
}

class _ReceptionScreenState extends State<ReceptionScreen>
    with WidgetsBindingObserver {
  LocalStore get _store => widget._storeOverride ?? LocalStore.instance;

  ReceptionSession? _session;
  Map<String, dynamic>? _preTransfers;
  bool _loading = true;
  bool _busy = false;
  bool _locked = false;
  bool _leaving = false;
  String? _loadError;
  int _tab = 0;
  String _side = '신랑 측';
  final _couple = TextEditingController();
  final _tickets = TextEditingController();
  final _pin = TextEditingController();
  final _pinRepeat = TextEditingController();
  final _name = TextEditingController();
  final _bearer = TextEditingController();
  final _memo = TextEditingController();
  String _group = '지인';
  ReceptionMethod _method = ReceptionMethod.envelope;
  int _adults = 0;
  int _children = 0;
  bool _onlyMissingNames = false;
  bool _onlyMissingAmounts = false;
  bool _undoAvailable = false;
  WeddingGuest? _invited;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  Future<void> _load() async {
    try {
      final session = await ReceptionStore.load();
      if (!mounted) return;
      setState(() {
        _session = session;
        _locked = session != null;
        _loading = false;
        _loadError = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = '축의대 기록을 읽지 못했어요. 저장 공간을 확인하고 다시 열어 주세요.';
        });
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _session != null && mounted) {
      final ownRoute = ModalRoute.of(context);
      if (ownRoute != null) {
        Navigator.of(context).popUntil((route) => route == ownRoute);
      }
      setState(() => _locked = true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final c in [
      _couple,
      _tickets,
      _pin,
      _pinRepeat,
      _name,
      _bearer,
      _memo,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _snack(String message) {
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } on FormatException catch (e) {
      _snack(e.message);
    } catch (_) {
      _snack('처리하지 못했어요. 저장 공간과 파일을 확인해 주세요.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _change(void Function(ReceptionSession) action) async {
    // Save a copy first: a failed write must not appear as a saved receipt.
    final next = ReceptionSession.fromJson(_session!.toJson());
    action(next);
    await ReceptionStore.save(next);
    if (mounted) setState(() => _session = next);
  }

  Future<bool> _authorize() async {
    if (_session == null) return true;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PinDialog(session: _session!),
    );
    return result == true;
  }

  Future<void> _leave() async {
    if (_busy || !await _authorize() || !mounted) return;
    setState(() => _leaving = true);
    Navigator.pop(context);
  }

  Future<bool> _confirm(String title, String text, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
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
      ) ==
      true;

  Future<Map<String, dynamic>?> _readTransfers({bool qr = false}) async {
    final Uint8List bytes;
    if (qr) {
      final scanned = await Navigator.push<Uint8List>(
        context,
        MaterialPageRoute(builder: (_) => const BackupQrScanner()),
      );
      if (scanned == null) return null;
      bytes = scanned;
    } else {
      final file = await pickImportFile(['json']);
      if (file == null) return null;
      bytes = await readImportFile(
        file,
        BackupFormat.maxBytes,
        BackupFormat.tooLarge,
      );
    }
    final data = BackupFormat.decode(bytes);
    final rows = (data['transactions'] as List)
        .where((e) => (e as Map)['type'] == 'income')
        .length;
    if (!mounted ||
        !await _confirm(
          '사전 송금 명단 확인',
          '파일에 받은 기록이 $rows건 있어요. 이 축의대에 이미 있는 원본 기록은 건너뛰고 새 기록만 이체 명단에 추가해요.\n'
              '선택한 파일이 이번 예식의 사전 송금 명단인지 확인하세요. '
              '기존 상부상조 장부와 프로필은 바뀌지 않아요.',
          '명단 불러오기',
        )) {
      return null;
    }
    return data;
  }

  Future<void> _start() async {
    if (_pin.text != _pinRepeat.text) {
      throw const FormatException('PIN 확인이 일치하지 않아요.');
    }
    final count = int.tryParse(_tickets.text);
    if (count == null) throw const FormatException('받은 식권 장수를 입력해 주세요.');
    final session = await ReceptionSession.create(
      side: _side,
      couple: _couple.text,
      ticketsReceived: count,
      pin: _pin.text,
    );
    if (_preTransfers != null) session.importTransfers(_preTransfers!);
    await ReceptionStore.save(session);
    _pin.clear();
    _pinRepeat.clear();
    if (mounted) setState(() => _session = session);
  }

  Future<void> _add() async {
    if (_adults + _children > _session!.ticketsRemaining) {
      throw const FormatException('남은 식권보다 많아요. 식권 수를 확인해 주세요.');
    }
    final number = _session!.nextNumber;
    await _change(
      (s) => s.addEntry(
        name: _name.text,
        group: _group,
        adults: _adults,
        children: _children,
        method: _method,
        bearer: _bearer.text,
        memo: _memo.text,
        weddingGuestId: _invited?.name == _name.text.trim() ? _invited?.id : null,
      ),
    );
    _name.clear();
    _bearer.clear();
    _memo.clear();
    if (mounted) {
      setState(() {
        _adults = 0;
        _children = 0;
        _method = ReceptionMethod.envelope;
        _undoAvailable = true;
        _invited = null;
      });
    }
    _snack('#$number 저장했어요.');
  }

  Future<void> _pickInvited() async {
    final guests = await WeddingGuests.load();
    final session = _session!;
    if (!mounted) return;
    if (session.weddingEventId != null && session.weddingEventId != guests.eventId) {
      throw const FormatException('이 축의대에 연결한 예식이 달라요. 기존 접수는 그대로 두었어요.');
    }
    final done = session.entries.map((entry) => entry.weddingGuestId).toSet();
    final rows = guests.rows.indexed.where((entry) =>
      entry.$2.side == session.side && !done.contains(entry.$2.id)).toList();
    if (rows.isEmpty) {
      throw const FormatException('아직 접수하지 않은 이쪽 하객이 없어요. 이름을 직접 적을 수 있어요.');
    }
    final selected = await showDialog<WeddingGuest>(context: context, builder: (_) =>
      _InvitedPicker(rows: rows));
    if (selected == null || !mounted || _locked) return;
    if (session.weddingEventId == null) {
      if (!await _confirm('이 축의대에 명단을 연결할까요?',
          '${session.side} 하객을 선택해 접수할 수 있어요. 명단을 연결해도 접수·식권·금액을 자동 입력하지 않아요.',
          '연결') || !mounted || _locked) {
        return;
      }
      await _change((desk) => desk.weddingEventId = guests.eventId);
    }
    if (!mounted || _locked) return;
    setState(() {
      _invited = selected;
      _name.text = selected.name;
    });
  }

  Future<void> _syncThanks() async {
    if (!await _authorize() || !mounted || _locked) return;
    final guests = await WeddingGuests.load();
    final count = updateWeddingThanks(_session!, guests);
    await guests.save();
    _snack('감사 목록에 새 하객 $count명을 반영했어요. 금액은 전송하지 않았어요.');
  }

  Future<void> _editReceipt(ReceptionEntry entry) async {
    final controller = TextEditingController(text: entry.name);
    final adults = TextEditingController(text: entry.adults.toString());
    final children = TextEditingController(text: entry.children.toString());
    final memo = TextEditingController(text: entry.memo);
    var group = entry.group;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text('#${entry.number} 접수 보완'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (entry.sourceId != null)
                  const Text(
                    '사전 송금 기록이에요. 새 접수 없이 식권만 추가할 수 있어요. 금액은 정산에서 확인해요.',
                  ),
                TextField(
                  controller: controller,
                  autofocus: true,
                  maxLength: 100,
                  decoration: const InputDecoration(labelText: '보낸 사람'),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final value in _session!.groups)
                      ChoiceChip(
                        label: Text(value),
                        selected: group == value,
                        materialTapTargetSize: MaterialTapTargetSize.padded,
                        onSelected: (_) => update(() => group = value),
                      ),
                  ],
                ),
                TextField(
                  controller: adults,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  maxLength: 4,
                  decoration: const InputDecoration(labelText: '대인 식권'),
                ),
                TextField(
                  controller: children,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  maxLength: 4,
                  decoration: const InputDecoration(labelText: '소인 식권'),
                ),
                TextField(
                  controller: memo,
                  maxLength: 500,
                  decoration: const InputDecoration(labelText: '메모 (선택)'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('저장'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) {
      final adultCount = int.tryParse(adults.text);
      final childCount = int.tryParse(children.text);
      if (adultCount == null || childCount == null) {
        throw const FormatException('식권 수는 숫자로 입력해 주세요.');
      }
      await _change(
        (s) => s.updateReceipt(
          entry.number,
          name: controller.text,
          group: group,
          adults: adultCount,
          children: childCount,
          memo: memo.text,
        ),
      );
    }
  }

  Future<void> _editGroup() async {
    final controller = TextEditingController(text: _session!.groups.join(', '));
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('관계 버튼 편집'),
        content: TextField(
          controller: controller,
          maxLength: 200,
          decoration: const InputDecoration(
            labelText: '쉼표로 구분',
            helperText: '예: 친구, 직장, 친척, 가족, 지인',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('저장'),
          ),
        ],
      ),
    );
    if (value == null) return;
    final groups = value
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
    if (groups.isEmpty || groups.length > 12) {
      throw const FormatException('관계 버튼은 1~12개로 입력해 주세요.');
    }
    await _change(
      (s) => s.groups
        ..clear()
        ..addAll(groups),
    );
    if (mounted) setState(() => _group = groups.first);
  }

  Future<void> _handover() async {
    final controller = TextEditingController();
    final receiver = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('봉투 인계 확인'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${_session!.side} · 봉투 ${_session!.envelopeCount}개\n'
              '현재까지 받은 봉투의 누적 수입니다.\n'
              '실제 수를 함께 세고 받는 사람을 확인하세요.',
            ),
            TextField(
              controller: controller,
              maxLength: 100,
              decoration: const InputDecoration(labelText: '받는 사람'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('세고 인계 확인'),
          ),
        ],
      ),
    );
    if (receiver != null) {
      await _change((s) => s.handover(receiver));
      if (mounted) setState(() => _undoAvailable = false);
    }
  }

  Future<void> _settle(ReceptionEntry entry) async {
    final controller = TextEditingController(
      text: entry.amount?.toString() ?? '',
    );
    var checked = entry.checkedByTwo;
    final result = await showDialog<({int amount, bool checked})>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(
            '#${entry.number} ${entry.name.isEmpty ? '이름 없음' : entry.name}',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${entry.method.label} · ${entry.group}'),
                TextField(
                  controller: controller,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  maxLength: 12,
                  decoration: const InputDecoration(
                    labelText: '금액 (원)',
                    helperText: '빈 봉투는 0원으로 기록',
                  ),
                ),
                CheckboxListTile(
                  title: const Text('두 사람 확인'),
                  value: checked,
                  controlAffinity: ListTileControlAffinity.leading,
                  onChanged: (v) => update(() => checked = v!),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () {
                final amount = int.tryParse(controller.text);
                if (amount == null) return;
                Navigator.pop(context, (amount: amount, checked: checked));
              },
              child: const Text('금액 저장'),
            ),
          ],
        ),
      ),
    );
    if (result != null) {
      await _change(
        (s) => s.settle(
          s.entries.firstWhere((e) => e.number == entry.number),
          result.amount,
          result.checked,
        ),
      );
    }
  }

  Future<void> _export(String kind) async {
    if (!await _authorize() || !mounted) return;
    if (kind == 'csv') {
      await _share(
        '축의대-${_session!.id}.csv',
        Uint8List.fromList([0xEF, 0xBB, 0xBF, ..._utf8Csv()]),
        'text/csv',
      );
      return;
    }
    final s = _session!;
    if (s.missingAmounts.isNotEmpty || s.uncheckedCount != 0) {
      throw const FormatException(
        '장부로 옮기기 전에 금액·두 사람 확인을 모두 마쳐 주세요. CSV는 언제든 저장할 수 있어요.',
      );
    }
    final zeros = s.entries.where((e) => e.amount == 0).length;
    final data = s.toBackup();
    final bytes = BackupFormat.encode(data);
    final preview = await _store.prepareBackupRestore(data);
    if (!mounted ||
        !await _confirm(
          '받은 마음으로 옮기기',
          '수령 기록 ${(data['transactions'] as List).length}건\n'
              '${kind == 'ledger' ? '새 기록 ${preview.added}건을 추가하고 기존 기록 ${preview.overwritten}건은 그대로 둬요.' : '받는 기기에서 추가·덮어쓰기 건수를 확인한 뒤 복원해요.'}\n'
              '이름 미확인 ${s.missingNames.length}건은 받은 장부에서 나중에 보완하세요.\n'
              '0원 $zeros건은 정상 장부에 넣지 않고 CSV에 보존해요.\n'
              'JSON과 QR에는 이름과 금액이 들어 있어요. 공개하지 마세요.',
          kind == 'ledger' ? '이 기기 장부에 반영' : '계속',
        )) {
      return;
    }
    if (kind == 'ledger') {
      try {
        await _store.importBackup(
          data, expected: preview, preserveExistingTransactions: true,
        );
      } on BackupRestoreConflict {
        _snack('장부가 다른 곳에서 바뀌었어요. 다시 옮기기를 눌러 확인해 주세요.');
        return;
      }
      _snack('새 기록 ${preview.added}건을 추가했어요. 기존 기록은 그대로예요.');
    } else if (kind == 'qr') {
      final parts = BackupQr.encode(bytes);
      if (!mounted) return;
      await Navigator.push<void>(
        context,
        MaterialPageRoute(builder: (_) => BackupQrDisplay(parts: parts)),
      );
    } else {
      await _share('축의대-${s.id}.json', bytes, 'application/json');
    }
  }

  List<int> _utf8Csv() => utf8.encode(_session!.toCsv());

  Future<void> _share(String name, Uint8List bytes, String mime) async {
    if (kIsWeb) {
      downloadBytesFile(name, bytes, mime);
    } else {
      final directory = await getTemporaryDirectory();
      final file = File('${directory.path}/$name');
      await file.writeAsBytes(bytes);
      await Share.shareXFiles([
        XFile(file.path, mimeType: mime),
      ], subject: '상부상조 축의대');
      // Android share targets may consume the file after the share sheet closes.
      // This temporary copy is removed by the OS cache policy.
    }
  }

  Future<void> _delete() async {
    if (!await _authorize() ||
        !mounted ||
        !await _confirm(
          '이 기기에서 지우기',
          '축의대 기록·인계 내역·PIN을 지워요. 되돌릴 수 없어요.\n'
              '먼저 CSV와 장부 전송 파일을 보관하세요.\n'
              '정상 장부에 옮긴 기록과 내려받은 파일은 별도로 남아요.',
          '축의대 기록 지우기',
        )) {
      return;
    }
    await ReceptionStore.clear();
    for (final controller in [
      _couple,
      _tickets,
      _pin,
      _pinRepeat,
      _name,
      _bearer,
      _memo,
    ]) {
      controller.clear();
    }
    if (mounted) {
      setState(() {
        _session = null;
        _preTransfers = null;
        _locked = false;
        _tab = 0;
        _undoAvailable = false;
        _group = '지인';
        _method = ReceptionMethod.envelope;
        _adults = 0;
        _children = 0;
        _onlyMissingNames = false;
        _onlyMissingAmounts = false;
      });
    }
  }

  Widget _button(String label, VoidCallback action, {IconData? icon}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: SizedBox(
          width: double.infinity,
          height: 52,
          child: OutlinedButton.icon(
            onPressed: _busy ? null : action,
            icon: Icon(icon ?? Icons.chevron_right),
            label: Text(label),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = _session;
    return PopScope(
      canPop: _leaving,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('축의대 모드'),
          leading: IconButton(
            tooltip: '모드 나가기',
            onPressed: _busy ? null : _leave,
            icon: const Icon(Icons.arrow_back),
          ),
          actions: [
            if (s != null && !_locked)
              IconButton(
                tooltip: '지금 잠그기',
                onPressed: () => setState(() => _locked = true),
                icon: const Icon(Icons.lock_outline),
              ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _loadError != null
            ? Center(child: Text(_loadError!))
            : _locked
            ? Center(
                child: FilledButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                          if (await _authorize() && mounted) {
                            setState(() => _locked = false);
                          }
                        }),
                  icon: const Icon(Icons.lock_open),
                  label: const Text('PIN으로 축의대 열기'),
                ),
              )
            : PageBody(
                maxWidth: 900,
                child: s == null
                    ? _setup()
                    : Column(
                        children: [
                          _status(s),
                          Expanded(
                            child: switch (_tab) {
                              0 => _reception(s),
                              1 => _settlement(s),
                              2 => _handovers(s),
                              _ => _finish(s),
                            },
                          ),
                        ],
                      ),
              ),
        bottomNavigationBar: s == null || _locked
            ? null
            : NavigationBar(
                selectedIndex: _tab,
                onDestinationSelected: (index) => setState(() => _tab = index),
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.edit_note),
                    label: '접수',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.calculate_outlined),
                    label: '개봉 정산',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.handshake_outlined),
                    label: '인계',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.save_alt),
                    label: '마무리',
                  ),
                ],
              ),
      ),
    );
  }

  Widget _setup() => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Text('한쪽 축의대의 장부 담당자용', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      const Text(
        '옆 사람은 봉투를 받고 식권을 나눠 주세요. 여기서는 번호·이름·식권을 기록해요. 금액은 예식 뒤에 입력해요.',
      ),
      const SizedBox(height: 16),
      SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: '신랑 측', label: Text('신랑 측')),
          ButtonSegment(value: '신부 측', label: Text('신부 측')),
        ],
        selected: {_side},
        onSelectionChanged: (v) => setState(() => _side = v.first),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: _couple,
        maxLength: 100,
        decoration: const InputDecoration(labelText: '예식 이름 (선택)'),
      ),
      TextField(
        controller: _tickets,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        maxLength: 6,
        decoration: const InputDecoration(labelText: '받은 식권 장수 (대인·소인 합계)'),
      ),
      TextField(
        controller: _pin,
        obscureText: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        maxLength: 6,
        decoration: const InputDecoration(labelText: '잠금 PIN (숫자 4~6자리)'),
      ),
      TextField(
        controller: _pinRepeat,
        obscureText: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        maxLength: 6,
        decoration: const InputDecoration(labelText: 'PIN 다시 입력'),
      ),
      const Text(
        '이 기기에만 저장해요. PIN은 화면 잠금이며 저장 파일의 암호화는 아니에요. '
        'PIN을 잊으면 복구할 수 없어요. 브라우저 저장소를 지우면 기록도 사라져요.',
      ),
      const SizedBox(height: 12),
      _button(
        _preTransfers == null
            ? '사전 송금 명단 JSON 불러오기 (선택)'
            : '사전 송금 명단 선택됨 · 바꾸기',
        () => _run(() async {
          final data = await _readTransfers();
          if (data != null && mounted) setState(() => _preTransfers = data);
        }),
        icon: Icons.file_open_outlined,
      ),
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
        _button(
          '사전 송금 명단 QR 찍기',
          () => _run(() async {
            final data = await _readTransfers(qr: true);
            if (data != null && mounted) setState(() => _preTransfers = data);
          }),
          icon: Icons.qr_code_scanner,
        ),
      const SizedBox(height: 12),
      SizedBox(
        height: 56,
        child: FilledButton(
          onPressed: _busy ? null : () => _run(_start),
          child: Text(_busy ? '안전하게 준비 중…' : '축의대 시작'),
        ),
      ),
    ],
  );

  Widget _status(ReceptionSession s) => Card(
    margin: const EdgeInsets.all(12),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${s.side}${s.couple.isEmpty ? '' : ' · ${s.couple}'}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              Text('봉투 ${s.envelopeCount}개'),
              Text('식권 ${s.ticketsGiven}장 · 남음 ${s.ticketsRemaining}장'),
              Text('이름 없음 ${s.missingNames.length}건'),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _counter(String label, int value, void Function(int) changed) => Row(
    children: [
      Expanded(
        child: Text(
          '$label $value장',
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
      IconButton.filledTonal(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        tooltip: '$label 줄이기',
        onPressed: value == 0 || _busy ? null : () => changed(value - 1),
        icon: const Icon(Icons.remove),
      ),
      const SizedBox(width: 12),
      IconButton.filled(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        tooltip: '$label 늘리기',
        onPressed: _busy ? null : () => changed(value + 1),
        icon: const Icon(Icons.add),
      ),
    ],
  );

  Widget _reception(ReceptionSession s) => Column(
    children: [
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          children: [
            Text(
              '다음 접수 #${s.nextNumber}',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const Text('번호를 봉투에 적어 주세요. 이체 기록도 접수 번호를 받아요.'),
            const SizedBox(height: 12),
            if (kIsWeb)
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : () => _run(_pickInvited),
                  icon: const Icon(Icons.people_outline),
                  label: Text(_invited == null ? '초대 명단에서 선택' : '선택한 하객: ${_invited!.name}'),
                ),
              ),
            TextField(
              controller: _name,
              onChanged: (_) {
                if (_invited != null) setState(() => _invited = null);
              },
              maxLength: 100,
              decoration: const InputDecoration(
                labelText: '보낸 사람 (선택 · 나중에 보완)',
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final group in s.groups)
                  ChoiceChip(
                    label: Text(group),
                    selected: _group == group,
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    onSelected: (_) => setState(() => _group = group),
                  ),
                ActionChip(
                  label: const Text('관계 편집'),
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  onPressed: () => _run(_editGroup),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _counter('대인 식권', _adults, (v) => setState(() => _adults = v)),
            const SizedBox(height: 8),
            _counter('소인 식권', _children, (v) => setState(() => _children = v)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final method in ReceptionMethod.values)
                  ChoiceChip(
                    label: Text(method.label),
                    selected: _method == method,
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    onSelected: (_) => setState(() => _method = method),
                  ),
              ],
            ),
            if (_method == ReceptionMethod.transfer)
              const Text('상대가 보여 준 이체 내역을 옆 담당자와 확인하세요. 금액은 개봉 정산에서 기록해요.'),
            if (_method == ReceptionMethod.proxy)
              TextField(
                controller: _bearer,
                maxLength: 100,
                decoration: const InputDecoration(
                  labelText: '누가 대신 왔나요?',
                  helperText: '위의 보낸 사람 대신 이 사람이 전달',
                ),
              ),
            TextField(
              controller: _memo,
              maxLength: 500,
              decoration: const InputDecoration(labelText: '메모 (선택)'),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('이름 없는 기록만 (${s.missingNames.length})'),
              value: _onlyMissingNames,
              onChanged: (v) => setState(() => _onlyMissingNames = v),
            ),
            const Text(
              '목록을 누르면 이름·관계·식권을 보완해요. 사전 송금자는 새 접수 없이 기존 기록에서 식권만 추가하세요.',
            ),
            ...s.entries.reversed
                .where((e) => !_onlyMissingNames || e.name.isEmpty)
                .map(
                  (e) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '#${e.number} ${e.name.isEmpty ? '이름 없음' : e.name}',
                    ),
                    subtitle: Text(
                      '${e.sourceId == null ? '' : '사전 송금 · '}${e.group} · ${e.method.label} · 식권 ${e.adults}/${e.children}',
                    ),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: _busy ? null : () => _run(() => _editReceipt(e)),
                  ),
                ),
          ],
        ),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Row(
            children: [
              SizedBox(
                height: 52,
                child: OutlinedButton(
                  onPressed: _busy || !_undoAvailable || s.entries.isEmpty
                      ? null
                      : () => _run(() async {
                          final last = s.entries.last;
                          if (!await _confirm(
                            '마지막 접수 취소',
                            '#${last.number} 기록과 식권 수를 되돌릴까요?\n번호는 다시 사용하지 않아요.',
                            '접수 취소',
                          )) {
                            return;
                          }
                          await _change((s) => s.undoLastEntry());
                          if (mounted) setState(() => _undoAvailable = false);
                        }),
                  child: const Text('되돌리기'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(
                  height: 52,
                  child: FilledButton(
                    onPressed: _busy ? null : () => _run(_add),
                    child: Text(_busy ? '저장 중…' : '#${s.nextNumber} 접수 저장'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );

  Widget _settlement(ReceptionSession s) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text('번호 순서대로 개봉', style: Theme.of(context).textTheme.titleLarge),
      const Text('예식 뒤 두 사람이 함께 봉투를 열고 금액을 확인해 주세요.'),
      const SizedBox(height: 8),
      Text('금액 없음 ${s.missingAmounts.length}건 · 두 사람 미확인 ${s.uncheckedCount}건'),
      Text(
        s.totalsByMethod.entries
            .map((e) => '${e.key} ${NumberFormat('#,###').format(e.value)}원')
            .join(' · '),
      ),
      Wrap(
        spacing: 12,
        children: s.totalsByRelation.entries
            .map(
              (e) => Text('${e.key} ${NumberFormat('#,###').format(e.value)}원'),
            )
            .toList(),
      ),
      if (s.entries.isNotEmpty &&
          s.missingAmounts.isEmpty &&
          s.uncheckedCount == 0)
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: _busy
                ? null
                : () => _run(() async {
                    if (!await _authorize() || !mounted || _locked) return;
                    final total = s.totalsByMethod.values.fold(0, (a, b) => a + b);
                    await showTextShareDialog(
                      context,
                      text: settlementShareText(
                        count: s.entries.length,
                        total: NumberFormat('#,##0', 'ko_KR').format(total),
                      ),
                    );
                  }),
            icon: const Icon(Icons.share_outlined),
            label: const Text('정산 요약 공유'),
          ),
        ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('금액 미입력만 보기'),
        value: _onlyMissingAmounts,
        onChanged: (v) => setState(() => _onlyMissingAmounts = v),
      ),
      if (s.entries.isEmpty) const Text('아직 접수한 기록이 없어요.'),
      for (final e in s.entries.where(
        (e) => !_onlyMissingAmounts || e.amount == null,
      ))
        Card(
          child: ListTile(
            minVerticalPadding: 12,
            title: Text('#${e.number} ${e.name.isEmpty ? '이름 없음' : e.name}'),
            subtitle: Text(
              '${e.method.label} · ${e.amount == null ? '금액 미입력' : '${NumberFormat('#,###').format(e.amount)}원'}\n'
              '${e.checkedByTwo ? '두 사람 확인 완료' : '두 사람 미확인'}',
            ),
            trailing: const Icon(Icons.edit_outlined),
            onTap: _busy ? null : () => _run(() => _settle(e)),
          ),
        ),
    ],
  );

  Widget _handovers(ReceptionSession s) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text('봉투 인계 기록', style: Theme.of(context).textTheme.titleLarge),
      const Text('정해진 사람에게만 전달하고 실제 봉투 수를 함께 세세요. 기록은 확인한 시각과 누적 봉투 수를 남겨요.'),
      _button(
        '받는 사람 확인하고 인계 기록',
        () => _run(_handover),
        icon: Icons.handshake_outlined,
      ),
      if (s.handovers.isEmpty) const Text('아직 인계 기록이 없어요.'),
      for (final h in s.handovers.reversed)
        Card(
          child: ListTile(
            title: Text('${h.receiver} · 봉투 ${h.count}개'),
            subtitle: Text(
              DateFormat('MM-dd HH:mm:ss').format(DateTime.parse(h.time)),
            ),
          ),
        ),
    ],
  );

  Widget _finish(ReceptionSession s) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text('기록 보관과 장부 전달', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      const Text(
        'CSV에는 접수·식권·인계·미입력 기록도 모두 담겨요. 엑셀에서 열 수 있어요.\n'
        '장부 전달은 금액·두 사람 확인을 마친 뒤 진행해요. 이름은 받은 장부에서도 보완할 수 있어요. '
        'QR과 JSON은 정상 장부의 기록 보관 → 백업 복원에서 받아요.',
      ),
      _button(
        '엑셀용 CSV 내려받기',
        () => _run(() => _export('csv')),
        icon: Icons.table_chart_outlined,
      ),
      _button(
        '신랑·신부 장부로 보낼 JSON',
        () => _run(() => _export('json')),
        icon: Icons.file_download_outlined,
      ),
      _button(
        '신랑·신부 장부로 보낼 QR',
        () => _run(() => _export('qr')),
        icon: Icons.qr_code_2,
      ),
      _button(
        '이 기기의 정상 장부에 넣기',
        () => _run(() => _export('ledger')),
        icon: Icons.playlist_add,
      ),
      if (kIsWeb && s.weddingEventId != null)
        _button(
          '확인된 하객을 로컬 감사 목록에 반영',
          () => _run(_syncThanks),
          icon: Icons.checklist_outlined,
        ),
      const Divider(),
      _button(
        '사전 송금 명단 추가 (JSON)',
        () => _run(() async {
          final data = await _readTransfers();
          if (data == null) return;
          var count = 0;
          await _change((s) => count = s.importTransfers(data));
          if (mounted) setState(() => _undoAvailable = false);
          _snack('이체 $count건을 추가했어요. 같은 원본 기록은 건너뛰어요.');
        }),
        icon: Icons.file_open_outlined,
      ),
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
        _button(
          '사전 송금 명단 추가 (QR)',
          () => _run(() async {
            final data = await _readTransfers(qr: true);
            if (data == null) return;
            var count = 0;
            await _change((s) => count = s.importTransfers(data));
            if (mounted) setState(() => _undoAvailable = false);
            _snack('이체 $count건을 추가했어요. 같은 원본 기록은 건너뛰어요.');
          }),
          icon: Icons.qr_code_scanner,
        ),
      const SizedBox(height: 20),
      _button('이 기기에서 지우기', () => _run(_delete), icon: Icons.delete_outline),
      const Text(
        'PIN은 화면 잠금입니다. 브라우저·기기 저장소는 암호화하지 않아요. '
        '공용 기기에서는 끝난 뒤 지우고, 내보낸 파일도 별도로 정리하세요.',
      ),
    ],
  );
}

class _InvitedPicker extends StatefulWidget {
  const _InvitedPicker({required this.rows});
  final List<(int, WeddingGuest)> rows;

  @override
  State<_InvitedPicker> createState() => _InvitedPickerState();
}

class _InvitedPickerState extends State<_InvitedPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final rows = widget.rows.where((row) =>
      row.$2.name.toLowerCase().contains(_query)).toList();
    return AlertDialog(
      title: const Text('이쪽 초대 명단에서 선택'),
      content: SizedBox(width: 400, height: 290, child: Column(children: [
        TextField(
          autofocus: true,
          decoration: const InputDecoration(labelText: '이름 검색'),
          onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
        ),
        Expanded(child: rows.isEmpty
          ? const Center(child: Text('일치하는 하객이 없어요.'))
          : ListView.builder(itemCount: rows.length, itemBuilder: (context, index) {
            final (i, row) = rows[index];
            return ListTile(
              title: Text('${row.name} #${i + 1}'),
              subtitle: Text(row.reply.label),
              onTap: () => Navigator.pop(context, row),
            );
          })),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소'))],
    );
  }
}

class _PinDialog extends StatefulWidget {
  const _PinDialog({required this.session});
  final ReceptionSession session;

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final _controller = TextEditingController();
  bool _checking = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    setState(() => _checking = true);
    final valid = await widget.session.verifyPin(_controller.text);
    if (!mounted) return;
    if (valid) {
      _controller.clear();
      Navigator.pop(context, true);
    } else {
      setState(() {
        _checking = false;
        _error = 'PIN이 맞지 않아요.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('축의대 PIN 확인'),
    content: TextField(
      controller: _controller,
      autofocus: true,
      obscureText: true,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      maxLength: 6,
      enabled: !_checking,
      decoration: InputDecoration(labelText: 'PIN 4~6자리', errorText: _error),
      onSubmitted: (_) {
        if (!_checking) _verify();
      },
    ),
    actions: [
      TextButton(
        onPressed: _checking ? null : () => Navigator.pop(context, false),
        child: const Text('취소'),
      ),
      FilledButton(
        onPressed: _checking ? null : _verify,
        child: Text(_checking ? '확인 중…' : '확인'),
      ),
    ],
  );
}
