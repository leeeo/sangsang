// web/thanks/thanks_codec.js를 공유 테스트 벡터로 검증한다. thanks_card_test.dart가 node로 실행한다.
const fs = require('fs');
const path = require('path');
const codec = require('../web/thanks/thanks_codec.js');
const vectors = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures', 'thanks_vectors.json'), 'utf8'));
const failures = [];
const expect = (ok, what) => { if (!ok) failures.push(what); };

for (const v of vectors.valid) {
  const got = codec.decode('#' + v.fragment);
  expect(got !== null, 'valid: ' + v.name);
  if (!got) continue;
  const solemnTheme = got.solemn ? 0 : v.theme;
  expect(got.code === v.code && got.to === v.to && got.from === v.from && got.message === v.message, 'fields: ' + v.name);
  expect(got.theme === solemnTheme, 'theme: ' + v.name);
}
for (const b of vectors.bad) expect(codec.decode('#' + b.fragment) === null, 'rejected: ' + b.name);
for (const e of vectors.events) {
  const own = codec.events[e.code];
  expect(own && own.title === e.title && own.solemn === e.solemn, 'event table: ' + e.code);
}
expect(Object.keys(codec.events).length === vectors.events.length, 'event count');
const probe = (text, code = 'w', to = '', from = '') =>
  codec.decode('#1' + Buffer.from([code, '0', to, from, text].join('\x1f')).toString('base64url'));
for (const [key, allowed] of [['amountRejected', false], ['amountAllowed', true]]) {
  for (const text of vectors[key]) {
    expect((probe(text) !== null) === allowed, `${key} in message: ${text}`);
    if (Array.from(text).length <= 12) {
      expect((probe('고맙습니다.', 'w', text) !== null) === allowed, `${key} in to: ${text}`);
      expect((probe('고맙습니다.', 'w', '', text) !== null) === allowed, `${key} in from: ${text}`);
    }
  }
}
for (const text of vectors.urlRejected) expect(probe('보세요 ' + text) === null, 'url rejected: ' + text);
for (const text of vectors.urlAllowed) expect(probe(text) !== null, 'url allowed: ' + text);
for (const text of vectors.pictographRejected) {
  expect(probe(text, 'c') === null, 'funeral pictograph rejected: ' + text);
  if (text !== '✝️ 평안') expect(probe(text, 'w') !== null, 'bright pictograph allowed: ' + text);
}
for (const text of vectors.pictographAllowed) expect(probe(text, 'c') !== null, 'funeral plain mark allowed: ' + text);

if (failures.length) { console.error(failures.join('\n')); process.exit(1); }
console.log(`ok ${vectors.valid.length} valid links, ${vectors.bad.length} bad links, ` +
  `${vectors.amountRejected.length} rejected and ${vectors.amountAllowed.length} allowed number vectors`);
