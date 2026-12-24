using System.Text.Json;
using Tetrafall.Core;
using Tetrafall.Core.Js;
using static Tetrafall.Tests.CharKit;

namespace Tetrafall.Tests;

// 지하철 (Game.Subway.cs): 배치·전철 시각표·치임·선로 치움
public class SubwayTests
{
    // 만화 판을 map 하나로 바로 엶 (블록은 안 떨어짐). 다른 맵 테스트도 씀
    public static Game Open(string map, int n, bool team = false, bool bots = false, uint seed = 11)
    {
        var g = new Game(null, characters: true, comic: true) { rng = new Mulberry32(seed).AsFunc(), matchRng = new Mulberry32(seed + 1).AsFunc() };
        for (int i = 0; i < n; i++)
            if (bots) g.AddBot();
            else g.AddPlayer(i + 1);
        if (team) g.SetTeamMode(true);
        Assert.True(g.SetMap(map));
        Assert.True(g.StartRound());
        Assert.Equal(map, g.mapId);
        if (!bots) g.nextSpawnAt = double.PositiveInfinity;
        g.DrainEvents();
        return g;
    }

    public static JsonElement Snap(Game g) => JsonDocument.Parse(g.Snapshot(true)).RootElement;

    public static double At(Game g) => g.time - g.roundStartTime;

    // 판 시작부터 ms 까지. 지나간 이벤트를 (때, 이벤트) 로
    public static List<(double at, JsonElement e)> Until(Game g, double ms)
    {
        var got = new List<(double, JsonElement)>();
        while (At(g) < ms - 1e-6 && g.phase == "playing")
        {
            g.Tick(TICK);
            got.AddRange(Events(g).Select(e => (At(g), e)));
        }
        return got;
    }

    // type 이벤트가 나올 때까지
    public static void TickTo(Game g, string type, double maxMs = 30000)
    {
        for (double t = 0; t < maxMs; t += TICK)
        {
            g.Tick(TICK);
            if (Events(g).Has(type)) return;
        }
        Assert.Fail($"{type} 이 안 나옴 ({g.phase})");
    }

    // 클라 예시 스냅샷과 지형·소품이 같은지 (14칸)
    public static void SameAsExample(Game g, string map)
    {
        var want = JsonDocument.Parse(File.ReadAllText(ComicOffTests.ClientFile($"tests/fixtures/map_{map}.json"))).RootElement.GetProperty("calm");
        var grid = want.GetProperty("grid").EnumerateArray().Select(v => v.GetInt32() == Pieces.CELL.TERRAIN).ToArray();
        Assert.Equal(grid, g.grid.Select(v => v == Pieces.CELL.TERRAIN));
        Assert.Equal(JsonSerializer.Serialize(want.GetProperty("roof")).Replace(".0", ""), JsonSerializer.Serialize(Snap(g).GetProperty("roof")).Replace(".0", ""));
    }

    // 시작 자리 8곳: 땅 위 (겹치는 칸 없음), 벽 안쪽, 서로 떨어져 있음
    public static void SpawnsAreFine(Game g)
    {
        Assert.Equal(8, g.spawnPoints.Length);
        for (int i = 0; i < 8; i++)
        {
            var a = g.spawnPoints[i];
            double z = g.SpawnZ(a.x, a.y);
            Assert.Equal(z, g.ColumnTop((int)Math.Floor(a.x), (int)Math.Floor(a.y)));
            Assert.InRange(a.x, 1 + C.PLAYER_HALF, g.W - 1 - C.PLAYER_HALF);
            Assert.InRange(a.y, 1 + C.PLAYER_HALF, g.D - 1 - C.PLAYER_HALF);
            Assert.Empty(g.OverlappingSolid(g.Aabb(new Player { x = a.x, y = a.y, z = z })));
            for (int k = 0; k < i; k++) Assert.True(JsMath.Hypot(a.x - g.spawnPoints[k].x, a.y - g.spawnPoints[k].y) >= 1, $"{g.W}칸 {k}·{i}");
        }
        foreach (var p in g.Players()) Assert.Equal((g.spawnPoints[p.slot].x, g.spawnPoints[p.slot].y, g.SpawnZ(p.x, p.y)), (p.x, p.y, p.z));
    }

