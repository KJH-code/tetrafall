// 웹 시작 시간 재기 (W53): 웹 빌드를 brotli 미리 압축 서빙 (+ 선택 네트워크 흉내) 으로 열고, 시간표를 모음:
//   html·js·wasm·pck 다 받은 때 · 엔진 켜기 (콘솔 [켜기] 줄, ?boot-log) · 첫 화면 (로딩 막 사라짐) · 메뉴 (?auto 없이 = 타이틀/메뉴 그려진 뒤 프레임 안정)
//   · 방 입장 (?auto=host 면 '들어옴' 콘솔) · 프레임 틈 큰 것 (rAF 간격 > 임계)
// 실행: xvfb-run -a node godot/client/tools/web_start.cjs <웹 빌드 폴더> [Mbps=0] [뒤에 잴 초=10] [임계 ms=150] ["?주소 뒤"]
//   기본 주소 뒤 = ?boot-log  (방 입장까지 재려면 "?boot-log&server=ws://127.0.0.1:3000&auto=host&bots=3&wait-players=99", JS 서버 필요)
// 첫 판 소리까지 보기 (E1): 환경 변수 WEB_GAME=<포트> 면 이 서버가 게임 서버 (127.0.0.1:<포트>) 의 WebSocket 과 /voice/ 를 넘겨줌 = 배포처럼 같은 주소로 붙음 (서버에 목소리 길이 없으면 404 가 콘솔 오류로 그대로 보임),
//   WEB_VOICE=<폴더> 면 게임 서버 대신 /voice/list.json 과 파일을 흉내 (폴더 모양은 서버와 같음: hit/·fall/ = 누구나, <닉네임>/hit/·fall/). 주소 뒤에 sfx-log 를 넣으면 처음 튼 소리 파일을 모아 보여 줌
//   예: WEB_GAME=3304 WEB_VOICE=/tmp/v WEB_SHOT=/tmp/a.png xvfb-run -a node … web_start.cjs <폴더> 0 60 150 "?boot-log&sfx-log&auto=host&bots=3&wait-players=4&name=재혁"
const { chromium } = require('playwright');
const net = require('net');
const http = require('http');
const fs = require('fs');
const path = require('path');
const zlib = require('zlib');

