using System.Reflection;
using System.Text.Json;
using Tetrafall.Core;
using Tetrafall.Core.Js;
using Tetrafall.Server;
using static Tetrafall.Tests.CharKit;
using static Tetrafall.Tests.SubwayTests;

namespace Tetrafall.Tests;

// 둘째 조각 리뷰 (docs/remake/review-2.md) 에서 확인된 서버 규칙 지적을 고정: 1 (격자 위에서 F)·3·6 (소품 뽑기)·5 (F 가 안 나간 까닭)·7 (층 지우기와 건축가 블록)·M5 (봇 캐릭터)
public class Review2Tests
{
    sealed class Sock : ISocket
    {
        public bool Open => true;
        public void Send(string text) { }
    }

    static void Call(Game g, string name) => typeof(Game).GetMethod(name, BindingFlags.NonPublic | BindingFlags.Instance)!.Invoke(g, null);

    static void Ult(Game g, Player p)
    {
        p.ult = g.UltMax(p);
        Act(g, p.id, "ult");
    }

    // 격자에는 있는데 건축가 블록 표에도 솟은 땅 표에도 없는 상자 (아무도 못 지움)
    static List<string> Orphans(Game g)
    {
        var out_ = new List<string>();
        for (int x = 0; x < g.W; x++)
            for (int y = 0; y < g.D; y++)
                for (int z = 0; z < g.H; z++)
                    if (g.grid[g.Idx(x, y, z)] == Pieces.CELL.BUILD && !g.bblocks.ContainsKey(GameUtil.CellKey(x, y, z)) && !g.quakes.Any(q => q.cells.Any(c => c[0] == x && c[1] == y && c[2] == z))) out_.Add($"({x},{y},{z})");
        return out_;
    }

    static (Rooms rooms, Conn me, List<string> log) Host(uint seed, bool start)
    {
        double t = 0;
        var log = new List<string>();
        var rooms = new Rooms(serverLog: log.Add, rng: new Mulberry32(seed).AsFunc(), now: () => t += 100, comic: true);
        var me = rooms.Connect(new Sock());
        rooms.MessageText(me, "{\"type\":\"create\"}");
        if (!start) return (rooms, me, log);
        var g = me.room!.game;
        g.SetChar(me.id, "builder");
        rooms.MessageText(me, "{\"type\":\"start\"}");
        for (int i = 0; i < 600 && g.phase != "playing"; i++) g.Tick(TICK);
        Assert.Equal("playing", g.phase);
        g.nextSpawnAt = double.PositiveInfinity;
        g.DrainEvents();
        return (rooms, me, log);
    }

    // ---------- 1: 격자 위에서 F ----------
    // 풍선으로 높이 떠서 누른 공중 F: 방이 안 닫히고, 기둥 없이 위로 튀어 오름
    [Theory]
    [InlineData(17.0)]
    [InlineData(17.2)]
    [InlineData(22.5)]
    public void Air_F_above_the_grid_boosts_and_keeps_the_room(double z)
    {
        var (rooms, me, log) = Host(3, true);
        var g = me.room!.game;
        var p = g.players[me.id];
        Place(p, 5.5, 5.5, 0, z);
        p.grounded = false;
        rooms.MessageText(me, "{\"type\":\"action\",\"name\":\"skill\"}");
        Assert.True(me.room != null && rooms.Has(me.room.code), string.Join(" / ", log));
        Assert.Equal((C.BUILDER_PAD_BOOST, false, 0), (p.vz, p.grounded, g.bblocks.Count));
        Assert.False(Events(g).Find("padBoost")!.Value.GetProperty("stand").GetBoolean());
        Assert.True(p.skillReadyAt > g.time); // 나갔으니 쿨이 돎
    }

