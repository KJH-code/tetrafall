using System.Text.Json;
using Tetrafall.Core;
using Tetrafall.Core.Js;
using static Tetrafall.Tests.CharKit;

namespace Tetrafall.Tests;

// 옥상 (Game.Roof.cs): 난간·구멍·소품·볼링·붕괴
public class RoofTests
{
    // 사람 n 명 판 (블록은 안 떨어짐)
    static Game Roof(int n, bool team = false, bool blocks = false)
    {
        var g = new Game(null, characters: true, comic: true) { rng = new Mulberry32(11).AsFunc() };
        for (int i = 0; i < n; i++) g.AddPlayer(i + 1);
        if (team) g.SetTeamMode(true);
        Assert.True(g.StartRound());
        if (!blocks) g.nextSpawnAt = double.PositiveInfinity;
        g.DrainEvents();
        return g;
    }

    static JsonElement Snap(Game g) => JsonDocument.Parse(g.Snapshot()).RootElement.GetProperty("roof");
    static string Rails(Game g) => Snap(g).GetProperty("rails").GetString()!;

    // 왼쪽 난간 (0, 2) 앞에서 맞아 날아가는 중. speed = 난간에 닿을 때의 속도
    static Player FlyAtRail(Game g, double speed, int id = 1, double y = 2.5)
    {
        var p = g.players[id];
        Place(p, 1.301, y, 0, 0.3);
        (p.grounded, p.kbHit, p.wallBounced, p.railHit) = (false, true, false, false);
        p.kbx = -speed * JsMath.Exp(C.KB_DAMPING_AIR * TICK / 1000);
        p.stunUntil = g.time + 900;
        return p;
    }

    [Theory]
    [InlineData(2, 12, 2)]
    [InlineData(3, 14, 2)]
    [InlineData(4, 16, 2)]
    [InlineData(5, 17, 3)]
    [InlineData(6, 18, 2)]
    [InlineData(7, 19, 3)]
    [InlineData(8, 20, 2)]
    public void Layout_for_every_size(int n, int size, int gap)
    {
        var g = Roof(n);
        Assert.Equal(size, g.W);
        // 난간: 한 바퀴 글자, 변마다 가운데 구멍
        string r = Rails(g);
        Assert.Equal(4 * (size - 1), r.Length);
        for (int side = 0; side < 4; side++)
        {
            string s = r.Substring(side * (size - 1), size - 1);
            int from = (size - gap) / 2;
            Assert.Equal(new string('1', from) + new string('0', gap) + new string('1', size - 1 - from - gap), s);
        }
        int count = 0;
        for (int x = 0; x < size; x++)
            for (int y = 0; y < size; y++)
            {
                int i = g.RailIndex(x, y);
                if (i < 0) continue;
                count++;
                Assert.Equal(r[i] == '0' ? 0 : C.RAIL_H, g.ColumnTop(x, y));
            }
        Assert.Equal(r.Length, count);
        Assert.Equal((0, size - 1, 2 * (size - 1), 3 * (size - 1), r.Length - 1), (g.RailIndex(0, 0), g.RailIndex(size - 1, 0), g.RailIndex(size - 1, size - 1), g.RailIndex(0, size - 1), g.RailIndex(0, 1)));

        // 소품: 종류·높이·격자. 가운데·시작 자리·구멍 앞은 비움
        var props = Snap(g).GetProperty("props").EnumerateArray().Select(q => (k: q.Str("k")!, x: (int)q.Num("x"), y: (int)q.Num("y"), w: (int)q.Num("w"), d: (int)q.Num("d"), h: (int)q.Num("h"))).ToList();
        Assert.Equal(n >= 5 ? "ac ac stair step step tank" : n == 4 ? "ac ac stair step" : "ac ac", string.Join(" ", props.Select(q => q.k).OrderBy(k => k, StringComparer.Ordinal)));
        var cells = new Dictionary<(int, int), int>();
        foreach (var q in props)
        {
            Assert.Equal(q.k is "stair" or "tank" ? (4, 2) : q.k == "ac" ? (2, 1) : (1, 1), (q.w * q.d, q.h));
            for (int x = q.x; x < q.x + q.w; x++) for (int y = q.y; y < q.y + q.d; y++) cells.Add((x, y), q.h); // 겹치면 예외
        }
        Assert.Equal(props.Where(q => q.k == "ac").Select(q => (q.x, q.y)).OrderBy(c => c), props.Where(q => q.k == "ac").Select(q => (size - q.x - q.w, size - q.y - q.d)).OrderBy(c => c)); // 반 바퀴 돌려도 같음
        int mid0 = (size - (size % 2 == 0 ? 4 : 5)) / 2, mid1 = size - 1 - mid0;
        for (int x = 1; x < size - 1; x++)
            for (int y = 1; y < size - 1; y++)
            {
                Assert.Equal(cells.GetValueOrDefault((x, y)), g.ColumnTop(x, y));
                if (!cells.ContainsKey((x, y))) continue;
                Assert.False(x >= mid0 && x <= mid1 && y >= mid0 && y <= mid1, $"가운데 ({x},{y})");
                int from = (size - gap) / 2;
                Assert.False((x >= from && x < from + gap) || (y >= from && y < from + gap), $"구멍 앞 ({x},{y})");
            }
        foreach (var sp in g.spawnPoints) Assert.Equal(0, g.SpawnZ(sp.x, sp.y));
        foreach (var p in g.Players()) Assert.Empty(g.OverlappingSolid(g.Aabb(p)));

        // 한 칸씩 올라서 모든 소품 위까지
        var seen = new HashSet<(int, int)> { (size / 2, size / 2) };
        var q2 = new Queue<(int x, int y)>(seen);
        while (q2.TryDequeue(out var c))
            foreach (var (nx, ny) in new[] { (c.x + 1, c.y), (c.x - 1, c.y), (c.x, c.y + 1), (c.x, c.y - 1) })
                if (nx > 0 && ny > 0 && nx < size - 1 && ny < size - 1 && g.ColumnTop(nx, ny) <= g.ColumnTop(c.x, c.y) + 1 && seen.Add((nx, ny))) q2.Enqueue((nx, ny));
        Assert.Equal((size - 2) * (size - 2), seen.Count);
    }

