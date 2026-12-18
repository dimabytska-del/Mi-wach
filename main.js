
const { app, BrowserWindow, Menu } = require('electron');

// Прибираємо верхнє меню Electron
Menu.setApplicationMenu(null);

function createWindow() {
  const win = new BrowserWindow({
    width: 1380,
    height: 900,
    minWidth: 900,
    minHeight: 650,
    title: 'Nova Watch — My Watch',
    webPreferences: {
      contextIsolation: true,
      nodeIntegration: false
    }
  });

  win.webContents.session.setPermissionRequestHandler(
    (wc, permission, callback) => {
      callback(
        ['bluetooth', 'bluetoothScanning', 'serial'].includes(permission)
      );
    }
  );

  win.loadFile('src/index.html');
}

app.whenReady().then(() => {
  createWindow();

  app.on('activate', () => {
    if (BrowserWindow.getAllWindows().length === 0) {
      createWindow();
    }
  });
});

app.on('window-all-closed', () => {
  if (process.platform !== 'darwin') {
    app.quit();
  }
});
