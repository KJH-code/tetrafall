using System.Text.Json;
using Tetrafall.Core;
using Tetrafall.Core.Js;
using static Tetrafall.Tests.CharKit;

namespace Tetrafall.Tests;

// 카드 12장 효과 (Game.CardFx.cs). 카드마다 '있으면 달라짐·없으면 그대로' 와 2단 값, 횟수, 끝없이 안 이어짐, 무작위 조합
public class CardTests
{
    // 넓은 판 가운데에 둘 (탱크·건축가 = 받는 넉백 배율 1), 서로 1칸
    static (Game g, Player a, Player t) Duel(string attacker = "tank", string target = "builder", int n = 2)
    {
        var g = new Game(null, characters: true, comic: true) { rng = () => 0.5 };
        for (int i = 0; i < n; i++) g.AddPlayer(i + 1);
        g.StartRound();
        g.nextSpawnAt = double.PositiveInfinity;
        g.SetFieldSize(19); // 난간·소품 없는 평지
        var (a, t) = (g.players[1], g.players[2]);
        (a.@char, t.@char) = (attacker, target);
        Place(a, 9, 9.5);
        Place(t, 10, 9.5);
        for (int i = 3; i <= n; i++) Place(g.players[i], 2 + i, 2);
        g.DrainEvents();
        return (g, a, t);
    }

    static void Give(Game g, Player p, string id, int lv = 1)
    {
        for (int i = 0; i < lv; i++) g.GiveCard(p, id, false);
    }

    // 날리기 한 방 (배율 넉백 10) 의 옆 속도
    static double Launch(Game g, Player a, Player t, double damage = 0)
    {
        t.damage = damage;
        Assert.True(g.ApplyKnockback(t, 1, 0, 10, 2, 300, 5, new Src(a.id, "charge")));
        return t.kbx;
    }

    static readonly double BASE = 10 * C.DAMAGE_KB_BASE;

    // ---------- 배율 카드 ----------
    [Theory]
    [InlineData(0, 1, 0, 1)]
    [InlineData(1, 1.35, 0.4, 1.15)]
    [InlineData(2, 1.7, 0.6, 1.2)]
    public void Fist_hits_harder_and_longer(int lv, double kb, double reach, double rec)
    {
        var (g, a, t) = Duel();
        Give(g, a, "fist", lv);
        Assert.Equal(BASE * kb, Launch(g, a, t), 9);
        foreach (var (d, want) in new[] { (C.PUSH_RANGE + reach - 0.05, true), (C.PUSH_RANGE + reach + 0.05, false) })
        {
            (g, a, t) = Duel();
            Give(g, a, "fist", lv);
            Place(t, 9 + 0.4 + d, 9.5); // 1타는 앞으로 0.4칸 나가며 침
            Act(g, 1, "push");
            double from = g.time;
            var def = a.atk!.def;
            Assert.Equal(def.windup + def.rec * rec, a.pushReadyAt - from, 9);
            Run(g, 200);
            Assert.Equal(want, t.damage > 0);
        }
        // 연타 중간 타 (고정 넉백) 에는 안 붙음
        (g, a, t) = Duel();
        Give(g, a, "fist", lv);
        g.ApplyKnockback(t, 1, 0, 1.5, 2, 300, 5, new Src(1, "push"), false, new KbOpts(true, false, false));
        Assert.Equal(1.5, t.kbx, 9);
    }

    [Theory]
    [InlineData(0, 1, 1, 0, 1)]
    [InlineData(1, 1.25, 0.6, -0.45, 1.05)]
    [InlineData(2, 1.4, 0.45, -0.6, 1.1)]
    public void Bean_is_quick_and_hard_to_reach_but_light(int lv, double walk, double cd, double reach, double taken)
    {
        var (g, a, t) = Duel();
        Give(g, t, "bean", lv);
        Assert.Equal(walk, g.WalkMult(t), 9);
        Assert.Equal(C.DASH_COOLDOWN_MS * cd, Game.DashCdMs(t), 9);
        Assert.Equal(BASE * taken, Launch(g, a, t), 9);
        foreach (var (d, want) in new[] { (C.PUSH_RANGE + reach - 0.05, true), (C.PUSH_RANGE + reach + 0.05, false) })
        {
            (g, a, t) = Duel();
            Give(g, t, "bean", lv);
            Place(t, 9 + 0.4 + d, 9.5);
            Basic(g, 1);
            Assert.Equal(want, t.damage > 0);
        }
    }

