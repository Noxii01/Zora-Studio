'use strict';

const { app, BrowserWindow, Menu, dialog, shell, session, ipcMain } = require('electron');
const { autoUpdater } = require('electron-updater');
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');

// ---------------------------------------------------------------------------
// Offline static server for the compiled Flutter desktop workspace.
// The app never talks to the internet: everything is served from this bundle.
// ---------------------------------------------------------------------------
const ROOT = path.join(__dirname, 'pc_web');

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.wasm': 'application/wasm',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.webp': 'image/webp',
  '.gif': 'image/gif',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.ttf': 'font/ttf',
  '.otf': 'font/otf',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
  '.bin': 'application/octet-stream',
  '.dat': 'application/octet-stream',
  '.map': 'application/json; charset=utf-8',
};

// Web storage (localStorage / IndexedDB) is keyed by origin, so the local
// server must keep the same port between launches — otherwise saved presets,
// drafts, My Photos and settings would vanish on every restart.
const PREFERRED_PORT = 47831;

function listenOn(server, port) {
  return new Promise((resolve, reject) => {
    const onError = (err) => {
      server.removeListener('listening', onListening);
      reject(err);
    };
    const onListening = () => {
      server.removeListener('error', onError);
      resolve();
    };
    server.once('error', onError);
    server.once('listening', onListening);
    server.listen(port, '127.0.0.1');
  });
}

async function startServer() {
  const server = http.createServer((req, res) => {
      let rel;
      try {
        const url = new URL(req.url || '/', 'http://127.0.0.1');
        rel = decodeURIComponent(url.pathname);
      } catch (_) {
        res.writeHead(400);
        res.end('Bad request');
        return;
      }
      if (rel === '/' || rel === '') rel = '/index.html';
      const file = path.normalize(path.join(ROOT, rel));
      if (file !== ROOT && !file.startsWith(ROOT + path.sep)) {
        res.writeHead(403);
        res.end('Forbidden');
        return;
      }
      fs.stat(file, (err, stat) => {
        if (err || !stat.isFile()) {
          res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
          res.end('Not found');
          return;
        }
        const ext = path.extname(file).toLowerCase();
        const noCache = ext === '.html' || ext === '.js' || ext === '.json' || ext === '.wasm';
        res.writeHead(200, {
          'Content-Type': MIME[ext] || 'application/octet-stream',
          'Content-Length': stat.size,
          'Cache-Control': noCache ? 'no-cache' : 'public, max-age=3600',
          'X-Content-Type-Options': 'nosniff',
        });
        fs.createReadStream(file)
          .on('error', () => res.destroy())
          .pipe(res);
      });
  });
  for (let p = PREFERRED_PORT; p < PREFERRED_PORT + 20; p++) {
    try {
      await listenOn(server, p);
      return server;
    } catch (_) {
      // Port busy: try the next one so the app still starts.
    }
  }
  await listenOn(server, 0);
  return server;
}

// ---------------------------------------------------------------------------
// Window
// ---------------------------------------------------------------------------
let mainWindow = null;
let staticServer = null;
let allowClose = false;
let closePending = false;
let closeWatchdog = null;

function clearCloseWatchdog() {
  if (closeWatchdog) {
    clearTimeout(closeWatchdog);
    closeWatchdog = null;
  }
}

function forceClose() {
  clearCloseWatchdog();
  allowClose = true;
  closePending = false;
  try {
    session.defaultSession.flushStorageData();
  } catch (_) {}
  if (mainWindow) {
    mainWindow.close();
  } else {
    app.quit();
  }
}

// The renderer acknowledges receipt when its own handler took over (it either
// shows the save dialog or closes right away). From then on the renderer owns
// the flow; if nothing acknowledges (renderer hung / crashed) force-close.
ipcMain.on('zora:close-ack', () => {
  if (closePending) {
    closePending = false;
    clearCloseWatchdog();
  }
});

// The renderer decides whether there is unsaved work: it shows the
// save / export / keep-as-draft dialog and then asks to close for real.
ipcMain.on('zora:close-now', () => {
  forceClose();
});