    // 격자 꼭대기까지 쌓인 기둥 위의 땅 F: 세울 칸이 없으니 까닭만 알리고 쿨은 그대로
    [Fact]
    public void Ground_F_on_the_top_of_the_grid_keeps_the_room()
    {
        var (rooms, me, log) = Host(3, true);
        var g = me.room!.game;
        var p = g.players[me.id];
        for (int z = 0; z < g.H; z++) g.grid[g.Idx(5, 5, z)] = Pieces.CELL.TERRAIN;
        Place(p, 5.5, 5.5, 0, g.H);
        rooms.MessageText(me, "{\"type\":\"action\",\"name\":\"skill\"}");
        Assert.True(me.room != null && rooms.Has(me.room.code), string.Join(" / ", log));
        Assert.Equal((0.0, false), (p.wallAt, p.skillReadyAt > g.time));
        Assert.Equal("room", Events(g).Find("castDrop")!.Value.Str("why"));
    }

    // 네 캐릭터의 F·R·평타를 격자 아래·꼭대기 언저리·위, 판 안·끝·밖에서. 하나라도 예외면 그 방은 닫힘
    [Fact]
    public void Every_move_is_safe_at_any_height_and_place()
    {
        var bad = new List<string>();
        foreach (var map in C.COMIC_MAPS)
            foreach (var ch in C.COMIC_CHARS)
                foreach (var act in new[] { "skill", "ult", "push" })
                    foreach (var z in new[] { -2.5, -0.4, 14.6, 15.5, 16, 17.2, 23 })
                        foreach (var x in new[] { -1.2, 0.4, 5.5 })
                            foreach (bool ground in new[] { true, false })
                            {
                                var g = Open(map, 3);
                                var (p, t) = (g.players[1], g.players[2]);
                                p.@char = ch;
                                if (ground && g.InXY((int)Math.Floor(x), 5)) for (int k = 0; k < Math.Min(g.H, z); k++) g.grid[g.Idx((int)Math.Floor(x), 5, k)] = Pieces.CELL.SHAPE_BASE;
                                Place(p, x, 5.5, 0, z);
                                Place(t, x + 1.2, 5.5, 0, z);
                                p.grounded = ground;
                                g.PlaceBBlock(t, 7, 5, g.H - 1, "wall", 900);
                                try
                                {
                                    if (act == "ult") Ult(g, p);
                                    else Act(g, 1, act);
                                    for (int i = 0; i < 40; i++) g.Tick(TICK);
                                    g.Snapshot(true);
                                }
                                catch (Exception e)
                                {
                                    bad.Add($"{map} {ch} {act} ({x}, {z}) {(ground ? "땅" : "공중")}: {e.Message} {e.StackTrace?.Split('\n').FirstOrDefault(l => l.Contains("Tetrafall.Core"))?.Trim()}");
                                }
                            }
        Assert.True(bad.Count == 0, $"{bad.Count}건\n" + string.Join("\n", bad.Take(5)));
    }

