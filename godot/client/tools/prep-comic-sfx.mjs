// 인쇄 만화판 소리 만들기 (A1, 2026-12-23): CC0 원본을 겹쳐 godot/client/audio/comic/*.wav·ogg + comic.json 의 sfx·sources 칸
//   node tools/prep-comic-sfx.mjs <원본 폴더>   굽기 (원본 폴더 = 아래 SOURCES 의 dir 마다 빈 폴더에 받아 푼 것. repo 는 이 레포 client/assets/sfx)
//   node tools/prep-comic-sfx.mjs --report      구운 파일 재기 (원본 없이 됨). 기준을 못 지키면 종료 코드 1
//   node tools/prep-comic-sfx.mjs --reel <출력.mp3>   들어 볼 묶음 하나로 (사이에 쉼)
// 타격음 = 세 겹: 짧은 '딱' (snap, 맨 앞) + 낮은 '쿵' (thump) + 물건 (탱크 깡통 can · 닌자 슬리퍼 slip · 맨주먹 fist).
// 귀로 못 들으니 수치로 지킴: 시작 5ms 안에 최고값의 절반, 200Hz 아래가 약→중→강, 강 − 약 6dB 이상, 최고값 −1dB 이하, 합계 2.5MB 이하.
// 파일을 바꾸면 --headless --import 로 다시 가져오기. comic.json 의 다른 칸 (사건 → 소리, 비명 규칙, 곡) 은 손으로 고침 — 여기서 안 건드림
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const OUT = path.join(HERE, '../audio/comic');
const TABLE = path.join(OUT, 'comic.json');
const REPO_SFX = path.join(HERE, '../../../client/assets/sfx');
const SR = 44100;
const LIMIT = { peakDb: -1, onsetMs: 5, lowStepDb: 0, lowSpanDb: 6, totalBytes: 2.5 * 1024 * 1024 };
const TIERS = ['light', 'mid', 'heavy'];

const OGA = 'https://opengameart.org/content/';
const cc0 = (dir, by, url, file) => ({ dir, by, url, file, license: 'CC0 1.0' });
// 원본 묶음 (전부 그 페이지에 CC0 라고 적힌 것, 2026-12-23 확인). dir = 원본 폴더 안 폴더, file = 받은 파일
export const SOURCES = {
  impact: cc0(null, 'Kenney', 'https://kenney.nl/assets/impact-sounds', '레포 client/assets/sfx/impact*'),
  jingle: cc0(null, 'Kenney', 'https://kenney.nl/assets/music-jingles', '레포 client/assets/sfx/jingles_*'),
  punch: cc0('punch/x/qubodupPunch', 'qubodup', OGA + 'punch', 'qubodupPunch.7z'),
  qimpact: cc0('impact/x/qubodupImpact', 'qubodup', OGA + 'impact', 'qubodupImpact.7z'),
  hits37: cc0('hits37/x/hits', 'Independent.nu (올린이 qubodup)', OGA + '37-hitspunches', 'independent_nu_ljudbank-hits_and_punches.7z'),
  wood35: cc0('wood35/x/wood_impact', 'Independent.nu (올린이 qubodup)', OGA + '35-wooden-crackshitsdestructions', 'independent_nu_ljudbank-wood_crack_hit_destruction.7z'),
  thwack: cc0('thwack/x/PCM', 'AntumDeluge', OGA + 'thwack-sounds', 'thwack-1.0.zip'),
  metal27: cc0('metal27/x/27-Metal-Audio-Samples-blacklodgegames.com', 'blacklodgegames', OGA + '27-metal-audio-samples-sfx', '27-Metal-Audio-Samples-blacklodgegames.com_.zip'),
  rd100: cc0('cc100a/x', 'rubberduck', OGA + '100-cc0-sfx', '100-CC0-SFX_0.zip'),
  rd100b: cc0('cc100b/x', 'rubberduck', OGA + '100-cc0-sfx-2', 'sfx_100_v2.zip'),
  rd75: cc0('break75/x', 'rubberduck', OGA + '75-cc0-breaking-falling-hit-sfx', 'sfx_breaking_and_falling.zip'),
  drums: cc0('drums/x', 'fvcalderan', OGA + '52-cc0-drums-and-synths', '52_cc0_drums_and_synths_.zip'),
  swish: cc0('swishes/x/swishes', 'artisticdude', OGA + 'swishes-sound-pack', 'swishes.zip'),
  gastric: cc0('gastric', 'LFA', OGA + 'gastric-distress', 'gastricdistress_bylfa_0.wav'),
  squeak: cc0('squeak/x/squeak toy', 'bart', OGA + 'squeak-toy-sounds', 'squeak_toy.zip'),
  spring: cc0('springs/x/door springs', 'bart', OGA + 'spring-sounds', 'door_springs.7z'),
  balloon: cc0('balloon', 'AntumDeluge (불기 d.n.audio.uk · 터짐 Gniffelbaf)', OGA + 'balloon-sounds', 'balloon_inflate.flac, balloon_pop.flac'),
  book: cc0('bookflip/x', 'Voltiment555', OGA + 'book-flip-sounds', 'BookFlip_SFX.zip'),
  paper: cc0('paper/x/WAV', 'Luckius', OGA + 'various-paper-sound-effects', 'sounds_6.zip'),
  distant: cc0('distant', 'NenadSimic', OGA + 'muffled-distant-explosion', 'NenadSimic - Muffled Distant Explosion.wav'),
  applause: cc0('applause', 'eXpl0it3r', OGA + 'applause-in-a-large-hall-or-church', 'applause-clapping-church-crowd-immersive.wav'),
  yell: cc0('yell/x/yelling sounds', 'HaelDB', OGA + 'male-gruntyelling-sounds', 'yelling sounds.zip (OGA-BY 3.0 과 CC0 중 CC0 로 씀)'),
  strain: cc0('strain/x', 'qubodup', OGA + '15-vocal-male-strainhurtpainjump-sounds', 'slightscreams.7z'),
  preben: cc0('preben/x', 'EmoPreben', OGA + 'pain-sounds-by-emopreben', 'painsounds.zip'),
};

