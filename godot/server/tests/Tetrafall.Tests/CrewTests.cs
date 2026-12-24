using System.Text.Json;
using Tetrafall.Core;
using Tetrafall.Core.Js;
using static Tetrafall.Tests.CharKit;

namespace Tetrafall.Tests;

// 만화 판 건축가·갈고리의 새 기술 (Game.Slab.cs·Game.CharBuilder.cs·Game.CharHook.cs, 수치 ConfigCrew.cs)
public class CrewTests
{
    // 난간·소품 없는 19칸 평지. 1번부터 chars 순서, 멀리 떨어뜨려 둠
    static (Game g, Player[] p) Flat(params string[] chars)
    {
        var g = new Game(null, characters: true, comic: true) { rng = () => 0.5 };
        for (int i = 0; i < chars.Length; i++) g.AddPlayer(i + 1);
        Assert.True(g.StartRound());
        g.nextSpawnAt = double.PositiveInfinity;
        g.SetFieldSize(19);
        g.rails = new byte[2 * (g.W - 1) + 2 * (g.D - 1)];
        g.props.Clear();
        var p = g.Players().ToArray();
        for (int i = 0; i < p.Length; i++)
        {
            p[i].@char = chars[i];
            Place(p[i], 2.5 + 2 * i, 17.5);
            p[i].iframeUntil = p[i].shieldUntil = 0;
            p[i].loaded = false;
        }
        g.DrainEvents();
        return (g, p);
    }

    static void Rail(Game g, int x, int y)
    {
        g.rails[g.RailIndex(x, y)] = Game.RAIL_OK;
        for (int z = 0; z < C.RAIL_H; z++) g.grid[g.Idx(x, y, z)] = Pieces.CELL.TERRAIN;
    }

    static void Column(Game g, int x, int y, int h, byte v = Pieces.CELL.TERRAIN)
    {
        for (int z = 0; z < h; z++) g.grid[g.Idx(x, y, z)] = v;
    }

    static JsonElement Snap(Game g) => JsonDocument.Parse(g.Snapshot(true)).RootElement;
    static JsonElement Me(Game g, int id) => Snap(g).GetProperty("players").EnumerateArray().First(q => q.GetProperty("id").GetInt32() == id);

    // 예측에 실리는 값 (방에서는 번호 붙은 입력을 보낸 사람만 받음)
    static JsonElement Pr(Game g, Player p)
    {
        var o = new JsonOut().Obj();
        g.WritePr(o, p);
        return JsonDocument.Parse(o.EndObj().ToString()).RootElement.GetProperty("pr");
    }

    // 넉백 speed 에 맞기 전 피해 % 와 닌자 배율까지 곱한 값
    static double Kb(double speed, double damage) => speed * (C.DAMAGE_KB_BASE + damage * C.COMIC_KB_PER_PERCENT) * C.NINJA_KB_TAKEN * C.COMIC_KB_TAKEN_BY_COUNT["3"]["ninja"];

    static List<JsonElement> RunUntil(Game g, Func<bool> done, double maxMs = 6000)
    {
        double end = g.time + maxMs;
        while (!done() && g.time < end) g.Tick(TICK);
        Assert.True(done(), "제때 안 됨");
        return Events(g);
    }

    // 닌자 공중 연타의 마무리 타 (아무도 안 맞아도 됨)
    static void NinjaFinish(Game g, Player a)
    {
        (a.grounded, a.z, a.vz, a.airN, a.chainUntil) = (false, 0.2, 3, 1, g.time + 500);
        Act(g, a.id, "push");
        Assert.True(a.atk!.def.finish);
        while (a.atk != null) g.Tick(TICK);
    }

    static void Ult(Game g, Player p)
    {
        p.ult = g.UltMax(p);
        Act(g, p.id, "ult");
    }

    // 5.5 에 선 건축가가 6 줄에 벽을 세움
    static (Game g, Player[] p) Walled(params string[] others)
    {
        var (g, p) = Flat(new[] { "builder" }.Concat(others).ToArray());
        Place(p[0], 5.5, 9.5);
        Act(g, 1, "skill");
        RunUntil(g, () => g.bblocks.Count > 0);
        return (g, p);
    }

    // ---------- 벌떡 벽 ----------
    [Fact]
    public void Wall_rises_two_high_after_the_warning_and_pops_who_stands_there()
    {
        var (g, p) = Flat("builder", "ninja");
        Place(p[0], 5.5, 9.5);
        Place(p[1], 6.5, 9.5);
        double t0 = g.time;
        Act(g, 1, "skill");
        var ev = RunUntil(g, () => g.bblocks.Count > 0);
        Assert.Equal(C.CREW_WALL_WARN_MS, ev.Find("wallWarn")!.Value.Num("ms"));
        Assert.InRange(g.time - t0, 350, 350 + TICK);
        Assert.Equal(new[] { (6, 8, 0), (6, 8, 1), (6, 9, 0), (6, 9, 1), (6, 10, 0), (6, 10, 1) }, g.bblocks.Values.Select(b => (b.x, b.y, b.z)).OrderBy(c => c));
        Assert.Equal((10.0, 9.0), (p[1].damage, p[1].vz));
        Assert.Equal(700, p[1].stunUntil - g.time, 6);
        Assert.Equal(8000, p[0].skillReadyAt - t0, 6);
    }

