# Tetrafall C# 서버

JS 서버(`server/index.js`)를 옮긴 것. .NET 10 LTS, 고도 없음. 규칙 전부 (S1~S5: 판·블록·전투·캐릭터 8명·아이템·연습·튜토리얼·봇) + 방·네트워크 (S6) + sim·내보내기 (S7). **`node tools/game-hash.js` 의 34판 해시가 C# `Tetrafall.Trace hash` 와 같음** (틱마다 스냅샷·이벤트·로그가 글자까지 같다는 뜻). JS 판은 얼림 — JS 를 고치면 C# 에도 같이 고치고 `node godot/server/tools/fixtures.mjs` 로 정답 자료를 다시 뽑음

**만화 판 (2026-12-23)**: 서버를 켜면 매치 + 카드 + 옥상 판이고 `TF_CLASSIC=1` 이면 예전 판 (`Game` 생성자 `comic`). 매치 `Game.Match.cs`·`ConfigComic.cs`, 카드 표·뽑기 `Cards.cs`, 카드 효과·난간·붕괴·볼링은 연결점 `Game.CxWire.cs` 뒤 (`ConfigRoof.cs` 의 `CARD_*`·`RAIL_*`·`CRUMBLE_*`·`BOWL_*`). 설계는 `docs/remake/design.md`, 메시지·스냅샷은 `docs/remake/interfaces.md`. 둘째 조각의 새 두 캐릭터·새 맵·맵 섞기는 `docs/remake/design-2.md`·`interfaces-2.md`. 테스트 701개, 기준선 `hash` `bf2e2951…` · `cshash` `817aede5…` · `comichash` `f5866fb7…` (둘째 조각 리뷰 고치기 X1 때 다시 고정 — 까닭은 아래 해시 내력).

## 받기 (리눅스 컨테이너; 윈도우는 https://dotnet.microsoft.com 에서 .NET 10 SDK 설치)

```
mkdir -p /opt/dotnet && curl -sSL https://builds.dotnet.microsoft.com/dotnet/Sdk/10.0.403/dotnet-sdk-10.0.403-linux-x64.tar.gz | tar xz -C /opt/dotnet
ln -sf /opt/dotnet/dotnet /usr/local/bin/dotnet
export DOTNET_ROOT=/opt/dotnet   # 만든 실행 파일 (Tetrafall.Trace 등) 을 바로 돌릴 때 필요 (dotnet run 은 없어도 됨)
```

## 실행·테스트 (이 폴더에서)

```
dotnet test                                         # xUnit: JsMath·숫자 글자·난수·JSON·대기실 프로토콜이 JS 와 같은지
PORT=3200 dotnet run --project src/Tetrafall.Server # 서버 → 브라우저 http://localhost:3200 (기존 JS 화면, 레포 뿌리에서 npm install 한 번)
node godot/server/tools/online-cs.mjs               # (레포 뿌리에서) npm run online 의 C# 판: C# 서버 + Cloudflare 터널
```

환경 변수: `PORT` (0 이면 빈 포트, 시작 줄에 실제 포트), `TF_ROOT` (레포 뿌리), `TF_LOG_DIR` (로그 폴더, 기본 `<뿌리>/logs`), `TF_STDIN_CONTROL=1` (표준 입력 한 줄 `{"type":"publicUrl","url":…}` 로 터널 주소 받기 — online-cs.mjs 가 씀, JS 서버의 node IPC 자리), `TF_BALANCE=off` (방 밸런스 표 끔 — 만화 판에서는 튜토리얼 방만, 아래).

늘 켜진 서버 (`deploy/`, 순서는 `docs/remake/server.md`) 가 쓰는 환경 변수. 안 적으면 집에서 켠 서버와 같음:

| 이름 | 뜻 | 기본 |
| --- | --- | --- |
| `TF_BIND` | 듣는 주소. 잘못 적으면 이 PC 만 | `0.0.0.0` (설치판은 `127.0.0.1`, https 는 앞의 Caddy) |
| `TF_PUBLIC_URL` | 방 링크 앞머리 `https://…` (https 가 아니면 안 씀) | 없음 |
| `TF_TRUST_PROXY=1` | 이 PC 에서 온 `X-Forwarded-For` 만 믿음 | 끔 (`--online` 이면 켜짐) |
| `TF_MAX_CONN` · `TF_MAX_CONN_IP` | 접속 수 상한 · 주소 하나의 상한. 넘으면 503 `{"error":"full"}` | 64 · 12 |
| `TF_VOICE_DIR` | 친구 목소리 폴더 (`GET /voice/list.json`) | `<뿌리>/voice` |

**밸런스 표는 예전 판 (`TF_CLASSIC=1`) 의 방과 튜토리얼 방에만** 듦: 만화 판의 대전·연습 방은 안 쓰고 (그쪽 밸런스는 `ConfigComic.cs` 의 `COMIC_KB_*_BY_COUNT`) `TF_BALANCE` 를 바꿔도 그대로. 만화 판으로 켜면 시작 줄 끝에 `튜토리얼 방만` 이 붙음. 아래는 표가 드는 방 이야기.

방은 기본으로 밸런스 표 (`ConfigBalance.cs` `C.BALANCE` — 캐릭터별 넉백 배율 `kbTaken`·`kbDealt` 만, 층은 `Tune.cs`): 대전·연습·튜토리얼 방의 판마다 `new Game(…, tune:)` 로 넘김 (고도 판 전용, JS 와 다른 규칙). 킬 점수전 판은 그 위에 `C.BALANCE_KILLS` (주는 넉백 `kbDealt` 만, Tune 모드 덮기 — 같은 캐릭터·키를 곱하지 않고 바꿈) 를 덮음: 방은 Game 하나를 계속 쓰고 판마다 `StartRound` 가 `tuneBase.For(mode)` 로 그 모드 표를 고름. 시작할 때 콘솔에 `밸런스 표: … · 킬 점수전: …` 한 줄 (`ServerBalance.cs`), `TF_BALANCE=off` 면 표 없는 예전 판 (킬 덮기도 같이 꺼짐). sim·Trace·테스트가 만드는 Rooms 는 표 없음 (`new Rooms(tune:)` 를 안 줌) → 34판 해시·JS 정답 자료는 그대로.