    [Theory]
    [InlineData(0, 7.5, 0, 0)]
    [InlineData(1, 10, 1.6, 5)]
    [InlineData(2, 11.5, 2.4, 8)]
    public void Spring_jumps_high_and_stomps(int lv, double jump, double r, double dmg)
    {
        var (g, a, t) = Duel();
        Give(g, a, "spring", lv);
        Act(g, 1, "jump");
        g.Tick(TICK);
        Assert.Equal(jump - C.GRAVITY * TICK / 1000, a.vz, 9);
        double top = 0;
        for (int i = 0; i < 60 && !(a.grounded && i > 3); i++)
        {
            g.Tick(TICK);
            top = Math.Max(top, a.z);
        }
        Assert.InRange(top, jump * jump / 40 - 0.25, jump * jump / 40);
        var ev = Events(g);
        Assert.Equal(lv > 0, ev.Has("stomp")); // 높이 뛰면 내려올 때 9 를 넘음
        Assert.Equal(dmg, t.damage);
        if (lv == 0) return;
        Assert.Equal(r, ev.Find("stomp")!.Value.Num("r"));
        Assert.True(t.kbx > 0 && t.lastHit!.kind == "stomp");
        // 반경 밖은 그대로, 0.5초에 한 번
        (g, a, t) = Duel();
        Give(g, a, "spring", lv);
        Place(t, 9 + r + 0.05, 9.5);
        for (int i = 0; i < 2; i++)
        {
            (a.z, a.vz, a.grounded) = (0.1, -12, false);
            g.Tick(TICK);
        }
        Assert.Single(Events(g), e => e.IsType("stomp"));
        Assert.Equal(0, t.damage);
        // 살살 내려앉으면 안 밟음
        Run(g, 600);
        (a.z, a.vz, a.grounded) = (0.1, -8, false);
        g.Tick(TICK);
        Assert.False(Events(g).Has("stomp"));
    }

    [Theory]
    [InlineData(0, 1, 1, 1)]
    [InlineData(1, 0.35, 0.95, 0)]
    [InlineData(2, 0.2, 0.9, 0)]
    public void Weight_barely_flies(int lv, double taken, double walk, double airJumps)
    {
        var (g, a, t) = Duel();
        Give(g, t, "weight", lv);
        Assert.Equal((airJumps, airJumps), (Game.AirJumpsMax(t), t.airJumps));
        Assert.Equal(walk, g.WalkMult(t), 9);
        Assert.Equal(BASE * taken, Launch(g, a, t), 9);
    }

    [Theory]
    [InlineData(0, 1500, 1, 1, 0, 0)]
    [InlineData(1, 700, 2, 1.2, 1.4, 5)]
    [InlineData(2, 450, 3, 1.35, 1.9, 8)]
    public void Fart_dash_blows_away_whoever_is_behind(int lv, double cd, double air, double speed, double r, double dmg)
    {
        var (g, a, t) = Duel();
        Give(g, a, "fart", lv);
        Assert.Equal((cd, air), (Math.Round(Game.DashCdMs(a), 6), Game.AirDashesMax(a)));
        a.yaw = Math.PI; // 등 뒤에 t
        Act(g, 1, "dash");
        Assert.Equal(-C.DASH_SPEED * speed, a.kbx, 6);
        var ev = Events(g);
        Assert.Equal(lv > 0, ev.Has("fart"));
        Assert.Equal(dmg, t.damage);
        if (lv == 0) return;
        var e = ev.Find("fart")!.Value;
        Assert.Equal((9 + C.CARD_FART_BACK, 9.5, r), (Math.Round(e.Num("x"), 6), Math.Round(e.Num("y"), 6), e.Num("r")));
        Assert.True(t.kbx > 0 && t.vz == C.CARD_FART_UP && t.lastHit!.kind == "fart");
        // 앞에 있으면 그대로
        (g, a, t) = Duel();
        Give(g, a, "fart", lv);
        Place(t, 9 + r - C.CARD_FART_BACK + 0.05, 9.5);
        a.yaw = 0;
        Act(g, 1, "dash");
        Assert.Equal(0, t.damage);
    }

    [Theory]
    [InlineData(0, 1)]
    [InlineData(1, 1.35)]
    [InlineData(2, 1.7)]
    public void Magnet_throws_behind_me(int lv, double kb)
    {
        var (g, a, t) = Duel();
        Give(g, a, "magnet", lv);
        double v = Launch(g, a, t);
        Assert.Equal(lv > 0 ? -BASE * kb : BASE, v, 9);
        Run(g, 900);
        Assert.Equal(lv > 0, t.x < a.x);
    }

