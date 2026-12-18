// Al Ittefaq Kanta — Windows weighbridge app (Electron shell).
// The whole weighbridge UI lives in renderer/index.html, which also runs
// standalone in a browser as the preview version.
'use strict';
const { app, BrowserWindow, Menu } = require('electron');
const path = require('node:path');

function createWindow() {
  const win = new BrowserWindow({
    width: 1280,
    height: 860,
    minWidth: 980,
    minHeight: 640,
    title: 'Al Ittefaq Kanta — الاتفاق کانٹا',
    backgroundColor: '#0b3d2e',
    autoHideMenuBar: true,
    webPreferences: {
      contextIsolation: true,
      nodeIntegration: false,
      // Serial scale (USB/COM) via Web Serial where the scale supports it.
      // Manual weight entry always works; see Settings in the app.
      sandbox: true,
    },
  });
  Menu.setApplicationMenu(null);
  win.loadFile(path.join(__dirname, 'renderer', 'index.html'));
  // Allow Web Serial device picker for the weighbridge scale indicator.
  win.webContents.session.on('select-serial-port', (event, portList, _wc, callback) => {
    event.preventDefault();
    callback(portList.length ? portList[0].portId : '');
  });
  win.webContents.session.setPermissionCheckHandler(
    (_wc, permission) => permission === 'serial');
  win.webContents.session.setDevicePermissionHandler(
    details => details.deviceType === 'serial');
}

app.whenReady().then(() => {
  createWindow();
  app.on('activate', () => {
    if (BrowserWindow.getAllWindows().length === 0) createWindow();
  });
});
app.on('window-all-closed', () => {
  if (process.platform !== 'darwin') app.quit();
});
