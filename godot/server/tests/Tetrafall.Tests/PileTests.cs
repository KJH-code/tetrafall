using System.Text.Json;
using Tetrafall.Core;
using Tetrafall.Core.Js;
using static Tetrafall.Tests.CharKit;
using static Tetrafall.Tests.SubwayTests;

namespace Tetrafall.Tests;

// 쌓인 블록 상한 (Game.Pile.cs, 만화 판): 남은 바닥의 PILE_MAX 를 넘으면 오래된 조각부터 금이 가고 (pieceCrack) PILE_CRACK_MS 뒤 부서짐 (pieceBreak). 약속 docs/remake/interfaces-2.md 넓은 판
public class PileTests
{
    // 2×2 조각 하나를 격자에 (번호가 작을수록 오래된 것)
    static void Put(Game g, int id, int x, int y, int z = 0)
    {
        foreach (var (dx, dy) in new[] { (0, 0), (1, 0), (0, 1), (1, 1) })
        {
            g.grid[g.Idx(x + dx, y + dy, z)] = Pieces.CELL.SHAPE_BASE;
            g.gridPiece[g.Idx(x + dx, y + dy, z)] = id;
        }
    }

    static int Floor(Game g) => (g.W - 2 * g.PlayMargin()) * (g.D - 2 * g.PlayMargin());

    // 상한에 꼭 맞게 채우고 (한 칸 더 덮이면 넘침) 사람은 다 빈 쪽 구석에. 조각 번호 101 부터, 놓은 차례가 오래된 순
    static int Fill(Game g)
    {
        int id = 100, most = (int)(Floor(g) * C.PILE_MAX) / 4, z = g.Rule.id == "subway" ? 1 : 0;
        for (int y = 1; y + 1 < g.D - 1 && id - 100 < most; y += 2)
            for (int x = 1; x + 1 < g.W - 1 && id - 100 < most; x += 2)
                if (g.ColumnTop(x, y) == z && g.ColumnTop(x + 1, y) == z && g.ColumnTop(x, y + 1) == z && g.ColumnTop(x + 1, y + 1) == z) Put(g, ++id, x, y, z);
        Assert.Equal(most, id - 100);
        foreach (var p in g.Players()) Place(p, 10.7 + p.id * 0.8, g.D - 2.5, 0, z);
        g.GridChanged();
        return id;
    }

    static int[][] Cells(JsonElement e) => e.GetProperty("cells").EnumerateArray().Select(c => c.EnumerateArray().Select(v => v.GetInt32()).ToArray()).ToArray();
    static string Key(IEnumerable<int[]> cells) => string.Join(" ", cells.Select(c => string.Join(",", c)).OrderBy(c => c, StringComparer.Ordinal));
    static List<(double at, JsonElement e)> Pile(IEnumerable<(double at, JsonElement e)> ev) => ev.Where(e => e.e.Str("type") is "pieceCrack" or "pieceBreak").ToList();
    static int Left(Game g, int id) => Enumerable.Range(0, g.grid.Length).Count(i => g.grid[i] >= Pieces.CELL.THROWN && g.gridPiece[i] == id);

    [Fact]
    public void Oldest_piece_cracks_then_breaks_when_over_the_cap()
    {
        var g = Open("roof", 4);
        int last = Fill(g);
        Assert.Empty(Pile(Until(g, 1000))); // 꼭 상한이면 그대로
        string first = Key(new[] { new[] { 1, 1, 0 }, new[] { 2, 1, 0 }, new[] { 1, 2, 0 }, new[] { 2, 2, 0 } });
        Put(g, ++last, 8, 8);
        Put(g, ++last, 10, 10);
        g.GridChanged();
        double t0 = At(g);
        var ev = Pile(Until(g, 1000 + C.PILE_GAP_MS + C.PILE_CRACK_MS + 200));
        Assert.Equal(new[] { "pieceCrack 101", "pieceCrack 102", "pieceBreak 101", "pieceBreak 102" }, ev.Select(e => $"{e.e.Str("type")} {e.e.Num("id")}"));
        Assert.Equal((first, C.PILE_CRACK_MS), (Key(Cells(ev[0].e)), ev[0].e.Num("ms")));
        Assert.Equal(first, Key(Cells(ev[2].e)));
        Assert.InRange(ev[0].at - t0, 0, 2 * TICK);
        Assert.InRange(ev[1].at - ev[0].at, C.PILE_GAP_MS - 1e-6, C.PILE_GAP_MS + 2 * TICK); // 한 조각씩
        Assert.InRange(ev[2].at - ev[0].at, C.PILE_CRACK_MS - 1e-6, C.PILE_CRACK_MS + 2 * TICK);
        Assert.Equal((0, 0, 4), (g.ColumnTop(1, 1), Left(g, 102), Left(g, 103)));
        Assert.Empty(Pile(Until(g, At(g) + 3000))); // 다시 상한 안
    }