    // 벽 앞에 바짝 붙어 있어도 빈틈 없이 솟음 (건축가가 조금 물러섬)
    [Fact]
    public void Wall_has_no_gap_when_the_builder_hugs_the_line()
    {
        var (g, p) = Flat("builder", "ninja");
        Place(p[0], 5.95, 9.5);
        Act(g, 1, "skill");
        RunUntil(g, () => g.bblocks.Count > 0);
        Assert.Equal(6, g.bblocks.Count);
        Assert.Equal(6 - C.PLAYER_HALF, p[0].x, 6);
    }

    [Theory]
    [InlineData(0, 1, 0)]
    [InlineData(0.6, 1, 0)]
    [InlineData(-0.6, 1, 0)]
    public void Hammer_sends_the_wall_the_way_it_faces(double yaw, int dx, int dy)
    {
        var (g, p) = Walled("ninja");
        p[0].yaw = yaw;
        Basic(g, 1);
        var s = Events(g).Find("slab")!.Value;
        Assert.Equal(("wall", 1.0, dx, dy, 3.0, 2.0), (s.Str("k"), s.Num("by"), (int)s.Num("dx"), (int)s.Num("dy"), s.Num("w"), s.Num("h")));
        Assert.Equal((6.5, 9.5, 0.0), (s.Num("x"), s.Num("y"), s.Num("z")));
        Assert.Empty(g.bblocks);
        Assert.DoesNotContain(Pieces.CELL.BUILD, g.grid);
        // 아무것도 안 닿으면 7칸 날고 사라짐
        var end = RunUntil(g, () => g.slabs.Count == 0).Find("slabEnd")!.Value;
        Assert.Equal("far", end.Str("why"));
        Assert.Equal(6.5 + C.SLAB_LEN, end.Num("x"), 6);
    }

    // 옆에서 치면 옆으로 (넓은 면이 앞을 봄)
    [Fact]
    public void Side_kick_goes_sideways()
    {
        var (g, _) = Walled("ninja");
        Assert.True(g.KickWall(g.bblocks.Values.First(), 0.3, -0.9, 2));
        Assert.Equal((0, -1, 3, 2), (g.slabs[0].dx, g.slabs[0].dy, g.slabs[0].w, g.slabs[0].h));
    }

    [Fact]
    public void Flying_wall_launches_people_once_and_spares_the_kicker()
    {
        var (g, p) = Walled("ninja", "ninja");
        Place(p[1], 9.5, 9.5);
        Basic(g, 1);
        Assert.Single(g.slabs);
        var ev = RunUntil(g, () => p[1].damage > 0);
        Assert.Equal(C.SLAB_DMG, p[1].damage);
        Assert.Equal((1, "slab"), (p[1].lastHit!.by, p[1].lastHit!.kind));
        Assert.True(ev.Find("hit", e => e.Str("kind") == "slab")!.Value.GetProperty("ok").GetBoolean());
        Assert.Equal(2, ev.Find("launch")!.Value.Num("who"));
        Assert.Equal(Kb(C.SLAB_KB, 0), p[1].kbx, 6);
        Assert.True(p[1].vz >= C.SLAB_UP);
        RunUntil(g, () => g.slabs.Count == 0);
        Assert.Equal((C.SLAB_DMG, 0.0), (p[1].damage, p[0].damage));
    }

    // 남의 마무리 타가 벽을 뺏어 세운 사람에게 돌려보냄. 가벼운 타는 안 움직임
    [Fact]
    public void Another_player_steals_the_wall_with_a_finisher()
    {
        var (g, p) = Walled("ninja");
        Place(p[1], 7.6, 9.5, Math.PI);
        Basic(g, 2);
        Assert.Empty(g.slabs);
        Run(g, 700);
        Place(p[1], 7.6, 9.5, Math.PI);
        NinjaFinish(g, p[1]);
        Assert.Equal((2, -1), (g.slabs[0].by, g.slabs[0].dx));
        RunUntil(g, () => p[0].damage > 0);
        Assert.Equal((2, "slab"), (p[0].lastHit!.by, p[0].lastHit!.kind));
    }

    [Fact]
    public void Jumping_over_the_flying_wall_is_safe()
    {
        var (g, p) = Walled("ninja");
        g.KickWall(g.bblocks.Values.First(), 1, 0, 1);
        for (int i = 0; i < 30 && g.slabs.Count > 0; i++)
        {
            Place(p[1], 9.5, 9.5, 0, C.CREW_WALL_H + 0.05);
            g.Tick(TICK);
        }
        Assert.Equal(0, p[1].damage);
    }

    [Fact]
    public void Wall_catches_a_thrown_player()
    {
        var (g, p) = Walled("ninja", "ninja");
        Place(p[1], 7.35, 9.5);
        (p[1].kbx, p[1].kbHit, p[1].stunUntil, p[1].lastHit) = (-8, true, g.time + 900, new LastHit { by = 3, kind = "push" });
        double before = 8 * JsMath.Exp(-C.KB_DAMPING_GROUND * TICK / 1000);
        var ev = RunUntil(g, () => g.slabs.Count > 0, 100);
        Assert.Equal((3, -1), (g.slabs[0].by, g.slabs[0].dx)); // 던진 사람의 것이 되어 날아가던 쪽으로
        Assert.InRange(Math.Abs(p[1].kbx), 0.5 * before * C.SLAB_CATCH_KEEP, 8 * C.SLAB_CATCH_KEEP + 1e-9);
        Assert.Equal(2, ev.Find("slabCatch")!.Value.Num("who"));
        double dmg = p[1].damage;
        RunUntil(g, () => g.slabs.Count == 0);
        Assert.Equal(dmg, p[1].damage); // 받아 준 벽에 또 안 맞음
    }

