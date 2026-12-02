import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../core/kakao_link_share.dart';
import '../core/in_app_browser.dart';

const sangsangPublicLink = publicAppLink;

String settlementShareText({required int count, required String total}) =>
    '축의대 정산 요약\n확인 완료 $count건 · 합계 $total원';

Future<void> showTextShareDialog(
  BuildContext context, {
  required String text,
  bool publicLink = false,
  String? customTitle,
}) => showDialog<void>(
  context: context,
  builder: (_) => _TextShareDialog(text: text, publicLink: publicLink, customTitle: customTitle),
);

class _TextShareDialog extends StatefulWidget {
  const _TextShareDialog({required this.text, required this.publicLink, this.customTitle});

  final String text;
  final bool publicLink;
  final String? customTitle;

  @override
  State<_TextShareDialog> createState() => _TextShareDialogState();
}

class _TextShareDialogState extends State<_TextShareDialog> {
  var _kakaoAvailable = false;
  var _working = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    if (widget.publicLink) {
      unawaited(
        prepareKakaoLink().then((ready) {
          if (mounted && ready) setState(() => _kakaoAvailable = true);
        }),
      );
    }
  }

  Future<void> _share() async {
    setState(() {
      _working = true;
      _message = null;
    });
    try {
      if (kIsWeb) {
        final available = await tryWebTextShare(widget.text);
        if (mounted && !available) {
          setState(() => _message = '이 브라우저에서는 공유 창을 열 수 없어요. 대신 복사해 붙여넣으세요.');
        }
        return;
      }
      final box = context.findRenderObject();
      final position = box is RenderBox && box.hasSize && !box.size.isEmpty
          ? box.localToGlobal(Offset.zero) & box.size
          : null;
      final result = await Share.share(
        widget.text,
        sharePositionOrigin: position,
      );
      if (mounted && result.status == ShareResultStatus.unavailable) {
        setState(() => _message = '공유 창을 열 수 없으면 아래에서 복사해 붙여넣으세요.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _message = '이 브라우저에서는 공유 창을 열 수 없어요. 대신 복사해 붙여넣으세요.');
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _copy() async {
    try {
      await Clipboard.setData(ClipboardData(text: widget.text));
      if (mounted) setState(() => _message = '복사했어요.');
    } catch (_) {
      if (mounted) setState(() => _message = '복사할 수 없어요. 위 내용을 직접 선택해 복사하세요.');
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.customTitle ?? (widget.publicLink ? '앱 링크 공유' : '정산 요약 공유')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!widget.publicLink && widget.customTitle == null) ...[
          const Text('건수와 전체 합계만 보냅니다. 받는 사람을 확인하세요.'),
          const SizedBox(height: 12),
        ],
        SelectableText(widget.text),
        if (_message != null) ...[
          const SizedBox(height: 12),
          Semantics(liveRegion: true, child: Text(_message!)),
        ],
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('닫기'),
      ),
      TextButton(onPressed: _working ? null : _copy, child: const Text('복사')),
      if (_kakaoAvailable)
        OutlinedButton(
          onPressed: _working
              ? null
              : () {
                  if (!openKakaoLink()) unawaited(_share());
                },
          child: const Text('카카오톡'),
        ),
      FilledButton(
        onPressed: _working ? null : _share,
        child: const Text('시스템으로 공유'),
      ),
    ],
  );
}
