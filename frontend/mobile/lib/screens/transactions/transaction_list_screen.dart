import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:leeeo_app_core/leeeo_app_core.dart';
import 'package:provider/provider.dart';
import '../../core/app_config.dart';
import '../../core/app_theme.dart';
import '../../models/record_query.dart';
import '../../models/person_history.dart';
import '../../models/transaction.dart';
import '../../providers/category_provider.dart';
import '../../providers/relationship_provider.dart';
import '../../providers/transaction_provider.dart';
import '../../widgets/amount_text.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/record_tile.dart';
import 'transaction_form_screen.dart';
import '../relationships/person_detail_screen.dart';

class TransactionListScreen extends StatefulWidget {
  final DateTime? month;
  final String initialType;

  const TransactionListScreen({
    super.key,
    this.month,
    this.initialType = 'all',
  });

  @override
  State<TransactionListScreen> createState() => _TransactionListScreenState();
}

class _TransactionListScreenState extends State<TransactionListScreen> {
  String _selected = 'all';
  String? _deletingId;
  bool _categoryError = false;
  final _name = TextEditingController();
  String? _categoryId;
  DateTimeRange? _period;
  RecordOrder _order = RecordOrder.newest;
  int _resetVersion = 0;
  bool _firstLoad = true;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialType;
    final month = widget.month;
    if (month != null) {
      _period = DateTimeRange(
        start: DateTime(month.year, month.month),
        end: DateTime(month.year, month.month + 1, 0),
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reload();
    });
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _reset() => setState(() {
    _name.clear();
    _selected = 'all';
    _categoryId = null;
    _period = null;
    _order = RecordOrder.newest;
    _resetVersion++;
  });