JS 화면 파일은 레포 뿌리 `client/`·`shared/`·`node_modules/three` 에서 서빙 (뿌리는 자동으로 찾음, 아니면 `TF_ROOT`). 로그는 JS 서버와 같은 `logs/<서버 시각>/<방 시각>_<코드>.txt`, 줄마다 `[13시 5분 7초] …` (JS `toLocaleTimeString('ko-KR')` 와 같음) → `npm run stats` 가 그대로 읽음.

## 봇 판 시뮬레이션 (`npm run sim` 의 C# 판, S7)

```
dotnet run -c Release --project godot/server/src/Tetrafall.Sim -- --rounds 200 --players 2,4   # 옵션은 tools/sim.js 와 같음 (--maps --chars --level --sky --seed --workers --no-mirror --no-log --out --base --mode --hp --hp-mult)
```

`--events on` (고도 판 전용, 기본 off): 돌발 이벤트 (블록 폭우·돌풍·보급·저중력·빙판·번개 — `Game.Events.cs`, 수치 `ConfigEvents.cs`) 를 켠 판. 로그에 `  [이벤트] …` 줄, summary.json `options.events`. 끄면 예전과 같은 판

`--items on` (고도 판 전용, 기본 off): 방 옵션 '필드 아이템' (`Game.SetFieldItems` — `Game.Items.cs`) 을 켠 판. 판마다 `ITEM_POOL` 6종이 필드에 나옴 (첫 `ITEM_FIRST_SPAWN_MS` 4초, 다음까지 `ITEM_RESPAWN_MS` 6초, 동시에 `ItemMax()` = round(2 × 면적비) 개 — 블록 마스터 판에도, 연습·튜토리얼은 안 나옴. 전역 `ITEMS_ENABLED` 는 끈 채). 로그에 `  [아이템] …`·`[투척]`·`[발사]`·`[폭탄]` 줄, summary.json `options.items`. 끄면 예전과 같은 판 (rng 도 안 부름 — `FieldItemTests`)

`--match on` (고도 판 전용): 만화 판 매치 (세 맵 + 카드 12장, 먼저 5승 / 6명부터 3승) 를 표지까지. `--rounds` 는 매치 수 (인원 수로 나눔), `--map mix|roof|subway|site` (기본 `mix` = 방 기본값, 첫 판 옥상 뒤 판마다 섞음). 표: 판 길이·난간 파손·두 승 뒤진 사람 역전·사망 원인 (맵마다)·캐릭터 ×기대 (맵마다)·캐릭터마다 킬과 F·R 을 쓴 수와 맞힌 수·죽인 무기·건축가와 갈고리 기술 횟수·카드별 다음 판 ×기대. 수치는 `ConfigRoof.cs` (옥상·카드·봇)·`ConfigMaps.cs` (지하철·공사장)·`ConfigCrew.cs` (건축가·갈고리)·`ConfigComic.cs` (매치·인원별 넉백 `COMIC_KB_*_BY_COUNT`)

만화 판 밸런스 기준 (넓은 판 Y1 뒤, 2026-12-24. 인원 2·4·8 × 맵 셋마다 봇 매치 52개, 시드 1 · 777, 판 4508개. `--match on --map <맵> --players <인원> --rounds 26 --seed <시드>` 를 맵마다):

| 판 승 ×기대 | 목표 | 건축가 | 갈고리 | 닌자 | 탱크 |
|---|---|---|---|---|---|
| 2인 | 0.8~1.2 | 0.90 | 1.05 | 1.06 | 1.00 |
| 4인 | 0.85~1.15 | 1.05 | 0.97 | 1.02 | 0.97 |
| 8인 | 0.85~1.15 | 0.96 | 1.05 | 0.91 | 1.07 |

표본 오차는 ±0.05, 맵 하나만 보면 ±0.08 쯤 (가장 벌어진 것: 4인 지하철 건축가 1.15, 8인 지하철 닌자 0.84). 무승부 0, 시간 초과 0.

| 맵 | 판 크기 2·4·8인 | 판 길이 중앙값 (초) | 90% | 가장 긴 판 | 사망 원인 (2 / 4 / 8인) |
|---|---|---|---|---|---|
| 옥상 | 12 · 16 · 20 | 33.8 · 53.1 · 62.8 | 54.4 · 75.7 · 80.6 | 114.6 | 낙사 62 / 61 / 59%, 나머지 압사 |
| 지하철 | 〃 | 28.5 · 42.3 · 51.6 | 47.9 · 55.9 · 62.6 | 79.0 | 전철 51 / 46 / 37%, 압사 21 / 27 / 34%, 낙사 29 / 26 / 29% |
| 공사장 | 〃 | 40.0 · 46.0 · 46.0 | 47.5 · 50.5 · 50.2 | 59.1 | 굳음 43 / 49 / 59%, 압사 32 / 35 / 31%, 낙사 25 / 16 / 10% |

세 맵을 합친 중앙값 33.4 · 46.1 · 51.5초, 90% 48 · 63 · 71초. 2인은 한 명만 떨어지면 끝나 무너짐·시멘트 시각을 늦춰도 짧음 (넓은 판 전 28초). 떨어진 블록이 덮은 바닥은 옥상에서 45초 · 60초에 22~26% · 22~27% (전 34~65% · 48~65%), 뽑을 블록은 늘 한두 조각 남음. 5초 넘게 아무도 안 맞는 시간은 2·4·8인 6.9 · 2.9 · 1.1% (전 9.7 · 3.9 · 2.0%).

