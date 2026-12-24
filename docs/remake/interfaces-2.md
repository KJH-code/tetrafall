# 둘째 조각 약속 (글자까지)

첫 조각 약속은 `interfaces.md` (그대로 유효). 여기 적힌 것만 새로 더한다.

모두 docs/remake/interfaces.md 8절로 M0 이 이어 붙인다. 아래 글자가 기준.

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
   in = 다음 전철까지(달리는 중이면 null), on = 달린 지. 앞머리 y = dir 1 이면 −1 + on/1000×v, dir −1 이면 D + 1 − on/1000×v
site (map.id == "site"): {"z":f,"step":k,"in":ms|null,"rim":h,"top":f}   z = 지금 표면(없으면 −1), top = 다음에 멈출 높이
slabs: [{"id":n,"k":"wall"|"rail"|"prop"|"block","x":f,"y":f,"z":i,"dx":-1|0|1,"dy":-1|0|1,"w":i,"h":i,"by":id,"age":ms}]   x·y = 가운데. 빈 목록이면 안 실음
fac: [{"id":n,"x":i,"y":i,"z":i,"ax":i,"ay":i,"in":ms,"of":ms,"by":id}]   칸은 bblocks 에 kind "fac"
players[]: "mud":ms(0 이면 없음) · "held":id(붙든 사람, 없으면 없음) · "swing":{"t":id|null,"k":""|"rail"|"prop"|"block"|"wall","a":rad,"in":ms} · "hat":"id" · "pose":"id"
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
swing {who,target|null,k,ms} · swingEnd {who,target|null,ok}
crown {from:id|null,to:id} · nextMap {id}
이미 있는 ultFail {who,reason} 에 reason "none"(잡을 것 없음)

[E. 때림 종류 (Src.kind)] slab · facade · hook · swing · swingBump · zip
COMIC_WEAPON_LOG 글: slab 벽날리기 · facade 집앞면 · swing 빙글빙글 · swingBump 빙글볼링 · zip 매달려차기
사망 글(GameUtil.CauseKo): train 전철 · mud 굳음. 화면 글: 전철에 실려 감 · 굳어 버림

[F. 서버 함수 (M0 이 빈 몸으로 만들고 부르는 자리를 다 심음)]
Game.MapRules.cs (→ S1)
  public sealed record MapRule(string id, string name, bool crumble, bool rails, bool keepFloorLayer);
  public static readonly Dictionary<string, MapRule> MAP_RULES;   public MapRule Rule => MAP_RULES[mapId];
  void MapBuild(); void MapTick(double dtMs); void WriteMap(JsonOut o); void WriteMapPlayer(JsonOut o, Player p); void WriteMapMatch(JsonOut o);
  double MudWalk(Player p);  // 기본 1
  bool SaveVoid(Player p, bool pull);  // 오리·바꿔치기, pull=false 면 가장자리로 안 끌어당김
  string PickMap(); bool LastSide(Player p);
Game.Roof.cs: public bool BreakRail(int x, int y, int who)   // 부쉈으면 true, railBreak 이벤트까지
Game.Slab.cs (→ S2)
  void CrewReset(); void CrewTick(double dtMs); void CrewKill(Player p); void CrewHit(Player t);
  void CrewWall(Player p, int axis, List<int[]> hits, double speed, ref bool pass);
  public bool KickWall(BBlock b, double dx, double dy, int by);   // S1 의 전철이 부름
  void WriteCrew(JsonOut o); void WriteCrewPlayer(JsonOut o, Player p); void WriteCrewPr(JsonOut o, Player p);
연결(Game.CxWire.cs, M0 만 고침): CxRoundStart 는 CrewReset → RoofBuild → MapBuild → CardRoundStart. CxTick 은 MapTick 을 UpdateCrumble 앞, CrewTick 을 UpdateBowl 뒤. CxWall 은 CrewWall 다음 RailHit. CxKill·CxHitAfter·CxSnapshot·CxSnapshotPlayer 에 각각 덧붙임

[G. 상수]
ConfigMaps.cs: COMIC_MAPS = {"roof","subway","site"} · COMIC_MAP_DEFAULT = "mix" · SUB_FIRST_MS 7000 · SUB_EVERY_MS 9000 · SUB_CRUMBLE_EVERY_MS 6000 · SUB_LAST_EVERY_MS 4000 · SUB_WARN_MS 2500 · SUB_SPEED 22 · SUB_LEN 12 · SUB_HIT_H 2.2 · SUB_EDGE_OK 0.1 · SUB_SAFE_MS 900 · SITE_FIRST_MS 18000 · SITE_EVERY_MS 7000 · SITE_FAST_FROM 4 · SITE_FAST_MS 3500 · SITE_RISE_MS 1500 · SITE_WARN_MS 2000 · SITE_DIP 0.4 · SITE_SET_MS 1500 · SITE_GAP_MS 600 · SITE_WALK 0.5 · SITE_LATE_MS 45000
ConfigCrew.cs: CREW_WALL_H 2 · CREW_WALL_WARN_MS 350 · SLAB_SPEED 11 · SLAB_LEN 7 · SLAB_KB 6 · SLAB_UP 4 · SLAB_DMG 10 · SLAB_STUN_MS 600 · SLAB_SKIP_MS 300 · SLAB_CATCH_SPEED 4 · SLAB_CATCH_KEEP 0.15 · FAC_H 5 · FAC_MS 1600 · FAC_TURN_MS 800 · FAC_MAX_MS 4000 · FAC_SAFE_H 2.5 · OVER_WIND_MS 150 · OVER_BACK 3.5 · OVER_PCT 0.02 · OVER_UP 7 · OVER_DMG 8 · ZIP_FREEZE_MS 100 · ZIP_KICK_KB 5 · ZIP_KICK_UP 4 · ZIP_KICK_DMG 8 · ZIP_UP 9 · SWING_RANGE 2.6 · SWING_MS 900 · SWING_TURNS 1.5 · SWING_R 1.5 · SWING_WALK 0.4 · SWING_KB 11 · SWING_UP 5 · SWING_DMG 12 · SWING_BUMP_KB 7 · SWING_BUMP_UP 4 · SWING_BUMP_DMG 8

[H. 클라 맵 뷰 (world/<맵 id>_view.gd, extends Node3D)]
변수 floor_mesh · grid_fn · low · skip · skip_ver   함수 update(st, dt) · on_event(e) · stale(st) -> bool · clear() · wire_cells(st) -> Dictionary(칸 Vector3i → true) · static is_map(st) -> bool
world.gd 의 map_view 가 지금 맵 뷰. roof_view 이름은 그대로 두고 map_view 가 가리킴
날아가는 물건: world/slab_view.gd  update(st, dt) · on_event(e)
연습용 그림: tools/map_shot.gd -- --map subway|site --fixture tests/fixtures/map_<id>.json --out <png>
fixtures/map_subway.json·map_site.json: 14×14 스냅샷 예 셋씩(평소·예고 중·지나가는/오르는 중)

[I. 클라 설정·저장]
ui.json: server(주소) · voiceOff(참거짓) · hats[] · poses[] · hat · pose · seenMaps[]
core/build_info.gd: const SERVER := ""   package.mjs --server <wss 주소> 가 내보내는 동안만 바꿈
몸: refs.hat_at(Vector3, 머리 기준) — 네 캐릭터 모두. 모자 표 chars/hats.gd HATS{id:{name,how}}
모자 id: rail bowl fart stomp squash selfie flown throw cone gimbap   자세 id: "" shake dance kiss   왕관은 id "crown"(고를 수 없음)