  Future<void> _selectPeriod() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100, 12, 31),
      initialDateRange: _period,
    );
    if (mounted && picked != null) setState(() => _period = picked);
  }

  Future<void> _reload() async {
    setState(() => _categoryError = false);
    try {
      await Future.wait([
        // Filtering and totals must use the full ledger, not just the first page.
        AppConfig.isLocal
            ? context.read<TransactionProvider>().fetchTransactions(limit: -1)
            : context.read<TransactionProvider>().fetchTransactions(
                type: _selected == 'all' ? null : _selected,
              ),
        context.read<CategoryProvider>().fetchCategories(),
        if (widget.month != null)
          context.read<RelationshipProvider>().fetchRelationships(),
      ]);
    } catch (_) {
      if (mounted) setState(() => _categoryError = true);
    } finally {
      if (mounted && _firstLoad) setState(() => _firstLoad = false);
    }
  }

  Future<void> _addRecord() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => TransactionFormScreen(
          initialType: _selected == 'all' ? 'expense' : _selected,
        ),
      ),
    );
    if (mounted) await _reload();
  }

  Future<void> _delete(Transaction record) async {
    final colors = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('이 기록을 지울까요?'),
        content: Text(
          '${record.counterpartyName ?? '이름 없이 남긴 기록'} · '
          '${formatKRW(record.amount)}\n삭제한 기록은 되돌릴 수 없어요.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('남겨두기'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('기록 삭제'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deletingId = record.id);
    final ok = await context.read<TransactionProvider>().deleteTransaction(
      record.id,
    );
    if (!mounted) return;
    setState(() => _deletingId = null);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok ? '기록을 삭제했어요.' : '삭제하지 못했어요. 기록은 그대로 있으니 다시 시도해 주세요.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final records = context.watch<TransactionProvider>();
    final month = widget.month;
    final relationships = month == null
        ? null
        : context.watch<RelationshipProvider>();
    final local = AppConfig.isLocal;
    final categories = context.watch<CategoryProvider>().categories;
    final dateFormat = DateFormat('yyyy.MM.dd');
    final colors = Theme.of(context).colorScheme;
    final query = RecordQuery(
      name: _name.text,
      type: _selected,
      categoryId: _categoryId,
      start: _period?.start,
      end: _period?.end,
      order: _order,
    );
    final result = local ? query.apply(records.items) : null;
    final visible = result?.items ?? records.items;
    final peopleByRecord = <String, PersonHistory>{
      if (relationships != null &&
          !records.isLoading &&
          !relationships.isLoading)
        for (final person in PersonHistory.group(
          relationships.error == null ? relationships.items : [],
          records.items,
        ))
          for (final record in person.records) record.id: person,
    };
    final filtered =
        _name.text.trim().isNotEmpty ||
        _selected != 'all' ||
        _categoryId != null ||
        _period != null;
    // The home screen may have filled the shared provider with five recent
    // records. That is not a result from this screen's first query.
    final initialPending = _firstLoad;
    final usable = !_categoryError && records.error == null;
    final filters = month != null
        ? const SizedBox.shrink()
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (local) ...[
                TextField(
                  key: const ValueKey('record-name-filter'),
                  controller: _name,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: '이름으로 찾기',
                    prefixIcon: Icon(Icons.search),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children:
                    const [
                          ('all', '전체'),
                          ('expense', '보낸 마음'),
                          ('income', '받은 마음'),
                        ]
                        .map(
                          (item) => ChoiceChip(
                            key: ValueKey('filter-${item.$1}'),
                            label: Text(item.$2),
                            selected: _selected == item.$1,
                            onSelected: (_) {
                              if (_selected == item.$1) return;
                              setState(() => _selected = item.$1);
                              if (!local) _reload();
                            },
                          ),
                        )
                        .toList(),
              ),
              if (local) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        key: ValueKey('record-filter-category-$_resetVersion'),
                        decoration: const InputDecoration(labelText: '장부 분류'),
                        isExpanded: true,
                        initialValue: _categoryId ?? '',
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('모든 분류'),
                          ),
                          for (final category in categories)
                            DropdownMenuItem(
                              value: category.id,
                              child: Text(
                                category.displayName,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (value) => setState(
                          () => _categoryId = value == '' ? null : value,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<RecordOrder>(
                        key: ValueKey('record-order-$_resetVersion'),
                        decoration: const InputDecoration(labelText: '정렬'),
                        isExpanded: true,
                        initialValue: _order,
                        items: const [
                          DropdownMenuItem(
                            value: RecordOrder.newest,
                            child: Text('최근순'),
                          ),
                          DropdownMenuItem(
                            value: RecordOrder.oldest,
                            child: Text('오래된순'),
                          ),
                          DropdownMenuItem(
                            value: RecordOrder.largest,
                            child: Text('큰 금액순'),
                          ),
                          DropdownMenuItem(
                            value: RecordOrder.smallest,
                            child: Text('작은 금액순'),
                          ),
                        ],
                        onChanged: (value) {
                          if (value != null) setState(() => _order = value);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _selectPeriod,
                      icon: const Icon(Icons.date_range_outlined),
                      label: Text(
                        _period == null
                            ? '기간: 전체'
                            : '${dateFormat.format(_period!.start)} ~ ${dateFormat.format(_period!.end)}',
                      ),
                    ),
                    if (filtered || _order != RecordOrder.newest)
                      TextButton(onPressed: _reset, child: const Text('초기화')),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              if (initialPending)
                const SizedBox.shrink()
              else if (usable && result != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '결과 ${visible.length}건 · 합계 ${formatKRW(result.total)}',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 12,
                          runSpacing: 4,
                          children: [
                            Text('보냄 ${formatKRW(result.sent)}'),
                            Text('받음 ${formatKRW(result.received)}'),
                          ],
                        ),
                        if (visible.any(
                          (record) =>
                              result.sameNameNumbers.containsKey(record.id),
                        )) ...[
                          const SizedBox(height: 8),
                          const Text('같은 이름은 날짜·분류·메모로 구분해 보세요.'),
                        ],
                      ],
                    ),
                  ),
                )
              else if (usable)
                Text('기록 ${records.total}건'),
            ],
          );
    return Scaffold(
      appBar: AppBar(
        title: month == null
            ? const Text('주고받은 기록')
            : Text(
                '${DateFormat('yyyy년 M월').format(month)} ${_selected == 'income' ? '받은' : '보낸'} 마음',
              ),
        actions: [
          if (records.items.isNotEmpty)
            IconButton(
              key: const ValueKey('list-add-record'),
              onPressed: _addRecord,
              tooltip: '경조사비 기록',
              icon: const Icon(Icons.add),
            ),
        ],
      ),
      body: SkeletonDelay(
        pending: initialPending,
        builder: (context, showSkeleton) => PageBody(
          child: RefreshIndicator(
            onRefresh: _reload,
            child: CustomScrollView(
              key: const ValueKey('record-list'),
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  sliver: SliverToBoxAdapter(
                    child: initialPending && month == null
                        ? _withPendingTotals(
                            filters,
                            visible: showSkeleton,
                            local: local,
                          )
                        : filters,
                  ),
                ),
                if (initialPending)
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    sliver: SliverList.builder(
                      itemCount: 7,
                      itemBuilder: (_, index) => ExcludeSemantics(
                        child: Opacity(
                          opacity: showSkeleton ? 1 : 0,
                          child: AppTheme.recordSkeleton(
                            context,
                            RecordTile.skeleton(
                              key: ValueKey('record-skeleton-$index'),
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                else if (records.isLoading && visible.isEmpty)
                  const SliverToBoxAdapter(
                    child: Center(
                      child: CircularProgressIndicator(
                        semanticsLabel: '기록을 불러오는 중',
                      ),
                    ),
                  )
                else if (_categoryError ||
                    (records.error != null && visible.isEmpty))
                  SliverToBoxAdapter(
                    child: AppErrorState(
                      message: _categoryError
                          ? '분류 정보를 불러오지 못했어요.'
                          : records.error!,
                      onRetry: _reload,
                    ),
                  )
                else if (visible.isEmpty)
                  SliverToBoxAdapter(
                    child: AppEmptyState(
                      icon: Icons.history_outlined,
                      title: month != null
                          ? '이 달에는 기록이 없어요'
                          : filtered
                          ? '조건에 맞는 기록이 없어요'
                          : '아직 남긴 기록이 없어요',
                      message: month != null
                          ? '이 달의 ${_selected == 'income' ? '받은' : '보낸'} 마음이 여기에 보여요.'
                          : filtered
                          ? '검색어나 필터를 바꿔 보세요.'
                          : '축하와 위로를 전한 날을 기억해 두세요.',
                      actionLabel: month == null
                          ? (local && filtered ? '필터 초기화' : '경조사비 기록')
                          : null,
                      onAction: month == null
                          ? (local && filtered ? _reset : _addRecord)
                          : null,
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    sliver: SliverList.builder(
                      itemCount: visible.length,
                      itemBuilder: (_, index) {
                        final record = visible[index];
                        final person = peopleByRecord[record.id];
                        return RecordTile(
                          key: ValueKey(record.id),
                          record: record,
                          reserveListSlots: month == null,
                          showEvent: month != null,
                          relationshipLabel:
                              person?.relationship?.relationshipType,
                          onOpenPerson:
                              person == null || relationships?.error != null
                              ? null
                              : () => Navigator.push<void>(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => PersonDetailScreen(
                                      person: person,
                                      onRefresh: _reload,
                                    ),
                                  ),
                                ),
                          sameNameNumber: result?.sameNameNumbers[record.id],
                          onDelete: month != null || _deletingId == record.id
                              ? null
                              : () => _delete(record),
                        );
                      },
                    ),
                  ),
                if (records.error != null && visible.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        records.error!,
                        style: TextStyle(color: colors.error),
                      ),
                    ),
                  ),
                if (records.isLoadingMore)
                  const SliverToBoxAdapter(
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (!local && records.hasMore)
                  SliverToBoxAdapter(
                    child: OutlinedButton(
                      key: const ValueKey('load-more-records'),
                      onPressed: records.loadMore,
                      child: Text(
                        '이전 기록 더 보기 (${records.items.length}/${records.total})',
                      ),
                    ),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 20)),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: month == null ? const AppNavigation(index: 1) : null,
    );
  }

  Widget _withPendingTotals(
    Widget filters, {
    required bool visible,
    required bool local,
  }) {
    final filterColumn = filters as Column;
    final theme = Theme.of(context);
    final placeholder = local
        ? Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonLine(
                    sizingText: Text(
                      '결과 0건 · 합계 0원',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Row(
                    children: [
                      SkeletonLine(sizingText: Text('보냄 0원')),
                      SizedBox(width: 12),
                      SkeletonLine(sizingText: Text('받음 0원')),
                    ],
                  ),
                ],
              ),
            ),
          )
        : const SkeletonLine(sizingText: Text('기록 00건'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...filterColumn.children.take(filterColumn.children.length - 1),
        Semantics(
          liveRegion: true,
          label: visible ? '기록을 불러오는 중' : '',
          child: ExcludeSemantics(
            child: Opacity(
              opacity: visible ? 1 : 0,
              child: AppTheme.recordSkeleton(context, placeholder),
            ),
          ),
        ),
      ],
    );
  }
}
