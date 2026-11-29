const { app, BrowserWindow, protocol, net } = require('electron');
const path = require('path');
const { pathToFileURL } = require('url');
protocol.registerSchemesAsPrivileged([{ scheme: 'app', privileges: { standard: true, secure: true, supportFetchAPI: true, corsEnabled: true } }]);
app.whenReady().then(() => {
  const root = path.join(__dirname, 'web');
  protocol.handle('app', (req) => {
    let p = decodeURIComponent(new URL(req.url).pathname);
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
