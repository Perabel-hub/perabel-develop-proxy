# 프로필 이미지 도메인 연결 (GCS)

기존 VM에서 Nginx를 사용해 이미지 요청만 중앙 Backend에 전달합니다. GCS는 공개하지 않고 Compute Engine 서비스 계정으로 접근합니다. 별도 Cloud CDN/로드밸런서가 필요하지 않습니다.

1. GCP Cloud Storage에 전역 고유 이름의 Standard 버킷을 생성합니다. 서울 리전 VM이라면 asia-northeast3를 선택합니다. 균일한 버킷 수준 액세스 및 공개 액세스 방지를 활성화합니다.
2. VM에 연결된 서비스 계정을 확인합니다. 버킷 IAM에 해당 계정의 Storage Object User (roles/storage.objectUser)를 부여합니다. VM 액세스 범위는 cloud-platform 또는 스토리지 읽기/쓰기 가능 범위여야 합니다. 범위 변경은 VM 중지가 필요할 수 있습니다. 키 JSON 파일은 생성하지 않습니다.
3. Backend .env에 GCS_PROFILE_BUCKET=실제버킷이름, PROFILE_IMAGE_BASE_URL=https://api.perabel.net 를 설정하고 배포합니다. 먼저 기존 API 도메인으로 업로드/조회가 되는지 확인합니다.
4. 도메인 DNS에 cdn (A 레코드) → 기존 VM 외부 고정 IPv4를 설정합니다. 실제 사용 도메인이 다르면 아래 두 템플릿의 server_name 및 명령어의 도메인도 변경합니다.
5. DNS 확인 후 VM의 perabel-develop-proxy 저장소에서 실행합니다.

```bash
bash scripts/enable-profile-cdn.sh http
docker compose run --rm --no-deps certbot certonly --webroot -w /var/www/certbot --cert-name perabel-net-profile-cdn -d cdn.perabel.net --email YOUR_EMAIL --agree-tos --non-interactive
bash scripts/enable-profile-cdn.sh https
curl -I https://cdn.perabel.net/
```

루트는 404가 정상입니다. 사이트의 실제 프로필 이미지 URL에 curl -I 를 실행해 Content-Type: image/webp 및 Cache-Control을 확인합니다. 두 번 조회 시 X-Cache-Status: HIT를 확인할 수 있습니다 (캐시 가능한 성공 응답).

6. Backend .env의 PROFILE_IMAGE_BASE_URL=https://cdn.perabel.net로 변경 후 Backend를 재시작합니다. DB의 객체 키는 변경하지 않습니다. 동일 계정으로 다른 브라우저에서 로그인해 사진을 확인합니다. 기존 renew.sh로 인증서를 갱신합니다.

사진 이미지는 공개 프로필로 제공되며, GCS 직접 조회 및 버킷 목록 조회는 외부에 공개하지 않습니다. 기존 사진 변경/삭제 후 브라우저와 Nginx에 최장 약 1시간 캐시가 남을 수 있습니다. GCS soft delete 설정에 따라 삭제한 객체의 보존 비용이 발생할 수 있습니다. 모든 객체에 수명 규칙을 적용하면 현재 사용 중인 이미지도 삭제될 수 있으니 주의합니다.
