import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/in_app_browser.dart';

class InAppBrowserNotice extends StatelessWidget {
  const InAppBrowserNotice({super.key, this.userAgent});

  final String? userAgent;

  @override
  Widget build(BuildContext context) {
    final ua = userAgent ?? browserUserAgent;
    final app = InAppBrowser.detect(ua);
    if (app == null) return const SizedBox.shrink();
    final android = ua.toLowerCase().contains('android');
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${app.label} 안에서 열렸어요. 기존 기록은 평소 쓰던 브라우저에 있어요.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            Text(
              '처음이라면 여기서도 시작할 수 있어요.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () {
                    if (android) {
                      try {
                        openAndroidBrowser();
                      } catch (_) {
                        _showCopy(context);
                      }
                    } else {
                      _showCopy(context);
                    }
                  },
                  child: const Text('다른 브라우저로 열기'),
                ),
                if (android)
                  TextButton(
                    onPressed: () => _showCopy(context),
                    child: const Text('링크 복사'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showCopy(BuildContext context) async {
    var copied = false;
    try {
      await Clipboard.setData(const ClipboardData(text: publicAppLink));
      copied = true;
    } catch (_) {
      // The address remains selectable even when the browser blocks clipboard.
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(copied ? '링크를 복사했어요' : '아래 링크를 복사해 주세요'),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('평소 쓰던 브라우저를 열고 주소창에 붙여넣으세요.'),
            SizedBox(height: 12),
            SelectableText(publicAppLink),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('닫기'),
          ),
        ],
      ),
    );
  }
}