    // ---------- 난간 ----------
    [Fact]
    public void Slow_hit_is_a_plain_wall()
    {
        var g = Roof(2);
        string before = Rails(g);
        var p = FlyAtRail(g, 2.9);
        g.Tick(TICK);
        Assert.Equal((before, 1.3, 0.0), (Rails(g), Math.Round(p.x, 6), p.kbx));
        Assert.Empty(Events(g));
    }

    [Fact]
    public void Medium_hit_cracks_and_the_next_one_breaks()
    {
        var g = Roof(2);
        var p = FlyAtRail(g, 4.0);
        Run(g, 700); // 튕기며 계속 비벼도 한 번 날 때 한 번만 금
        Assert.Equal(1.3, p.x, 6);
        var ev = Events(g);
        Assert.Single(ev, e => e.IsType("railCrack"));
        Assert.Equal((0.0, 2.0), (ev.Find("railCrack")!.Value.Num("x"), ev.Find("railCrack")!.Value.Num("y")));
        Assert.False(ev.Has("railBreak"));
        Assert.Equal('2', Rails(g)[g.RailIndex(0, 2)]);
        Assert.Equal(1, Rails(g).Count(c => c == '2'));

        p = FlyAtRail(g, 4.0);
        g.Tick(TICK);
        Assert.True(Events(g).Has("railBreak", e => e.Num("x") == 0 && e.Num("y") == 2 && e.Num("who") == 1 && Math.Abs(e.Num("dx") + 1) < 1e-9));
        Assert.Equal((0, '0'), (g.ColumnTop(0, 2), Rails(g)[g.RailIndex(0, 2)]));
        Assert.Equal(-4.0 * C.RAIL_KEEP, p.kbx, 6);
        Assert.True(p.x < 1.3);
    }

