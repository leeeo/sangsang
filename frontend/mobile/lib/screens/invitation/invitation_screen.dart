import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/invitation_photos.dart';
import '../../data/invitation_store.dart';
import '../../widgets/text_share_dialog.dart';
import 'wedding_guests_screen.dart';

class InvitationScreen extends StatefulWidget {
  const InvitationScreen({super.key});

  @override
  State<InvitationScreen> createState() => _InvitationScreenState();
}

class _InvitationScreenState extends State<InvitationScreen> {
  final _fields = {
    for (final key in invitationFields.keys) key: TextEditingController(),
  };
  final _code = TextEditingController();
  final _form = GlobalKey<FormState>();
  final _api = InvitationApi();
  InvitationDraft? _draft;
  final _photos = <Uint8List>[];
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _run(() async {
      final stored = await InvitationDraft.load();
      if (!mounted) return;
      for (final key in _fields.keys) {
        final text = stored.fields[key] ?? '';
        _fields[key]!.text = key == 'when' ? text.replaceFirst('T', ' ') : text;
      }
      setState(() => _draft = stored);
    });
  }

  @override
  void dispose() {
    for (final controller in [..._fields.values, _code]) {
      controller.dispose();
    }
    super.dispose();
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
    } on DioException catch (e) {
      final message = switch (e.response?.statusCode) {
        400 => '예식일과 입력 내용을 확인해 주세요. 만료일은 발행일로부터 180일 이내여야 해요.',
        403 => '발행 코드가 맞지 않거나 사용할 수 없어요.',
        404 => '이 브라우저에서 이 청첩장을 내릴 수 없어요.',
        413 => '사진이 너무 커요. 다른 사진을 선택해 주세요.',
        429 => '요청이 많아요. 잠시 뒤 다시 시도해 주세요.',
        503 => '지금은 새 청첩장을 발행할 수 없어요.',
        _ => '서버에 연결하지 못했어요. 연결을 확인하고 같은 코드로 다시 시도해 주세요.',
      };
      if (mounted) setState(() => _error = message);
    } catch (_) {
      if (mounted) setState(() => _error = '처리를 마치지 못했어요. 브라우저를 확인해 주세요.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Map<String, String> get _edited => {
    for (final entry in _fields.entries)
      entry.key: switch (entry.key) {
        'phone' => entry.value.text.trim().replaceAll(RegExp(r'[ -]'), ''),
        'when' => entry.value.text.trim().replaceFirst(' ', 'T'),
        _ => entry.value.text.trim(),
      },
  };

  Future<void> _save() async {
    _draft!.fields
      ..clear()
      ..addAll(_edited);
    await _draft!.save();
  }

  Future<void> _pickWhen() async {
    final now = DateTime.now().toUtc().add(const Duration(hours: 9));
    final today = DateTime(now.year, now.month, now.day);
    final old = DateTime.tryParse(_fields['when']!.text);
    final date = await showDatePicker(
      context: context,
      initialDate:
          old != null &&
              !old.isBefore(today) &&
              !old.isAfter(today.add(const Duration(days: 150)))
          ? old
          : today,
      firstDate: today,
      lastDate: today.add(const Duration(days: 150)),
      helpText: '예식 날짜 · 한국 시간',
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: old == null
          ? const TimeOfDay(hour: 12, minute: 0)
          : TimeOfDay.fromDateTime(old),
      helpText: '예식 시각 · 한국 시간',
    );
    if (time == null || !mounted) return;
    final dateTime = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    setState(
      () => _fields['when']!.text = DateFormat(
        'yyyy-MM-dd HH:mm',
      ).format(dateTime),
    );
  }

  Future<bool> _confirm({
    required String title,
    required Widget content,
    required String action,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: Text(title),
          content: content,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(action),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> _publish() async {
    if (!_form.currentState!.validate()) return;
    final code = _code.text.trim();
    if (!RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(code)) {
      throw const FormatException('받으신 발행 코드를 확인해 주세요.');
    }
    final fields = _edited;
    final preview = _preview(fields, includePhotos: true, warning: true);
    if (!await _confirm(
      title: '이 내용으로 발행할까요?',
      content: preview,
      action: '발행',
    )) {
      return;
    }
    if (!mounted) return;
    final draft = _draft!;
    draft.owner ??= newInvitationToken(32);
    await _save(); // Persist the delete credential before any network request.
    final page = await _api.publish(
      code: code,
      owner: draft.owner!,
      fields: fields,
      photos: _photos,
    );
    draft.published = page;
    await draft.save();
    if (!mounted) return;
    _code.clear();
    _photos.clear();
    setState(() {});
  }

  Future<void> _delete() async {
    if (!await _confirm(
      title: '공개 청첩장을 내릴까요?',
      content: const Text(
        '링크에서 본문과 사진이 지워져요. 이미 전달되거나 복사된 사본과 이 기기의 하객 명단은 남아요. 다시 발행하려면 새 코드가 필요해요.',
      ),
      action: '청첩장 삭제',
    )) {
      return;
    }
    final draft = _draft!;
    await _api.delete(draft.published!, draft.owner!);
    draft.published = null;
    draft.owner = null;
    await draft.save();
    if (mounted) setState(() {});
  }

  Widget _preview(
    Map<String, String> values, {
    bool includePhotos = false,
    bool warning = false,
  }) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        '${values['first']} · ${values['second']}',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      Text('${values['when']?.replaceAll('T', ' ')} (한국 시간)'),
      const SizedBox(height: 12),
      Text('${values['venue']}\n${values['address']}'),
      const SizedBox(height: 12),
      Text(values['greeting'] ?? ''),
      if (values['phone']?.isNotEmpty ?? false) Text('연락처: ${values['phone']}'),
      if (values['account']?.isNotEmpty ?? false)
        Text('축의 계좌: ${values['account']}'),
      if (includePhotos && _photos.isNotEmpty) Text('공개 사진 ${_photos.length}장'),
      if (warning) ...[
        const SizedBox(height: 16),
        const Text(
          '링크가 전달되면 누구나 볼 수 있어요. 사진과 타인의 연락처·계좌를 올리기 전에 공개 동의를 받으세요. '
          '예식 30일 뒤에 만료되며, 이 브라우저의 저장 데이터를 지우면 직접 삭제할 수 없어요. 하객 명단과 회신은 전송하지 않아요.',
        ),
      ],
    ],
  );

  Widget _field(
    String key,
    String label, {
    bool optional = false,
    int lines = 1,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextFormField(
        controller: _fields[key],
        enabled: !_busy,
        maxLength: invitationFields[key],
        readOnly: key == 'when',
        onTap: key == 'when' ? _pickWhen : null,
        maxLines: lines,
        keyboardType: key == 'phone' ? TextInputType.phone : null,
        textCapitalization: key == 'phone'
            ? TextCapitalization.none
            : TextCapitalization.sentences,
        decoration: InputDecoration(
          labelText: label,
          counterText: '',
          suffixIcon: key == 'when' ? const Icon(Icons.event_outlined) : null,
        ),
        validator: (value) {
          if (!optional && (value?.trim().isEmpty ?? true)) return '입력해 주세요.';
          if (key == 'phone' &&
              value != null &&
              value.trim().isNotEmpty &&
              !RegExp(
                r'^\+?[0-9]{8,16}$',
              ).hasMatch(value.trim().replaceAll(RegExp(r'[ -]'), ''))) {
            return '문자·전화에 사용할 번호를 입력해 주세요.';
          }
          return null;
        },
      ),
    );
  }

  Widget _editor() => Form(
    key: _form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('예식 안내', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        _field('first', '첫 번째 분 이름'),
        _field('second', '두 번째 분 이름'),
        _field('when', '예식 날짜와 시각 (한국 시간)'),
        _field('venue', '예식장 이름'),
        _field('address', '예식장 주소', lines: 2),
        _field('greeting', '인사말 (교통 안내도 적을 수 있어요)', lines: 4),
        _field('phone', '회신 받을 문자·전화 번호 (선택)', optional: true),
        _field('account', '은행·계좌·예금주 (선택)', optional: true, lines: 2),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _busy || _photos.length >= 3
              ? null
              : () => _run(() async {
                  final photos = await pickInvitationPhotos(3 - _photos.length);
                  if (mounted) setState(() => _photos.addAll(photos));
                }),
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: Text('사진 추가 (${_photos.length}/3)'),
        ),
        if (_photos.isNotEmpty)
          Wrap(
            spacing: 8,
            children: [
              for (var i = 0; i < _photos.length; i++)
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.memory(
                      _photos[i],
                      width: 78,
                      height: 72,
                      fit: BoxFit.cover,
                      semanticLabel: '사진 ${i + 1}',
                    ),
                    IconButton(
                      tooltip: '사진 ${i + 1} 빼기',
                      icon: const Icon(Icons.close),
                      onPressed: _busy
                          ? null
                          : () => setState(() => _photos.removeAt(i)),
                    ),
                  ],
                ),
            ],
          ),
        const Text('사진은 이 기기에서 위치 정보 등을 제거하고 줄여요. 화면을 닫으면 발행 전 사진은 저장되지 않아요.'),
        const SizedBox(height: 16),
        if (_api.ready)
          TextField(
            controller: _code,
            obscureText: true,
            enableSuggestions: false,
            enabled: !_busy,
            autocorrect: false,
            maxLength: 43,
            decoration: const InputDecoration(labelText: '초대받은 부부의 발행 코드'),
          ),
        if (!_api.ready)
          const Text('이 환경에서는 공개 발행이 준비되지 않았어요. 초안과 하객 명단은 쓸 수 있어요.'),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton(
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                      await _save();
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('같은 브라우저에 글 초안을 저장했어요.'),
                          ),
                        );
                      }
                    }),
              child: const Text('이 기기에 초안 저장'),
            ),
            OutlinedButton(
              onPressed: _busy
                  ? null
                  : () => _confirm(
                      title: '청첩장 내용 미리보기',
                      content: _preview(_edited, includePhotos: true),
                      action: '확인',
                    ),
              child: const Text('미리보기'),
            ),
            if (_api.ready)
              FilledButton(
                onPressed: _busy ? null : () => _run(_publish),
                child: const Text('발행 전 확인'),
              ),
          ],
        ),
      ],
    ),
  );

  Widget _published(PublishedInvitation page) {
    final expiration = DateTime.fromMillisecondsSinceEpoch(
      page.expires * 1000,
      isUtc: true,
    ).add(const Duration(hours: 9));
    final text = _api.ready && !page.expired ? _api.url(page) : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          page.expired ? '만료된 청첩장' : '공개 중인 청첩장',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        Text(
          '만료: ${DateFormat("yyyy. M. d. HH:mm").format(expiration)} (한국 시간)',
        ),
        if (text != null) ...[
          const SizedBox(height: 8),
          SelectableText(text),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: _busy
                    ? null
                    : () => showTextShareDialog(
                        context,
                        text: text,
                        customTitle: '청첩장 링크 공유',
                      ),
                child: const Text('링크 공유·복사'),
              ),
              OutlinedButton(
                onPressed: _busy
                    ? null
                    : () => _run(() async {
                        if (!await launchUrl(
                          Uri.parse(text),
                          webOnlyWindowName: '_blank',
                        )) {
                          throw const FormatException(
                            '새 탭에서 열지 못했어요. 링크를 복사하세요.',
                          );
                        }
                      }),
                child: const Text('하객 화면 열기'),
              ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        if (_api.ready && _draft!.owner != null)
          TextButton(
            onPressed: _busy ? null : () => _run(_delete),
            child: const Text('공개 청첩장 삭제'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    return Scaffold(
      appBar: AppBar(title: const Text('모바일 청첩장')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 660),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 48),
            children: [
              Text(
                '예식에 초대하기',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 8),
              const Text(
                '초대받은 부부만 무료로 발행할 수 있어요. 하객은 받은 링크로 보고, 카톡이나 문자로 부부에게 직접 답해요.',
              ),
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () => Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const WeddingGuestsScreen(),
                        ),
                      ),
                icon: const Icon(Icons.people_outline),
                label: const Text('이 기기의 하객 명단 · 감사 인사'),
              ),
              const SizedBox(height: 16),
              if (draft != null && draft.published == null) _editor(),
              if (draft?.published case final PublishedInvitation page)
                _published(page),
              if (_busy) const LinearProgressIndicator(),
              if (_error case final String error)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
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
