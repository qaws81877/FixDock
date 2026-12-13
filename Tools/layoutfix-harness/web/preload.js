// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('probe', {
  ready() {
    ipcRenderer.send('probe:ready');
  },
  onCommand(handler) {
    ipcRenderer.on('probe:command', (_event, command) => {
      Promise.resolve()
        .then(() => handler(command))
        .then((result) => {
          ipcRenderer.send('probe:result', { id: command.id, result });
        })
        .catch((error) => {
          ipcRenderer.send('probe:result', { id: command.id, error: String(error) });
        });
    });
  },
});
