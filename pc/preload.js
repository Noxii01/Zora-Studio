'use strict';

// Minimal, sandboxed bridge between the local Flutter workspace and Electron.
// It exposes the close handshake and the automatic-update state/actions.
const { contextBridge, ipcRenderer } = require('electron');

let closeRequested = false;
let updateState = null;

ipcRenderer.on('zora:close-requested', () => {
  closeRequested = true;
});

ipcRenderer.on('zora:update-state', (_event, state) => {
  updateState = state || null;
});

try {
  updateState = ipcRenderer.sendSync('zora:update-state-get') || null;
} catch (_) {
  updateState = null;
}

contextBridge.exposeInMainWorld('zoraDesktop', {
  // True once after the main process asked the window to close. The workspace
  // polls this a few times per second; acknowledging tells main the renderer
  // is alive and handling the request (it may show the "save" dialog).
  takeCloseRequest: () => {
    if (!closeRequested) return false;
    closeRequested = false;
    ipcRenderer.send('zora:close-ack');
    return true;
  },
  closeNow: () => {
    ipcRenderer.send('zora:close-now');
  },
  // Latest automatic-update snapshot pushed by the main process:
  // { status, currentVersion, latestVersion, percent, message, manual }.
  getUpdateState: () => updateState,
  checkForUpdates: () => {
    ipcRenderer.send('zora:update-check');
  },
  installUpdate: () => {
    ipcRenderer.send('zora:update-install');
  },
  // Batch export: one native folder picker, then each rendered file is
  // written straight into that folder without a dialog per photo.
  chooseExportFolder: () => {
    try {
      return ipcRenderer.sendSync('zora:export-folder') || null;
    } catch (_) {
      return null;
    }
  },
  writeExportFile: (name, base64, subfolder) => {
    try {
      return ipcRenderer.sendSync('zora:export-file', name, base64, subfolder || '') === true;
    } catch (_) {
      return false;
    }
  },
});
