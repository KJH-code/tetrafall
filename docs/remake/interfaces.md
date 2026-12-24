# 단위끼리 지킬 약속 (글자까지)

둘째 조각에서 더한 약속은 `interfaces-2.md`.

단위끼리 글자까지 지킬 약속. 좌표는 게임 좌표(x·y 바닥, z 위), 시간은 ms.

## 0. 스위치
- `Game` 생성자 맨 끝 인자 `bool comic = false` → `public readonly bool comic;`. false 면 계산·난수·스냅샷·로그가 한 글자도 안 바뀜.
- `Rooms` 생성자 맨 끝 인자 `bool comic = false`. `Program.cs` 는 true 로 넘기되 환경변수 `TF_CLASSIC=1` 이면 false. 연습 방도 comic(매치 없음, 붕괴 없음). 튜토리얼 방은 예전 그대로.
- comic 방의 맵은 늘 `"roof"`, `mapChoice` 도 `"roof"`. `Maps.InfoOf(string id)` → `(Name, Log)`: roof 는 `("옥상", "옥상")`, 나머지는 MAPS 그대로. 클라는 `C.MAPS` 에 없는 id 를 만나도 멈추지 않아야 함.

## 1. 서버 연결점 (S1 이 선언·호출, S2 가 `Game.CxWire.cs` 하나에서 구현)
```
partial void CxRoundStart();                 // StartRound 끝, 카운트다운 전
partial void CxResetPlayer(Player p);        // 판 시작마다 사람별
partial void CxCardsChanged(Player p);       // p.cards 가 바뀐 뒤 → p.mods 다시 계산
partial void CxTick(double dtMs);            // UpdateCombat 뒤, 낙사 검사 앞 (playing)
partial void CxHitBefore(Player t, Player? by, Src? src, ref double dx, ref double dy, ref double speed, ref double up, ref double gain);
partial void CxHitAfter(Player t, Player? by, Src? src, double power, bool launch);
partial void CxBasic(Player p, Atk atk, bool landed);
partial void CxDash(Player p);
partial void CxLand(Player p, double fallSpeed);                     // vz 를 0 으로 만들기 전 값(양수)
partial void CxWall(Player p, int axis, List<int[]> hits, double speed, ref bool pass); // pass = true 면 막지 않고 지나감
partial void CxVoid(Player p, ref bool saved);                       // z < -1.5 인 틱마다
partial void CxCrush(Player p, Piece piece, ref bool saved);
partial void CxKill(Player p, string cause);
partial void CxGravity(Player p, ref double grav, ref double airDamp);
partial void CxSnapshot(JsonOut o);                                  // roof 객체
partial void CxSnapshotPlayer(JsonOut o, Player p);                  // bal
```
- `public int edge;` (기본 0) 를 `InXY` 가 씀.
- `Player.Comic.cs` (S1): `public Mods? mods; public List<CardOwn> cards = new();`
- `sealed class CardOwn { public string id; public int lv; public int left = -1; }` (−1 = 횟수 없음)
- `sealed class Mods { public double kbDealt=1, kbTaken=1, walk=1, jump=1, dash=1, dashCd=1, rec=1, reach=0, reachTaken=0; public int airJumps=(int)C.AIR_JUMPS, airDashes=(int)C.AIR_DASHES; }` — null 이면 곱셈 자체를 안 함.
- `Cards.cs` (S1): `record CardDef(string id, string name, string desc1, string desc2, double botWeight)`, `Cards.ALL` 순서 = fist, bean, spring, weight, fart, duck, pot, echo, magnet, balloon, plant, swap. 뽑기: 서로 다른 3장, 2단까지 찬 카드 제외, 종류가 5개면 가진 카드의 다음 단만, 줄 것이 없으면 안 줌. 난수는 `matchRng` 를 따로 둠(`game.rng` 를 안 건드림).
- 카드 이름·설명은 `$D run --project src/Tetrafall.Trace -- cards --gd ../client/core/cards.gd` 로 클라 표를 만듦. 모양: `const CARDS := {"fist": {"name": "왕주먹", "desc": ["…", "…"]}, …}` 와 `const ORDER := [...]`. `-- cards --check` 는 다르면 종료 코드 1.

## 2. 메시지 (클라 → 서버)
- `{"type":"input","seq":n,"fwd":f,"strafe":f,"jump":b,"yaw":f,"pitch":f,"acts":["jump"|"dash"|"push"|"fire"|"skill"|"ult",…],"vt":ms}` — seq 는 1부터 1씩. `vt` = 화면에 그리던 상대의 서버 시각(`Store.view_time - INTERP_DELAY_MS`). seq 가 없으면 예전 처리. comic 방에서 seq 를 쓰는 클라는 위 여섯 행동을 `action` 으로 따로 안 보냄(이모트·유령 투하는 예전 그대로).
- `{"type":"cardPick","i":0|1|2}` · `{"type":"cardHover","i":-1|0|1|2}` · `{"type":"practiceCard","id":"fist","lv":0|1|2}` (연습 방만, 0 = 뗌).
- `{"type":"start"}` 는 `cover` 때도 받아 새 매치.
- 매치 중에도 받는 것: `setName` (누구나), `setChar`·`setColor` (매치 중에 들어와 아직 한 판도 안 뛴 사람만), 방장의 `{"type":"kick","target":id}` (사람만).
- 잘못된 값은 조용히 무시(방을 닫지 않음).

