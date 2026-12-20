const { contextBridge, ipcRenderer } = require('electron');
contextBridge.exposeInMainWorld('myWatch', {
  loadData: () => ipcRenderer.invoke('mywatch:load-data'),
  saveData: editor => ipcRenderer.invoke('mywatch:save-data', editor),
  exportBackup: () => ipcRenderer.invoke('mywatch:export-backup'),
  importBackup: () => ipcRenderer.invoke('mywatch:import-backup'),
  checkUpdates: () => ipcRenderer.invoke('mywatch:update-check'),
  setBackground: enabled => ipcRenderer.invoke('mywatch:background', enabled),
  onBackgroundChanged: cb => { ipcRenderer.on('mywatch:background-changed', (_event, value) => cb(value)); }
});
