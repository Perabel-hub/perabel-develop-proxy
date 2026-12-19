# perabel.xyz → perabel.net 운영 전환

공개 주소는 `front.perabel.net` (웹), `api.perabel.net` (인증/API), `game.perabel.net` (Socket.IO), `cdn.perabel.net` (프로필 이미지, 선택)입니다. `perabel.net`은 경로와 쿼리를 유지하면서 `front.perabel.net`으로 301 이동합니다. 내부 NATS, 게임 서버, MongoDB 및 GCS 버킷/객체 키는 변경하지 않습니다.

## 1. DNS 및 Google OAuth 준비

- 도메인 DNS 관리 화면에서 `@`, `front`, `api`, `game`의 A 레코드를 **같은 GCP VM 고정 외부 IPv4**로 설정합니다. CDN 사용 시 `cdn`도 추가합니다. VM에서 TCP 80/443이 열려 있는지 확인합니다. IPv6가 구성되지 않았다면 새 도메인에 AAAA를 추가하지 않습니다.
- Google Auth Platform의 기존 웹 OAuth 클라이언트에 `https://front.perabel.net/api/auth/callback`을 승인된 리디렉션 URI로 추가합니다. 승인된 JavaScript 원본을 사용 중이면 `https://front.perabel.net`을 추가하고, Branding의 승인된 도메인에도 `perabel.net`을 등록/인증합니다. 기존 클라이언트 ID와 시크릿은 유지합니다. 전환이 완료되기 전 기존 URI를 삭제하지 않습니다.
- GitHub Actions의 `GCP_HOST`가 이전 도메인이라면 VM 고정 IP 또는 새 호스트 이름으로 수정합니다. IP 변경 시 SSH 호스트 키를 별도로 확인합니다.

## 2. 전환 전 백업 및 저장소 갱신

서비스 중단이 가능한 점검 시간에 진행합니다. 운영 VM에 SSH로 접속한 후 현재 프록시 설정, backend/frontend `.env`를 **비공개 권한으로** 백업합니다. 운영 Nginx 설정은 `enable-https.sh`가 추적 파일을 변경하므로, 갱신 시 충돌하면 백업 후 해당 생성 설정만 복원하여 `git pull --ff-only`를 진행합니다. 다른 운영 변경을 덮어쓰지 않습니다.

세 저장소를 현재 upstream에서 갱신합니다. 로컬 `.env`는 Git에 포함되지 않으므로 운영 VM에서도 아래 설정을 별도로 변경해야 합니다.

현재 프록시 저장소는 `main`을 사용하지만 기존 배포 workflow는 `master`와 `~/backend`를 대상으로 하고 있습니다. 이 이전 작업에서는 프록시 push만으로 운영 Nginx가 반영된다고 가정하지 않고 아래의 수동 절차로 적용합니다.

## 3. 인증서 발급과 Nginx 전환

`~/perabel-develop-proxy`에서 실행합니다. 새 인증서 이름을 사용하여 기존 인증서는 건드리지 않습니다. 새 DNS가 VM에 전파되기 전에는 실행하지 않습니다.

```bash
cd ~/perabel-develop-proxy
cp nginx/templates/http.conf nginx/conf.d/perabel.conf
docker compose up -d nginx
docker compose exec -T nginx nginx -t
docker compose exec -T nginx nginx -s reload
mkdir -p certbot/www/.well-known/acme-challenge
echo works > certbot/www/.well-known/acme-challenge/migration-test
for host in perabel.net front.perabel.net api.perabel.net game.perabel.net; do
  curl -fsS "http://$host/.well-known/acme-challenge/migration-test" || break
done
```

네 주소 모두 `works`가 반환되는지 확인한 후 본인의 이메일을 입력해 인증서를 발급합니다.

```bash
docker compose run --rm --no-deps certbot certonly \
  --webroot -w /var/www/certbot --cert-name perabel-net-web \
  -d perabel.net -d front.perabel.net -d api.perabel.net -d game.perabel.net \
  --email YOUR_EMAIL --agree-tos --non-interactive
bash scripts/enable-https.sh
```

CDN이 필요하면 [PROFILE-CDN.md](PROFILE-CDN.md)에 따라 별도 인증서를 발급합니다. CDN HTTPS 검증 이후에만 이미지 주소를 CDN으로 바꿉니다.

## 4. 운영 환경 변수 변경 및 재빌드

`~/backend/.env`에서 해당 항목을 변경합니다. 다른 CORS 허용 출처와 로컬 callback이 필요하면 유지합니다.

```dotenv
FRONTEND_ORIGINS=http://localhost:3000,http://127.0.0.1:3000,https://front.perabel.net
GOOGLE_REDIRECT_URI=https://front.perabel.net/api/auth/callback
PROFILE_IMAGE_BASE_URL=https://api.perabel.net
```

`GOOGLE_REDIRECT_URIS`를 사용 중이라면 거기에 남은 이전 도메인도 제거 또는 교체합니다. CDN 준비 이후에는 `PROFILE_IMAGE_BASE_URL=https://cdn.perabel.net`을 사용할 수 있습니다. GCS 버킷 이름 자체에 이전 도메인이 포함되더라도 변경하지 않습니다.

`~/frontend/.env` (또는 compose에 명시적으로 지정하는 env 파일)에서는 다음을 변경합니다.

```dotenv
APP_ORIGIN=https://front.perabel.net
NEXT_PUBLIC_PERABEL_SERVER_URL=https://game.perabel.net
AUTH_API_URL=https://api.perabel.net
```

```bash
cd ~/backend
docker compose up -d --build backend
cd ~/frontend
docker compose up -d --build
```

`NEXT_PUBLIC_PERABEL_SERVER_URL`은 브라우저 번들에 빌드 시 포함되므로 단순 재시작이 아닌 이미지 재빌드가 필요합니다.

## 5. 검증 및 후속 조치

```bash
curl -I https://perabel.net
curl -I https://front.perabel.net
curl -i 'https://game.perabel.net/socket.io/?EIO=4&transport=polling'
curl -i -X OPTIONS https://api.perabel.net/ -H 'Origin: https://front.perabel.net' -H 'Access-Control-Request-Method: GET'
```

- 루트 주소의 Location, 각 호스트의 TLS, Socket.IO 핸드셰이크, CORS 허용 헤더, Google 실제 로그인, 방 생성/재입장, 이미지 업로드/표시를 확인합니다.
- 기존 도메인의 사이트 쿠키는 새 도메인으로 이전되지 않으므로 사용자가 한 번 다시 로그인해야 합니다. DB 계정과 게임 데이터는 유지합니다.
- 기존 `.xyz` 도메인 HTTP→HTTPS/새 주소 리디렉션을 유지하려면 도메인 소유와 유효 인증서가 필요한 별도 이전 vhost를 운영합니다. 기본 새 설정은 이전 도메인을 서비스하지 않습니다.
- 기존 인증서를 더 이상 사용하지 않는 것이 확인된 뒤 Certbot에서 이전 인증서를 정리하고 `docker compose run --rm --no-deps certbot renew --dry-run`을 확인합니다.
- Search Console 새 도메인 등록, 외부 링크/북마크/광고 설정도 사용하는 경우 변경합니다.
- 실패하면 백업한 Nginx 설정 및 환경 변수를 복원하고 `nginx -t`/reload와 앱 이미지 재빌드를 수행합니다. 이전 도메인/DNS/인증서/OAuth 설정은 전환 검증 전 삭제하지 않습니다.
