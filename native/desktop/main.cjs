const { app, BrowserWindow, protocol, net, session } = require('electron');
const path = require('path');
const { pathToFileURL } = require('url');
protocol.registerSchemesAsPrivileged([{ scheme: 'app', privileges: { standard: true, secure: true, supportFetchAPI: true, corsEnabled: true } }]);
app.whenReady().then(() => {
  // lichess only answers game exports for clients that identify themselves.
  session.defaultSession.setUserAgent('ChessLens/1.0 (chess game review app; +https://id-preview--f027b269-9720-4a1e-b238-303d73961aff.lovable.app) Chrome/120.0.0.0 Safari/537.36');
  const root = path.join(__dirname, 'web');
  protocol.handle('app', (req) => {
    const u = new URL(req.url);
    let p = decodeURIComponent(u.pathname);
    // Same-origin engine proxy: stockfish.online sends no CORS headers.
    if (p === '/api/public/engine') {
      return net.fetch('https://stockfish.online/api/s/v2.php' + u.search);
    }
    if (p === '/api/public/lichess-games') {
      const user = u.searchParams.get('user') || '';
      return net.fetch(
        `https://lichess.org/api/games/user/${encodeURIComponent(user)}?max=20&pgnInJson=true&opening=true`,
        { headers: { Accept: 'application/x-ndjson', 'User-Agent': session.defaultSession.getUserAgent() } },
      );
    }
    if (p.startsWith('/chess/')) p = p.slice(6);
    if (p === '/' || p === '') p = '/index.html';
    return net.fetch(pathToFileURL(path.join(root, p)).toString());
  });
  const win = new BrowserWindow({
    width: 1360, height: 860, minWidth: 900, minHeight: 640,
    backgroundColor: '#161512', title: 'ChessLens',
    titleBarStyle: 'hidden',
    titleBarOverlay: { color: '#0F0E0C', symbolColor: '#ffffff', height: 36 },
    autoHideMenuBar: true,
  });
  win.loadURL('app://chesslens/index.html');
});
app.on('window-all-closed', () => app.quit());
