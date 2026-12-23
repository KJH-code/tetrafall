using System.Text.Json;
using Tetrafall.Core;
using Tetrafall.Core.Js;
using static Tetrafall.Tests.CharKit;

namespace Tetrafall.Tests;

// 만화 판 전투: 날아가기·멈칫·되감기·카드 배율·옥상 안쪽 (Game.Combat.cs·Game.Cmd.cs·Game.Physics.cs)
public class ComicCombatTests
{
    // 넓은 평지 (19칸) 에 둘. 캐릭터는 고르기 제한과 상관없이 바로 넣음 (builder = 받는 넉백 1)
    static (Game g, Player a, Player t) Duel(string attacker, string target, bool comic = true, bool bot = false)
    {
        var g = new Game(null, characters: true, comic: comic) { rng = () => 0.5 };
        if (bot) g.AddBot();
        else g.AddPlayer(1);
        g.AddPlayer(2);
        g.StartRound();
        g.nextSpawnAt = double.PositiveInfinity;
        g.SetFieldSize(19);
        var a = g.Players().First();
        var t = g.players[2];
        (a.@char, t.@char) = (attacker, target);
        g.bots.Clear(); // 봇도 가만히
        Place(a, 3, 9.5);
        Place(t, 4, 9.5);
        g.DrainEvents();
        return (g, a, t);
    }

    // 닌자 공중 연타의 마무리 (내려 차기) 한 방: 앞 타가 맞아 콤보가 이어지는 중
    static void NinjaAirFinish(Game g, Player a, Player t, double damage)
    {
        (a.grounded, a.z, a.vz, a.airN, a.chainUntil) = (false, 0.2, 3, 1, g.time + 500);
        (t.comboHits, t.comboBy, t.comboStartAt, t.stunUntil, t.damage) = (1, new List<string> { a.name }, g.time, g.time + 500, damage);
        Act(g, a.id, "push");
        Assert.True(a.atk!.def.finish);
        while (a.atk != null) g.Tick(TICK);
    }

    static (double dist, double height) Fly(Game g, Player t)
    {
        double x0 = t.x, y0 = t.y, top = t.z;
        for (int i = 0; i < 150; i++)
        {
            g.Tick(TICK);
            top = Math.Max(top, t.z);
            if (t.grounded && t.kbx == 0 && t.kby == 0) break;
        }
        Assert.True(t.grounded && t.kbx == 0);
        return (JsMath.Hypot(t.x - x0, t.y - y0), top);
    }

    [Theory]
    [InlineData(0, 2.0, 0.7)]
    [InlineData(50, 4.7, 1.5)]
    [InlineData(100, 7.8, 2.5)]
    [InlineData(150, 10.7, 2.8)]
    public void Ninja_air_finish_flies_as_far_as_designed(double damage, double dist, double height)
    {
        var (g, a, t) = Duel("ninja", "builder");
        NinjaAirFinish(g, a, t, damage);
        var ev = Events(g);
        var l = ev.Find("launch")!.Value;
        Assert.Equal(2, l.Num("who"));
        Assert.Equal(1, l.Num("by"));
        Assert.Equal(t.kbx, l.Num("power"), 9);
        Assert.Equal((1.0, 0.0), (l.Num("dx"), l.Num("dy")));
        var (d, h) = Fly(g, t);
        Assert.InRange(d, dist * 0.9, dist * 1.1);
        Assert.InRange(h, height * 0.9, height * 1.1);
    }

    // 날리기 경직 = 체공 시간 × 0.9 (상한 1400ms), 위 속도 상한 11
    [Fact]
    public void Launch_up_and_stun_formula()
    {
        foreach (var damage in new[] { 0.0, 60, 150, 400 })
        {
            var (g, a, t) = Duel("ninja", "builder");
            NinjaAirFinish(g, a, t, damage);
            double power = 4.6 * C.COMBO_FINISH_KB * (C.DAMAGE_KB_BASE + damage * C.COMIC_KB_PER_PERCENT);
            double up = Math.Min(C.LAUNCH_UP_MAX, C.LAUNCH_UP_BASE + C.LAUNCH_UP_K * power);
            Assert.Equal(power, t.kbx, 9);
            Assert.Equal(up, t.vz, 9);
            Assert.Equal(Math.Max(500, Math.Min(C.LAUNCH_STUN_MAX_MS, 2 * up / C.GRAVITY * 1000 * C.LAUNCH_STUN_K)), t.stunUntil - g.time, 6);
        }
    }

