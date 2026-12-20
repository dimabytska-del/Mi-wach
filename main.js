
const {
  app,
  BrowserWindow,
  Menu,
  dialog,
  ipcMain,
  Tray,
  shell
} = require('electron');

const http = require('http');
const fs = require('fs');
const path = require('path');
const crypto = require('node:crypto');
const { fetchLatest, findUpdate } = require('./release');
const ICON = path.join(__dirname, 'build', 'icon.ico');
app.setAppUserModelId('ua.dima.miwach');

Menu.setApplicationMenu(null);

let server = null;
let serverPort = 0;
let windowRef = null;
let tray = null;
let background = false;
let quitting = false;
let closeAllowed = false;
let closePending = false;
let updateTimer = null;
let checking = false;
let notifiedVersion = '';
let writes = Promise.resolve();
const origin = () => `http://127.0.0.1:${serverPort}`;
function serial(work) {
  const next = writes.then(work);
  writes = next.catch(() => {});
  return next;
}

const DATA_FILE = () =>
  path.join(app.getPath('userData'), 'my-watch-data.json');

const BACKUP_VERSION = 1;
const MAX_DATA_SIZE = 50 * 1024 * 1024;

function isTrustedSender(event) {
  try {
    const url = new URL(event.senderFrame.url);
    return !!windowRef && event.sender === windowRef.webContents &&
      event.senderFrame === event.sender.mainFrame && url.origin === origin();
  } catch {
    return false;
  }
}

function checkData(data) {
  if (!data || typeof data !== 'object' || Array.isArray(data)) {
    throw new Error('Неправильний формат даних.');
  }

  if (data.version !== 1 || !Array.isArray(data.models) ||
      !data.appMemory || typeof data.appMemory !== 'object' || Array.isArray(data.appMemory) ||
      !data.settings || typeof data.settings !== 'object' || Array.isArray(data.settings) ||
      !Array.isArray(data.userFiles) || !['uk','en'].includes(data.language)) {
    throw new Error('Непідтримувана структура даних My Watch.');
  }
  if (data.appMemory.editor) checkEditor(data.appMemory.editor);
  const text = JSON.stringify(data);

  if (Buffer.byteLength(text, 'utf8') > MAX_DATA_SIZE + 4096) {
    throw new Error('Дані завеликі для збереження.');
  }

  return data;
}

