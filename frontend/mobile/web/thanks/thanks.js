/* 감사 카드 받는 화면. 주소의 # 뒤 내용은 믿지 않는 입력이다: 해석은 ThanksCodec이 하고,
   화면에는 textContent로만 넣는다(HTML 문자열을 끼워 넣지 않는다). 서버로는 아무것도 보내지 않는다. */
(function () {
  'use strict';

  var stage = document.getElementById('stage');
  var motionQuery = window.matchMedia('(prefers-reduced-motion: reduce)');

  function el(tag, className, text) {
    var node = document.createElement(tag);
    if (className) node.className = className;
    if (text) node.textContent = text;
    return node;
  }

  function clear() {
    var old = document.querySelector('svg.village');
    if (old) old.remove();
    stage.textContent = '';
    document.body.className = '';
    document.body.removeAttribute('data-theme');
  }

  function showFallback() {
    clear();
    document.title = '감사 카드';
    document.body.classList.add('fallback');
    var box = el('div', 'stage-cell');
    box.appendChild(el('p', 'plain', '카드를 열 수 없어요.'));
    box.appendChild(el('p', 'plain', '링크가 끝까지 복사되지 않았거나 바뀌었을 수 있어요. 보내 주신 분께 링크를 다시 받아 주세요.'));
    stage.appendChild(box);
  }

  function buildCard(card) {
    var node = el('article', 'card');
    node.tabIndex = -1;
    node.appendChild(el('p', 'kicker', card.title));
    if (card.to) node.appendChild(el('p', 'to', card.to + '님께'));
    node.appendChild(el('p', 'msg', card.message));
    if (card.from) node.appendChild(el('p', 'from', card.from + ' 드림'));
    if (!card.solemn) {
      var promo = el('p', 'promo');
      var link = el('a', '', '상부상조 · 경조사비 장부');
      link.href = 'https://sangsang.leeeo.app/';
      link.rel = 'noopener noreferrer';
      promo.appendChild(link);
      node.appendChild(promo);
    }
    return node;
  }

  function buildEnvelope(card, onOpen) {
    var wrap = el('div', 'stage-cell envelope-wrap');
    if (card.to) wrap.appendChild(el('p', 'env-for', card.to + '님께 도착한 카드'));
    var button = el('button', 'envelope');
    button.type = 'button';
    button.setAttribute('aria-label', '감사 카드 열어 보기');
    ['env-back', 'env-paper', 'env-pocket', 'env-flap', 'env-seal'].forEach(function (name) {
      button.appendChild(el('span', name));
    });
    wrap.appendChild(button);
    wrap.appendChild(el('p', 'env-hint', '눌러서 열어 보세요'));
    button.addEventListener('click', function () { onOpen(wrap); }, { once: true });
    return wrap;
  }

  function render() {
    var card = window.ThanksCodec.decode(location.hash);
    if (!card) return showFallback();
    clear();
    document.title = card.title;
    document.body.setAttribute('data-theme', String(card.theme));
    document.body.classList.add(card.solemn ? 'solemn' : 'bright');

    var paper = buildCard(card);
    var cell = el('div', 'stage-cell');
    cell.appendChild(paper);

    if (card.solemn) {
      stage.appendChild(cell);
      return;
    }

    var village = document.getElementById('village');
    document.body.insertBefore(village.content.cloneNode(true), stage);

    if (motionQuery.matches) {
      stage.appendChild(cell);
      return;
    }

    cell.hidden = true;
    var envelope = buildEnvelope(card, function (wrap) {
      wrap.classList.add('opening');
      setTimeout(function () {
        wrap.classList.add('leaving');
        cell.hidden = false;
        paper.classList.add('rise');
        paper.focus({ preventScroll: true });
        setTimeout(function () { wrap.hidden = true; }, 520);
      }, 1350);
    });
    stage.appendChild(envelope);
    stage.appendChild(cell);
  }

  window.addEventListener('hashchange', render);
  render();
})();
