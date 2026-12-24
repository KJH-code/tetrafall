using System.Text.Json;
using Tetrafall.Core;
using Tetrafall.Core.Js;
using Tetrafall.Trace;
using static Tetrafall.Tests.CharKit;

namespace Tetrafall.Tests;

// 만화 판 봇 (Bot.Comic.cs): 매치를 끝까지, 구멍·무너질 줄·카드를 알고 움직임. 시드를 고정해 늘 같은 판
public class BotComicTests
{
    static Game Bots(uint seed, params string[] chars)
    {
        var r = new Mulberry32(seed);
        var g = new Game(null, characters: true, comic: true) { rng = r.AsFunc(), matchRng = new Mulberry32(seed ^ 77).AsFunc() };
        foreach (var _ in chars) g.AddBot();
        var ps = g.Players().ToList();
        for (int i = 0; i < chars.Length; i++) g.SetChar(ps[i].id, chars[i]);
        return g;
    }

    static void Give(Game g, Player p, string id, int lv)
    {
        for (int i = 0; i < lv; i++) g.GiveCard(p, id, false);
    }

    // 건축가·갈고리 봇이 새 기술을 다 쓰고 맞힘
    [Fact]
    public void Crew_bots_use_every_skill()
    {
        var n = new Dictionary<string, int>();
        for (uint seed = 1; seed <= 12; seed++)
        {
            var g = Bots(seed * 31, "builder", "hook", "hook", "builder");
            Assert.True(g.StartRound());
            for (int k = 0; k < 4500 && g.phase == "playing"; k++)
            {
                g.Tick(TICK);
                foreach (var e in Events(g))
                {
                    string t = e.Str("type")!;
                    if (t is "wallRise" or "slab" or "facade" or "facadeTurn" or "hookOver" or "hookZip" or "hookSwing") n[t] = n.GetValueOrDefault(t) + 1;
                    else if (t == "hit" && e.Str("kind") is "slab" or "swing" or "zip" && e.GetProperty("ok").GetBoolean()) n["hit " + e.Str("kind")] = n.GetValueOrDefault("hit " + e.Str("kind")) + 1;
                }
            }
        }
        foreach (var k in new[] { "wallRise", "slab", "facade", "facadeTurn", "hookOver", "hookZip", "hookSwing", "hit slab", "hit swing" })
            Assert.True(n.GetValueOrDefault(k) >= 5, $"{k} {n.GetValueOrDefault(k)}번 ({string.Join(", ", n.Select(q => $"{q.Key} {q.Value}"))})");
    }

    // 쓰러질 집 앞면 밑에 선 봇은 비켜 섬 (창문 칸이나 자리 밖)
    [Fact]
    public void Bots_walk_out_from_under_a_facade()
    {
        int safe = 0;
        const int TRIES = 20;
        for (int i = 0; i < TRIES; i++)
        {
            var r = new Mulberry32((uint)(500 + i));
            var g = new Game(null, characters: true, comic: true) { rng = r.AsFunc() };
            g.AddPlayer(1);
            g.AddPlayer(2);
            var bot = g.AddBot()!;
            Assert.True(g.StartRound());
            g.nextSpawnAt = double.PositiveInfinity;
            g.SetFieldSize(19);
            g.rails = new byte[2 * (g.W - 1) + 2 * (g.D - 1)];
            g.props.Clear();
            var a = g.players[1];
            (a.@char, bot.@char) = ("builder", "ninja");
            Place(a, 4.5, 9.5);
            Place(g.players[2], 16.5, 2.5);
            Place(bot, 8.5, 8.5 + i % 3);
            bot.iframeUntil = bot.shieldUntil = 0;
            a.ult = g.UltMax(a);
            Act(g, 1, "ult");
            Assert.Single(g.facades);
            Run(g, C.FAC_MAX_MS + 200);
            if (bot.alive) safe++;
        }
        Assert.True(safe >= TRIES * 0.8, $"산 봇 {safe}/{TRIES}");
    }

    // 4명 매치 20번이 모두 우승 표지까지. 진 봇은 판마다 카드를 받음
    [Fact]
    public void Twenty_matches_reach_the_cover()
    {
        var o = Sim.BotSim.ParseArgs(new[] { "--match", "on", "--rounds", "20", "--players", "4", "--no-log", "--seed", "5" });
        o.workers = 4;
        var all = Sim.MatchSim.RunParallel(Sim.MatchSim.Plan(o), o);
        Assert.Equal(20, all.Count);
        Assert.All(all, r =>
        {
            Assert.False(r.timeout);
            Assert.True(r.winSeat >= 0 && r.rounds.Count >= 5);
            Assert.True(r.rounds[^1].cards.Sum(c => c.Count) >= 5);
            Assert.All(r.rounds, x => Assert.InRange(x.lenMs, 0, 150000)); // 좁아진 뒤에도 끝나는 힘이 있음
        });
    }