    [Fact]
    public void Hard_hit_breaks_at_once_and_keeps_70_percent()
    {
        var g = Roof(2);
        var a = g.players[2];
        var p = FlyAtRail(g, 5.1);
        p.lastHit = new LastHit { by = 2, kind = "charge", name = a.name };
        p.vz = 6; // 날리기 타처럼 떠서
        g.grid[g.Idx(0, 2, 2)] = Pieces.CELL.GHOST_BASE; // 난간 위에 얹힌 유령 블록도 같이 떨어짐
        g.Tick(TICK);
        Assert.True(Events(g).Has("railBreak"));
        Assert.Equal(-5.1 * C.RAIL_KEEP, p.kbx, 6);
        Assert.Equal(0, g.ColumnTop(0, 2));
        for (int i = 0; i < 120 && p.alive; i++) g.Tick(TICK);
        Assert.Equal(("fall", 2), (p.deathCause, g.lastDeath!.by));
    }

    [Fact]
    public void Two_cells_at_once_break_together()
    {
        var g = Roof(2);
        FlyAtRail(g, 5.5, 1, 2.0); // (0,1)·(0,2) 에 걸침
        g.Tick(TICK);
        Assert.Equal(2, Events(g).Count(e => e.IsType("railBreak")));
        Assert.Equal((0, 0), (g.ColumnTop(0, 1), g.ColumnTop(0, 2)));
    }

    [Fact]
    public void Walking_and_dashing_never_break_rails()
    {
        var g = Roof(2);
        string before = Rails(g);
        var p = g.players[1];
        g.GiveCard(p, "fart");
        g.GiveCard(p, "fart"); // 대시 ×1.35 = 8.1
        g.GiveCard(p, "bean");
        Place(p, 3, 1.6, Math.PI);
        for (int i = 0; i < 240; i++)
        {
            if (i % 60 == 0) Place(p, 3, 1.6, Math.PI);
            g.HandleInput(1, new InputMsg { fwd = 1, yaw = Math.PI, jump = i % 40 == 5 });
            Act(g, 1, "dash");
            g.Tick(TICK);
        }
        Assert.Equal(before, Rails(g));
        Assert.False(Events(g).Any(e => e.IsType("railCrack") || e.IsType("railBreak")));
    }

    [Fact]
    public void Practice_puts_rails_back_and_never_crumbles()
    {
        var g = new Game(null, characters: true, comic: true) { rng = () => 0.5 };
        g.AddPlayer(1);
        g.StartPractice();
        string before = Rails(g);
        var p = FlyAtRail(g, 6);
        p.vz = 6;
        g.Tick(TICK);
        Assert.NotEqual(before, Rails(g));
        Run(g, 3000); // 떨어져서 제자리로
        Assert.True(Events(g).Has("practiceReset"));
        Assert.Equal(before, Rails(g));
        Run(g, 40000);
        Assert.Equal(0, g.edge);
        Assert.False(JsonDocument.Parse(g.Snapshot()).RootElement.TryGetProperty("match", out _));
    }