    [Fact]
    public void Slow_player_does_not_move_the_wall()
    {
        var (g, p) = Walled("ninja");
        Place(p[1], 7.35, 9.5);
        (p[1].kbx, p[1].kbHit, p[1].stunUntil) = (-(C.SLAB_CATCH_SPEED - 0.5), true, g.time + 900);
        Run(g, 200);
        Assert.Empty(g.slabs);
        Assert.Equal(6, g.bblocks.Count);
    }

    [Fact]
    public void Tank_charge_ploughs_through_the_wall()
    {
        var (g, p) = Walled("tank");
        Place(p[1], 8.5, 9.5, Math.PI);
        (p[1].chargeUntil, p[1].chargeDir) = (g.time + 400, new XY(-1, 0));
        RunUntil(g, () => g.slabs.Count > 0, 400);
        Assert.Equal((2, -1), (g.slabs[0].by, g.slabs[0].dx));
        double x = p[1].x;
        g.Tick(TICK);
        Assert.True(p[1].x < x - 0.1);
    }

    // 난간 한 줄 (3칸) 은 부수고 지나가고, 넷째 칸에서 부서짐
    [Fact]
    public void Flying_wall_breaks_three_rails()
    {
        var (g, _) = Flat("builder", "ninja");
        for (int y = 8; y <= 10; y++) Rail(g, 18, y);
        g.PlaceBBlock(g.players[1], 14, 9, 0, "wall", 900);
        g.PlaceBBlock(g.players[1], 14, 8, 0, "wall", 900);
        g.PlaceBBlock(g.players[1], 14, 10, 0, "wall", 900);
        g.KickWall(g.bblocks.Values.First(), 1, 0, 1);
        var end = RunUntil(g, () => g.slabs.Count == 0).Find("slabEnd")!.Value;
        Assert.Equal("far", end.Str("why"));
        for (int y = 8; y <= 10; y++) Assert.Equal((Game.RAIL_NONE, 0), (g.RailAt(18, y), g.GridAt(18, y, 0)));

        for (int x = 5; x < 12; x++) Rail(g, x, 0);
        g.PlaceBBlock(g.players[1], 3, 0, 0, "pad", 901);
        g.KickWall(g.bblocks.Values.First(), 1, 0, 1);
        end = RunUntil(g, () => g.slabs.Count == 0).Find("slabEnd")!.Value;
        Assert.Equal("rail", end.Str("why"));
        Assert.Equal(new[] { 0, 0, 0, 1, 1, 1, 1 }, Enumerable.Range(5, 7).Select(x => (int)g.RailAt(x, 0)));
    }

    [Fact]
    public void Flying_wall_hands_over_to_the_next_wall_and_stops_at_blocks()
    {
        var (g, _) = Walled("ninja");
        g.PlaceBBlock(g.players[2], 10, 9, 0, "wall", 900);
        Column(g, 14, 9, 1, 3);
        g.KickWall(g.bblocks.Values.First(b => b.group != 900), 1, 0, 2);
        var ev = RunUntil(g, () => g.slabs.Count == 0);
        Assert.Equal(new[] { "slab", "block" }, ev.Where(e => e.IsType("slabEnd")).Select(e => e.Str("why")));
        Assert.Equal(new[] { 2.0, 2.0 }, ev.Where(e => e.IsType("slab")).Select(e => e.Num("by")));
        Assert.Equal(3, g.GridAt(14, 9, 0)); // 지형·블록은 그대로
    }

    // 발밑 기둥도 같은 묶음이라 찰 수 있음
    [Fact]
    public void Pad_can_be_kicked_too()
    {
        var (g, p) = Flat("builder", "ninja");
        Place(p[0], 5.5, 9.5, 0, 2.2);
        p[0].grounded = false;
        Act(g, 1, "skill");
        Assert.Equal(2, g.bblocks.Count);
        g.KickWall(g.bblocks.Values.First(), 1, 0, 2);
        Assert.Equal((1, 2), (g.slabs[0].w, g.slabs[0].h));
    }

    // ---------- 집 앞면 ----------
    static (Game g, Player[] p) House(params string[] others)
    {
        var (g, p) = Flat(new[] { "builder" }.Concat(others).ToArray());
        Place(p[0], 5.5, 9.5);
        Ult(g, p[0]);
        Assert.Single(g.facades);
        return (g, p);
    }