    // 지형·소품·건축가 벽은 셈에 안 들어감
    [Fact]
    public void Walls_and_terrain_do_not_count()
    {
        var g = Open("roof", 4);
        Fill(g);
        for (int y = 9; y < 14; y++) for (int z = 0; z < 2; z++) Assert.True(g.PlaceBBlock(g.players[1], 9, y, z, "wall", 700 + y));
        g.grid[g.Idx(12, 12, 0)] = Pieces.CELL.TERRAIN;
        g.GridChanged();
        Assert.Empty(Pile(Until(g, 2000)));
    }

    // 위에 뭐가 얹힌 조각은 건너뜀 (블록·건축가 벽). 금 간 사이에 얹히면 금만 지우고 다른 조각으로
    [Fact]
    public void Topped_pieces_are_left_alone()
    {
        var g = Open("roof", 4);
        int last = Fill(g);
        Put(g, ++last, 1, 1, 1); // 101 위
        Assert.True(g.PlaceBBlock(g.players[1], 3, 1, 1, "wall", 900)); // 102 위
        Put(g, ++last, 8, 8);
        g.GridChanged();
        var e = Assert.Single(Pile(Until(g, 300))).e;
        Assert.Equal(("pieceCrack", 103.0), (e.Str("type"), e.Num("id")));
        Put(g, ++last, 5, 1, 1); // 금 간 103 위에 내려앉음
        g.GridChanged();
        var ev = Pile(Until(g, 900));
        Assert.Equal(new[] { "pieceBreak 103", "pieceCrack 104" }, ev.Select(e => $"{e.e.Str("type")} {e.e.Num("id")}"));
        Assert.Empty(Cells(ev[0].e));
        Assert.Equal(4, Left(g, 103));
        Until(g, 3000);
        Assert.Equal((4, 4, 4, 0), (Left(g, 101), Left(g, 102), Left(g, 103), Left(g, 104)));
    }

    // 금 간 사이에 갈고리가 반을 뽑아 가면 남은 칸만 부서지고, 다 뽑으면 바로 빈 pieceBreak
    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public void Pulled_piece_breaks_only_what_is_left(bool all)
    {
        var g = Open("roof", 4);
        int last = Fill(g);
        if (!all) // 101 을 두 층으로: 위층 (낮은 층부터 봄) 만 뽑힘
        {
            Put(g, 101, 1, 1, 1);
        }
        Put(g, ++last, 8, 8);
        g.GridChanged();
        Assert.Equal(101, Assert.Single(Pile(Until(g, 200))).e.Num("id"));
        var hook = g.players[1];
        hook.@char = "hook";
        Place(hook, 2.5, 3.6, -Math.PI / 2, all ? 0 : 1);
        g.grid[g.Idx(2, 3, 0)] = g.grid[g.Idx(1, 3, 0)] = 0; // 103·104 자리에 서게
        hook.ult = g.UltMax(hook);
        Act(g, 1, "ult");
        Assert.Equal("block", Events(g).Find("hookSwing")!.Value.Str("k"));
        Assert.Equal(all ? 0 : 4, Left(g, 101));
        var ev = Pile(Until(g, 1600)).Where(e => e.e.Num("id") == 101).ToList();
        var e = Assert.Single(ev);
        Assert.Equal("pieceBreak", e.e.Str("type"));
        Assert.Equal(all ? 0 : 4, Cells(e.e).Length);
        if (all) Assert.InRange(e.at, 200, 200 + 3 * TICK);
        Assert.Equal(0, Left(g, 101));
    }