// ---------- 겹 (층) 하나: [원본, 파일, {값}] ----------
// at 늦춤 ms · g 크기 dB · hp·lp 거르기 Hz · ss·len 원본에서 자를 곳 (초) · rate 빠르기 (높낮이도 같이) · to 끝날 때 빠르기 (미끄러짐) · fade 끝 줄임 초 · vib [Hz, 폭]
const MT = (n) => `dull_metal_collision_${n}_44k_32bit_stereo.wav`;
const SNAP = [ // '딱' (맨 앞 40ms)
  ['thwack', 'thwack-01.wav', { len: 0.05, fade: 0.035, hp: 700 }],
  ['rd100', 'hit_01.ogg', { len: 0.05, fade: 0.035, hp: 700 }],
  ['rd100', 'hit_02.ogg', { len: 0.05, fade: 0.035, hp: 700 }],
];
const snap = (i, g) => [SNAP[i][0], SNAP[i][1], { ...SNAP[i][2], g }];
// 물건마다 겹 (세기 순서대로 두 가지씩)
const OBJ = {
  fist: [['punch', 'qubodupPunch01.flac', { hp: 180 }], ['qimpact', 'qubodupImpactMeat02.flac', { hp: 180 }]],
  can: [['metal27', MT('05'), { hp: 250, rate: 0.95 }], ['metal27', MT('04'), { hp: 250, rate: 0.9 }], ['rd100', 'metal_07.ogg', { hp: 220, rate: 0.95 }], ['rd100', 'metal_12.ogg', { hp: 220 }]],
  slip: [['qimpact', 'qubodupImpactMeat01.flac', { hp: 500, rate: 1.15 }], ['thwack', 'thwack-10.wav', { hp: 400, rate: 1.1 }]],
};
const objLayer = (o, i, len, g, rate = 1) => {
  const [s, f, p] = OBJ[o][i % OBJ[o].length];
  return [s, f, { ...p, len, fade: len * 0.6, rate: (p.rate ?? 1) * rate, g }];
};
const PUNCH = (k, i) => ['impact', `impactPunch_${k}_00${i}.ogg`];

const FILES = {}; // 이름 → {key, layers, …}
const add = (key, i, layers, o = {}) => { FILES[`${key.replace(/\./g, '_')}_${i}`] = { key, layers, gain: 1, ext: 'wav', ...o }; };