    // 연타 중간 타는 예전 고정 넉백 그대로 (멈칫만 60)
    [Fact]
    public void Middle_hits_keep_the_old_fixed_knockback()
    {
        foreach (var ch in new[] { "ninja", "tank" })
        {
            foreach (var damage in new[] { 0.0, 120 })
            {
                var r = new List<(double, double, double, double, double)>();
                foreach (var comic in new[] { false, true })
                {
                    var (g, a, t) = Duel(ch, "builder", comic);
                    t.damage = damage;
                    Act(g, 1, "push");
                    for (int i = 0; i < 10 && t.comboHits == 0; i++) g.Tick(TICK); // 맞은 틱에서 멈춰 봄
                    Assert.Equal(1, t.comboHits);
                    r.Add((t.kbx, t.vz, t.stunUntil - g.time, t.damage, t.freezeUntil - g.time));
                    Assert.Equal(comic, g.comic);
                    Assert.False(Events(g).Has("launch"));
                }
                Assert.Equal(r[0], r[1]);
                Assert.Equal(C.COMIC_STOP_MS["light"], r[1].Item5, 9);
            }
        }
    }

    [Fact]
    public void Tank_charge_is_a_launch_without_the_light_multiplier()
    {
        double Kb(bool comic)
        {
            var (g, a, t) = Duel("tank", "builder", comic);
            Place(t, 4.5, 9.5);
            Skill(g, 1);
            for (int i = 0; i < 20 && t.kbx == 0; i++) g.Tick(TICK);
            Assert.Equal(comic, Events(g).Has("launch"));
            if (comic)
            {
                Assert.Equal(C.COMIC_STOP_MS["launch"], t.freezeUntil - g.time, 9);
                Assert.Equal(t.freezeUntil, a.freezeUntil); // 때린 쪽도 같이
                Assert.Equal(C.LAUNCH_UP_BASE + C.LAUNCH_UP_K * t.kbx, t.vz, 9);
            }
            return t.kbx;
        }
        Assert.Equal(C.TANK_CHARGE_KB_SPEED * C.DAMAGE_KB_BASE * C.COMBO_LIGHT_KB, Kb(false), 9);
        Assert.Equal(C.TANK_CHARGE_KB_SPEED * C.DAMAGE_KB_BASE, Kb(true), 9);
    }

    // 멈칫: 한 방·스킬 100, 날리기 150, 치명·카운터마다 ×1.5, 상한 240
    [Fact]
    public void Hit_stop_table()
    {
        var (g, a, t) = Duel("ninja", "builder");
        Skill(g, 1); // 순간 베기
        Assert.Equal(C.COMIC_STOP_MS["single"], t.freezeUntil - g.time, 9);
        Assert.Equal(t.freezeUntil, a.freezeUntil);

        (g, a, t) = Duel("ninja", "builder");
        NinjaAirFinish(g, a, t, 0);
        Assert.Equal(C.COMIC_STOP_MS["launch"], t.freezeUntil - g.time, 9);
        Assert.Equal(t.freezeUntil, a.freezeUntil);

        (g, a, t) = Duel("ninja", "builder"); // 치명타: 떨어지며
        (a.grounded, a.z, a.vz, a.airN, a.chainUntil) = (false, 1.5, -0.1, 1, g.time + 500);
        Act(g, 1, "push");
        while (a.atk != null) g.Tick(TICK);
        Assert.True(Events(g).Has("hit", e => e.GetProperty("crit").GetBoolean()));
        Assert.Equal(C.COMIC_STOP_MS["launch"] * C.COMIC_STOP_MULT, t.freezeUntil - g.time, 9);

        t.counterAt = g.time; // 치명 + 카운터는 상한
        Assert.Equal(C.COMIC_STOP_MAX_MS, g.ComicStop(t, true), 9);
    }

    // ---------- 되감기 ----------
    // 상대가 사거리 안 (4.0) 에 있다가 멀리 (7.0) 간 지 agoMs 뒤에 lag 만큼 늦게 보던 사람이 때림
    static bool HitsAfter(double agoMs, double lag, bool comic = true, bool bot = false, string kind = "push")
    {
        var (g, a, t) = Duel("ninja", "builder", comic, bot);
        double windup = kind == "skill" ? 0 : 60; // 판정까지 두 틱
        for (int i = 0; i < 6; i++) g.Tick(TICK);
        t.x = 7;
        double moved = g.time;
        while (g.time - moved < agoMs - windup - 1e-6) g.Tick(TICK);
        a.viewLag = lag;
        if (kind == "skill") a.grounded = false; // 공중이면 준비 없이 바로
        Act(g, a.id, kind);
        for (int i = 0; i < 4 && a.atk != null; i++) g.Tick(TICK);
        return Events(g).Has("hit", e => e.GetProperty("ok").GetBoolean());
    }