    // ---------- 횟수 카드 ----------
    [Theory]
    [InlineData(0)]
    [InlineData(1)]
    [InlineData(2)]
    public void Duck_bounces_back_a_limited_number_of_times(int uses)
    {
        var (g, a, t) = Duel();
        if (uses > 0) Give(g, t, "duck", uses);
        for (int i = 0; i < uses; i++)
        {
            Assert.Equal(uses - i, t.cards[0].left);
            Place(t, 19.6, 9.5, 0, -1.4);
            (t.grounded, t.vz, t.kbx, t.airJumps, t.airDashes, t.stunUntil) = (false, -6, 6, 0, 0, g.time + 900);
            g.Tick(TICK);
            Assert.Equal((C.CARD_DUCK_UP, -C.CARD_DUCK_IN, 1.0, 1.0, 0.0), (t.vz, t.kbx, t.airJumps, t.airDashes, t.stunUntil));
            Assert.True(Events(g).Has("cardUse", e => e.Str("card") == "duck" && e.Num("who") == 2));
            for (int k = 0; k < 90 && !t.grounded; k++) g.Tick(TICK);
            Assert.True(t.alive && t.grounded && t.x < 19); // 가만히 있어도 바로 옆에서는 다시 올라섬
        }
        Place(t, 21, 9.5, 0, -1.4);
        (t.grounded, t.vz) = (false, -6);
        Run(g, 1000);
        Assert.Equal((false, uses), (t.alive, uses == 0 ? 0 : uses - t.cards[0].left));
    }

    static Piece DropOn(Game g, Player p)
    {
        var pc = new Piece { shape = "O", cells = new[] { new[] { 0, 0 }, new[] { 1, 0 }, new[] { 0, 1 }, new[] { 1, 1 } }, px = (int)p.x, py = (int)p.y, pz = 3, landZ = 0, fits = true };
        g.AddPiece(pc, q => (q.phase, q.stepMs, q.nextStepAt) = ("falling", 60, g.time));
        return pc;
    }

    [Theory]
    [InlineData(0, 0, 0)]
    [InlineData(1, 2, 2)]
    [InlineData(2, 4, 2.6)]
    public void Pot_blocks_crushing_a_limited_number_of_times(int lv, int uses, double r)
    {
        var (g, a, t) = Duel("tank", "tank", 3);
        Give(g, t, "pot", lv);
        for (int i = 0; i < uses; i++)
        {
            Place(t, 10.5, 9.5);
            Place(a, 10.5 + r - 0.05, 9.5);
            (a.iframeUntil, a.comboHits, a.damage, t.ult) = (0, 0, 0, 0);
            var pc = DropOn(g, t);
            for (int k = 0; k < 20 && g.pieces.Count > 0; k++) g.Tick(TICK);
            Assert.True(t.alive && g.pieces.Count == 0 && g.ColumnTop(10, 9) == 0); // 산산조각: 격자에 안 남음
            Assert.Equal((uses - i - 1, C.CARD_POT_ULT + C.CARD_POT_DMG * C.ULT_PER_DAMAGE), (t.cards[0].left, t.ult));
            Assert.Equal(C.CARD_POT_DMG, a.damage);
            Assert.True(a.kbx > 0 && a.lastHit!.kind == "pot");
            Assert.True(Events(g).Has("cardUse", e => e.Str("card") == "pot"));
            Run(g, 1500);
        }
        Place(t, 10.5, 9.5);
        DropOn(g, t);
        Run(g, 600);
        Assert.Equal((false, "crush"), (t.alive, t.deathCause));
    }