    // 카드 하나 (2단) 를 든 봇이 맨몸 봇과 붙은 판의 승률. 캐릭터 네 짝 × 자리 둘을 고루
    static double WinShare(string card, int rounds)
    {
        double wins = 0, n = 0;
        var gate = new object();
        Parallel.For(0, rounds, new ParallelOptions { MaxDegreeOfParallelism = 4 }, i =>
        {
            var g = Bots((uint)(9000 + i), C.COMIC_CHARS[i & 1], C.COMIC_CHARS[(i >> 1) & 1]);
            var me = g.Players().ElementAt((i >> 2) & 1);
            Give(g, me, card, 2);
            Assert.True(g.StartRound());
            for (int k = 0; k < 9000 && g.phase == "playing"; k++) g.Tick(TICK);
            lock (gate)
            {
                if (g.winnerId == null) return;
                n++;
                if (g.winnerId == me.id) wins++;
            }
        });
        Assert.True(n > rounds * 0.9);
        return wins / n;
    }

    // 거꾸로 주먹은 자리 잡기가 달라야 하는 카드 — 봇이 알고 쓰면 맨몸보다 많이 이김
    [Fact]
    public void Magnet_bot_beats_a_bare_bot()
    {
        double share = WinShare("magnet", 240);
        Assert.True(share >= 0.6, $"거꾸로 주먹 승률 {share:P0}");
    }

    // 곧 무너질 줄에 서 있던 봇은 떨어지기 전에 안으로 들어옴
    [Fact]
    public void Bots_leave_the_row_that_is_about_to_crumble()
    {
        for (uint seed = 1; seed <= 12; seed++)
        {
            var g = Bots(seed, "ninja", "tank");
            g.StartRound();
            g.nextSpawnAt = double.PositiveInfinity;
            var (p, o) = (g.Players().First(), g.Players().Last());
            double at = C.CRUMBLE_START_BY_COUNT["2"] + C.CRUMBLE_EVERY_MS - C.CRUMBLE_WARN_MS; // 둘째 줄 예고
            while (g.Elapsed() < at) // 그때까지 둘 다 둘째 줄에 세워 둠
            {
                Place(p, 1.5, 2.5 + seed % 5);
                Place(o, 8.5, 2.5 + seed % 5);
                g.Tick(TICK);
            }
            Assert.NotNull(g.CrumbleWarn());
            o.shieldUntil = double.PositiveInfinity; // 싸움에 안 휘말리게
            for (double t = 0; t < C.CRUMBLE_WARN_MS + 1000; t += TICK)
            {
                Place(o, 5, 5);
                g.Tick(TICK);
            }
            Assert.Equal(2, g.edge);
            Assert.True(p.alive && g.InXY((int)p.x, (int)p.y), $"시드 {seed}: ({p.x:F1}, {p.y:F1})");
        }
    }

    // 7×7 에서 5×5 로 줄어들 때도 바깥 칸에 서 있던 봇은 안으로 들어옴
    [Fact]
    public void Bots_step_into_the_last_ring()
    {
        for (uint seed = 1; seed <= 12; seed++)
        {
            var g = Bots(seed, "ninja", "tank", "ninja", "tank", "ninja"); // 홀수 판 (17칸): 7×7 → 5×5
            g.StartRound();
            g.nextSpawnAt = double.PositiveInfinity;
            var ps = g.Players().ToList();
            foreach (var q in ps.Skip(2)) g.Kill(q, "fall");
            int last = g.CrumbleMax() - 1;
            double at = g.CrumbleAt(last) - C.CRUMBLE_WARN_MS;
            var (p, o) = (ps[0], ps[1]);
            o.shieldUntil = double.PositiveInfinity;
            while (g.Elapsed() < at) // 그때까지 7×7 의 바깥 줄에 세워 둠
            {
                Place(p, last + 0.5, last + 0.5 + seed % 7);
                Place(o, g.W / 2.0, g.D / 2.0);
                g.Tick(TICK);
            }
            Assert.Equal(7, g.W - 2 * g.edge);
            for (double t = 0; t < C.CRUMBLE_WARN_MS + 1000; t += TICK)
            {
                Place(o, g.W / 2.0, g.D / 2.0);
                o.stunUntil = g.time + 100; // 들어온 봇을 도로 쳐내지 않게
                g.Tick(TICK);
            }
            Assert.Equal(5, g.W - 2 * g.edge);
            Assert.True(p.alive && g.InXY((int)p.x, (int)p.y), $"시드 {seed}: ({p.x:F1}, {p.y:F1})");
        }
    }

    // 구멍 너머로 날아간 상대를 따라 걸어 나가지 않음
    [Fact]
    public void Bots_do_not_walk_out_through_a_hole()
    {
        for (uint seed = 1; seed <= 8; seed++)
        {
            var g = Bots(seed, "ninja", "tank");
            g.StartRound();
            g.nextSpawnAt = double.PositiveInfinity;
            var (p, o) = (g.Players().First(), g.Players().Last());
            Place(p, 3, 5);
            o.shieldUntil = double.PositiveInfinity;
            for (int i = 0; i < 600; i++)
            {
                Place(o, -1.2, 5); // 왼쪽 구멍 바깥에 떠 있음
                o.stunUntil = g.time + 1000;
                g.Tick(TICK);
                Assert.True(p.alive && p.x > 0.8, $"시드 {seed} {i}틱: {p.x:F2}");
            }
        }
    }