    [Fact]
    public void Facade_stands_then_falls_forward_by_itself()
    {
        var (g, p) = Flat("builder", "ninja", "ninja", "ninja", "ninja");
        Place(p[0], 5.5, 9.5);
        Place(p[1], 7.5, 9.5);  // 1칸 앞
        Place(p[2], 9.5, 9.5);  // 창문
        Place(p[3], 11.5, 8.5); // 5칸 앞 옆줄
        Place(p[4], 12.5, 9.5); // 6칸 앞: 안 닿음
        double t0 = g.time;
        Ult(g, p[0]);
        Assert.Equal(0, p[0].ult);
        Assert.Equal(14, g.bblocks.Values.Count(b => b.kind == "fac"));
        Assert.Equal(0, g.GridAt(6, 9, 2)); // 창문
        var f = Snap(g).GetProperty("fac")[0];
        Assert.Equal((6.0, 9.0, 0.0, 1.0, 0.0, 1600.0, 1600.0, 1.0), (f.Num("x"), f.Num("y"), f.Num("z"), f.Num("ax"), f.Num("ay"), f.Num("in"), f.Num("of"), f.Num("by")));
        var ev = RunUntil(g, () => g.facades.Count == 0);
        Assert.InRange(g.time - t0, 1600 - 1e-6, 1600 + TICK);
        Assert.Equal(new[] { true, false, true, false, true }, p.Select(q => q.alive));
        var fall = ev.Find("facadeFall")!.Value;
        Assert.Equal("[2,4]", fall.Cells("hit"));
        Assert.Equal("[3]", fall.Cells("window"));
        Assert.All(ev.Where(e => e.IsType("death")), e => Assert.Equal(1, e.Num("by")));
        Assert.DoesNotContain(Pieces.CELL.BUILD, g.grid); // 잔해 없음
    }

    [Fact]
    public void Facade_pops_opponents_out_of_its_cells()
    {
        var (g, p) = Flat("builder", "ninja", "ninja");
        Place(p[0], 5.5, 9.5);
        Place(p[1], 6.5, 9.5);
        Ult(g, p[0]);
        Assert.Equal((5.0, 6.0), (p[1].damage, p[1].vz));
        Assert.Equal(500, p[1].stunUntil - g.time, 6);
        Assert.True(p[1].x > 7 + C.PLAYER_HALF); // 꼭대기가 아니라 앞으로
        Assert.Equal(0, p[1].z);
    }

    [Fact]
    public void Facade_is_a_shoving_match()
    {
        var (g, p) = House("ninja", "ninja");
        var f = g.facades[0];
        Run(g, 1200);
        g.DrainEvents();
        var b = g.bblocks.Values.First();
        // 되밀기: 방향이 뒤집히고 그때부터 800ms, 킬도 넘어감
        Assert.True(g.KickWall(b, -1, 0, 2));
        Assert.Equal((-1, 0, 2), (f.ax, f.ay, f.by));
        Assert.Equal(C.FAC_TURN_MS, f.at - g.time, 6);
        var e = Events(g).Find("facadeTurn")!.Value;
        Assert.Equal((2.0, -1.0, 800.0), (e.Num("by"), e.Num("ax"), Math.Round(e.Num("ms"), 6)));
        // 같은 사람은 300ms 에 한 번, 옆에서 치면 그대로
        Assert.False(g.KickWall(b, 1, 0, 2));
        Assert.False(g.KickWall(b, 0, 1, 3));
        // 같은 쪽으로 더 밀면 사람만 바뀌고 시간은 그대로
        double at = f.at;
        Assert.True(g.KickWall(b, -1, 0, 3));
        Assert.Equal((at, 3), (f.at, f.by));
        // 되밀리면 건축가도 깔림
        Place(p[0], 4.5, 9.5);
        RunUntil(g, () => g.facades.Count == 0);
        Assert.False(p[0].alive);
    }

    // 계속 되밀어도 세운 뒤 4초를 안 넘김
    [Fact]
    public void Facade_never_stands_longer_than_the_cap()
    {
        var (g, _) = House("ninja", "ninja");
        double t0 = g.time;
        int s = -1;
        while (g.facades.Count > 0 && g.time - t0 < 6000)
        {
            Run(g, 400);
            if (g.facades.Count > 0 && g.KickWall(g.bblocks.Values.First(b => b.kind == "fac"), s, 0, 2)) s = -s;
        }
        Assert.InRange(g.time - t0, 3600, C.FAC_MAX_MS + 400 + TICK);
    }

    [Fact]
    public void Facade_spares_high_places_pots_and_the_pushers_team()
    {
        var (g, p) = House("ninja", "ninja", "ninja", "ninja");
        Column(g, 7, 9, 3);
        Column(g, 8, 9, 2);
        Place(p[1], 7.5, 9.5, 0, 3); // 2.5칸 넘게 위
        Place(p[2], 8.5, 9.5, 0, 2); // 낮음
        Place(p[3], 10.5, 9.5);
        g.GiveCard(p[3], "pot", false);
        int left = Game.UsesLeft(p[3], "pot");
        Assert.True(left > 0);
        Place(p[4], 11.5, 9.5);
        g.SetTeamMode(true);
        g.teamMode = true;
        (p[0].team, p[4].team) = ("red", "red");
        (p[1].team, p[2].team, p[3].team) = ("blue", "blue", "blue");
        var ev = RunUntil(g, () => g.facades.Count == 0);
        Assert.Equal(new[] { true, true, false, true, true }, p.Select(q => q.alive));
        Assert.Equal(left - 1, Game.UsesLeft(p[3], "pot"));
        Assert.Equal("[3]", ev.Find("facadeFall")!.Value.Cells("hit"));
    }

    [Fact]
    public void Facade_breaks_rails_it_lands_on()
    {
        var (g, p) = Flat("builder", "ninja", "ninja");
        for (int y = 7; y <= 11; y++) Rail(g, 18, y);
        Place(p[0], 13.5, 9.5);
        Ult(g, p[0]);
        RunUntil(g, () => g.facades.Count == 0);
        Assert.Equal(new[] { 1, 0, 0, 0, 1 }, Enumerable.Range(7, 5).Select(y => (int)g.RailAt(18, y)));
    }

