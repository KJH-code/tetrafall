using Tetrafall.Core;
using Tetrafall.Core.Js;
using static Tetrafall.Tests.CharKit;
using static Tetrafall.Tests.SubwayTests;

namespace Tetrafall.Tests;

// 네 캐릭터 × 세 맵 밸런스 (S3): 봇이 헛되게 쓰던 것과 작은 표본의 매치 표. 큰 표는 godot/server/README.md '만화 판 밸런스 기준'
public class CrewBalanceTests
{
    const int TRIES = 20;

    // 사람 (서 있기만) enemies 명과 봇 하나. 블록은 안 떨어짐
    static (Game g, Player bot) BotVs(string map, string ch, int enemies, uint seed)
    {
        var g = new Game(null, characters: true, comic: true) { rng = new Mulberry32(seed).AsFunc(), matchRng = new Mulberry32(seed + 1).AsFunc() };
        for (int i = 1; i <= enemies; i++) g.AddPlayer(i);
        var bot = g.AddBot()!;
        g.SetChar(bot.id, ch);
        Assert.True(g.SetMap(map));
        Assert.True(g.StartRound());
        Assert.Equal(map, g.mapId);
        g.nextSpawnAt = double.PositiveInfinity;
        bot.skillReadyAt = double.PositiveInfinity;
        g.DrainEvents();
        return (g, bot);
    }

    // 공사장 꼭대기에서 블록이 내려오면: 곧 잠길 낮은 칸이라도 내려가 피함 (예전에는 갈 곳이 없다고 서서 깔림)
    [Theory]
    [InlineData(11500)] // 곧 꼭대기만 남을 때
    [InlineData(16000)] // 꼭대기만 남은 뒤
    public void Site_bot_would_rather_wade_than_be_crushed(double after)
    {
        int alive = 0;
        double at = C.SITE_FIRST_MS + after;
        for (uint i = 0; i < TRIES; i++)
        {
            var (g, bot) = BotVs("site", "tank", 2, 900 + i);
            int c = g.W / 2;
            foreach (var p in g.Players()) p.iframeUntil = double.PositiveInfinity;
            for (int k = 0; At(g) < at; k++)
            {
                foreach (var p in g.Players()) Place(p, p == bot ? c + (k % 8 < 4 ? 0.3 : 0) : p.id == 1 ? 1.5 : 10.5, p == bot ? c : 1.5, 0, p == bot ? g.ColumnTop(c, c) : 8); // 가만히 두면 봇이 끼인 줄 알고 뛰어오름
                g.Tick(TICK);
            }
            foreach (var p in g.Players()) if (p != bot) Place(p, p.id == 1 ? 0.5 : g.W - 0.5, 0.5, 0, 8); // 멀리 벽 위: 싸우러 안 옴
            g.AddPiece(g.MakePiece("O", 0, c - 1, c - 1, 9), f => // 꼭대기 네 칸을 다 덮음
            {
                f.phase = "falling";
                f.stepMs = 330;
                f.nextStepAt = g.time + 330;
            });
            Run(g, 2600);
            if (bot.alive) alive++;
        }
        Assert.True(alive >= TRIES * 0.8, $"산 봇 {alive}/{TRIES}");
    }

    // 갈고리 봇: 등 뒤가 종이 울린 선로면 넘겨 던지고, 전철이 멀면 (그 자리가 그냥 바닥이면) 거의 안 넘김
    [Fact]
    public void Hook_bot_throws_onto_a_ringing_track()
    {
        int Overs(double at)
        {
            int n = 0;
            for (uint i = 0; i < TRIES; i++)
            {
                var (g, bot) = BotVs("subway", "hook", 3, 700 + i);
                bot.ult = 0;
                double x = g.lanes[^1][1] + 2.5, z = g.ColumnTop((int)x, 5); // 넘기면 (OVER_BACK 3.5칸) 선로 한가운데
                void Stand(double off)
                {
                    Place(bot, x + off, 5.5, 0, z);
                    Place(g.players[1], x + 1.8, 5.5, Math.PI, z);
                    foreach (int k in new[] { 2, 3 }) Place(g.players[k], 1.5, 12.5, 0, z);
                }
                for (int k = 0; At(g) < at; k++)
                {
                    Stand(k % 8 < 4 ? 0.3 : 0); // 가만히 두면 봇이 끼인 줄 알고 뛰어오름
                    g.Tick(TICK);
                }
                Stand(0);
                Assert.True(g.TrainLeft() > 0);
                g.DrainEvents();
                bot.skillReadyAt = 0;
                Run(g, 250);
                if (Events(g).Has("skillWindup")) n++;
            }
            return n;
        }
        int ring = Overs(C.SUB_FIRST_MS - C.SUB_WARN_MS + 300), far = Overs(1500);
        Assert.True(ring >= TRIES * 0.8 && far <= TRIES * 0.5, $"종이 울렸을 때 {ring}/{TRIES}, 멀 때 {far}/{TRIES}");
    }