    [Theory]
    [InlineData(0)]
    [InlineData(1)]
    [InlineData(2)]
    public void Swap_trades_places_with_the_hitter(int uses)
    {
        var (g, a, t) = Duel("tank", "builder", 3);
        if (uses > 0) Give(g, t, "swap", uses);
        void Fall(double ago)
        {
            Place(a, 9, 9.5);
            Place(t, 21, 9.5, 0, -1.45);
            (t.grounded, t.vz, t.lastHit, t.hitAt) = (false, -6, new LastHit { by = 1, kind = "push", name = a.name }, g.time - ago);
            g.Tick(TICK);
        }
        for (int i = 0; i < uses; i++)
        {
            Fall(1000);
            Assert.Equal((9.0, 19 + C.CARD_SWAP_OUT), (t.x, a.x)); // 상대는 지붕 바로 밖으로 당겨짐
            Assert.Equal((C.CARD_SWAP_Z, 0.0, 1, false), (a.z, a.vz, a.airJumps, a.grounded)); // 돌아올 틈
            Assert.True(t.z >= 0 && t.vz <= 0);
            Assert.Equal((C.CARD_SWAP_DIZZY_MS, C.CARD_SWAP_DMG * (i + 1)), (Math.Round(t.stunUntil - g.time, 6), t.damage)); // 쓴 사람도 값을 치름
            Assert.Equal((uses - i - 1, 2, "swap"), (t.cards[0].left, a.lastHit!.by, a.lastHit.kind));
            Assert.True(Events(g).Has("cardUse", e => e.Str("card") == "swap" && e.Num("with") == 1));
        }
        if (uses > 0)
        {
            Run(g, 1000);
            Assert.Equal((false, 2), (a.alive, g.lastDeath!.by)); // 바뀐 사람이 떨어지면 내 킬
            return;
        }
        Fall(1000);
        Assert.Equal(21, t.x);
    }

    [Fact]
    public void Swap_needs_a_recent_living_hitter()
    {
        foreach (string why in new[] { "old", "dead", "none" })
        {
            var (g, a, t) = Duel("tank", "builder", 3);
            Give(g, t, "swap");
            Place(t, 21, 9.5, 0, -1.45);
            t.grounded = false;
            if (why != "none") (t.lastHit, t.hitAt) = (new LastHit { by = 1, kind = "push", name = a.name }, g.time - (why == "old" ? C.CARD_SWAP_HIT_MS + 1 : 0));
            if (why == "dead") a.alive = false;
            g.Tick(TICK);
            Assert.Equal((21.0, 1), (t.x, t.cards[0].left));
        }
    }

    // 맞은 뒤 땅을 밟기 전이면 얼마나 오래 떠 있어도 됨 (풍선에 매달려 천천히 떨어짐). 한 번이라도 밟으면 그때부터는 2초
    [Fact]
    public void Swap_works_however_slowly_the_victim_falls()
    {
        foreach (bool touched in new[] { false, true })
        {
            var (g, a, t) = Duel("tank", "builder", 3);
            Give(g, t, "swap");
            Give(g, a, "balloon", 2);
            Place(t, 17, 9.5);
            for (int i = 0; i < 3; i++) g.ApplyKnockback(t, 1, 0, 3, 3, 300, 1, new Src(1, "push"), false, new KbOpts(true, false, true));
            Assert.True(g.ApplyKnockback(t, 1, 0, 14, 4, 300, 5, new Src(1, "charge")));
            double hit = g.time;
            while (t.x < 19.5) g.Tick(TICK);
            if (touched)
            {
                Place(t, 15, 9.5);
                g.Tick(TICK);
                Assert.True(t.grounded);
            }
            Place(t, 20.5, 9.5, 0, t.z);
            t.grounded = false;
            for (int i = 0; i < 400 && t.alive && t.x > 19; i++)
            {
                if (g.time - hit < C.CARD_SWAP_HIT_MS) t.z = Math.Max(t.z, 0.5); // 2초를 넘겨 떠 있음
                g.Tick(TICK);
            }
            Assert.True(g.time - hit > C.CARD_SWAP_HIT_MS);
            Assert.Equal((!touched, !touched ? 0 : 1), (t.alive, t.cards[0].left));
        }
    }

    // 때린 사람도 같이 떨어지는 중이면 안 바꾸고 횟수도 안 씀 (오리 튜브 차례). 그 사람이 지붕으로 돌아오면 그때 바꿈
    [Fact]
    public void Swap_waits_while_the_hitter_is_falling_too()
    {
        foreach (bool duck in new[] { false, true })
        {
            var (g, a, t) = Duel("tank", "builder", 3);
            Give(g, t, "swap");
            if (duck) Give(g, t, "duck");
            Place(a, -3, 7, 0, -2);
            Place(t, -2, 5, 0, -1.55);
            a.grounded = t.grounded = false;
            (t.lastHit, t.hitAt) = (new LastHit { by = 1, kind = "push", name = a.name }, g.time);
            g.Tick(TICK);
            Assert.Equal((-2.0, 1), (t.x, t.cards[0].left));
            Assert.Equal((duck, duck ? 0 : 1), (t.vz > 0, t.cards[^1].left));
            if (duck) continue;
            Place(a, 9, 9.5);
            g.Tick(TICK);
            Assert.Equal((9.0, -C.CARD_SWAP_OUT, 0), (t.x, a.x, t.cards[0].left));
        }
    }