for (const o of Object.keys(OBJ)) {
  // 약: 딱이 앞서고 쿵은 살짝
  for (let i = 0; i < 2; i++) add(`hit.${o}.light`, i, [snap(i, 0), objLayer(o, i, 0.16, -3, 1.1), [...PUNCH('medium', i), { len: 0.14, fade: 0.1, g: -9, rate: 1.15 }]], { len: 0.2, fade: 0.1, gain: 0.5, drive: 1.2 });
  // 중
  for (let i = 0; i < 2; i++) add(`hit.${o}.mid`, i, [snap(i + 1, 0), objLayer(o, i + 1, 0.24, -2), [...PUNCH('heavy', i), { len: 0.26, fade: 0.18, g: -2 }]], { len: 0.3, fade: 0.16, gain: 0.7, drive: 1.6 });
  // 강 (날리기): 쿵이 이김
  for (let i = 0; i < 2; i++) add(`hit.${o}.heavy`, i, [snap(i, 0), objLayer(o, i + 2, 0.4, -2, 0.9), [...PUNCH('heavy', i + 2), { len: 0.5, fade: 0.3, g: 3, rate: 0.85 }], ['impact', `impactSoft_heavy_00${i}.ogg`, { len: 0.5, fade: 0.3, g: 2 }]], { len: 0.55, fade: 0.3, gain: 0.95, drive: 2.4 });
  // 치명·카운터: 강 + 쨍
  add(`hit.${o}.crit`, 0, [snap(2, 1), objLayer(o, 3, 0.45, -1, 0.85), [...PUNCH('heavy', 4), { len: 0.55, fade: 0.3, g: 4, rate: 0.8 }], ['impact', 'impactSoft_heavy_002.ogg', { len: 0.55, fade: 0.3, g: 3, rate: 0.9 }], ['rd100', 'gong_02.ogg', { len: 0.5, fade: 0.4, g: -8, rate: 1.5, hp: 400 }]], { len: 0.65, fade: 0.35, gain: 1, drive: 2.6 });
}
// 멈칫이 끝나고 날아갈 때 묵직한 꼬리음 '쿠웅'
for (let i = 0; i < 2; i++) add('tail', i, [['hits37', `hit${20 + i * 14}.mp3.flac`, { len: 0.8, fade: 0.6, lp: 900, g: 0 }], ['impact', `impactMining_00${i}.ogg`, { len: 0.8, fade: 0.5, g: 1, lp: 1200 }], ['swish', `swish-${i ? 9 : 7}.wav`, { g: -6, rate: 0.55 }]], { len: 0.85, fade: 0.5, gain: 0.8, drive: 1.6, ext: 'ogg' });
add('tail.crit', 0, [['distant', 'a.wav', { len: 1.2, fade: 0.9, g: 2 }], ['hits37', 'hit21.mp3.flac', { len: 0.9, fade: 0.6, lp: 1500, g: 0 }], ['impact', 'impactMining_002.ogg', { len: 0.8, fade: 0.5, g: 1, lp: 1500 }], ['swish', 'swish-3.wav', { g: -5, rate: 0.5 }]], { len: 1.1, fade: 0.7, gain: 0.95, drive: 2, ext: 'ogg' });
// 휘두름: 만화 '후웅' (낮게 늘림)·슬리퍼 '휙'
for (let i = 0; i < 2; i++) {
  add('swing.can', i, [['swish', `swish-${[5, 8][i]}.wav`, { rate: 0.6, g: 0 }], ['swish', `swish-${[12, 13][i]}.wav`, { rate: 0.5, g: -9, at: 20 }]], { gain: 0.5, soft: true });
  add('swing.slip', i, [['swish', `swish-${[10, 11][i]}.wav`, { rate: 0.85, to: 1.2, g: 0 }], ['rd100b', 'sfx100v2_air_03.ogg', { len: 0.12, fade: 0.08, g: -10, lp: 6000 }]], { gain: 0.45, soft: true });
  add('swing.fist', i, [['swish', `swish-${[4, 6][i]}.wav`, { rate: 0.8, g: 0 }]], { gain: 0.45, soft: true });
}
// 비명 (짧은 것 = 날아갈 때 '우왁·으악·에엑'): 남자 목소리만, 살짝 높여 우습게. 아파하는 신음은 안 씀
const hit = (i, s, f, p, o = {}) => add('voice.hit', i, [[s, f, p]], { gain: 0.62, voice: true, fade: 0.08, ...o });
hit(0, 'yell', '1yell4.wav', { rate: 1.05, len: 0.62 });
hit(1, 'yell', '1yell10.wav', { rate: 1.1, to: 1.2, len: 0.5 });
hit(2, 'yell', '2yell1.wav', { rate: 1.05, to: 1.25, len: 0.42 });
hit(3, 'yell', '3grunt1.wav', { rate: 1.2, to: 1.0, len: 0.42 });
hit(4, 'yell', '3grunt3.wav', { rate: 1.15, len: 0.42 });
hit(5, 'yell', '1yell2.wav', { rate: 1.2, to: 1.35, len: 0.45 });
hit(6, 'preben', 'Painsounds v2 - Track 2 - Hurgh.ogg', { rate: 1.3, to: 1.1, len: 0.5 });
hit(7, 'strain', 'slightscream-06.flac', { rate: 1.3, to: 1.1, len: 0.45 });
// 긴 것 (낙사 '우와아아악…'): 점점 낮아지며 멀어짐 + 메아리
const fall = (i, f, p) => add('voice.fall', i, [['yell', f, p]], { gain: 0.6, voice: true, ext: 'ogg', echo: [190, 0.42, 4], far: 0.55, fade: 0.5 });
fall(0, '3yell1.wav', { rate: 1.12, to: 0.68, len: 1.4, vib: [7, 0.03] });
fall(1, '3yell14.wav', { rate: 0.95, to: 0.55, len: 1.2, vib: [6, 0.04] });
fall(2, '2yell3.wav', { rate: 1.05, to: 0.6, len: 0.95, vib: [8, 0.03] });
fall(3, '1yell5.wav', { rate: 0.95, to: 0.55, len: 0.8, vib: [6, 0.05] });
fall(4, '3yell2.wav', { rate: 1.15, to: 0.65, len: 1.2, vib: [7, 0.03] });
add('ko.star', 0, [['rd100', 'bell_01.ogg', { len: 0.7, fade: 0.5, g: 0 }], ['rd100b', 'sfx100v2_glass_01.ogg', { len: 0.35, fade: 0.25, g: -4, rate: 1.4 }]], { gain: 0.3, ext: 'ogg' });
// 옥상: 난간 금 '빠직' · 부서짐 '와장창' · 붕괴 예고 '우지끈' · 무너짐 · 볼링 '따악 우르르'
for (let i = 0; i < 2; i++) {
  add('rail.crack', i, [['rd75', `bfh1_wood_breaking_0${i + 3}.ogg`, { len: 0.3, fade: 0.15, g: -2 }], ['rd75', `bfh1_rock_breaking_0${i + 2}.ogg`, { len: 0.4, fade: 0.25, g: 0, rate: 0.9 }], ['impact', `impactPunch_medium_00${i}.ogg`, { len: 0.3, fade: 0.2, g: -2 }]], { len: 0.45, fade: 0.2, gain: 0.6, drive: 1.5 });
  add('rail.break', i, [snap(1, 0), ['impact', `impactPunch_heavy_00${i}.ogg`, { g: 2, rate: 0.85 }], ['rd75', `bfh1_rock_falling_0${i ? 3 : 1}.ogg`, { g: 0, at: 60 }], ['rd75', `bfh1_metal_falling_0${i + 1}.ogg`, { g: 0, at: 30 }], ['rd75', `bfh1_falling_0${i ? 5 : 4}.ogg`, { g: -4, at: 160 }], ['wood35', `impactwood0${i ? 8 : 7}.mp3.flac`, { len: 0.9, fade: 0.6, g: -2 }]], { len: 1.4, fade: 0.6, gain: 0.95, drive: 2, ext: 'ogg' });
  add('bowl', i, [snap(1, 0), ['impact', `impactWood_heavy_00${i + 3}.ogg`, { g: 1 }], ['impact', `impactWood_light_00${i}.ogg`, { g: -1, rate: 1.2, at: 12 }], ['rd75', `bfh1_wood_falling_0${i + 1}.ogg`, { g: -3, at: 50, rate: 1.1 }]], { len: 0.65, fade: 0.3, gain: 0.8, drive: 1.7 });
}
add('crumble.warn', 0, [['distant', 'a.wav', { len: 2.6, fade: 1.2, g: 0, rate: 0.8 }], ['wood35', 'crack01.mp3.flac', { ss: 0.15, len: 0.8, fade: 0.3, g: -4, at: 200, rate: 0.75 }], ['wood35', 'crack06.mp3.flac', { ss: 0.12, len: 0.5, fade: 0.2, g: -3, at: 1150, rate: 0.7 }], ['wood35', 'crack05.mp3.flac', { ss: 0.4, len: 0.45, fade: 0.2, g: 0, at: 2000, rate: 0.7 }], ['rd100b', 'sfx100v2_loop_ambient_03.ogg', { len: 2.9, fade: 0.4, g: -3, rate: 0.8 }]], { len: 2.9, fade: 0.4, gain: 0.6, drive: 1.6, ext: 'ogg', in: 1.6, soft: true });
add('crumble', 0, [snap(1, -2), ['wood35', 'impactwood05.mp3.flac', { len: 1.6, fade: 1, g: 0, rate: 0.85 }], ['rd75', 'bfh1_rock_falling_01.ogg', { g: 0, at: 80, rate: 0.85 }], ['rd75', 'bfh1_rock_falling_03.ogg', { g: -1, at: 380, rate: 0.8 }], ['rd75', 'bfh1_falling_01.ogg', { g: -3, at: 650, rate: 0.85 }], ['distant', 'a.wav', { len: 2, fade: 1.4, g: 2 }]], { len: 2, fade: 0.9, gain: 0.9, drive: 2, ext: 'ogg' });
// 카드: 꽥(오리) · 텅(냄비) · 뿅(바꿔치기) · 화분 떨어짐 휘익 → 쨍그랑 · 스프링 쿵 · 뿌웅 · 메아리 · 풍선
add('card.duck', 0, [['squeak', 'squeak toy - squeak2.wav', { rate: 0.55, to: 0.42, g: 0 }], ['squeak', 'squeak toy - squeak1.wav', { rate: 0.5, to: 0.38, g: -2, at: 260 }]], { len: 1.1, fade: 0.3, gain: 0.7, drive: 1.5, ext: 'ogg' });
add('card.pot', 0, [snap(1, 0), ['rd100', 'pot_02.ogg', { g: 1, rate: 0.9 }], ['rd100', 'pot_01.ogg', { g: 0, rate: 0.75 }], ['metal27', MT('08'), { g: -6, rate: 0.8 }], ['impact', 'impactPunch_heavy_001.ogg', { g: -1 }]], { len: 0.8, fade: 0.4, gain: 0.9, drive: 1.6, ext: 'ogg' });
add('card.swap', 0, [['rd100', 'plop_01.ogg', { g: 0, rate: 0.8, to: 1.6 }], ['swish', 'swish-9.wav', { g: -4, rate: 0.5, to: 1.2, at: 40 }], ['rd100', 'plop_02.ogg', { g: -1, at: 210, rate: 1.1, to: 2 }]], { len: 0.6, fade: 0.15, gain: 0.75 });
add('card.plant', 0, [['rd100b', 'sfx100v2_glass_01.ogg', { rate: 0.62, to: 0.26, g: 0, hp: 1200, vib: [11, 0.03] }], ['swish', 'swish-11.wav', { rate: 0.6, to: 0.4, g: -8 }]], { len: 0.45, fade: 0.1, in: 0.06, gain: 0.35, soft: true });
add('plant.crash', 0, [snap(1, 0), ['rd100', 'dishes_01.ogg', { g: 0, rate: 0.8 }], ['rd75', 'bfh1_glass_falling_01.ogg', { g: -4, at: 90, rate: 0.8 }], ['rd75', 'bfh1_rock_hit_01.ogg', { g: 0, rate: 0.7 }], ['impact', 'impactPunch_medium_002.ogg', { g: 0 }]], { len: 0.8, fade: 0.4, gain: 0.8, drive: 1.5, ext: 'ogg' });
add('stomp', 0, [snap(0, -2), ['impact', 'impactSoft_heavy_001.ogg', { g: 3 }], ['impact', 'impactPunch_heavy_000.ogg', { g: 2, rate: 0.85 }], ['spring', 'door spring - Region #5.wav', { g: -1, rate: 0.7, to: 1.1 }], ['rd100', 'spring_05.ogg', { g: -3, rate: 0.9, at: 60 }]], { len: 0.7, fade: 0.35, gain: 0.9, drive: 2, ext: 'ogg' });
[[0.06, 0.8], [2.28, 0.68], [10.4, 0.44]].forEach(([ss, len], i) => add('fart', i, [['gastric', 'a.wav', { ss, len, fade: 0.12, lp: 2600, g: 0, rate: 1.05, to: i === 2 ? 1.5 : 0.85 }]], { gain: 0.75, drive: 1.8, fade: 0.08, ext: 'ogg' }));
add('echo', 0, [['swish', 'swish-7.wav', { rate: 0.6, g: 0, lp: 1500 }], ['impact', 'impactPunch_medium_003.ogg', { g: -3, lp: 700 }]], { echo: [90, 0.5, 3], len: 0.6, fade: 0.3, gain: 0.5, soft: true });
add('balloon', 0, [['balloon', 'inflate.flac', { ss: 0.3, len: 0.34, rate: 1.1, to: 1.5, g: 0, fade: 0.05 }], ['rd100', 'plop_01.ogg', { g: -3, at: 230 }]], { len: 0.42, fade: 0.06, gain: 0.45 });
add('balloon.pop', 0, [['balloon', 'pop.flac', { len: 0.3, fade: 0.2, g: 0, rate: 1.2 }]], { gain: 0.7 });
// 종이·도장·매치
add('stamp', 0, [snap(1, -4), ['impact', 'impactWood_heavy_002.ogg', { g: 3 }], ['paper', 'Paper Sound - 1.wav', { g: -5, len: 0.2, fade: 0.15 }], ['rd100b', 'sfx100v2_wood_hit_01.ogg', { g: 0 }]], { len: 0.35, fade: 0.2, gain: 0.8, drive: 1.8 });
add('card.flip', 0, [['book', 'BookFlip2.wav', { len: 0.3, fade: 0.15, g: 0, hp: 300, rate: 1.2 }]], { gain: 0.5, len: 0.26, fade: 0.1 });
add('card.flip', 1, [['book', 'BookFlip12.wav', { len: 0.32, fade: 0.15, g: 0, hp: 300, rate: 1.25 }]], { gain: 0.5, len: 0.26, fade: 0.1 });
add('card.pick', 0, [['book', 'BookFlip9.wav', { len: 0.25, fade: 0.12, g: -4, hp: 300, rate: 1.3 }], snap(0, -2), ['impact', 'impactWood_light_001.ogg', { g: 1, at: 4 }], ['drums', 'cowbell3.ogg', { g: -7, at: 50, rate: 1.5 }]], { len: 0.35, fade: 0.15, gain: 0.7, drive: 1.4 });
add('card.other', 0, [['book', 'BookFlip4.wav', { len: 0.2, fade: 0.1, g: -4, hp: 300, rate: 1.2 }], ['impact', 'impactWood_light_002.ogg', { g: 0 }]], { len: 0.22, fade: 0.1, gain: 0.45 });
add('paper', 0, [['paper', 'Paper Sound - 2.wav', { len: 0.22, fade: 0.12, g: 0, hp: 250, rate: 1.2 }]], { len: 0.18, fade: 0.08, gain: 0.35 });
add('paper', 1, [['rd100', 'paper_01.ogg', { len: 0.22, fade: 0.12, g: 0, hp: 250, rate: 1.1 }]], { len: 0.18, fade: 0.08, gain: 0.35 });
add('cover', 0, [['book', 'BookFlip11.wav', { g: -5, hp: 250 }], ['impact', 'impactPunch_heavy_002.ogg', { g: 2, at: 330, rate: 0.85 }], ['rd100', 'slam_02.ogg', { g: 0, at: 330 }], ['jingle', 'jingles_STEEL05.ogg', { g: -2, at: 420 }], ['drums', 'cymbal0.ogg', { g: -8, at: 330 }]], { len: 1.5, fade: 0.4, gain: 0.7, drive: 1.4, ext: 'ogg', soft: true });
add('match.start', 0, [snap(1, -2), ['rd100', 'gong_01.ogg', { g: 1, rate: 0.7 }], ['drums', 'perc5.ogg', { g: 1 }], ['drums', 'perc1.ogg', { g: 0, at: 170 }], ['drums', 'perc1.ogg', { g: 1, at: 340, rate: 1.1 }]], { len: 1.7, fade: 0.8, gain: 0.75, drive: 1.5, ext: 'ogg' });
add('match.end', 0, [['jingle', 'jingles_STEEL02.ogg', { g: 1 }], ['drums', 'snare0.ogg', { g: -6 }], ['applause', 'a.wav', { ss: 6, len: 3.2, fade: 1.8, g: -4, at: 250 }]], { len: 3.4, fade: 1.4, gain: 0.7, ext: 'ogg' });
add('count', 0, [['drums', 'side-stick.ogg', { g: 0 }], ['impact', 'impactWood_light_000.ogg', { g: -2 }]], { len: 0.18, fade: 0.1, gain: 0.5 });
add('go', 0, [snap(0, -3), ['drums', 'cowbell1.ogg', { g: 0 }], ['drums', 'snare0.ogg', { g: -3 }], ['drums', 'kick4.ogg', { g: 2, len: 0.3, fade: 0.2 }]], { len: 0.45, fade: 0.2, gain: 0.65, drive: 1.5 });