    // ---------- 붕괴 ----------
    // 6×6 · 7×7 까지는 CRUMBLE_EVERY_MS 마다, 그 뒤로는 CRUMBLE_LATE_EVERY_MS 에 한 줄 (6×6 → 4×4, 7×7 → 5×5)
    [Theory]
    [InlineData(2, 25000, 6, 4)]
    [InlineData(4, 22000, 6, 4)]
    [InlineData(5, 22000, 7, 5)]
    [InlineData(8, 20000, 6, 4)]
    public void Crumble_timetable(int n, double start, int left, int last)
    {
        var g = Roof(n);
        foreach (var p in g.Players()) Place(p, g.W / 2.0, g.D / 2.0);
        Run(g, start - C.CRUMBLE_WARN_MS - 2 * TICK);
        Assert.Equal((0, JsonValueKind.Null), (g.edge, Snap(g).GetProperty("warn").ValueKind));
        int max = (g.W - left) / 2;
        g.DrainEvents();
        for (int ring = 0; ring < max; ring++)
        {
            Run(g, 4 * TICK);
            var w = Events(g).Find("crumbleWarn")!.Value;
            Assert.Equal(ring, w.Num("ring"));
            Assert.InRange(w.Num("ms"), C.CRUMBLE_WARN_MS - 2 * TICK, C.CRUMBLE_WARN_MS + 1);
            Assert.InRange(Snap(g).Num("warn"), 0, C.CRUMBLE_WARN_MS);
            Run(g, C.CRUMBLE_WARN_MS);
            Assert.True(Events(g).Has("crumble", e => e.Num("ring") == ring));
            Assert.Equal(ring + 1, g.edge);
            Assert.DoesNotContain(Rails(g), c => c != '0');
            Assert.False(g.SolidAt(ring, g.D / 2, -1));
            Assert.True(g.SolidAt(ring + 1, g.D / 2, -1));
            foreach (var q in g.props) Assert.True(g.InXY(q.x, q.y) && g.InXY(q.x + q.w - 1, q.y + q.d - 1)); // 걸친 소품은 통째로
            Run(g, C.CRUMBLE_EVERY_MS - C.CRUMBLE_WARN_MS - 4 * TICK);
        }
        double next = start + (max - 1) * C.CRUMBLE_EVERY_MS + C.CRUMBLE_LATE_EVERY_MS;
        g.DrainEvents();
        while (g.Elapsed() < next - C.CRUMBLE_WARN_MS - 2 * TICK) g.Tick(TICK);
        Assert.Equal((max, left), (g.edge, g.W - 2 * g.edge));
        Assert.Equal(JsonValueKind.Null, Snap(g).GetProperty("warn").ValueKind);
        Run(g, 4 * TICK);
        Assert.Equal(last < left, Events(g).Has("crumbleWarn", e => e.Num("ring") == max));
        Run(g, C.CRUMBLE_WARN_MS);
        Assert.Equal(last, g.W - 2 * g.edge);
        Run(g, 60000);
        Assert.Equal((last, JsonValueKind.Null), (g.W - 2 * g.edge, Snap(g).GetProperty("warn").ValueKind));
        Assert.Equal("playing", g.phase);
    }

    // 더 무너질 줄이 없으면 다음 줄이 무너질 차례였던 때부터 넉백이 천천히 커짐 (연타 중간 타는 그대로)
    [Theory]
    [InlineData(2)]
    [InlineData(6)]
    public void Knockback_grows_once_nothing_is_left_to_crumble(int n)
    {
        var g = Roof(n);
        double Hit(bool fixed_ = false)
        {
            foreach (var q in g.Players()) Place(q, g.W / 2.0, g.D / 2.0);
            var t = g.players[2];
            (t.damage, t.comboHits, t.iframeUntil) = (0, 0, 0);
            Assert.True(g.ApplyKnockback(t, 1, 0, 4, 2, 100, 5, new Src(1, "charge"), false, new KbOpts(fixed_, false, fixed_)));
            double v = t.kbx;
            Place(t, g.W / 2.0, g.D / 2.0);
            return v;
        }
        double plain = Hit(), mid = Hit(true);
        double from = g.CrumbleAt(g.CrumbleMax());
        Assert.Equal(g.CrumbleAt(g.CrumbleMax() - 1) + C.CRUMBLE_LATE_EVERY_MS, from);
        while (g.Elapsed() < from - TICK) g.Tick(TICK);
        Assert.Equal(plain, Hit(), 9);
        while (g.Elapsed() < from + 20000) g.Tick(TICK);
        Assert.InRange(Hit() / plain, 1 + 20 * C.LATE_KB_PER_SEC - 1e-9, 1 + 20.1 * C.LATE_KB_PER_SEC);
        Assert.Equal(mid, Hit(true), 9);
    }

    [Fact]
    public void Standing_on_the_crumbling_row_falls_and_the_last_hitter_gets_the_kill()
    {
        var g = Roof(3);
        Place(g.players[1], g.W / 2.0, 0.5); // 구멍 자리에 서 있음
        g.players[1].lastHit = new LastHit { by = 2, kind = "push", name = g.players[2].name };
        Place(g.players[2], 6, 6);
        Place(g.players[3], 7, 6);
        Run(g, 24500);
        Assert.True(g.players[1].alive);
        Run(g, 2000);
        Assert.Equal((false, "fall", 2), (g.players[1].alive, g.players[1].deathCause, g.lastDeath!.by));
    }

