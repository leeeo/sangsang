# 상부상조 웹판 배포 (sangsang.leeeo.app)

로컬 모드 앱을 Flutter web으로 빌드해 정적 파일로 제공한다. 서버·계정·광고 없음. 데이터는 각 브라우저(IndexedDB의 SQLite WASM)에만 저장된다.

- 공개 주소: https://sangsang.leeeo.app (Cloudflare Tunnel `leeeo-vm`, 설정 원본은 leeeo-company `deploy/cloudflared/`)
- VM: `/home/leeeo/apps/sangsang-web` (`compose.yaml`, `nginx.conf`, `html/` = 빌드 결과), 포트 `127.0.0.1:8790`

## 배포·업데이트 (이 PC에서)

```sh
# 운영 빌드는 아래 값을 모두 넣는다. INVITATION_ORIGIN이 빠지면 청첩장 발행·삭제가 꺼진다
# (11-30 이후 일반 재배포에서 빠져 12-17에 확인). 카카오 키 파일은 아래 '카카오톡 링크 공유' 참조.
# 공유 워커가 사라져도 저장·백업이 끝나는지 실제 Chrome으로 확인한다("통과" 세 줄, pip install websockets).
# 전체가 && 로 이어져 있어 어느 단계든 실패하면 업로드하지 않는다. 줄을 나눠 실행하지 않는다.
cd frontend/mobile &&
flutter build web --release \
  --dart-define=INVITATION_ORIGIN=https://invite.leeeo.app \
  --dart-define=KAKAO_LINK_SHARE_ENABLED=true \
  "--dart-define-from-file=$USERPROFILE/.secrets/sangsang-share.json" &&
grep -q 'invite.leeeo.app' build/web/main.dart.js &&
python ../../scripts/check_web_db_worker_loss.py build/web &&
release=$(git rev-parse --short HEAD) &&
bundle=$(sha256sum build/web/main.dart.js | cut -d ' ' -f 1) &&
tar -C build/web -cf "sangsang-$release.tar" . &&
scp "sangsang-$release.tar" deploy/web/activate.sh "leeeo-vm:apps/sangsang-web/" &&
ssh leeeo-vm "cd ~/apps/sangsang-web && bash activate.sh sangsang-$release.tar $bundle"
```

정적 파일 업데이트는 운영 Compose/nginx 설정을 바꾸지 않는다. 스크립트는 공유 VM 잠금을 잡고 디스크가 90% 미만인지 확인한 뒤 교체한다. 재시작 후 최대 60초 동안 약 2초 간격으로 VM 내부 루트가 HTTP 200인지 확인한다. 실패 시 이전 판을 자동으로 복원하고 종료한다. 성공 후 공개 주소의 버전 지정 JS 해시와 보안 헤더를 확인한다. 수동 복원은 공유 잠금 아래 `DEPLOY_OK`에 적힌 이전 디렉터리를 `html`로 되돌리고 `web`을 재시작한다.

캐시: `nginx.conf`는 정적 파일에 7일 캐시를 주고 Cloudflare가 그대로 엣지에 든다. `main.dart.js`는 이름이 고정이라 `web/flutter_bootstrap.js`가 빌드마다 바놀는 `?v=<서비스워커 버전>`을 붙여 로드한다(10-15 추가, 그 전 배포는 엣지에 7일간 예전 파일이 남았다). 진입 파일(index.html·flutter_bootstrap.js 등)은 `no-store`다. `no-cache`로 두면 Cloudflare가 `.js`를 엣지에 넣고 브라우저 TTL을 4시간으로 덮어써 새 릴리스가 최대 4시간 늦게 보인다(10-15 확인). `assets/`(트리쉐이킹된 아이콘 폰트·매니페스트)도 고정 이름이라 `no-store`다 — 10-15 배포 때 엣지에 남은 예전 아이콘 폰트 때문에 새 화면의 아이콘이 비어 보였다. 이미 엣지에 들어간 파일은 TTL이 끝나거나 Cloudflare 대시보드에서 캐시를 비워야 바뀜다. `canvaskit/`는 Flutter SDK를 올릴 때만 바뀜니 그때는 Cloudflare 대시보드에서 캐시를 비운다. 10-15 저녁부터는 HTTPS(운영)에서 자산을 `/r/<릴리스 버전>/assets/...`로 불러 릴리스마다 CDN 캐시 키가 바뀌고, nginx가 `/r/` 접두사를 떼어 `/assets/`로 돌려준다(`web/flutter_bootstrap.js`의 `assetBase`). 아이콘 폰트가 바뀌어도 Cloudflare 캐시 비우기가 필요 없다.

압축: nginx가 `gzip`으로 텍스트 파일을 압축하고, 7일 캐시 위치(`.js`·`.wasm` 등)는 `no-transform`을 붙이지 않는다. `no-transform`이 있으면 Cloudflare가 엣지에 둔 4.7 MB `main.dart.js`를 압축하지 않아 Fast 3G 첫 방문이 약 38초였다(12-09 측정, 압축 후 약 18초). 설정을 바꿔도 엣지가 이미 가진 파일은 7일간 예전 헤더로 나가므로, 새 헤더는 새 릴리스(새 `?v=`)부터 적용된다. nginx 설정 교체는 단일 파일 바인드 마운트라 같은 inode로 덮어쓰고(`cat new > nginx.conf`) `docker compose restart web` 한다.

