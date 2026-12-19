
const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('myWatch', {
  loadData: () => ipcRenderer.invoke('mywatch:load-data'),

  saveData: (data) =>
    ipcRenderer.invoke('mywatch:save-data', data),

  exportBackup: () =>
    ipcRenderer.invoke('mywatch:export-backup'),

  importBackup: () =>
    ipcRenderer.invoke('mywatch:import-backup')
});