    // 걸친 소품이 통째로 떨어지면 그 위에 쌓인 블록은 내려앉음
    [Fact]
    public void Blocks_on_a_fallen_prop_settle_down()
    {
        var g = Roof(2);
        var ac = g.props[0]; // (3,3)-(3,4): 넷째 줄이 무너지면 걸침 → 안쪽으로 옮겨 둘째 줄에 걸치게
        foreach (var y in new[] { ac.y, ac.y + 1 }) g.grid[g.Idx(ac.x, y, 0)] = 0;
        (ac.x, ac.y, ac.w, ac.d) = (1, 3, 2, 1);
        g.grid[g.Idx(1, 3, 0)] = g.grid[g.Idx(2, 3, 0)] = Pieces.CELL.TERRAIN;
        g.grid[g.Idx(2, 3, 1)] = 5;
        foreach (var p in g.Players()) Place(p, 5, 5);
        Run(g, 25200);
        Assert.Contains(ac, g.props);
        Assert.Equal(2, g.ColumnTop(2, 3));
        Run(g, 5000);
        Assert.DoesNotContain(ac, g.props);
        Assert.Equal((2, 1, 5), (g.edge, g.ColumnTop(2, 3), (int)g.GridAt(2, 3, 0)));
    }

    // 탱크 R 로 솟은 땅이 걸친 소품 위에 있을 때 그 줄이 무너져도, 가라앉을 때 다 없어짐
    [Theory]
    [InlineData(4)]
    [InlineData(6)]
    [InlineData(8)]
    public void Raised_ground_on_a_fallen_prop_still_sinks_back(int n)
    {
        var g = Roof(n);
        foreach (var p in g.Players()) Place(p, g.W / 2.0, g.D / 2.0);
        (int x, int y)? stay = null; // 무너지는 줄에 걸친 소품의 안쪽 칸 (위 칸만 내려앉는 자리)
        for (int ring = 0; ring < g.CrumbleMax() && stay == null; ring++)
        {
            var q = g.props.FirstOrDefault(q => q.w * q.d > 1 && Enumerable.Range(q.x, q.w).Any(x => x == ring || x == g.W - 1 - ring) != Enumerable.Range(q.x, q.w).All(x => x == ring || x == g.W - 1 - ring) && q.y > ring && q.y + q.d <= g.D - 1 - ring);
            double at = C.CRUMBLE_START_BY_COUNT[n >= 6 ? "6" : n >= 4 ? "4" : "2"] + ring * C.CRUMBLE_EVERY_MS;
            if (q == null)
            {
                Run(g, at + 100 - g.Elapsed());
                continue;
            }
            stay = (q.x <= ring ? q.x + 1 : q.x, q.y);
            Run(g, at - 500 - g.Elapsed());
            var tank = g.players[1];
            Place(tank, stay.Value.x + 0.5 + (q.x <= ring ? 1 : -1) * (C.TANK_SLAM_RANGE + C.TANK_RING_WIDTH / 2), q.y + 0.5);
            g.TankRing(tank);
            Assert.Equal(Pieces.CELL.BUILD, g.GridAt(stay.Value.x, stay.Value.y, q.h));
            Run(g, 700);
            Assert.DoesNotContain(q, g.props);
            Assert.Equal(Pieces.CELL.BUILD, g.GridAt(stay.Value.x, stay.Value.y, 0)); // 같이 내려앉음
        }
        Assert.NotNull(stay);
        Run(g, C.TANK_RING_MS);
        Assert.Empty(g.quakes);
        Assert.Equal(0, g.grid.Count(c => c == Pieces.CELL.BUILD));
    }