    // from 에서 한 칸씩만 올라 (내려가는 건 마음대로) 갈 수 있는 안쪽 칸 수
    public static int Reach(Game g, int x0, int y0)
    {
        var seen = new HashSet<(int, int)> { (x0, y0) };
        var q = new Queue<(int x, int y)>(seen);
        while (q.TryDequeue(out var c))
            foreach (var (x, y) in new[] { (c.x + 1, c.y), (c.x - 1, c.y), (c.x, c.y + 1), (c.x, c.y - 1) })
                if (x > 0 && y > 0 && x < g.W - 1 && y < g.D - 1 && g.ColumnTop(x, y) <= g.ColumnTop(c.x, c.y) + 1 && seen.Add((x, y))) q.Enqueue((x, y));
        return seen.Count;
    }

    [Theory]
    [InlineData(2, 12, "5-6")]
    [InlineData(3, 14, "5-6 7-8")]
    [InlineData(4, 16, "6-7 8-9")]
    [InlineData(5, 17, "6-7 9-10")]
    [InlineData(6, 18, "7-8 9-10")]
    [InlineData(7, 19, "7-8 10-11")]
    [InlineData(8, 20, "8-9 10-11")]
    public void Layout_for_every_size(int n, int size, string lanes)
    {
        var g = Open("subway", n);
        Assert.Equal(size, g.W);
        Assert.Equal(lanes, string.Join(" ", g.lanes.Select(l => $"{l[0]}-{l[1]}")));
        var sub = Snap(g).GetProperty("sub");
        Assert.Equal(lanes, string.Join(" ", sub.GetProperty("lanes").EnumerateArray().Select(l => $"{l[0].GetInt32()}-{l[1].GetInt32()}")));
        Assert.Equal(g.lanes.Select((_, i) => i % 2 == 0 ? 1 : -1), sub.GetProperty("dir").EnumerateArray().Select(d => d.GetInt32()));

        // 높이: 선로 0, 승강장 1, 바깥 벽 3, 소품은 그 위
        var props = Snap(g).GetProperty("roof").GetProperty("props").EnumerateArray().Select(q => $"{q.Str("k")} {q.Num("x")},{q.Num("y")} {q.Num("w")}x{q.Num("d")}x{q.Num("h")}").ToArray();
        int mid = size / 2 - 1, r = size - 2;
        Assert.Equal(size < 14 ? Array.Empty<string>() : new[] { $"bench 1,{mid} 1x2x1", $"bench {r},{mid} 1x2x1", $"vend {r},3 1x1x2" }, props);
        for (int x = 0; x < size; x++)
            for (int y = 0; y < size; y++)
            {
                int want = g.OnTrack(x) ? 0 : x == 0 || y == 0 || x == size - 1 || y == size - 1 ? 3 : 1;
                if (size >= 14 && (x == 1 || x == r) && (y == mid || y == mid + 1)) want = 2;
                if (size >= 14 && x == r && y == 3) want = 3;
                Assert.True(want == g.ColumnTop(x, y), $"({x},{y}) {g.ColumnTop(x, y)} ≠ {want}");
            }

        SpawnsAreFine(g);
        foreach (var sp in g.spawnPoints) foreach (var l in g.lanes) Assert.True(sp.x + C.PLAYER_HALF <= l[0] || sp.x - C.PLAYER_HALF >= l[1] + 1, $"{size}칸 시작 자리 {sp.x} 가 선로에 걸침");
        Assert.Equal((size - 2) * (size - 2) - (size >= 14 ? 1 : 0), Reach(g, g.lanes[0][0], size / 2)); // 자판기 (2칸) 만 2단 점프
    }

    [Fact]
    public void Example_snapshot_has_the_same_layout() => SameAsExample(Open("subway", 3), "subway");

    [Fact]
    public void Timetable()
    {
        var g = Open("subway", 4);
        double pass = (g.D + 2 * C.SUB_OUT + C.SUB_LEN) / C.SUB_SPEED * 1000, second = 7000 + pass + C.SUB_EVERY_MS;
        var ev = Until(g, second + 100).Where(e => e.e.Str("type")!.StartsWith("train")).ToList();
        Assert.Equal(new[] { "trainWarn 1", "trainGo 1", "trainEnd 1", "trainWarn 2", "trainGo 2" }, ev.Select(e => $"{e.e.Str("type")} {e.e.Num("n")}"));
        foreach (var (at, want) in ev.Select(e => e.at).Zip(new[] { 4500, 7000, 7000 + pass, second - 2500, second })) Assert.InRange(at, want - 1e-6, want + 2 * TICK);
        Assert.InRange(ev[0].e.Num("ms"), 2500 - TICK, 2500);
        Assert.All(g.Players(), p => Assert.True(p.alive)); // 승강장에 서 있으면 안 치임

        // 스냅샷: 달리는 동안 in 은 null, on 은 달린 시간
        var sub = Snap(g).GetProperty("sub");
        Assert.Equal((JsonValueKind.Null, 2.0, 22.0, 12.0), (sub.GetProperty("in").ValueKind, sub.Num("n"), sub.Num("v"), sub.Num("len")));
        Assert.InRange(sub.Num("on"), 1, 200);
        Until(g, second + pass + 100);
        sub = Snap(g).GetProperty("sub");
        Assert.Equal((JsonValueKind.Null, 3.0), (sub.GetProperty("on").ValueKind, sub.Num("n")));
        Assert.InRange(sub.Num("in"), C.SUB_EVERY_MS - 200, C.SUB_EVERY_MS);
    }

