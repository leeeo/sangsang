import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/event_reminders.dart';
import '../../data/reminder_platform.dart';
import '../../widgets/app_shell.dart';

class ReminderScreen extends StatefulWidget {
  const ReminderScreen({super.key, this.store, this.platform, this.now});

  /// Test seams; the app opens the saved reminders and the real platform.
  final EventReminderStore? store;
  final ReminderPlatform? platform;
  final DateTime Function()? now;

  @override
  State<ReminderScreen> createState() => _ReminderScreenState();
}

class _ReminderScreenState extends State<ReminderScreen> {
  static final _dayFormat = DateFormat('yyyy년 M월 d일');

  late final ReminderPlatform _platform =
      widget.platform ?? ReminderPlatform.current();
  EventReminderStore? _store;
  List<EventReminder> _events = const [];
  ReminderSettings _settings = const ReminderSettings();
  String? _message;
  bool _error = false, _busy = false, _blocked = false, _loadFailed = false;

  DateTime get _now => widget.now?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loadFailed = false);
    try {
      final store = widget.store ?? await EventReminderStore.open();
      // Also here: if the attempt at app start failed, saving on this screen
      // must not cancel the old reminder.
      await adoptLegacyReminder(store, _platform, now: _now);
      var blocked = false;
      if (store.settings.enabled) {
        // The user may have turned notifications off in system settings.
        blocked = !await _platform.allowed();
      }
      if (!mounted) return;
      setState(() {
        _store = store;
        _events = store.events;
        _settings = store.settings;
        _blocked = blocked;
      });
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _message = null;
      _error = false;
    });
    try {
      await action();
    } catch (_) {
      if (mounted) _status('알림을 처리하지 못했어요. 다시 시도해 주세요.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _status(String text, {bool error = false}) => setState(() {
    _message = text;
    _error = error;
  });

  Future<void> _toggle(bool on) => _run(() async {
    final store = _store!;
    if (!on) {
      await store.saveSettings(_settings.copyWith(enabled: false));
      await store.clearShown();
      await _platform.cancelAll();
      if (!mounted) return;
      setState(() {
        _settings = store.settings;
        _blocked = false;
      });
      _status('알림을 껐어요. 일정은 그대로 남아 있어요.');
      return;
    }
    final proceed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('알림을 켤까요?'),
        content: Text(
          _platform.scheduledDelivery
              ? '정한 시각에 이 휴대폰에서 알림을 보여주기 위해 Android 알림 권한을 요청해요. 이름·금액은 알림에 넣지 않아요. 허용하지 않아도 장부는 계속 쓸 수 있어요.'
              : '웹에서는 정한 시각 이후에 앱을 열었을 때 알림을 보여줘요. 이를 위해 브라우저의 알림 권한을 요청해요. 이름·금액은 알림에 넣지 않아요. 허용하지 않아도 장부는 계속 쓸 수 있어요.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('나중에'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('권한 요청'),
          ),
        ],
      ),
    );
    if (!mounted || proceed != true) return;
    final allowed =
        await _platform.allowed() || await _platform.requestPermission();
    if (!mounted) return;
    setState(() => _blocked = !allowed);
    if (!allowed) return;
    await store.saveSettings(_settings.copyWith(enabled: true));
    await syncReminders(store, _platform, now: _now);
    if (!mounted) return;
    setState(() => _settings = store.settings);
    await announceDueReminders(store, _platform, now: _now);
    if (!mounted) return;
    _status(
      _platform.scheduledDelivery
          ? '경조사 알림을 켰어요.'
          : '경조사 알림을 켰어요. 웹에서는 정한 시각 이후에 앱을 열면 알려 드려요.',
    );
  });

  Future<void> _pickTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _settings.hour, minute: _settings.minute),
    );
    if (!mounted || time == null) return;
    await _run(() async {
      final store = _store!;
      await store.saveSettings(
        _settings.copyWith(hour: time.hour, minute: time.minute),
      );
      await syncReminders(store, _platform, now: _now);
      if (mounted) setState(() => _settings = store.settings);
    });
  }

  Future<void> _saveEvents(List<EventReminder> events, String done) =>
      _run(() async {
        final store = _store!;
        await store.saveEvents(events);
        await syncReminders(store, _platform, now: _now);
        if (!mounted) return;
        setState(() => _events = store.events);
        _status(done);
      });

  Future<void> _edit([EventReminder? current]) async {
    final result = await showDialog<EventReminder>(
      context: context,
      builder: (_) => _EventDialog(current: current, today: dateOnly(_now)),
    );
    if (!mounted || result == null) return;
    final others = _events.where((e) => e.id != result.id);
    if (current == null && _events.length >= reminderEventLimit) {
      _status('일정은 $reminderEventLimit개까지 저장할 수 있어요.', error: true);
      return;
    }
    await _saveEvents([
      ...others,
      result,
    ], current == null ? '일정을 추가했어요.' : '일정을 고쳤어요.');
  }

  Future<void> _delete(EventReminder event) => _saveEvents([
    for (final e in _events)
      if (e.id != event.id) e,
  ], '일정을 지웠어요.');

  String _dday(EventReminder event) {
    final days = event.date.difference(dateOnly(_now)).inDays;
    return days < 0
        ? '지난 일정'
        : days == 0
        ? '오늘'
        : 'D-$days';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final next = _settings.enabled && !_blocked
        ? upcomingFireTimes(_events, _now, _settings).firstOrNull
        : null;
    final store = _store;
    return Scaffold(
      appBar: AppBar(title: const Text('경조사 알림')),
      body: PageBody(
        maxWidth: 640,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_loadFailed)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('저장된 알림 일정을 불러오지 못했어요.'),
                      TextButton(onPressed: _load, child: const Text('다시 시도')),
                    ],
                  ),
                ),
              )
            else if (store == null)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  // Each row keeps its own semantics node, so a warning is not
                  // folded into the neighbouring time row for screen readers.
                  child: Semantics(
                    explicitChildNodes: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            '경조사 알림 받기',
                            style: theme.textTheme.titleMedium,
                          ),
                          subtitle: Text(
                            !_platform.supported
                                ? '이 기기에서는 알림을 보낼 수 없어요. 아래 일정은 여기서 확인할 수 있어요.'
                                : _platform.scheduledDelivery
                                ? '정한 날 이 휴대폰에서 알려 드려요. 알림에 이름이나 금액을 표시하지 않아요.'
                                : '웹에서는 정한 시각 이후에 앱을 열면 알려 드려요. 앱을 닫아 둔 채로는 알림이 오지 않아요. 알림에 이름이나 금액을 표시하지 않아요.',
                          ),
                          value: _settings.enabled,
                          onChanged: _busy || !_platform.supported
                              ? null
                              : _toggle,
                        ),
                        if (_blocked) ...[
                          const SizedBox(height: 8),
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              '알림 권한이 꺼져 있어요. 기기나 브라우저 설정에서 허용하면 다시 켤 수 있어요.',
                              style: TextStyle(color: theme.colorScheme.error),
                            ),
                          ),
                          if (_platform.scheduledDelivery)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _run(_platform.openSettings),
                                child: const Text('Android 알림 설정 열기'),
                              ),
                            ),
                        ],
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('알림 시각'),
                          subtitle: Text(
                            TimeOfDay(
                              hour: _settings.hour,
                              minute: _settings.minute,
                            ).format(context),
                          ),
                          trailing: const Icon(Icons.schedule),
                          onTap: _busy ? null : _pickTime,
                        ),
                        if (next != null)
                          Text(
                            '다음 알림: ${_dayFormat.format(next)} ${TimeOfDay.fromDateTime(next).format(context)}',
                          )
                        else if (_settings.enabled && !_blocked)
                          const Text('앞으로 알릴 일정이 없어요.'),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('챙길 일정', style: theme.textTheme.titleLarge),
                      const SizedBox(height: 8),
                      if (_events.isEmpty)
                        const Text('아직 일정이 없어요. 결혼식처럼 챙길 날짜를 추가해 보세요.')
                      else
                        for (final event in _events)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              event.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${_dayFormat.format(event.date)} · ${leadLabel(event.leadDays)} 알림',
                            ),
                            onTap: _busy ? null : () => _edit(event),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _dday(event),
                                  style: theme.textTheme.labelLarge,
                                ),
                                IconButton(
                                  tooltip: '${event.title} 일정 지우기',
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: _busy
                                      ? null
                                      : () => _delete(event),
                                ),
                              ],
                            ),
                          ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.icon(
                          onPressed: _busy ? null : _edit,
                          icon: const Icon(Icons.add),
                          label: const Text('일정 추가'),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '일정은 이 기기에만 저장돼요. 백업 파일에는 들어가지 않고, 기기를 바꾸면 다시 입력해야 해요. 기기 설정이나 절전 상태에 따라 알림이 늦어질 수 있어요.'
                        '${_platform.scheduledDelivery ? ' 휴대폰이 꺼져 있던 동안 지난 알림은 다시 켠 뒤 한 번 알려 드려요(3일 이내).' : ''}',
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (_message case final message?)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    message,
                    style: _error
                        ? TextStyle(color: theme.colorScheme.error)
                        : null,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EventDialog extends StatefulWidget {
  const _EventDialog({required this.current, required this.today});

  final EventReminder? current;
  final DateTime today;

  @override
  State<_EventDialog> createState() => _EventDialogState();
}

class _EventDialogState extends State<_EventDialog> {
  late final _title = TextEditingController(text: widget.current?.title);
  late DateTime? _date = widget.current?.date;
  late int _lead = widget.current?.leadDays ?? 1;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final today = widget.today;
    final first = _date != null && _date!.isBefore(today) ? _date! : today;
    final day = await showDatePicker(
      context: context,
      firstDate: first,
      lastDate: DateTime(today.year + 5, 12, 31),
      initialDate: _date ?? today,
    );
    if (mounted && day != null) setState(() => _date = day);
  }

  @override
  Widget build(BuildContext context) {
    final date = _date;
    final valid = _title.text.trim().isNotEmpty && date != null;
    return AlertDialog(
      title: Text(widget.current == null ? '일정 추가' : '일정 고치기'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _title,
              maxLength: reminderTitleLimit,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: '일정 이름',
                hintText: '예: 지인 결혼식',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _pickDate,
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(
                date == null ? '날짜 선택' : DateFormat('yyyy년 M월 d일').format(date),
              ),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<int>(
              initialValue: _lead,
              decoration: const InputDecoration(labelText: '언제 알려 드릴까요'),
              items: [
                for (final days in reminderLeadChoices)
                  DropdownMenuItem(value: days, child: Text(leadLabel(days))),
              ],
              onChanged: (value) => setState(() => _lead = value ?? _lead),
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
          onPressed: valid
              ? () => Navigator.pop(
                  context,
                  EventReminder(
                    id:
                        widget.current?.id ??
                        DateTime.now().microsecondsSinceEpoch.toRadixString(36),
                    title: _title.text,
                    date: date,
                    leadDays: _lead,
                  ),
                )
              : null,
          child: const Text('저장'),
        ),
      ],
    );
  }
}