## 3. 스냅샷 (comic 일 때만 실음)
```
"comic": true,
"match": {"n":3,"stage":"none|play|show|pick|reveal|cover","left":ms|null,"goal":5,"winner":id|null,"winnerTeam":"red"|"blue"|null,
          "offers":[{"id":2,"cards":["fist","duck","pot"],"lv":[1,2,1],"hover":-1,"pick":null}]}
"roof": {"edge":0,"warn":ms|null,"rails":"1121…","props":[{"k":"ac|stair|tank|step","x":3,"y":4,"w":2,"d":1,"h":1}]}
players[]: "cards":[["fist",1,-1],["duck",1,0]], "dashMax":ms, "bal":0~3 (0 이면 생략)
players[]: "pr":{"q":seq,"vz":f,"kx":f,"ky":f,"g":b,"st":ms,"fz":ms,"aj":n,"ad":n,"dc":ms,"hb":b,"wb":b,"ch":ms,"cx":f,"cy":f,
                 "sp":걷기 배율(카드·마무리 감속 다 곱한 값),"jv":점프 속도,"av":2단 점프 속도,"gr":중력 배율,"ka":공중 감쇠 배율,"ds":대시 속도,"dm":대시 쿨,"am":공중 점프 최대,"xm":공중 대시 최대,"em":b(이모트 중)}
```
- `pr` 은 seq 를 보낸 사람 칸에만. 연습 방은 `match` 없음.
- `rails` 는 둘레를 (0,0)→(W−1,0)→(W−1,D−1)→(0,D−1)→(0,1) 순서로 한 바퀴, 칸마다 0 없음 · 1 멀쩡 · 2 금. 길이 4×(W−1). `warn` = 다음 줄이 무너지기까지, 3초 안일 때만.
- 승수는 `players[].wins`(매치 시작 때 0), 팀은 `teamWins`. phase 는 show·pick·reveal·cover 동안 `"over"`, 매치가 끝나면 `"lobby"`.
- 카드 고르기 상태의 `left` 는 서버가 셈. 클라는 표시만.

## 4. 이벤트 (events 배열)
`{"type":"launch","who","by","power","dx","dy"}` · `cardPicked {who,card,lv}` · `cardUse {who,card,x,y,z,with?}` (duck·pot·swap·plant) · `stomp {who,x,y,z,r}` · `fart {who,x,y,z,r}` · `echo {who,x,y,z,yaw,n,air}` · `balloon {who,n}` · `railCrack {x,y}` · `railBreak {x,y,who,dx,dy}` · `bowl {who,target,by}` · `crumbleWarn {ring,ms}` · `crumble {ring}` · `matchStart {}` · `matchEnd {winner,winnerTeam}`. 기존 `hit`·`death`·`finalKill` 은 그대로.

## 5. 상수
- 서버 `ConfigComic.cs` (S1, `partial class C`): COMIC_KB_PER_PERCENT 0.014 · LAUNCH_UP_BASE 3.5 · LAUNCH_UP_K 0.55 · LAUNCH_UP_MAX 11 · LAUNCH_STUN_K 0.9 · LAUNCH_STUN_MAX_MS 1400 · COMIC_STOP_MS {light 60, single 100, launch 150} · COMIC_STOP_MULT 1.5 · COMIC_STOP_MAX_MS 240 · MATCH_WINS_BY_COUNT {"2":5,"6":3} · MATCH_SHOW_MS 2600 · MATCH_PICK_MS 12000 · MATCH_REVEAL_MS 900 · MATCH_COUNTDOWN_MS 1600 · MATCH_COVER_MS 9000 · MATCH_BOT_PICK_MS [1200, 2800] · MATCH_BOT_PICK_FAST_MS 400 · CARD_KINDS_MAX 5 · CARD_LV_MAX 2 · CMD_QUEUE_MAX 3 · CMD_HOLD_MS 200 · REWIND_MAX_MS 150 · COMIC_GHOST_CD_MS 3500 · COMIC_CHARS {"ninja","tank"} · AUTO_BOTS 3 · BOT_NAMES {"두부","만두","김치","순대","어묵","단무지","호떡"} (이름은 "봇 두부").
- 서버 `ConfigRoof.cs` (S2): RAIL_CRACK_SPEED 3 · RAIL_BREAK_SPEED 5 · RAIL_KEEP 0.7 · RAIL_H 2 · CRUMBLE_START_BY_COUNT {"2":25000,"4":22000,"6":20000} · CRUMBLE_EVERY_MS 5000 · CRUMBLE_WARN_MS 3000 · CRUMBLE_MIN 4 · CRUMBLE_LATE_EVERY_MS 25000 · CRUMBLE_LATE_MIN 3 · LATE_KB_PER_SEC 0.05 · BOWL_MIN_SPEED 4.5 · BOWL_RADIUS 0.75 · BOWL_K 0.6 · BOWL_UP 4 · BOWL_DMG 6 · BOWL_SKIP_BY_MS 300.
- 클라 `core/print_config.gd` (P1) 와 `ui/paper_config.gd` (U1) 의 색은 글자까지 같게: INK 0e0a1a · PAPER fffdf5 · MINE fff3b0 · RED e5402f · ORANGE f28a1e · YELLOW ffd400 · GREEN 3fae5a · SKY 27b3d6 · BLUE 2f5fd0 · PINK d6336c · SHADE 3b2f7a · SKIN f0b48a. 조각 색: I 하늘 · O 노랑 f6c21c · T 분홍 · S 초록 · Z 빨강 · L 주황 · J 파랑.

