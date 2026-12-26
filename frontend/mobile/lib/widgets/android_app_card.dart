import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:leeeo_app_core/leeeo_app_core.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

const _dismissedKey = 'android_app_card_dismissed_v1';
final _hidden = ValueNotifier<bool>(false);
final _playUrl = Uri.https('play.google.com', '/store/apps/details', {
  'id': 'com.sangbusangjo.mobile',
});

class AndroidAppCard extends StatefulWidget {
  const AndroidAppCard({super.key});

  @override
  State<AndroidAppCard> createState() => _AndroidAppCardState();
}

class _AndroidAppCardState extends State<AndroidAppCard> {
  SharedPreferences? _preferences;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) _load();
  }

  Future<void> _load() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      if (preferences.getBool(_dismissedKey) == true) _hidden.value = true;
      if (mounted) setState(() => _preferences = preferences);
    } catch (_) {
      // 저장소를 사용할 수 없어도 기록장 이용에는 영향이 없다.
    }
  }

  Future<void> _dismiss() async {
    _hidden.value = true;
    try {
      if (await _preferences!.setBool(_dismissedKey, true)) return;
    } catch (_) {}
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('이 브라우저에 닫기 설정을 저장하지 못했어요.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb || _preferences == null) return const SizedBox.shrink();
    return ValueListenableBuilder(
      valueListenable: _hidden,
      builder: (context, hidden, _) => hidden
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(
                top: LeeeoSpace.sm,
                bottom: LeeeoSpace.md,
              ),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Android 앱으로도 쓸 수 있어요',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                            TextButton(
                              onPressed: () => launchUrl(_playUrl),
                              child: const Text('Google Play에서 보기'),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Android 앱 안내 닫기',
                        onPressed: _dismiss,
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}