// ---------- 소리 계산 ----------
const db = (v) => 20 * Math.log10(Math.max(1e-9, v));
const lin = (d) => 10 ** (d / 20);
const peakOf = (x) => x.reduce((m, v) => Math.max(m, Math.abs(v)), 0);

function decode(file, af = []) {
  const r = spawnSync('ffmpeg', ['-v', 'error', '-i', file, ...(af.length ? ['-af', af.join(',')] : []), '-ac', '1', '-ar', String(SR), '-f', 'f32le', '-'], { maxBuffer: 1 << 28 });
  if (r.status !== 0) throw new Error(`못 읽음 ${file}: ${r.stderr}`);
  return new Float32Array(r.stdout.buffer.slice(r.stdout.byteOffset, r.stdout.byteOffset + (r.stdout.length & ~3)));
}

// 앞 무음 자르기: 최고값의 th 배를 처음 넘는 곳 pre 초 앞부터
function trimHead(x, th, pre) {
  const lim = peakOf(x) * th;
  let i = 0;
  while (i < x.length && Math.abs(x[i]) < lim) i++;
  return x.slice(Math.max(0, i - Math.round(pre * SR)));
}

function fadeOut(x, sec) {
  const n = Math.min(x.length, Math.round(sec * SR));
  for (let i = 0; i < n; i++) x[x.length - 1 - i] *= (i / n) ** 1.5;
}

