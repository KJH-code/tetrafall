// 배포 묶음 start 스크립트 (W6 2026-11-02): 윈도우 .bat 이 tetrafall.exe 를 고성능 GPU 로 등록 (HKCU UserGpuPreferences, 이미 있으면 건너뜀) + README 안내.
// 실행 (레포 뿌리): node --test godot/server/tools/package.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import os from 'node:os';
import { TARGETS, readme, gpuPrefLines, GPU_PREF_KEY, GPU_PREF_VALUE, download, fetchCloudflared, cloudflaredUrl, releaseNotes, parseArgs, reportBat, reportPs1, reportSh, stampBuildInfo, withBuildInfo, findTag, BUILD_INFO_FILE, SERVER_RE, sha256Sums, writeZip } from './package.mjs';
import { spawnSync } from 'node:child_process';

const bat = (name) => TARGETS.win.scripts[name];

test('start-lan·start-online .bat: GPU 등록 다음 서버', () => {
  for (const [name, args] of [['start-lan.bat', ''], ['start-online.bat', ' --online']]) {
    const lines = bat(name).split('\r\n');
    assert.equal(lines[0], '@echo off');
    assert.equal(lines[1], 'cd /d "%~dp0"');
    const q = lines.findIndex((l) => l.startsWith('reg query'));
    const a = lines.findIndex((l) => l.includes('reg add'));
    const run = lines.indexOf(`Tetrafall.Server.exe${args}`);
    assert.ok(q > 1 && a === q + 1 && run > a, `${name}: 조회 → 없으면 쓰기 → 서버`);
    assert.equal(lines[a].startsWith('if errorlevel 1 reg add'), true, '조회 실패 (값 없음) 일 때만 씀 — 재혁이 직접 고른 값은 그대로');
    assert.ok(lines[a].includes(`/t REG_SZ /d "${GPU_PREF_VALUE}" /f`), '고성능 = GpuPreference=2;');
    assert.ok(lines.some((l) => l === 'if not exist "%~dp0tetrafall.exe" goto run') && lines.includes(':run'), 'exe 가 없으면 건너뜀');
    assert.equal(lines.at(-2), 'pause');
    assert.ok(bat(name).endsWith('\r\n') && !/[^\r]\n/.test(bat(name)), 'CRLF');
  }
  assert.equal(GPU_PREF_KEY, 'HKCU\\Software\\Microsoft\\DirectX\\UserGpuPreferences', '사용자 키 (관리자 권한 필요 없음)');
});

test('.bat 은 ASCII 만, 괄호 블록 없음, rem 에 리다이렉트 글자 없음', () => {
  for (const name of ['start-lan.bat', 'start-online.bat']) {
    const s = bat(name);
    assert.ok(/^[\x00-\x7f]*$/.test(s), `${name}: cmd 는 .bat 을 OEM 코드 페이지로 읽음 → 한글 글자 금지`);
    for (const l of s.split('\r\n')) {
      if (l.startsWith('rem ')) assert.ok(!/[<>|&%]/.test(l), `rem 줄에 특수 글자: ${l}`);
      else assert.ok(!/^\s*\(|\)\s*$/.test(l), `괄호 블록 (경로의 ')' 로 깨짐): ${l}`);
    }
  }
});