    // 둘 다 바꿔치기 2단: 서로 바꾸다가 횟수가 다하면 끝. 바꿔치기가 오리 튜브보다 먼저
    [Fact]
    public void Swap_wars_end_and_swap_goes_before_duck()
    {
        var (g, a, t) = Duel("tank", "builder", 3);
        Give(g, a, "swap", 2);
        Give(g, t, "swap", 2);
        Give(g, t, "duck");
        Place(t, 21, 9.5, 0, -1.45);
        (t.grounded, t.vz, t.lastHit, t.hitAt) = (false, -6, new LastHit { by = 1, kind = "push", name = a.name }, g.time);
        int swaps = 0, ducks = 0;
        for (int i = 0; i < 200; i++)
        {
            g.Tick(TICK);
            foreach (var e in Events(g))
            {
                if (e.IsType("cardUse", "swap")) swaps++;
                if (e.IsType("cardUse", "duck"))
                {
                    ducks++;
                    Assert.Equal(4, swaps);
                }
            }
        }
        Assert.Equal((4, 1), (swaps, ducks));
        Assert.All(a.cards.Concat(t.cards), c => Assert.Equal(0, c.left));
    }

    // 판마다 다시 참
    [Fact]
    public void Uses_refill_every_round()
    {
        var g = new Game(null, characters: true, comic: true) { rng = () => 0.5 };
        g.AddPlayer(1);
        g.AddPlayer(2);
        g.StartRound();
        var p = g.players[1];
        foreach (var id in new[] { "duck", "pot", "swap", "fist" }) Give(g, p, id);
        Assert.Equal(new[] { 1, 2, 1, -1 }, p.cards.Select(c => c.left));
        foreach (var c in p.cards) if (c.left > 0) c.left = 0;
        g.Kill(g.players[2], "fall");
        g.CheckRoundEnd();
        g.StartRound();
        Assert.Equal(new[] { 1, 2, 1, -1 }, p.cards.Select(c => c.left));
        Give(g, p, "pot");
        Assert.Equal(4, p.cards[1].left);
    }

    // ---------- 메아리 ----------
    [Theory]
    [InlineData(0, 0, 0)]
    [InlineData(1, 1, 0.7)]
    [InlineData(2, 2, 1)]
    public void Echo_repeats_the_punch_and_never_echoes_itself(int lv, int times, double k)
    {
        var (g, a, t) = Duel();
        Give(g, a, "echo", lv);
        a.@char = "tank";
        t.damage = 0;
        Act(g, 1, "push");
        var def = a.atk!.def;
        Run(g, 200);
        Assert.Equal(U(def.dmg), t.damage);
        double at = a.lastBasic!.at;
        (double x, double y) from = (a.x, a.y);
        Place(a, 3, 3); // 몸이 떠나도 그 자리에서
        var got = new List<(double at, JsonElement e)>();
        double before = t.damage;
        for (int i = 0; i < 90; i++)
        {
            Place(t, from.x + 1, 9.5);
            (t.comboHits, t.iframeUntil) = (0, 0);
            g.Tick(TICK);
            foreach (var e in Events(g)) if (e.IsType("echo")) got.Add((g.time, e));
        }
        Assert.Equal(times, got.Count);
        for (int i = 0; i < times; i++)
        {
            Assert.InRange(got[i].at - at, C.CARD_ECHO_MS[lv - 1][i], C.CARD_ECHO_MS[lv - 1][i] + TICK + 1);
            Assert.Equal((from.x, from.y, 1.0, false), (got[i].e.Num("x"), got[i].e.Num("y"), got[i].e.Num("n"), got[i].e.GetProperty("air").GetBoolean()));
        }
        Assert.Equal(times * JsMath.Round(U(def.dmg) * k), t.damage - before);
        if (times > 0) Assert.Equal(("echo", 1), (t.lastHit!.kind, t.lastHit.by));
    }

    static double U(double? v) => v!.Value;

