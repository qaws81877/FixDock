// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

const { app, BrowserWindow, ipcMain } = require('electron');
const http = require('http');
const fs = require('fs');
const path = require('path');

function flag(name) {
  const args = process.argv;
  for (let i = 0; i < args.length; i += 1) {
    if (args[i] === name && i + 1 < args.length) return args[i + 1];
    if (args[i].startsWith(`${name}=`)) return args[i].slice(name.length + 1);
  }
  return null;
}

const stateDir = flag('--state-dir');
if (!stateDir) {
  process.stderr.write('missing --state-dir\n');
  process.exit(2);
}

const waiters = new Map();
let nextId = 0;
let pageReady = false;
let pageLoaded = false;
let serverStarted = false;
let win = null;

function ask(name, field) {
  return new Promise((resolve, reject) => {
    if (!win || win.isDestroyed()) {
      reject(new Error('no window'));
      return;
    }
    const id = nextId + 1;
    nextId = id;
    const timer = setTimeout(() => {
      waiters.delete(id);
      reject(new Error('probe timeout'));
    }, 2000);
    waiters.set(id, (message) => {
      clearTimeout(timer);
      if (message.error) reject(new Error(message.error));
      else resolve(message.result);
    });
    win.webContents.send('probe:command', { id, name, field: field || null });
  });
}

ipcMain.on('probe:result', (_event, message) => {
  const done = waiters.get(message.id);
  if (!done) return;
  waiters.delete(message.id);
  done(message);
});

ipcMain.on('probe:ready', () => {
  pageReady = true;
  maybeServe();
});

function loopback(req) {
  const host = req.socket.remoteAddress;
  return host === '127.0.0.1' || host === '::ffff:127.0.0.1' || host === '::1';
}

function sendJSON(res, status, body) {
  const raw = Buffer.from(JSON.stringify(body));
  res.writeHead(status, {
    'Content-Type': 'application/json',
    'Content-Length': raw.length,
    Connection: 'close',
  });
  res.end(raw);
}

function targetOf(raw) {
  const target = raw || '/';
  const cut = target.indexOf('?');
  const pathname = cut === -1 ? target : target.slice(0, cut);
  const query = new URLSearchParams(cut === -1 ? '' : target.slice(cut + 1));
  return { pathname, query };
}

function startServer() {
  if (serverStarted) return;
  serverStarted = true;
  const server = http.createServer((req, res) => {
    if (!loopback(req)) {
      sendJSON(res, 403, { error: 'loopback only' });
      return;
    }
    req.resume();
    const url = targetOf(req.url);
    const field = url.query.get('field');
    if (req.method === 'GET' && url.pathname === '/state') {
      ask('state')
        .then((state) => sendJSON(res, 200, Object.assign({}, state, { app: 'web', pid: process.pid })))
        .catch((error) => sendJSON(res, 503, { error: String(error) }));
      return;
    }
    if (req.method === 'POST' && (url.pathname === '/reset' || url.pathname === '/focus')) {
      if (!field) {
        sendJSON(res, 400, { error: 'missing field' });
        return;
      }
      const name = url.pathname === '/reset' ? 'reset' : 'focus';
      const activate = name === 'focus'
        ? Promise.resolve().then(() => {
          app.focus({ steal: true });
          win.show();
          win.focus();
        })
        : Promise.resolve();
      activate
        .then(() => ask(name, field))
        .then((result) => {
          if (result && result.ok) sendJSON(res, 200, result);
          else sendJSON(res, 404, result || { ok: false });
        })
        .catch((error) => sendJSON(res, 503, { error: String(error) }));
      return;
    }
    sendJSON(res, 404, { error: 'not found' });
  });
  server.listen(0, '127.0.0.1', () => {
    const address = server.address();
    if (!address || typeof address === 'string') {
      process.stderr.write('control server has no port\n');
      process.exit(1);
    }
    fs.mkdirSync(stateDir, { recursive: true });
    const portFile = path.join(stateDir, 'web.port');
    const tmp = `${portFile}.tmp`;
    fs.writeFileSync(tmp, `${address.port}\n`);
    fs.renameSync(tmp, portFile);
  });
}

function maybeServe() {
  if (pageReady && pageLoaded) startServer();
}

app.whenReady().then(() => {
  win = new BrowserWindow({
    width: 760,
    height: 640,
    title: 'LayoutFix Probe (web)',
    webPreferences: {
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true,
      preload: path.join(__dirname, 'preload.js'),
    },
  });
  win.on('closed', () => {
    win = null;
  });
  win.webContents.on('did-finish-load', () => {
    pageLoaded = true;
    maybeServe();
  });
  win.loadFile(path.join(__dirname, 'index.html'));
});

app.on('window-all-closed', () => {
  app.quit();
});
