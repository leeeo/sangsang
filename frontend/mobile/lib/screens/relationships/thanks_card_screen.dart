import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/in_app_browser.dart';
import '../../data/thanks_card.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/text_share_dialog.dart';

/// 사람 상세에서 여는 감사 카드 보내기. 카드 내용은 링크의 `#` 뒤에만 담기고 어디에도 저장되지 않는다.
class ThanksCardScreen extends StatefulWidget {
  final String recipientName;

  const ThanksCardScreen({super.key, required this.recipientName});

  @override
  State<ThanksCardScreen> createState() => _ThanksCardScreenState();
}

class _ThanksCardScreenState extends State<ThanksCardScreen> {
  late final _to = TextEditingController(
    text: widget.recipientName.runes.length > ThanksCard.maxName ? '' : widget.recipientName,
  );
  late final _from = TextEditingController(text: _profileName());
  late final _message = TextEditingController(text: ThanksEvent.wedding.defaultMessage);
  var _event = ThanksEvent.wedding;
  var _theme = 0;

  String _profileName() {
    final name = context.read<AuthProvider>().user?.displayName ?? '';
    return name.runes.length > ThanksCard.maxName ? '' : name;
  }

  @override
  void dispose() {
    _to.dispose();
    _from.dispose();
    _message.dispose();
    super.dispose();
  }

  ThanksCard get _card => ThanksCard(
    event: _event,
    theme: _theme,
    to: _to.text,
    from: _from.text,
    message: _message.text,
  );

  void _pick(ThanksEvent event) {
    // 고쳐 쓰지 않은 기본 문구만 새 행사의 문구로 바꾼다.
    final untouched = _message.text.trim().isEmpty || _message.text == _event.defaultMessage;
    setState(() {
      _event = event;
      if (untouched) _message.text = event.defaultMessage;
    });
  }

  String get _origin => kIsWeb ? Uri.base.origin : publicAppLink.replaceAll(RegExp(r'/$'), '');

  String? get _link => thanksCardLink(_origin, _card);

  Future<void> _share() async {
    final link = _link;
    if (link == null) return;
    final name = _card.to.trim();
    // 조문 감사는 어르신·조문 맥락에 맞게 합쇼체로 쓴다.
    final intro = _event.solemn
        ? '${name.isEmpty ? '' : '$name님께 '}감사의 인사를 전합니다.'
        : '${name.isEmpty ? '' : '$name님께 '}감사 카드를 보내요.';
    await showTextShareDialog(
      context,
      text: '$intro\n$link',
      customTitle: '감사 카드 보내기',
    );
  }