    [Theory]
    [InlineData(2)]
    [InlineData(6)]
    public void Auto_blocks_never_start_on_rails_or_crumbled_rows(int n)
    {
        var g = Roof(n, blocks: true);
        int born = 0;
        for (int i = 0; i < 2400; i++)
        {
            foreach (var p in g.Players()) // 아무도 안 죽게
            {
                Place(p, g.W / 2.0, g.D / 2.0, 0, 14);
                p.shieldUntil = double.PositiveInfinity;
            }
            var before = g.pieces.Select(pc => pc.id).ToHashSet();
            int edge = g.edge;
            g.Tick(TICK);
            foreach (var pc in g.pieces.Where(pc => !before.Contains(pc.id)))
            {
                born++;
                int m = Math.Max(1, edge);
                Assert.All(g.PieceWorldCells(pc), c => Assert.True(c[0] >= m && c[1] >= m && c[0] < g.W - m && c[1] < g.D - m));
            }
        }
        Assert.True(born > 10 && g.edge == g.CrumbleMax());
        for (int x = 0; x < g.W; x++) for (int y = 0; y < g.D; y++) if (!g.InXY(x, y)) for (int z = 0; z < g.H; z++) Assert.Equal(0, g.grid[g.Idx(x, y, z)]);
    }

    // 무너지기 시작한 뒤 기둥이 높아지면 맨 아래 층이 지워짐 (구덩이에 갇혀 안 끝나는 판 막기). 그 전에는 그대로
    [Fact]
    public void Tall_columns_sink_once_the_roof_is_crumbling()
    {
        var g = Roof(2);
        foreach (var p in g.Players()) Place(p, 5, 5);
        for (int z = 0; z < 9; z++) g.grid[g.Idx(3, 6, z)] = 4;
        g.GridChanged();
        g.Tick(TICK);
        Assert.Equal(9, g.ColumnTop(3, 6));
        Run(g, 25100);
        Assert.Equal((1, C.ROOF_SINK_H - 1), (g.edge, g.ColumnTop(3, 6)));
    }

    // 다 무너지고도 오래 가면 (넉백이 커지는 때부터) 남은 기둥을 한 층씩 천천히 더 낮춤 — 벽 사이에 갇혀 서로 못 때리지 않게
    [Fact]
    public void Leftover_columns_keep_sinking_when_the_round_drags_on()
    {
        var g = Roof(2);
        for (int z = 0; z < 5; z++) g.grid[g.Idx(4, 7, z)] = 4;
        g.GridChanged();
        double from = g.CrumbleAt(g.CrumbleMax());
        while (g.Elapsed() < from - TICK)
        {
            foreach (var p in g.Players()) Place(p, 5, 5);
            g.Tick(TICK);
        }
        Assert.Equal((4, 5), (g.W - 2 * g.edge, g.ColumnTop(4, 7)));
        Run(g, 3 * TICK);
        Assert.Equal(4, g.ColumnTop(4, 7));
        Run(g, C.ROOF_SINK_LATE_MS);
        Assert.Equal(3, g.ColumnTop(4, 7));
        Run(g, 10000);
        Assert.Equal(C.ROOF_SINK_LATE_H - 1, g.ColumnTop(4, 7));
    }

    // 층 지우기: 소품 칸도 한 층으로 세어 내려앉고, 스냅샷 표가 격자를 따라감. 난간은 그대로
    [Fact]
    public void Props_follow_layer_clears()
    {
        var g = Roof(4);
        for (int x = 1; x < g.W - 1; x++) for (int y = 1; y < g.D - 1; y++) if (g.ColumnTop(x, y) == 0) g.grid[g.Idx(x, y, 0)] = 3;
        foreach (var p in g.Players()) p.z = 1;
        g.ClearLayers();
        g.Tick(TICK);
        Assert.Equal("[{\"k\":\"stair\",\"x\":11,\"y\":4,\"w\":2,\"d\":2,\"h\":1}]", Snap(g).GetProperty("props").GetRawText());
        Assert.Equal((1, 0, C.RAIL_H), (g.ColumnTop(11, 4), g.ColumnTop(4, 5), g.ColumnTop(0, 0)));
    }