    // ---------- 3·6: 소품을 R 로 뽑기 ----------
    // 맵마다 있는 소품을 다. 얹힌 건축가 기둥이 있으면 그 자리에 뜨고, 어느 쪽이든 소품 칸만 비고 바닥은 그대로
    [Theory]
    [InlineData("subway", "bench", false)]
    [InlineData("subway", "bench", true)]
    [InlineData("subway", "vend", false)]
    [InlineData("subway", "vend", true)]
    [InlineData("site", "drum", false)]
    [InlineData("site", "drum", true)]
    [InlineData("roof", "ac", false)]
    [InlineData("roof", "ac", true)]
    [InlineData("roof", "stair", true)]
    public void Hook_R_pulls_only_the_prop_out_of_the_floor(string map, string k, bool loaded)
    {
        var g = Open(map, 8);
        var q = g.props.First(q => q.k == k);
        var cells = Enumerable.Range(q.x, q.w).SelectMany(x => Enumerable.Range(q.y, q.d).Select(y => (x, y))).ToList();
        Assert.Equal(map == "subway" ? C.SUB_FLOOR_H : 0, q.z);
        Assert.All(cells, c => Assert.Equal(q.z + q.h, g.ColumnTop(c.x, c.y)));
        for (int i = 0; loaded && i < 2; i++) Assert.True(g.PlaceBBlock(g.players[2], q.x, q.y, q.z + q.h + i, "pad", 900));
        // 소품 옆 (판 안쪽, 계단실은 디딤돌 반대쪽) 에 서서 소품을 봄
        double mx = q.x + q.w / 2.0, side = k == "stair" || mx < g.W / 2.0 ? 1 : -1;
        var hook = g.players[1];
        hook.@char = "hook";
        for (int i = 2; i <= 8; i++) Place(g.players[i], g.W / 2.0, g.D - 1.5, 0, 6); // 잡을 사람은 없음
        Place(hook, mx + side * (q.w / 2.0 + 0.8), q.y + 0.5, side > 0 ? Math.PI : 0, q.z);
        int floor = Enumerable.Range(0, g.W).Sum(x => Enumerable.Range(0, g.D).Count(y => g.GridAt(x, y, 0) != 0));
        Ult(g, hook);
        Assert.Equal("prop", Events(g).Find("hookSwing")!.Value.Str("k"));
        Assert.DoesNotContain(q, g.props);
        foreach (var (x, y) in cells)
        {
            for (int z = 0; z < q.z; z++) Assert.Equal(Pieces.CELL.TERRAIN, g.GridAt(x, y, z));
            for (int z = q.z; z < q.z + q.h; z++) Assert.Equal(0, g.GridAt(x, y, z));
        }
        Assert.Equal(floor - (q.z == 0 ? cells.Count : 0), Enumerable.Range(0, g.W).Sum(x => Enumerable.Range(0, g.D).Count(y => g.GridAt(x, y, 0) != 0)));
        if (loaded) for (int i = 0; i < 2; i++) Assert.Equal(Pieces.CELL.BUILD, g.GridAt(q.x, q.y, q.z + q.h + i));
        Assert.Empty(Orphans(g));
    }

    // 소품은 어느 판 크기에서도 그 맵 바닥 바로 위 (뽑기·맞추기가 믿는 높이): 지하철 승강장 1, 그 밖 0
    [Fact]
    public void Props_stand_on_the_map_floor_at_every_size()
    {
        foreach (var map in C.COMIC_MAPS)
            for (int n = 2; n <= 8; n++)
                Assert.All(Open(map, n).props, q => Assert.Equal(map == "subway" ? C.SUB_FLOOR_H : 0, q.z));
    }

    // 소품 위에 쌓인 블록은 소품만큼 내려앉음 (승강장은 그대로)
    [Fact]
    public void Blocks_on_a_pulled_bench_sink_onto_the_platform()
    {
        var g = Open("subway", 8);
        var q = g.props.First(q => q.k == "bench");
        g.grid[g.Idx(q.x, q.y, 2)] = Pieces.CELL.SHAPE_BASE;
        g.gridPiece[g.Idx(q.x, q.y, 2)] = 41;
        var hook = g.players[1];
        hook.@char = "hook";
        for (int i = 2; i <= 8; i++) Place(g.players[i], g.W / 2.0, g.D - 1.5, 0, 6);
        Place(hook, q.x + 1.8, q.y + 1.5, Math.PI, 1); // 벤치의 안 덮인 쪽 앞
        Ult(g, hook);
        Assert.Equal("prop", Events(g).Find("hookSwing")!.Value.Str("k"));
        Assert.Equal((Pieces.CELL.TERRAIN, Pieces.CELL.SHAPE_BASE, 0, 41), (g.GridAt(q.x, q.y, 0), g.GridAt(q.x, q.y, 1), g.GridAt(q.x, q.y, 2), g.gridPiece[g.Idx(q.x, q.y, 1)]));
        Assert.Equal(1, g.ColumnTop(q.x, q.y + 1));
    }

