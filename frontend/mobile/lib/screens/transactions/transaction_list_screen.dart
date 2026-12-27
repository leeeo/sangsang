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
import '../../widgets/ledger_columns.dart';
import '../../widgets/record_direction_chip.dart';
import '../../widgets/record_tile.dart';
import 'record_filters_sheet.dart';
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
  });

  int get _filterCount =>
      (_categoryId == null ? 0 : 1) +
      (_period == null ? 0 : 1) +
      (_order == RecordOrder.newest ? 0 : 1);

  Future<void> _openFilters() async {
    FocusScope.of(context).unfocus();
    final categories = context.read<CategoryProvider>().categories;
    final picked = await showModalBottomSheet<RecordFilters>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => RecordFiltersSheet(
        initial: (_categoryId, _order, _period),
        categories: categories,
      ),
    );
    if (mounted && picked != null) {
      setState(() {
        _categoryId = picked.$1;
        _order = picked.$2;
        _period = picked.$3;
      });
    }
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
    final groupByMonth = local && month == null && _order == RecordOrder.newest;
    bool sharesMonth(int index, DateTime date) {
      if (index < 0 || index >= visible.length) return false;
      final other = visible[index].transactionDate;
      return other.year == date.year && other.month == date.month;
    }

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
                const SizedBox(height: LeeeoSpace.xs),
              ],
              Wrap(
                spacing: LeeeoSpace.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final type in const ['all', 'expense', 'income'])
                    RecordDirectionChip(
                      key: ValueKey('filter-$type'),
                      type: type,
                      selected: _selected == type,
                      onSelected: (_) {
                        if (_selected == type) return;
                        setState(() => _selected = type);
                        if (!local) _reload();
                      },
                    ),
                  if (local)
                    TextButton.icon(
                      key: const ValueKey('record-filters'),
                      onPressed: _openFilters,
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: LeeeoSpace.md,
                        ),
                        textStyle: Theme.of(context).textTheme.labelLarge
                            ?.copyWith(fontWeight: FontWeight.w500),
                      ),
                      icon: const Icon(Icons.tune, size: LeeeoSpace.lg),
                      label: Text(
                        _filterCount == 0 ? '필터' : '필터 $_filterCount',
                      ),
                    ),
                ],
              ),
              const SizedBox(height: LeeeoSpace.xs),
              if (initialPending)
                const SizedBox.shrink()
              else if (usable && result != null)
                _summary(context, result)
              else if (usable)
                Text('기록 ${records.total}건'),
            ],
          );
    return AppFrame(
      index: 1,
      secondary: month != null,
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: AppFrame.isWide(context) && month == null
              ? AppFrame.pageInset
              : null,
          title: month == null
              ? const Text('주고받은 기록')
              : Text(
                  '${DateFormat('yyyy년 M월').format(month)} ${_selected == 'income' ? '받은' : '보낸'} 마음',
                ),
          actions: [
            if (AppFrame.isWide(context) && month == null)
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  end: AppFrame.pageInset,
                ),
                child: TextButton.icon(
                  key: const ValueKey('list-add-record'),
                  onPressed: _addRecord,
                  icon: const Icon(Icons.add),
                  label: const Text('기록 추가'),
                ),
              )
            else if (records.items.isNotEmpty)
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
                    padding: const EdgeInsets.fromLTRB(
                      20,
                      LeeeoSpace.sm,
                      20,
                      LeeeoSpace.xs,
                    ),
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
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (index == 0 &&
                                      local &&
                                      month == null &&
                                      _order == RecordOrder.newest)
                                    _monthHeading(
                                      '0000년 00월',
                                      first: true,
                                      skeleton: true,
                                    ),
                                  if (index == 0 && AppFrame.isWide(context))
                                    LedgerColumns.records.heading(),
                                  RecordTile.skeleton(
                                    key: ValueKey('record-skeleton-$index'),
                                    firstInGroup: index == 0,
                                    lastInGroup: index == 6,
                                  ),
                                ],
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
                  else ...[
                    if (!groupByMonth && AppFrame.isWide(context))
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        sliver: SliverToBoxAdapter(
                          child: LedgerColumns.records.heading(),
                        ),
                      ),
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      sliver: SliverList.builder(
                        itemCount: visible.length,
                        itemBuilder: (_, index) {
                          final record = visible[index];
                          final person = peopleByRecord[record.id];
                          final date = record.transactionDate;
                          final startsMonth =
                              groupByMonth && !sharesMonth(index - 1, date);
                          final tile = RecordTile.compact(
                            key: ValueKey(record.id),
                            record: record,
                            firstInGroup: index == 0 || startsMonth,
                            lastInGroup:
                                index == visible.length - 1 ||
                                (groupByMonth && !sharesMonth(index + 1, date)),
                            shortDate: groupByMonth,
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
                            onEdit: () =>
                                TransactionFormScreen.edit(context, record, _reload),
                            onDelete: month != null || _deletingId == record.id
                                ? null
                                : () => _delete(record),
                          );
                          if (!startsMonth) return tile;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _monthHeading(
                                DateFormat('yyyy년 M월').format(date),
                                first: index == 0,
                              ),
                              if (index == 0 && AppFrame.isWide(context))
                                LedgerColumns.records.heading(),
                              tile,
                            ],
                          );
                        },
                      ),
                    ),
                  ],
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
        bottomNavigationBar: month == null
            ? const AppNavigation(index: 1)
            : null,
      ),
    );
  }

  Widget _summary(BuildContext context, RecordResults result) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Wrap(
      key: const ValueKey('record-summary'),
      spacing: LeeeoSpace.xs,
      runSpacing: LeeeoSpace.xs,
      children: [
        Text('${result.items.length}건', style: style),
        for (final text in [
          if (_selected != 'income') '보냄 ${formatKRW(result.sent)}',
          if (_selected != 'expense') '받음 ${formatKRW(result.received)}',
        ])
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(child: Text('·', style: style)),
              const SizedBox(width: LeeeoSpace.xs),
              Flexible(child: Text(text, style: style, softWrap:
                  MediaQuery.textScalerOf(context).scale(14) >= 28)),
            ],
          ),
      ],
    );
  }

  Widget _monthHeading(
    String label, {
    required bool first,
    bool skeleton = false,
  }) {
    final theme = Theme.of(context);
    final text = Text(
      label,
      style: theme.textTheme.labelLarge?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w600,
      ),
    );
    return Padding(
      padding: EdgeInsets.only(
        top: first ? LeeeoSpace.sm : LeeeoSpace.md,
        bottom: LeeeoSpace.sm,
      ),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: skeleton
            ? AppTheme.recordSkeleton(context, SkeletonLine(sizingText: text))
            : Semantics(header: true, child: text),
      ),
    );
  }

  Widget _withPendingTotals(
    Widget filters, {
    required bool visible,
    required bool local,
  }) {
    final filterColumn = filters as Column;
    final theme = Theme.of(context);
    final placeholder = SkeletonLine(
      sizingText: Text(
        local ? '00건 · 보냄 00,000원' : '기록 00건',
        style: theme.textTheme.bodySmall,
        maxLines: 1,
        softWrap: false,
      ),
    );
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
