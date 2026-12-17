import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

XmlDocument _read(String path) => XmlDocument.parse(
  File('android/app/src/main/$path').readAsStringSync(),
);

bool _excludesDatabases(XmlElement rules) => rules
    .findElements('exclude')
    .any(
      (rule) =>
          rule.getAttribute('domain') == 'database' &&
          rule.getAttribute('path') == '.',
    );

void main() {
  test('장부 DB는 클라우드 자동 백업에 들어가지 않는다', () {
    final application = _read(
      'AndroidManifest.xml',
    ).findAllElements('application').single;
    expect(
      application.getAttribute('android:dataExtractionRules'),
      '@xml/data_extraction_rules',
    );
    expect(
      application.getAttribute('android:fullBackupContent'),
      '@xml/backup_rules',
    );
    expect(
      _excludesDatabases(
        _read(
          'res/xml/data_extraction_rules.xml',
        ).findAllElements('cloud-backup').single,
      ),
      isTrue,
    );
    expect(
      _excludesDatabases(_read('res/xml/backup_rules.xml').rootElement),
      isTrue,
    );
  });

  test('앱은 웹 첫 화면 주소만 가로챈다(/thanks/ 카드는 브라우저)', () {
    final links = _read('AndroidManifest.xml')
        .findAllElements('data')
        .where((data) => data.getAttribute('android:scheme') == 'https')
        .toList();
    expect(links, hasLength(1));
    expect(links.single.getAttribute('android:host'), 'sangsang.leeeo.app');
    expect(links.single.getAttribute('android:path'), '/');
    for (final wider in ['android:pathPrefix', 'android:pathPattern']) {
      expect(links.single.getAttribute(wider), isNull);
    }
  });
}
