// 느린 인터넷 흉내: 서버 앞에 서서 오가는 바이트를 늦춤 (WebSocket·HTTP 그대로 지나감, 순서는 지킴 — TCP 처럼).
//   node godot/server/tools/lag-proxy.mjs --listen 4218 --to 3218 --rtt 120 --jitter 20
// --rtt 왕복 ms (반씩 나눔), --jitter 한쪽마다 0~이만큼 더 늦음 (고르게 무작위), --seed 무작위 고정. 붙는 쪽은 ws://localhost:<listen>
// 켜지면 '지연 …' 한 줄. 끄기는 SIGTERM·Ctrl+C
import net from 'node:net';
import { pathToFileURL } from 'node:url';

export function parseArgs(argv) {
  const o = { listen: 4218, to: 3218, rtt: 0, jitter: 0, seed: 1 };
  for (let i = 0; i < argv.length; i++) {
    const k = argv[i].replace(/^--/, '');
    if (!(k in o)) throw new Error(`모르는 옵션: ${argv[i]}`);
    const v = Number(argv[++i]);
    if (!Number.isFinite(v) || v < 0) throw new Error(`숫자가 아님: ${k} ${argv[i]}`);
    o[k] = v;
  }
  return o;
}

export function mulberry32(a) {
  return () => {
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

// 한쪽 길: from 에서 받은 덩이를 늦춰 to 에. 뒤 덩이가 앞 덩이를 앞지르지 않음
export function delayLine(from, to, oneWay, jitter, rng) {
  const line = []; // [내보낼 시각, 할 일] — 타이머마다 따로 내보내면 같은 ms 끼리 순서가 뒤바뀌므로 앞에서부터만 꺼냄
  let last = 0;
  const pump = () => {
    while (line.length && line[0][0] <= performance.now() + 0.5) line.shift()[1]();
    if (line.length) setTimeout(pump, Math.max(1, line[0][0] - performance.now()));
  };
  const later = (fn) => {
    last = Math.max(last, performance.now() + oneWay + rng() * jitter);
    line.push([last, fn]);
    if (line.length === 1) pump();
  };
  from.on('data', (buf) => later(() => to.writable && to.write(buf)));
  from.on('end', () => later(() => to.end()));
  from.on('error', () => to.destroy());
  from.on('close', () => later(() => to.destroy()));
}

export function start({ listen, to, rtt, jitter, seed }) {
  const rng = mulberry32(seed);
  const srv = net.createServer((a) => {
    const b = net.connect(to, '127.0.0.1');
    a.setNoDelay(true);
    b.setNoDelay(true);
    delayLine(a, b, rtt / 2, jitter, rng);
    delayLine(b, a, rtt / 2, jitter, rng);
  });
  return new Promise((ok, no) => {
    srv.on('error', no);
    srv.listen(listen, () => ok(srv));
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const o = parseArgs(process.argv.slice(2));
  await start(o);
  console.log(`지연 ${o.rtt}ms (왕복) + 흔들림 ${o.jitter}ms (한쪽마다): ${o.listen} → ${o.to}`);
}