// 빠르기를 바꿔 다시 뽑기 (r0 → r1 로 미끄러짐, vib = 떨림)
function resample(x, r0, r1, vib) {
  const out = [];
  let p = 0;
  while (p < x.length - 1) {
    const i = Math.floor(p);
    out.push(x[i] + (x[i + 1] - x[i]) * (p - i));
    p += (r0 + (r1 - r0) * (p / x.length)) * (vib ? 1 + vib[1] * Math.sin((2 * Math.PI * vib[0] * out.length) / SR) : 1);
  }
  return Float32Array.from(out);
}

const cache = new Map();
function layer(root, [src, file, p], voice) {
  const dir = SOURCES[src].dir === null ? REPO_SFX : path.join(root, SOURCES[src].dir);
  const k = JSON.stringify([src, file, p]);
  if (cache.has(k)) return cache.get(k);
  let x = decode(path.join(dir, file), [p.hp && `highpass=f=${p.hp}`, p.lp && `lowpass=f=${p.lp}`].filter(Boolean));
  if (p.ss) x = x.slice(Math.round(p.ss * SR));
  x = trimHead(x, voice ? 0.12 : 0.2, 0.001);
  if (p.len) x = x.slice(0, Math.round(p.len * SR));
  const r = p.rate ?? 1;
  if (r !== 1 || p.to || p.vib) x = resample(x, r, p.to ?? r, p.vib);
  fadeOut(x, p.fade ?? 0.01);
  const g = lin(p.g ?? 0) / Math.max(1e-6, peakOf(x));
  x = x.map((v) => v * g);
  cache.set(k, x);
  return x;
}

