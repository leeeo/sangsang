/* 감사 카드 링크(#...) 해석기. lib/data/thanks_card.dart와 같은 규칙이며
   test/fixtures/thanks_vectors.json을 Dart와 이 파일이 함께 검증한다. 링크 내용은 믿지 않는다. */
(function (root) {
  'use strict';

  var MAX_NAME = 12;
  var MAX_MESSAGE = 120;
  var MAX_FRAGMENT = 1000;
  var SEP = '\u001f';
  var THEMES = 3;
  var EVENTS = {
    w: { title: '결혼 감사', solemn: false },
    d: { title: '돌잔치 감사', solemn: false },
    o: { title: '개업 감사', solemn: false },
    b: { title: '생일 감사', solemn: false },
    c: { title: '조문 감사', solemn: true }
  };

  var CONTROLS = /[\u0000-\u001f\u007f-\u009f]/;
  var INVISIBLE = /[\u00ad\u200b-\u200f\u2028\u2029\u202a-\u202e\u2060-\u206f\ufeff\u{e0000}-\u{e007f}]/u;
  var ZALGO = /[\u0300-\u036f]{4,}/;
  var PICTOGRAPH = /[\u{1F000}-\u{1FAFF}\u{2300}-\u{23FF}\u{2600}-\u{27BF}\u{2B00}-\u{2BFF}\u{FE0F}]/u;
  var AMOUNT_UNIT = /\d[\d,.]*\s*(?:원|만|천|억|won|krw|usd|eur|jpy|달러|불|엔|위안)/i;
  var CURRENCY = /[₩$€£¥]\s*\d|\d\s*[₩$€£¥]|(?:usd|krw|eur|jpy)\s*\d/i;
  var KOREAN_AMOUNT = /(?:[일이삼사오육칠팔구]?[십백천만억])+[일이삼사오육칠팔구]?\s*원/;
  var GROUPED_AMOUNT = /(?:^|\D)\d{1,3}(?:,\d{3})+(?!\d)/;
  var NUMBER_RUN = /\d+(?:[ \n,./-]+\d+)*/g;
  var NEXT_SENTENCE_YEAR = /\. *\n[ \n]*(?:19|20)\d{2}$/;
  var DATE = /^(?:19|20)\d{2}([-./ ])(?:0?[1-9]|1[0-2])\1(?:0?[1-9]|[12]\d|3[01])$/;
  var ND = /\p{Nd}/gu;
  var LINK = /https?|www\.|:\/\/|@|[a-z0-9][a-z0-9-]*\.[a-z]{2,}/i;

  function length(value) {
    return Array.from(value).length;
  }

  function forbidden(value, newlines) {
    var probe = newlines ? value.replace(/\n/g, '') : value;
    return CONTROLS.test(probe) || INVISIBLE.test(value);
  }

  function fold(text) {
    return text.normalize('NFKC');
  }

  /** 금액·전화번호·계좌 꼴. 날짜·연도·'일원' 같은 낱말은 통과. Dart amountLikeReason과 같은 규칙. */
  function amountLike(text) {
    var flat = fold(text).replace(/[^\S\n]+/g, ' ');
    if (AMOUNT_UNIT.test(flat) || CURRENCY.test(flat) || KOREAN_AMOUNT.test(flat) || GROUPED_AMOUNT.test(flat)) return true;
    // A whole run may be a date list, but every comma-delimited part must be a date.
    for (var match of flat.matchAll(NUMBER_RUN)) {
      var run = match[0];
      // Keep scanning across newlines for split numbers. Only a year marked with
      // 년 after a sentence break can be removed before validating the full date run.
      var dates = flat.charAt(match.index + run.length) === '년'
        ? run.replace(NEXT_SENTENCE_YEAR, '') : run;
      if (run.replace(/\D/g, '').length >= 8 &&
          !dates.split(',').every(function (part) { return DATE.test(part.replace(/\s+/g, ' ').trim()); })) return true;
    }
    var digits = flat.match(ND) || [];
    return digits.some(function (d) { return d.codePointAt(0) > 0x7f; });
  }

  function linkLike(text) {
    return LINK.test(fold(text));
  }

  function badText(text, solemn) {
    return amountLike(text) || linkLike(text) || ZALGO.test(text) || (solemn && PICTOGRAPH.test(text));
  }

  function utf8(body) {
    var text = body.replace(/-/g, '+').replace(/_/g, '/');
    while (text.length % 4) text += '=';
    var binary = atob(text);
    var bytes = new Uint8Array(binary.length);
    for (var i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
    return new TextDecoder('utf-8', { fatal: true }).decode(bytes);
  }

  /** 정상이면 {code,title,solemn,theme,to,from,message}, 아니면 null. */
  function decode(fragment) {
    try {
      var value = String(fragment || '');
      if (value.charAt(0) === '#') value = value.slice(1);
      if (value.length < 2 || value.length > MAX_FRAGMENT || value.charAt(0) !== '1') return null;
      var body = value.slice(1);
      if (!/^[A-Za-z0-9_-]+$/.test(body) || body.length % 4 === 1) return null;
      var parts = utf8(body).split(SEP);
      if (parts.length !== 5) return null;
      var event = Object.prototype.hasOwnProperty.call(EVENTS, parts[0]) ? EVENTS[parts[0]] : null;
      if (!event || !/^[0-9]+$/.test(parts[1]) || String(Number(parts[1])) !== parts[1]) return null;
      var theme = Number(parts[1]);
      if (theme >= THEMES) return null;
      for (var i = 2; i < 5; i++) if (forbidden(parts[i], i === 4)) return null;
      var to = parts[2], from = parts[3], message = parts[4];
      if (!message.trim() || message !== message.trim() || length(message) > MAX_MESSAGE) return null;
      if (length(to) > MAX_NAME || length(from) > MAX_NAME) return null;
      if (badText(to, event.solemn) || badText(from, event.solemn) || badText(message, event.solemn)) return null;
      return {
        code: parts[0], title: event.title, solemn: event.solemn,
        theme: event.solemn ? 0 : theme, to: to, from: from, message: message
      };
    } catch (e) {
      return null;
    }
  }

  var api = { decode: decode, events: EVENTS };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.ThanksCodec = api;
})(typeof self !== 'undefined' ? self : this);