넓은 판에서 바꾼 수치: 판 크기 `COMIC_FIELD_SIZES`, 무너짐 `CRUMBLE_MIN_BY_COUNT` 6×6 까지 · 그 뒤 25 → 15초에 한 줄, 4인 시작 22 → 24초, 첫 시멘트 15 → 18초, 전철 간격 9 → 10초 (무너지기 시작한 뒤 6 → 6.5초), 철골 꼭대기 폭 +2, 쌓인 블록 상한 `PILE_*` (25% 는 18 · 35% · 없음과 견줌: 18% 는 2인 판 끝에 뽑을 블록이 없고 35% 는 후반에 줄어든 바닥의 1/3 을 덮음, 압사 비율은 2인 20~26 · 4인 35~40 · 8인 40~45% 로 12매치씩으로는 차이를 못 가름), 받는 넉백 2인 닌자 1.05 → 1 · 탱크 0.93 → 0.88 (판이 넓어져 압사가 19~22% 로 줄던 것 → 30%), 6인부터 갈고리 1.05 → 1.1 · 닌자 0.9 → 0.87 (넓어진 8인 옥상에서 갈고리 1.20).

목표: 맵마다 가장 많은 원인이 다르고 (옥상 낙사·지하철 전철·공사장 굳음) 75% 를 안 넘음, 판 길이는 첫 조각의 옥상 (33.9 · 49.8 · 62.9초) ±40%. 두 승 뒤진 사람 역전 2인 14~30% · 4인 12~15% · 8인 3%. 카드 다음 판 ×기대 0.85 (거꾸로) ~ 1.45 (오리 튜브 — 세 맵에서 다 살려 줘서 가장 셈), 든 판 0.88~1.30.

S3 에서 만진 것 (순서대로, 앞뒤를 시드 3~5개로 견줌. 4 는 셋을 한 번에 넣어서 따로 잰 값은 없음):

1. 봇: 공사장 꼭대기에서 떨어지는 블록을 서서 맞던 것 → 잠길 칸으로 잠깐 피했다 올라옴 (`BOT_MUD_WADE*`, 2인 공사장 압사 50% → 37%). 갈고리는 등 뒤가 종이 울린 선로·잠길 칸이면 넘김. 건축가는 집을 상대가 가장 많은 쪽으로, 둘 이상이면 바로 (8인 한 판에 0.8채 → 1.3채, 맞히는 비율 36% 그대로, ×기대 0.89 → 0.97)
2. 닌자 받는 넉백 4인 1.05 → 1.0, 6인부터 0.9 (8인 ×기대 0.82 → 1.00)
3. 시멘트 첫 오름 18초 → 15초 (넓은 판에서 다시 18초. 2인 공사장에서 시드에 따라 압사가 굳음보다 많던 것), 같이: 잠긴 봇이 잠긴 칸을 디디고 다시 올라옴
4. 갈고리 받는 넉백 4인부터 1.05, 건축가 6인부터 0.95, 10톤 엉덩이 받는 넉백 0.4·0.25 → 0.35·0.2 (2단 점프가 없는 것이 새 두 맵에서 더 아파서 다음 판 ×기대 0.75 까지 내려갔음 → 0.91)
5. 탱크 받는 넉백 6인부터 0.93 → 0.9 (다른 셋을 만진 뒤 8인 탱크가 시드 1 · 777 평균 0.83 으로 처짐. 이 둘 말고 8인만 200매치씩 돌린 시드 11 에서 0.93 은 ×기대 0.95, 0.9 는 0.97, 0.865 는 1.08 — 0.9 는 시드 12 까지 둘에 건축가 0.95 · 갈고리 1.08 · 닌자 1.00 · 탱크 0.97, ±0.03)

8명 방 (봇 7 + 접속 하나, 실제 서버, 맵마다 60초): 서버 CPU 코어 옥상 9.3 · 지하철 6.4 · 공사장 6.9%, 접속당 PC 클라 (`?pack=gzip`) 80 · 78 · 80KB/s, 웹 (permessage-deflate) 61KB/s. 첫 조각은 8~11%, 45~80KB/s. 다른 일로 바쁜 기계에서 잰 값

`--tune <캐릭터.키=값,…>` (고도 판 전용, 예 `--tune ninja.kbTaken=0.95,hook.kbDealt=1.1`): 이 실행의 판들만 캐릭터별 수치를 덮어씀 (`Tune.cs` — 판마다 `new Game(…, tune:)`, 전역 표 `C.*` 는 안 고침). 키 6개: 배율 `kbTaken` (받는 넉백)·`kbDealt` (주는 넉백)·`dmgDealt` (주는 피해 %)·`skillCd` (F 쿨타임)·`ultGain` (필살기 게이지 — 건축가 블록 폭발 패시브 `BUILDER_BLAST_ULT` 는 제외) — 없으면 1, 그리고 `hpMult` (체력전 HP — 배율이 아니라 `HP_CHAR_MULT` 대신 쓰는 값, `--hp-mult` 와 같은 뜻. 같은 캐릭터가 둘 다에 있으면 `--tune` 이 이김). 모르는 캐릭터·키, 0 이하는 종료 코드 1. `모드:캐릭터.키=값` (예 `kills:ninja.kbDealt=1.6`, 모드는 survival·master·kills) 은 그 모드 판에서만 바꿈 (모르는 모드도 종료 코드 1). 우선순위 (`--balance on` 일 때): 모드 없는 `--tune` 값은 모든 모드에서 이김 (표의 킬 덮기 같은 자리도), `모드:` 값은 그 모드에서만 이김. summary.json `options.tune` (줬을 때만, 모드 값이 있으면 끝에 `modes`). 안 주면 예전과 같은 판

`--balance on` (고도 판 전용, 기본 off): 서버 방과 같은 밸런스 표 (`ConfigBalance.cs` `C.BALANCE` + 킬 점수전 덮기 `C.BALANCE_KILLS`) 로 돌림 — 킬 점수전 밖은 `--tune <C.BALANCE 글자>` 와 같은 판. `--tune` 을 같이 주면 표 위에 덮음 (같은 캐릭터·키면 `--tune` 이 이김), 그 위에 `--hp-mult`. summary.json `options.balance` (켰을 때만). 끄면 예전과 같은 판·같은 summary.json. 표를 고치면 `--rounds 1000 --players 2,4,8 --balance on` 을 시드 1·2·3 으로 돌려 ×기대 평균을 봄 (킬 표는 `--rounds 300 --players 4,8 --mode kills --balance on`)