    // ---------- 볼링 ----------
    // 1 이 때린 2 가 +x 로 날아가고 3 이 그 길에 서 있음
    static Game Lane(double speed, bool team = false, int n = 4)
    {
        var g = Roof(n, team);
        foreach (var p in g.Players()) Place(p, 11, 7 + p.id * 0.9);
        var (a, f, v) = (g.players[1], g.players[2], g.players[3]);
        Place(a, 4, 6.5);
        Place(f, 5, 6.5, 0, 0.2);
        Place(v, 6.4, 6.5);
        (f.grounded, f.kbHit, f.kbx, f.stunUntil, f.hitAt) = (false, true, speed, g.time + 900, g.time);
        f.vz = 3;
        f.lastHit = new LastHit { by = 1, kind = "push", name = a.name };
        return g;
    }

    [Fact]
    public void Flying_player_knocks_others_down_and_the_first_hitter_gets_the_kill()
    {
        var g = Lane(8);
        var (f, v) = (g.players[2], g.players[3]);
        JsonElement? bowl = null;
        for (int i = 0; i < 20 && bowl == null; i++)
        {
            double sp = f.kbx;
            g.Tick(TICK);
            bowl = Events(g).Find("bowl");
            if (bowl == null) continue;
            Assert.Equal(f.kbx * C.BOWL_K, v.kbx, 9);
            Assert.True(v.kbx < sp && v.vz == C.BOWL_UP && v.damage == C.BOWL_DMG && v.lastHit!.by == 1 && v.lastHit.kind == "bowl");
        }
        Assert.Equal((2.0, 3.0, 1.0), (bowl!.Value.Num("who"), bowl.Value.Num("target"), bowl.Value.Num("by")));
        Run(g, 300);
        Assert.False(Events(g).Has("bowl")); // 한 번 날 때 한 사람 한 번
        (v.x, v.z) = (-3, -5);
        g.Tick(TICK);
        Assert.Equal((false, 1), (v.alive, g.lastDeath!.by)); // 로그 이름 (볼링) 도 있어야 안 죽음
    }

    [Fact]
    public void Slow_flight_does_not_bowl()
    {
        var g = Lane(4.6); // 3 에 닿을 때는 4.5 아래
        g.players[3].x = 6.6;
        Run(g, 900);
        Assert.False(Events(g).Has("bowl"));
    }

    // 처음 때린 사람은 0.3초 뒤부터
    [Fact]
    public void Hitter_is_skipped_for_a_moment()
    {
        foreach (var (ago, want) in new[] { (0.0, false), (C.BOWL_SKIP_BY_MS, true) })
        {
            var g = Lane(8);
            g.players[2].hitAt = g.time - ago;
            Place(g.players[1], 5.2, 6.5);
            Place(g.players[3], 11, 11);
            g.Tick(TICK);
            Assert.Equal(want, Events(g).Has("bowl", e => e.Num("target") == 1));
            Assert.True(!want || g.players[1].lastHit == null); // 자기가 때린 사람에게 부딪힌 건 킬 없음
        }
    }

    [Fact]
    public void Teammates_of_the_hitter_are_not_bowled()
    {
        var g = Lane(8, team: true); // 팀: 1·3 빨강, 2·4 파랑
        Assert.Equal(g.players[1].team, g.players[3].team);
        Run(g, 500);
        Assert.False(Events(g).Has("bowl"));
        Assert.Equal(0, g.players[3].damage);
    }

    // 빽빽이 서 있어도 끝없이 이어지지 않음
    [Fact]
    public void Bowling_chain_ends()
    {
        var g = Roof(8);
        foreach (var p in g.Players()) Place(p, 6 + (p.id % 3) * 0.5, 9 + (p.id / 3) * 0.5);
        var f = g.players[1];
        (f.kbHit, f.kbx, f.kby, f.stunUntil, f.grounded, f.lastHit) = (true, 14, 3, g.time + 1400, false, new LastHit { by = 8, kind = "charge", name = "x" });
        int n = 0;
        for (int i = 0; i < 150; i++)
        {
            g.Tick(TICK);
            n += Events(g).Count(e => e.IsType("bowl"));
        }
        Assert.InRange(n, 3, 8 * 7);
        for (int i = 0; i < 60; i++) g.Tick(TICK);
        Assert.False(Events(g).Has("bowl"));
    }
}