    [Fact]
    public void Rewind_uses_what_the_attacker_saw_up_to_the_cap()
    {
        Assert.False(HitsAfter(100, 0));
        Assert.True(HitsAfter(100, 150));
        Assert.False(HitsAfter(300, 150));
        Assert.False(HitsAfter(300, 1000)); // 상한 150ms
        Assert.False(HitsAfter(100, 150, bot: true)); // 봇은 안 씀
        Assert.False(HitsAfter(100, 150, comic: false));
    }

    [Fact]
    public void Rewind_lag_comes_from_vt_and_is_capped()
    {
        var (g, a, _) = Duel("ninja", "builder");
        double seq = 0;
        double Lag(double? vt)
        {
            g.QueueCmd(1, new CmdMsg { seq = ++seq, vt = vt });
            g.Tick(TICK);
            return a.viewLag;
        }
        Assert.Equal(80, Lag(g.time + TICK - 80), 6);
        Assert.Equal(C.REWIND_MAX_MS, Lag(g.time - 5000));
        Assert.Equal(0, Lag(g.time + 5000)); // 앞선 시각
        Assert.Equal(0, Lag(null));
        Assert.Equal(0, Lag(double.NaN));
    }

    [Fact]
    public void Track_interpolates_between_ticks()
    {
        var (g, a, t) = Duel("ninja", "builder");
        a.viewLag = 50;
        for (int i = 0; i < 8; i++)
        {
            t.x += 0.3;
            g.Tick(TICK);
        }
        Assert.Equal(t.x - 0.3 * 50 / TICK, g.SeenPos(a, t).x, 6);
    }

    // ---------- 카드 배율 (Mods) ----------
    [Fact]
    public void Mods_scale_knockback_reach_recovery_and_movement()
    {
        double Power(Action<Player, Player> set)
        {
            var (g, a, t) = Duel("ninja", "builder");
            set(a, t);
            NinjaAirFinish(g, a, t, 0);
            return t.kbx;
        }
        double p0 = Power((_, _) => { });
        Assert.Equal(p0, Power((a, t) => a.mods = t.mods = new Mods()), 12);
        Assert.Equal(p0 * 1.35, Power((a, _) => a.mods = new Mods { kbDealt = 1.35 }), 9);
        Assert.Equal(p0 * 0.6, Power((_, t) => t.mods = new Mods { kbTaken = 0.6 }), 9);
        // 고정 넉백 중간 타에는 안 곱함
        var (g1, a1, t1) = Duel("ninja", "builder");
        a1.mods = new Mods { kbDealt = 3 };
        Basic(g1, 1);
        Assert.Equal(0.8, t1.kbx, 9);

        bool Hits(double dist, double reach, double taken)
        {
            var (g, a, t) = Duel("tank", "builder");
            (a.mods, t.mods) = (new Mods { reach = reach }, new Mods { reachTaken = taken });
            Place(t, 3 + dist, 9.5);
            (a.grounded, a.z, a.vz) = (false, 0.2, 3); // 공중 평타: 앞으로 안 나감
            Basic(g, 1);
            return t.damage > 0;
        }
        double r = C.PUSH_RANGE;
        Assert.True(Hits(r - 0.05, 0, 0));
        Assert.False(Hits(r + 0.3, 0, 0));
        Assert.True(Hits(r + 0.3, 0.4, 0));
        Assert.False(Hits(r - 0.3, 0, -0.35));

        var (g2, a2, _) = Duel("ninja", "builder");
        a2.mods = new Mods { rec = 2, walk = 1.25, dash = 1.2, dashCd = 0.5, jump = 1.2, airJumps = 0, airDashes = 3 };
        Act(g2, 1, "push");
        Assert.Equal(60 + 150 * 2, a2.pushReadyAt - g2.time, 9);
        Act(g2, 1, "dash");
        Assert.Equal(C.DASH_SPEED * 1.2, a2.kbx, 9);
        Assert.Equal(C.DASH_COOLDOWN_MS * 0.5, a2.dashReadyAt - g2.time, 9);
        (a2.kbx, a2.input.fwd, a2.yaw) = (0, 1, Math.PI);
        double x0 = a2.x;
        g2.Tick(TICK);
        Assert.Equal(C.MOVE_SPEED * 1.25 * TICK / 1000, x0 - a2.x, 9);
        Assert.Equal((0.0, 3.0), (a2.airJumps, a2.airDashes));
        a2.input.jump = true;
        g2.Tick(TICK);
        Assert.Equal(C.JUMP_SPEED * 1.2 - C.GRAVITY * TICK / 1000, a2.vz, 9);
    }

