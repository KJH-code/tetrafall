# 둘째 조각 약속 (글자까지)

첫 조각 약속은 `interfaces.md` (그대로 유효). 여기 적힌 것만 새로 더한다.

이 파일이 원본이다 (interfaces.md 에 다시 옮기지 않음). 아래 글자가 기준.
M0 이 정하거나 고친 것에는 [M0] 을 붙였다: 이미 쓰는 이름과 겹치던 두 개 (이벤트 swing → hookSwing, players[].held → heldBy), 더한 빈 함수, 소품 이름.

[A. 메시지 클라 → 서버]
{"type":"setMap","map":"mix"|"roof"|"subway"|"site"}   방장·판 사이. 연습 방은 누구나·언제나("mix" 는 안 됨)
{"type":"setLook","hat":"<모자 id>"|"","pose":"<자세 id>"|""}   매치 밖 또는 cover 때. 모르는 id 면 전체 무시

[B. 서버 → 클라 접속]
welcome 에 "proto":2 (comic 방만). 클라 const PROTO := 2 (core/net.gd). 다르면 접속을 멈추고 '새 판이 나왔어요' 안내
GET /health → {"ok":true,"proto":2,"tag":"…","commit":"…","rooms":n,"players":n,"upSec":n}
GET /voice/list.json → {"voices":[{"kind":"hit"|"fall","who":"<닉네임>"|"","file":"/voice/…"}]}   없으면 {"voices":[]}
한도를 넘은 접속은 HTTP 503 {"error":"full"}

[C. 스냅샷 (comic 만)]
map: {"choice","id","name"} 그대로. name 은 "옥상"|"지하철"|"공사장"
roof: 세 맵 모두 실음 {edge, warn, rails, props}. 지하철·공사장은 rails 가 "" . 공사장은 edge 0, warn null
sub (map.id == "subway"): {"lanes":[[x0,x1],…],"dir":[1,-1],"in":ms|null,"on":ms|null,"n":k,"v":22,"len":12}
   in = 다음 전철까지(달리는 중이면 null), on = 달린 지, n = 몇 번째 전철(다음 또는 지금 달리는 것, 1부터). [M0]
   앞머리 y = dir 1 이면 −1 + on/1000×v, dir −1 이면 D + 1 − on/1000×v
site (map.id == "site"): {"z":f,"step":k,"in":ms|null,"rim":h,"top":f}   z = 지금 표면(없으면 −1), top = 다음에 멈출 높이
   [M0] step = 지금까지 오르기 시작한 번수(처음 0), in = 다음 오름까지(오르는 중이면 null), rim = 벽 높이 max(2, step+2), top = 오르는 중이면 step−0.4, 아니면 step+1−0.4
roof.props 의 k [M0]: 지하철 "bench"(벤치)·"vend"(자판기, h 2) · 공사장 "drum"(드럼통). 모양 {k,x,y,w,d,h} 그대로, 바닥 높이는 그 칸의 맵 지형 위(지하철 승강장 1, 그 밖 0)
slabs: [{"id":n,"k":"wall"|"rail"|"prop"|"block","x":f,"y":f,"z":i,"dx":-1|0|1,"dy":-1|0|1,"w":i,"h":i,"by":id,"age":ms}]   x·y = 가운데. 빈 목록이면 안 실음
fac: [{"id":n,"x":i,"y":i,"z":i,"ax":i,"ay":i,"in":ms,"of":ms,"by":id}]   칸은 bblocks 에 kind "fac"
players[]: "mud":ms(0 이면 없음) · "heldBy":id(나를 붙든 사람, 없으면 없음. held 는 이미 손 아이템이라 다른 이름 [M0]) · "swing":{"t":id|null,"k":""|"rail"|"prop"|"block"|"wall","a":rad,"in":ms} · "hat":"id" · "pose":"id"
players[].pr: "zip":ms,"zx":f,"zy":f(칸/초) · "hd":1   모두 0 이 아닐 때만
match: "next":"<맵 id>"(choice 가 mix 이고 판이 끝난 뒤 다음 판 시작 전) · "crown":id(있을 때만)