    // ---------- 머리 위로 ----------
    // 떠서 같은 높이로 내려올 때까지 간 거리
    static double OverDist(double damage, double gap, string? card = null, Action<Player, Player>? more = null)
    {
        var (g, p) = Flat("hook", "ninja", "ninja");
        Place(p[0], 9.5, 9.5);
        Place(p[1], 9.5 + gap, 9.5);
        p[1].damage = damage;
        if (card != null) g.GiveCard(p[0], card, false);
        more?.Invoke(p[0], p[1]);
        double t0 = g.time;
        Act(g, 1, "skill");
        var ev = RunUntil(g, () => p[1].vz > 0);
        Assert.Equal(C.OVER_WIND_MS, ev.Find("skillWindup")!.Value.Num("ms"));
        Assert.InRange(g.time - t0, 260, 260 + 2 * TICK);
        Assert.Equal(2, ev.Find("hookOver")!.Value.Num("target"));
        Assert.Equal((damage + C.OVER_DMG, 1, "hook"), (p[1].damage, p[1].lastHit!.by, p[1].lastHit!.kind));
        Assert.True(p[0].loaded);
        double x0 = p[1].x;
        RunUntil(g, () => p[1].grounded);
        Assert.Equal(0, p[0].damage);
        return x0 - p[1].x;
    }

    [Theory]
    [InlineData(0, 2, 5.5)]
    [InlineData(100, 2, 7.5)]
    [InlineData(0, 4, 7.5)]
    public void Over_throw_lands_behind_the_hook(double damage, double gap, double want) => Assert.InRange(OverDist(damage, gap), want - 0.3, want + 0.3);

    [Fact]
    public void Over_throw_follows_knockback_cards()
    {
        double want = C.OVER_BACK * C.CARD_MAGNET_KB[0]; // 거꾸로 주먹: 앞으로, 카드 배율만큼 더
        Assert.InRange(OverDist(0, 2, "magnet"), -want - 0.3, -want + 0.3);
        Assert.InRange(OverDist(0, 2, null, (_, t) => t.mods = new Mods { kbTaken = 0.4 }), 0.9, 1.5); // 무거우면 거리의 0.6배만
    }

    [Fact]
    public void Over_throw_sticks_to_a_wall_in_between()
    {
        var (g, p) = Flat("hook", "ninja", "ninja");
        Place(p[0], 9.5, 9.5);
        Place(p[1], 12.5, 9.5);
        Column(g, 11, 9, 2);
        Skill(g, 1);
        Assert.Equal((0.0, false), (p[1].damage, p[0].loaded));
        Assert.Equal("[11,9,1]", Events(g).Find("hook")!.Value.Cells("block"));
        Assert.Null(p[0].zip); // 땅에서는 날아가지 않음
        Assert.True(p[0].skillReadyAt > g.time);
    }

    // ---------- 매달리기 ----------
    static (Game g, Player[] p) Airborne(double x, double y, double yaw, double z)
    {
        var (g, p) = Flat("hook", "ninja", "ninja");
        Place(p[0], x, y, yaw, z);
        p[0].grounded = false;
        return (g, p);
    }

    [Fact]
    public void Zip_kicks_a_player()
    {
        var (g, p) = Airborne(6, 9.5, 0, 1.2);
        Place(p[1], 10, 9.5);
        Skill(g, 1);
        var z = Events(g).Find("hookZip")!.Value;
        Assert.Equal("who", z.Str("k"));
        Assert.True(Pr(g, p[0]).Num("zx") > 10);
        var ev = RunUntil(g, () => p[1].damage > 0, 1000);
        Assert.Equal((C.ZIP_KICK_DMG, "zip"), (p[1].damage, p[1].lastHit!.kind));
        Assert.True(p[1].kbx > 0);
        Assert.Equal(C.ZIP_KICK_UP, p[1].vz, 6);
        Assert.Equal(C.ZIP_KICK_STUN_MS, p[1].stunUntil - g.time, 6);
        Assert.True(ev.Has("hit", e => e.Str("kind") == "zip"));
        Assert.Null(p[0].zip);
        Assert.True(p[0].vz > 0 && !p[0].grounded);
    }

    [Theory]
    [InlineData("rail")]
    [InlineData("prop")]
    [InlineData("block")]
    public void Zip_to_a_thing_hangs_then_hops_up(string k)
    {
        var (g, p) = Airborne(14, 9.5, 0, 0.4);
        if (k == "rail") Rail(g, 18, 9);
        else Column(g, 18, 9, 2, k == "block" ? (byte)3 : Pieces.CELL.TERRAIN);
        if (k == "prop") g.props.Add(new RoofProp { x = 18, y = 9, w = 1, d = 1, h = 2 });
        Skill(g, 1);
        var z = Events(g).Find("hookZip")!.Value;
        Assert.Equal(k, z.Str("k"));
        double t0 = g.time, x0 = p[0].x;
        Run(g, 60);
        Assert.Equal(x0, p[0].x, 6); // 멈칫
        RunUntil(g, () => p[0].zip == null, 1000);
        Assert.InRange(g.time - t0, z.Num("ms") - TICK, z.Num("ms") + TICK);
        Assert.InRange(p[0].x, 18 - C.PLAYER_HALF - 0.15, 18 - C.PLAYER_HALF);
        Assert.Equal(C.ZIP_UP, p[0].vz);
        double top = p[0].z;
        for (int i = 0; i < 30; i++)
        {
            g.Tick(TICK);
            top = Math.Max(top, p[0].z);
        }
        Assert.True(top > 2, $"꼭대기 {top}"); // 2칸 위로 오를 만큼
    }

