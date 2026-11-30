import { spawn } from 'node:child_process';
import { createServer } from 'node:http';
import { mkdir, mkdtemp, readFile, stat, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, extname, resolve, sep } from 'node:path';
import { once } from 'node:events';

const root = resolve('build/web');
const output = resolve('design/preview');
const chromePath = process.argv[2] ??
  'C:/Program Files/Google/Chrome/Application/chrome.exe';
const browserData = await mkdtemp(join(tmpdir(), 'shayeb-preview-'));
const mime = {
  '.html': 'text/html', '.js': 'text/javascript', '.json': 'application/json',
  '.wasm': 'application/wasm', '.ttf': 'font/ttf', '.svg': 'image/svg+xml',
  '.png': 'image/png', '.jpg': 'image/jpeg',
};
const server = createServer(async (request, response) => {
  const { pathname } = new URL(request.url, 'http://localhost');
  const file = resolve(root, '.' + (pathname === '/' ? '/index.html' : pathname));
  try {
    if (!file.startsWith(root + sep) || !(await stat(file)).isFile()) {
      response.writeHead(404).end();
      return;
    }
    response.writeHead(200, {
      'Content-Type': mime[extname(file)] ?? 'application/octet-stream',
    }).end(await readFile(file));
  } catch {
    response.writeHead(404).end();
  }
});
server.listen(0, '127.0.0.1');
await once(server, 'listening');
const base = 'http://127.0.0.1:' + server.address().port;

const browser = spawn(chromePath, [
  '--headless=new', '--remote-debugging-port=0', '--no-first-run',
  '--disable-background-networking', '--disable-extensions', '--hide-scrollbars',
  '--user-data-dir=' + browserData, 'about:blank',
], { stdio: ['ignore', 'ignore', 'pipe'], windowsHide: true });
let socket;
try {
  const port = await new Promise((resolve, reject) => {
    const timeout = setTimeout(() => reject(new Error('Chrome did not start')), 12000);
    browser.on('error', reject);
    browser.stderr.on('data', (chunk) => {
      const match = chunk.toString().match(/DevTools listening on ws:\/\/127\.0\.0\.1:(\d+)/);
      if (match) {
        clearTimeout(timeout);
        resolve(match[1]);
      }
    });
  });
  const targets = await (await fetch('http://127.0.0.1:' + port + '/json/list')).json();
  socket = new WebSocket(targets.find((target) => target.type === 'page').webSocketDebuggerUrl);
  await once(socket, 'open');
  let requestId = 0;
  const pending = new Map();
  const errors = [];
  socket.addEventListener('message', ({ data }) => {
    const message = JSON.parse(data);
    if (message.method === 'Runtime.exceptionThrown') {
      errors.push(message.params.exceptionDetails.exception?.description ?? message.params.exceptionDetails.text);
    }
    if (message.method === 'Runtime.consoleAPICalled' && message.params.type === 'error') {
      errors.push(message.params.args.map((arg) => arg.value ?? arg.description).join(' '));
    }
    if (!message.id) return;
    const handlers = pending.get(message.id);
    pending.delete(message.id);
    if (message.error) handlers.reject(new Error(message.error.message));
    else handlers.resolve(message.result);
  });
  function send(method, params = {}) {
    return new Promise((resolve, reject) => {
      const id = ++requestId;
      pending.set(id, { resolve, reject });
      socket.send(JSON.stringify({ id, method, params }));
    });
  }
  await send('Page.enable');
  await send('Runtime.enable');
  await mkdir(output, { recursive: true });

  for (const [screen, width, height] of [
    ['home', 390, 844], ['table', 390, 844], ['draw', 390, 844],
    ['home', 360, 640], ['table', 360, 640], ['draw', 360, 640],
  ]) {
    await send('Emulation.setDeviceMetricsOverride', {
      width, height, mobile: true, deviceScaleFactor: 2, screenWidth: width, screenHeight: height,
    });
    const navigation = await send('Page.navigate', { url: base + '/?screen=' + screen });
    if (navigation.errorText) throw new Error(navigation.errorText);
    let rendered = false;
    for (let attempt = 0; attempt < 60 && !rendered; attempt++) {
      await new Promise((resolve) => setTimeout(resolve, 250));
      const result = await send('Runtime.evaluate', {
        expression: "Boolean(document.querySelector('flutter-view')) && location.search === '?screen=" + screen + "'",
        returnByValue: true,
      });
      rendered = result.result.value === true;
    }
    if (!rendered) throw new Error('Flutter view did not render for ' + screen);
    await new Promise((resolve) => setTimeout(resolve, 850));
    const result = await send('Page.captureScreenshot', { format: 'png', fromSurface: true });
    const filename = join(output, screen + '-' + width + 'x' + height + '.png');
    await writeFile(filename, Buffer.from(result.data, 'base64'));
    process.stdout.write(filename + '\n');
  }
  if (errors.length) throw new Error(errors.join('\n'));
} finally {
  socket?.close();
  browser.kill();
  server.close();
}
