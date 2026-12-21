import 'package:flutter/material.dart';
import 'package:leeeo_ads/leeeo_ads.dart' show LeeeoPrivacyOptionsTile;
import 'package:leeeo_app_core/leeeo_app_core.dart';
import 'package:provider/provider.dart';

import '../../monetization/ads.dart';
import '../../widgets/text_share_dialog.dart';
import '../practice/practice_ledger_screen.dart';

/// 설정: 공통 설정/정보 화면 + 광고 개인정보 설정(UMP가 요구할 때만 보임).
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => LeeeoSettingsScreen(
    config: context.read<LeeeoAppConfig>(),
    themeController: context.read<ThemeModeController>(),
    tabHapticsController: context.read<LeeeoTabHapticsController?>(),
    trailing: [
      ListTile(
        key: const ValueKey('practice-open'),
        leading: const Icon(Icons.menu_book_outlined),
        title: const Text('연습용 장부 둘러보기'),
        onTap: () => Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => const PracticeLedgerScreen()),
        ),
      ),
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
  );
}
