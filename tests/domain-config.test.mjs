import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const read = name => readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
const mainHosts = 'perabel.net front.perabel.net game.perabel.net api.perabel.net';

test('HTTP and HTTPS configurations expose the four new web certificate domains and ACME challenge', () => {
  for (const name of ['nginx/conf.d/perabel.conf', 'nginx/templates/http.conf', 'nginx/templates/https.conf']) {
    const config = read(name);
    assert.ok(config.includes(`server_name ${mainHosts};`));
    assert.ok(config.includes('location ^~ /.well-known/acme-challenge/'));
    assert.ok(!config.includes('perabel.xyz'));
  }
});

test('apex preserves the path at the canonical frontend and API/game use the central backend', () => {
  const config = read('nginx/templates/https.conf');
  assert.equal(read('nginx/conf.d/perabel.conf'), config);
  assert.ok(!config.includes('https://front.perabel.net'));
  const block = host => config.split('server_name ' + host + ';')[1].split('\n}')[0];
  assert.ok(block('perabel.net').includes('proxy_pass http://127.0.0.1:3000;'));
  assert.ok(block('front.perabel.net').includes('return 302 https://perabel.net$request_uri$legacy_suffix;'));
  assert.match(config, /server_name api\.perabel\.net game\.perabel\.net;[\s\S]*?proxy_pass http:\/\/127\.0\.0\.1:3001;/);
  assert.equal((config.match(/ssl_certificate\s+\/etc\/letsencrypt\/live\/perabel-net-web\/fullchain\.pem;/g) || []).length, 3);
  assert.ok(read('scripts/enable-https.sh').includes('live/perabel-net-web/fullchain.pem'));
});

test('profile CDN uses its isolated new certificate and backend image route', () => {
  const config = read('nginx/templates/profile-cdn-https.conf');
  assert.match(read('nginx/templates/profile-cdn-http.conf'), /server_name cdn\.perabel\.net;/);
  assert.match(config, /server_name cdn\.perabel\.net;/);
  assert.match(config, /ssl_certificate\s+\/etc\/letsencrypt\/live\/perabel-net-profile-cdn\/fullchain\.pem;/);
  assert.match(config, /location \/profiles\/ \{[\s\S]*?proxy_pass http:\/\/127\.0\.0\.1:3001;/);
  assert.ok(read('scripts/enable-profile-cdn.sh').includes('live/perabel-net-profile-cdn/fullchain.pem'));
});
