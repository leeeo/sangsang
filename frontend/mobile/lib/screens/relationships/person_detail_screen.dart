import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:leeeo_app_core/leeeo_app_core.dart';
import 'package:provider/provider.dart';
import '../../models/person_history.dart';
import '../../providers/category_provider.dart';
import '../../providers/relationship_provider.dart';
import '../../providers/transaction_provider.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/record_tile.dart';
import '../transactions/transaction_form_screen.dart';
import 'person_history_widgets.dart';
import 'relationship_form_screen.dart';
import 'thanks_card_screen.dart';

class PersonDetailScreen extends StatefulWidget {
  final PersonHistory person;
  final Future<void> Function() onRefresh;

  const PersonDetailScreen({
    super.key,
    required this.person,
    required this.onRefresh,
  });

  @override
  State<PersonDetailScreen> createState() => _PersonDetailScreenState();
}

class _PersonDetailScreenState extends State<PersonDetailScreen> {
  late var _person = widget.person;
  var _refreshing = false;
  var _error = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        await context.read<CategoryProvider>().fetchCategories();
      } catch (_) {
        // The record tiles use the existing unspecified-category label.
      }
    });
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    final people = context.read<RelationshipProvider>();
    final records = context.read<TransactionProvider>();
    setState(() => _refreshing = true);
    await widget.onRefresh();
    if (!mounted) return;
    if (people.error != null || records.error != null) {
      setState(() {
        _refreshing = false;
        _error = true;
      });
      return;
    }
    final groups = PersonHistory.group(people.items, records.items);
    final sameKey = groups.where((candidate) => candidate.key == _person.key);
    final sameName = groups.where(
      (candidate) => candidate.name == _person.name,
    );
    final current =
        sameKey.firstOrNull ??
        (_person.relationship == null && sameName.length == 1
            ? sameName.single
            : null);
    if (current == null) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _person = current;
      _refreshing = false;
      _error = false;
    });
  }

  Future<void> _openForm(Widget form) async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => form),
    );
    if (result == true && mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final canSave = _person.relationship == null && !_person.ambiguous;
    return AppFrame(
      index: 2,
      secondary: true,
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: AppFrame.isWide(context) ? AppFrame.pageInset : null,
          title: const Text('주고받은 내역'),
        ),
        body: SafeArea(
          child: PageBody(
            maxWidth: AppFrame.isWide(context) ? AppFrame.contentWidth : 720,
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      AppFrame.pageInset,
                      LeeeoSpace.sm,
                      AppFrame.pageInset,
                      0,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: Card(
                        margin: EdgeInsets.zero,
                        child: Padding(
                          padding: const EdgeInsets.all(LeeeoSpace.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              PersonIdentity(_person),
                              const SizedBox(height: LeeeoSpace.sm),
                              PersonTotals(_person, compact: true),
                              if (_person.sameNameNumber != null) ...[
                                const SizedBox(height: LeeeoSpace.xs),
                                const Text('이 이름으로 새로 남긴 기록은 별도로 모여요.'),
                              ],
                              const SizedBox(height: LeeeoSpace.sm),
                              FilledButton.icon(
                                key: const ValueKey('person-detail-record'),
                                style: FilledButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: LeeeoSpace.xs,
                                  ),
                                ),
                                onPressed: _refreshing || _error
                                    ? null
                                    : () => _openForm(
                                        TransactionFormScreen(
                                          initialCounterpartyName:
                                              _person.displayName,
                                        ),
                                      ),
                                icon: const Icon(Icons.edit_outlined),
                                label: const Text('이 사람과 마음 기록'),
                              ),
                              Wrap(
                                spacing: LeeeoSpace.sm,
                                children: [
                                  TextButton.icon(
                                    key: const ValueKey('person-detail-thanks'),
                                    onPressed: () => Navigator.push<void>(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => ThanksCardScreen(
                                          recipientName: _person.displayName,
                                        ),
                                      ),
                                    ),
                                    icon: const Icon(Icons.mail_outline),
                                    label: const Text('감사 카드 보내기'),
                                  ),
                                  if (canSave)
                                    TextButton.icon(
                                      key: const ValueKey('person-detail-save'),
                                      onPressed:
                                          _refreshing ||
                                              _error ||
                                              _person.name.length > 100
                                          ? null
                                          : () => _openForm(
                                              RelationshipFormScreen(
                                                initialName: _person.name,
                                              ),
                                            ),
                                      icon: const Icon(
                                        Icons.person_add_outlined,
                                      ),
                                      label: const Text('사람으로 저장'),
                                    ),
                                ],
                              ),
                              if (canSave && _person.name.length > 100)
                                const Text('이름이 100자를 넘어 사람으로 저장할 수 없어요.'),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_refreshing)
                    const SliverToBoxAdapter(
                      child: LinearProgressIndicator(
                        semanticsLabel: '주고받은 내역을 갱신하는 중',
                      ),
                    ),
                  if (_error)
                    SliverToBoxAdapter(
                      child: AppErrorState(
                        message: '최신 내역을 불러오지 못했어요.',
                        onRetry: _refresh,
                      ),
                    ),
                  if (_person.records.isEmpty)
                    const SliverFillRemaining(
                      hasScrollBody: false,
                      child: AppEmptyState(
                        icon: Icons.history_outlined,
                        title: '아직 주고받은 내역이 없어요',
                        message: '마음을 기록하면 날짜순으로 여기에 보여요.',
                      ),
                    )
                  else ...[
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(
                        20,
                        LeeeoSpace.md,
                        20,
                        LeeeoSpace.sm,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: Wrap(
                          spacing: LeeeoSpace.sm,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                '기록 ${_person.records.length}건',
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                            Text(
                              '최근 기록 ${DateFormat('yyyy.MM.dd').format(_person.lastExchange!)}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                      sliver: SliverList.builder(
                        itemCount: _person.records.length,
                        itemBuilder: (_, index) {
                          final record = _person.records[index];
                          return RecordTile.compact(
                            key: ValueKey('person-history-${record.id}'),
                            record: record,
                            onEdit: () =>
                                TransactionFormScreen.edit(context, record, _refresh),
                            personTimeline: true,
                            firstInGroup: index == 0,
                            lastInGroup: index == _person.records.length - 1,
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