    // 구멍 가까이 있는 상대는 구멍 쪽으로 몰아냄 (난간 쪽이 더 가까워도)
    [Fact]
    public void Bots_push_toward_the_hole()
    {
        int through = 0, total = 0;
        for (uint seed = 1; seed <= 20; seed++)
        {
            var g = Bots(seed, "tank", "tank");
            g.StartRound();
            g.nextSpawnAt = double.PositiveInfinity;
            var (p, o) = (g.Players().First(), g.Players().Last());
            Place(p, 5, 5);
            Place(o, 3, 5);
            o.damage = 120;
            g.bots.Remove(o.id); // 가만히 맞음
            for (int i = 0; i < 600 && g.phase == "playing"; i++) g.Tick(TICK);
            if (o.alive || o.deathCause != "fall") continue;
            total++;
            if (g.lastDeath!.y is > 3.5 and < 6.5 || g.lastDeath.x is > 3.5 and < 6.5) through++;
        }
        Assert.True(total >= 12 && through >= total * 0.6, $"{total}번 떨어뜨림, 그중 구멍 쪽 {through}");
    }

    // 카드를 씀: 방귀로 뒤를 날리고, 스프링으로 밟고, 냄비로 막고, 사람을 맞힘
    [Fact]
    public void Bots_use_their_cards()
    {
        var used = new Dictionary<string, int> { ["fart"] = 0, ["stomp"] = 0, ["pot"] = 0 };
        for (uint seed = 1; seed <= 24; seed++)
        {
            var g = Bots(seed, "ninja", "tank", "ninja", "tank");
            foreach (var p in g.Players())
            {
                Give(g, p, "fart", 1);
                Give(g, p, "spring", 1);
                Give(g, p, "pot", 2);
            }
            g.StartRound();
            for (int i = 0; i < 3000 && g.phase == "playing"; i++)
            {
                g.Tick(TICK);
                foreach (var e in g.DrainEvents()) foreach (var k in used.Keys) if (e.Contains($"\"type\":\"hit\",\"kind\":\"{k}\"")) used[k]++;
            }
        }
        Assert.All(used, kv => Assert.True(kv.Value >= 5, $"{kv.Key} {kv.Value}번"));
    }
}

// 만화 판 C# 자체 기준선 (Scenarios.COMIC, fixtures/comic-hash.json). 규칙·수치·봇이 몰래 바뀌면 떨어짐
public class ComicHashTests
{
    const string REFIX = "의도한 변경이면 `dotnet run --project src/Tetrafall.Trace -- comichash --write tests/Tetrafall.Tests/fixtures/comic-hash.json` 로 다시 고정하고 커밋에 까닭을 적기";

    [Fact]
    public void Comic_hash_matches_fixture_and_covers_the_new_rules()
    {
        var rows = Fixtures.Load("comic-hash.json").EnumerateArray().ToDictionary(r => r[0].GetString()!, r => (hash: r[1].GetString()!, ticks: r[2].GetInt32()));
        Assert.Equal(Scenarios.COMIC.Select(s => s.name), rows.Keys);
        var seen = new System.Collections.Concurrent.ConcurrentDictionary<string, bool>();
        string[] want = { "launch", "cardPicked", "cardUse", "railCrack", "railBreak", "bowl", "crumbleWarn", "crumble", "matchStart", "matchEnd", "stomp", "fart", "echo", "balloon", "pieceCrack", "pieceBreak" };
        var bad = new System.Collections.Concurrent.ConcurrentBag<string>();
        var look = new Scenarios.ComicScenario("둘러보기", 4, 107); // 다섯 매치의 카드 운에 방귀 대시가 안 나와서, 해시는 안 재고 이벤트만 보는 매치
        Parallel.ForEach(Scenarios.COMIC.Append(look), new ParallelOptions { MaxDegreeOfParallelism = 4 }, sc =>
        {
            string hx = Scenarios.HashComic(sc, out int ticks, out string phase, snap =>
            {
                foreach (var k in want) if (!seen.ContainsKey(k) && snap.Contains($"\"type\":\"{k}\"")) seen[k] = true;
            });
            if (sc != look && (hx, ticks) != rows[sc.name]) bad.Add($"{sc.name}: 기준선과 다름 (해시 {hx[..16]} / 고정 {rows[sc.name].hash[..16]}, 틱 {ticks} / {rows[sc.name].ticks}) — {REFIX}");
        });
        Assert.True(bad.IsEmpty, string.Join("\n", bad));
        Assert.Empty(want.Except(seen.Keys));
    }
}
