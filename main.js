
const {
  app,
  BrowserWindow,
  Menu,
  dialog
} = require('electron');

const http = require('http');
const fs = require('fs');
const path = require('path');

Menu.setApplicationMenu(null);

let server = null;
let serverPort = 0;

function startLocalServer() {
  return new Promise((resolve, reject) => {
    const htmlPath = path.join(__dirname, 'src', 'index.html');

    server = http.createServer((req, res) => {
      if (req.url !== '/' && req.url !== '/index.html') {
        res.writeHead(404);
        res.end('Not found');
        return;
      }

      res.setHeader('Content-Type', 'text/html; charset=utf-8');
      res.setHeader('Cache-Control', 'no-store');
      res.setHeader('Permissions-Policy', 'bluetooth=(self)');

      fs.createReadStream(htmlPath)
        .on('error', () => {
          res.writeHead(500);
          res.end('Не вдалося відкрити редактор.');
        })
        .pipe(res);
    });

    server.once('error', reject);

    server.listen(0, '127.0.0.1', () => {
      serverPort = server.address().port;
      resolve();
    });
  });
}

function createWindow() {
  const win = new BrowserWindow({
    width: 1380,
    height: 900,
    minWidth: 900,
    minHeight: 650,
    title: 'Nova Watch — My Watch',
    icon: path.join(__dirname, 'build', 'icon.ico'),
    webPreferences: {
      contextIsolation: true,
      nodeIntegration: false
    }
  });

  const ses = win.webContents.session;

  ses.setPermissionCheckHandler((webContents, permission) => {
    return permission === 'bluetooth';
  });

  ses.setPermissionRequestHandler(
    (webContents, permission, callback) => {
      callback(permission === 'bluetooth');
    }
  );

  // Вибір Bluetooth-пристрою
  let scanTimer = null;
  let latestDevices = [];
  let activeCallback = null;
  let chooserOpen = false;

  win.webContents.on(
    'select-bluetooth-device',
    (event, devices, callback) => {
      event.preventDefault();

      latestDevices = devices;
      activeCallback = callback;

      if (scanTimer || chooserOpen) return;

      scanTimer = setTimeout(async () => {
        scanTimer = null;

        const found = latestDevices.slice(0, 8);
        const finish = activeCallback;

        activeCallback = null;

        if (!finish) return;

        if (found.length === 0) {
          finish('');
          return;
        }

        chooserOpen = true;

        const names = found.map((device, index) => {
          return device.deviceName || `Пристрій ${index + 1}`;
        });

        const buttons = [...names, 'Скасувати'];

        try {
          const result = await dialog.showMessageBox(win, {
            type: 'question',
            title: 'Nova Watch — Bluetooth',
            message: 'Вибери свій годинник або браслет:',
            buttons,
            cancelId: buttons.length - 1,
            defaultId: 0,
            noLink: true
          });

          if (result.response >= 0 &&
              result.response < found.length) {
            finish(found[result.response].deviceId);
          } else {
            finish('');
          }
        } catch (error) {
          finish('');
        } finally {
          chooserOpen = false;
        }
      }, 4000);
    }
  );

  win.loadURL(`http://127.0.0.1:${serverPort}/`);
}

app.whenReady().then(async () => {
  try {
    await startLocalServer();
    createWindow();

    app.on('activate', () => {
      if (BrowserWindow.getAllWindows().length === 0) {
        createWindow();
      }
    });
  } catch (error) {
    dialog.showErrorBox(
      'Nova Watch',
      'Не вдалося запустити локальний сервер: ' + error.message
    );
    app.quit();
  }
});

app.on('before-quit', () => {
  if (server) server.close();
});

app.on('window-all-closed', () => {
  if (process.platform !== 'darwin') {
    app.quit();
  }
});