    [Theory]
    [InlineData(-2, 9.5, -1.0)]
    [InlineData(-1.5, -1.5, -0.8)]
    [InlineData(20.5, 9.5, -1.3)]
    public void Zip_to_the_edge_saves_a_falling_hook(double x, double y, double z)
    {
        var (g, p) = Airborne(x, y, Math.PI, z);
        p[0].vz = -1;
        Skill(g, 1);
        Assert.Equal("edge", Events(g).Find("hookZip")!.Value.Str("k"));
        RunUntil(g, () => p[0].zip == null, 1000);
        Assert.Equal(C.ZIP_UP, p[0].vz);
        double yaw = JsMath.Atan2(9.5 - p[0].y, 9.5 - p[0].x);
        for (int i = 0; i < 40 && !p[0].grounded; i++)
        {
            g.HandleInput(1, new InputMsg { fwd = 1.0, strafe = 0.0, yaw = yaw, pitch = 0.0 });
            g.Tick(TICK);
        }
        Assert.True(p[0].alive && p[0].grounded && p[0].z == 0, $"{p[0].x} {p[0].y} {p[0].z}");
    }

    [Fact]
    public void Zip_needs_something_to_stick_to_and_stops_when_hit()
    {
        var (g, p) = Airborne(9.5, 9.5, 0, 1);
        Skill(g, 1);
        Assert.Null(p[0].zip);
        Assert.True(p[0].skillReadyAt > g.time); // 빗나가도 쿨

        (g, p) = Airborne(14, 9.5, 0, 0.4);
        Rail(g, 18, 9);
        Skill(g, 1);
        Assert.NotNull(p[0].zip);
        g.ApplyKnockback(p[0], -1, 0, 5, 3, 500, 5, new Src(2, "push"));
        g.Tick(TICK);
        Assert.Null(p[0].zip);
        Assert.False(Pr(g, p[0]).TryGetProperty("zip", out _));
    }

    // ---------- 빙글빙글 ----------
    static (Game g, Player[] p) Holding(params string[] more)
    {
        var (g, p) = Flat(new[] { "hook", "ninja" }.Concat(more).ToArray());
        Place(p[0], 9.5, 9.5);
        Place(p[1], 11, 9.5);
        Ult(g, p[0]);
        Assert.Equal((1, 0.0), (p[1].heldBy, p[0].ult));
        return (g, p);
    }

    [Fact]
    public void Swing_holds_spins_and_throws_where_the_hook_looks()
    {
        var (g, p) = Holding("ninja");
        double t0 = g.time;
        var ev = Events(g);
        Assert.Equal((2.0, C.SWING_MS), (ev.Find("hookSwing")!.Value.Num("target"), ev.Find("hookSwing")!.Value.Num("ms")));
        Run(g, 300);
        var me = Me(g, 2);
        Assert.Equal((1.0, 1.0), (me.Num("heldBy"), Pr(g, p[1]).Num("hd")));
        Assert.False(Pr(g, p[2]).TryGetProperty("hd", out _));
        var sw = Me(g, 1).GetProperty("swing");
        Assert.Equal((2.0, 0.5 * Math.PI * 2), (sw.Num("t"), Math.Round(sw.Num("a") / Math.PI, 0) * Math.PI)); // 300ms = 반 바퀴
        Assert.Equal(C.SWING_R, JsMath.Hypot(p[1].x - p[0].x, p[1].y - p[0].y), 6);
        Assert.Equal(C.SWING_LIFT, p[1].z - p[0].z, 6);
        p[0].yaw = Math.PI / 2;
        g.DrainEvents();
        ev = RunUntil(g, () => p[0].swing == null);
        Assert.InRange(g.time - t0, 900 - 1e-6, 900 + TICK);
        Assert.True(ev.Find("hookSwingEnd")!.Value.GetProperty("ok").GetBoolean());
        Assert.Equal((0, C.SWING_DMG, "swing"), (p[1].heldBy, p[1].damage, p[1].lastHit!.kind));
        Assert.Equal(Kb(C.SWING_KB, 0), p[1].kby, 6);
        Assert.True(Math.Abs(p[1].kbx) < 1e-9 && p[1].vz >= C.SWING_UP);
        double y0 = p[1].y;
        RunUntil(g, () => p[1].grounded);
        Assert.InRange(p[1].y - y0, 4, 9);
        Assert.Equal(0, p[0].damage); // 던진 사람은 볼링에 안 맞음
    }

    [Fact]
    public void Swing_bumps_bystanders_once()
    {
        var (g, p) = Holding("ninja");
        Place(p[2], 9.5, 11);
        var ev = RunUntil(g, () => p[0].swing == null);
        Assert.Equal((C.SWING_BUMP_DMG, "swingBump"), (p[2].damage, p[2].lastHit!.kind));
        Assert.Single(ev, e => e.IsType("hit") && e.Str("kind") == "swingBump");
        Assert.True(ev.Has("launch", e => e.Num("who") == 3));
    }

