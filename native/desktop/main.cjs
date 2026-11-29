const { app, BrowserWindow, dialog } = require('electron');
const path = require('path');
const { startAssetServer } = require('./asset-server.cjs');
let server;
app.whenReady().then(async () => {
  server = await startAssetServer(path.join(__dirname, 'web'));
  const win = new BrowserWindow({
    width: 1360, height: 860, minWidth: 900, minHeight: 640,
    backgroundColor: '#161512', title: 'ChessLens',
    titleBarStyle: 'hidden',
    titleBarOverlay: { color: '#0F0E0C', symbolColor: '#ffffff', height: 36 },
    autoHideMenuBar: true,
    webPreferences: { nodeIntegration: false, contextIsolation: true, sandbox: true },
  });
  win.webContents.on('did-fail-load', (_, code, reason) => {
    if (code !== -3) dialog.showErrorBox('ChessLens could not open', reason);
  });
  await win.loadURL(`http://127.0.0.1:${server.address().port}/chess/index.html`);
}).catch(error => dialog.showErrorBox('ChessLens could not start', error.message));
app.on('before-quit', () => server?.close());
app.on('window-all-closed', () => app.quit());
