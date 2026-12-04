const { app, BrowserWindow, dialog } = require('electron');
const path = require('path');
const { startAssetServer } = require('./asset-server.cjs');
let server;
// A fixed origin preserves SharedPreferences web storage across app restarts.
const PORT = 47831;
if (!app.requestSingleInstanceLock()) app.quit();
app.whenReady().then(async () => {
  server = await startAssetServer(path.join(__dirname, 'web'), fetch, PORT);
  const win = new BrowserWindow({
    width: 1360, height: 860, minWidth: 900, minHeight: 640,
    backgroundColor: '#161512', title: 'ChessLens',
    icon: path.join(__dirname, 'chesslens.ico'),
    titleBarStyle: 'hidden',
    titleBarOverlay: { color: '#0F0E0C', symbolColor: '#ffffff', height: 36 },
    autoHideMenuBar: true,
    webPreferences: { nodeIntegration: false, contextIsolation: true, sandbox: true },
  });
  app.on('second-instance', () => { if (win.isMinimized()) win.restore(); win.focus(); });
  win.webContents.on('render-process-gone', () => {
    dialog.showMessageBox(win, {type: 'error', message: 'The chess view stopped. Your saved games are kept.', buttons: ['Reopen', 'Close']}).then(({response}) => { if (response === 0) win.reload(); else win.close(); });
  });
  win.webContents.on('did-fail-load', (_, code, reason) => {
    if (code !== -3) dialog.showErrorBox('ChessLens could not open', reason);
  });
  await win.loadURL(`http://127.0.0.1:${server.address().port}/chess/index.html`);
}).catch(error => dialog.showErrorBox('ChessLens could not start', error.message));
app.on('before-quit', () => server?.close());
app.on('window-all-closed', () => app.quit());
