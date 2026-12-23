# 출처

| 파일 | 출처 | 라이선스 |
| --- | --- | --- |
| `fonts/black-han-sans-korean.woff2`, `fonts/black-han-sans-latin.woff2` | JS 판 `client/assets/fonts/` 와 같은 파일. Black Han Sans — zesstype, Copyright 2015 The Black Han Sans Project Authors (https://github.com/zesstype/Black-Han-Sans), Fontsource `@fontsource/black-han-sans` 부분집합 | SIL OFL 1.1 (`fonts/OFL.txt`) |
| `fonts/noto-sans-kr-body.woff2` (본문 글꼴 `fonts/body_font.tres`, 2026-11-02) | Noto Sans KR Regular 2.004 — Copyright 2014-2021 Adobe, Google Fonts 공식 배포본 (fonts.googleapis.com → fonts.gstatic.com `notosanskr/v40` ttf). 게임 글에 쓰는 글자 610자만 남긴 부분 집합 (`tools/subset-body-font.mjs`, pyftsubset) | SIL OFL 1.1 (`fonts/NotoSansKR-OFL.txt`) |
| `models/ext/robot_test.glb` (W14 외부 뼈대 모델 받아들이기 시험용, 2026-11-03, W19 에 tank.glb 에서 이름 바꿈 — 지금 tank.glb 는 우리가 Blender 로 만든 것 `tools/blender/` — 기본은 꺼짐 `chars_config.gd` `EXT`, 실행 인자 `--ext`) | 뼈대 있는 사람형 로봇 — Tomás Laulhé (Quaternius, https://quaternius.com) 원작, Don McCurdy 손질 (표정 모프·FBX2GLTF 변환). three.js 저장소 `examples/models/gltf/RobotExpressive/RobotExpressive.glb` (https://github.com/mrdoob/three.js, README: "CC0 1.0") 를 그대로 받음 | CC0 1.0 |

## 인쇄 만화판 소리 (`../audio/comic/`, 2026-12-23)

여러 CC0 원본을 겹치고 높낮이·길이를 바꿔 만든 것 — 파일마다 어느 원본인지는 `../audio/comic/comic.json` 의 `sfx.*.src` → `sources`, 겹치는 값은 `../tools/prep-comic-sfx.mjs`. 원본은 전부 그 페이지에 CC0 라고 적혀 있음 (2026-12-23 확인). 표기 의무는 없지만 만든 사람을 남겨 둔다.

| 원본 (받은 파일) | 만든이 | 주소 | 쓴 소리 | 라이선스 |
| --- | --- | --- | --- | --- |
| applause-clapping-church-crowd-immersive.wav | eXpl0it3r | https://opengameart.org/content/applause-in-a-large-hall-or-church | match.end | CC0 1.0 |
| balloon_inflate.flac, balloon_pop.flac | AntumDeluge (불기 d.n.audio.uk · 터짐 Gniffelbaf) | https://opengameart.org/content/balloon-sounds | balloon | CC0 1.0 |
| BookFlip_SFX.zip | Voltiment555 | https://opengameart.org/content/book-flip-sounds | card.flip, card.other, card.pick, cover | CC0 1.0 |
| NenadSimic - Muffled Distant Explosion.wav | NenadSimic | https://opengameart.org/content/muffled-distant-explosion | crumble, tail | CC0 1.0 |
| 52_cc0_drums_and_synths_.zip | fvcalderan | https://opengameart.org/content/52-cc0-drums-and-synths | card.pick, count, cover, go, match.end, match.start | CC0 1.0 |
| gastricdistress_bylfa_0.wav | LFA | https://opengameart.org/content/gastric-distress | fart | CC0 1.0 |
| independent_nu_ljudbank-hits_and_punches.7z | Independent.nu (올린이 qubodup) | https://opengameart.org/content/37-hitspunches | tail | CC0 1.0 |
| 레포 client/assets/sfx/impact* | Kenney | https://kenney.nl/assets/impact-sounds | bowl, card.other, card.pick, card.pot, count, cover, echo, hit, plant, rail.break, rail.crack, stamp, stomp, tail | CC0 1.0 |
| 레포 client/assets/sfx/jingles_* | Kenney | https://kenney.nl/assets/music-jingles | cover, match.end | CC0 1.0 |
| 27-Metal-Audio-Samples-blacklodgegames.com_.zip | blacklodgegames | https://opengameart.org/content/27-metal-audio-samples-sfx | card.pot, hit | CC0 1.0 |
| sounds_6.zip | Luckius | https://opengameart.org/content/various-paper-sound-effects | paper, stamp | CC0 1.0 |
| painsounds.zip | EmoPreben | https://opengameart.org/content/pain-sounds-by-emopreben | voice.hit | CC0 1.0 |
| qubodupPunch.7z | qubodup | https://opengameart.org/content/punch | hit | CC0 1.0 |
| qubodupImpact.7z | qubodup | https://opengameart.org/content/impact | hit | CC0 1.0 |
| 100-CC0-SFX_0.zip | rubberduck | https://opengameart.org/content/100-cc0-sfx | balloon, bowl, card.pot, card.swap, cover, crumble, hit, ko, match.start, paper, plant, rail.break, stamp, stomp | CC0 1.0 |
| sfx_100_v2.zip | rubberduck | https://opengameart.org/content/100-cc0-sfx-2 | card.plant, crumble, ko, stamp, swing | CC0 1.0 |
| sfx_breaking_and_falling.zip | rubberduck | https://opengameart.org/content/75-cc0-breaking-falling-hit-sfx | bowl, crumble, plant, rail.break, rail.crack | CC0 1.0 |
| door_springs.7z | bart | https://opengameart.org/content/spring-sounds | stomp | CC0 1.0 |
| squeak_toy.zip | bart | https://opengameart.org/content/squeak-toy-sounds | card.duck | CC0 1.0 |
| slightscreams.7z | qubodup | https://opengameart.org/content/15-vocal-male-strainhurtpainjump-sounds | voice.hit | CC0 1.0 |
| swishes.zip | artisticdude | https://opengameart.org/content/swishes-sound-pack | card.plant, card.swap, echo, swing, tail | CC0 1.0 |
| thwack-1.0.zip | AntumDeluge | https://opengameart.org/content/thwack-sounds | card.pick, go, hit, stomp | CC0 1.0 |
| independent_nu_ljudbank-wood_crack_hit_destruction.7z | Independent.nu (올린이 qubodup) | https://opengameart.org/content/35-wooden-crackshitsdestructions | crumble, rail.break | CC0 1.0 |
| yelling sounds.zip (OGA-BY 3.0 과 CC0 중 CC0 로 씀) | HaelDB | https://opengameart.org/content/male-gruntyelling-sounds | voice.fall, voice.hit | CC0 1.0 |