function bake(root, f) {
  const parts = f.layers.map((l) => ({ x: layer(root, l, f.voice), at: Math.round(((l[2].at ?? 0) / 1000) * SR) }));
  const tail = f.echo ? Math.round((f.echo[0] / 1000) * SR) * f.echo[2] : 0;
  let y = new Float32Array(Math.max(...parts.map((p) => p.at + p.x.length)) + tail);
  for (const { x, at } of parts) for (let i = 0; i < x.length; i++) y[at + i] += x[i];
  if (f.far) { // 멀어짐: 뒤로 갈수록 작고 먹먹하게
    let lp = 0;
    const n = y.length - tail;
    for (let i = 0; i < y.length; i++) {
      const t = Math.min(1, i / n);
      lp += (y[i] - lp) * (1 - 0.8 * t);
      y[i] = lp * (1 - f.far * t);
    }
  }
  if (f.echo) {
    const [ms, fb, times] = f.echo;
    const d = Math.round((ms / 1000) * SR);
    const dry = y.slice();
    for (let n = 1; n <= times; n++) for (let i = d * n; i < y.length; i++) y[i] += dry[i - d * n] * fb ** n;
  }
  if (f.drive) { // 두껍게: 최고값 1 로 맞춘 뒤 부드럽게 눌러 담기
    const g = f.drive / peakOf(y);
    y = y.map((v) => Math.tanh(v * g));
  }
  if (f.len) y = y.slice(0, Math.round(f.len * SR));
  if (!f.soft && !f.voice) { // 타격: 최고값의 절반을 처음 넘는 곳이 맨 앞 2ms 가 되게 자름
    y = trimHead(y, 0.5, 0.002);
    for (let i = 0; i < 22; i++) y[i] *= i / 22;
  } else y = trimHead(y, 0.04, 0.002);
  for (let i = 0, n = Math.min(y.length, Math.round((f.in ?? 0) * SR)); i < n; i++) y[i] *= i / n; // 천천히 커짐
  fadeOut(y, f.fade ?? 0.03);
  const g = lin(f.ext === 'ogg' ? -2.5 : -1.1) / peakOf(y); // ogg 는 풀 때 조금 넘쳐서 여유
  return y.map((v) => v * g);
}

