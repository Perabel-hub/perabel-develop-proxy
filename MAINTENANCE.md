# Perabel 점검 화면

프론트엔드와 별개로 Nginx가 제공하는 정적 화면이다. 기존 Perabel 로고와 오목판
텍스처를 복사하여 외부 이미지 CDN, Next.js, 백엔드 없이 표시할 수 있다.

## 최초 적용 (GCP VM)

기존 HTTPS 인증서가 발급되어 있고, 서버의 작업 트리에 개별 변경이 없는지 먼저 확인한다.
기존 프록시 설정과 비교한 뒤 유지보수 파일이 마운트되도록 Nginx를 재생성하고
HTTPS 템플릿을 활성화한다.

```bash
cd ~/perabel-develop-proxy
docker compose config --quiet
docker compose up -d nginx
bash scripts/enable-https.sh
docker compose exec -T nginx nginx -t
```

## 점검 전환

```bash
# 시작 (Nginx reload 불필요)
touch nginx/maintenance/enabled
# 복구/검증이 끝나면 종료
rm -f nginx/maintenance/enabled
```

프론트엔드 문서 요청은 점검 중 HTTP 503과 Retry-After 헤더를 받는다.
수동 모드가 아니더라도 프론트엔드 502/503/504 시 점검 화면으로 대체된다.
API와 Next.js 리소스는 기존 프록시 응답을 유지하며 API/game 도메인은 변경하지 않는다.
15초마다 로비에 GET 요청을 보내 정상화되면 로비로 이동한다. 기존 게임 진행 상태의
유지 또는 백엔드 준비 상태 확인은 별도 구현이 필요하다.

배포 워크플로에서 위 시작/종료 명령을 호출할 수 있다. 배포 실패 시 자동으로
플래그를 제거하지 말고 정상 복구 확인 후 종료한다. 이번 변경에는 자동 배포 연동을
포함하지 않는다.

로컬 디자인 미리보기: `nginx/maintenance/index.html`을 브라우저에서 열 수 있다.
