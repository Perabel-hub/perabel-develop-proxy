> `api.perabel.net`와 `game.perabel.net`는 모두 중앙 backend의 3001 포트로 연결합니다. 독립 게임 서버는 공개 HTTP 대상이 아닌 내부 NATS 서비스입니다.

# Perabel Nginx Gateway

기존 `.xyz` 운영 서버에서 전환하는 경우 [도메인 이전 가이드](DOMAIN-MIGRATION.md)를 먼저 따르세요.

GCP Linux VM에서 Frontend(`perabel.net` → `127.0.0.1:3000`) 및 Central Backend(`game.perabel.net` → `127.0.0.1:3001`)를 HTTPS로 서비스하는 독립 Nginx + Certbot 프로젝트.

## 자동 배포

- `develop`에 병합하면 `develop.perabel.net` 설정을 서버에 적용합니다(`scripts/enable-develop.sh`).
- `master`에 병합하면 운영 게이트웨이 설정을 적용합니다(`scripts/deploy-gateway.sh`). 새 설정을 먼저 검사하고, 실패하면 이전 파일로 되돌립니다. 이전 파일은 서버의 `~/.perabel-gateway-backup`에 남습니다.
- 인증서, `develop.conf`, `profile-cdn.conf`, 점검 플래그(`nginx/maintenance/enabled`)는 건드리지 않습니다.
- 두 배포 작업은 같은 VM의 `perabel.net`으로 SSH 접속합니다. Actions Secrets에 VM 계정명 `GCP_USER`와 개인 키 `GCP_SSH_KEY`를 설정합니다. 서버 키 교체 시 GCP 콘솔에서 공개 키를 확인한 뒤 `.github/gateway_known_hosts`를 갱신합니다.
- 배포 후 Actions 러너가 해당 환경의 공개 세션 API와 Socket.IO 연결을 검사합니다.

| 브랜치 | 웹 도메인과 VM 포트 | 게임 연결과 VM 포트 | 앱 배치 |
| --- | --- | --- | --- |
| master | perabel.net → 3000 | game.perabel.net → 3001 | ~/frontend, ~/backend 및 형제 게임 저장소 |
| develop | develop.perabel.net → 3100 | 같은 도메인의 /socket.io/ → 3101 | ~/perabel-develop 아래 전용 체크아웃과 Compose 프로젝트 perabel-develop |

개발 도메인의 A 레코드는 운영 도메인과 같은 VM을 가리켜야 합니다. 백엔드 develop 워크플로가 전용 MongoDB 볼륨, NATS 및 ~/.config/perabel/develop.env를 준비합니다. 개발 게이트웨이 워크플로는 별도 인증서 perabel-develop을 발급하고 공유 Nginx의 개발 가상 호스트를 설치합니다.

## 전제 조건

- Docker Engine + Docker Compose 플러그인 설치
- `perabel.net`, `front.perabel.net`, `api.perabel.net`, `game.perabel.net`의 A 레코드가 VM의 고정 공인 IPv4로 연결됨 (AAAA 레코드가 있다면 IPv6도 유효해야 함)
- GCP VPC 방화벽의 TCP 80/443 인바운드 허용
- 서버에서 80/443을 점유 중인 다른 Nginx/Apache/Compose 컨테이너 종료 또는 통합
- Frontend 및 Central Backend는 각각 호스트 `127.0.0.1:3000`, `127.0.0.1:3001`에서 접근 가능

## 1. 부팅 (HTTP)

인증서가 없는 새 서버에서만 실행합니다. 저장소의 기본 설정은 HTTPS이므로, 먼저 80 포트 전용 설정으로 바꿔야 Nginx가 시작됩니다.

```bash
cp nginx/templates/http.conf nginx/conf.d/perabel.conf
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
docker compose run --rm --no-deps certbot certonly --renew-with-new-domains \
  --webroot -w /var/www/certbot \
  --cert-name perabel-net-web \
  -d perabel.net -d front.perabel.net -d game.perabel.net -d api.perabel.net \
  --email EMAIL@example.com --agree-tos --no-eff-email --non-interactive
```

## 3. HTTPS 활성화

```bash
./scripts/enable-https.sh
curl -I https://perabel.net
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