    // 무너진 줄에 걸친 소품이 떨어질 때도 위의 건축가 기둥이 표와 어긋나지 않음
    [Fact]
    public void Crumbling_prop_leaves_no_orphan_boxes()
    {
        var g = Open("roof", 8);
        for (int x = 0; x < 2; x++) g.grid[g.Idx(x, 4, 0)] = Pieces.CELL.TERRAIN;
        g.props.Add(new RoofProp { k = "ac", x = 0, y = 4, w = 2, d = 1, h = 1 });
        for (int i = 0; i < 2; i++) Assert.True(g.PlaceBBlock(g.players[1], 1, 4, 1 + i, "pad", 900));
        Call(g, "Crumble");
        Assert.Equal((0, 2), (g.GridAt(1, 4, 0), g.bblocks.Count));
        Assert.Empty(Orphans(g));
        Until(g, At(g) + 26000);
        Assert.Equal(0, g.grid.Count(v => v == Pieces.CELL.BUILD));
    }

    // ---------- 5: F 가 안 나간 까닭 ----------
    // 지하철 유리문·공사장 거푸집에 붙어 바깥을 보고 F: 쿨은 안 잃고 castDrop {kind: skill, why: room}. 한 칸 떨어지면 벽이 섬
    [Theory]
    [InlineData("subway", 1)]
    [InlineData("site", 0)]
    public void Wall_with_no_room_says_why(string map, double z)
    {
        var g = Open(map, 4);
        var p = g.players[1];
        p.@char = "builder";
        Place(p, 1.35, 5.5, Math.PI, z);
        Act(g, 1, "skill");
        var e = Events(g).Find("castDrop")!.Value;
        Assert.Equal((1.0, "skill", "room"), (e.Num("who"), e.Str("kind"), e.Str("why")));
        Assert.Equal((0.0, false), (p.wallAt, p.skillReadyAt > g.time));
        Place(p, 2.5, 5.5, Math.PI, z);
        Act(g, 1, "skill");
        Assert.True(p.wallAt > 0);
        Assert.False(Events(g).Has("castDrop"));
    }

    // 예전 판은 그대로 조용함 (해시), 맞아서 버려진 F 에는 why 가 없음
    [Fact]
    public void Why_is_only_for_comic_and_only_for_room()
    {
        var (g, _, p) = Setup("builder", "ninja");
        for (int y = 0; y < g.D; y++) for (int z = 0; z < 3; z++) g.grid[g.Idx(0, y, z)] = Pieces.CELL.TERRAIN;
        Place(p(1), 1.35, 5.5, Math.PI);
        Act(g, 1, "skill");
        Assert.Equal(0, p(1).wallAt);
        Assert.False(Events(g).Has("castDrop"));

        var c = Open("roof", 2);
        Place(c.players[1], 5.5, 5.5);
        Act(c, 1, "push");
        Act(c, 1, "skill"); // 평타 준비 중이라 기억해 둠
        Assert.Equal("skill", c.players[1].castQueued);
        Assert.True(c.ApplyKnockback(c.players[1], 1, 0, 3, 3, 500, 5, new Src(2, "push")));
        var e = Events(c).Find("castDrop")!.Value;
        Assert.Equal(("skill", false), (e.Str("kind"), e.TryGetProperty("why", out _)));
    }

