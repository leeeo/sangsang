import 'package:flutter/material.dart';
import 'package:leeeo_app_core/leeeo_app_core.dart';
import 'package:provider/provider.dart';
import '../../models/person_history.dart';
import '../../providers/relationship_provider.dart';
import '../../providers/transaction_provider.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/ledger_columns.dart';
import 'person_detail_screen.dart';
import 'person_history_widgets.dart';
import 'relationship_form_screen.dart';

class RelationshipListScreen extends StatefulWidget {
  const RelationshipListScreen({super.key});

  @override
  State<RelationshipListScreen> createState() => _RelationshipListScreenState();
}

class _RelationshipListScreenState extends State<RelationshipListScreen> {
  final _searchCtrl = TextEditingController();
  var _order = PersonOrder.recent;
  var _started = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reload();
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    if (!_started) setState(() => _started = true);
    final people = context.read<RelationshipProvider>();
    final records = context.read<TransactionProvider>();
    await Future.wait([
      people.fetchRelationships(),
      records.fetchTransactions(limit: -1),
    ]);
  }

  Future<void> _addPerson() async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const RelationshipFormScreen()),
    );
    if (result == true && mounted) await _reload();
  }

  void _openPerson(PersonHistory person) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => PersonDetailScreen(person: person, onRefresh: _reload),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final relationships = context.watch<RelationshipProvider>();
    final records = context.watch<TransactionProvider>();
    final loading = !_started || relationships.isLoading || records.isLoading;
    final error = relationships.error != null || records.error != null;
    final allPeople = loading || error
        ? <PersonHistory>[]
        : PersonHistory.group(relationships.items, records.items);
    final query = normalizePersonName(_searchCtrl.text).toLowerCase();
    final people =
        allPeople
            .where((person) => person.name.toLowerCase().contains(query))
            .toList()
          ..sort((a, b) => PersonHistory.compare(a, b, _order));
    return AppFrame(
      index: 2,
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: AppFrame.isWide(context) ? AppFrame.pageInset : null,
          title: const Text('주고받은 사람'),
          actions: [
            PopupMenuButton<PersonOrder>(
              tooltip: '사람 목록 정렬',
              initialValue: _order,
              onSelected: (order) => setState(() => _order = order),
              itemBuilder: (_) => [
                CheckedPopupMenuItem(
                  value: PersonOrder.recent,
                  checked: _order == PersonOrder.recent,
                  child: const Text('최근 기록순'),
                ),
                CheckedPopupMenuItem(
                  value: PersonOrder.difference,
                  checked: _order == PersonOrder.difference,
                  child: const Text('금액 차이가 큰 순'),
                ),
              ],
            ),
            if (AppFrame.isWide(context))
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  end: AppFrame.pageInset,
                ),
                child: TextButton.icon(
                  key: const ValueKey('people-add'),
                  icon: const Icon(Icons.person_add_outlined),
                  label: const Text('사람 추가'),
                  onPressed: _addPerson,
                ),
              )
            else
              IconButton(
                key: const ValueKey('people-add'),
                tooltip: '사람 추가',
                icon: const Icon(Icons.person_add_outlined),
                onPressed: _addPerson,
              ),
          ],
        ),
        bottomNavigationBar: const AppNavigation(index: 2),
        body: SafeArea(
          child: PageBody(
            child: RefreshIndicator(
              onRefresh: _reload,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      20,
                      LeeeoSpace.sm,
                      20,
                      LeeeoSpace.md,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            key: const ValueKey('people-search'),
                            controller: _searchCtrl,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              labelText: '이름으로 찾기',
                              prefixIcon: const Icon(Icons.search),
                              suffixIcon: _searchCtrl.text.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: '검색 지우기',
                                      onPressed: () =>
                                          setState(_searchCtrl.clear),
                                      icon: const Icon(Icons.close),
                                    ),
                            ),
                          ),
                          const SizedBox(height: LeeeoSpace.sm),
                          Text(
                            '기록에 쓴 이름별로 내역을 모아 봐요.',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (loading)
                    const SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: CircularProgressIndicator(
                          semanticsLabel: '사람별 내역을 불러오는 중',
                        ),
                      ),
                    )
                  else if (error)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: AppErrorState(
                        message: '사람 목록을 불러오지 못했어요. 다시 시도해 주세요.',
                        onRetry: _reload,
                      ),
                    )
                  else if (allPeople.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: AppEmptyState(
                        icon: Icons.people_outline,
                        title: '아직 주고받은 사람이 없어요',
                        message: '이름과 함께 마음을 기록하거나 사람을 추가해 보세요.',
                        actionLabel: '첫 사람 추가하기',
                        onAction: _addPerson,
                      ),
                    )
                  else if (people.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: AppEmptyState(
                        icon: Icons.search_off,
                        title: '찾는 이름이 없어요',
                        message: '이름을 다시 확인하거나 새 사람을 추가해 주세요.',
                        actionLabel: '검색 지우기',
                        onAction: () => setState(_searchCtrl.clear),
                      ),
                    )
                  else ...[
                    if (AppFrame.isWide(context))
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        sliver: SliverToBoxAdapter(
                          child: LedgerColumns.people.heading(),
                        ),
                      ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                      sliver: SliverList.builder(
                        itemCount: people.length,
                        itemBuilder: (_, index) {
                          final person = people[index];
                          final id = person.relationship?.id ?? person.key;
                          return CompactPersonRow(
                            key: ValueKey('person-$id'),
                            person: person,
                            firstInGroup: index == 0,
                            lastInGroup: index == people.length - 1,
                            onOpen: () => _openPerson(person),
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