    // 금 간 줄이 무너짐 · 전철이 지나감: 남은 칸만 (없으면 빈 목록), 예외 없이
    [Fact]
    public void Crumble_and_train_take_cracked_pieces()
    {
        var g = Open("roof", 4);
        int last = Fill(g);
        g.edge = 1;
        Put(g, ++last, 8, 8);
        Put(g, ++last, 10, 8);
        Put(g, ++last, 12, 8);
        g.GridChanged();
        Assert.Equal(101, Pile(Until(g, 200))[0].e.Num("id")); // (1,1)-(2,2)
        typeof(Game).GetMethod("Crumble", System.Reflection.BindingFlags.NonPublic | System.Reflection.BindingFlags.Instance)!.Invoke(g, null);
        var e = Pile(Until(g, 1600)).First(e => e.e.Num("id") == 101 && e.e.Str("type") == "pieceBreak").e;
        Assert.Equal("2,2,0", Key(Cells(e)));

        g = Open("subway", 4);
        Fill(g);
        foreach (var i in Enumerable.Range(0, g.grid.Length)) if (g.gridPiece[i] == 101) (g.grid[i], g.gridPiece[i]) = (0, 0);
        Put(g, 1, 6, 8); // 선로 위, 가장 오래된 것
        Put(g, 999, 10, 8, 1);
        g.nextSpawnAt = double.PositiveInfinity;
        var ev = Until(g, C.SUB_FIRST_MS - 400);
        Assert.Equal(new[] { "pieceCrack 1", "pieceBreak 1" }, Pile(ev).Select(e => $"{e.e.Str("type")} {e.e.Num("id")}"));
        Put(g, 2, 6, 8);
        Put(g, 1000, 12, 8, 1);
        g.GridChanged();
        ev = Pile(Until(g, C.SUB_FIRST_MS + 1500)).Where(e => e.e.Num("id") == 2).ToList(); // 금 간 사이에 전철이 지나감
        Assert.Equal(new[] { "pieceCrack", "pieceBreak" }, ev.Select(e => e.e.Str("type")));
        Assert.Empty(Cells(ev[1].e));
    }

    // 시멘트에 잠긴 블록은 안 보이니 안 셈
    [Fact]
    public void Blocks_under_the_cement_do_not_count()
    {
        var g = Open("site", 4);
        Fill(g);
        Put(g, 1, 1, 12); // 넘침
        g.GridChanged();
        Assert.Equal(1, Pile(Until(g, 200))[0].e.Num("id"));
        g = Open("site", 4);
        foreach (var p in g.Players()) p.shieldUntil = double.PositiveInfinity;
        Until(g, C.SITE_FIRST_MS + C.SITE_EVERY_MS + 2000); // 표면 1.6
        foreach (var p in g.Players()) Place(p, g.W / 2.0, g.D / 2.0, 0, 3);
        for (int x = 1, id = 1; x + 1 < g.W - 1; x += 2) for (int y = 1; y + 1 < g.D - 1; y += 2) if (g.ColumnTop(x, y) == 0) Put(g, id++, x, y);
        g.GridChanged();
        Assert.Empty(Pile(Until(g, At(g) + 1500)));
    }

    // 위에 선 사람은 그냥 떨어짐: 피해·경직 없음
    [Fact]
    public void Person_on_top_just_drops()
    {
        var g = Open("roof", 4);
        int last = Fill(g);
        Put(g, ++last, 8, 8);
        var p = g.players[1];
        Place(p, 2, 2, 0, 1);
        g.GridChanged();
        Until(g, 100);
        Assert.Equal((1.0, true), (p.z, p.grounded));
        Until(g, C.PILE_CRACK_MS + 800);
        Assert.Equal((0.0, 0.0, true, true), (p.z, p.damage, p.alive, p.grounded));
        Assert.True(p.stunUntil <= g.time);
    }