function checkEditor(p) {
  const validSize = n => Number.isInteger(n) && n >= 64 && n <= 1000;
  const validImage = v => typeof v === 'string' && /^data:image\/(png|jpeg|webp);base64,/i.test(v);
  if (!p || p.version !== 3 || !validSize(p.width) || !validSize(p.height) ||
      !/^#[0-9a-f]{6}$/i.test(p.bg) || typeof p.model !== 'string' ||
      (p.bgImg != null && !validImage(p.bgImg)) || !Array.isArray(p.els) || p.els.length > 1000 ||
      p.els.some(e => !e || !['image','clock','date','battery','text'].includes(e.type) ||
        typeof e.name !== 'string' || typeof e.text !== 'string' || typeof e.bold !== 'boolean' ||
        !Number.isFinite(e.x) || !Number.isFinite(e.y) || !Number.isFinite(e.size) || e.size <= 0 ||
        !/^#[0-9a-f]{6}$/i.test(e.color) || (e.type === 'image' && !validImage(e.src)))) {
    throw new Error('Пошкоджені дані редактора.');
  }
  return p;
}
async function readLimited(file) {
  if ((await fs.promises.stat(file)).size > MAX_DATA_SIZE + 4096) throw new Error('Файл завеликий.');
  return fs.promises.readFile(file, 'utf8');
}
async function readData() {
  try {
    const text = await readLimited(DATA_FILE());
    return checkData(JSON.parse(text));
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
  const temporaryFile = file + '.' + crypto.randomUUID() + '.tmp';

  await fs.promises.mkdir(path.dirname(file), {
    recursive: true
  });

  try {
    await fs.promises.writeFile(temporaryFile, JSON.stringify(data), {encoding:'utf8', flag:'wx'});
    await fs.promises.rename(temporaryFile, file);
  } finally {
    await fs.promises.rm(temporaryFile, {force:true}).catch(() => {});
  }

  return true;
}

// Installer writes this one-time choice only after the new program is installed.
// Never remove old personal data without a verified copy, even when starting fresh.
async function applyInstallMigration() {
  const marker = path.join(app.getPath('appData'), 'My Watch Setup', 'migration-choice.txt');
  let choice;
  try {
    if ((await fs.promises.stat(marker)).size > 32) throw new Error('Неправильний файл вибору перенесення.');
    choice = (await fs.promises.readFile(marker, 'utf8')).trim();
  } catch (error) {
    if (error.code === 'ENOENT') return null;
    throw error;
  }
  if (!['reuse','fresh'].includes(choice)) throw new Error('Невідомий вибір перенесення.');
  const current = DATA_FILE();
  const exists = async file => {
    try { return (await fs.promises.stat(file)).isFile(); }
    catch (error) { if (error.code === 'ENOENT') return false; throw error; }
  };
  if (choice === 'reuse' && !(await exists(current))) {
    // Older builds used either the package name or the product name for userData.
    const candidates = ['My Watch','mi-wach'].map(name =>
      path.join(app.getPath('appData'), name, 'my-watch-data.json'));
    for (const candidate of candidates) {
      if (path.resolve(candidate).toLowerCase() === path.resolve(current).toLowerCase()) continue;
      if (!(await exists(candidate))) continue;
      const data = checkData(JSON.parse(await readLimited(candidate)));
      await writeData(data);
      break;
    }
  } else if (choice === 'fresh' && await exists(current)) {
    if ((await fs.promises.stat(current)).size > MAX_DATA_SIZE + 4096) throw new Error('Дані завеликі для безпечного перенесення.');
    const bytes = await fs.promises.readFile(current);
    const folder = path.join(app.getPath('appData'), 'My Watch Backups');
    await fs.promises.mkdir(folder, {recursive:true});
    const id = crypto.randomUUID();
    const backup = path.join(folder, 'Before-fresh-' + id + '.json');
    // Use the original bytes for verification, rather than normalizing the JSON.
    await fs.promises.copyFile(current, backup, fs.constants.COPYFILE_EXCL);
    const copied = await fs.promises.readFile(backup);
    if (!copied.equals(bytes) || !(await fs.promises.readFile(current)).equals(copied)) {
      throw new Error('Не вдалося перевірити резервну копію. Дані залишено без змін.');
    }
    // A rename preserves the original and does not erase it. The new primary
    // file will only be created when the editor saves its fresh state.
    await fs.promises.rename(current, path.join(path.dirname(current), 'my-watch-data.previous-' + id + '.json'));
  }
  await fs.promises.unlink(marker);
  return choice;
}

function makeBackup(data) {
  return JSON.stringify({app:'My Watch', backupVersion:BACKUP_VERSION, createdAt:new Date().toISOString(), data});
}
async function safetyBackup(data) {
  const folder = path.join(app.getPath('appData'), 'My Watch Backups');
  await fs.promises.mkdir(folder, {recursive:true});
  const file = path.join(folder, 'My-Watch-' + Date.now() + '-' + crypto.randomUUID() + '.json');
  const content = makeBackup(checkData(data));
  await fs.promises.writeFile(file, content, {encoding:'utf8', flag:'wx'});
  if (await readLimited(file) !== content) throw new Error('Не вдалося перевірити резервну копію.');
  return file;
}
function showWindow() {
  if (!windowRef) createWindow();
  else {
    if (windowRef.isMinimized()) windowRef.restore();
    windowRef.show();
    windowRef.focus();
  }
}
function message(options) {
  return windowRef && windowRef.isVisible() ? dialog.showMessageBox(windowRef, options) : dialog.showMessageBox(options);
}
function refreshTray() {
  if (!background) {
    if (tray) { tray.destroy(); tray = null; }
    return;
  }
  if (!tray) {
    tray = new Tray(ICON);
    tray.setToolTip('My Watch — перевірка оновлень');
    tray.on('double-click', showWindow);
  }
  tray.setContextMenu(Menu.buildFromTemplate([
    {label:'Відкрити My Watch', click: showWindow},
    {label:'Перевірити оновлення', click: () => checkUpdates(true)},
    {label:'Зупинити фонову перевірку', click: async () => {
      try { await setBackground(false); showWindow(); }
      catch (err) { dialog.showErrorBox('My Watch', err.message); }
    }},
    {label:'Вийти повністю', click: () => app.quit()}
  ]));
}
async function setBackground(enabled) {
  await serial(async () => {
    const data = await readData();
    data.settings.backgroundUpdates = enabled;
    await writeData(data);
  });
  background = enabled;
  refreshTray();
  if (windowRef) windowRef.webContents.send('mywatch:background-changed', enabled);
}
async function flushEditor() {
  if (!windowRef || windowRef.webContents.isLoading()) return false;
  try { return await windowRef.webContents.executeJavaScript('window.flushMyWatch ? window.flushMyWatch() : false') === true; }
  catch { return false; }
}
async function checkUpdates(manual = false) {
  if (checking) {
    if (manual) await message({type:'info',message:'Перевірка оновлень уже триває.'});
    return;
  }
  checking = true;
  let interactive = manual;
  try {
    const release = await fetchLatest();
    const update = findUpdate(release, app.getVersion());
    if (!update) {
      if (manual) await message({type:'info',title:'My Watch Update',message:release ? 'Новішої стабільної версії з інсталятором немає.' : 'Опублікованого релізу GitHub не знайдено.'});
      return;
    }
    if (!manual && notifiedVersion === update.version) return;
    notifiedVersion = update.version;
    const answer = await message({
      type:'question',title:'My Watch Update',message:'Доступна версія ' + update.version,
      detail:'Зараз: ' + app.getVersion() + '. Перед завантаженням збережемо і перевіримо резервну копію даних редактора. Інсталятор відкриєш вручну з офіційної сторінки GitHub. Не вимикай захист Windows.',
      buttons:['Пізніше','Зберегти копію та відкрити реліз'],defaultId:0,cancelId:0,noLink:true
    });
    if (answer.response !== 1) return;
    interactive = true;
    if (!await flushEditor()) throw new Error('Не вдалося зберегти стан редактора. Оновлення скасовано.');
    const backup = await serial(async () => safetyBackup(await readData()));
    const next = await message({type:'info',title:'Резервна копія створена',message:'Копія перевірена.',detail:backup + '\nЗакрий My Watch (також у системному треї) перед запуском інсталятора. Особисті файли поза програмою не переміщуються.',buttons:['Скасувати','Відкрити GitHub'],cancelId:0,defaultId:0,noLink:true});
    if (next.response === 1) {
      await shell.openExternal(update.url);
      app.quit();
    }
  } catch (error) {
    if (interactive) await message({type:'warning',title:'My Watch Update',message:'Не вдалося перевірити або підготувати оновлення.',detail:error.message});
    else console.warn('Update check:', error.message);
  } finally { checking = false; }
}
ipcMain.handle('mywatch:update-check', async event => {
  if (isTrustedSender(event)) await checkUpdates(true);
});
ipcMain.handle('mywatch:background', async (event, enabled) => {
  if (!isTrustedSender(event) || typeof enabled !== 'boolean') return false;
  if (enabled && !background) {
    const answer = await message({
      type:'question',title:'Фонові оновлення',message:'Перевіряти оновлення після закриття вікна?',
      detail:'My Watch залишиться в системному треї і перевірятиме GitHub раз на 30 хвилин. Це використовує пам’ять, інтернет і трохи заряду. Повністю вийти або зупинити перевірку можна через трей. Автозапуск Windows не вмикається.',
      buttons:['Ні','Дозволити'],defaultId:0,cancelId:0,noLink:true
    });
    if (answer.response !== 1) return background;
  }
  try { await setBackground(enabled); }
  catch (err) { dialog.showErrorBox('My Watch', err.message); }
  return background;
});

// Зберігання даних програми
ipcMain.handle('mywatch:load-data', async (event) => {
  if (!isTrustedSender(event)) return null;

  try {
    return await serial(readData);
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
    checkEditor(data);
    await serial(async () => {
      const current = await readData();
      current.appMemory.editor = data;
      await writeData(current);
    });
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
    const data = await serial(readData);
    const backup = makeBackup(data);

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
      backup,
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
    const text = await readLimited(result.filePaths[0]);

    if (Buffer.byteLength(text, 'utf8') > MAX_DATA_SIZE + 4096) {
      throw new Error('Файл завеликий.');
    }

    const parsed = JSON.parse(text);
    const backup = parsed?.app === 'My Watch' && parsed.backupVersion === BACKUP_VERSION
      ? parsed : {data:parsed};
    checkData(backup.data);

    const confirmation = await dialog.showMessageBox(win, {
      type: 'question',
      title: 'Відновлення даних',
      message: 'Замінити поточні дані даними з резервної копії?',
      detail: 'Поточні дані буде збережено в окрему резервну копію перед відновленням. Фонову перевірку вимкнено до нової згоди.',
      buttons: ['Скасувати', 'Відновити'],
      defaultId: 0,
      cancelId: 0,
      noLink: true
    });

    if (confirmation.response !== 1) return false;

    await serial(async () => {
      await safetyBackup(await readData());
      backup.data.settings.backgroundUpdates = false;
      await writeData(backup.data);
    });
    background = false;
    refreshTray();
    return backup.data;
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
      res.setHeader('Content-Security-Policy', "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data: blob:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'");
      res.setHeader('X-Content-Type-Options', 'nosniff');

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
    icon: ICON,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true
    }
  });

  windowRef = win;
  win.webContents.setWindowOpenHandler(() => ({action:'deny'}));
  win.webContents.on('will-navigate', (event, url) => { if (url !== origin() + '/') event.preventDefault(); });
  const ses = win.webContents.session;

  ses.setPermissionCheckHandler((webContents, permission) => {
    return webContents === win.webContents && permission === 'bluetooth';
  });

  ses.setPermissionRequestHandler(
    (webContents, permission, callback) => {
      callback(webContents === win.webContents && permission === 'bluetooth');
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

  win.on('close', event => {
    if (closeAllowed) return;
    event.preventDefault();
    if (closePending) return;
    closePending = true;
    (async () => {
      const saved = await flushEditor();
      if (!saved) {
        const answer = await message({type:'warning',message:'Стан редактора не збережено. Все одно закрити?',buttons:['Ні','Закрити'],cancelId:0,defaultId:0});
        if (answer.response !== 1) { quitting = false; return; }
      }
      if (background && !quitting) { win.hide(); return; }
      closeAllowed = true;
      win.close();
      if (quitting) app.quit();
    })().catch(err => dialog.showErrorBox('My Watch',err.message)).finally(() => { closePending = false; });
  });
  win.on('closed', () => { windowRef = null; closeAllowed = false; if (scanTimer) clearTimeout(scanTimer); });
  win.loadURL(origin() + '/');
}

if (!app.requestSingleInstanceLock()) {
  app.quit();
} else {
  app.on('second-instance', (_event, argv) => {
    if (!app.isReady() || !serverPort) return;
    showWindow();
    if (argv.includes('--check-update')) void checkUpdates(true);
  });
  app.whenReady().then(async () => {
    try {
      await applyInstallMigration();
      await startLocalServer();
      try { background = (await readData()).settings.backgroundUpdates === true; }
      catch (error) { console.warn('Saved settings unavailable:', error.message); }
      createWindow();
      refreshTray();
      windowRef.webContents.once('did-finish-load', () => {
        setTimeout(() => checkUpdates(process.argv.includes('--check-update')), 1200);
      });
      updateTimer = setInterval(() => {
        if (windowRef && (windowRef.isVisible() || background)) void checkUpdates();
      }, 30 * 60 * 1000);
      app.on('activate', showWindow);
    } catch (error) {
      dialog.showErrorBox('Nova Watch','Не вдалося запустити програму або перенести дані. Старі дані не видалено: ' + error.message);
      app.quit();
    }
  });
  app.on('before-quit', event => {
    quitting = true;
    if (windowRef && !closeAllowed) {
      event.preventDefault();
      windowRef.close();
      return;
    }
    if (updateTimer) clearInterval(updateTimer);
    if (tray) tray.destroy();
    if (server) server.close();
  });
  app.on('window-all-closed', () => app.quit());
}