    // 건축가 봇: 가까운 한 명보다 여럿이 모인 쪽으로 집을 세움
    [Fact]
    public void Builder_bot_drops_the_house_on_the_crowd()
    {
        int crowd = 0;
        for (uint i = 0; i < TRIES; i++)
        {
            var (g, bot) = BotVs("roof", "builder", 3, 800 + i);
            Place(bot, 7.5, 7.5);
            Place(g.players[1], 5.6, 7.5);
            Place(g.players[2], 7.2, 10.5);
            Place(g.players[3], 8.0, 11.5);
            bot.ult = g.UltMax(bot);
            for (int k = 0; k < 9 && g.facades.Count == 0; k++) g.Tick(TICK);
            if (g.facades.Count > 0 && (g.facades[0].ax, g.facades[0].ay) == (0, 1)) crowd++;
        }
        Assert.True(crowd >= TRIES * 0.8, $"모인 쪽으로 {crowd}/{TRIES}");
    }

    // 화분 배달: 뚫어뻥으로 넘긴 사람에게도 감
    [Fact]
    public void Plant_card_follows_the_hook()
    {
        var (g, bot) = BotVs("roof", "hook", 2, 5);
        var (a, t) = (g.players[1], g.players[2]);
        a.@char = "hook";
        foreach (var p in g.Players()) p.iframeUntil = p.shieldUntil = 0;
        Place(bot, 1.5, 12.5);
        bot.stunUntil = double.PositiveInfinity;
        Place(a, 6.5, 7.5);
        Place(t, 8.5, 7.5);
        g.GiveCard(a, "plant", false);
        Skill(g, 1);
        Assert.Equal((C.OVER_DMG, "hook"), (t.damage, t.lastHit!.kind));
        Run(g, C.CARD_PLANT_DELAY_MS + C.CARD_PLANT_WAIT_MS + 100);
        Assert.True(Events(g).Has("cardUse", e => e.Str("card") == "plant" && e.Num("with") == 2));
    }

    // 작은 표본 매치 (시드를 고정해 늘 같은 판): 다 끝나고, 늘 승자가 있고, 맵마다 이기는 법이 다름. 캐릭터 폭은 이만한 표본에 맞게 넓게 봄
    [Fact]
    public void Every_map_ends_its_own_way()
    {
        var o = Sim.BotSim.ParseArgs(new[] { "--match", "on", "--rounds", "30", "--players", "2,4,8", "--no-log", "--seed", "31" });
        o.workers = 4;
        var s = Sim.MatchSim.Summarize(Sim.MatchSim.RunParallel(Sim.MatchSim.Plan(o), o));
        Assert.Equal((0, 0), (s.Timeouts, s.byN.Values.Sum(r => r.draws)));
        foreach (var (map, cause) in new[] { ("roof", "fall"), ("subway", "train"), ("site", "mud") })
        {
            var n = s.byN.Values.SelectMany(r => r.maps[map].causes).GroupBy(c => c.Key).ToDictionary(c => c.Key, c => (double)c.Sum(q => q.Value));
            double all = n.Values.Sum();
            Assert.Equal(cause, n.MaxBy(c => c.Value).Key);
            Assert.True(n[cause] / all < 0.75, $"{map} {cause} {n[cause] / all:P0}");
        }
        foreach (var c in C.COMIC_CHARS)
        {
            double wins = s.byN.Values.Sum(r => r.chars[c].wins), expect = s.byN.Values.Sum(r => r.chars[c].expect);
            Assert.InRange(wins / expect, 0.75, 1.25);
        }
        Assert.All(s.byN.Values, r => Assert.InRange(r.maxRoundMs, 0, 150000));
    }
}