[D. 이벤트]
trainWarn {n,ms} · trainGo {n} · trainEnd {n} · trainSave {who}
mudWarn {step,z,ms} · mudRise {step,z,ms} · mudIn {who} · mudOut {who} · mudSave {who}
death·kill 의 cause 새 값: "train"(+ "dir":1|-1,"lane":i) · "mud"
lastStand {who}   마지막 한 명이라 안 죽음
slab {id,k,by,x,y,z,dx,dy,w,h} · slabCatch {who,id} · slabEnd {id,x,y,why:"rail"|"block"|"slab"|"far"}   사람에 맞으면 hit {kind:"slab",by,target,ok}
facade {id,who,ms} · facadeTurn {id,by,ax,ay,ms} · facadeFall {id,by,ax,ay,hit:[id],window:[id]}
hookThrow·hook 그대로 · hookOver {who,target} · hookZip {who,k:"who"|"rail"|"block"|"prop"|"edge",to:[x,y,z],ms}
hookSwing {who,target|null,k,ms} · hookSwingEnd {who,target|null,ok}   빙글빙글 시작·놓음. swing 은 이미 평타 이벤트(몸·소리·예측이 받음)라 다른 이름 [M0]
crown {from:id|null,to:id} · nextMap {id}
이미 있는 ultFail {who,reason} 에 reason "none"(잡을 것 없음)
이미 있는 castDrop {who,kind} 에 새 칸 why. 자리가 없어 F 가 안 나가면 {who,kind:"skill",why:"room"}(만화 판만, 쿨 안 잃음). why 가 없으면 예전 뜻(기억해 둔 F·R 이 버려짐) [X1]

[E. 때림 종류 (Src.kind)] slab · facade · hook · swing · swingBump · zip
COMIC_WEAPON_LOG 글: slab 벽날리기 · facade 집앞면 · swing 빙글빙글 · swingBump 빙글볼링 · zip 매달려차기
사망 글(GameUtil.CauseKo): train 전철 · mud 굳음. 화면 글: 전철에 실려 감 · 굳어 버림

[F. 서버 함수 (M0 이 빈 몸으로 만들고 부르는 자리를 다 심음)]
Game.MapRules.cs (→ S1)
  public sealed record MapRule(string id, string name, bool crumble, bool rails, bool keepFloorLayer);
  public static readonly Dictionary<string, MapRule> MAP_RULES;   public MapRule Rule   // MAP_RULES[mapId], 표에 없는 맵(튜토리얼 평지)이면 옥상 [M0]
  void MapBuild(); void MapTick(double dtMs); void WriteMap(JsonOut o); void WriteMapPlayer(JsonOut o, Player p); void WriteMapMatch(JsonOut o);
  void MapReset(Player p);  // 사람 하나를 처음 상태로(판 시작마다 MapBuild 보다 먼저, 연습에서 제자리로 갈 때도) [M0]
  double MudWalk(Player p);  // 기본 1
  bool SaveVoid(Player p, bool pull);  // 오리·바꿔치기, pull=false 면 가장자리로 안 끌어당김
  string PickMap(); bool LastSide(Player p);
Game.Roof.cs: public bool BreakRail(int x, int y, int who, double? dx = null, double? dy = null)   // 부쉈으면 true, railBreak 이벤트까지. (dx, dy) 를 안 주면 판 바깥쪽. GridChanged() 는 여러 칸을 다 부순 뒤 부르는 쪽이 한 번 [M0]
Game.Slab.cs (→ S2)
  void CrewReset(); void CrewTick(double dtMs); void CrewKill(Player p); void CrewHit(Player t);
  void CrewWall(Player p, int axis, List<int[]> hits, double speed, ref bool pass);
  public bool KickWall(BBlock b, double dx, double dy, int by);   // S1 의 전철이 부름
  double CrewWalk(Player p);  // 기본 1. MudWalk 와 같은 두 자리에서 곱함 [M0]
  void WriteCrew(JsonOut o); void WriteCrewPlayer(JsonOut o, Player p); void WriteCrewPr(JsonOut o, Player p);
Bot.Comic.cs (→ S1) [M0]: void MapDangers(Game g, Player p, List<Danger> dangers) · bool MapStep(Game g, Player p, List<Player> enemies, List<int[]> avoid)
Bot.Crew.cs (→ S2) [M0]: void CrewDangers(…같음) · bool CrewStep(…같음)   Step 은 할 일을 정했으면 true, 난수는 새 맵·캐릭터일 때만 씀(아니면 옥상 해시가 바뀜)
연결(Game.CxWire.cs, M0 만 고침)
  CxRoundStart: CrewReset → RoofBuild → MapBuild → CardRoundStart
  CxResetPlayer: FlightReset → CardReset → MapReset → CrewKill → (연습 중이면 RailsRestore)
  CxTick: MapTick → UpdateCrumble → SinkRoof → SyncProps → UpdateBowl → CrewTick → UpdateCards
  CxHitAfter: … → CardHitAfter → CrewHit   CxWall: CrewWall → (pass 가 false 면) RailHit   CxVoid: SaveVoid(p, true)   CxKill: CardKill → CrewKill
  CxSnapshot: WriteRoof → WriteMap → WriteCrew   CxSnapshotPlayer: bal → WriteMapPlayer → WriteCrewPlayer
