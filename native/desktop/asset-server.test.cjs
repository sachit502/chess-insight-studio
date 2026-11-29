const { test } = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { startAssetServer } = require('./asset-server.cjs');
test('Windows loopback serves Flutter bootstrap and WASM from the packaged base path', async () => {
  const server = await startAssetServer(path.resolve(__dirname, '../../public/chess'));
  try {
    const origin = `http://127.0.0.1:${server.address().port}`;
    for (const [file, type] of [['index.html', 'text/html'], ['flutter_bootstrap.js', 'text/javascript'], ['canvaskit/canvaskit.wasm', 'application/wasm'], ['engine/stockfish-19-lite-single.wasm', 'application/wasm']]) {
      const response = await fetch(`${origin}/chess/${file}`);
      assert.equal(response.status, 200, file);
      assert.equal(response.headers.get('content-type'), type);
      assert.ok((await response.arrayBuffer()).byteLength > 100);
    }
    assert.equal((await fetch(`${origin}/chess/%2e%2e%2fpackage.json`)).status, 403);
  } finally { server.close(); }
});