    // 봇 판: 덮인 비율이 상한 언저리에 머물고, 뽑을 블록은 늘 남고, 부서져도 남은 조각은 그 자리 그대로 (공중에 뜨거나 갈라지지 않음)
    [Fact]
    public void Bot_rounds_stay_near_the_cap()
    {
        for (uint seed = 1; seed <= 6; seed++)
        {
            var g = Open("roof", seed % 2 == 0 ? 8 : 4, bots: true, seed: seed);
            double most = 0;
            int broke = 0, late = 0, bare = 0;
            while (g.InRound() && At(g) < 60000)
            {
                var before = g.gridPiece.ToArray();
                g.Tick(TICK);
                var ev = Events(g);
                foreach (var e in ev.Where(e => e.IsType("pieceBreak")))
                {
                    var cells = Cells(e);
                    if (cells.Length == 0) continue;
                    broke++;
                    if (ev.Any(e => e.Str("type") is "crumble" or "land" or "hookSwing" or "slab" or "clear" or "railBreak")) continue;
                    foreach (var c in cells) Assert.Equal((0, (int)e.Num("id")), (g.GridAt(c[0], c[1], c[2]), before[g.Idx(c[0], c[1], c[2])]));
                    foreach (var c in cells) Assert.True(c[2] + 1 >= g.H || g.GridAt(c[0], c[1], c[2] + 1) == 0 || cells.Any(q => q[2] == c[2] + 1), $"시드 {seed}: 위에 뜬 칸 ({c[0]},{c[1]},{c[2] + 1})");
                }
                int m = g.PlayMargin(), covered = 0;
                for (int x = m; x < g.W - m; x++) for (int y = m; y < g.D - m; y++) if (Enumerable.Range(0, (int)C.GRID_H).Any(z => g.GridAt(x, y, z) >= Pieces.CELL.THROWN)) covered++;
                if (At(g) > 10000) late++;
                if (At(g) > 10000 && covered == 0) bare++; // 좁아질 때 바깥 줄과 함께 떨어져 잠깐 없을 수는 있음
                if (g.edge < 3) most = Math.Max(most, (double)covered / Floor(g));
            }
            Assert.True(most <= C.PILE_MAX + 0.12, $"시드 {seed}: {most:P0}");
            Assert.True(bare < late * 0.05, $"시드 {seed}: 뽑을 블록이 없는 틱 {bare}/{late}");
            Assert.True(broke >= 2, $"시드 {seed}: {broke}");
        }
    }

    // ---------- 겹치거나 끼이던 자리 ----------
    // 집 앞면 사이로 내려오던 블록: 기둥이 한 층 내려앉아도 칸이 안 겹침
    [Fact]
    public void Falling_piece_sinks_with_the_columns_around_it()
    {
        var g = Open("roof", 4);
        foreach (var p in g.Players()) Place(p, 13.5, 11.5 + 0.8 * p.id - 0.8, 0, 0);
        g.edge = 1;
        var piece = g.AddPiece(g.MakePiece("O", 0, 8, 8, 4), pc => (pc.phase, pc.stepMs, pc.nextStepAt) = ("falling", 60000, g.time + 60000));
        for (int z = 0; z < 7; z++) if (z != 4) Assert.True(g.PlaceBBlock(g.players[1], 8, 8, z, "fac", 900)); // 블록 칸만 비고 위아래로 벽
        g.GridChanged();
        g.Tick(TICK); // 기둥이 ROOF_SINK_H 를 넘어 맨 아래 층부터 내려앉음
        Assert.True(g.ColumnTop(8, 8) < C.ROOF_SINK_H);
        Assert.All(g.PieceWorldCells(piece), c => Assert.Equal(0, g.GridAt(c[0], c[1], c[2])));
        Assert.True(piece.pz < 4);
    }

    // 닌자 F 는 발을 0.05 봐주고 지나가므로, 멈춘 자리가 칸 속이면 그 위로 올라섬 (예전엔 몇 틱 끼임)
    [Fact]
    public void Blink_does_not_end_inside_a_block()
    {
        var g = Open("roof", 2);
        var p = g.players[1];
        p.@char = "ninja";
        for (int x = 5; x < 9; x++) g.grid[g.Idx(x, 8, 0)] = Pieces.CELL.TERRAIN;
        g.GridChanged();
        Place(g.players[2], 2, 2);
        Place(p, 3.5, 8.5, 0, 0.98);
        p.grounded = false;
        Assert.True(g.NinjaBlink(p));
        Assert.True(p.x > 5);
        Assert.Empty(g.OverlappingSolid(g.Aabb(p)));
    }

