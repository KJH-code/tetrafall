using Tetrafall.Core.Js;

namespace Tetrafall.Core;

// 만화 판 맵 하나의 규칙: crumble = 바깥 줄이 무너짐 · rails = 부서지는 난간 · keepFloorLayer = 꽉 찬 층 지우기에서 바닥 층 (z 0) 을 뺌
public sealed record MapRule(string id, string name, bool crumble, bool rails, bool keepFloorLayer);

// 맵마다 다른 것이 갈라지는 자리 (만화 판만). 부르는 줄은 Game.CxWire.cs·Game.Cmd.cs·Game.Physics.cs 에 이미 있음 — 본문만 채우면 됨 (docs/remake/interfaces-2.md F).
// 맵별 상태·플레이어 칸은 새 파일 (Game.Subway.cs·Game.Site.cs) 에 partial 로 두고, 여기서는 Rule.id 로 나눠 주기만
public sealed partial class Game
{
    // 새 맵은 Maps.MAPS·MAP_IDS 에 넣지 않음 (무작위 맵이 난수에 걸려 예전 판 해시가 바뀜)
    public static readonly Dictionary<string, MapRule> MAP_RULES = new()
    {
        ["roof"] = new("roof", "옥상", crumble: true, rails: true, keepFloorLayer: false),
        ["subway"] = new("subway", "지하철", crumble: true, rails: false, keepFloorLayer: true),
        ["site"] = new("site", "공사장", crumble: false, rails: false, keepFloorLayer: false),
    };

    // 표에 없는 맵 (튜토리얼·시험 판의 평지) 은 옥상 규칙
    public MapRule Rule => MAP_RULES.TryGetValue(mapId, out var r) ? r : MAP_RULES[C.COMIC_MAP];

    // 판 시작: 난간 (RoofBuild) 뒤, 카드 앞. 배치·소품·맵 상태를 놓고 시작 높이도 맞춤
    void MapBuild() { }

    // 사람 하나를 처음 상태로 (판 시작마다 사람별 — MapBuild 보다 먼저, 연습에서 제자리로 갈 때도)
    void MapReset(Player p) { }

    // 틱마다 (playing): UpdateCrumble 앞. 전철·시멘트
    void MapTick(double dtMs) { }

    // 스냅샷 맨 위 (roof 바로 뒤): sub · site
    void WriteMap(JsonOut o) { }

    // 스냅샷 players[]: mud · hat · pose
    void WriteMapPlayer(JsonOut o, Player p) { }

    // 스냅샷 match 안 맨 끝: next · crown
    void WriteMapMatch(JsonOut o) { }

    // 걷기 배율 (1 = 그대로). 물리 (IntegratePlayer) 와 스냅샷 pr.sp (WalkMult) 가 같이 곱함
    double MudWalk(Player p) => 1;

    // 죽을 뻔한 사람을 카드가 살림 (둘 다 있으면 바꿔치기 먼저). pull = false 면 바뀐 상대를 지붕 끝으로 안 당김 (전철·시멘트)
    bool SaveVoid(Player p, bool pull) => SwapVoid(p) || DuckVoid(p);

    // 이번 판의 맵 id. mapChoice 가 "mix" 면 주머니에서 (matchRng 만 씀 — rng 를 쓰면 옥상 해시가 바뀜)
    string PickMap() => mapChoice;

    // 남은 사람 (팀전이면 남은 팀) 이 p 쪽뿐인가 → Kill 이 lastStand 만 내고 안 죽임
    bool LastSide(Player p) => false;
}
