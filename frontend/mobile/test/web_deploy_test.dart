import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _site = 'https://sangsang.leeeo.app';

String _read(String path) => File(path).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  test('web robots.txt is a plain-text rule file that names the sitemap', () {
    final robots = _read('web/robots.txt');
    expect(robots.contains('<'), isFalse);
    expect(robots.split('\n'), containsAll(['User-agent: *', 'Sitemap: $_site/sitemap.xml']));
    expect(_read('web/sitemap.xml'), contains('<loc>$_site/</loc>'));
  });

  test('web nginx answers 404 for unknown paths instead of the app shell', () {
    final conf = _read('deploy/web/nginx.conf');
    expect(conf, matches(RegExp(r'location / \{\s+try_files \$uri \$uri/ =404;\s+\}')));
    expect(conf, isNot(matches(RegExp(r'try_files[^;]*index\.html'))));
    // nginx's own 404 page prints the nginx version unless server_tokens is off.
    expect(conf, matches(RegExp(r'^ {4}server_tokens off;$', multiLine: true)));
  });

  test('web nginx compresses the large text bundles at the origin', () {
    final conf = _read('deploy/web/nginx.conf');
    expect(conf, matches(RegExp(r'^ {4}gzip on;$', multiLine: true)));
    // Every response carries "no-transform", which the default gzip_proxied would treat as "do not compress".
    expect(conf, matches(RegExp(r'^ {4}gzip_proxied any;$', multiLine: true)));
    final types = RegExp(r'^ {4}gzip_types (.+);$', multiLine: true).firstMatch(conf)!.group(1)!.split(' ');
    expect(types, containsAll(['application/javascript', 'text/javascript', 'text/css', 'application/json', 'application/wasm']));
  });

  test('the app keeps hash URLs, so no route depends on a server fallback', () {
    // usePathUrlStrategy()/setUrlStrategy() would turn /home into a server request: nginx would need the fallback back.
    final sources = Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'));
    for (final file in sources) {
      expect(file.readAsStringSync(), isNot(matches(RegExp('usePathUrlStrategy|setUrlStrategy'))), reason: file.path);
    }
  });

  test('web nginx still sets the security headers on the server block', () {
    final names = RegExp(r'^ {4}add_header (\S+) ', multiLine: true).allMatches(_read('deploy/web/nginx.conf')).map((m) => m.group(1));
    expect(names, [
      'Cache-Control',
      'Content-Security-Policy',
      'X-Content-Type-Options',
      'X-Frame-Options',
      'Referrer-Policy',
      'Permissions-Policy',
      'Strict-Transport-Security',
    ]);
  });

  test('Kakao CSP only adds the pinned script and share form destination', () async {
    final scratch = Directory.systemTemp.createTempSync('sangsang-csp-');
    addTearDown(() => scratch.deleteSync(recursive: true));
    final rendered = '${scratch.path}${Platform.pathSeparator}nginx.conf';
    final result = await Process.run('powershell.exe', [
      '-NoProfile',
      '-File',
      'deploy/web/render-kakao-csp.ps1',
      '-Output',
      rendered,
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final baseline = _read('deploy/web/nginx.conf');
    const sdk = ' https://t1.kakaocdn.net/kakao_js_sdk/2.8.5/kakao.min.js';
    const popup = ' https://sharer.kakao.com/picker/link https://accounts.kakao.com/login';
    final active = _read(rendered);
    expect(baseline, isNot(contains('kakao')));
    expect(sdk.allMatches(active).length, 4);
    expect(popup.allMatches(active).length, 4);
    expect(active.replaceAll(sdk, '').replaceAll(popup, ''), baseline);
    expect(_read('lib/core/kakao_link_share_web.dart'), contains(sdk.trim()));
  }, skip: !Platform.isWindows ? 'The PC setup script uses Windows PowerShell.' : false);

  test('web robots.txt blocks AI training crawlers and lets AI search crawlers through (CEO decision 2026-11-18)', () {
    final lines = _read('web/robots.txt').split('\n');
    expect(lines, containsAll(['User-agent: GPTBot', 'User-agent: ClaudeBot', 'User-agent: CCBot', 'User-agent: Google-Extended']));
    for (final bot in ['OAI-SearchBot', 'Claude-SearchBot', 'PerplexityBot']) {
      expect(lines.contains('User-agent: $bot'), isFalse, reason: bot);
    }
    expect(lines.where((line) => line == 'Disallow: /').length, 1);
  });
}