    // ---------- 마구 누르기 ----------
    // 세 맵에 블록을 몇 배로 쏟으며 F·R·점프·대시·평타를 마구: 예외 0, 주인 없는 칸 0 (건축가 상자·번호 없는 블록), 금 간 조각은 꼭 한 번 끝나고 그 사이 번호·칸이 맞음
    [Fact]
    public void Mashing_under_a_rain_of_blocks_keeps_the_books()
    {
        string[] acts = { "skill", "skill", "ult", "ult", "jump", "dash", "push" };
        var bad = new System.Collections.Concurrent.ConcurrentBag<string>();
        int cracks = 0, empty = 0, partial = 0;
        Parallel.For(0, 24, new ParallelOptions { MaxDegreeOfParallelism = 4 }, seed =>
        {
            var r = new Mulberry32((uint)seed * 2654435761u + 5);
            int I(int n) => (int)Math.Floor(r.Next() * n);
            int tick = 0, n = 2 + seed / 3 % 7;
            string map = C.COMIC_MAPS[seed % 3];
            try
            {
                var g = new Game(null, characters: true, comic: true) { rng = new Mulberry32((uint)seed + 9).AsFunc(), matchRng = new Mulberry32((uint)seed + 90).AsFunc() };
                g.SetMap(map);
                for (int i = 0; i < n; i++) g.AddBot();
                foreach (var p in g.Players()) g.SetChar(p.id, I(2) == 0 ? "hook" : C.COMIC_CHARS[I(C.COMIC_CHARS.Length)]);
                Assert.True(g.StartRound());
                var open = new Dictionary<int, string>();
                for (; tick < 2400 && g.InRound(); tick++)
                {
                    if (r.Next() < 0.08) g.SpawnAuto();
                    foreach (var pc in g.pieces) if (r.Next() < 0.1) pc.stepMs = 60;
                    foreach (var p in g.Players().ToList())
                    {
                        p.damage = Math.Min(p.damage, 40); // 오래 버티게
                        if (r.Next() < 0.03) (p.ult, p.skillReadyAt) = (g.UltMax(p), 0);
                        if (r.Next() < 0.25) Act(g, p.id, acts[I(acts.Length)]);
                    }
                    g.Tick(TICK);
                    foreach (var e in Events(g))
                    {
                        int id = (int)(e.TryGetProperty("id", out var v) && v.ValueKind == JsonValueKind.Number ? v.GetDouble() : 0);
                        if (e.IsType("pieceCrack"))
                        {
                            Interlocked.Increment(ref cracks);
                            Assert.True(open.TryAdd(id, Key(Cells(e))) && Cells(e).Length > 0 && e.Num("ms") == C.PILE_CRACK_MS, $"금 {id}");
                        }
                        else if (e.IsType("pieceBreak"))
                        {
                            Assert.True(open.Remove(id, out var was), $"금 없이 부서짐 {id}");
                            var cells = Cells(e);
                            Assert.All(cells, c => Assert.Contains(string.Join(",", c), was!.Split(' ')));
                            if (cells.Length == 0) Interlocked.Increment(ref empty);
                            else if (Key(cells) != was) Interlocked.Increment(ref partial);
                        }
                    }
                    foreach (var p in g.Players()) if (!double.IsFinite(p.x + p.y + p.z + p.vz + p.kbx + p.kby + p.damage)) throw new Exception($"NaN {p.@char}");
                    if (tick % 15 != 0) continue;
                    for (int x = 0; x < g.W; x++)
                        for (int y = 0; y < g.D; y++)
                            for (int z = 0; z < g.H; z++)
                            {
                                int v = g.GridAt(x, y, z), i = g.Idx(x, y, z);
                                if (v == Pieces.CELL.BUILD && !g.bblocks.ContainsKey(GameUtil.CellKey(x, y, z)) && !g.quakes.Any(q => q.cells.Any(c => c[0] == x && c[1] == y && c[2] == z))) throw new Exception($"주인 없는 상자 ({x},{y},{z})");
                                if (v >= Pieces.CELL.THROWN && g.gridPiece[i] == 0) throw new Exception($"번호 없는 블록 ({x},{y},{z})");
                            }
                }
                if (g.InRound()) Assert.True(open.Count <= Math.Ceiling(C.PILE_CRACK_MS / C.PILE_GAP_MS) + 1, $"안 끝난 금 {open.Count}");
            }
            catch (Exception e)
            {
                bad.Add($"시드 {seed} {map} {n}명 틱 {tick}: {e}");
            }
        });
        Assert.True(bad.IsEmpty, $"{bad.Count}판\n" + string.Join("\n", bad.Take(3)));
        Assert.True(cracks > 100 && empty > 10 && partial > 0, $"금 {cracks} · 지워진 금 {empty} · 일부만 {partial}");
    }
}