    // ---------- 풍선 ----------
    [Theory]
    [InlineData(0, 0, 1, 1)]
    [InlineData(1, 3000, 0.5, 1.35)]
    [InlineData(2, 4000, 0.3, 1.65)]
    public void Balloons_lift_the_target(int lv, double ms, double air, double kb)
    {
        var (g, a, t) = Duel();
        Give(g, a, "balloon", lv);
        Assert.Equal(BASE * kb, Launch(g, a, t), 9);
        (g, a, t) = Duel();
        Give(g, a, "balloon", lv);
        var (g0, d0) = g.ComicGravity(t);
        for (int i = 1; i <= 4; i++)
        {
            (t.comboHits, t.iframeUntil) = (0, 0);
            g.ApplyKnockback(t, 1, 0, 1, 1, 100, 1, new Src(1, "push"), false, new KbOpts(true, false, true));
            int n = lv > 0 ? Math.Min(3, i) : 0;
            Assert.Equal(n, t.balloons);
            var (gr, da) = g.ComicGravity(t);
            Assert.Equal((n > 0 ? C.CARD_BALLOON_GRAV[n - 1] : 1) * g0, gr, 9);
            Assert.Equal((n > 0 ? air : 1) * d0, da, 9);
        }
        var bal = JsonDocument.Parse(g.Snapshot()).RootElement.GetProperty("players")[1];
        Assert.Equal(lv > 0 ? 3 : null, bal.NumOr("bal"));
        if (lv == 0) return;
        Assert.Equal(new[] { 1.0, 2, 3, 3 }, Events(g).Where(e => e.IsType("balloon")).Select(e => e.Num("n")));
        Run(g, ms - 100);
        Assert.Equal(3, t.balloons);
        Run(g, 200);
        Assert.Equal(0, t.balloons);
        Assert.True(Events(g).Has("balloon", e => e.Num("n") == 0));
        // 머리를 블록에 박으면 터짐
        (t.balloons, t.balloonUntil) = (2, g.time + 3000);
        Place(t, 10.5, 9.5);
        g.grid[g.Idx(10, 9, 3)] = 2;
        (t.vz, t.grounded) = (9, false);
        Run(g, 400);
        Assert.Equal(0, t.balloons);
    }

    // 재혁 (2026-12-23) '둥실': 중력이 많이 줄어 높이 뜨고, 뜬 동안 버둥거려 방향을 잘 못 틀고, 지붕 밖 아래로 내려가면 펑 터져 뚝 떨어짐
    [Fact]
    public void Balloons_float_flail_and_pop_below_the_roof()
    {
        Assert.Equal(new[] { 0.6, 0.42, 0.3 }, C.CARD_BALLOON_GRAV);

        double Step(int n, bool ground) // 한 틱 앞으로 걷기
        {
            var (g, _, t) = Duel();
            (t.z, t.grounded) = (ground ? t.z : 4, ground);
            (t.balloons, t.balloonUntil, t.balloonAir) = (n, g.time + 3000, 1);
            (t.yaw, t.input.fwd) = (0, 1);
            double x = t.x, mult = g.WalkMult(t);
            g.IntegratePlayer(t, 0.02);
            Assert.Equal(mult * C.MOVE_SPEED * 0.02, t.x - x, 9); // 클라 예측이 받는 sp 와 물리가 같음
            return mult;
        }
        Assert.Equal(1, Step(0, false), 9);
        Assert.Equal(C.CARD_BALLOON_STEER, Step(1, false), 9);
        Assert.Equal(C.CARD_BALLOON_STEER, Step(3, false), 9);
        Assert.Equal(1, Step(3, true), 9); // 땅에 서 있으면 평소대로

        var (g, _, t) = Duel();
        Place(t, -3, 9.5);
        (t.z, t.vz, t.grounded, t.balloons, t.balloonUntil) = (0.5, 0, false, 3, g.time + 3000);
        double slow = g.ComicGravity(t).grav;
        for (int i = 0; i < 200 && t.balloons > 0; i++)
        {
            Assert.True(t.z > C.CARD_BALLOON_POP_Z - 0.5);
            Run(g, 34);
        }
        Assert.Equal(0, t.balloons);
        Assert.True(t.alive && t.z > C.COMIC_VOID_Z);
        Assert.True(Events(g).Has("balloon", e => e.Num("n") == 0));
        Assert.Equal(slow / 0.3, g.ComicGravity(t).grav, 9);
    }