const MIME = { '.html': 'text/html', '.js': 'text/javascript', '.wasm': 'application/wasm', '.pck': 'application/octet-stream', '.png': 'image/png', '.ogg': 'audio/ogg', '.wav': 'audio/wav', '.mp3': 'audio/mpeg', '.json': 'application/json' };
// 가짜 목소리 목록 (약속 docs/remake/interfaces-2.md B)
function voiceList(dir) {
  const out = [];
  const add = (who, base) => { for (const kind of ['hit', 'fall']) { const d = path.join(base, kind); if (fs.existsSync(d)) for (const f of fs.readdirSync(d)) out.push({ kind, who, file: '/voice/' + [...(who ? [who] : []), kind, f].map(encodeURIComponent).join('/') }); } };
  add('', dir);
  for (const n of fs.readdirSync(dir)) if (!['hit', 'fall'].includes(n)) add(n, path.join(dir, n));
  return { voices: out };
}
(async () => {
  const [dir, mbps = '0', secs = '10', thr = '150', query = '?boot-log'] = process.argv.slice(2);
  for (const f of fs.readdirSync(dir)) {
    const full = path.join(dir, f);
    if (fs.statSync(full).isDirectory() || /\.(br|gz|import)$/.test(f) || (fs.existsSync(full + '.br') && fs.statSync(full + '.br').mtimeMs >= fs.statSync(full).mtimeMs)) continue;
    const d = fs.readFileSync(full);
    fs.writeFileSync(full + '.br', zlib.brotliCompressSync(d, { params: { [zlib.constants.BROTLI_PARAM_QUALITY]: Number(process.env.WEB_BRQ || 11), [zlib.constants.BROTLI_PARAM_LGWIN]: 24, [zlib.constants.BROTLI_PARAM_SIZE_HINT]: d.length } }));
  }
  let sent = 0;
  const done = {};
  const reqs = [];
  let t0 = Date.now();
  const srv = http.createServer((req, res) => {
    const u = decodeURIComponent(req.url.split('?')[0]);
    const voice = process.env.WEB_VOICE;
    if (voice && u === '/voice/list.json') { res.writeHead(200, { 'content-type': 'application/json' }); return res.end(JSON.stringify(voiceList(voice))); }
    if (!voice && process.env.WEB_GAME && u.startsWith('/voice/')) { // 목소리도 게임 서버가 답함
      const up = http.get({ host: '127.0.0.1', port: Number(process.env.WEB_GAME), path: req.url }, (r) => { res.writeHead(r.statusCode, r.headers); r.pipe(res); });
      up.on('error', () => { if (!res.headersSent) res.writeHead(502); res.end(); });
      return;
    }
    if (u === '/favicon.ico') { res.writeHead(204); return res.end(); }
    const f = voice && u.startsWith('/voice/') ? path.join(voice, u.slice(7)) : path.join(dir, u === '/' ? 'index.html' : u);
    if (!fs.existsSync(f) || fs.statSync(f).isDirectory()) { res.writeHead(404); return res.end(); }
    const br = /\bbr\b/.test(req.headers['accept-encoding'] || '') && fs.existsSync(f + '.br');
    res.writeHead(200, { 'content-type': MIME[path.extname(f)] || 'application/octet-stream', ...(br ? { 'content-encoding': 'br' } : {}), 'cache-control': 'no-store' });
    const src = br ? f + '.br' : f;
    sent += fs.statSync(src).size;
    const start = Date.now() - t0;
    res.on('finish', () => { done[path.basename(f)] ||= Date.now() - t0; reqs.push([path.basename(f), start, Date.now() - t0, fs.statSync(src).size]); });
    fs.createReadStream(src).pipe(res);
  }).listen(0);
  if (process.env.WEB_GAME) srv.on('upgrade', (req, sock, head) => { // 게임 서버로 그대로 넘김
    const up = net.connect(Number(process.env.WEB_GAME), '127.0.0.1', () => { up.write(`${req.method} ${req.url} HTTP/1.1\r\n${Object.entries(req.headers).map(([k, v]) => `${k}: ${v}`).join('\r\n')}\r\n\r\n`); up.write(head); up.pipe(sock); sock.pipe(up); });
    up.on('error', () => sock.destroy());
    sock.on('error', () => up.destroy());
  });
  const browser = await chromium.launch({ headless: false, args: ['--use-angle=gl', '--ignore-gpu-blocklist'] });
  const page = await browser.newPage({ viewport: { width: 1280, height: 720 } });
  const cdp = await page.context().newCDPSession(page);
  await cdp.send('Network.enable');
  await cdp.send('Network.setCacheDisabled', { cacheDisabled: true });
  if (Number(mbps) > 0) { const bps = Number(mbps) * 1e6 / 8; await cdp.send('Network.emulateNetworkConditions', { offline: false, latency: 40, downloadThroughput: bps, uploadThroughput: bps }); }
  await page.addInitScript((thr) => {
    window.__gaps = [];
    let last = performance.now();
    const f = (now) => { if (now - last > thr) window.__gaps.push([Math.round(last), Math.round(now - last)]); last = now; requestAnimationFrame(f); };
    requestAnimationFrame(f);
  }, Number(thr));
  const boot = [];
  const logs = [];
  const marks = {};
  const bad = []; // 콘솔 오류 (브라우저 것 + 고도 것)
  let lock = 0; // 자동 조종은 사람 클릭 없이 마우스를 가두려 해서 브라우저가 거절함 — 진짜 결함이 아니라 따로 셈
  page.on('pageerror', (e) => { if (/Pointer Lock/.test(e.message)) lock++; else bad.push('화면 오류 ' + e.message); });
  page.on('console', (m) => {
    const t = m.text();
    logs.push(t);
    if (m.type() === 'error' || /\bERROR\b/.test(t)) bad.push(t.slice(0, 200) + (/^Failed to load resource/.test(t) ? ` ← ${m.location().url}` : '')); // 못 받은 것은 주소까지
    if (t.startsWith('[켜기]')) boot.push(t.replace('[켜기]', '').trim());
    const now = Date.now() - t0;
    if (t.includes('들어옴') && marks.joined == null) marks.joined = now;
  });
  t0 = Date.now();
  await page.goto(`http://127.0.0.1:${srv.address().port}/${query}`);
  await page.waitForFunction(() => !document.getElementById('status') && !document.getElementById('tf-load'), null, { timeout: 300000, polling: 50 });
  marks.firstScreen = Date.now() - t0;
  await page.waitForTimeout(Number(secs) * 1000);
  if (process.env.WEB_SHOT) await page.screenshot({ path: process.env.WEB_SHOT });
  const gaps = await page.evaluate(() => window.__gaps);
  const totalGap = gaps.reduce((a, g) => a + g[1], 0);
  console.log(JSON.stringify({
    mbps: Number(mbps), MB: +(sent / 1e6).toFixed(2), recv: { html: done['index.html'], js: done['index.js'], wasm: done['index.wasm'], pck: done['index.pck'] }, ...marks,
    boot, gapsN: gaps.length, gapsMs: totalGap, worst: gaps.map((g) => g[1]).sort((a, b) => b - a).slice(0, 5),
    gaps: gaps.map((g) => g.join('@')).slice(0, 14), reqs: reqs.length, errors: logs.filter((l) => /SCRIPT ERROR|SHADER ERROR/.test(l)).length,
  }));
  const heard = logs.filter((l) => l.startsWith('[소리]')).map((l) => l.slice(5));
  if (heard.length) console.log(`처음 튼 소리 ${heard.length}개: 타격 ${heard.filter((f) => /\/hit_/.test(f)).join(' ') || '없음'} · 비명 ${heard.filter((f) => /voice_|^\/voice\//.test(f)).join(' ') || '없음'}`);
  for (const l of logs.filter((l) => /효과음 묶음|\[목소리\]/.test(l))) console.log(l);
  console.log(`콘솔 오류 ${bad.length}${bad.length ? ': ' + bad.slice(0, 5).join(' | ') : ''}${lock ? ` (따로: 클릭 없이 마우스 가두기 거절 ${lock})` : ''}`);
  if (process.env.WEB_LOGS) fs.writeFileSync(process.env.WEB_LOGS, logs.join('\n'));
  await browser.close();
  srv.close();
})();
