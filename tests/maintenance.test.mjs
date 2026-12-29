import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const read = name => readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');

test('maintenance page and brand assets are available independently of frontend', () => {
  const html = read('nginx/maintenance/index.html');
  assert.match(html, /Perabel/);
  assert.match(html, /prefers-reduced-motion/);
  for (const asset of ['logo.png', 'board.webp']) {
    assert.ok(readFileSync(new URL(`../nginx/maintenance/${asset}`, import.meta.url)).length > 0);
    assert.ok(html.includes('/_maintenance/' + asset));
  }
  assert.match(read('docker-compose.yaml'), /\.\/nginx\/maintenance:\/var\/www\/maintenance:ro/);
  assert.doesNotThrow(() => new vm.Script(html.match(/<script>([\s\S]*?)<\/script>/)[1]));
});

test('frontend error fallback preserves 503 and is isolated from API and game domains', () => {
  const config = read('nginx/templates/https.conf');
  assert.match(config, /error_page 502 503 504 =503 \/_maintenance\/index\.html;/);
  assert.match(config, /location = \/_maintenance\/index\.html\s*\{\s*internal;/);
  assert.match(config, /add_header Cache-Control "no-store" always;/);
  assert.match(config, /add_header Retry-After "15" always;/);
  assert.match(config, /if \(-f \/var\/www\/maintenance\/enabled\) \{ return 503; \}/);
  assert.match(config, /location ~ \^\/\(api\|_next\)\(\/\|\$\) \{/);
  assert.doesNotMatch(config.split('server_name api.perabel.net game.perabel.net;')[1], /maintenance/);
});