// ---------------------------------------------------------------------------
// Automatic updates (electron-updater + GitHub Releases)
// The app checks the public GitHub release feed for a newer version, downloads
// the installer in the background and installs it on request or on quit.
// ---------------------------------------------------------------------------
// The check starts as soon as the window is ready so a new release is offered
// right at launch ("what's new" + Install now / Later).
const UPDATE_CHECK_DELAY_MS = 350;
let updateState = {
  status: 'idle', // idle | checking | downloading | downloaded | up-to-date | error | unsupported
  currentVersion: app.getVersion(),
  latestVersion: '',
  percent: 0,
  message: '', // short error code for the UI: not-found | network | download | unknown
  notes: '', // cleaned "what's new" text from the release feed
  manual: false,
};
let updateCheckInFlight = false;
let updateReady = false;
let updateInitialized = false;
let updateTimer = null;

// Release notes arrive as GitHub atom HTML; turn them into short plain text
// for the update card (bullets kept, markup removed, length capped).
function cleanReleaseNotes(info) {
  let raw = info && info.releaseNotes;
  if (Array.isArray(raw)) raw = raw.map((n) => (n && n.note) || '').join('\n');
  if (typeof raw !== 'string') return '';
  const decode = (s) =>
    s
      .replace(/&nbsp;/gi, ' ')
      .replace(/&lt;/gi, '<')
      .replace(/&gt;/gi, '>')
      .replace(/&quot;/gi, '"')
      .replace(/&#0?39;|&apos;/gi, "'")
      .replace(/&amp;/gi, '&');
  let text = decode(raw)
    .replace(/\r\n/g, '\n')
    .replace(/<\s*br\s*\/?>/gi, '\n')
    .replace(/<li[^>]*>/gi, '\n• ')
    .replace(/<\/(p|li|h[1-6]|div|ul|ol)>/gi, '\n')
    .replace(/<[^>]+>/g, '');
  text = decode(text)
    .replace(/^#{1,6}\s*/gm, '')
    .replace(/^\s*[-*]\s+/gm, '• ')
    .replace(/\*\*([^*]+)\*\*/g, '$1')
    .replace(/`([^`]+)`/g, '$1')
    .replace(/\[([^\]]+)\]\([^)]+\)/g, '$1');
  text = text
    .split('\n')
    .map((l) => l.replace(/[ \t]+/g, ' ').trim())
    .join('\n')
    .replace(/\n{3,}/g, '\n\n')
    .trim();
  if (text.length > 600) text = `${text.slice(0, 597).trimEnd()}…`;
  return text;
}

// Never forward raw HttpError stacks/headers to the interface — collapse them
// into a short code the Flutter dialog translates and explains calmly.
function updateErrorCode(err, duringDownload) {
  if (duringDownload) return 'download';
  const raw = String((err && (err.stack || err.message)) || err || '');
  if (/latest\.yml|releases\/download|latest version/i.test(raw) && /\b404\b|not found/i.test(raw)) {
    return 'not-found';
  }
  if (/ENOTFOUND|ECONNREFUSED|ECONNRESET|ETIMEDOUT|EAI_AGAIN|ENETUNREACH|getaddrinfo|net::ERR|ERR_INTERNET|socket hang up|network/i.test(raw)) {
    return 'network';
  }
  if (/\b404\b|not found/i.test(raw) && /HttpError|status code 404/i.test(raw)) return 'not-found';
  return 'unknown';
}

function setUpdateState(patch) {
  updateState = { ...updateState, ...patch, currentVersion: app.getVersion() };
  if (mainWindow && !mainWindow.isDestroyed()) {
    try {
      mainWindow.webContents.send('zora:update-state', updateState);
    } catch (_) {}
  }
}

function isPortableBuild() {
  return Boolean(process.env.PORTABLE_EXECUTABLE_DIR || process.env.PORTABLE_EXECUTABLE_FILE);
}

function setupAutoUpdater() {
  if (updateInitialized) return;
  updateInitialized = true;
  if (!app.isPackaged || isPortableBuild()) {
    setUpdateState({
      status: 'unsupported',
      message: app.isPackaged
        ? 'Automatic updates are available in the installed version.'
        : 'Automatic updates are available in the installed desktop build.',
      manual: false,
    });
    return;
  }
  autoUpdater.autoDownload = true;
  autoUpdater.autoInstallOnAppQuit = true;
  autoUpdater.allowPrerelease = false;

  autoUpdater.on('checking-for-update', () => {
    updateCheckInFlight = true;
    if (!updateReady) setUpdateState({ status: 'checking', percent: 0, message: '' });
  });
  autoUpdater.on('update-available', (info) => {
    updateCheckInFlight = false;
    updateReady = false;
    setUpdateState({
      status: 'downloading',
      latestVersion: (info && info.version) || '',
      percent: 0,
      message: '',
      notes: cleanReleaseNotes(info),
    });
  });
  autoUpdater.on('download-progress', (progress) => {
    const pct = Number(progress && progress.percent);
    setUpdateState({
      status: 'downloading',
      percent: Number.isFinite(pct) ? Math.max(0, Math.min(100, pct)) : updateState.percent,
      message: '',
    });
  });
  autoUpdater.on('update-downloaded', (info) => {
    updateCheckInFlight = false;
    updateReady = true;
    const notes = cleanReleaseNotes(info);
    setUpdateState({
      status: 'downloaded',
      latestVersion: (info && info.version) || updateState.latestVersion,
      percent: 100,
      message: '',
      notes: notes || updateState.notes,
    });
  });
  autoUpdater.on('update-not-available', () => {
    updateCheckInFlight = false;
    updateReady = false;
    setUpdateState({ status: 'up-to-date', percent: 100, latestVersion: '', message: '', notes: '' });
  });
  autoUpdater.on('error', (err) => {
    const duringDownload = updateState.status === 'downloading';
    updateCheckInFlight = false;
    console.warn('[zora:updates]', err && (err.stack || err.message || err));
    setUpdateState({
      status: 'error',
      percent: 0,
      message: updateErrorCode(err, duringDownload),
    });
  });
}

async function checkForUpdates(manual) {
  if (!app.isPackaged || isPortableBuild()) {
    setUpdateState({ status: 'unsupported', manual: false });
    return;
  }
  if (updateState.status === 'downloaded') {
    if (manual) setUpdateState({ status: 'downloaded', percent: 100, manual: true });
    return;
  }
  if (updateCheckInFlight || updateState.status === 'checking' || updateState.status === 'downloading') return;
  updateCheckInFlight = true;
  setUpdateState({ status: 'checking', percent: 0, message: '', latestVersion: '', notes: '', manual: Boolean(manual) });
  try {
    await autoUpdater.checkForUpdates();
  } catch (err) {
    updateCheckInFlight = false;
    console.warn('[zora:updates]', err && (err.stack || err.message || err));
    setUpdateState({
      status: 'error',
      percent: 0,
      message: updateErrorCode(err, false),
    });
  }
}

ipcMain.on('zora:update-state-get', (event) => {
  event.returnValue = updateState;
});

ipcMain.on('zora:update-check', () => {
  checkForUpdates(true);
});

ipcMain.on('zora:update-install', () => {
  if (updateState.status !== 'downloaded') return;
  // The user explicitly chose "Restart & install": let the window close
  // without the unsaved-edits guard, flush local storage and hand over to
  // the downloaded installer (which restarts the app after updating).
  allowClose = true;
  closePending = false;
  clearCloseWatchdog();
  try {
    session.defaultSession.flushStorageData();
  } catch (_) {}
  try {
    autoUpdater.quitAndInstall(true, true);
  } catch (_) {
    allowClose = false;
  }
});

async function createWindow() {
  staticServer = await startServer();
  const { port } = staticServer.address();
  const origin = `http://127.0.0.1:${port}`;

  Menu.setApplicationMenu(null);

  mainWindow = new BrowserWindow({
    width: 1480,
    height: 920,
    minWidth: 1120,
    minHeight: 700,
    show: false,
    title: 'Zora Studio',
    backgroundColor: '#111214',
    autoHideMenuBar: true,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true,
      spellcheck: false,
      backgroundThrottling: false,
    },
  });

  // Intercept the window close so unsaved edits are never silently lost.
  mainWindow.on('close', (event) => {
    if (allowClose) return;
    event.preventDefault();
    if (closePending) return;
    const wc = mainWindow && mainWindow.webContents;
    if (!wc || wc.isDestroyed() || wc.isLoading()) {
      allowClose = true;
      if (mainWindow) mainWindow.close();
      return;
    }
    closePending = true;
    wc.send('zora:close-requested');
    clearCloseWatchdog();
    closeWatchdog = setTimeout(() => {
      if (closePending && !allowClose) forceClose();
    }, 2500);
  });

  mainWindow.once('ready-to-show', () => {
    if (mainWindow) {
      mainWindow.show();
      mainWindow.focus();
    }
  });

  // Only this local bundle may ever load; anything else goes to the browser.
  mainWindow.webContents.on('will-navigate', (event, url) => {
    if (!url.startsWith(origin + '/')) {
      event.preventDefault();
      if (/^https?:/i.test(url)) shell.openExternal(url);
    }
  });
  mainWindow.webContents.setWindowOpenHandler(({ url }) => {
    if (/^https?:/i.test(url)) shell.openExternal(url);
    return { action: 'deny' };
  });

  // Exports go through the native "Save as" dialog, so photographers choose
  // exactly where the finished JPEG/PNG lands.
  session.defaultSession.on('will-download', (event, item) => {
    const suggested = item.getFilename();
    const ext = path.extname(suggested).toLowerCase();
    const filters =
      ext === '.png'
        ? [{ name: 'PNG image', extensions: ['png'] }]
        : [{ name: 'JPEG image', extensions: ['jpg', 'jpeg'] }];
    let defaultDir = app.getPath('pictures');
    try {
      if (!fs.existsSync(defaultDir)) defaultDir = app.getPath('documents');
    } catch (_) {
      defaultDir = app.getPath('documents');
    }
    const target = dialog.showSaveDialogSync(mainWindow, {
      title: 'Save exported photo',
      defaultPath: path.join(defaultDir, suggested),
      filters: [...filters, { name: 'All files', extensions: ['*'] }],
      properties: ['createDirectory', 'showOverwriteConfirmation'],
    });
    if (target) {
      item.setSavePath(target);
    } else {
      item.cancel();
    }
  });

  // Batch export: pick a destination folder once, then write every finished
  // file there (the renderer sends base64 so no temporary files are needed).
  let exportFolder = null;
  ipcMain.on('zora:export-folder', (event) => {
    try {
      const picked = dialog.showOpenDialogSync(mainWindow, {
        title: 'Choose export folder',
        defaultPath: exportFolder || app.getPath('pictures') || app.getPath('documents'),
        properties: ['openDirectory', 'createDirectory'],
      });
      exportFolder = picked && picked.length ? picked[0] : null;
    } catch (_) {
      exportFolder = null;
    }
    event.returnValue = exportFolder;
  });
  ipcMain.on('zora:export-file', (event, name, base64, subfolder) => {
    try {
      if (!exportFolder || typeof name !== 'string' || typeof base64 !== 'string') {
        event.returnValue = false;
        return;
      }
      // Optional export subfolder: sanitised to a single safe path segment and
      // created on demand inside the chosen destination folder.
      let targetDir = exportFolder;
      if (typeof subfolder === 'string' && subfolder.trim()) {
        const seg = path.basename(subfolder.trim()).replace(/[<>:"/\\|?*\x00-\x1f]/g, '_');
        if (seg && seg !== '.' && seg !== '..') {
          targetDir = path.join(exportFolder, seg);
          fs.mkdirSync(targetDir, { recursive: true });
        }
      }
      const safe = path.basename(name).replace(/[<>:"/\\|?*\x00-\x1f]/g, '_') || 'export.jpg';
      fs.writeFileSync(path.join(targetDir, safe), Buffer.from(base64, 'base64'));
      event.returnValue = true;
    } catch (_) {
      event.returnValue = false;
    }
  });

  // The workspace needs no device permissions at all.
  try {
    session.defaultSession.setPermissionRequestHandler((_wc, _permission, callback) => callback(false));
  } catch (_) {}

  await mainWindow.loadURL(origin + '/');

  mainWindow.on('closed', () => {
    clearCloseWatchdog();
    mainWindow = null;
    if (staticServer) {
      staticServer.close();
      staticServer = null;
    }
  });
}

app.setName('Zora Studio');

if (!app.requestSingleInstanceLock()) {
  app.quit();
} else {
  app.on('second-instance', () => {
    if (mainWindow) {
      if (mainWindow.isMinimized()) mainWindow.restore();
      mainWindow.show();
      mainWindow.focus();
    }
  });

  app.whenReady().then(() => {
    app.setAppUserModelId('com.zora.studio');
    setupAutoUpdater();
    createWindow()
      .then(() => {
        if (updateState.status === 'unsupported') return;
        updateTimer = setTimeout(() => {
          checkForUpdates(false);
        }, UPDATE_CHECK_DELAY_MS);
        if (updateTimer.unref) updateTimer.unref();
      })
      .catch((err) => {
        dialog.showErrorBox('Zora Studio', String(err && err.message ? err.message : err));
        app.quit();
      });
  });

  app.on('before-quit', () => {
    if (updateTimer) {
      clearTimeout(updateTimer);
      updateTimer = null;
    }
    try {
      session.defaultSession.flushStorageData();
    } catch (_) {}
  });

  app.on('window-all-closed', () => app.quit());
}