function wavBytes(x) {
  const b = Buffer.alloc(44 + x.length * 2);
  b.write('RIFF', 0); b.writeUInt32LE(36 + x.length * 2, 4); b.write('WAVEfmt ', 8); b.writeUInt32LE(16, 16);
  b.writeUInt16LE(1, 20); b.writeUInt16LE(1, 22); b.writeUInt32LE(SR, 24); b.writeUInt32LE(SR * 2, 28); b.writeUInt16LE(2, 32); b.writeUInt16LE(16, 34);
  b.write('data', 36); b.writeUInt32LE(x.length * 2, 40);
  for (let i = 0; i < x.length; i++) b.writeInt16LE(Math.round(Math.max(-1, Math.min(1, x[i])) * 32767), 44 + i * 2);
  return b;
}

// 200Hz 아래 에너지 (dB, 최고 크기 1초 기준): 2차 저역 거르개 두 번
function lowDb(x) {
  const w = (2 * Math.PI * 200) / SR, a = Math.sin(w) / Math.SQRT2, c = Math.cos(w), a0 = 1 + a;
  const B = [(1 - c) / 2 / a0, (1 - c) / a0, (1 - c) / 2 / a0], A = [(-2 * c) / a0, (1 - a) / a0];
  let y = x;
  for (let n = 0; n < 2; n++) {
    const o = new Float32Array(y.length);
    let x1 = 0, x2 = 0, y1 = 0, y2 = 0;
    for (let i = 0; i < y.length; i++) {
      const v = B[0] * y[i] + B[1] * x1 + B[2] * x2 - A[0] * y1 - A[1] * y2;
      x2 = x1; x1 = y[i]; y2 = y1; y1 = v; o[i] = v;
    }
    y = o;
  }
  return 10 * Math.log10(y.reduce((s, v) => s + v * v, 0) / SR + 1e-12);
}

function measure(rec) {
  const file = path.join(OUT, rec.file);
  const x = decode(file);
  const pk = peakOf(x);
  let on = 0;
  while (on < x.length && Math.abs(x[on]) < pk / 2) on++;
  return { sec: x.length / SR, peak: db(pk), onset: (on / SR) * 1000, low: lowDb(x), heard: lowDb(x) + db(rec.gain), bytes: fs.statSync(file).size };
}

const readTable = () => (fs.existsSync(TABLE) ? JSON.parse(fs.readFileSync(TABLE, 'utf8')) : {});

function build(root) {
  const only = process.env.ONLY; // 확인용: 이 글자가 든 이름만 다시 구움
  const sfx = {}, used = new Set();
  for (const [name, f] of Object.entries(FILES)) {
    const file = `${name}.${f.ext}`;
    const src = [...new Set(f.layers.map((l) => l[0]))];
    src.forEach((s) => used.add(s));
    (sfx[f.key] ??= []).push({ file, gain: f.gain, src });
    const to = path.join(OUT, file);
    if (only && !name.includes(only) && fs.existsSync(to)) continue;
    const wav = wavBytes(bake(root, f));
    if (f.ext === 'wav') fs.writeFileSync(to, wav);
    else {
      const r = spawnSync('ffmpeg', ['-v', 'error', '-y', '-i', '-', '-c:a', 'libvorbis', '-q:a', '3', '-map_metadata', '-1', '-fflags', '+bitexact', '-flags:a', '+bitexact', '-serial_offset', '1', to], { input: wav });
      if (r.status !== 0) throw new Error(`ogg 못 만듦 ${file}: ${r.stderr}`);
    }
  }
  const keep = new Set(Object.values(sfx).flat().map((r) => r.file));
  for (const n of fs.readdirSync(OUT)) if (/\.(wav|ogg)$/.test(n) && !keep.has(n)) for (const s of ['', '.import']) fs.rmSync(path.join(OUT, n + s), { force: true });
  const t = readTable();
  t.sfx = sfx;
  t.sources = Object.fromEntries([...used].sort().map((k) => [k, { by: SOURCES[k].by, url: SOURCES[k].url, license: SOURCES[k].license, file: SOURCES[k].file }]));
  fs.writeFileSync(TABLE, `${JSON.stringify(t, null, '\t')}\n`);
  console.log(`구움 ${keep.size}개 → ${OUT}`);
}

