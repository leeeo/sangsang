# 상부상조 웹판 배포 (sangsang.leeeo.app)

로컬 모드 앱을 Flutter web으로 빌드해 정적 파일로 제공한다. 서버·계정·광고 없음. 데이터는 각 브라우저(IndexedDB의 SQLite WASM)에만 저장된다.

- 공개 주소: https://sangsang.leeeo.app (Cloudflare Tunnel `leeeo-vm`, 설정 원본은 leeeo-company `deploy/cloudflared/`)
- VM: `/home/leeeo/apps/sangsang-web` (`compose.yaml`, `nginx.conf`, `html/` = 빌드 결과), 포트 `127.0.0.1:8790`

## 배포·업데이트 (이 PC에서)

```sh
cd frontend/mobile
flutter build web --release
release=$(git rev-parse --short HEAD)
bundle=$(sha256sum build/web/main.dart.js | cut -d ' ' -f 1)
tar -C build/web -cf "sangsang-$release.tar" .
scp "sangsang-$release.tar" deploy/web/activate.sh "leeeo-vm:apps/sangsang-web/"
ssh leeeo-vm "cd ~/apps/sangsang-web && bash activate.sh sangsang-$release.tar $bundle"
```

정적 파일 업데이트는 운영 Compose/nginx 설정을 바꾸지 않는다. 스크립트는 공유 VM 잠금을 잡고 디스크가 90% 미만인지 확인한 뒤 교체한다. 재시작 후 최대 60초 동안 약 2초 간격으로 VM 내부 루트가 HTTP 200인지 확인한다. 실패 시 이전 판을 자동으로 복원하고 종료한다. 성공 후 공개 주소의 버전 지정 JS 해시와 보안 헤더를 확인한다. 수동 복원은 공유 잠금 아래 `DEPLOY_OK`에 적힌 이전 디렉터리를 `html`로 되돌리고 `web`을 재시작한다.

캐시: `nginx.conf`는 정적 파일에 7일 캐시를 주고 Cloudflare가 그대로 엣지에 든다. `main.dart.js`는 이름이 고정이라 `web/flutter_bootstrap.js`가 빌드마다 바놀는 `?v=<서비스워커 버전>`을 붙여 로드한다(10-15 추가, 그 전 배포는 엣지에 7일간 예전 파일이 남았다). 진입 파일(index.html·flutter_bootstrap.js 등)은 `no-store`다. `no-cache`로 두면 Cloudflare가 `.js`를 엣지에 넣고 브라우저 TTL을 4시간으로 덮어써 새 릴리스가 최대 4시간 늦게 보인다(10-15 확인). `assets/`(트리쉐이킹된 아이콘 폰트·매니페스트)도 고정 이름이라 `no-store`다 — 10-15 배포 때 엣지에 남은 예전 아이콘 폰트 때문에 새 화면의 아이콘이 비어 보였다. 이미 엣지에 들어간 파일은 TTL이 끝나거나 Cloudflare 대시보드에서 캐시를 비워야 바뀜다. `canvaskit/`는 Flutter SDK를 올릴 때만 바뀜니 그때는 Cloudflare 대시보드에서 캐시를 비운다. 10-15 저녁부터는 HTTPS(운영)에서 자산을 `/r/<릴리스 버전>/assets/...`로 불러 릴리스마다 CDN 캐시 키가 바뀌고, nginx가 `/r/` 접두사를 떼어 `/assets/`로 돌려준다(`web/flutter_bootstrap.js`의 `assetBase`). 아이콘 폰트가 바뀌어도 Cloudflare 캐시 비우기가 필요 없다.

## 웹판 차이

- 광고(AdMob)는 웹에서 동작하지 않는다(코드가 웹에서 no-op).
- 백업 내보내기는 파일 내려받기, 가져오기는 파일 선택(내용만 읽음)으로 동작한다.
- 브라우저 저장소를 지우거나 다른 브라우저·기기에서 열면 데이터가 보이지 않는다. 백업 JSON으로 옮긴다.

## 카카오톡 링크 공유 (선택)

위 기본 빌드는 키가 없어 SDK를 불러오지 않는다. 시스템 공유나 복사를 사용한다.
Android는 키 없이 시스템 공유 창에서 카카오톡 등 설치한 앱을 고른다.
축의대 정산은 건수·전체 합계만 미리 보여 주고, 플랫폼과 관계없이 SDK에 넣지 않는다.

웹의 **앱 링크 공유**에 전용 버튼을 붙이는 별도 검증 빌드만
`--dart-define=KAKAO_JAVASCRIPT_KEY=<Bitwarden에서 공급>`을 추가한다.
JavaScript 키는 공개 웹 빌드에서 보이는 플랫폼 식별자이며, REST API 키/Client Secret을 절대 여기에 넣지 않는다.
Kakao Developers의 JavaScript 키에 실행 도메인을, 제품 링크에 링크 도착 도메인을 등록한다.
현재 운영 CSP는 Kakao SDK를 차단한다. 키 적용 전 스테이징에서 SDK와 공유 팝업의 네트워크를 확인하고,
필요한 출처만 CSP에 추가하는 설정 변경을 별도 검증한다. 키 없는 기본 배포에서 운영 CSP는 변경하지 않는다.
