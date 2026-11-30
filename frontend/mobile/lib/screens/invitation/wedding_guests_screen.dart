import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/wedding_guests.dart';

class WeddingGuestsScreen extends StatefulWidget {
  const WeddingGuestsScreen({super.key});

  @override
  State<WeddingGuestsScreen> createState() => _WeddingGuestsScreenState();
}

class _WeddingGuestsScreenState extends State<WeddingGuestsScreen> {
  WeddingGuests? _guests;
  bool _busy = false;
  bool _thanks = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _run(() async {
      final data = await WeddingGuests.load();
      if (mounted) setState(() => _guests = data);
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = '이 기기의 하객 명단을 처리하지 못했어요.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _change(void Function(WeddingGuests) apply) async {
    final current = _guests!;
    final next = WeddingGuests(
      eventId: current.eventId,
      rows: current.rows
          .map((row) => WeddingGuest.fromJson(row.toJson()))
          .toList(),
    );
    apply(next);
    await next.save();
    if (mounted) setState(() => _guests = next);
  }

  Future<void> _edit([WeddingGuest? row]) async {
    final result = await showDialog<(String, String, GuestReply)>(
      context: context,
      builder: (_) => _GuestDialog(row: row),
    );
    if (result == null || !mounted) return;
    await _change(
      (list) => list.upsert(result.$1, result.$2, result.$3, previous: row),
    );
  }

  Future<void> _reset() async {
    final reset = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('이 기기의 명단을 비울까요?'),
        content: const Text('회신과 감사 체크가 지워져요. 공개 청첩장과 이미 저장한 축의대 기록은 바뀌지 않아요.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('명단 비우기'),
          ),
        ],
      ),
    );
    if (reset != true || !mounted) return;
    await _guests!.clear();
    if (mounted) setState(() => _guests = WeddingGuests());
  }

  Future<void> _copy() async {
    await Clipboard.setData(
      const ClipboardData(text: '저희 결혼을 축하해 주셔서 감사합니다. 보내 주신 마음 오래 간직하겠습니다.'),
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('감사 문구를 복사했어요. 메시지는 발송하지 않았어요.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _guests;
    return Scaffold(
      appBar: AppBar(title: const Text('하객 명단 · 감사 인사')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 660),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text(
                '한 예식의 명단을 이 브라우저에만 저장해요. 카톡·문자로 받은 회신은 직접 표시하세요. '
                '회신은 실제 참석이나 수납 기록이 아니에요.',
              ),
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('초대 명단')),
                  ButtonSegment(value: true, label: Text('감사할 하객')),
                ],
                selected: {_thanks},
                onSelectionChanged: (v) => setState(() => _thanks = v.first),
              ),
              if (list != null) ...[
                const SizedBox(height: 8),
                if (!_thanks) ...[
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _busy ? null : () => _run(_edit),
                        icon: const Icon(Icons.person_add_alt),
                        label: const Text('하객 추가'),
                      ),
                      OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () async {
                                await Navigator.pushNamed(
                                  context,
                                  '/reception',
                                );
                                if (!mounted) return;
                                await _run(() async {
                                  final data = await WeddingGuests.load();
                                  if (mounted) setState(() => _guests = data);
                                });
                              },
                        child: const Text('축의대 열기'),
                      ),
                    ],
                  ),
                  if (list.rows.isEmpty)
                    const Text('아직 추가한 하객이 없어요. 외부 청첩장이나 종이 명단의 하객도 넣을 수 있어요.'),
                  for (final (i, row) in list.rows.indexed)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('${row.name} · ${row.side} #${i + 1}'),
                      subtitle: Text(
                        '${row.reply.label}${row.attended ? ' · 실제 참석' : ''}',
                      ),
                      onTap: _busy ? null : () => _run(() => _edit(row)),
                      trailing: IconButton(
                        tooltip: row.attended ? '실제 참석 표시 취소' : '실제 참석 표시',
                        onPressed: _busy
                            ? null
                            : () => _run(
                                () => _change((next) {
                                  next.rows[i].attended = !row.attended;
                                }),
                              ),
                        icon: Icon(
                          row.attended
                              ? Icons.check_circle
                              : Icons.how_to_reg_outlined,
                        ),
                      ),
                    ),
                  if (list.rows.isNotEmpty)
                    TextButton(
                      onPressed: _busy ? null : () => _run(_reset),
                      child: const Text('이 기기의 명단 비우기'),
                    ),
                ] else ...[
                  const Text(
                    '실제 참석을 표시했거나 축의대에서 확인된 하객만 보여요. 금액은 표시하거나 복사하지 않아요.',
                  ),
                  OutlinedButton(
                    onPressed: _busy ? null : () => _run(_copy),
                    child: const Text('감사 문구 복사'),
                  ),
                  if (!list.rows.any((row) => row.needsThanks))
                    const Text('아직 감사 목록에 올릴 하객이 없어요.'),
                  for (final (i, row) in list.rows.indexed)
                    if (row.needsThanks)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('${row.name} · ${row.side} #${i + 1}'),
                        subtitle: Text(row.thanked ? '감사 인사 완료' : '감사 인사 전'),
                        value: row.thanked,
                        onChanged: _busy
                            ? null
                            : (value) => _run(
                                () => _change((next) {
                                  next.rows[i].thanked = value ?? false;
                                }),
                              ),
                      ),
                ],
              ],
              if (_busy) const LinearProgressIndicator(),
              if (_error case final String error)
                Semantics(liveRegion: true, child: Text(error)),
            ],
          ),
        ),
      ),
    );
  }
}

class _GuestDialog extends StatefulWidget {
  const _GuestDialog({this.row});
  final WeddingGuest? row;

  @override
  State<_GuestDialog> createState() => _GuestDialogState();
}

class _GuestDialogState extends State<_GuestDialog> {
  late final _name = TextEditingController(text: widget.row?.name);
  late var _side = widget.row?.side ?? '신랑 측';
  late var _reply = widget.row?.reply ?? GuestReply.waiting;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.row == null ? '하객 추가' : '하객 정보 수정'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _name,
          autofocus: true,
          maxLength: 80,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: '하객 이름'),
        ),
        DropdownButtonFormField<String>(
          initialValue: _side,
          decoration: const InputDecoration(labelText: '초대한 쪽'),
          items: [
            for (final side in ['신랑 측', '신부 측'])
              DropdownMenuItem(value: side, child: Text(side)),
          ],
          onChanged: (value) => _side = value ?? _side,
        ),
        DropdownButtonFormField<GuestReply>(
          initialValue: _reply,
          decoration: const InputDecoration(labelText: '부부가 직접 받은 회신'),
          items: [
            for (final reply in GuestReply.values)
              DropdownMenuItem(value: reply, child: Text(reply.label)),
          ],
          onChanged: (value) => _reply = value ?? _reply,
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('취소'),
      ),
      FilledButton(
        onPressed: _name.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, (_name.text, _side, _reply)),
        child: const Text('저장'),
      ),
    ],
  );
}