## 6. 클라 함수·신호
- P1 `shaders/g3.gd`: 기존 함수 이름 그대로. `toon_material(color, {"ink": px})` 의 `ink` = 먹선 px(720p 기준, 기본 2.0, 0 이면 없음). 새 `G3.print_piece_mesh(low) -> ArrayMesh`, `G3.print_piece_material(opts) -> ShaderMaterial` (opts: transparent, opacity, ink), `G3.PIECE_COLORS`.
- P1 `world/print_post.gd`: `extends CanvasLayer`, `func set_on(on: bool)`, `func kick(px: float, ms: float)` (타격 때 색 어긋남을 잠깐 키움). world.gd 가 `add_to_group("print_post")` 로 붙임.
- P1 `tests/run_tests.gd`: `res://tests/comic/test_*.gd` 를 자동으로 돌림. 뒤 단위는 새 테스트를 그 폴더에만 만듦.
- B1 `chars/body.gd`: `set_cards(cards: Array)` (스냅샷 모양 그대로), `hold(ms: float)`, `face(name: String)` ("idle","glare","hit","fly","scared","win"), `silhouette(on: bool)` (먹 실루엣). `hit`·`launch`·`echo` 이벤트는 기존 길(bodies.on_event → body.on_event)로 몸이 스스로 처리. 카드 소품 자리 `refs.card = {head, face, chest, back, waist, butt, hand_R, foot_R, foot_L}`.
- W1 `world/roof_view.gd`: `extends Node3D`, `func update(st: Dictionary, dt: float)`, `func on_event(e: Dictionary)`.
- W1 `world/roof_stage.gd` (메뉴·대기실 3D): `extends Node3D`, `var cam: Camera3D`, `func setup(opts: Dictionary)` (opts: {"screen":"menu"|"lobby","low":bool}), `func set_people(list: Array)` ([{"id","char","color"}], 메뉴는 닌자·탱크 고정), `func step(dt: float)`.
- U1 `title/title.gd`: 켜는 조건 = 헤드리스 아님 && (방 밖 || phase == "lobby" 이고 연습 아님). `roof_stage.gd` 가 있으면 그것, 없으면 `ui/paper_sky.gdshader` 를 화면 가득. `active_changed` 신호·노드 이름 "Title" 유지.
- U1 `ui/ui_style.gd`: 함수 이름·인자 그대로(pane, button_box, style_button, hud_box, label, body_label, line_edit, style_check). 새 `S.paper(kind, seed)` → StyleBox (kind: "pane","mine","go","danger","off","stamp"), `S.stamp(text, color) -> Control`.
- N1 `core/store.gd`: `view_pos(id)` 가 내 id 면 예측 위치. `core/view.gd`: `View.victory_stage` 값에 "pick","cover" 추가(매치면 서버 stage 로 정함: show → slow/closeup, pick·reveal → pick, cover → cover). 설정 버전 키 `settings_version` = 2.
- F1 `fx/comic_text.gd`: `func pop(text: String, at: Vector3, kind: String)` (kind: "small","big","ko"). 낱말 표: 퍽! 뻑! 쾅! 콰직! 와장창! 뿌웅! 꽥! 텅! 쨍그랑!
- U2 화면 이름: 기존 menu·lobby·game·results + "between"(pick·reveal)·"cover". `U.screen_of` 는 매치면 stage 로 고름. 자동 조종 `--shot-at card|between|cover`, `--cards fist,duck`(연습 방).
- 소리(A1): `View.sound_cue.emit(이름, {})` — "stamp","cardFlip","cardPick","cover","paper". 위 4절 이벤트의 소리는 A1 이 audio.gd 에서 다 냄. 비명은 `hit`+`launch` 를 받은 뒤 `COMIC_STOP_MS` 만큼 늦춰 시작.

## 7. 파일 주인
한 묶음에서 파일 하나는 한 단위만 고친다. 남의 파일을 고쳐야 하면 고치지 말고 결과 보고에 적는다. `core/config.gd`·`Config.g.cs`·`Maps.g.cs`·`chars/moves.gd`·`bodies.bin` 은 만든 파일이라 아무도 안 고친다. JS 판(`server/`·`client/`·`shared/`·`tools/`·`test/`)도 안 건드린다.
