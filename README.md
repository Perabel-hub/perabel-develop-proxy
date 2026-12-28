> `api.perabel.net`와 `game.perabel.net`는 모두 중앙 backend의 3001 포트로 연결합니다. 독립 게임 서버는 공개 HTTP 대상이 아닌 내부 NATS 서비스입니다.

# Perabel Nginx Gateway

기존 `.xyz` 운영 서버에서 전환하는 경우 [도메인 이전 가이드](DOMAIN-MIGRATION.md)를 먼저 따르세요.

GCP Linux VM에서 Frontend(`perabel.net`, `front.perabel.net` → `127.0.0.1:3000`, `develop.perabel.net` → `127.0.0.1:3002`) 및 Central Backend(`game.perabel.net` → `127.0.0.1:3001`)를 HTTPS로 서비스하는 독립 Nginx + Certbot 프로젝트.

## 전제 조건

- Docker Engine + Docker Compose 플러그인 설치
- 모든 도메인 A 레코드가 VM의 고정 공인 IPv4로 연결됨 (AAAA 레코드가 있다면 IPv6도 유효해야 함)
- GCP VPC 방화벽의 TCP 80/443 인바운드 허용
- 서버에서 80/443을 점유 중인 다른 Nginx/Apache/Compose 컨테이너 종료 또는 통합
- Frontend 및 Central Backend는 각각 호스트 `127.0.0.1:3000`, `127.0.0.1:3001`에서 접근 가능

## 1. 부팅 (HTTP)

```bash
docker compose config --quiet
docker compose up -d nginx
docker compose exec -T nginx nginx -t
```

Certbot webroot 확인:

```bash
mkdir -p certbot/www/.well-known/acme-challenge
echo works > certbot/www/.well-known/acme-challenge/test
curl -f http://perabel.net/.well-known/acme-challenge/test
curl -f http://api.perabel.net/.well-known/acme-challenge/test
curl -f http://front.perabel.net/.well-known/acme-challenge/test
curl -f http://game.perabel.net/.well-known/acme-challenge/test
```

네 URL 모두 `works` 가 반환되어야 합니다. 파일은 확인 후 삭제합니다.

## 2. SSL 인증서 최초 발급

`EMAIL`을 자신의 실사용 이메일로 교체하세요.

```bash
docker compose run --rm --no-deps certbot certonly \
  --webroot -w /var/www/certbot \
  --cert-name perabel-net-web \
  -d perabel.net -d front.perabel.net -d game.perabel.net -d api.perabel.net \
  --email EMAIL@example.com --agree-tos --no-eff-email --non-interactive
```

## 3. 개발 도메인 준비 및 HTTPS 활성화

기존 운영 서버는 프록시 PR 병합 전에 아래 절차를 진행합니다. 기존 HTTPS 설정을 HTTP 전용 파일로 덮어쓰지 마세요.

1. frontend 변경을 master에 병합하고 배포 성공 후 해당 master에서 develop을 생성합니다. develop 배포가 실행되지 않으면 Actions에서 develop으로 수동 실행합니다. VM에서 두 포트의 응답을 확인합니다.
2. develop.perabel.net A 레코드를 같은 VM으로 연결합니다. 개발 사이트도 공개되며 기본 API와 게임 서버는 운영과 공유합니다. 백엔드의 허용 Origin 및 로그인 콜백을 확인합니다.
3. VM의 프록시 저장소 루트에서 별도 인증서를 발급합니다. 기존 HTTP 서버가 challenge에 응답하는지 먼저 확인하세요. 실패하면 현재 80 포트 블록의 server_name에 develop.perabel.net을 추가하고 nginx -t 후 reload하세요.

```bash
curl -fsS http://127.0.0.1:3000/api/auth/session
curl -fsS http://127.0.0.1:3002/api/auth/session
mkdir -p certbot/www/.well-known/acme-challenge
echo works > certbot/www/.well-known/acme-challenge/develop-test
curl -fsS http://develop.perabel.net/.well-known/acme-challenge/develop-test
# works 확인 후
rm certbot/www/.well-known/acme-challenge/develop-test
docker compose run --rm --no-deps certbot certonly \
  --webroot -w /var/www/certbot --cert-name perabel-develop \
  -d develop.perabel.net --email EMAIL@example.com --agree-tos --non-interactive
```

4. 프록시 GitHub Actions 저장소 변수 PROXY_DIR에 VM의 프록시 master 체크아웃 절대 경로를 지정합니다. SSH 계정은 비대화식 sudo test가 가능해야 합니다. 병합하면 자동 적용됩니다. 아래는 수동 적용 및 검증 명령입니다.


```bash
./scripts/enable-https.sh
curl -I https://perabel.net
curl -I https://develop.perabel.net
curl -I https://api.perabel.net
curl -I https://front.perabel.net
curl -I https://game.perabel.net
```

백엔드가 아직 실행되지 않았다면 HTTPS는 성공해도 502가 반환될 수 있습니다.

## 4. 인증서 자동 갱신

`./scripts/renew.sh`는 기존 인증서를 `certbot renew`로 갱신하고 Nginx를 reload합니다.

```bash
# 먼저 갱신 시뮬레이션
docker compose run --rm --no-deps certbot renew --dry-run

# 매일 03:10, 15:10 (서버 시간 기준) 실행
sudo crontab -e
```

crontab에 **실제 절대 경로**를 사용해 다음 한 줄을 넣으세요.

```cron
10 3,15 * * * /absolute/path/perabel-nginx/scripts/renew.sh >> /var/log/perabel-certbot-renew.log 2>&1
```

GCP VM 시스템 시간대를 한국 시간으로 맞추려면 `sudo timedatectl set-timezone Asia/Seoul`.

## 다른 서비스가 Docker에 있는 경우

Nginx는 `network_mode: host`라 VM host의 포트에 접근할 수 있습니다. Docker 컨테이너를 `127.0.0.1:3000:3000`, `127.0.0.1:3001:3001`처럼 호스트 루프백에 publish하고, 각 앱은 컨테이너 안에서 `0.0.0.0`로 listen해야 합니다.

## 기존 Nginx 운영 시 주의

동일 VM에서 기존 Nginx가 80/443을 점유한다면 중지 전 `api.perabel.net`용 `server` 블록과 인증서 경로를 이 Nginx에 이관해야 API가 계속 작동합니다. 기존 API 인증서를 중복 발급하지 말고 인증서 저장 경로 및 갱신 절차를 점검하세요.

## 운영 명령

```bash
docker compose ps
docker compose logs -f nginx
docker compose exec nginx nginx -t
docker compose exec nginx nginx -s reload
docker compose restart nginx
docker compose run --rm --no-deps certbot certificates
sudo ss -lntp | grep -E ':(80|443|3000|3001)\\b'
```
