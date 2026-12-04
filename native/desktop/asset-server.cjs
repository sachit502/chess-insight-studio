const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const types = { '.html': 'text/html', '.js': 'text/javascript', '.wasm': 'application/wasm', '.json': 'application/json', '.png': 'image/png', '.svg': 'image/svg+xml', '.woff2': 'font/woff2', '.ttf': 'font/ttf' };

// A normal loopback origin supports Flutter CanvasKit and Stockfish workers;
// custom app:// origins are not consistently supported by these loaders.
function startAssetServer(root, upstreamFetch = fetch, port = 0) {
  const server = http.createServer(async (req, res) => {
    try {
      const url = new URL(req.url, 'http://localhost');
      if (url.pathname === '/api/public/engine' || url.pathname === '/api/public/lichess-games') {
        const engine = url.pathname.endsWith('/engine');
        const user = url.searchParams.get('user') || '';
        if (!engine && !/^[A-Za-z0-9_.-]{1,30}$/.test(user)) { res.writeHead(400).end(); return; }
        const target = engine ? 'https://stockfish.online/api/s/v2.php' + url.search : `https://lichess.org/api/games/user/${encodeURIComponent(user)}?max=20&pgnInJson=true&opening=true`;
        const response = await upstreamFetch(target, { headers: { Accept: engine ? 'application/json' : 'application/x-ndjson', 'User-Agent': 'ChessLens/1.0' }, signal: AbortSignal.timeout(25000) });
        res.writeHead(response.status, { 'Content-Type': response.headers.get('content-type') || 'application/json' });
        res.end(Buffer.from(await response.arrayBuffer())); return;
      }
      let name = decodeURIComponent(url.pathname);
      if (name === '/') name = '/chess/index.html';
      if (!name.startsWith('/chess/')) { res.writeHead(404).end(); return; }
      const file = path.resolve(root, name.slice(7));
      if (!file.startsWith(path.resolve(root) + path.sep)) { res.writeHead(403).end(); return; }
      const data = await fs.promises.readFile(file);
      res.writeHead(200, { 'Content-Type': types[path.extname(file)] || 'application/octet-stream', 'Cache-Control': 'no-store' });
      res.end(data);
    } catch (error) { res.writeHead(error.code === 'ENOENT' ? 404 : 502).end(); }
  });
  return new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(port, '127.0.0.1', () => resolve(server));
  });
}
module.exports = { startAssetServer };