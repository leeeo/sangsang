# 상부상조 청첩장 웹 파일럿

**운영은 승인된 초대제 파일럿으로만 제공한다.** 장부 호스트는 `sangsang.leeeo.app`에 둔다. 청첩장은
`invite.leeeo.app`에만 둔다. 다중 앱 방문자 수집기를 건너뛰고 지금 터널에서
전용 loopback 서비스로 직접 보내면 링크 경로·리퍼러·IP가 우리 수집기에 들어가지 않는다.
새 호스트를 처음 붙이거나 되돌릴 때만 아래의 전용 터널 스크립트를 사용한다.

## 운영 담당자 준비

1. 신고·삭제 대응자와 연락처, 개인정보 문구, CDN 처리/로그 보유·삭제 경계를 승인한다.
   파일럿은 2~3팀부터. 공개 외부 URL을 받지 않고 운영자가 필요 시 신고된 ID를 확인하여 내린다.
2. 배포용 VM 용량·충돌(특히 `127.0.0.1:18796`)·이미지 보안 및 아키텍처를 확인한다.
   `~/apps/sangsang-invite/`에 이 디렉터리만 복사한다. `bash prepare-vm.sh`가
   공유 VM 잠금 아래 빌드를 수행하며 전체 이미지의 Trivy Critical/High가 모두 0이어야 한다.
   검사한 동일 이미지로만 `docker compose up -d --no-build` 한다. 최초는 `ALLOW_PUBLISH=0`.
   `invitation_data` 볼륨은 민감 자료: 기존 스냅샷·오프사이트 백업 및 로그 수집에서 제외하고 확인한다.
3. `leeeo-invitation-prune.service`와 `.timer`를 VM 사용자 systemd에 설치하고 타이머를 활성화한다.
   매시 15분 실행한다. 만료 즉시 HTML/사진 열람이 차단되고, 실제 삭제는 다음 정상 예약 실행에서 한다.
   실패 감시는 비식별 상태/종료 코드만 남긴다. `/health`는 프로세스만 확인한다.
4. **도메인과 터널을 변경할 별도 승인 후**에만 `bash ~/apps/sangsang/tunnel-invite.sh apply`로
   실제 VM 구성의 마지막 `http_status:404` 위에 아래 호스트를 추가한다. 스크립트는 기존 전체 호스트의
   HTTP 코드가 재시작 60초 후에도 같은지 확인하고, 불일치하면 한 번 더 60초 기다린 뒤 판정한다.
   비교가 통과한 뒤에만 `tunnel route dns leeeo-vm invite.leeeo.app`으로 DNS를 추가한다.
   Cloudflare에서 호스트 전체 캐시 우회(HTML·미디어 포함) 및 HTTP→HTTPS를 확인하고,
   쿼리·경로·접근 토큰이 분석/로그/알림에 남지 않도록 운영 설정을 확인한다.

   ```yaml
   - hostname: invite.leeeo.app
     service: http://127.0.0.1:18796
   ```

5. `frontend/mobile/deploy/web/DEPLOY.md`의 정적 앱 배포 전에 기존 `nginx.conf`의
   **모든 `connect-src`** 목록에 `https://invite.leeeo.app` 하나만 넣어 `nginx -t` 후 반영한다.
   `flutter build web --release --no-pub --dart-define=INVITATION_ORIGIN=https://invite.leeeo.app`
   로 배포판을 빌드하고 기존 활성화 절차를 따른다. 카카오 키는 없어도 된다. APK/AAB는 만들지 않는다.
6. 새 호스트에서 CORS, HTTPS, 주요 헤더, 미등록 경로 404, Cache-Status, 미승인 발행 실패,
   운영 프록시의 비밀/본문 미기록, 온전한 사진 만료·삭제, DNS/기존 앱 정상 동작까지 확인한다.
   선행 조건이 모두 맞으면 `docker compose -f compose.yaml -f compose.open.yaml up -d --no-build invitation`
   으로 검사한 이미지의 초대 발행만 활성화한 뒤, 운영자가 비공개
   터미널에서 `docker compose exec -T invitation python3 app.py issue`로 발행 코드를 발급한다.
   14일 이내 1장 발행. 실제 코드/삭제 자격을 CI, 산출물, 채팅 로그 등에 넣지 않는다.
   합성 1건을 먼저 확인하고 제거한 뒤, 합의한 부부에게만 발급한다.

## 운영·되돌리기

- 새 발행만 닫을 때: `docker compose -f compose.yaml up -d --no-build --force-recreate invitation`.
  기존 열람·만료·삭제·정리 타이머는 유지한다.
- 신고/기기 상실의 경우: 소유 및 신고 정책 확인 후 `docker compose exec -T invitation python3 app.py revoke <id>`.
  삭제된 페이지/사진의 공개 재조회 실패를 확인한다. 브라우저나 채팅에 전달된 사본은 회수할 수 없다.
- 웹 에디터만 복원할 때: 기존 앱 문서대로 이전 `html`을 복원하고 앱 컨테이너만 재시작.
  새 발행은 닫고 기존 부부 삭제는 안내/운영자가 처리한다.
- 새 호스트를 중단할 때: 새 코드를 발급하지 않고 후속 공지를 거친 뒤 승인 절차로 라우트만 회수한다.
  이번 CNAME만 제거하고 `bash ~/apps/sangsang/tunnel-invite.sh rollback`을 실행한다.
  기존 앱·장부·별도 볼륨을 삭제하지 않는다. 공유 자료는 보존 목적으로 재백업하지 않는다.
- 앱은 `REMOTE_ADDR`만 보고 클라이언트 제출 헤더를 신뢰하지 않는다. 터널/NAT 환경에서
  모든 방문자가 공유 게이트웨이 한도(분당 발행/삭제 12, 열람·자산 240)를 공유할 수 있다.
  너무 낮으면 운영 측 합성 확인 후 조정한다. 다수 팀 개방은 별도 검토한다.