test('경로에 한글·공백·괄호가 있어도: %~dp0 은 늘 따옴표 안', () => {
  // cmd 는 %~dp0 을 실행 중에 펼침 (파일 글자가 아님 → 한글 그대로). 펼친 뒤 따옴표 짝이 맞고 경로가 늘 따옴표 안인지
  const dir = 'C:\\Users\\김재혁\\Downloads\\테트라폴 (새 판) & 친구\\tetrafall-win-x64\\';
  for (const l of gpuPrefLines()) {
    if (!l.includes('%~dp0')) continue;
    const out = l.replaceAll('%~dp0', dir);
    assert.equal((out.match(/"/g) || []).length % 2, 0, `따옴표 짝: ${out}`);
    let inQ = false;
    for (let i = 0; i < out.length; i++) {
      if (out[i] === '"') inQ = !inQ;
      if (out.startsWith(dir, i)) assert.ok(inQ, `경로가 따옴표 밖: ${out}`);
    }
    assert.ok(out.includes(`"${dir}tetrafall.exe"`), '값 이름 = exe 전체 경로 (Windows 설정 > 그래픽 과 같은 모양)');
  }
});

test('README: 윈도우만 GPU 안내 한 줄 (+ 설정 화질·F3)', () => {
  const w = readme(TARGETS.win);
  assert.ok(w.includes('고성능 GPU 로 등록') && w.includes('Windows 설정 > 시스템 > 디스플레이 > 그래픽') && w.includes('F3'));
  assert.ok(w.split('\r\n').length > 5 && !/[^\r]\n/.test(w), '윈도우 README 는 CRLF');
  const l = readme(TARGETS.linux);
  assert.ok(!l.includes('고성능 GPU') && !l.includes('\r'), '리눅스는 안내 없음·LF');
  assert.ok(TARGETS.linux.scripts['start-lan.sh'].startsWith('#!/bin/sh'), '리눅스 .sh 그대로');
});

// W12 렌더러 시험 .bat: 서버 + 클라를 그 렌더러로 같이, 기본 start-lan.bat 은 그대로 (클라를 안 켬)
test('start-lan-compat·forward·mobile .bat: 렌더러만 다름', () => {
  const want = { compat: 'gl_compatibility --rendering-driver opengl3', forward: 'forward_plus --rendering-driver vulkan', mobile: 'mobile --rendering-driver vulkan' };
  for (const [k, args] of Object.entries(want)) {
    const s = bat(`start-lan-${k}.bat`);
    const lines = s.split('\r\n');
    assert.ok(/^[\x00-\x7f]*$/.test(s) && s.endsWith('\r\n'), `${k}: ASCII·CRLF`);
    assert.ok(!/\(\r\n/.test(s), `${k}: 괄호 블록 없음`);
    const at = lines.findIndex((l) => l.startsWith('start ""'));
    assert.equal(lines[at], `start "" "%~dp0tetrafall.exe" --rendering-method ${args}`);
    assert.ok(at > lines.indexOf(':run') && lines[at + 1] === 'Tetrafall.Server.exe' && lines[at + 2] === 'pause', `${k}: GPU 등록 → 클라 → 서버`);
  }
  assert.ok(!bat('start-lan.bat').includes('tetrafall.exe" --'), '기본 start-lan 은 그대로');
  assert.ok(readme(TARGETS.win).includes('start-lan-forward.bat'), 'README 안내');
});

// Z1: 받은 사람이 처음 보는 글이 지금 게임과 맞는지
test('README: 지금 게임 (매치·카드·네 캐릭터·세 맵·꾸미기·조작) 을 알려 주고 옛 탱크 모델 시험 파일은 없음', () => {
  for (const t of [TARGETS.win, TARGETS.linux]) {
    const txt = readme(t);
    for (const w of ['5승 하면 우승', '6명부터는 3승', '카드 12장', '닌자·탱크·건축가·갈고리', '옥상·지하철·공사장', '꾸미기 (모자·승리 자세)', 'Shift 대시', '왼쪽 클릭 때리기', 'V 로 1인칭']) assert.ok(txt.includes(w), w);
    for (const w of ['먼저 5승', '한 판', '판마다', '새 판', '평타', '스킬']) assert.ok(!txt.includes(w), `옛 말 '${w}' (docs/remake/text.md)`);
    assert.ok(!txt.includes('준비 중'), '다 된 캐릭터를 준비 중이라고 안 함');
    assert.ok(!txt.includes('start-lan-ext') && !Object.keys(t.scripts).some((f) => f.includes('-ext')));
  }
});

// V2 (review-3.md 5): 브라우저는 https 나 자기 PC 에서만 고도 웹을 켬 → 브라우저로 올 친구에게 start-lan 의 http 주소를 주라고 하면 못 들어옴
test('README: 친구는 start-online 의 https 주소 (같은 와이파이도), start-lan 은 혼자 하거나 친구도 PC 판일 때 — 두 줄이 안 어긋남', () => {
  const at = (txt, head) => txt.split(/\r?\n/).find((l) => l.startsWith(head)) ?? '';
  for (const t of [TARGETS.win, TARGETS.linux]) for (const cloudflared of [true, false]) {
    const txt = readme(t, { cloudflared });
    const online = at(txt, '친구와 하기:');
    assert.ok(online.includes('start-online.') && online.includes('https://') && online.includes('같은 와이파이') && online.includes('[링크 복사]'), online);
    assert.ok(at(txt, '친구는:').includes('방 코드'), '서버 창의 주소로 온 친구도 방에 들어올 수 있게');
    const lan = at(txt, '혼자 하기:');
    assert.ok(lan.includes('start-lan.') && lan.includes('친구 브라우저로는 안 열립니다') && lan.includes('PC 판'), lan);
    const pc = at(txt, '친구도 PC 판이면:');
    assert.ok(pc.includes("'서버 주소'") && pc.includes('ws://') && pc.includes('PC 판으로 붙을 주소'), pc);
    assert.ok(!/다른 PC에서|상관없이 됨/.test(txt), '옛 안내가 안 남음');
    // http 주소는 이 PC (localhost) 것만
    assert.deepEqual([...new Set(txt.match(/http:\/\/[^\s)]+/g))], ['http://localhost:3000']);
  }
  assert.deepEqual([...new Set(readme(TARGETS['linux-arm64']).match(/http:\/\/[^\s)]+/g))], ['http://localhost:3000']);
  // README 가 말하는 서버 창 글이 진짜로 나오는 글
  const cs = fs.readFileSync(path.join(here, '../src/Tetrafall.Server/Program.cs'), 'utf8');
  assert.match(cs, /WriteLine\(\$"PC 판으로 붙을 주소 \([^"]*\): ws:\/\//);
});

// W32 하이브리드 GPU: .bat 이 고성능으로 등록하는 exe 이름 = 묶음에 실제로 들어가는 윈도우 클라 exe = 내보내기 프리셋 이름 (이름이 어긋나면 등록이 헛돎).
// 값 이름은 '%~dp0' + exe (= 사용자가 켜는 전체 경로) 라서 폴더를 옮겨도 다음 start 에서 새 경로로 다시 씀. 클라를 켜는 모든 .bat 이 등록 다음에 켬.
test('GPU 등록 exe 이름 = 묶음 윈도우 클라 = 내보내기 프리셋', () => {
  const exe = path.basename(TARGETS.win.client[0]);
  assert.equal(exe, 'tetrafall.exe');
  const presets = fs.readFileSync(path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../client/export_presets.cfg'), 'utf8');
  const win = presets.split(/\[preset\.\d+\]\r?\n/).find((b) => /name="Windows"/.test(b));
  assert.ok(win, '윈도우 프리셋');
  assert.equal(path.basename(/export_path="([^"]+)"/.exec(win)[1]), exe, '프리셋 내보내기 이름');
  for (const l of gpuPrefLines().filter((x) => x.includes('%~dp0'))) assert.ok(l.includes(`"%~dp0${exe}"`), `등록 줄 exe: ${l}`);
  assert.ok(gpuPrefLines()[0].includes(exe), '안내 줄도 같은 이름');
  for (const [name, s] of Object.entries(TARGETS.win.scripts)) {
    if (/^(보고서-복사|report)/.test(name)) continue; // W48 보고서 복사 스크립트는 게임·서버를 켜지 않음
    const lines = s.split('\r\n');
    const run = lines.indexOf(':run');
    assert.ok(run > 0, `${name}: GPU 등록 줄이 있음`);
    for (const [i, l] of lines.entries()) if (l.startsWith('start ""')) {
      assert.ok(i > run && l.includes(`"%~dp0${exe}"`), `${name}: 클라는 등록 다음, 같은 exe`);
    }
  }
});

// ---- 배포 안정성 (W36 2026-11-09): cloudflared 캐시·실패해도 계속·시간 상한 ----
const tmp = () => fs.mkdtempSync(path.join(os.tmpdir(), 'tf-pkg-'));
const quiet = { log() {}, sleep: async () => {} };
const okRes = (body = 'BIN') => ({ ok: true, status: 200, arrayBuffer: async () => Buffer.from(body) });

test('download: 일시 장애는 다시 시도해서 받음, 시도마다 timeout 신호', async () => {
  const d = tmp();
  let n = 0;
  const signals = [];
  const fetchFn = async (url, init) => {
    signals.push(init.signal);
    return ++n < 3 ? { ok: false, status: 504 } : okRes('hello');
  };
  await download('http://x/a', path.join(d, 'a'), { ...quiet, fetchFn });
  assert.equal(n, 3);
  assert.equal(fs.readFileSync(path.join(d, 'a'), 'utf8'), 'hello');
  assert.ok(signals.every((s) => s instanceof AbortSignal), '각 시도에 AbortSignal.timeout');
});

test('download: 계속 실패하면 throw, 반쪽 파일을 안 남김. 시도 횟수 상한', async () => {
  const d = tmp();
  let n = 0;
  await assert.rejects(download('http://x/a', path.join(d, 'a'), { ...quiet, fetchFn: async () => (n++, { ok: false, status: 504 }) }), /504/);
  assert.equal(n, 3);
  assert.equal(fs.existsSync(path.join(d, 'a')), false);
});

test('download: 시간 예산이 지나면 더 시도 안 함', async () => {
  const d = tmp();
  let n = 0;
  await assert.rejects(download('http://x/a', path.join(d, 'a'), { ...quiet, deadline: Date.now() - 1, fetchFn: async () => (n++, okRes()) }));
  assert.equal(n, 0);
});

test('cloudflared 못 받아도 throw 안 함 (경고용 결과), required 면 throw', async () => {
  const d = tmp();
  const fetchFn = async () => ({ ok: false, status: 504 });
  const r = await fetchCloudflared(TARGETS.linux, path.join(d, 'cloudflared'), { ...quiet, fetchFn });
  assert.equal(r.ok, false);
  assert.match(r.error, /504/);
  assert.equal(fs.existsSync(path.join(d, 'cloudflared')), false);
  await assert.rejects(fetchCloudflared(TARGETS.linux, path.join(d, 'cloudflared'), { ...quiet, fetchFn, required: true }), /504/);
});

test('cloudflared 캐시: 받으면 보관, 다음엔 네트워크를 안 씀 (플랫폼별 폴더)', async () => {
  const d = tmp();
  const cache = path.join(d, 'cache');
  let n = 0;
  const fetchFn = async () => (n++, okRes('EXE'));
  const a = await fetchCloudflared(TARGETS.win, path.join(d, 'cloudflared.exe'), { ...quiet, fetchFn, cache });
  assert.deepEqual([a.ok, a.from, n], [true, 'net', 1]);
  assert.equal(fs.readFileSync(path.join(cache, 'win-x64', 'cloudflared.exe'), 'utf8'), 'EXE');
  fs.rmSync(path.join(d, 'cloudflared.exe'));
  const b = await fetchCloudflared(TARGETS.win, path.join(d, 'cloudflared.exe'), { ...quiet, fetchFn: async () => { throw new Error('네트워크를 쓰면 안 됨'); }, cache });
  assert.deepEqual([b.ok, b.from], [true, 'cache']);
  assert.equal(fs.readFileSync(path.join(d, 'cloudflared.exe'), 'utf8'), 'EXE');
  assert.equal(fs.existsSync(path.join(cache, 'linux-x64')), false, '다른 플랫폼 칸은 안 건드림');
});

test('cloudflared 캐시에 빈 파일이면 무시하고 다시 받음', async () => {
  const d = tmp();
  const cache = path.join(d, 'cache');
  fs.mkdirSync(path.join(cache, 'linux-x64'), { recursive: true });
  fs.writeFileSync(path.join(cache, 'linux-x64', 'cloudflared'), '');
  const r = await fetchCloudflared(TARGETS.linux, path.join(d, 'cf'), { ...quiet, fetchFn: async () => okRes('NEW'), cache });
  assert.equal(r.from, 'net');
  assert.equal(fs.readFileSync(path.join(cache, 'linux-x64', 'cloudflared'), 'utf8'), 'NEW');
});

test('cloudflared 태그를 정하면 latest 대신 그 태그 주소', () => {
  assert.match(cloudflaredUrl(TARGETS.linux, ''), /releases\/latest\/download\/cloudflared-linux-amd64$/);
  assert.equal(cloudflaredUrl(TARGETS.win, '2025.1.0'), 'https://github.com/cloudflare/cloudflared/releases/download/2025.1.0/cloudflared-windows-amd64.exe');
});

test('README: cloudflared 가 빠지면 직접 설치 안내가 맨 앞에 (플랫폼별), 있으면 예전 한 줄', () => {
  const winMiss = readme(TARGETS.win, { cloudflared: false });
  assert.match(winMiss, /cloudflared 가 안 들어 있음/);
  assert.match(winMiss, /winget install --id Cloudflare\.cloudflared/);
  assert.match(readme(TARGETS.linux, { cloudflared: false }), /releases 에서 받아 이 폴더에 cloudflared 로 \(chmod \+x\)/);
  assert.doesNotMatch(readme(TARGETS.win), /안 들어 있음/);
  assert.match(readme(TARGETS.win), /cloudflared 가 이 폴더에 없으면: winget/);
});

test('릴리스 노트: 빠진 플랫폼이 있을 때만 글, 없으면 빈 글', () => {
  assert.equal(releaseNotes([]), '');
  const n = releaseNotes(['linux']);
  assert.match(n, /linux/);
  assert.match(n, /winget install/);
});

test('옵션: 캐시·예산·필수 (기본은 캐시 없음·600초·필수 아님)', () => {
  const base = ['--no-godot'];
  const d = parseArgs(base);
  assert.deepEqual([d.cloudflaredCache, d.cloudflaredBudgetSec, d.requireCloudflared], [null, 600, false]);
  const o = parseArgs([...base, '--cloudflared-cache', 'c', '--cloudflared-budget', '90', '--require-cloudflared']);
  assert.deepEqual([o.cloudflaredCache, o.cloudflaredBudgetSec, o.requireCloudflared], [path.resolve('c'), 90, true]);
  assert.throws(() => parseArgs([...base, '--cloudflared-budget', '0']));
});

// ---- release.yml (W36): 작은 웹 템플릿 켜기/끄기 스위치 ----
test('release.yml: 웹 템플릿 job 은 기본 켬 (변수·수동 입력으로 끔), 실패하거나 건너뛰어도 package 는 공식 템플릿으로 돎', () => {
  const y = fs.readFileSync(path.join(path.dirname(fileURLToPath(import.meta.url)), '../../../.github/workflows/release.yml'), 'utf8');
  const job = y.slice(y.indexOf('  web-template:'), y.indexOf('  package:'));
  assert.match(job, /vars\.WEB_TEMPLATE_BUILD != 'false'/);
  assert.match(job, /github\.event_name != 'workflow_dispatch' \|\| inputs\.web_template == true/);
  assert.match(job, /continue-on-error: true/);
  assert.match(y, /web_template:\n\s+description:[^\n]*\n\s+type: boolean\n\s+default: true/);
  assert.match(y, /needs: web-template\n\s+#[^\n]*\n\s+if: \$\{\{ !cancelled\(\)/);
  assert.match(y, /--cloudflared-cache/);
});


// ---- W48: 성능·모션 보고서 복사 (보고서-복사.bat / report.sh) + 빌드 버전 표기 ----
const here = path.dirname(fileURLToPath(import.meta.url));
const clientDir = path.join(here, '../../client');

test('W48 배포 폴더에 보고서 스크립트 포함 (윈도우 .bat·.ps1, 리눅스 .sh)', () => {
  for (const n of ['보고서-복사.bat', 'report.bat', 'report-copy.ps1']) assert.ok(TARGETS.win.scripts[n], `win ${n}`);
  assert.ok(TARGETS.linux.scripts['report.sh'].startsWith('#!/bin/sh\n'), 'linux report.sh 는 sh');
  assert.equal(TARGETS.win.scripts['보고서-복사.bat'], TARGETS.win.scripts['report.bat'], '한글 이름이 깨지는 풀기 도구용 ASCII 이름도 같은 내용');
});

test('W48 보고서 .bat: ASCII·CRLF·괄호 블록 없음·rem 에 특수 글자 없음, ps1 은 UTF-8 BOM + CRLF', () => {
  const b = reportBat();
  assert.ok(/^[\x00-\x7f]*$/.test(b) && b.endsWith('\r\n') && !/[^\r]\n/.test(b), 'ASCII·CRLF');
  for (const l of b.split('\r\n')) {
    if (l.startsWith('rem ')) assert.ok(!/[<>|&%]/.test(l), `rem 줄 특수 글자: ${l}`);
    else assert.ok(!/^\s*\(|\)\s*$/.test(l), `괄호 블록: ${l}`);
  }
  assert.ok(b.includes('-File "%~dp0report-copy.ps1"') && b.split('\r\n').includes('pause'), 'ps1 호출 + 창 유지');
  const p = reportPs1();
  assert.ok(p.startsWith('\uFEFF') && !/[^\r]\n/.test(p), 'BOM + CRLF');
  for (const need of ["'last_report.txt' 60", "'hitches.txt' 30", "'motion_qa.txt' 40", 'Set-Clipboard', 'Godot\\app_userdata\\Tetrafall', '%APPDATA%', '%USERPROFILE%', '$env:USERNAME', '$env:COMPUTERNAME'])
    assert.ok(p.includes(need), `ps1 에 ${need}`);
  assert.equal((p.match(/'/g) || []).length % 2, 0, '작은따옴표 짝');
  assert.equal((p.match(/\{/g) || []).length, (p.match(/\}/g) || []).length, '중괄호 짝');
});

test('W48 배포 스크립트·README 에 이 PC 의 사용자 이름·홈 경로가 없음', () => {
  const me = os.userInfo().username;
  const all = [...Object.values(TARGETS.win.scripts), ...Object.values(TARGETS.linux.scripts), readme(TARGETS.win), readme(TARGETS.linux)].join('\n');
  if (me.length >= 4) assert.ok(!all.includes(me), `사용자 이름 ${me}`);
  assert.ok(!all.includes(os.homedir()), '홈 경로');
  assert.ok(!/[A-Za-z]:\\Users\\(?!이름)[^\\\s]+/.test(all), '실제 C:\\Users\\이름 경로');
});

test('W48 README 맨 위: 성능 보고 복사 버튼·F4·보고서 스크립트 안내 (+ docs)', () => {
  for (const [t, name] of [[TARGETS.win, '보고서-복사.bat'], [TARGETS.linux, 'report.sh']]) {
    const top = readme(t).split(/\r?\n/).slice(0, 3).join('\n');
    assert.ok(top.includes('성능 보고 복사') && top.includes('F4') && top.includes('채팅에 붙여넣기') && top.includes(name), `${t.rid} 맨 위: ${top}`);
  }
  const doc = fs.readFileSync(path.join(here, '../../../docs/godot-play.md'), 'utf8');
  assert.ok(/데이터 보내는 법/.test(doc) && doc.includes('F4') && doc.includes('보고서-복사.bat') && doc.includes('last_report.txt'), 'docs/godot-play.md 에 데이터 보내는 법 절');
});

function fakeHome() {
  const base = fs.mkdtempSync(path.join(os.tmpdir(), 'tf-report-'));
  const home = path.join(base, 'home', 'kimjh');
  const data = path.join(home, '.local/share/godot/app_userdata/Tetrafall');
  fs.mkdirSync(data, { recursive: true });
  const bin = path.join(base, 'bin');
  fs.mkdirSync(bin);
  for (const t of ['head', 'sed', 'id', 'hostname', 'mktemp', 'cat', 'sh']) {
    const w = spawnSync('sh', ['-c', `command -v ${t}`], { encoding: 'utf8' }).stdout.trim();
    if (w) fs.symlinkSync(w, path.join(bin, t));
  }
  // rm 은 받은 인자만 적는 가짜: 이 컴퓨터의 rm 이 PATH 에서 다음 rm 을 찾는 감싼 스크립트면 여기 PATH 로는 'command not found' 로 죽음.
  // 스크립트가 제 임시 파일만 지우라고 하는지도 봄 (임시 파일은 base 안에 생겨 끝에 같이 치움)
  const tmp = path.join(base, 'tmp');
  fs.mkdirSync(tmp);
  fs.writeFileSync(path.join(bin, 'rm'), `#!/bin/sh\necho "$@" >> "${path.join(base, 'rm.txt')}"\n`, { mode: 0o755 });
  return { base, home, data, bin, tmp };
}
function runReport({ base, home, bin, tmp }, withClip) {
  const script = path.join(home, 'report.sh');
  fs.writeFileSync(script, reportSh(), { mode: 0o755 });
  const clip = path.join(home, 'clip.txt');
  if (withClip) fs.writeFileSync(path.join(bin, 'xclip'), `#!/bin/sh\ncat > "${clip}"\n`, { mode: 0o755 });
  const r = spawnSync('sh', [script], { encoding: 'utf8', env: { PATH: bin, HOME: home, TMPDIR: tmp } });
  assert.deepEqual(fs.readFileSync(path.join(base, 'rm.txt'), 'utf8').trim().split('\n'), fs.readdirSync(tmp).map((n) => `-f ${path.join(tmp, n)}`), '제 임시 파일 하나만 지움');
  return { r, clip: fs.existsSync(clip) ? fs.readFileSync(clip, 'utf8') : null };
}

test('W48 report.sh: 세 파일을 합쳐 (히치는 앞 30줄만) 클립보드에, 사용자 이름·홈 경로는 지움', () => {
  const h = fakeHome();
  const me = spawnSync('id', ['-un'], { encoding: 'utf8' }).stdout.trim();
  fs.writeFileSync(path.join(h.data, 'last_report.txt'), `[Tetrafall 성능 보고] v1\n저장 ${h.data}/x 그리고 /home/otheruser/y\n사용자 ${me} 가 했다\n`);
  fs.writeFileSync(path.join(h.data, 'hitches.txt'), Array.from({ length: 50 }, (_, i) => `히치줄 ${i + 1}`).join('\n') + '\n');
  fs.writeFileSync(path.join(h.data, 'motion_qa.txt'), '# 동작 QA\n#   1. ninja Hips 52\n');
  fs.appendFileSync(path.join(h.data, 'last_report.txt'), '경로 C:\\Users\\hong\\AppData\\Roaming\\Godot 그리고 D:\\Users\\hong\\Docs\n');
  const { r, clip } = runReport(h, true);
  assert.equal(r.status, 0, r.stderr);
  for (const out of [clip, r.stdout]) {
    assert.ok(out.includes('[Tetrafall 성능 보고] v1') && out.includes('히치줄 30') && !out.includes('히치줄 31') && out.includes('ninja Hips 52'), `합친 글:\n${out}`);
    assert.ok(out.includes('저장 ~/.local/share/godot/app_userdata/Tetrafall/x 그리고 ~/y'), `홈 경로 → ~:\n${out}`);
    assert.ok(!out.includes(h.home) && !out.includes('/home/') && !out.includes('otheruser'), '경로·이름이 남음');
    assert.ok(!out.includes('hong') && out.includes('경로 %APPDATA%\\Godot 그리고 %USERPROFILE%\\Docs'), `윈도우 경로 → %APPDATA%·%USERPROFILE%:\n${out}`);
    if (me.length >= 3) assert.ok(!out.includes(`사용자 ${me} `) && out.includes('<사용자>'), `사용자 이름 ${me} 가 남음`);
  }
  assert.ok(r.stdout.includes('[복사됨]'), '복사 안내');
  fs.rmSync(h.base, { recursive: true, force: true });
});

test('W48 report.sh: 저장 폴더가 없어도 안 죽고 (없음) 안내, 클립보드 도구가 없으면 직접 복사 안내', () => {
  const h = fakeHome();
  fs.rmSync(path.join(h.home, '.local'), { recursive: true, force: true });
  const { r, clip } = runReport(h, false);
  assert.equal(r.status, 0, r.stderr);
  assert.equal(clip, null);
  assert.ok(r.stdout.includes('(없음)') && r.stdout.includes('클립보드 도구 없음'), r.stdout);
  fs.rmSync(h.base, { recursive: true, force: true });
});

test('W48 빌드 버전: build_info.gd 의 TAG·COMMIT 을 내보내는 동안만 바꾸고 끝나면 (예외여도) 되돌림', () => {
  const real = fs.readFileSync(path.join(clientDir, BUILD_INFO_FILE), 'utf8');
  assert.ok(/^const TAG := "dev"$/m.test(real) && /^const COMMIT := ""$/m.test(real), '저장소 값은 dev·빈 커밋');
  const st = stampBuildInfo(real, 'v0.1.20-godot-preview', 'ab12cd3');
  assert.ok(st.includes('const TAG := "v0.1.20-godot-preview"') && st.includes('const COMMIT := "ab12cd3"'));
  assert.equal(stampBuildInfo(real, '', ''), real, '태그·커밋 없으면 그대로 (dev)');
  assert.throws(() => stampBuildInfo(real, 'v1"; OS.kill(0) #', ''), /쓸 수 없는/, '따옴표 든 태그는 거절 (GDScript 주입 막기)');
  assert.throws(() => stampBuildInfo(real, 'v1', 'zzzz'), /커밋/);
  const tmp = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'tf-bi-')), 'build_info.gd');
  fs.writeFileSync(tmp, real);
  withBuildInfo(tmp, 'v9', 'abcd', () => assert.ok(fs.readFileSync(tmp, 'utf8').includes('const TAG := "v9"')));
  assert.equal(fs.readFileSync(tmp, 'utf8'), real, '끝나면 되돌림');
  assert.ok(!fs.existsSync(tmp + '.orig'));
  assert.throws(() => withBuildInfo(tmp, 'v9', 'abcd', () => { throw new Error('내보내기 실패'); }), /내보내기 실패/);
  assert.equal(fs.readFileSync(tmp, 'utf8'), real, '실패해도 되돌림');
  fs.writeFileSync(tmp + '.orig', real); // 끊긴 지난 실행의 흔적
  fs.writeFileSync(tmp, st);
  withBuildInfo(tmp, '', '', () => {});
  assert.equal(fs.readFileSync(tmp, 'utf8'), real, '끊긴 지난 실행의 .orig 로 먼저 되돌림');
});

test('W48 태그 찾기: 환경 변수 → 태그 푸시 → 커밋 [release 태그] → git 태그 → dev', () => {
  const git = (msg, desc = '') => (a) => (a[0] === 'log' ? msg : desc);
  assert.equal(findTag({ TETRAFALL_TAG: 'v1' }, git('')), 'v1');
  assert.equal(findTag({ GITHUB_REF: 'refs/tags/v2-x' }, git('')), 'v2-x');
  assert.equal(findTag({}, git('v0.1.19 안내 [release v0.1.19-godot-preview]\n본문')), 'v0.1.19-godot-preview');
  assert.equal(findTag({}, git('그냥 커밋', 'v0.1.18\n')), 'v0.1.18');
  assert.equal(findTag({}, git('그냥 커밋', '')), 'dev');
  assert.equal(findTag({ TETRAFALL_TAG: 'a b; rm' }, git('')), 'dev', '이상한 글자는 무시');
});

// ---------- 늘 켜진 서버 (D1, docs/remake/server.md) ----------
const deploy = path.join(here, '../deploy');
const SCRIPTS = ['install.sh', 'tetrafall-update', 'tetrafall-doctor', 'tetrafall-voice', 'tetrafall-tunnel'];
const yml = () => fs.readFileSync(path.join(here, '../../../.github/workflows/release.yml'), 'utf8');

test('linux-arm64: 서버 + 웹만 (PC 클라·고도 내보내기 없음), 리눅스 묶음에는 deploy/ 가 들어감', () => {
  const t = TARGETS['linux-arm64'];
  assert.deepEqual([t.rid, t.preset, t.client, t.deploy], ['linux-arm64', null, [], true]);
  assert.equal(TARGETS.linux.deploy, true);
  assert.ok(!TARGETS.win.deploy);
  assert.match(readme(t), /install\.sh/);
  assert.deepEqual(parseArgs(['--targets', 'linux-arm64', '--no-godot']).targets, ['linux-arm64']);
  assert.deepEqual(parseArgs(['--targets', 'win-x64,linux-x64', '--no-godot']).targets, ['win', 'linux'], '묶음 이름으로 적어도 됨');
  assert.throws(() => parseArgs(['--targets', 'mac', '--no-godot']), /win, linux, linux-arm64/);
});

test('--server: 내보내는 동안만 build_info.gd SERVER 에. 안 주면 빈 값 그대로, 이상한 주소는 거절', () => {
  const src = fs.readFileSync(path.join(here, '../../client', BUILD_INFO_FILE), 'utf8');
  assert.match(src, /^const SERVER := ""/m, '레포에는 주소를 안 적음');
  assert.match(stampBuildInfo(src, 'v1', 'abc1234'), /^const SERVER := ""/m);
  assert.match(stampBuildInfo(src, 'v1', 'abc1234', 'wss://203-0-113-7.sslip.io'), /^const SERVER := "wss:\/\/203-0-113-7\.sslip\.io"/m);
  for (const bad of ['https://a.b', 'wss://a b', 'wss://a/"+x', 'wss://']) {
    assert.ok(!SERVER_RE.test(bad), bad);
    assert.throws(() => stampBuildInfo(src, 'v1', '', bad), /서버 주소/);
    assert.throws(() => parseArgs(['--no-godot', '--server', bad]), /--server/);
  }
});

test('SHA256SUMS: sha256sum -c 가 읽는 모양', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'tf-sum-'));
  try {
    fs.writeFileSync(path.join(dir, 'a.zip'), 'abc');
    assert.equal(sha256Sums([path.join(dir, 'a.zip')]), 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad  a.zip\n');
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('설치 스크립트: bash -n, 서버는 이 컴퓨터 안에서만 염, 이메일·IP 가 없음', () => {
  for (const f of SCRIPTS) {
    const file = path.join(deploy, f);
    const s = fs.readFileSync(file, 'utf8');
    if (process.platform !== 'win32') {
      assert.equal(spawnSync('bash', ['-n', file]).status, 0, f);
      assert.ok(fs.statSync(file).mode & 0o100, `${f} 실행 권한`);
    }
    assert.match(s, /\nmain "\$@"\n$|\nexit \$BAD\n$/, `${f}: 받다가 끊긴 파일이 반만 돌지 않게 (일은 맨 끝 줄에서 시작)`);
    assert.ok(!/[\w.]+@[\w-]+\.\w/.test(s), `${f}: 메일 주소`);
    const ips = (s.match(/\b\d{1,3}(\.\d{1,3}){3}\b/g) || []).filter((ip) => ip !== '127.0.0.1');
    assert.deepEqual(ips, [], `${f}: IP 주소`);
  }
  const ins = fs.readFileSync(path.join(deploy, 'install.sh'), 'utf8');
  assert.match(ins, /env_set TF_BIND 127\.0\.0\.1/);
  assert.match(ins, /sha256sum -c/);
  const [sslip, nip] = [ins.indexOf('$dash.sslip.io'), ins.indexOf('$dash.nip.io')];
  assert.ok(sslip > 0 && nip > sslip && ins.indexOf('"$ip"', nip) > nip && ins.indexOf('tetrafall-tunnel" on') > nip, '주소 순서: sslip → nip → IP → 터널');
  const unit = fs.readFileSync(path.join(deploy, 'tetrafall.service'), 'utf8');
  for (const l of ['Restart=always', 'RestartSec=2', 'KillSignal=SIGTERM', 'User=tetrafall', 'EnvironmentFile=/etc/tetrafall.env']) assert.ok(unit.split('\n').includes(l), l);
  const caddy = fs.readFileSync(path.join(deploy, 'Caddyfile'), 'utf8');
  assert.match(caddy, /reverse_proxy 127\.0\.0\.1:3000 \{\s+stream_close_delay 5m/);
});

// 상자에서 끝까지 돌리는 것은 deploy-check.sh (도커 필요). 여기서는 그것이 읽는 안내 글과 스크립트의 모양만
test('deploy-check.sh: 안내 글 (server.md) 에서 명령·화면을 찾을 수 있음, 이 컴퓨터의 프록시·IP 가 안 적힘', () => {
  const file = path.join(here, 'deploy-check.sh');
  const s = fs.readFileSync(file, 'utf8');
  assert.match(s, /\nmain "\$@"\n$/);
  if (process.platform !== 'win32') {
    assert.equal(spawnSync('bash', ['-n', file]).status, 0);
    assert.ok(fs.statSync(file).mode & 0o100, '실행 권한');
  }
  const ips = (s.match(/\b\d{1,3}(\.\d{1,3}){3}\b/g) || []).filter((ip) => ip !== '127.0.0.1');
  assert.deepEqual(ips, []);
  assert.deepEqual([...s.matchAll(/127\.0\.0\.1:(\d+)/g)].map((m) => m[1]).filter((p) => p !== '3000'), [], '프록시 포트');
  const doc = fs.readFileSync(path.join(here, '../../../docs/remake/server.md'), 'utf8');
  const blocks = (h) => [...(doc.split(/^## /m).find((x) => x.startsWith(h)) ?? '').matchAll(/^```\w*\n([\s\S]*?)^```/gm)].map((m) => m[1]);
  const used = [...s.matchAll(/doc_block '([^']+)' (\d)/g)];
  assert.ok(used.length >= 6);
  for (const [, h, n] of used) assert.ok(blocks(h)[n - 1]?.trim(), `server.md '${h}' 의 ${n} 번째 토막`);
  assert.ok(!/curl[^|\n]*\| *grep -\w*m/.test(doc), 'curl | grep -m: 목록이 길면 curl 이 (23) 오류를 띄움');
});

// tetrafall-update 를 진짜로 돌림: /opt·/etc 대신 임시 폴더 (TF_PREFIX), systemctl 은 current 의 서버를 켜고 끄는 가짜, 서버는 /health 만 답하는 작은 node 스크립트
const canUpdate = process.platform === 'linux' && ['jq', 'unzip', 'curl', 'flock'].every((t) => spawnSync('sh', ['-c', `command -v ${t}`]).status === 0);
test('tetrafall-update: 새 판으로 바꿈 · 깨진 묶음이면 앞 판으로 되돌림 · SHA 다르면 안 풂 · 앞 판 3개만', { skip: !canUpdate, timeout: 120_000 }, () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'tf-update-'));
  const plat = process.arch === 'arm64' ? 'linux-arm64' : 'linux-x64';
  const port = 20000 + (process.pid % 20000);
  const p = (...a) => path.join(dir, ...a);
  const current = () => path.basename(fs.readlinkSync(p('root/opt/tetrafall/current')));
  const env = {
    ...process.env,
    PATH: `${p('bin')}:${process.env.PATH}`,
    TF_PREFIX: p('root'),
    TF_UPDATE_API: `file://${p('api.json')}`,
    TF_UPDATE_DL: `file://${p('dl')}`,
    TF_HEALTH_SEC: '4',
  };
  const update = (...a) => spawnSync('bash', [path.join(deploy, 'tetrafall-update'), ...a], { env, encoding: 'utf8' });
  const release = (tag, server) => {
    const box = p('dl', tag, `tetrafall-${plat}`);
    fs.mkdirSync(path.join(box, 'deploy'), { recursive: true });
    fs.writeFileSync(path.join(box, 'version.json'), JSON.stringify({ tag, commit: '' }));
    fs.writeFileSync(path.join(box, 'deploy', 'tetrafall.service'), `# ${tag}\n`);
    fs.writeFileSync(path.join(box, 'Tetrafall.Server'), server, { mode: 0o755 });
    const zip = p('dl', tag, `tetrafall-${plat}.zip`);
    writeZip(box, zip);
    fs.writeFileSync(p('dl', tag, 'SHA256SUMS'), sha256Sums([zip]));
    const list = fs.existsSync(p('api.json')) ? JSON.parse(fs.readFileSync(p('api.json'), 'utf8')) : [];
    fs.writeFileSync(p('api.json'), JSON.stringify([{ tag_name: tag, draft: false, prerelease: true, assets: [{ name: `tetrafall-${plat}.zip` }] }, ...list]));
  };
  const good = (players = 0) => `#!${process.execPath}
const v = JSON.parse(require('fs').readFileSync(__dirname + '/version.json', 'utf8'));
require('http').createServer((q, r) => r.end(JSON.stringify({ ok: true, tag: v.tag, players: ${players} }))).listen(${port}, '127.0.0.1');
`;
  try {
    fs.mkdirSync(p('bin'));
    fs.mkdirSync(p('root/etc'), { recursive: true });
    fs.writeFileSync(p('root/etc/tetrafall.env'), `PORT=${port}\n`);
    fs.writeFileSync(
      p('bin/systemctl'),
      `#!/bin/bash
echo "$*" >> '${p('calls')}'
[ "$1" = restart ] || exit 0
if [ -f '${p('pid')}' ]; then kill "$(cat '${p('pid')}')" 2> /dev/null; fi
cp "$(readlink -f '${p('root/opt/tetrafall/current')}')/Tetrafall.Server" '${p('running.cjs')}'
cp "$(readlink -f '${p('root/opt/tetrafall/current')}')/version.json" '${p('version.json')}'
'${p('running.cjs')}' > /dev/null 2>&1 9>&- &
echo $! > '${p('pid')}'
`,
      { mode: 0o755 },
    );
    fs.writeFileSync(p('bin/journalctl'), '#!/bin/sh\necho 마지막 기록 한 줄\n', { mode: 0o755 });

    release('v1', good());
    let r = update();
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.equal(current(), 'v1');
    assert.equal(fs.readFileSync(p('root/etc/systemd/system/tetrafall.service'), 'utf8'), '# v1\n');
    assert.match(update().stdout, /이미 v1/, '또 돌려도 바뀐 것 없음');

    release('v2', good());
    assert.equal(update().status, 0);
    assert.equal(current(), 'v2');

    release('v3-bad', '#!/bin/sh\nexit 1\n');
    r = update();
    assert.equal(r.status, 1);
    assert.match(r.stdout, /마지막 기록 한 줄/);
    assert.match(r.stderr, /앞 판 v2 으로 되돌렸어요/);
    assert.equal(current(), 'v2');
    assert.ok(!fs.existsSync(p('root/opt/tetrafall/releases/v3-bad')), '깨진 판은 안 남음 → 다음에 다시 받음');
    assert.equal(fs.readFileSync(p('root/etc/systemd/system/tetrafall.service'), 'utf8'), '# v2\n', '서비스 파일도 앞 판 것으로');
    assert.equal(JSON.parse(spawnSync('curl', ['-s', '--noproxy', '*', `http://127.0.0.1:${port}/health`], { encoding: 'utf8' }).stdout).tag, 'v2', '앞 판이 정말 켜져 있음');

    release('v4', good(2)); // 켜지면 두 명이 노는 중이라고 답함
    fs.appendFileSync(p('dl/v4', `tetrafall-${plat}.zip`), 'x');
    r = update('v4');
    assert.equal(r.status, 1);
    assert.match(r.stderr, /SHA256 이 다름/);
    assert.equal(current(), 'v2');
    fs.writeFileSync(p('dl/v4/SHA256SUMS'), sha256Sums([p('dl/v4', `tetrafall-${plat}.zip`)]));
    assert.equal(update('v4').status, 0);

    release('v5', good());
    r = update();
    assert.equal(r.status, 3);
    assert.match(r.stdout, /지금 2명이 놀고 있어서/);
    assert.equal(current(), 'v4');
    for (const t of ['v5', 'v6', 'v7']) {
      if (t !== 'v5') release(t, good());
      assert.equal(update('--now').status, 0, t);
    }
    assert.deepEqual(fs.readdirSync(p('root/opt/tetrafall/releases')).sort(), ['v4', 'v5', 'v6', 'v7'], '지금 판 + 앞 판 3개');
    assert.deepEqual(fs.readdirSync(p('root/opt/tetrafall')).sort(), ['.lock', 'current', 'releases'], '임시 폴더가 안 남음');
  } finally {
    if (fs.existsSync(p('pid'))) spawnSync('kill', [fs.readFileSync(p('pid'), 'utf8').trim()]);
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('release.yml: arm64 묶음을 ARM 러너에서 켜 본 뒤 올림, SHA256SUMS·install.sh 도 붙임', () => {
  const y = yml();
  assert.match(y, /--targets win,linux,linux-arm64/);
  assert.match(y, /runs-on: ubuntu-24\.04-arm/);
  assert.match(y, /package\.mjs --smoke .*tetrafall-linux-arm64\.zip/);
  for (const f of ['tetrafall-win-x64.zip', 'tetrafall-linux-x64.zip', 'tetrafall-linux-arm64.zip', 'SHA256SUMS', 'install.sh']) assert.ok(y.includes(`dist/${f}`), f);
});
