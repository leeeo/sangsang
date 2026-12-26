import 'package:flutter/material.dart';
import 'package:leeeo_ads/leeeo_ads.dart' show LeeeoPrivacyOptionsTile;
import 'package:leeeo_app_core/leeeo_app_core.dart';
import 'package:provider/provider.dart';

import '../../core/app_config.dart';
import '../../monetization/ads.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/text_share_dialog.dart';
import '../practice/practice_ledger_screen.dart';

/// 설정: 공통 설정/정보 화면 + 광고 개인정보 설정(UMP가 요구할 때만 보임).
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => AppFrame(
    secondary: true,
    utilityRoute: '/settings',
    maxContentWidth: 640,
    child: LeeeoSettingsScreen(
      config: context.read<LeeeoAppConfig>(),
      themeController: context.read<ThemeModeController>(),
      tabHapticsController: context.read<LeeeoTabHapticsController?>(),
      leading: [
        if (AppConfig.isLocal)
          _SettingsGroup(
            label: '내 장부',
            children: [
              ListTile(
                leading: const Icon(Icons.backup_outlined),
                title: const Text('기록 보관'),
                subtitle: const Text('백업 파일 만들기 · 복원'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pushNamed(context, '/backup'),
              ),
            ],
          ),
      ],
      trailing: [
        _SettingsGroup(
          label: '앱 도구',
          children: [
            ListTile(
              key: const ValueKey('practice-open'),
              leading: const Icon(Icons.menu_book_outlined),
              title: const Text('연습용 장부 둘러보기'),
              onTap: () => Navigator.push<void>(
                context,
                MaterialPageRoute(builder: (_) => const PracticeLedgerScreen()),
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.share_outlined),
              title: const Text('앱 링크 공유'),
              onTap: () => showTextShareDialog(
                context,
                text: sangsangPublicLink,
                publicLink: true,
              ),
            ),
            LeeeoPrivacyOptionsTile(controller: appAds),
          ],
        ),
      ],
    ),
  );
}

class _SettingsGroup extends StatelessWidget {
  final String label;
  final List<Widget> children;

  const _SettingsGroup({required this.label, required this.children});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      LeeeoSpace.lg,
      LeeeoSpace.sm,
      LeeeoSpace.lg,
      LeeeoSpace.md,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: LeeeoSpace.sm),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(children: children),
        ),
      ],
    ),
  );
}
