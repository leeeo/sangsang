import 'dart:convert';

/// 감사 카드의 내용은 링크의 `#` 뒤에만 담긴다(서버로 가지 않는다).
/// 형식: `1` + base64url(UTF-8 `행사\x1f스타일\x1f받는분\x1f보내는분\x1f메시지`).
/// 받는 쪽 해석기는 web/thanks/thanks_codec.js이며, test/fixtures/thanks_vectors.json을 둘이 같이 검증한다.
/// 장부 데이터(금액·메모·연락처)를 받는 인자가 아예 없고, 문구에 금액·전화번호 꼴이 있으면 거부한다.
enum ThanksEvent {
  wedding('w', '결혼', '결혼 감사', false, '바쁘신 중에도 저희의 결혼을 축하해 주셔서 고맙습니다. 보내 주신 마음 오래 기억하며 잘 살겠습니다.'),
  dol('d', '돌잔치', '돌잔치 감사', false, '아이의 첫 생일을 함께 기뻐해 주셔서 고맙습니다. 건강하게 잘 자라도록 곁에서 잘 돌보겠습니다.'),
  opening('o', '개업', '개업 감사', false, '새로 시작하는 길을 응원해 주셔서 고맙습니다. 보내 주신 마음을 잊지 않고 정성껏 해 나가겠습니다.'),
  birthday('b', '생일', '생일 감사', false, '생일을 기억하고 축하해 주셔서 고맙습니다. 덕분에 따뜻한 하루를 보냈습니다.'),
  condolence(
    'c',
    '부고 답례',
    '조문 감사',
    true,
    '바쁘신 중에도 빈소를 찾아 위로해 주셔서 깊이 감사드립니다. 덕분에 장례를 무사히 마쳤습니다. 늘 평안하시기를 바랍니다.',
  );

  final String code;
  final String label;
  final String title;
  final bool solemn;
  final String defaultMessage;

  const ThanksEvent(this.code, this.label, this.title, this.solemn, this.defaultMessage);

  static ThanksEvent? fromCode(String code) {
    for (final event in values) {
      if (event.code == code) return event;
    }
    return null;
  }
}

/// 밝은 행사 카드의 편지지 색 세 가지. 조문 감사는 항상 0번(흰 종이)으로 고정된다.
const thanksThemeNames = ['봄 연두', '노을 살구', '하늘 연청'];

class ThanksCard {
  static const maxName = 12;
  static const maxMessage = 120;
  static const maxFragment = 1000;
  static const version = '1';
  static const _separator = '\x1f';

  final ThanksEvent event;
  final int theme;
  final String to;
  final String from;
  final String message;

  const ThanksCard({
    required this.event,
    this.theme = 0,
    this.to = '',
    this.from = '',
    required this.message,
  });

  /// 보내기 전에 고칠 점을 한국어 한 줄로. 문제가 없으면 null.
  String? get problem {
    if (message.trim().isEmpty) return '감사 인사를 한 줄 이상 적어 주세요.';
    if (_length(message) > maxMessage) return '인사말은 $maxMessage자까지 쓸 수 있어요.';
    if (_length(to) > maxName || _length(from) > maxName) return '이름은 $maxName자까지 쓸 수 있어요.';
    for (final text in [to, from, message]) {
      if (amountLikeReason(text) != null) return '금액이나 전화번호처럼 보이는 내용은 카드에 넣을 수 없어요.';
    }
    return null;
  }

  /// 링크 `#` 뒤에 붙는 값. [problem]이 있으면 null.
  String? get fragment {
    final clean = ThanksCard(
      event: event,
      theme: event.solemn ? 0 : theme.clamp(0, thanksThemeNames.length - 1),
      to: _clean(to),
      from: _clean(from),
      message: _clean(message, newlines: true),
    );
    if (clean.problem != null) return null;
    final raw = [clean.event.code, '${clean.theme}', clean.to, clean.from, clean.message].join(_separator);
    final out = '$version${base64Url.encode(utf8.encode(raw)).replaceAll('=', '')}';
    return out.length > maxFragment ? null : out;
  }

  /// 형식이 맞지 않거나 한도를 넘거나 금지된 글자가 있으면 null.
  static ThanksCard? decode(String fragment) {
    final value = fragment.startsWith('#') ? fragment.substring(1) : fragment;
    if (value.length < 2 || value.length > maxFragment || !value.startsWith(version)) return null;
    final body = value.substring(1);
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(body) || body.length % 4 == 1) return null;
    final String raw;
    try {
      raw = utf8.decode(base64Url.decode(base64Url.normalize(body)));
    } on FormatException {
      return null;
    }
    final parts = raw.split(_separator);
    if (parts.length != 5) return null;
    final event = ThanksEvent.fromCode(parts[0]);
    final theme = int.tryParse(parts[1]);
    if (event == null || theme == null || theme < 0 || theme >= thanksThemeNames.length) return null;
    if (parts[1] != '$theme') return null;
    for (var i = 2; i < 5; i++) {
      if (_forbidden(parts[i], newlines: i == 4)) return null;
    }
    final card = ThanksCard(
      event: event,
      theme: event.solemn ? 0 : theme,
      to: parts[2],
      from: parts[3],
      message: parts[4],
    );
    return card.problem == null && card.message == card.message.trim() ? card : null;
  }

  /// 금액·전화번호·계좌처럼 보이는 글. 장부 내용이 카드로 새지 않게 하는 마지막 방어선이다.
  static String? amountLikeReason(String text) {
    final flat = text.replaceAll(RegExp(r'\s+'), ' ');
    if (RegExp(r'\d[\d,.]*\s*(?:원|만|천|억|won|krw)', caseSensitive: false).hasMatch(flat)) return '금액';
    if (RegExp(r'[일이삼사오육칠팔구십백천만억]+\s*원').hasMatch(flat)) return '금액';
    if (RegExp(r'\d(?:[ \-.,]?\d){6,}').hasMatch(flat)) return '번호';
    return null;
  }

  static int _length(String value) => value.runes.length;

  static final _controls = RegExp('[\u0000-\u001f\u007f-\u009f]');
  static final _invisible = RegExp('[\u200b-\u200f\u202a-\u202e\u2066-\u2069\ufeff]');

  static bool _forbidden(String value, {required bool newlines}) {
    final probe = newlines ? value.replaceAll('\n', '') : value;
    return _controls.hasMatch(probe) || _invisible.hasMatch(value);
  }

  static String _clean(String value, {bool newlines = false}) {
    var out = value.replaceAll('\r\n', '\n').replaceAll(_invisible, '');
    out = out.replaceAll(newlines ? RegExp('[\u0000-\u0009\u000b-\u001f\u007f-\u009f]') : _controls, ' ');
    out = out.split('\n').map((line) => line.replaceAll(RegExp(r' {2,}'), ' ').trim()).join('\n');
    return newlines ? out.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim() : out.replaceAll('\n', ' ').trim();
  }
}

/// 공유할 전체 주소. [origin]은 `https://sangsang.leeeo.app` 꼴.
String? thanksCardLink(String origin, ThanksCard card) {
  final fragment = card.fragment;
  return fragment == null ? null : '$origin/thanks/#$fragment';
}