  Future<void> _openReal() async {
    final link = _link;
    if (link == null) return;
    await launchUrl(Uri.parse(link), webOnlyWindowName: '_blank');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final card = _card;
    final problem = card.problem;
    final length = _message.text.runes.length;
    return Scaffold(
      appBar: AppBar(title: const Text('감사 카드 보내기')),
      body: SafeArea(
        child: PageBody(
          maxWidth: 720,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              Text(
                '고마운 마음을 짧은 카드로 전해요. 금액·메모·연락처는 카드와 링크에 들어가지 않아요.',
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 20),
              Semantics(header: true, child: Text('행사', style: theme.textTheme.titleMedium)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final event in ThanksEvent.values)
                    ChoiceChip(
                      key: ValueKey('thanks-event-${event.code}'),
                      label: Text(event.label),
                      selected: _event == event,
                      onSelected: (_) => _pick(event),
                    ),
                ],
              ),
              if (!_event.solemn) ...[
                const SizedBox(height: 16),
                Semantics(header: true, child: Text('편지지', style: theme.textTheme.titleMedium)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < thanksThemeNames.length; i++)
                      ChoiceChip(
                        key: ValueKey('thanks-theme-$i'),
                        avatar: CircleAvatar(backgroundColor: ThanksPalette.of(i, dark: false).accent),
                        label: Text(thanksThemeNames[i]),
                        selected: _theme == i,
                        onSelected: (_) => setState(() => _theme = i),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 20),
              TextField(
                key: const ValueKey('thanks-to'),
                controller: _to,
                maxLength: ThanksCard.maxName,
                textInputAction: TextInputAction.next,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: '받는 분 (비워도 돼요)',
                  suffixIcon: _to.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '받는 분 지우기',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(_to.clear),
                        ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('thanks-from'),
                controller: _from,
                maxLength: ThanksCard.maxName,
                textInputAction: TextInputAction.next,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: '보내는 분 (비워도 돼요)',
                  suffixIcon: _from.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '보내는 분 지우기',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(_from.clear),
                        ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('thanks-message'),
                controller: _message,
                minLines: 3,
                maxLines: 6,
                maxLength: ThanksCard.maxMessage,
                maxLengthEnforcement: MaxLengthEnforcement.enforced,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: '인사말',
                  alignLabelWithHint: true,
                  counterText: '$length/${ThanksCard.maxMessage}',
                  errorText: problem,
                  errorMaxLines: 2,
                ),
              ),
              const SizedBox(height: 20),
              Semantics(header: true, child: Text('미리보기', style: theme.textTheme.titleMedium)),
              const SizedBox(height: 8),
              ThanksCardPreview(key: const ValueKey('thanks-preview'), card: card),
              const SizedBox(height: 8),
              Text(
                _event.solemn
                    ? '받는 분은 로그인 없이 조용한 흰 종이 카드를 보게 돼요.'
                    : '받는 분은 로그인 없이 봉투를 열어 카드를 보게 돼요.',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                key: const ValueKey('thanks-share'),
                onPressed: problem == null ? _share : null,
                icon: const Icon(Icons.ios_share),
                label: const Text('링크 공유하기'),
              ),
              if (kIsWeb) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const ValueKey('thanks-open'),
                  onPressed: problem == null ? _openReal : null,
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('받는 분 화면으로 열어 보기'),
                ),
              ],
              const SizedBox(height: 12),
              Text(
                '카드 내용은 링크에만 담기고, 상부상조 서버에는 저장되지 않아요.',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 받는 쪽 화면(web/thanks/thanks.css)의 편지지 색과 같은 값.
class ThanksPalette {
  final Color paper;
  final Color line;
  final Color accent;
  final Color ink;

  const ThanksPalette(this.paper, this.line, this.accent, this.ink);

  static const _light = [
    ThanksPalette(Color(0xFFFFFDF4), Color(0xFFD9D2BD), Color(0xFF3F7F5F), Color(0xFF243C34)),
    ThanksPalette(Color(0xFFFFFAF2), Color(0xFFE6CFB8), Color(0xFFB4533A), Color(0xFF243C34)),
    ThanksPalette(Color(0xFFFBFDFF), Color(0xFFC9DBE9), Color(0xFF3B6F9A), Color(0xFF243C34)),
  ];
  static const _dark = [
    ThanksPalette(Color(0xFF2B332E), Color(0xFF4A5A4F), Color(0xFFA4CBB3), Color(0xFFECF1EA)),
    ThanksPalette(Color(0xFF342D2C), Color(0xFF5C4A45), Color(0xFFF0B79C), Color(0xFFECF1EA)),
    ThanksPalette(Color(0xFF28323C), Color(0xFF445A70), Color(0xFFA9CBE8), Color(0xFFECF1EA)),
  ];
  static const _plainLight = ThanksPalette(Color(0xFFFFFFFF), Color(0xFFD8D8D4), Color(0xFF55605A), Color(0xFF243C34));
  static const _plainDark = ThanksPalette(Color(0xFF242625), Color(0xFF3C403E), Color(0xFFB9C2BC), Color(0xFFECF1EA));

  static ThanksPalette of(int theme, {required bool dark, bool solemn = false}) {
    if (solemn) return dark ? _plainDark : _plainLight;
    return (dark ? _dark : _light)[theme.clamp(0, 2)];
  }
}

/// 받는 분 화면의 근사 미리보기. 실제 화면은 '받는 분 화면으로 열어 보기'로 확인한다.
class ThanksCardPreview extends StatelessWidget {
  final ThanksCard card;

  const ThanksCardPreview({super.key, required this.card});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final palette = ThanksPalette.of(card.theme, dark: dark, solemn: card.event.solemn);
    final solemn = card.event.solemn;
    final body = Theme.of(context).textTheme.bodyLarge!.copyWith(
      color: palette.ink,
      height: solemn ? 2 : 1.85,
      fontFamily: solemn ? 'serif' : null,
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      decoration: BoxDecoration(
        color: palette.paper,
        borderRadius: BorderRadius.circular(solemn ? 2 : 6),
        border: Border.all(color: palette.line),
      ),
      child: Column(
        children: [
          Text(
            card.event.title,
            style: TextStyle(color: palette.accent, fontWeight: FontWeight.w700, letterSpacing: 1.6),
          ),
          const SizedBox(height: 14),
          if (card.to.trim().isNotEmpty) ...[
            Text('${card.to.trim()}님께', style: body.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
          ],
          Text(card.message, textAlign: TextAlign.center, style: body),
          if (card.from.trim().isNotEmpty) ...[
            const SizedBox(height: 20),
            Text('${card.from.trim()} 드림', style: body.copyWith(fontSize: 16, color: palette.ink.withAlpha(170))),
          ],
        ],
      ),
    );
  }
}