    [Fact]
    public void Swinging_hook_walks_slowly_and_cannot_dash_or_punch()
    {
        var (g, p) = Holding("ninja");
        double x = p[0].x;
        g.HandleInput(1, new InputMsg { fwd = -1.0, strafe = 0.0, yaw = 0.0, pitch = 0.0 });
        Act(g, 1, "dash");
        Act(g, 1, "push");
        Run(g, 400);
        Assert.Null(p[0].atk);
        Assert.InRange(x - p[0].x, 0.2 * C.MOVE_SPEED * C.SWING_WALK, 0.5 * C.MOVE_SPEED * C.SWING_WALK);
    }

    static void Freed(Game g, Player t)
    {
        Assert.Equal(0, t.heldBy);
        Assert.True(t.stunUntil <= g.time && t.freezeUntil <= g.time, "아직 못 움직임");
        Assert.DoesNotContain(g.Players(), q => q.swing != null);
    }

    [Fact]
    public void Hitting_the_hook_frees_the_held_player()
    {
        var (g, p) = Holding("ninja");
        Run(g, 200);
        g.DrainEvents();
        g.ApplyKnockback(p[0], 1, 0, 5, 3, 500, 5, new Src(3, "push"));
        Freed(g, p[1]);
        Assert.False(Events(g).Find("hookSwingEnd")!.Value.GetProperty("ok").GetBoolean());
        Assert.Equal(0, p[1].damage);
        Assert.InRange(p[0].ult, 0, 10); // 돌려받지 않음 (맞은 만큼만 참)
    }

    [Fact]
    public void Held_player_is_freed_when_the_hook_dies()
    {
        var (g, p) = Holding("ninja");
        Run(g, 200);
        g.Kill(p[0], "crush");
        Freed(g, p[1]);
    }

    [Fact]
    public void Held_player_is_freed_when_the_hook_leaves()
    {
        var (g, p) = Holding("ninja");
        Run(g, 200);
        g.RemovePlayer(1);
        Freed(g, p[1]);
    }

    [Fact]
    public void Held_player_is_freed_when_the_round_ends()
    {
        var (g, p) = Holding("ninja");
        Run(g, 200);
        g.EndRound(p[2]);
        Freed(g, p[1]);
    }

    // 다음 판 카운트다운이 시작될 때도 (판 끝을 안 거친 경우)
    [Fact]
    public void Held_player_is_freed_at_the_countdown()
    {
        var (g, p) = Holding("ninja");
        Run(g, 200);
        g.phase = "lobby";
        Assert.True(g.StartRound());
        Freed(g, p[1]);
        Assert.Empty(g.slabs);
    }

    [Fact]
    public void Hook_can_drop_the_held_player_by_falling()
    {
        var (g, p) = Holding("ninja");
        Run(g, 100);
        Place(p[0], -3, 9.5, 0, C.SWING_DROP_Z - 0.1);
        p[0].grounded = false;
        g.Tick(TICK);
        Assert.Equal((null, 0), (p[0].swing, p[1].heldBy));
    }

    [Fact]
    public void Held_player_is_let_go_when_removed_or_killed()
    {
        var (g, p) = Holding("ninja");
        Run(g, 100);
        g.Kill(p[1], "crush");
        Assert.Equal((null, 0), (p[0].swing, p[1].heldBy));
    }

    // 사람이 없으면 물건: 난간 3칸 · 소품 · 블록 한 층 · 건축가 벽
    [Theory]
    [InlineData("rail", 3, 2)]
    [InlineData("prop", 2, 2)]
    [InlineData("block", 2, 1)]
    [InlineData("wall", 3, 2)]
    public void Swing_pulls_out_a_thing_and_throws_it(string k, int w, int h)
    {
        var (g, p) = Flat("hook", "builder", "ninja");
        Place(p[0], 16.4, 9.5);
        if (k == "rail") for (int y = 6; y <= 12; y++) Rail(g, 18, y);
        if (k == "prop")
        {
            for (int y = 9; y <= 10; y++) Column(g, 18, y, 2);
            g.props.Add(new RoofProp { x = 18, y = 9, w = 1, d = 2, h = 2 });
        }
        if (k == "block")
        {
            for (int y = 9; y <= 10; y++)
            {
                g.grid[g.Idx(18, y, 0)] = 3;
                g.gridPiece[g.Idx(18, y, 0)] = 77;
            }
        }
        if (k == "wall") for (int y = 8; y <= 10; y++) for (int z = 0; z < 2; z++) g.PlaceBBlock(p[1], 18, y, z, "wall", 900);
        int before = g.grid.Count(v => v != 0);
        Ult(g, p[0]);
        var ev = Events(g).Find("hookSwing")!.Value;
        Assert.Equal((k, JsonValueKind.Null), (ev.Str("k"), ev.GetProperty("target").ValueKind));
        Assert.Equal(w * h, before - g.grid.Count(v => v != 0));
        Assert.Equal(k == "rail" ? 4 : 0, g.rails.Count(r => r != 0));
        p[0].yaw = Math.PI;
        Place(p[2], 12.5, 9.5);
        var end = RunUntil(g, () => p[0].swing == null);
        var s = end.Find("slab")!.Value;
        Assert.Equal((k, 1.0, -1.0, 0.0, (double)w, (double)h), (s.Str("k"), s.Num("by"), s.Num("dx"), s.Num("dy"), s.Num("w"), s.Num("h")));
        RunUntil(g, () => p[2].damage > 0, 1000);
        Assert.Equal((1, "slab"), (p[2].lastHit!.by, p[2].lastHit!.kind));
        Assert.Empty(g.props);
    }