    // ---------- 7: 층 지우기 ----------
    // 꽉 찬 층 위에 선 벽·집 앞면·솟은 땅도 표까지 같이 내려앉음 → 수명이 끝나면 상자가 하나도 안 남고, 그 전에는 찰 수 있음
    [Fact]
    public void Cleared_layer_takes_builder_blocks_down_with_it()
    {
        var g = Open("roof", 8);
        var p = g.players[1];
        for (int x = 1; x < g.W - 1; x++) for (int y = 1; y < g.D - 1; y++) if (g.GridAt(x, y, 0) == 0) g.grid[g.Idx(x, y, 0)] = Pieces.CELL.SHAPE_BASE;
        for (int i = 1; i <= 8; i++) Place(g.players[i], g.W / 2.0, g.D - 2.5 - 0.01 * i, 0, 9);
        for (int y = 5; y <= 7; y++) for (int z = 1; z <= 2; z++) Assert.True(g.PlaceBBlock(p, 6, y, z, "wall", 900));
        p.@char = "builder";
        Place(p, 9.5, 6.5, 0, 1);
        Ult(g, p);
        Assert.Single(g.facades);
        g.quakes.Add(new Quake { id = 5, cells = new() { new[] { 4, 4, 1 }, new[] { 0, 9, 2 } }, at = g.time + 1000 }); // 둘째 칸은 난간 줄이라 안 내려앉음
        g.grid[g.Idx(4, 4, 1)] = g.grid[g.Idx(0, 9, 2)] = Pieces.CELL.BUILD;
        g.holes.Add(new Hole { x = 3, y = 3, z = 3, v = Pieces.CELL.SHAPE_BASE, at = g.time + 500 });
        int boxes = g.bblocks.Count;
        Call(g, "ClearPlayLayers");
        Assert.Equal((2, 0, boxes), (g.ColumnTop(6, 6), g.bblocks.Values.Min(b => b.z), g.bblocks.Count));
        Assert.Equal((2, 2), (g.holes[0].z, g.quakes[0].cells[1][2]));
        Assert.Empty(Orphans(g));
        g.Tick(TICK);
        Assert.Equal((0, boxes), (g.facades[0].z, g.bblocks.Count));
        Assert.True(g.KickWall(g.bblocks[GameUtil.CellKey(6, 6, 0)], 1, 0, 1)); // 표가 맞아야 통째로 날아감
        Assert.Equal((3, 2), (g.slabs[^1].w, g.slabs[^1].h));
        for (int y = 5; y <= 7; y++) Assert.True(g.PlaceBBlock(p, 6, y, 1, "wall", 901));
        for (int i = 0; i < 26000 / TICK; i++) // 25초 (건축가 블록 수명) 뒤
        {
            foreach (var o in g.Players()) Place(o, g.W / 2.0, g.D - 2.5 - 0.01 * o.id, 0, 9);
            g.Tick(TICK);
        }
        Assert.Equal("playing", g.phase);
        Assert.Equal(0, g.grid.Count(v => v == Pieces.CELL.BUILD));
        Assert.Empty(g.bblocks);
    }

    // ---------- M5: 봇 캐릭터 ----------
    // 방에 봇을 꽉 채우면 (사람이 고른 것까지) 네 캐릭터가 고루: 가장 많은 것과 적은 것의 차이 1 이하
    [Fact]
    public void Bots_fill_the_room_with_all_four_characters()
    {
        var first = new HashSet<string>();
        for (uint seed = 0; seed < 50; seed++)
        {
            var (rooms, me, _) = Host(seed, false);
            var g = me.room!.game;
            if (seed % 2 == 1) // 사람이 고른 것도 셈: 봇을 다 빼고 캐릭터를 바꾼 뒤 다시
            {
                foreach (var b in g.Players().Where(p => p.isBot).ToList()) rooms.MessageText(me, "{\"type\":\"removeBot\"}");
                Assert.Single(g.players);
                rooms.MessageText(me, $"{{\"type\":\"setChar\",\"char\":\"{C.COMIC_CHARS[seed / 2 % 4]}\"}}");
            }
            for (int i = 0; i < 8; i++) rooms.MessageText(me, "{\"type\":\"addBot\"}");
            Assert.Equal((8, 7), (g.players.Count, g.Players().Count(p => p.isBot)));
            var n = C.COMIC_CHARS.Select(c => g.Players().Count(p => p.@char == c)).ToList();
            var bots = C.COMIC_CHARS.Select(c => g.Players().Count(p => p.isBot && p.@char == c)).ToList();
            Assert.True(n.Max() - n.Min() <= 1 && bots.Min() >= 1 && bots.Max() - bots.Min() <= 1, $"시드 {seed}: {string.Join(" ", C.COMIC_CHARS.Zip(n, (c, k) => $"{c} {k}"))}");
            first.Add(g.Players().First(p => p.isBot).@char!);
        }
        Assert.Equal(3, first.Except(new[] { C.CHAR_DEFAULT }).Count()); // 그 안에서는 무작위
    }