    // 바깥 줄이 무너지면 조금 자주, 마지막 한 줄 전 (6×6) 부터 4초
    [Theory]
    [InlineData(1, C.SUB_CRUMBLE_EVERY_MS)]
    [InlineData(5, C.SUB_LAST_EVERY_MS)] // 16칸은 여섯 줄까지
    public void Trains_come_faster_as_the_roof_shrinks(int edge, double gap)
    {
        var g = Open("subway", 4);
        Until(g, 7500);
        g.edge = edge;
        foreach (var p in g.Players()) Place(p, p.slot % 2 == 0 ? 5.5 : 10.5, p.slot < 2 ? 6.5 : 9.5, 0, 1);
        TickTo(g, "trainEnd");
        Assert.InRange(Snap(g).GetProperty("sub").Num("in"), gap - 2 * TICK, gap);
    }

    [Fact]
    public void Train_hits_one_person_per_tick_from_the_head()
    {
        var g = Open("subway", 5);
        Until(g, 6900);
        Place(g.players[1], 7, 9, 0); // 첫 선로 (+y 쪽으로 감) 는 6·7
        Place(g.players[2], 7.5, 3.1, 0);
        Place(g.players[3], 6.5, 3.0, 0);
        Place(g.players[4], 7, 3.2, 0);
        g.players[1].lastHit = new LastHit { by = 5, kind = "push", name = "가" };
        g.players[1].hitAt = g.time;
        var ev = Until(g, 8000);
        var dead = ev.Where(e => e.e.IsType("death")).ToList();
        Assert.Equal(new[] { 3.0, 2, 4, 1 }, dead.Select(e => e.e.Num("who")));
        Assert.Equal(4, dead.Select(e => e.at).Distinct().Count());
        Assert.InRange(dead[2].at - dead[0].at, TICK, 2 * TICK + 1e-6); // 붙어 선 셋은 이어진 세 틱에
        Assert.All(dead, e => Assert.Equal(("train", 1.0, 0.0), (e.e.Str("cause"), e.e.Num("dir"), e.e.Num("lane"))));
        Assert.All(ev.Where(e => e.e.IsType("kill")), e => Assert.Equal(("train", 1.0, 0.0), (e.e.Str("cause"), e.e.Num("dir"), e.e.Num("lane"))));
        Assert.Equal(5, g.winnerId);
    }

    // 반대로 가는 둘째 선로, 살짝 걸친 몸·높이 뜬 몸은 봐줌
    [Fact]
    public void Edges_and_height()
    {
        var g = Open("subway", 4);
        Until(g, 6950);
        g.players[1].z = 1;
        Place(g.players[1], 6 - C.PLAYER_HALF + 0.09, 7, 0, 1); // 승강장 끝에서 0.09칸 걸침
        Place(g.players[2], 7, 4, 0, 1);
        g.grid[g.Idx(6, 4, 0)] = g.grid[g.Idx(7, 4, 0)] = Pieces.CELL.SHAPE_BASE; // 블록 위 (발 1칸) 라도 치임
        Place(g.players[3], 9, 7, 0);
        var ev = Until(g, 8000).Where(e => e.e.IsType("death")).ToList();
        Assert.Equal(new[] { (2.0, 1.0, 0.0), (3.0, -1.0, 1.0) }, ev.Select(e => (e.e.Num("who"), e.e.Num("dir"), e.e.Num("lane"))));
        Assert.True(g.players[1].alive);
        Assert.Equal(0, g.ColumnTop(6, 4)); // 선로 블록도 치워짐

        g = Open("subway", 4);
        TickTo(g, "trainGo");
        for (int i = 0; i < 45; i++) // 지붕 위 (2.2 넘게) 에 떠 있는 동안
        {
            Place(g.players[1], 7, 7, 0, 2.5);
            g.Tick(TICK);
        }
        Assert.True(g.players[1].alive);
    }

