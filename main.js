
const {
  app,
  BrowserWindow,
  Menu,
  dialog,
  ipcMain
} = require('electron');

const http = require('http');
const fs = require('fs');
const path = require('path');

Menu.setApplicationMenu(null);

let server = null;
let serverPort = 0;

const DATA_FILE = () =>
  path.join(app.getPath('userData'), 'my-watch-data.json');

const BACKUP_VERSION = 1;
const MAX_DATA_SIZE = 50 * 1024 * 1024;

function isTrustedSender(event) {
  try {
    const url = new URL(event.senderFrame.url);
    return url.hostname === '127.0.0.1';
  } catch {
    return false;
  }
}

function checkData(data) {
  if (!data || typeof data !== 'object' || Array.isArray(data)) {
    throw new Error('Неправильний формат даних.');
  }

  const text = JSON.stringify(data);

  if (Buffer.byteLength(text, 'utf8') > MAX_DATA_SIZE) {
    throw new Error('Дані завеликі для збереження.');
  }

  return data;
}

async function readData() {
  try {
    const text = await fs.promises.readFile(DATA_FILE(), 'utf8');
    return JSON.parse(text);
  } catch (error) {
    if (error.code === 'ENOENT') {
      return {
        version: 1,
        models: [],
        appMemory: {},
        language: 'uk',
        settings: {},
        userFiles: []
      };
    }

    throw error;
  }
}

async function writeData(data) {
  checkData(data);

  const file = DATA_FILE();
  const temporaryFile = file + '.tmp';

  await fs.promises.mkdir(path.dirname(file), {
    recursive: true
  });

  await fs.promises.writeFile(
    temporaryFile,
    JSON.stringify(data, null, 2),
    'utf8'
  );

  await fs.promises.rename(temporaryFile, file);

  return true;
}

// Зберігання даних програми
ipcMain.handle('mywatch:load-data', async (event) => {
  if (!isTrustedSender(event)) return null;

  try {
    return await readData();
  } catch (error) {
    dialog.showErrorBox(
      'My Watch',
      'Не вдалося прочитати дані: ' + error.message
    );
    return null;
  }
});

ipcMain.handle('mywatch:save-data', async (event, data) => {
  if (!isTrustedSender(event)) return false;

  try {
    await writeData(data);
    return true;
  } catch (error) {
    dialog.showErrorBox(
      'My Watch',
      'Не вдалося зберегти дані: ' + error.message
    );
    return false;
  }
});

// Експорт резервної копії
ipcMain.handle('mywatch:export-backup', async (event) => {
  if (!isTrustedSender(event)) return false;

  const win = BrowserWindow.fromWebContents(event.sender);

  try {
    const data = await readData();

    const backup = {
      app: 'My Watch',
      backupVersion: BACKUP_VERSION,
      createdAt: new Date().toISOString(),
      data
    };

    const result = await dialog.showSaveDialog(win, {
      title: 'Зберегти резервну копію My Watch',
      defaultPath: 'My-Watch-Backup.json',
      filters: [
        { name: 'Резервна копія My Watch', extensions: ['json'] }
      ]
    });

    if (result.canceled || !result.filePath) return false;

    await fs.promises.writeFile(
      result.filePath,
      JSON.stringify(backup, null, 2),
      'utf8'
    );

    return true;
  } catch (error) {
    dialog.showErrorBox(
      'My Watch',
      'Не вдалося створити копію: ' + error.message
    );
    return false;
  }
});

// Імпорт резервної копії
ipcMain.handle('mywatch:import-backup', async (event) => {
  if (!isTrustedSender(event)) return false;

  const win = BrowserWindow.fromWebContents(event.sender);

  const result = await dialog.showOpenDialog(win, {
    title: 'Вибрати резервну копію My Watch',
    properties: ['openFile'],
    filters: [
      { name: 'Резервна копія My Watch', extensions: ['json'] }
    ]
  });

  if (result.canceled || !result.filePaths.length) return false;

  try {
    const text = await fs.promises.readFile(
      result.filePaths[0],
      'utf8'
    );

    if (Buffer.byteLength(text, 'utf8') > MAX_DATA_SIZE) {
      throw new Error('Файл завеликий.');
    }

    const backup = JSON.parse(text);

    if (
      backup.app !== 'My Watch' ||
      backup.backupVersion !== BACKUP_VERSION ||
      !backup.data
    ) {
      throw new Error('Це не резервна копія My Watch.');
    }

    checkData(backup.data);

    const confirmation = await dialog.showMessageBox(win, {
      type: 'question',
      title: 'Відновлення даних',
      message: 'Замінити поточні дані даними з резервної копії?',
      detail: 'Перед продовженням переконайся, що маєш копію поточних даних.',
      buttons: ['Скасувати', 'Відновити'],
      defaultId: 0,
      cancelId: 0,
      noLink: true
    });

    if (confirmation.response !== 1) return false;

    await writeData(backup.data);

    return true;
  } catch (error) {
    dialog.showErrorBox(
      'My Watch',
      'Не вдалося відновити дані: ' + error.message
    );
    return false;
  }
});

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
      preload: path.join(__dirname, 'preload.js'),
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

          if (
            result.response >= 0 &&
            result.response < found.length
          ) {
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