## 웹판 차이

- 광고(AdMob)는 웹에서 동작하지 않는다(코드가 웹에서 no-op).
- 백업 내보내기는 파일 내려받기, 가져오기는 파일 선택(내용만 읽음)으로 동작한다.
- 브라우저 저장소를 지우거나 다른 브라우저·기기에서 열면 데이터가 보이지 않는다. 백업 JSON으로 옮긴다.

## 카카오톡 링크 공유 (선택)

키와 플래그 없이 빌드하면 SDK를 불러오지 않는다. 시스템 공유나 복사를 사용한다.
Android는 키 없이 시스템 공유 창에서 카카오톡 등 설치한 앱을 고른다.
축의대 정산은 건수·전체 합계만 미리 보여 주고, 플랫폼과 관계없이 SDK에 넣지 않는다.

1. Kakao Developers의 **JavaScript SDK 도메인**과 **제품 링크 관리 → 웹 도메인**에
   `https://sangsang.leeeo.app`을 각각 등록한다. 검증용 실행 주소는 별도 테스트 앱에 정확한
   출처만 등록한다. Kakao Login과 서버 백업은 켜지 않는다.
2. 대표가 `leeeo-pc/sangsang/KAKAO_JAVASCRIPT_KEY`에 JavaScript 키를 넣는다.
   기존 VM `sangsang` Play 보고서 매핑은 변경하지 않는다. PC의 `sm-apps.json`에는
   별도 `kind: json-keys`, `keys: ["KAKAO_JAVASCRIPT_KEY"]`, `app: sangsang`,
   `project: leeeo-pc` 항목을 등록한다. `path`는 저장소 밖
   `%USERPROFILE%\.secrets\sangsang-share.json`의 실제 절대 경로로 지정한다.
   값 없는 틀 `{"KAKAO_JAVASCRIPT_KEY":""}`는 최초 한 번만 만든다.
   명시한 키만 생성하므로 같은 앱 이름의 다른 금고 항목은 웹 빌드 입력에 넣지 않는다.
   이후 `& "$env:LOCALAPPDATA\leeeo-bw\render-env.ps1" sangsang`을 실행한다.
   키를 읽어 출력하거나 명령에 값으로 넘기지 않는다.
   JavaScript 키는 공개 번들에서 보이는 식별자다. REST 키와 Client Secret은 넣지 않는다.
3. `frontend/mobile`에서 활성 빌드와 전용 CSP를 만든다.

   ```powershell
   flutter build web --release --dart-define=INVITATION_ORIGIN=https://invite.leeeo.app --dart-define=KAKAO_LINK_SHARE_ENABLED=true "--dart-define-from-file=$env:USERPROFILE\.secrets\sangsang-share.json"
   .\deploy\web\render-kakao-csp.ps1 -Output "$env:TEMP\sangsang-nginx-kakao.conf"
   ```

   둘 중 하나라도 없으면 버튼은 숨겨진다(플래그 기본값은 꺼짐). 키가 있어도 SDK 준비가
   실패하거나 카카오톡 내장 브라우저에서 열면 복사와 시스템 공유만 남는다.
   정책은 고정 버전의 SDK 파일(`script-src`)과
   공유 창의 제출 경로와 미로그인 사용자의 카카오 계정 이동(`form-action`)만
   추가한다. 상부상조 로그인 연동은 아니다. `connect-src`/`frame-src`는 넓히지
   않는다. 활성 빌드의 정책을 기본 설정으로 쓰지 않는다.
4. 합성 장부만 있는 격리된 HTTPS 스테이징에 활성 빌드와 CSP를 함께 놓는다.
   설정 → 앱 링크 공유 → 카카오톡 → 공유 창 열기/취소 → 테스트 계정으로 보내기 →
   받은 카드 열기까지 확인한다. 정산 공유에는 버튼이 없어야 한다.
   전송 본문에는 고정 공개 링크와 소개 문구만 있어야 한다. CSP 위반·팝업 실패,
   예상 밖 출처·장부 내용 전송, SRI 차단이 있으면 운영에 올리지 않는다.
5. 배포 전 UI/OWASP/외곽 점검을 끝낸 뒤 위 정적 배포 절차를 사용한다. 활성 CSP는
   기존 `nginx.conf`를 보존하고 공유 VM 잠금 아래 별도로 교체한다. 후보 파일은
   같은 이미지와 마운트로 `nginx -t`에 통과해야 한다. 구성 교체/재시작 후
   실제 헤더를 대조하고, 이어서 `activate.sh`로 활성 빌드를 배포한다(스크립트가
   동일 잠금을 잡으므로 바깥에서 잠금을 잡은 채 스크립트를 실행하지 않는다).
   배포 직후 주소·번들 해시·헤더와 실제 공유 창/수신 카드를 한 번 확인한다.
   실패 시 마지막 정상 정적 릴리스와 보존한 기존 nginx 설정을 함께 복원하고
   `web`을 재시작한다. 정적 스크립트의 자동 복구는 nginx 설정을 복구하지 않는다.