function report() {
  const { sfx } = readTable();
  const bad = [];
  let total = 0;
  const M = {};
  console.log('파일'.padEnd(26), '길이', '  최고dB', '  절반까지ms', '  <200Hz dB', '  크기 곱한 뒤', '  KB');
  for (const [key, list] of Object.entries(sfx)) {
    for (const rec of list) {
      const m = measure(rec);
      total += m.bytes;
      (M[key] ??= []).push(m);
      console.log(rec.file.padEnd(26), m.sec.toFixed(2), m.peak.toFixed(1).padStart(8), m.onset.toFixed(1).padStart(10), m.low.toFixed(1).padStart(11), m.heard.toFixed(1).padStart(12), (m.bytes / 1024).toFixed(0).padStart(8));
      if (m.peak > LIMIT.peakDb) bad.push(`${rec.file} 최고값 ${m.peak.toFixed(2)}dB`);
      if (key.startsWith('hit.') && m.onset > LIMIT.onsetMs) bad.push(`${rec.file} 시작 ${m.onset.toFixed(1)}ms`);
    }
  }
  const avg = (k, f) => M[k].reduce((s, m) => s + m[f], 0) / M[k].length;
  console.log('\n200Hz 아래 에너지 (파일 그대로 / 크기 곱한 뒤): 약 → 중 → 강');
  for (const o of Object.keys(OBJ)) {
    const v = TIERS.map((t) => avg(`hit.${o}.${t}`, 'low')), h = TIERS.map((t) => avg(`hit.${o}.${t}`, 'heard'));
    const span = v[2] - v[0];
    console.log(`  ${o.padEnd(5)} ${v.map((n) => n.toFixed(1)).join(' → ')}  (강−약 ${span.toFixed(1)}dB)  /  ${h.map((n) => n.toFixed(1)).join(' → ')}`);
    if (!(v[1] - v[0] > LIMIT.lowStepDb && v[2] - v[1] > LIMIT.lowStepDb)) bad.push(`${o} 약→중→강 순서가 아님`);
    if (span < LIMIT.lowSpanDb) bad.push(`${o} 강−약 ${span.toFixed(1)}dB`);
  }
  console.log(`\n합계 ${(total / 1024 / 1024).toFixed(2)}MB / ${(LIMIT.totalBytes / 1024 / 1024).toFixed(1)}MB, 비명 짧은 것 ${sfx['voice.hit'].length} · 긴 것 ${sfx['voice.fall'].length}`);
  if (total > LIMIT.totalBytes) bad.push(`합계 ${total}바이트`);
  console.log(bad.length ? `기준 어김:\n  ${bad.join('\n  ')}` : '기준 다 지킴');
  process.exitCode = bad.length ? 1 : 0;
}

// 들어 볼 묶음: 키 순서대로 게임에서 나는 크기로, 사이 0.35초. 끝에 한 방 (맞음 → 멈칫 150ms → 꼬리음 + 비명) 을 물건마다
function reel(to) {
  const { sfx } = readTable();
  const parts = [];
  let t = 0.3;
  const put = (rec, at) => { const x = decode(path.join(OUT, rec.file)); parts.push({ x, at, g: rec.gain }); return x.length / SR; };
  const marks = [];
  for (const [key, list] of Object.entries(sfx)) {
    marks.push(`${t.toFixed(1)}초 ${key}`);
    for (const rec of list) t += put(rec, t) + 0.35;
  }
  for (const [i, o] of Object.keys(OBJ).entries()) for (const [tier, tail, stop] of [['heavy', 'tail', 0.15], ['crit', 'tail.crit', 0.225]]) {
    marks.push(`${t.toFixed(1)}초 한 방 (${o} ${tier}: 맞음 → 멈칫 → 꼬리음 + 비명)`);
    put(sfx[`hit.${o}.${tier}`][0], t);
    put(sfx[tail][0], t + stop);
    t += stop + Math.max(1, put(sfx['voice.hit'][(i * 2 + (tier === 'crit')) % sfx['voice.hit'].length], t + stop)) + 0.6;
  }
  const y = new Float32Array(Math.ceil((t + 0.5) * SR));
  for (const { x, at, g } of parts) for (let i = 0, a = Math.round(at * SR); i < x.length && a + i < y.length; i++) y[a + i] += x[i] * g;
  const g = 0.89 / peakOf(y);
  const r = spawnSync('ffmpeg', ['-v', 'error', '-y', '-i', '-', '-b:a', '160k', to], { input: wavBytes(y.map((v) => v * g)) });
  if (r.status !== 0) throw new Error(String(r.stderr));
  console.log(marks.join('\n'), `\n→ ${to} (${t.toFixed(0)}초)`);
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const [a, b] = process.argv.slice(2);
  if (a === '--report') report();
  else if (a === '--reel' && b) reel(b);
  else if (a && !a.startsWith('--')) build(a);
  else {
    console.error('사용법: node tools/prep-comic-sfx.mjs <원본 폴더> | --report | --reel <출력.mp3>');
    process.exitCode = 1;
  }
}