    // ---------- 화분 ----------
    [Theory]
    [InlineData(0, 0)]
    [InlineData(1, 1)]
    [InlineData(2, 3)]
    public void Plant_pots_fall_on_whoever_was_hit_hard(int lv, int pots)
    {
        var (g, a, t) = Duel("tank", "builder", 3);
        Give(g, a, "plant", lv);
        g.ApplyKnockback(t, 1, 0, 1, 1, 100, 1, new Src(1, "push"), false, new KbOpts(true, false, true)); // 잔타에는 안 감
        Run(g, 700);
        Assert.Empty(g.pieces);
        for (int i = 0; i < 2; i++) g.ApplyKnockback(t, 1, 0, 4, 2, 300, 5, new Src(1, "charge")); // CARD_PLANT_CD_MS 에 한 번
        Place(t, 10.5, 9.5);
        t.shieldUntil = double.PositiveInfinity; // 세는 동안 안 깔리게
        double stunEnd = t.stunUntil = g.time + C.CARD_PLANT_DELAY_MS + 300;
        var got = new List<JsonElement>();
        double first = 0;
        for (int i = 0; i < 100; i++)
        {
            g.Tick(TICK);
            got.AddRange(Events(g).Where(e => e.IsType("cardUse", "plant")));
            if (first == 0 && got.Count > 0) first = g.time;
        }
        Assert.Equal(pots, got.Count);
        if (lv > 0) Assert.InRange(first, stunEnd, stunEnd + TICK + 1); // 경직이 풀린 뒤에 → 보고 피할 수 있게
        if (lv == 0) return;
        Assert.Equal((10.5, 9.5, 1.0, 2.0), (got[0].Num("x"), got[0].Num("y"), got[0].Num("who"), got[0].Num("with")));
        Assert.Equal(pots, g.ColumnTop(10, 9)); // 쌓인 칸으로 남음
        Assert.Equal(Pieces.CELL.GHOST_BASE + a.color, g.GridAt(10, 9, 0));
        // 깔리면 내 킬
        Run(g, C.CARD_PLANT_CD_MS);
        Place(t, 14.5, 9.5);
        (t.shieldUntil, t.comboHits, t.iframeUntil) = (0, 0, 0);
        g.ApplyKnockback(t, 1, 0, 0.01, 0, 100, 5, new Src(1, "charge"), true);
        Place(t, 14.5, 9.5);
        for (int i = 0; i < 120 && t.alive; i++) g.Tick(TICK);
        Assert.Equal((false, "crush", 1), (t.alive, t.deathCause, g.lastDeath!.by));
    }

    // 내 화분은 내 머리에선 깨지기만 (맞은 사람을 따라가며 때리다 제 화분에 안 깔림)
    [Fact]
    public void Own_pot_breaks_on_my_head()
    {
        var (g, a, t) = Duel("tank", "builder", 3);
        Give(g, a, "plant");
        g.ApplyKnockback(t, 1, 0, 4, 2, 300, 5, new Src(1, "charge"));
        for (int i = 0; i < 60 && g.pieces.Count == 0; i++) g.Tick(TICK);
        var pc = Assert.Single(g.pieces);
        Place(a, pc.px + 0.5, pc.py + 0.5);
        Place(t, 2, 15);
        Run(g, 1500);
        Assert.True(a.alive && g.pieces.Count == 0 && g.ColumnTop(pc.px, pc.py) == 0);
    }

    // 화분은 자동 블록 수에도 간격에도 안 끼어듦: 떨어지는 중에도 보통 블록이 제때 나오고, 착지하거나 깨져도 다음 블록이 안 밀림
    [Theory]
    [InlineData("land")]
    [InlineData("own")]
    [InlineData("pot")]
    public void Pots_do_not_hold_back_normal_blocks(string end)
    {
        var (g, a, t) = Duel("tank", "builder", 3);
        Give(g, a, "plant", 2);
        if (end == "pot") Give(g, t, "pot", 2);
        g.ApplyKnockback(t, 1, 0, 4, 2, 300, 5, new Src(1, "charge"));
        for (int i = 0; i < 90 && g.pieces.Count < 3; i++)
        {
            Place(t, 12.5, 9.5);
            g.Tick(TICK);
        }
        Assert.Equal(3, g.pieces.Count); // 화분 셋이 떠 있음
        double due = g.time + 2.5 * TICK, later = g.time + 60000;
        g.nextSpawnAt = due;
        while (g.time < due) g.Tick(TICK);
        Assert.Contains(g.pieces, pc => pc.ghostBy == null);
        g.pieces.RemoveAll(pc => pc.ghostBy == null);
        g.nextSpawnAt = later;
        Place(t, end == "pot" ? 12.5 : 2, end == "pot" ? 9.5 : 15);
        if (end == "own") Place(a, 12.5, 9.5);
        g.nextSpawnAt = g.time + 100; // 곧 나올 차례인데 그 사이 화분이 끝남
        double want = g.nextSpawnAt;
        while (g.pieces.Any(pc => pc.ghostBy != null) && g.nextSpawnAt <= want)
        {
            g.nextSpawnAt = want = g.time + 100; // 보통 블록은 안 나오게 붙들어 둠
            g.Tick(TICK);
        }
        Assert.Equal(want, g.nextSpawnAt, 9);
        Assert.DoesNotContain(g.pieces, pc => pc.ghostBy != null);
    }

