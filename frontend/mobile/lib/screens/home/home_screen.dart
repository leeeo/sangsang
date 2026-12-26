import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:leeeo_ads/leeeo_ads.dart';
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
import '../../widgets/month_total.dart';
import '../../widgets/in_app_browser_notice.dart';
import '../reminders/reminder_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _markSize = 24.0;
  static const _markGap = 8.0;

  String? _loadError;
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
    if (!mounted) return;
    final now = DateTime.now();
    setState(() => _loadError = null);
    try {
      await Future.wait([
        context.read<AnalyticsProvider>().fetchSummary(
          year: now.year,
          month: now.month,
        ),
        context.read<TransactionProvider>().fetchTransactions(limit: 5),
        context.read<CategoryProvider>().fetchCategories(),
      ]);
    } catch (_) {
      if (mounted) setState(() => _loadError = '분류 정보를 불러오지 못했어요. 다시 시도해 주세요.');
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
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Row(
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
          if (AppConfig.isLocal)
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
          if (kIsWeb)
            TextButton.icon(
              key: const ValueKey('home-settings'),
              icon: const Icon(Icons.settings_outlined),
              label: const Text('설정'),
              onPressed: () => Navigator.pushNamed(context, '/settings'),
            )
          else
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
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            children: [
              if (kIsWeb) const InAppBrowserNotice(),
              Text(
                '${user?.displayName ?? '나'}님의 마음 기록',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '챙겨준 마음도, 전한 마음도 잊지 않도록.',
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 16),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const ValueKey('home-add-record'),
                onPressed: _addRecord,
                icon: const Icon(Icons.add),
                label: const Text('경조사비 기록'),
              ),
              if (AppConfig.isLocal)
                TextButton(
                  onPressed: _openBackup,
                  child: const Text(
                    '이 기기에만 저장 · JSON으로 백업하고 복원',
                    textAlign: TextAlign.center,
                  ),
                ),
              const SizedBox(height: 24),
              if (AppConfig.isLocal)
                Card(
                  child: ListTile(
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
              Row(
                children: [
                  Expanded(
                    child: Text(
                      DateFormat('yyyy년 M월').format(DateTime.now()),
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () =>
                        Navigator.pushReplacementNamed(context, '/analytics'),
                    child: const Text('월별 보기'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (analytics.isLoading)
                MonthTotals(summary: null, onReturn: _refresh)
              else if (analytics.summaryError != null)
                AppErrorState(
                  message: analytics.summaryError!,
                  onRetry: _refresh,
                )
              else if (analytics.summary != null)
                MonthTotals(summary: analytics.summary!, onReturn: _refresh),
              const SizedBox(height: 24),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '최근 주고받은 마음',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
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
              const SizedBox(height: 12),
              if (_loadError != null)
                AppErrorState(message: _loadError!, onRetry: _refresh)
              else if (records.isLoading)
                const Center(child: CircularProgressIndicator())
              else if (records.error != null)
                AppErrorState(message: records.error!, onRetry: _refresh)
              else if (records.items.isEmpty)
                const Card(
                  child: AppEmptyState(
                    icon: Icons.volunteer_activism_outlined,
                    title: '첫 마음을 남겨보세요',
                    message:
                        '주고받은 사람과 경조사를 기록하면\n'
                        '다음에 챙길 때 꺼내볼 수 있어요.',
                  ),
                )
              else
                ...records.items.map((record) => RecordTile(record: record)),
              if (kIsWeb && AppConfig.isLocal) ...[
                const SizedBox(height: 16),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.mail_outline),
                    title: const Text('모바일 청첩장'),
                    subtitle: const Text('예식 링크 만들기 · 로컬 하객 명단과 감사 인사'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.pushNamed(context, '/invitation'),
                  ),
                ),
                const SizedBox(height: 8),
                const AndroidAppCard(),
              ],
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
    );
  }
}