    // 난수는 예전처럼 봇 하나에 한 번 (더 쓰면 시드 고정 판이 다 바뀜)
    [Fact]
    public void Bot_character_takes_one_random_number()
    {
        foreach (bool comic in new[] { true, false })
        {
            int calls = 0;
            var g = new Game(null, characters: true, comic: comic) { rng = () => 0.99 / ++calls };
            for (int i = 1; i <= 8; i++)
            {
                Assert.NotNull(g.AddBot());
                Assert.Equal(i, calls);
            }
        }
    }

    // ---------- 마구 누르기 ----------
    // 네 캐릭터·세 맵, 반은 풍선 2단. 봇 위에 F·R·점프·대시·평타를 마구 겹쳐 눌러 격자 위 (17칸 넘게) 까지 떠다님
    [Fact]
    public void Mashing_with_balloons_never_throws()
    {
        string[] acts = { "skill", "skill", "ult", "jump", "jump", "dash", "push" };
        var bad = new System.Collections.Concurrent.ConcurrentBag<string>();
        int above = 0;
        Parallel.For(0, 24, new ParallelOptions { MaxDegreeOfParallelism = 4 }, seed =>
        {
            var r = new Mulberry32((uint)seed * 2654435761u + 77);
            int I(int n) => (int)Math.Floor(r.Next() * n);
            int tick = 0, n = 2 + seed % 7;
            string map = C.COMIC_MAPS[seed % 3];
            try
            {
                var g = new Game(null, characters: true, comic: true) { rng = new Mulberry32((uint)seed + 9).AsFunc(), matchRng = new Mulberry32((uint)seed + 90).AsFunc() };
                g.SetMap(map);
                for (int i = 0; i < n; i++) g.AddBot();
                foreach (var p in g.Players()) for (int i = p.@char == "builder" || I(2) == 0 ? 2 : 0; i > 0; i--) g.GiveCard(p, "balloon", false);
                Assert.True(g.StartRound());
                for (; tick < 1800 && g.InRound(); tick++)
                {
                    foreach (var p in g.Players().ToList())
                    {
                        if (r.Next() < 0.02) (p.ult, p.skillReadyAt) = (g.UltMax(p), 0);
                        if (r.Next() < 0.25) Act(g, p.id, acts[I(acts.Length)]);
                        if (p.alive && p.@char == "builder" && p.z >= g.H + 1) Interlocked.Increment(ref above);
                    }
                    g.Tick(TICK);
                    g.DrainEvents();
                    foreach (var p in g.Players()) if (!double.IsFinite(p.x + p.y + p.z + p.vz + p.kbx + p.kby + p.damage)) throw new Exception($"NaN {p.@char}");
                    if (tick % 30 == 0 && Orphans(g) is { Count: > 0 } o) throw new Exception($"주인 없는 상자 {string.Join(" ", o)}");
                }
            }
            catch (Exception e)
            {
                bad.Add($"시드 {seed} {map} {n}명 틱 {tick}: {e}");
            }
        });
        Assert.True(bad.IsEmpty, $"{bad.Count}판\n" + string.Join("\n", bad.Take(3)));
        Assert.True(above > 100, $"건축가가 격자 위에 거의 안 감 ({above}틱)");
    }
}