    // ---------- 뽑기·표 ----------
    [Fact]
    public void Never_offers_a_sixth_kind()
    {
        var own = new List<CardOwn>();
        var rng = new Mulberry32(5).AsFunc();
        for (int i = 0; i < 10; i++) // 다섯 종류 × 2단이면 끝
        {
            var got = Cards.Draw(own, rng);
            Assert.NotEmpty(got);
            if (own.Count == C.CARD_KINDS_MAX) Assert.All(got, c => Assert.Equal(1, Cards.LvOf(own, c.id)));
            var c0 = own.FirstOrDefault(c => c.id == got[0].id);
            if (c0 == null) own.Add(c0 = new CardOwn { id = got[0].id });
            c0.lv++;
        }
        Assert.Equal((5, 10), (own.Count, own.Sum(c => c.lv)));
        Assert.Empty(Cards.Draw(own, rng));
    }

    // 카드가 없거나 배율 없는 카드만 있으면 곱셈 자체를 안 함
    [Fact]
    public void Mods_are_null_without_multiplier_cards()
    {
        var (g, a, _) = Duel();
        foreach (var id in new[] { "duck", "pot", "echo", "plant", "swap" }) Give(g, a, id);
        Assert.Null(a.mods);
        Give(g, a, "fist");
        Assert.NotNull(a.mods);
    }

    // ---------- 무작위 조합 ----------
    // 봇 판에 카드 0~5종을 무작위로 달고 끝까지 (예외·NaN·끝없는 판 없음). 2·4·8명 모두 1000판
    [Theory]
    [InlineData(2, 400)]
    [InlineData(4, 400)]
    [InlineData(8, 200)]
    public void Random_card_rounds_have_no_exception_or_NaN(int n, int rounds)
    {
        var bad = new System.Collections.Concurrent.ConcurrentBag<string>();
        int used = 0;
        Parallel.For(0, rounds, new ParallelOptions { MaxDegreeOfParallelism = 4 }, i =>
        {
            var r = new Mulberry32((uint)(n * 100000 + i));
            var g = new Game(null, characters: true, comic: true) { rng = r.AsFunc() };
            for (int k = 0; k < n; k++) g.AddBot();
            foreach (var p in g.Players()) g.SetChar(p.id, C.COMIC_CHARS[(int)Math.Floor(r.Next() * C.COMIC_CHARS.Length)]);
            foreach (var p in g.Players())
            {
                int kinds = (int)Math.Floor(r.Next() * (C.CARD_KINDS_MAX + 1));
                while (p.cards.Count < kinds) g.GiveCard(p, Cards.Draw(p.cards, r.AsFunc(), 1)[0].id, false);
            }
            Assert.True(g.StartRound());
            try
            {
                for (int k = 0; k < 6000 && g.phase == "playing"; k++)
                {
                    g.Tick(TICK);
                    int uses = g.DrainEvents().Count(e => e.Contains("\"cardUse\""));
                    if (uses > 0) Interlocked.Add(ref used, uses);
                    foreach (var p in g.Players())
                        if (!double.IsFinite(p.x + p.y + p.z + p.vz + p.kbx + p.kby + p.damage + p.ult)) throw new Exception($"NaN {p.name} [{string.Join(",", p.cards.Select(c => c.id))}]");
                    if (k % 60 == 0 && g.Snapshot(true).Contains("NaN")) throw new Exception("스냅샷 NaN");
                }
                if (g.phase != "over") throw new Exception($"200초에도 안 끝남 ({g.phase})");
            }
            catch (Exception e)
            {
                bad.Add($"{n}명 {i}판: {e}");
            }
        });
        Assert.True(bad.IsEmpty, string.Join("\n", bad.Take(3)));
        Assert.True(used > rounds / 4, $"카드가 거의 안 쓰임 ({used})");
    }
}

static class CardEventKit
{
    public static bool IsType(this JsonElement e, string type, string card) => CharKit.IsType(e, type) && e.Str("card") == card;
}