    [Fact]
    public void Swing_with_nothing_near_keeps_the_gauge()
    {
        var (g, p) = Flat("hook", "ninja");
        Place(p[0], 9.5, 9.5);
        Column(g, 11, 9, 2); // 맵 지형은 못 뽑음
        Ult(g, p[0]);
        Assert.Equal(g.UltMax(p[0]), p[0].ult);
        Assert.Equal("none", Events(g).Find("ultFail")!.Value.Str("reason"));
        Assert.Null(p[0].swing);
    }

    // ---------- 만화 판 섞기 ----------
    // 네 캐릭터에 엉뚱한 입력·행동·나감을 섞어도 예외·NaN 없이 판이 끝나고, 붙들린 사람은 늘 붙든 사람이 있음
    [Fact]
    public void Comic_fuzz_has_no_exception_or_stuck_hold()
    {
        string[] acts = { "jump", "dash", "push", "skill", "ult", "skill", "ult", "emote", "zzz" };
        double[] weird = { double.NaN, double.PositiveInfinity, 1e300, 2e6, -7, -0.0 };
        var bad = new System.Collections.Concurrent.ConcurrentBag<string>();
        int slabs = 0, houses = 0, swings = 0, zips = 0;
        Parallel.For(0, 60, new ParallelOptions { MaxDegreeOfParallelism = 4 }, seed =>
        {
            var r = new Mulberry32((uint)seed * 2654435761u + 5);
            int I(int n) => (int)Math.Floor(r.Next() * n);
            int tick = 0, n = 2 + seed % 7;
            try
            {
                var g = new Game(null, characters: true, comic: true) { rng = new Mulberry32((uint)seed + 9).AsFunc() };
                var humans = new List<int>();
                for (int i = 0; i < n; i++)
                {
                    if (i <= n / 2) humans.Add(g.AddPlayer(100 + i)!.id);
                    else g.AddBot();
                }
                foreach (var p in g.Players().ToList()) g.SetChar(p.id, I(5) == 0 ? C.COMIC_CHARS[I(4)] : I(2) == 0 ? "builder" : "hook");
                if (seed % 4 == 3) g.SetTeamMode(true);
                foreach (var p in g.Players()) for (int i = I(4); i > 0; i--) g.GiveCard(p, Cards.Draw(p.cards, r.AsFunc(), 1)[0].id, false);
                Assert.True(g.StartRound());
                for (; tick < 6000 && g.InRound(); tick++)
                {
                    foreach (var id in humans)
                    {
                        g.HandleInput(id, new InputMsg { fwd = r.Next() < 0.03 ? weird[I(6)] : r.Next() * 2 - 1, strafe = r.Next() * 2 - 1, yaw = r.Next() < 0.02 ? weird[I(6)] : r.Next() * 7, pitch = r.Next() - 0.5, jump = r.Next() < 0.2 });
                        if (r.Next() < 0.3) g.HandleAction(id, new ActionMsg { name = acts[I(acts.Length)] });
                        if (r.Next() < 0.01 && g.GetPlayer(id) is { } q) q.ult = g.UltMax(q);
                        if (r.Next() < 0.02 && g.GetPlayer(id) is { } c) c.skillReadyAt = 0;
                    }
                    if (humans.Count > 1 && r.Next() < 0.0005)
                    {
                        g.RemovePlayer(humans[^1]);
                        humans.RemoveAt(humans.Count - 1);
                    }
                    g.Tick(TICK);
                    foreach (var p in g.Players())
                    {
                        if (!double.IsFinite(p.x + p.y + p.z + p.vz + p.kbx + p.kby + p.damage)) throw new Exception($"NaN {p.@char}");
                        if (p.heldBy != 0 && g.GetPlayer(p.heldBy)?.swing?.target != p.id) throw new Exception("붙든 사람 없이 붙들림");
                    }
                    string snap = g.Snapshot(tick % 60 == 0);
                    if (snap.Contains("NaN") || snap.Contains("Infinity")) throw new Exception("스냅샷 NaN");
                    foreach (var e in g.DrainEvents())
                    {
                        if (e.StartsWith("{\"type\":\"slab\"")) Interlocked.Increment(ref slabs);
                        else if (e.StartsWith("{\"type\":\"facade\"")) Interlocked.Increment(ref houses);
                        else if (e.StartsWith("{\"type\":\"hookSwing\"")) Interlocked.Increment(ref swings);
                        else if (e.StartsWith("{\"type\":\"hookZip\"")) Interlocked.Increment(ref zips);
                    }
                }
                if (g.InRound()) throw new Exception("200초에도 안 끝남");
                Assert.All(g.Players(), p => Assert.Equal(0, p.heldBy));
                Assert.Empty(g.facades);
            }
            catch (Exception e)
            {
                bad.Add($"시드 {seed} {n}명 틱 {tick}: {e}");
            }
        });
        Assert.True(bad.IsEmpty, string.Join("\n", bad.Take(3)));
        Assert.True(slabs > 20 && houses > 20 && swings > 20 && zips > 10, $"기술이 거의 안 나옴 (벽 {slabs}, 집 {houses}, 빙글 {swings}, 매달리기 {zips})");
    }
}