그 밖의 부르는 자리 [M0]: 걷기 배율 MudWalk·CrewWalk 는 Game.Physics.cs IntegratePlayer(만화 판만)와 Game.Cmd.cs WalkMult(pr.sp) 두 곳 — 새 배율도 이 두 함수 안에서만 곱함. WriteCrewPr 은 Game.Cmd.cs WritePr 끝
S1 이 자기 파일에 심을 자리 [M0]: WriteMapMatch(Game.Match.cs WriteMatch 끝) · PickMap(Game.Round.cs StartRound) · LastSide(Kill 첫머리, lastStand 이벤트) · CrewReset(EndRound) · CrewKill(Game.Players.cs RemovePlayer) · ResetArena 에 CrewReset·RoofBuild·MapBuild(연습 방 맵 바꾸기)
겹치지 않게 [M0]: 새 플레이어 칸은 partial class Player 로 S1 은 Game.MapRules.cs(또는 Game.Subway.cs·Game.Site.cs), S2 는 Game.Slab.cs 에. 사망 글 train·mud 는 GameUtil.CauseKo 에 이미 넣음
해시 도구 [M0]: comichash --map roof --chars ninja,tank   맵·캐릭터를 더한 뒤에도 이 값이 그대로여야 함. 없는 맵·캐릭터면 종료 코드 1

[G. 상수]
ConfigMaps.cs: COMIC_MAPS = {"roof","subway","site"} · COMIC_MAP_DEFAULT = "mix" · SUB_FIRST_MS 7000 · SUB_EVERY_MS 9000 · SUB_CRUMBLE_EVERY_MS 6000 · SUB_LAST_EVERY_MS 4000 · SUB_WARN_MS 2500 · SUB_SPEED 22 · SUB_LEN 12 · SUB_HIT_H 2.2 · SUB_EDGE_OK 0.1 · SUB_SAFE_MS 900 · SITE_FIRST_MS 15000 · SITE_EVERY_MS 7000 · SITE_FAST_FROM 4 · SITE_FAST_MS 3500 · SITE_RISE_MS 1500 · SITE_WARN_MS 2000 · SITE_DIP 0.4 · SITE_SET_MS 1500 · SITE_GAP_MS 600 · SITE_WALK 0.5 · SITE_LATE_MS 45000
ConfigCrew.cs: CREW_WALL_H 2 · CREW_WALL_WARN_MS 350 · SLAB_SPEED 11 · SLAB_LEN 7 · SLAB_KB 6 · SLAB_UP 4 · SLAB_DMG 10 · SLAB_STUN_MS 600 · SLAB_SKIP_MS 300 · SLAB_CATCH_SPEED 4 · SLAB_CATCH_KEEP 0.15 · FAC_H 5 · FAC_MS 1600 · FAC_TURN_MS 800 · FAC_MAX_MS 4000 · FAC_SAFE_H 2.5 · OVER_WIND_MS 150 · OVER_BACK 3.5 · OVER_PCT 0.02 · OVER_UP 7 · OVER_DMG 8 · ZIP_FREEZE_MS 100 · ZIP_KICK_KB 5 · ZIP_KICK_UP 4 · ZIP_KICK_DMG 8 · ZIP_UP 9 · SWING_RANGE 2.6 · SWING_MS 900 · SWING_TURNS 1.5 · SWING_R 1.5 · SWING_WALK 0.4 · SWING_KB 11 · SWING_UP 5 · SWING_DMG 12 · SWING_BUMP_KB 7 · SWING_BUMP_UP 4 · SWING_BUMP_DMG 8