    [Fact]
    public void Duck_and_swap_save_from_the_train()
    {
        var g = Open("subway", 4);
        g.GiveCard(g.players[1], "duck");
        Until(g, 6950);
        Place(g.players[1], 7, 7, 0);
        var ev = Until(g, 8500);
        Assert.Equal(1, Assert.Single(ev, e => e.e.IsType("trainSave")).e.Num("who"));
        Assert.DoesNotContain(ev, e => e.e.IsType("death"));

        // 바꿔치기: 민 사람이 그 자리로 와서 대신 치임. 킬은 바꾼 사람
        g = Open("subway", 4);
        g.GiveCard(g.players[1], "swap");
        Until(g, 6950);
        Place(g.players[1], 7, 7, 0);
        Place(g.players[2], 3.5, 7, 0, 1);
        g.players[1].lastHit = new LastHit { by = 2, kind = "push", name = "나" };
        g.players[1].hitAt = g.time;
        ev = Until(g, 8000);
        Assert.Equal(1, Assert.Single(ev, e => e.e.IsType("trainSave")).e.Num("who"));
        var dead = Assert.Single(ev, e => e.e.IsType("death")).e;
        Assert.Equal((2.0, "train", 1.0), (dead.Num("who"), dead.Str("cause"), dead.Num("by")));
        Assert.InRange(g.players[1].x, 3, 4);
    }

    // 선로에 쌓인 블록·건축가 벽은 지나가며 치워지고 승강장은 그대로
    [Fact]
    public void Train_clears_the_track()
    {
        var g = Open("subway", 4);
        for (int z = 0; z < 5; z++) g.grid[g.Idx(6, 7, z)] = g.grid[g.Idx(9, 3, z)] = g.grid[g.Idx(5, 7, 1 + z)] = Pieces.CELL.SHAPE_BASE;
        for (int z = 0; z < 2; z++) Assert.True(g.PlaceBBlock(g.players[1], 7, 9, z, "wall", 77));
        Until(g, 9000);
        for (int y = 0; y < g.D; y++) for (int x = 6; x <= 9; x++) Assert.Equal(0, g.ColumnTop(x, y));
        Assert.DoesNotContain(g.bblocks.Values, b => g.OnTrack(b.x));
        Assert.Equal(6, g.ColumnTop(5, 7));
    }

    // 승강장 층 (z 0) 은 선로가 메워져 꽉 차도 안 지워짐. 그 위층은 지워짐
    [Fact]
    public void Platform_layer_is_never_cleared()
    {
        var g = Open("subway", 4);
        void Fill(int z)
        {
            for (int x = 1; x < g.W - 1; x++) for (int y = 1; y < g.D - 1; y++) if (g.grid[g.Idx(x, y, z)] == 0) g.grid[g.Idx(x, y, z)] = Pieces.CELL.SHAPE_BASE;
        }
        void Clear() => typeof(Game).GetMethod("ClearPlayLayers", System.Reflection.BindingFlags.NonPublic | System.Reflection.BindingFlags.Instance)!.Invoke(g, null);
        Fill(0);
        Clear();
        Assert.Equal((1, 1), (g.ColumnTop(3, 3), g.ColumnTop(6, 5)));
        Fill(1);
        Clear();
        Assert.Equal((1, 1, 3), (g.ColumnTop(3, 3), g.ColumnTop(6, 5), g.ColumnTop(0, 3)));
    }

    // 다른 맵으로 바꾸면 전철도 없음
    [Fact]
    public void Practice_switches_maps_and_trains_keep_coming()
    {
        var g = new Game(null, characters: true, comic: true) { rng = new Mulberry32(5).AsFunc() };
        g.AddPlayer(1);
        Assert.True(g.StartPractice());
        Until(g, 3000);
        Assert.False(g.SetMap("mix"));
        Assert.True(g.SetMap("subway"));
        Assert.Equal(1, g.players[1].z);
        Events(g);
        var ev = Until(g, 3000 + 7100);
        Assert.InRange(ev.First(e => e.e.IsType("trainGo")).at, 10000 - 1e-6, 10000 + 2 * TICK); // 바꾼 때부터 7초
        Place(g.players[1], g.lanes[0][0] + 1, 5, 0); // 연습은 죽지 않고 (또는 바로 살아남)
        Until(g, 12000);
        Assert.Equal("playing", g.phase);
        Assert.True(g.SetMap("roof"));
        Assert.Empty(g.lanes);
        Assert.NotEmpty(g.rails);
        Assert.DoesNotContain("\"sub\"", g.Snapshot());
        Assert.DoesNotContain(Until(g, 40000), e => e.e.Str("type")!.StartsWith("train"));
    }
}
