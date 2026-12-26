import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/practice_ledger.dart';
import '../../models/person_history.dart';
import '../../models/transaction.dart';
import '../../providers/category_provider.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/month_total.dart';
import '../../widgets/record_tile.dart';
import '../relationships/person_history_widgets.dart';

/// 연습 장부의 분류. 실제 분류 저장소를 읽는 앱 공용 [CategoryProvider]를 가린다.
class _PracticeCategories extends CategoryProvider {
  @override
  String nameById(String id) => transactionEvents[id] ?? id;

  @override
  Future<void> fetchCategories() async {}
}

/// 읽기 전용 '가상 장부 체험': 받은/보낸 마음 → 사람별 기록 → 월별 합계.
///
/// [PracticeLedger]의 고정 예시만 화면 위젯에 넣는다. 저장·백업·내보내기·공유·
/// 알림·광고를 두지 않고, 실제 장부 화면으로 이동하지도 않는다.
class PracticeLedgerScreen extends StatefulWidget {
  const PracticeLedgerScreen({super.key});

  @override
  State<PracticeLedgerScreen> createState() => _PracticeLedgerScreenState();
}

class _PracticeLedgerScreenState extends State<PracticeLedgerScreen> {
  static const _steps = ['받은·보낸', '사람별', '월별 합계'];

  final _people = PersonHistory.group(
    PracticeLedger.people,
    PracticeLedger.records,
  )..sort((a, b) => a.name.compareTo(b.name));
  var _step = 0;
  var _type = 'all';
  String? _openPerson;
  ({int month, String type})? _openTotal;
  final _monthDetail = GlobalKey();

  void _showPerson(String? name) => setState(() {
    _step = 1;
    _openPerson = name;
  });

  /// 합계 아래에 펼친 기록이 화면 밖이면 보이는 곳까지 올린다.
  void _showTotal(int month, bool sent) {
    setState(
      () => _openTotal = (month: month, type: sent ? 'expense' : 'income'),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final detail = _monthDetail.currentContext;
      if (detail == null || !detail.mounted) return;
      Scrollable.ensureVisible(
        detail,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final last = _step == _steps.length - 1;
    return ChangeNotifierProvider<CategoryProvider>(
      create: (_) => _PracticeCategories(),
      child: Scaffold(
        appBar: AppBar(title: const Text('연습용 장부')),
        body: SafeArea(
          child: Column(
            children: [
              // 목록 밖에 두어 스크롤해도 '연습용' 표시가 남는다.
              Material(
                key: const ValueKey('practice-banner'),
                color: theme.colorScheme.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 10,
                  ),
                  child: PageBody(
                    maxWidth: 680,
                    child: Text(
                      '연습용 장부 · 지어낸 예시예요.\n내 기록은 읽지도 바꾸지도 않아요.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onPrimaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: PageBody(
                  maxWidth: 720,
                  child: ListView(
                    // 단계를 바꾸면 맨 위에서 시작한다.
                    key: ValueKey('practice-step-$_step'),
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          for (final (index, label) in _steps.indexed)
                            ChoiceChip(
                              key: ValueKey('practice-tab-$index'),
                              label: Text('${index + 1}. $label'),
                              selected: _step == index,
                              onSelected: (_) => setState(() => _step = index),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      ...switch (_step) {
                        0 => _directions(theme),
                        1 => _persons(theme),
                        _ => _monthly(theme),
                      },
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            // PageBody와 달리 내용 높이만 차지해야 본문이 남는다.
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Row(
                  children: [
                    if (_step > 0) ...[
                      OutlinedButton(
                        key: const ValueKey('practice-previous'),
                        onPressed: () => setState(() => _step--),
                        child: const Text('이전'),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: FilledButton(
                        key: const ValueKey('practice-next'),
                        onPressed: last
                            ? () => Navigator.pop(context)
                            : () => setState(() => _step++),
                        child: Text(
                          last ? '연습 끝내기' : '다음: ${_steps[_step + 1]}',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _intro(ThemeData theme, String title, String help) => [
    Semantics(
      header: true,
      child: Text(title, style: theme.textTheme.titleLarge),
    ),
    const SizedBox(height: 4),
    Text(
      help,
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    ),
    const SizedBox(height: 12),
  ];

  List<Widget> _recordRows(
    List<Transaction> records, {
    bool openPerson = false,
  }) => [
    for (final (index, record) in records.indexed)
      RecordTile.compact(
        key: ValueKey('practice-record-${record.id}'),
        record: record,
        firstInGroup: index == 0,
        lastInGroup: index == records.length - 1,
        onOpenPerson: openPerson
            ? () => _showPerson(record.counterpartyName)
            : null,
      ),
  ];

  List<Widget> _directions(ThemeData theme) => [
    ..._intro(theme, '받은 마음 / 보낸 마음', '기록을 누르면 그 사람의 기록이 펼쳐져요.'),
    Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final (type, label) in const [
          ('all', '전체'),
          ('income', '받은 마음'),
          ('expense', '보낸 마음'),
        ])
          ChoiceChip(
            key: ValueKey('practice-filter-$type'),
            label: Text(label),
            selected: _type == type,
            onSelected: (_) => setState(() => _type = type),
          ),
      ],
    ),
    const SizedBox(height: 12),
    ..._recordRows([
      for (final record in PracticeLedger.records)
        if (_type == 'all' || record.type == _type) record,
    ], openPerson: true),
  ];

  List<Widget> _persons(ThemeData theme) => [
    ..._intro(theme, '사람별 기록', '사람을 누르면 주고받은 기록을 펼치거나 접어요.'),
    for (final person in _people) ...[
      Card(
        margin: const EdgeInsets.only(bottom: 12),
        clipBehavior: Clip.antiAlias,
        child: Semantics(
          button: true,
          expanded: _openPerson == person.name,
          child: InkWell(
            key: ValueKey('practice-person-${person.relationship!.id}'),
            onTap: () =>
                _showPerson(_openPerson == person.name ? null : person.name),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: PersonIdentity(person)),
                      Icon(
                        _openPerson == person.name
                            ? Icons.expand_less
                            : Icons.expand_more,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  PersonTotals(person),
                ],
              ),
            ),
          ),
        ),
      ),
      if (_openPerson == person.name) ...[
        ..._recordRows(person.records),
        const SizedBox(height: 12),
      ],
    ],
  ];

  List<Widget> _monthly(ThemeData theme) => [
    ..._intro(theme, '월별 합계', '합계를 누르면 그 달의 기록이 아래에 보여요.'),
    for (final summary in PracticeLedger.months)
      Padding(
        key: ValueKey('practice-month-${summary.month}'),
        padding: const EdgeInsets.only(bottom: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${summary.year}년 ${summary.month}월',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            MonthTotals(
              summary: summary,
              onReturn: () {},
              onOpen: (sent) => _showTotal(summary.month, sent),
            ),
            if (_openTotal?.month == summary.month)
              Column(
                key: _monthDetail,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 12),
                  Text(
                    '${summary.month}월 '
                    '${_openTotal!.type == 'income' ? '받은' : '보낸'} 마음',
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  ..._recordRows(
                    PracticeLedger.recordsIn(summary.month, _openTotal!.type),
                  ),
                ],
              ),
          ],
        ),
      ),
  ];
}
