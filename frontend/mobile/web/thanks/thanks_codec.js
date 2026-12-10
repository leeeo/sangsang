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
  var INVISIBLE = /[\u200b-\u200f\u202a-\u202e\u2066-\u2069\ufeff]/;

  function length(value) {
    return Array.from(value).length;
  }

  function forbidden(value, newlines) {
    var probe = newlines ? value.replace(/\n/g, '') : value;
    return CONTROLS.test(probe) || INVISIBLE.test(value);
  }

  function amountLike(text) {
    var flat = text.replace(/\s+/g, ' ');
    return /\d[\d,.]*\s*(?:원|만|천|억|won|krw)/i.test(flat) ||
      /[일이삼사오육칠팔구십백천만억]+\s*원/.test(flat) ||
      /\d(?:[ \-.,]?\d){6,}/.test(flat);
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
      if (amountLike(to) || amountLike(from) || amountLike(message)) return null;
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