    // ---------- 옥상 바닥 ----------
    [Fact]
    public void Edge_removes_floor_and_auto_blocks_stay_off_the_rail_row()
    {
        var g = new Game(null, characters: true, comic: true) { rng = new Mulberry32(2).AsFunc() };
        for (int i = 1; i <= 4; i++) g.AddPlayer(i);
        g.StartRound();
        Assert.Equal((14, 1), (g.W, g.PlayMargin()));
        for (int k = 0; k < 2; k++)
        {
            g.edge = k * 3;
            int m = g.PlayMargin();
            Assert.Equal(k == 0, g.SolidAt(0, 5, -1));
            Assert.Equal(k == 0, g.InXY(2, 7));
            Assert.True(g.InXY(3, 7));
            for (int i = 0; i < 60; i++)
            {
                var pc = g.SpawnAuto();
                if (pc == null) break;
                foreach (var c in g.PieceWorldCells(pc)) Assert.True(c[0] >= m && c[0] < g.W - m && c[1] >= m && c[1] < g.D - m, $"edge {g.edge}: ({c[0]},{c[1]})");
                pc.pz = pc.landZ;
                g.LandPiece(pc);
            }
        }
        g.edge = 7; // 안쪽이 없어도 예외 없이
        Assert.Null(g.SpawnAuto());
    }

    [Fact]
    public void Full_inner_layer_clears_without_touching_the_rails()
    {
        var g = new Game(null, characters: true, comic: true) { rng = () => 0.5 };
        g.AddPlayer(1);
        g.AddPlayer(2);
        g.StartRound();
        for (int i = 0; i < g.W; i++) for (int z = 0; z < 2; z++) g.grid[g.Idx(i, 0, z)] = Pieces.CELL.TERRAIN;
        for (int x = 1; x < g.W - 1; x++) for (int y = 1; y < g.D - 1; y++) g.grid[g.Idx(x, y, 0)] = 1;
        g.grid[g.Idx(4, 4, 1)] = 2;
        var p = g.players[1];
        Place(p, 5.5, 5.5, 0, 1);
        var q = g.players[2];
        Place(q, 3.5, 0.5, 0, 2); // 난간 위
        g.ClearLayers();
        Assert.Equal((0.0, 2.0), (p.z, q.z));
        Assert.Equal(2, g.grid[g.Idx(4, 4, 0)]);
        Assert.Equal((0, 2), (g.ColumnTop(5, 5), g.ColumnTop(3, 0)));
    }

    [Fact]
    public void No_lava_and_faster_ghost_drops()
    {
        var g = new Game(null, characters: true, comic: true) { rng = new Mulberry32(2).AsFunc() };
        for (int i = 1; i <= 3; i++) g.AddPlayer(i);
        g.StartRound();
        for (int i = 0; i < g.grid.Length / 2; i++) g.grid[i] = Pieces.CELL.TERRAIN; // 잔뜩 쌓여도
        g.UpdateLava(TICK);
        g.UpdateLava(TICK);
        Assert.False(g.lava.active);
        Array.Clear(g.grid);
        g.Kill(g.players[3], "fall");
        Assert.NotNull(g.GhostDrop(3, 5, 5));
        Assert.Equal(C.COMIC_GHOST_CD_MS, g.GhostCd(g.players[3]));
    }

    // 봇 4명 매치가 표지까지. 바깥 줄이 무너지는 시간표 (design.md: 4명 22초부터 5초마다 한 줄) 를 여기서 edge 로 흉내 냄 —
    // 만화 판엔 용암이 없어서 이게 없으면 블록이 천장까지 쌓인 우물에 둘이 갇혀 판이 안 끝날 수 있음 (무너뜨리기는 CxTick 이 할 일)
    [Fact]
    public void Bot_match_reaches_the_cover_when_the_edge_collapses()
    {
        const double FIRST = 22000, STEP = 5000;
        var g = new Game(null, characters: true, countdownMs: C.ROUND_COUNTDOWN_MS, comic: true) { rng = new Mulberry32(21).AsFunc(), matchRng = new Mulberry32(22).AsFunc() };
        for (int i = 0; i < 4; i++) g.AddBot();
        Assert.True(g.StartMatch());
        double limit = 60 * 60 * 1000;
        while (g.match != null && g.match.stage != "cover" && g.time < limit)
        {
            double over = g.time - g.roundStartTime - FIRST;
            if (g.phase == "playing" && over >= 0) g.edge = Math.Max(g.edge, 1 + (int)(over / STEP));
            g.Tick(TICK);
            if (g.phase == "playing") Assert.True(g.time - g.roundStartTime < FIRST + STEP * (g.W / 2 + 2), "바닥이 다 없어졌는데 판이 안 끝남");
        }
        Assert.Equal("cover", g.match?.stage);
        Assert.Equal(5, g.players[g.match!.winner!.Value].wins);
        Assert.All(g.Players(), p => Assert.True(double.IsFinite(p.x) && double.IsFinite(p.y) && double.IsFinite(p.z)));
    }
}
