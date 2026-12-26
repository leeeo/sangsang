import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/person_history.dart';
import '../../providers/relationship_provider.dart';
import '../../providers/transaction_provider.dart';
import '../../widgets/app_shell.dart';
import '../transactions/transaction_form_screen.dart';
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

  Future<void> _addRecord(PersonHistory person) async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            TransactionFormScreen(initialCounterpartyName: person.displayName),
      ),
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
    return Scaffold(
      appBar: AppBar(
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
                  padding: const EdgeInsets.all(20),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '사람별 주고받은 내역',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 8),
                        const Text('사람을 따로 추가하지 않아도 기록에 쓴 이름으로 내역을 볼 수 있어요.'),
                        const SizedBox(height: 4),
                        Text(
                          '답례 표시는 기록을 돌아볼 때 참고만 하세요. 금액을 맞출 필요는 없어요.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 16),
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
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                    sliver: SliverList.builder(
                      itemCount: people.length,
                      itemBuilder: (_, index) {
                        final person = people[index];
                        final id = person.relationship?.id ?? person.key;
                        return Card(
                          key: ValueKey('person-$id'),
                          margin: const EdgeInsets.only(bottom: 12),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              InkWell(
                                onTap: () => _openPerson(person),
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: PersonIdentity(person),
                                          ),
                                          const Icon(
                                            Icons.chevron_right,
                                            semanticLabel: '내역 보기',
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                      PersonTotals(person),
                                    ],
                                  ),
                                ),
                              ),
                              if (person.relationship != null &&
                                  person.sameNameNumber == null)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    0,
                                    16,
                                    12,
                                  ),
                                  child: OutlinedButton.icon(
                                    key: ValueKey('person-record-$id'),
                                    onPressed: () => _addRecord(person),
                                    icon: const Icon(Icons.edit_outlined),
                                    label: const Text('이 사람과 마음 기록'),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
