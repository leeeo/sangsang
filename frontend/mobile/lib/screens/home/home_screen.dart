import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:leeeo_ads/leeeo_ads.dart';
import 'package:leeeo_app_core/leeeo_app_core.dart';
import 'package:provider/provider.dart';
import '../../core/app_config.dart';
import '../../data/event_reminders.dart';
import '../../data/reminder_platform.dart';
import '../../monetization/ads.dart';
import '../../providers/analytics_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/transaction_provider.dart';
import '../../widgets/android_app_card.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/record_tile.dart';
import '../../widgets/word_wrap_text.dart';
import '../../widgets/month_total.dart';
import '../../widgets/in_app_browser_notice.dart';
import '../reminders/reminder_screen.dart';
import '../transactions/transaction_form_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _markSize = 24.0;
  static const _markGap = 8.0;

  String? _monthLoadError;
  String? _recentLoadError;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
    if (kIsWeb && AppConfig.isLocal) unawaited(_announceReminders());
  }

  /// The web cannot fire a reminder while closed, so due ones are announced
  /// when the app opens. Failing must never get in the way of the ledger.
  Future<void> _announceReminders() async {
    try {
      await announceDueReminders(
        await EventReminderStore.open(),
        ReminderPlatform.current(),
      );
    } catch (_) {}
  }

  Future<void> _refresh() async {
    if (mounted) await Future.wait([_loadMonth(), _loadRecent()]);
  }

  Future<void> _loadMonth() async {
    final now = DateTime.now();
    setState(() => _monthLoadError = null);
    try {
      await context.read<AnalyticsProvider>().fetchSummary(
        year: now.year,
        month: now.month,
      );
    } catch (_) {
      if (mounted) setState(() => _monthLoadError = '이 달의 기록을 불러오지 못했어요.');
    }
  }

  Future<void> _loadRecent() async {
    setState(() => _recentLoadError = null);
    try {
      await Future.wait([
        context.read<TransactionProvider>().fetchTransactions(limit: 5),
        context.read<CategoryProvider>().fetchCategories(),
      ]);
    } catch (_) {
      if (mounted) setState(() => _recentLoadError = '최근 기록과 분류를 불러오지 못했어요.');
    }
  }

  Future<void> _addRecord() async {
    await Navigator.pushNamed(context, '/transactions/new');
    if (mounted) await _refresh();
  }

  Future<void> _openBackup() async {
    await Navigator.pushNamed(context, '/backup');
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final analytics = context.watch<AnalyticsProvider>();
    final records = context.watch<TransactionProvider>();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final monthError = analytics.isLoading
        ? null
        : _monthLoadError ?? analytics.summaryError;
    final recentError = records.isLoading
        ? null
        : _recentLoadError ?? records.error;
    final bothFailed = monthError != null && recentError != null;
    final greeting = '${user?.displayName ?? '나'}님의';
    final greetingStyle = theme.textTheme.headlineSmall?.copyWith(
      fontWeight: FontWeight.w700,
    );
    final headingStyle = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w700,
    );
    final scale = MediaQuery.textScalerOf(context);
    // Preserve the app name before spending toolbar space on a settings label.
    final roomForSettingsLabel =
        MediaQuery.sizeOf(context).width >= 260 + scale.scale(72);
    return AppFrame(
      index: 0,
      child: Scaffold(
        appBar: AppBar(
          title: AppFrame.isWide(context)
              ? null
              : Row(
                  children: [
                    Image.asset(
                      'assets/brand/home-mark.png',
                      width: _markSize,
                      height: _markSize,
                      excludeFromSemantics: true,
                    ),
                    const SizedBox(width: _markGap),
                    const Flexible(
                      child: Text('상부상조', overflow: TextOverflow.ellipsis),
                    ),
                  ],
                ),
          actions: [
            if (AppConfig.isLocal)
              IconButton(
                tooltip: '경조사 알림',
                icon: const Icon(Icons.notifications_none_outlined),
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(builder: (_) => const ReminderScreen()),
                ),
              ),
            if (AppConfig.isLocal && !AppFrame.isWide(context))
              IconButton(
                tooltip: '기록 백업',
                icon: const Icon(Icons.backup_outlined),
                onPressed: _openBackup,
              ),
            if (!AppConfig.isLocal)
              IconButton(
                tooltip: '로그아웃',
                icon: const Icon(Icons.logout_outlined),
                onPressed: () async {
                  await context.read<AuthProvider>().logout();
                  if (context.mounted) {
                    Navigator.pushNamedAndRemoveUntil(
                      context,
                      '/login',
                      (_) => false,
                    );
                  }
                },
              ),
            if (!AppFrame.isWide(context) && kIsWeb && roomForSettingsLabel)
              TextButton.icon(
                key: const ValueKey('home-settings'),
                icon: const Icon(Icons.settings_outlined),
                label: const Text('설정'),
                onPressed: () => Navigator.pushNamed(context, '/settings'),
              )
            else if (!AppFrame.isWide(context))
              IconButton(
                key: const ValueKey('home-settings'),
                tooltip: '설정',
                icon: const Icon(Icons.settings_outlined),
                onPressed: () => Navigator.pushNamed(context, '/settings'),
              ),
          ],
        ),
        body: PageBody(
          child: RefreshIndicator(
            onRefresh: _refresh,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, LeeeoSpace.md, 20, 0),
                  sliver: SliverList.list(
                    children: [
                      if (kIsWeb) const InAppBrowserNotice(),
                      WordWrapText(
                        '마음 기록',
                        header: true,
                        leadingPhrase: greeting,
                        style: greetingStyle,
                        spacing: LeeeoSpace.sm,
                      ),
                      const SizedBox(height: LeeeoSpace.md),
                      FilledButton.icon(
                        key: const ValueKey('home-add-record'),
                        onPressed: _addRecord,
                        icon: const Icon(Icons.add),
                        label: const Text('경조사비 기록'),
                      ),
                      const SizedBox(height: LeeeoSpace.md),
                      if (bothFailed)
                        AppErrorState(
                          key: const ValueKey('home-combined-error'),
                          message: '이번 달과 최근 기록을 불러오지 못했어요.',
                          onRetry: _refresh,
                        ),
                      Row(
                        key: const ValueKey('home-month-heading'),
                        children: [
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: Text(
                                DateFormat('yyyy년 M월').format(DateTime.now()),
                                style: headingStyle,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pushReplacementNamed(
                              context,
                              '/analytics',
                            ),
                            child: const Text('월별 보기'),
                          ),
                        ],
                      ),
                      const SizedBox(height: LeeeoSpace.xs),
                      if (!bothFailed && analytics.isLoading)
                        MonthTotals(
                          summary: null,
                          onReturn: _refresh,
                          compact: true,
                        )
                      else if (!bothFailed && monthError != null)
                        AppErrorState(
                          key: const ValueKey('home-month-error'),
                          message: monthError,
                          onRetry: _loadMonth,
                        )
                      else if (!bothFailed && analytics.summary != null)
                        MonthTotals(
                          summary: analytics.summary!,
                          onReturn: _refresh,
                          compact: true,
                        ),
                      if (!bothFailed) const SizedBox(height: LeeeoSpace.md),
                      Row(
                        key: const ValueKey('home-recent-heading'),
                        children: [
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: WordWrapText('최근 주고받은 마음', style: headingStyle),
                            ),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pushReplacementNamed(
                              context,
                              '/transactions',
                            ),
                            child: const Text('전체 보기'),
                          ),
                        ],
                      ),
                      const SizedBox(height: LeeeoSpace.xs),
                      if (!bothFailed && records.isLoading)
                        const Center(child: CircularProgressIndicator())
                      else if (!bothFailed && recentError != null)
                        AppErrorState(
                          key: const ValueKey('home-recent-error'),
                          message: recentError,
                          onRetry: _loadRecent,
                        )
                      else if (!bothFailed && records.items.isEmpty)
                        const Card(
                          child: AppEmptyState(
                            icon: Icons.volunteer_activism_outlined,
                            title: '첫 마음을 남겨보세요',
                            message:
                                '주고받은 사람과 경조사를 기록하면\n'
                                '다음에 챙길 때 꺼내볼 수 있어요.',
                          ),
                        ),
                    ],
                  ),
                ),
                if (recentError == null &&
                    !records.isLoading &&
                    records.items.isNotEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    sliver: SliverList.builder(
                      itemCount: records.items.length,
                      itemBuilder: (_, index) {
                        final record = records.items[index];
                        return RecordTile.compact(
                          key: ValueKey('home-record-${record.id}'),
                          record: record,
                          onEdit: () => TransactionFormScreen.edit(
                            context, record, _refresh,
                          ),
                          firstInGroup: index == 0,
                          lastInGroup: index == records.items.length - 1,
                        );
                      },
                    ),
                  ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, LeeeoSpace.xxl),
                  sliver: SliverList.list(
                    children: [
                      if (AppConfig.isLocal) ...[
                        const SizedBox(height: LeeeoSpace.xl),
                        Card(
                          child: ListTile(
                            key: const ValueKey('home-reception'),
                            leading: const Icon(Icons.edit_note),
                            title: const Text('축의대 모드'),
                            subtitle: const Text('예식 당일 · 봉투 번호와 식권 장부'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () async {
                              await Navigator.pushNamed(context, '/reception');
                              if (mounted) await _refresh();
                            },
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            key: const ValueKey('home-backup-reminder'),
                            style: TextButton.styleFrom(
                              foregroundColor: scheme.onSurfaceVariant,
                            ),
                            onPressed: _openBackup,
                            child: const Text('이 기기에만 저장 · 백업 및 복원'),
                          ),
                        ),
                      ],
                      if (kIsWeb && AppConfig.isLocal) ...[
                        const SizedBox(height: 16),
                        Card(
                          child: ListTile(
                            leading: const Icon(Icons.mail_outline),
                            title: const Text('모바일 청첩장'),
                            subtitle: const Text('예식 링크 만들기 · 로컬 하객 명단과 감사 인사'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () =>
                                Navigator.pushNamed(context, '/invitation'),
                          ),
                        ),
                        const AndroidAppCard(),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: records.items.isEmpty
            ? const AppNavigation(index: 0)
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LeeeoBannerAd(controller: appAds),
                  const AppNavigation(index: 0),
                ],
              ),
      ),
    );
  }
}