같은 옵션·시드면 JS 와 같은 판·같은 summary.json (`out` 칸만 다름)·같은 워커 로그 (워커 수도 같으면) — `npm run stats -- sim-logs/<시각>` 그대로. 4코어에서 JS 의 약 1.8배 빠름 (252판: JS 20.3초 / C# 11.1초)

## 한 파일로 내보내기 (S7)

```
dotnet publish godot/server/src/Tetrafall.Server -c Release -r win-x64   --self-contained -p:PublishSingleFile=true -o out/win     # Tetrafall.Server.exe (약 100MB, .NET 설치 필요 없음)
dotnet publish godot/server/src/Tetrafall.Server -c Release -r linux-x64 --self-contained -p:PublishSingleFile=true -o out/linux   # Tetrafall.Server
```

실행은 레포 뿌리에서 (화면 파일 `client/`·`shared/`·`node_modules/three` 를 위로 찾음, 아니면 `TF_ROOT=레포 경로`). `PORT=3000` 이 기본

## 배포 묶음 (G7): 서버 + 고도 웹 + 고도 PC 클라 zip

```
node godot/server/tools/package.mjs --godot <고도 4.7.2> [--targets win,linux] [--cloudflared] [--web-template <zip>]   # → dist/tetrafall-win-x64.zip, dist/tetrafall-linux-x64.zip
```

- 폴더: `Tetrafall.Server(.exe)` + `web/` (고도 웹 빌드) + `tetrafall.exe`/`tetrafall.x86_64` (PC 클라) + `start-lan`·`start-online` (.bat/.sh) + `README.txt` (+ `cloudflared` 를 `--cloudflared` 로 GitHub 에서 받아 넣음)
- 서버는 exe 옆에 `web/index.html` 이 있으면 그 폴더가 뿌리 (배포 폴더): `/play/` = `web/`, JS 화면이 없으니 `/` → `/play/` (302, `?room=` 그대로). 레포·배포 어느 쪽도 아니면 exe 폴더로 뜸 (웹소켓만, PC 클라용)
- 웹 미리 압축: `web/` 파일마다 `.br` (brotli 11, 창 24) + `.gz` (gzip 9) → 서버 `StaticFiles.Precompressed` 가 Accept-Encoding 따라 br > gzip > 날것 (`Content-Encoding`·`Vary: Accept-Encoding`, 형식은 날것 이름). 엔진 wasm 39.5MB → br 6.9MB · gz 10.2MB (압축 약 1분 40초)
- 서버 한 파일 약 52MB (`PUBLISH_FLAGS`: 안에서 압축·InvariantGlobalization, 트리밍 안 함 — ASP.NET), IIS 용 aspnetcorev2_inprocess.dll·web.config·staticwebassets.endpoints.json 은 뺌, web/ 에 고도 `*.import` 안 넣음, zip 파일 날짜 = 묶은 시각
- `--web-template <zip>` (또는 `GODOT_WEB_TEMPLATE`) = 직접 빌드한 웹 템플릿 (`godot/client/tools/build-web-template.sh`, wasm br 6.9 → 5.4MB): 웹 내보내기 동안만 `export_presets.cfg` 웹 `custom_template/release` 를 바꾸고 되돌림 (Ctrl+C 로 끊기면 옆의 `.orig` 를 다음 실행이 먼저 되돌림). 안 주면 공식 템플릿
- `--no-godot` = 이미 내보낸 `godot/client/build/` 를 씀. zip 은 node 만으로 씀 (유닉스 실행 비트 유지)
- GitHub Release: `.github/workflows/release.yml` 이 같은 묶음을 Actions 에서 만들어 Release 에 zip 두 개를 올림. 태그 `v*` 를 push 하거나, 아무 브랜치에 커밋 메시지로 `[release v0.1.0]` 를 넣어 push (태그는 GitHub 쪽에서 그 커밋에 만들어짐), 또는 main 에 이 파일이 있으면 Actions 탭 'Run workflow'. 이름에 `-` 가 있으면 미리보기(prerelease). 약 10분. **작은 웹 템플릿 직접 빌드는 기본 끔** (공식 템플릿): 켜려면 저장소 변수 `WEB_TEMPLATE_BUILD=true` (Settings > Secrets and variables > Actions > Variables, 이후 모든 릴리스) 또는 'Run workflow' 의 `web_template` 체크 (그 실행만). 켜면 `web-template` job 이 캐시가 없을 때만 40~60분 (캐시는 그 브랜치·main 것만 보임, 빌드가 실패하면 공식 템플릿으로 묶음) — 한 번 캐시에 들어가면 다음부터 몇 분이라 그때 변수를 켜 두면 됨
- 배포 안정성 (W36): cloudflared 는 `--cloudflared-cache <폴더>` (환경 변수 `CLOUDFLARED_CACHE`, 플랫폼별 `<폴더>/<rid>/<이름>`) 에 보관돼 있으면 네트워크를 안 씀. 못 받으면 (한 번 최대 60초 × 3번, 전체 `--cloudflared-budget` 기본 600초) 그 플랫폼 zip 은 cloudflared 없이 만들고 경고 + `README.txt` 맨 앞에 '직접 설치' 안내 + `dist/release-notes.md` (워크플로가 릴리스 노트에 덧붙임). 실패로 만들려면 `--require-cloudflared`. 워크플로는 `actions/cache` 로 cloudflared 를 태그별 보관 (`cloudflared-<최신 태그>`; 태그 조회가 안 되면 가장 최근 캐시만 꺼냄)
- Actions 로그 읽는 법 (W36): 릴리스 실행 → `package` job → 단계 '묶기' 로그에서 `받는 중:` / `받기 실패 (n/3)` / `cloudflared 캐시 사용` / `cloudflared 를 못 넣음` (Actions 주석 경고) 을 찾음. 실행 요약(Summary) 에 '웹 템플릿: 직접 빌드/공식' 한 줄과 cloudflared 안내가 있음. '고도 + 내보내기 템플릿' 단계의 `내려받기 실패 (i/5)` 는 재시도 중이고 `포기` 가 나오면 그때 실패
- 재혁 PC 순서: [docs/godot-play.md](../../docs/godot-play.md)

## 인터넷 대전: `--online` (node 없이)

```
Tetrafall.Server --online          # 또는 dotnet run --project godot/server/src/Tetrafall.Server -- --online,  TF_ONLINE=1 도 같음
```

`Tunnel.cs` = `tools/online.js` 터널 지키기의 C# 판 (cloudflared 켜기 → 주소 찾기 → HTTP 첫 화면 'Tetrafall' + 웹소켓이 열릴 때까지 기다림 → 대기실 링크·클립보드·안내 상자, 열린 뒤에도 `TUNNEL_HEALTH_MS` 마다 확인하고 죽으면 다시 켬, 수치 config `TUNNEL_*`). cloudflared 는 `CLOUDFLARED` 환경 변수 > exe 옆 > PATH. `tools/online-cs.mjs` (node 판) 도 그대로 둠

## 도구 (`tools/`, node — 레포 뿌리에서)

| 명령 | 하는 일 |
| --- | --- |
| `node godot/server/tools/gen-config.mjs` | `shared/config.js`·`shared/maps.js` → `Config.g.cs`·`Maps.g.cs` (값 934개 + 서버가 쓰는 표 6개 — 모양은 값에서 짐작해 클래스 `T<이름>`, 평타 칸은 모두 `TAttack`. 화면 전용 표 29개는 안 만듦, 함수 `spawnPointsFor` 는 `ConfigFns.cs`) |
| `node godot/server/tools/fixtures.mjs` | 테스트 정답 자료 (`tests/Tetrafall.Tests/fixtures/`) 를 JS 에서 다시 뽑음 (방 각본은 `room-scenarios.mjs`) |
| `node godot/server/tools/package.mjs` | 배포 zip (위 G7) |
| `node godot/server/tools/online-cs.mjs` | C# 서버 + 터널 (`tools/online.js` 의 터널 지키기를 그대로 씀, dll 이 있으면 `bin/Release`, 없으면 `dotnet run`) |
| `node godot/server/tools/trace.mjs <번호> js.jsonl` | JS 판 시나리오 하나를 틱마다 기록 (`--list` 로 34개 목록, `tools/game-hash.js` 와 같은 판). `h<번호>` = 그 판을 체력전 켜고 (캐릭터별 HP 검증, 34판 해시엔 안 들어감). `s0`~`s7` = 각본 입력 판 (`tools/scripted.mjs`: 사람만·캐릭터 끔, 봇(S5) 전에 판 흐름·블록을 맞추는 판) |
| `node godot/server/tools/trace-scripted.mjs <캐릭터> js.jsonl` | 봇 없는 각본 판 (S3 전투·캐릭터 검증): 캐릭터마다 사람 둘이 정해진 틱에 평타·스킬·필살기·점프·대시, 킬 점수전·블록 없음, 600틱. `--list`, `--dump scripts.json` (C# 가 같은 각본을 돌릴 자료) |
| `dotnet run --project godot/server/src/Tetrafall.Trace -- trace <번호> cs.jsonl [--ticks N]` | 같은 판을 C# 로 같은 JSONL (아직 안 옮긴 메서드에 닿으면 거기까지 쓰고 멈춤). `c<번호>` = CS 판 (아래 `cshash`, `--list` 끝에 목록) |
| `dotnet run --project godot/server/src/Tetrafall.Trace -- hash [--verbose]` | `node tools/game-hash.js` 와 같은 해시 (34판 다 돌면 = 규칙 이식 끝) |
| `dotnet run --project godot/server/src/Tetrafall.Trace -- cshash [--verbose] [--write <경로>]` | 고도 판 전용 C# 자체 기준선: `Scenarios.CS` 14판 (시드 2001~, 맵 7개, 캐릭터·하늘 계단·밸런스 표 + 돌발 이벤트 — 생존·킬 점수전·팀·체력전·봇 대리, 블록 마스터는 이벤트 켜도 안 돎, 연습은 밸런스 표만, 끝 두 판은 필드 아이템 옵션 켬) 의 틱별 해시 (`hash` 와 같은 방식, JS 와 비교 안 함). 끝 줄 `cs 판 N개 해시 … (틱 합 T, X초)`, `--verbose` 판마다 `해시16 틱 phase 이름`, `--write` = `[[이름, 해시, 틱, phase], …]` 한 판 한 줄 → `tests/Tetrafall.Tests/fixtures/cs-hash.json` (`CsHashTests`) |
| `dotnet run --project godot/server/src/Tetrafall.Trace -- comichash [--verbose] [--write <경로>]` | 만화 판 C# 자체 기준선: `Scenarios.COMIC` 5매치 (2·4·8명, 4명 팀전 어려움, 3명 중 하나는 번호 붙은 입력을 보내는 사람) 의 틱별 해시. 방식은 `cshash` 와 같음 → `fixtures/comic-hash.json` (`ComicHashTests`) |
| `node godot/server/tools/tutorial-trace.mjs <캐릭터> js.jsonl` | 튜토리얼 판 (자동 조종 `shared/tutorial-pilot.js` 으로 끝까지, S4 검증). C# 는 `Tetrafall.Trace trace tut:<캐릭터>` (`TutorialPilot.cs`) |
| `node godot/server/tools/scenario-logs.mjs <폴더>` · `dotnet …Tetrafall.Trace.dll logs <폴더>` | 34판 로그를 방 로그 파일 모양으로 (양쪽 같은 파일 → `npm run stats -- <폴더>` 비교) |
| `node godot/server/tools/load.mjs [틱]` · `dotnet …Tetrafall.Server.dll load [틱] [--serial] [--prof]` | 서버 부하: 진짜 Rooms·가짜 소켓, 방 4개 × 8명 (사람 1 + 봇 7) 의 서버 루프 한 번 (rooms.tick + broadcast) 시간 평균·중앙값·99%·최대·16ms/33ms 넘은 틱 수. `--serial` 방을 한 스레드에서 차례로 (예전), `--prof` 구간 표 (봇·블록 자리 고르기 spawn·낙하·착지·물리·전투·나머지·스냅샷) + 느린 틱 10개 (`Profiler`, Game.prof) |
| `xvfb-run -a node godot/server/tools/cs-e2e.cjs <스샷 폴더> [주소]` | 실전 확인: JS 화면을 서버에 붙여 8명 판 모드 3개 끝까지·결과·다음 판, 연습·튜토리얼 (페이지 에러 0) |
| `node godot/server/tools/trace-diff.mjs js.jsonl cs.jsonl` | 두 기록에서 처음 갈라지는 틱·JSON 경로·ulp |
| `xvfb-run -a node godot/server/tools/lobby_shot.cjs <폴더> [주소]` | 기존 JS 화면을 이 서버에 붙여 메뉴·대기실 스샷 |

**C# 기준선 다시 고정 규칙** (`cs-hash.json`): 규칙·봇·돌발 이벤트를 의도해 바꾼 커밋만 `cd godot/server && dotnet run --project src/Tetrafall.Trace -- cshash --write tests/Tetrafall.Tests/fixtures/cs-hash.json` 로 다시 고정하고, 커밋 메시지에 바뀐 판 이름과 까닭을 적는다. 성능·정리 커밋은 해시가 그대로여야 하며 다시 고정하지 않는다 (떨어지면 그 커밋이 길을 바꾼 것). 34판 `game-hash.json` 은 JS 정답 자료라 여기서 다시 뽑지 않음

- 2026-11-17 c10 리뷰 지적 고치기 (F7 판 시작 로그) 때 다시 고정: 필드 아이템을 켠 끝 두 판만 바뀜 (`cs 4명 생존 필드 아이템` `7cf599d2…` → `fe4bfb97…` · `cs 8명 킬 점수전 필드 아이템 이벤트` `b40d4dd2…` → `58f153f7…`, 틱 3322·2597 그대로). 까닭 — 판 시작 로그에 `  필드 아이템: 켬` 한 줄이 판마다 들어감 (`FieldItemsRun()` 일 때만 — 연습·튜토리얼은 없음. `[호스트] 필드 아이템 켬` 은 켤 때 한 번뿐이라 같은 방 2판째부터는 로그로 아이템 판인지 못 갈랐음). 판 흐름은 그대로라 틱 합 31332 그대로, 앞 12판은 한 글자도 안 바뀜. 같이 넣은 F6 (블록 마스터 반격 아이템 `counter` 가 필드 아이템 상한 `ItemMax()` 한 자리를 차지하고 주우면 다음 필드 아이템 시계를 밀던 것 — `PoolItemCount()` 로 `ITEM_POOL` 종류만 셈) 은 이 14판을 안 바꿈 (그것만 넣었을 때 `ed260619…` 그대로 — 필드 아이템을 켠 블록 마스터 판이 기준선에 없음). 34판 해시 `bf2e2951…` 그대로. `cs 판 14개 해시 817aede5…3da61c` (틱 합 31332). 규칙은 `FieldItemTests` (`Master_counter_item_takes_no_field_item_slot`·`Round_start_log_line_every_round_only_when_items_run`)
- 2026-11-17 c10 방 옵션 '필드 아이템' (`fieldItems`, 기본 끔) 때 다시 고정: 필드 아이템 옵션 판 2개 추가 (기존 12판 값 그대로), 14판으로 다시 고정. 끝에만 더함 — `cs 4명 생존 필드 아이템` (시드 2013, 맵 `MAP_IDS[12 % 7]`, 이벤트 끔·아이템 켬, 3322틱)·`cs 8명 킬 점수전 필드 아이템 이벤트` (시드 2014, 맵 `MAP_IDS[13 % 7]`, 이벤트·아이템 켬, 2597틱에 목표 킬). 앞 12판은 이름·시드·맵·해시·틱이 한 글자도 안 바뀜 (옵션을 끈 판은 `FieldItemsRun()` 이 false 라 새 길을 안 탐 — 스냅샷에 `fieldItems` 키도 없음), 34판 해시 `bf2e2951…` 그대로. `cs 판 14개 해시 ed260619…46db9b` (틱 합 25413 → 31332). 규칙은 `FieldItemTests`
- 2026-11-17 c9 리뷰 지적 고치기 (번개 F3·F4·F7) 때 다시 고정: 번개가 도는 3판이 바뀜 (`cs 8명 생존 팀 이벤트` 틱 3035 → 3010 · `cs 4명 킬 점수전 이벤트` · `cs 8명 킬 점수전 이벤트`, 틱 합 25438 → 25413). 까닭 — F3: 예고 높이가 기둥 꼭대기 (`ColumnTop`) 가 아니라 대상 발 높이 (`BoltWarnZ`: 서 있으면 발 높이, 공중이면 발밑 아래 첫 블록 윗면) → 머리 위 처마 밑에 선 대상이 이제 맞고 `boltWarn`·`bolt` 이벤트의 `z` 가 달라짐. F4: 봇이 발 높이 차가 판정 밖 (`EVENT_BOLT_HEIGHT` 넘음) 인 예고는 안 피함. F7: 탱크 아머가 번개를 버틴 로그의 때린 쪽이 `?` → `번개`. 나머지 9판 (번개가 안 뽑히거나 처마·높이 차·아머에 안 걸린 판, 블록 마스터·연습) 과 34판 해시 `bf2e2951…` 는 그대로. 규칙은 `EventBoltTests` (처마 +2·+3·+5칸, 공중, 봇 높이, 탱크 아머)
- 2026-11-17 c9 돌발 이벤트 '번개' (`EVENT_KINDS` 5→6, 끝에 `bolt`) 때 다시 고정: 종류 고르기가 floor(r×5)·floor(r×4) → floor(r×6)·floor(r×5) 로 바뀌어 이벤트가 도는 9판 중 6판이 바뀜 (`cs 8명 생존 이벤트`·`cs 8명 생존 팀 이벤트`·`cs 4명 킬 점수전 이벤트`·`cs 8명 킬 점수전 이벤트`·`cs 4명 킬 점수전 팀 체력전 이벤트`·`cs 4명 생존 체력전 이벤트` — 뽑히는 종류가 달라지고 번개가 섞임, 봇이 번개 예고를 피함). `cs 2명 생존 이벤트`·`cs 4명 생존 이벤트`·`cs 4명 생존 끊긴 사람 봇 대리 이벤트` 는 그 판에서 뽑힌 종류가 6종에서도 같아 그대로, 블록 마스터 2판·연습 (이벤트가 안 돎) 도 그대로. 34판 해시 `bf2e2951…` 그대로 (이벤트를 끈 판은 새 길을 안 탐). 번개 규칙은 `EventBoltTests`
- 2026-11-15 병합 (최신 고도 작업 `6ba2e4d` 를 합침) 때 다시 고정: 최신 쪽 규칙 변경 둘 때문에 12판 중 3판이 바뀜 (틱 수·끝 phase 는 그대로, 34판 해시는 최신 쪽 값 `bf2e2951…` 과 같음 = 이벤트·밸런스 표를 끈 규칙은 온전). `cs 8명 생존 이벤트`·`cs 8명 킬 점수전 이벤트` — 마지막 틱 한 줄만 다름: 판이 끝날 때 바드 폼이 metal → bard 로 돌아감 (`fffd995` '바드 판 끝 음유시인 폼'). `cs 4명 생존 이벤트` — 틱 2067 부터: 판 밖 (y < 0) 에 나간 봇의 yaw 가 달라짐 (`bd2dc9e` S10 `columnTop` 판 밖 검사 — 예전엔 판 밖 칸이 옆 칸 높이로 읽혀 봇이 엉뚱한 쪽으로 돎) + 마지막 틱은 위 바드 폼 변경 (`fffd995`) 도 같이 받음 — 이 판에 바드가 있어 둘 중 하나만 넣어도 판 해시가 달라짐 (2×2 확인: 둘 다 없음 `35b5…` · 바드 폼만 `ce96…` · S10 만 `04de…` · 둘 다 `416f…`). 확인: 병합 전·뒤 `trace c<번호>` 를 `tools/trace-diff.mjs` 로 비교

**만화 판 기준선** (`comic-hash.json`): 같은 규칙으로 `comichash --write tests/Tetrafall.Tests/fixtures/comic-hash.json`. 옥상·카드·봇·매치 수치를 의도해 바꾸면 다시 고정하고 까닭을 적음. `hash`·`cshash` 는 `comic` 을 끈 판이라 만화 판을 고쳐도 그대로여야 함
- 2026-12-24 이름 바꾸기 때 다시 고정 (`9fbc16ff…` → `4cae00bf…`, 틱 합 39482 그대로, 판 흐름은 한 틱도 안 바뀜). 까닭: 카드 `magnet` 이름 '거꾸로 주먹' → '유턴 주먹' 이 로그 줄에 들어감. 그 카드를 고른 2인·8인·3인 매치만 바뀌고 `hash`·`cshash` 는 그대로
- 2026-12-24 넓은 판 Y1 때 다시 고정 (`f5866fb7…` → `9fbc16ff…`, 5매치 모두. `hash`·`cshash` 는 그대로). 까닭: ① 판 크기 12~20칸과 배치 (옥상 소품 인원 기준·철골 꼭대기) ② 무너짐·시멘트·전철 시각 ③ 쌓인 블록 상한과 이벤트 `pieceCrack`·`pieceBreak` ④ 받는 넉백 (2인 닌자·탱크, 6인부터 닌자·갈고리) ⑤ 닌자 F 뒤 발이 칸에 0.05 잠기던 것과 층이 내려앉을 때 벽 사이의 떨어지는 블록이 겹치던 것. `comichash --map roof --chars ninja,tank` 는 `01d4686a…` → `8e2c3ac1…`. 다섯 매치의 카드 운에 방귀 대시가 안 나오게 되어 `ComicHashTests` 가 해시 없이 이벤트만 보는 매치를 하나 더 돌림
- 2026-12-24 둘째 조각 리뷰 고치기 X1 때 다시 고정 (`354ccfce…` → `f5866fb7…`, 틱 합 41389 그대로, 판 흐름은 한 틱도 안 바뀜). 까닭 둘: ① 자리가 없어 못 나간 F 를 `castDrop {kind: "skill", why: "room"}` 으로 알림 — 이것만 넣으면 매치 2인·4인·8인 셋이 바뀜 (`4e98e2d9…`) ② 봇이 들어올 때 방에 적은 캐릭터부터 고름 — 이것만 넣으면 매치 4인·8인·3인 사람 셋이 바뀌는데 (`cd572c2b…`) 다른 것은 대기실 '캐릭터:' 로그 줄뿐 (들어올 때 캐릭터를 예전처럼 정해 주면 `354ccfce…` 그대로). 소품 뽑기·층 지우기·격자 위 F 고침은 이 다섯 매치에 안 걸려 그대로. `hash`·`cshash` 와 `comichash --map roof --chars ninja,tank` (`01d4686a…`) 도 그대로
- 2026-12-24 S3 뒤 탱크 받는 넉백 6인부터 0.93 → 0.9 때 다시 고정 (`f2832529…` → `354ccfce…`): 매치 8인 하나만 바뀜 (`49d5611d…` → `f4df0d2e…`, 6000틱 그대로), 나머지 4매치와 `hash`·`cshash` 는 그대로. `comichash --map roof --chars ninja,tank` 도 8인만 바뀌어 `858e33b4…` → `01d4686a…`
- 2026-12-24 둘째 조각 S3 때 한 번에 다시 고정 (`4706b271…` → `f2832529…`, 5매치 모두. `hash`·`cshash` 는 그대로). 까닭: ① 캐릭터 넷 (봇 자리에 건축가·갈고리가 섞임) ② 판마다 맵이 섞임 (지하철·공사장, 다음 맵 뽑기) ③ 마지막 한 명은 안 죽음 ④ 종이왕관 `match.crown`·`match.next` ⑤ 새 스냅샷 칸 (`sub`·`site`·`slabs`·`fac`·`players[].mud`·`swing`·`heldBy` …) ⑥ 한 블록에 여럿이 깔리면 피해 % 가 높은 사람부터 ⑦ S3 의 봇·수치 (위 '만화 판 밸런스 기준' 1~4)·화분 배달이 뚫어뻥에도. 옥상 + 닌자·탱크만 돌린 값 (`comichash --map roof --chars ninja,tank`) 은 `4706b271…` → `87525591…` (⑥ 하나) → `858e33b4…` (⑦ 중 닌자 받는 넉백·10톤 엉덩이 수치만 — 그 둘을 되돌리면 `87525591…` 그대로라 봇 고침은 이 판을 안 바꿈)
- 2026-12-23 리뷰 고침 R1 때 다시 고정 (`335b95b0…` → `4706b271…`): 바꿔치기 조건·바뀐 뒤 자리, 10톤 엉덩이 받는 넉백 (0.45·0.3 → 0.4·0.25), 5×5 뒤 3×3 까지 무너짐, 다 무너진 뒤 넉백이 커지고 기둥이 더 내려앉음, 화분이 자동 블록 수·간격에서 빠짐. `hash` `bf2e2951…`·`cshash` `817aede5…` 는 그대로

## 구조

- `src/Tetrafall.Core/` — 규칙 (`Game.cs` + 묶음 `Game.<묶음>.cs` partial, `Player.cs`), `Js/` = JS 와 같은 숫자 부품 (`JsMath` V8 수학, `JsNumber` 숫자 글자·toFixed, `JsonOut` JSON.stringify, `Mulberry32`)
- 만화 판 (`new Game(…, comic: true)`): `Game.CxWire.cs` = S1 연결점 (`Cx…`) 본문을 한자리에서 나눠 줌 · `Game.Pile.cs` 쌓인 블록 상한 (25% 를 넘으면 오래된 조각부터 금 → 부서짐, `PILE_*`) · `Game.Roof.cs` 난간 (금·부서짐)·소품·볼링·붕괴 (무너지기 시작한 뒤 기둥이 `ROOF_SINK_H` 에 닿으면 맨 아래 층을 지움 — 좁은 판에서 구덩이에 갇혀 안 끝나는 것 막기) · `Game.CardFx.cs` 카드 12장 · `Bot.Comic.cs` 봇 (구멍으로 몰기·곧 무너질 줄 피하기·카드 쓰기). 테스트 `RoofTests`·`CardTests`·`BotComicTests`
- `src/Tetrafall.Server/` — `Program.cs` (Kestrel·정적 파일 (+ `/play/` = 고도 웹 빌드 godot/client/build/web)·잘못된 주소 400·WebSocket (NET_MAX_PAYLOAD_BYTES 넘으면 그 연결만 1009)·30Hz 루프 스레드 하나·표준 입력 터널 주소), `Rooms.cs` (rooms.js 전부, `OrderedMap` = JS Map 순서. 방마다 게임 틱·스냅샷 글자는 병렬 `Parallel.For` — 방끼리 공유 상태 없음, 끊김 만료·방 닫기·보내기는 루프 스레드에서 방 순서대로), `WsSocket.cs`, `StaticFiles.cs` (resolveFile·배포 폴더 `web/`·방 로그 파일), `Tunnel.cs` (`--online` 터널)
- `src/Tetrafall.Sim/` — 봇 판 시뮬레이션 (`Sim.cs` = tools/sim.js planJobs·runJob·runParallel·summarizeSim·formatSim, summary.json 은 JSON.stringify(…, null, 1) 모양)
- `src/Tetrafall.Trace/` — 판 기록기: `Scenarios.cs` (game-hash.js 시나리오 34개·runScenario 그대로), trace JSONL·해시
- 아직 안 옮긴 메서드는 `Game.Todo.cs` (부르면 NotImplementedException, 괄호 = 작업 id). 옮기면 거기서 지우고 묶음 파일에
- `tests/Tetrafall.Tests/` — `JsCompatTests`, `ProtocolTests` (JS rooms.js 와 같은 각본 → 같은 메시지 25개·로그 12줄), `RoomScenarioTests` (`tools/room-scenarios.mjs` 각본 5개 — 재접속·방 안 설정·상한·예외 격리·빈도 제한 — 를 C# 로 돌려 JS 와 메시지·로그 글자까지 같음), `RoomsUnitTests` (JS 값 바꾸기·이름 정리·긴 글자·빈도·토큰), `ServerProcessTests` (진짜 프로세스: 잘못된 주소 400·큰 메시지 1009·터널 주소·로그 파일 줄 모양), `S1Tests` (시작 지형 70개·물리 21판 비트·판 시작 trace 33판이 JS 정답 자료와 같음, 물리 단위 테스트), `S2Tests` (각본 판 8개 trace 전체가 JS 와 같음 + modes·sky·ghost 테스트 중 전투·봇·연습이 안 끼는 것), `SimTests` (sim.js 작은 판의 요약·화면 표·로그가 JS 와 같음, 워커 수와 상관없음), `S5Tests` (hp·master·킬 점수전·botpos), `AuditTests` (2026-10-30 코드 감사 S1·S3~S10·T3~T5 — JS `test/w1-audit.test.js` 와 같은 내용), `S4Tests` (game-hash 34판 중 C# 가 다 도는 판의 해시가 JS 와 같음 — 안 옮긴 곳에 닿는 판은 건너뜀, 튜토리얼 자동 조종 판 trace, practice·tutorial 테스트), `CsHashTests` (고도 판 전용 C# 자체 기준선: `Scenarios.CS` 판 해시·틱이 `fixtures/cs-hash.json` 과 같음, 돌발 이벤트 `EVENT_KINDS` 의 모든 종류(지금 6종)가 다 나오고 블록 마스터 판엔 0번, 밸런스 표를 빼면 해시가 달라짐, 고정 파일 이름 = CS 순서 그대로)
