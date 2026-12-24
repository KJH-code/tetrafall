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

    double mapFrom; // 맵 시계의 0: 판 시작부터 잰 때 (연습에서 맵을 바꾸거나 시멘트가 빠지면 그때부터 다시)

    // 전철·시멘트가 보는 시계. 카운트다운에는 0, 판이 끝나면 멈춤
    double MapClock() => phase == "countdown" ? 0 : (phase == "playing" ? time : roundEndTime) - roundStartTime - mapFrom;

    // 판 시작: 난간 (RoofBuild) 뒤, 카드 앞. 배치·소품·맵 상태를 놓고 시작 높이도 맞춤
    void MapBuild()
    {
        mapFrom = phase == "playing" ? Elapsed() : 0;
        lanes = new();
        spawnPoints = C.spawnPointsFor(W, D); // 연습에서 맵을 바꾸면 앞 맵이 옮긴 자리가 남아 있음
        if (Rule.id == C.COMIC_MAP) return;
        if (Rule.id == "subway") SubBuild();
        else SiteBuild();
        foreach (var p in Players())
        {
            var sp = spawnPoints[p.slot % spawnPoints.Length];
            (p.x, p.y, p.z, p.yaw) = (sp.x, sp.y, SpawnZ(sp.x, sp.y), sp.yaw);
        }
    }

    // 안 부서지는 지형 기둥: z 부터 h 칸
    void FillColumn(int x, int y, int z, int h)
    {
        for (int i = z; i < Math.Min(H, z + h); i++) grid[Idx(x, y, i)] = Pieces.CELL.TERRAIN;
    }

    // 소품 하나를 맵 지형 위에 (roof.props 로도 알림)
    void PutProp(string k, int x, int y, int w, int d, int h)
    {
        var q = new RoofProp { k = k, x = x, y = y, w = w, d = d, h = h, z = ColumnTop(x, y) };
        foreach (var (cx, cy) in PropCells(q)) FillColumn(cx, cy, q.z, h);
        props.Add(q);
    }

    // 사람 하나를 처음 상태로 (판 시작마다 사람별 — MapBuild 보다 먼저, 연습에서 제자리로 갈 때도)
    void MapReset(Player p)
    {
        p.mud = 0;
        p.inMud = false;
        p.trainSafe = time + C.SUB_SAFE_MS; // 연습: 선로가 제자리인 허수아비가 같은 전철에 틱마다 치이지 않게
    }

    // 바꿔치기로 판 밖에 놓이는 높이에 더함: 바깥 벽이 옥상 난간보다 높은 만큼 (돌아올 틈이 옥상과 같게)
    double SwapRise() => Rule.id == "subway" ? C.SUB_FLOOR_H : Rule.id == "site" ? SiteRimH(siteStep) - C.SITE_RIM_H : 0;

    // 틱마다 (playing): UpdateCrumble 앞. 전철·시멘트
    void MapTick(double dtMs)
    {
        if (Rule.id == "subway") SubTick();
        else if (Rule.id == "site") SiteTick(dtMs);
    }

    // 스냅샷 맨 위 (roof 바로 뒤): sub · site
    void WriteMap(JsonOut o)
    {
        if (Rule.id == "subway") WriteSub(o);
        else if (Rule.id == "site") WriteSite(o);
    }

    // 스냅샷 players[]: mud · hat · pose
    void WriteMapPlayer(JsonOut o, Player p)
    {
        if (p.alive && p.mud > 0) o.P("mud", Math.Ceiling(p.mud));
    }

    // 스냅샷 match 안 맨 끝: next · crown
    void WriteMapMatch(JsonOut o)
    {
        if (match?.next is { } next) o.P("next", next);
        if (crown is { } c) o.P("crown", c);
    }

    // 걷기 배율 (1 = 그대로). 물리 (IntegratePlayer) 와 스냅샷 pr.sp (WalkMult) 가 같이 곱함
    double MudWalk(Player p) => InMud(p) ? C.SITE_WALK : 1;

    // 죽을 뻔한 사람을 카드가 살림 (둘 다 있으면 바꿔치기 먼저). pull = false 면 바뀐 상대를 지붕 끝으로 안 당김 (전철·시멘트)
    bool SaveVoid(Player p, bool pull) => SwapVoid(p, pull) || DuckVoid(p);

    // 이번 판의 맵 id. "mix" 면 앞 판이 끝날 때 뽑아 둔 것 (NextMap), 매치 첫 판과 매치가 없는 판은 옥상
    string PickMap()
    {
        if (mapChoice != C.COMIC_MAP_DEFAULT) return mapChoice;
        string id = match?.next ?? C.COMIC_MAP;
        if (match != null) match.next = null;
        return id;
    }

    // 다음 판의 맵을 주머니에서 (matchRng 만 씀 — rng 를 쓰면 옥상 해시가 바뀜). 첫 판의 옥상도 첫 주머니에서 나온 셈이라 세 판 안에 세 맵이 다 나옴
    void NextMap()
    {
        if (mapChoice != C.COMIC_MAP_DEFAULT) return;
        var m = match!;
        if (m.maps.Count == 0) m.maps.AddRange(C.COMIC_MAPS);
        if (m.n == 1) m.maps.Remove(mapId);
        int i = (int)Math.Floor(matchRng() * m.maps.Count);
        if (m.maps[i] == mapId) i = (i + 1) % m.maps.Count; // 연달아 같은 맵이면 다음 것 먼저
        m.next = m.maps[i];
        m.maps.RemoveAt(i);
        Emit(o => o.P("type", "nextMap").P("id", m.next));
        Log($"  [맵] 다음 판: {MAP_RULES[m.next].name}");
    }

    // 남은 사람 (팀전이면 남은 팀) 이 p 쪽뿐인가 → Kill 이 lastStand 만 내고 안 죽임. 같은 틱에 여럿이 죽어도 늘 승자가 있음
    bool LastSide(Player p) => phase == "playing" && mode == "survival" && Participants().Count >= C.MIN_PLAYERS && !Players().Any(q => q != p && q.alive && !SameTeam(p, q));
}