[H. 클라 맵 뷰 (world/<맵 id>_view.gd, extends Node3D)]
변수 floor_mesh · grid_fn · low · skip · skip_ver   함수 update(st, dt) · on_event(e) · stale(st) -> bool · clear() · wire_cells(st) -> Dictionary(칸 Vector3i → true) · static is_map(st) -> bool
world.gd 의 map_view 가 지금 맵 뷰. roof_view 이름은 그대로 두고 map_view 가 가리킴
[M0] 파일을 만들기만 하면 world.gd 가 찾음(map_views, 판을 만들 때 한 번 — 그때 _ready 에서 메시·재질을 다 만들어 두면 재질 미리 그리기가 훑음). 파일이 없으면 map_view 는 null 이고 바닥·블록·사람만 그림
[M0] 지금 맵의 뷰만 update·on_event 를 받음. 맵이 바뀌면 앞 뷰의 clear() 를 부르고 숨김: 떨어지던 것·소리를 치우고 floor_mesh 를 처음 크기로. skip 이 바뀌면 skip_ver 를 올림(그때 격자를 다시 깖). stale 은 오래 걸리는 만들기가 남았을 때만 true
[M0] 카메라가 비쳐 보는 칸 = wire_cells(st)(난간 윗칸·스크린도어·거푸집 윗부분. 같은 값이면 같은 사전을 돌려줌) + 두 칸 넘는 건축가 벽의 맨 윗칸(cam_math.gd wall_tops, 저절로)
날아가는 물건: world/slab_view.gd  update(st, dt) · on_event(e)   [M0] 변수 bblocks(건축가 블록 노드)·grid_fn·low, 함수 clear(). 부르는 줄은 world.gd 에 이미 있음(이벤트는 모두 받음, 고르는 것은 뷰)
연습용 그림: tools/map_shot.gd -- --map subway|site --fixture tests/fixtures/map_<id>.json --out <png>
   [M0] --at calm|warn|run|all · --size 10|12|14|16|17|18|19 · --men n · --from top|eye · --low. 테스트에서는 preload 해서 snap(맵, 크기, 순간, 사람 수, 무너진 줄) 을 바로 부름. 배치 식이 바뀌면 --write 로 예시 파일을 다시 씀. --check 는 뷰 없는 맵 확인
fixtures/map_subway.json·map_site.json: 14×14 스냅샷 예 셋씩(평소·예고 중·지나가는/오르는 중)   [M0] 열쇠 calm · warn · run

[I. 클라 설정·저장]
ui.json: server(주소) · voiceOff(참거짓) · hats[] · poses[] · hat · pose · seenMaps[]
core/build_info.gd: const SERVER := ""   package.mjs --server <wss 주소> 가 내보내는 동안만 바꿈
몸: refs.hat_at(Vector3, 머리 기준) — 네 캐릭터 모두. 모자 표 chars/hats.gd HATS{id:{name,how}}
모자 id: rail bowl fart stomp squash selfie flown throw cone gimbap   자세 id: "" shake dance kiss   왕관은 id "crown"(고를 수 없음)

## H. 넓은 판 (units-2.md Y1~Y3)

- 판 크기: 만화 판만 `C.COMIC_FIELD_SIZES` = 2:12, 3:14, 4:16, 5:17, 6:18, 7:19, 8:20. 클라는 지금처럼 스냅샷 `field {w, d}` 를 그대로 믿는다. 연습 방은 늘 16 (`COMIC_PRACTICE_SIZE`).
- 쌓인 블록이 상한을 넘으면: 이벤트 `pieceCrack {id, cells: [[x,y,z],…], ms}` (금이 감, ms 뒤 부서짐) → `pieceBreak {id, cells}` (격자에서 이미 빠짐). `id` 는 그 조각의 `gridPiece` 번호. 금 간 사이 다른 까닭으로 칸이 바뀌면 (뽑힘·무너짐) `pieceBreak` 의 cells 는 실제로 사라진 칸만, 하나도 없으면 `pieceBreak {id, cells: []}` 로 금을 지운다. 판이 끝나면 클라가 스스로 지운다.
- [Y1] 상한 `PILE_MAX` 0.25 (착지한 블록이 덮은 칸 ÷ 난간·벽 줄 안쪽 남은 바닥), 금 `ms` = `PILE_CRACK_MS` 1200, 한 조각씩 `PILE_GAP_MS` 400 간격 — 한꺼번에 금 간 조각은 많아야 넷. 위에 뭐가 얹힌 조각은 안 고른다.
- [Y1] `pieceBreak {cells: []}` 는 조각이 남아 있을 때도 온다: 금 간 사이에 위에 블록·벽이 얹혔거나 층이 내려앉아 칸 자리가 바뀐 때. 금만 지우면 된다 (같은 `id` 로 `pieceCrack` 이 다시 올 수 있음).
- [Y1] 배치: 옥상 소품은 인원 기준 (2·3명 실외기 2, 4명 + 계단실·디딤돌, 5명부터 + 물탱크), 지하철 벤치·자판기와 공사장 드럼통은 14칸부터. 지하철 선로는 12칸 한 줄, 14칸부터 두 줄 (식은 design-2 그대로, 20칸 = 8·9 와 10·11). 공사장 철골 꼭대기 폭 12·14칸 4, 16·18·20칸 6, 17·19칸 7 (높이 3).
- [Y1] 무너짐: 빠른 무너짐 (5초마다) 은 6×6 (홀수 7×7) 까지, 그 뒤 15초에 한 줄 4×4 (홀수 5×5) 까지. 위 G 와 달라진 값: `SITE_FIRST_MS` 18000 · `SUB_EVERY_MS` 10000 · `SUB_CRUMBLE_EVERY_MS` 6500.
