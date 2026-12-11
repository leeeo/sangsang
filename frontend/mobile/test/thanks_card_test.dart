import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sangbu_sangjo/data/thanks_card.dart';

Map<String, dynamic> _vectors() =>
    jsonDecode(File('test/fixtures/thanks_vectors.json').readAsStringSync()) as Map<String, dynamic>;

List<Map<String, dynamic>> _list(String key) => (_vectors()[key] as List).cast<Map<String, dynamic>>();

void main() {
  test('shared vectors: every valid link decodes to the same fields', () {
    for (final v in _list('valid')) {
      final card = ThanksCard.decode('#${v['fragment']}');
      expect(card, isNotNull, reason: v['name'] as String);
      expect(card!.event.code, v['code'], reason: v['name'] as String);
      expect([card.to, card.from, card.message], [v['to'], v['from'], v['message']], reason: v['name'] as String);
      expect(card.theme, card.event.solemn ? 0 : v['theme'], reason: v['name'] as String);
    }
  });

  test('round trip: encode then decode returns the same card, and matches the shared vectors byte for byte', () {
    for (final v in _list('valid').where((v) => v['canonical'] == true)) {
      final card = ThanksCard(
        event: ThanksEvent.fromCode(v['code'] as String)!,
        theme: v['theme'] as int,
        to: v['to'] as String,
        from: v['from'] as String,
        message: v['message'] as String,
      );
      expect(card.fragment, v['fragment'], reason: v['name'] as String);
      final back = ThanksCard.decode(card.fragment!)!;
      expect([back.event, back.theme, back.to, back.from, back.message], [card.event, card.theme, card.to, card.from, card.message]);
    }
  });

  test('the event table matches the receiving page', () {
    final table = _list('events');
    expect(table.length, ThanksEvent.values.length);
    for (final row in table) {
      final event = ThanksEvent.fromCode(row['code'] as String)!;
      expect([event.label, event.title, event.solemn], [row['label'], row['title'], row['solemn']]);
    }
  });

  test('a funeral card is always the plain paper theme', () {
    final card = ThanksCard(event: ThanksEvent.condolence, theme: 2, message: ThanksEvent.condolence.defaultMessage);
    expect(ThanksCard.decode(card.fragment!)!.theme, 0);
  });

  test('default messages are valid, and the funeral text has no emoji or exclamation', () {
    for (final event in ThanksEvent.values) {
      expect(ThanksCard(event: event, message: event.defaultMessage).problem, isNull, reason: event.label);
      expect(event.defaultMessage.contains('!'), isFalse, reason: event.label);
    }
    expect(RegExp(r'[\u{1F300}-\u{1FAFF}\u2600-\u27BF]', unicode: true).hasMatch(ThanksEvent.condolence.defaultMessage), isFalse);
  });

  test('no-amount rule: amounts, phone numbers and account numbers are refused in every field', () {
    for (final allowed in [false, true]) {
      final key = allowed ? 'amountAllowed' : 'amountRejected';
      for (final text in (_vectors()[key] as List).cast<String>()) {
        expect(ThanksCard.amountLikeReason(text) == null, allowed, reason: text);
        final cases = [
          ThanksCard(event: ThanksEvent.wedding, message: text),
          if (text.runes.length <= ThanksCard.maxName) ...[
            ThanksCard(event: ThanksEvent.wedding, to: text, message: '고맙습니다.'),
            ThanksCard(event: ThanksEvent.wedding, from: text, message: '고맙습니다.'),
          ],
        ];
        for (final card in cases) {
          final fields = ['w', '0', card.to, card.from, card.message];
          final raw = base64Url.encode(utf8.encode(fields.join('\x1f'))).replaceAll('=', '');
          expect(card.fragment != null, allowed, reason: '$key: encode $fields');
          expect(ThanksCard.decode('1$raw') != null, allowed, reason: '$key: decode $fields');
        }
      }
    }
  });

  test('links are refused in every field; funeral cards refuse pictographs', () {
    for (final text in (_vectors()['urlRejected'] as List).cast<String>()) {
      expect(ThanksCard.linkLike(text), isTrue, reason: text);
      expect(ThanksCard(event: ThanksEvent.wedding, message: '보세요 $text').fragment, isNull, reason: text);
      expect(ThanksCard(event: ThanksEvent.wedding, to: text, message: '고맙습니다.').fragment, isNull, reason: text);
    }
    for (final text in (_vectors()['urlAllowed'] as List).cast<String>()) {
      expect(ThanksCard.linkLike(text), isFalse, reason: text);
    }
    for (final text in (_vectors()['pictographRejected'] as List).cast<String>()) {
      expect(ThanksCard(event: ThanksEvent.condolence, message: text).fragment, isNull, reason: text);
    }
    expect(ThanksCard(event: ThanksEvent.wedding, message: '축하해 주셔서 고맙습니다 😊').fragment, isNotNull);
    for (final text in (_vectors()['pictographAllowed'] as List).cast<String>()) {
      expect(ThanksCard(event: ThanksEvent.condolence, message: text).fragment, isNotNull, reason: text);
    }
  });

  test('stacked combining marks and zero-width characters never reach the link', () {
    expect(ThanksCard(event: ThanksEvent.wedding, message: '고\u0301\u0302\u0303\u0304\u0305맙습니다.').fragment, isNull);
    final card = ThanksCard(event: ThanksEvent.wedding, message: '고\u00ad맙\u2060습\u{e0041}니\u2028다.');
    expect(ThanksCard.decode(card.fragment!)!.message, '고맙습니다.');
  });

  test('the card carries no ledger fields: a link built from a card holds only the five allowed values', () {
    final card = ThanksCard(event: ThanksEvent.wedding, to: '지민', from: '민준', message: '고맙습니다.');
    final link = thanksCardLink('https://sangsang.leeeo.app', card)!;
    expect(link, startsWith('https://sangsang.leeeo.app/thanks/#1'));
    final raw = utf8.decode(base64Url.decode(base64Url.normalize(link.split('#1').last)));
    expect(raw.split('\x1f'), ['w', '0', '지민', '민준', '고맙습니다.']);
  });

  test('length caps: 120 characters pass, 121 do not; names stop at 12; the link stays short', () {
    expect(ThanksCard(event: ThanksEvent.wedding, message: '가' * 120).fragment, isNotNull);
    expect(ThanksCard(event: ThanksEvent.wedding, message: '가' * 121).fragment, isNull);
    expect(ThanksCard(event: ThanksEvent.wedding, to: '가' * 13, message: '고맙습니다.').fragment, isNull);
    final worst = ThanksCard(event: ThanksEvent.wedding, to: '가' * 12, from: '나' * 12, message: '다' * 120);
    final link = thanksCardLink('https://sangsang.leeeo.app', worst)!;
    expect(link.length, lessThan(640), reason: 'worst case is about 620 characters');
  });

  test('empty or blank messages are refused, blank names are allowed', () {
    expect(ThanksCard(event: ThanksEvent.wedding, message: '   ').fragment, isNull);
    expect(ThanksCard(event: ThanksEvent.wedding, message: '고맙습니다.').fragment, isNotNull);
  });

  test('control and invisible characters are stripped on encode and rejected on decode', () {
    final card = ThanksCard(event: ThanksEvent.wedding, to: '지\u202e민\u0007', message: '고맙\u200b습니다.');
    final back = ThanksCard.decode(card.fragment!)!;
    expect([back.to, back.message], ['지민', '고맙습니다.']);
  });

  test('malformed links are rejected, never thrown', () {
    for (final v in _list('bad')) {
      expect(ThanksCard.decode('#${v['fragment']}'), isNull, reason: v['name'] as String);
    }
  });

  test('markup in the text survives as text only (escaping happens at render time with textContent)', () {
    final card = ThanksCard(event: ThanksEvent.wedding, to: '<b>x</b>', message: '<img src=x onerror=alert(1)>');
    final back = ThanksCard.decode(card.fragment!)!;
    expect(back.message, '<img src=x onerror=alert(1)>');
  });

  test('receiving page: the shared vectors also pass in the browser decoder (node)', () async {
    ProcessResult result;
    try {
      result = await Process.run('node', ['test/thanks_codec_check.js']);
    } on ProcessException {
      markTestSkipped('node is not installed');
      return;
    }
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
  });

  test('receiving page renders with textContent only and ships no third-party requests', () {
    final script = File('web/thanks/thanks.js').readAsStringSync();
    expect(script, isNot(contains('innerHTML')));
    expect(script, isNot(contains('document.write')));
    expect(script, isNot(contains('eval(')));
    final page = File('web/thanks/index.html').readAsStringSync();
    expect(page, isNot(matches(RegExp(r'<script(?![^>]*\bsrc=)[^>]*>'))), reason: 'the CSP allows no inline script');
    expect(page, isNot(matches(RegExp(r'(src|href)="https?://'))));
    expect(page, contains('noindex'));
    expect(script, isNot(contains('장부')), reason: 'the card must not tell the recipient about a ledger');
    final css = File('web/thanks/thanks.css').readAsStringSync();
    expect(css, isNot(contains('settle')), reason: 'the funeral card has no motion');
  });
}
