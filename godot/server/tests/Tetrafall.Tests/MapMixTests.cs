using System.Reflection;
using System.Text.Json;
using Tetrafall.Core;
using Tetrafall.Core.Js;
using static Tetrafall.Tests.CharKit;
using static Tetrafall.Tests.SubwayTests;

namespace Tetrafall.Tests;

// 맵 섞기·마지막 한 명·종이왕관 (Game.MapRules.cs·Game.Match.cs)
public class MapMixTests
{
    static Game NewMatch(int n, string map = "mix", bool team = false, uint seed = 4)
    {
        var g = new Game(null, characters: true, comic: true) { rng = new Mulberry32(3).AsFunc(), matchRng = new Mulberry32(seed).AsFunc() };
        for (int i = 0; i < n; i++) g.AddPlayer(i + 1);
        if (team) g.SetTeamMode(true);
        Assert.True(g.SetMap(map));
        Assert.True(g.StartMatch());
        return g;
    }

    static List<JsonElement> Win(Game g, params int[] winners)
    {
        while (g.phase == "countdown") g.Tick(TICK);
        g.DrainEvents();
        foreach (var p in g.Participants()) if (!winners.Contains(p.id)) g.Kill(p, "fall");
        g.CheckRoundEnd();
        Assert.Equal("over", g.phase);
        return Events(g);
    }

    static void Go(Game g, Func<bool> done)
    {
        for (int i = 0; i < 3000 && !done(); i++)
        {
            foreach (var o in g.match?.stage == "pick" ? g.match.offers.ToList() : new()) if (o.pick == null) g.CardPick(o.id, 0);
            g.Tick(TICK);
        }
        Assert.True(done());
    }

    static JsonElement Match(Game g) => Snap(g).GetProperty("match");

    [Fact]
    public void Default_is_mix_and_only_known_maps_are_taken()
    {
        var g = new Game(null, characters: true, comic: true);
        Assert.Equal(("mix", "roof"), (g.mapChoice, g.mapId));
        foreach (var id in new[] { "roof", "subway", "site", "mix" })
        {
            Assert.True(g.SetMap(id));
            Assert.Equal(id, g.mapChoice);
        }
        foreach (var id in new[] { "pyramid", "random", "", "MIX" }) Assert.False(g.SetMap(id));
        g.AddPlayer(1);
        g.AddPlayer(2);
        g.StartMatch();
        Assert.False(g.SetMap("site")); // 판 중에는 못 바꿈
        Assert.Equal("mix", g.mapChoice);
    }

    // 첫 판 옥상, 세 판 안에 세 맵, 연달아 같은 맵 없음. 다음 맵은 판이 끝난 틱부터 스냅샷에
    [Fact]
    public void Maps_come_out_of_a_bag()
    {
        for (uint seed = 1; seed <= 12; seed++)
        {
            var g = NewMatch(3, seed: seed);
            var maps = new List<string>();
            for (int r = 0; r < 9; r++)
            {
                Assert.False(Match(g).TryGetProperty("next", out _));
                maps.Add(g.mapId);
                var ev = Win(g, r % 3 + 1);
                string next = Match(g).Str("next")!;
                Assert.Equal(next, ev.Find("nextMap")!.Value.Str("id"));
                Assert.Equal(g.mapId, maps[^1]); // 결과를 보는 동안은 아직 이번 맵
                Go(g, () => g.phase == "playing");
                Assert.Equal(next, g.mapId);
            }
            Assert.Equal("roof", maps[0]);
            Assert.Equal(3, maps.Take(3).Distinct().Count());
            Assert.DoesNotContain(true, maps.Zip(maps.Skip(1), (a, b) => a == b));
            Assert.Equal(new[] { 3, 3, 3 }, C.COMIC_MAPS.Select(m => maps.Count(x => x == m)));
        }
    }

    [Fact]
    public void Drawing_a_map_never_touches_the_game_rng()
    {
        var g = NewMatch(3);
        g.rng = () => throw new InvalidOperationException("rng 를 씀");
        typeof(Game).GetMethod("NextMap", BindingFlags.NonPublic | BindingFlags.Instance)!.Invoke(g, null);
        Assert.NotNull(g.match!.next);
    }

    [Fact]
    public void A_fixed_map_stays()
    {
        var g = NewMatch(2, "site");
        for (int r = 0; r < 3; r++)
        {
            Assert.Equal("site", g.mapId);
            Assert.False(Win(g, 1).Has("nextMap"));
            Assert.False(Match(g).TryGetProperty("next", out _));
            Go(g, () => g.phase == "playing");
        }
        Assert.Equal("공사장", Snap(g).GetProperty("map").Str("name"));
    }

    [Fact]
    public void Last_round_has_no_next_map()
    {
        var g = NewMatch(2);
        for (int r = 0; r < 4; r++)
        {
            Win(g, 1);
            Go(g, () => g.phase == "playing");
        }
        Assert.False(Win(g, 1).Has("nextMap"));
        Assert.False(Match(g).TryGetProperty("next", out _));
    }

    // ---------- 마지막 한 명 ----------
    static void EveryoneAt(Game g, Action<Player> put)
    {
        foreach (var p in g.Players()) put(p);
    }

    [Theory]
    [InlineData(2, false)]
    [InlineData(3, false)]
    [InlineData(4, true)]
    public void Someone_wins_even_when_all_die_at_once(int n, bool team)
    {
        // 전철: 다 같은 선로에
        var g = Open("subway", n, team);
        Until(g, 6950);
        EveryoneAt(g, p => Place(p, g.lanes[0][0] + 1, 3 + 0.01 * p.id, 0));
        Check(g, Until(g, 9000), "train", team);

        // 압사: 같은 칸에 있는 사람들 위로 블록 하나
        g = Open("roof", n, team);
        Until(g, 500);
        EveryoneAt(g, p =>
        {
            Place(p, 5.5, 5.5, 0);
            p.damage = 10 * p.id;
        });
        var piece = new Piece { id = 999, cells = new[] { new[] { 0, 0, 0 } }, px = 5, py = 5, pz = 0 };
        g.pieces.Add(piece);
        g.CrushCheck(piece);
        g.pieces.Remove(piece);
        var ev = Events(g).Select(e => (At(g), e)).ToList();
        if (!team) Assert.True(g.players[1].alive); // 피해 % 가 가장 낮은 사람이 남음
        ev.AddRange(Until(g, 600));
        Check(g, ev, "crush", team);

        // 낙사: 같은 틱에 판 밖
        g = Open("roof", n, team);
        Until(g, 500);
        EveryoneAt(g, p => Place(p, -2, 5, 0, C.FALL_DEATH_Z - 0.1 * p.id));
        EveryoneAt(g, p => p.grounded = false);
        Check(g, Until(g, 700), "fall", team);
        if (!team) Assert.True(g.players[1].alive); // 가장 높이 있던 사람

        // 굳음: 다 바닥에
        g = Open("site", n, team);
        Until(g, C.SITE_FIRST_MS - 2000);
        EveryoneAt(g, p => Place(p, 1.5 + 0.7 * p.id, 1.5, 0));
        Check(g, Until(g, C.SITE_FIRST_MS + 8000), "mud", team);

        static void Check(Game g, List<(double at, JsonElement e)> ev, string cause, bool team)
        {
            Assert.Equal("over", g.phase);
            Assert.Contains(g.Players(), p => p.alive);
            Assert.All(ev.Where(e => e.e.IsType("death")), e => Assert.Equal(cause, e.e.Str("cause")));
            if (team) Assert.NotNull(g.winnerTeam);
            else Assert.True(g.GetPlayer(g.winnerId)!.alive);
        }
    }

    // 팀전: 우리 편이 하나라도 남으면 그냥 죽음 (마지막 팀만 지킴)
    [Fact]
    public void Team_mates_do_not_protect_each_other()
    {
        var g = Open("roof", 4, team: true);
        var red = g.Players().Where(p => p.team == "red").ToList();
        var blue = g.Players().Where(p => p.team == "blue").ToList();
        g.Kill(red[0], "fall");
        Assert.False(red[0].alive);
        g.Kill(blue[0], "fall");
        g.Kill(blue[1], "fall");
        Assert.False(blue[1].alive);
        g.Kill(red[1], "fall");
        Assert.True(red[1].alive);
        Assert.Equal(red[1].id, Events(g).Find("lastStand")!.Value.Num("who"));
        g.CheckRoundEnd();
        Assert.Equal("red", g.winnerTeam);
    }

    [Fact]
    public void Practice_and_classic_have_no_last_stand()
    {
        var g = new Game(null, characters: true, comic: true) { rng = new Mulberry32(5).AsFunc() };
        g.AddPlayer(1);
        g.StartPractice();
        g.DrainEvents();
        g.Kill(g.players[1], "fall");
        Assert.False(Events(g).Has("lastStand"));

        var (old, _, p) = Setup("ninja", "tank"); // 예전 판
        old.Kill(p(1), "fall");
        old.Kill(p(2), "fall");
        Assert.False(p(1).alive || p(2).alive);
    }

    // ---------- 종이왕관 ----------
    static Game Crowned(int n, bool team = false, int winner = 1)
    {
        var g = NewMatch(n, "roof", team);
        while (!g.match!.Won)
        {
            Win(g, team ? g.Players().Where(p => p.team == g.players[winner].team).Select(p => p.id).ToArray() : new[] { winner });
            if (!g.match.Won) Go(g, () => g.phase == "playing");
        }
        Go(g, () => g.match?.stage == "cover");
        Assert.Null(g.crown); // 표지 동안은 아직
        g.DrainEvents();
        return g;
    }

    [Fact]
    public void Winner_gets_the_crown_and_whoever_drops_him_takes_it()
    {
        var g = Crowned(3);
        Go(g, () => g.match == null);
        var e = Events(g).Find("crown")!.Value;
        Assert.Equal((JsonValueKind.Null, 1.0), (e.GetProperty("from").ValueKind, e.Num("to")));
        Assert.Equal(1, g.crown);
        Assert.True(g.StartMatch());
        while (g.phase == "countdown") g.Tick(TICK);
        g.DrainEvents();
        Assert.Equal(1, Match(g).Num("crown"));

        void Hit(int who, int by) => g.players[who].lastHit = new LastHit { by = by, kind = "push", name = g.players[by].name };
        Hit(1, 2);
        g.Kill(g.players[1], "crush"); // 블록에 깔린 건 안 뺏김
        Assert.Equal(1, g.crown);
        g.EndRound(null);
        Go(g, () => g.phase == "playing");
        g.Kill(g.players[1], "fall"); // 아무도 안 밀었음
        Assert.Equal(1, g.crown);
        g.EndRound(null);
        Go(g, () => g.phase == "playing");
        g.DrainEvents();
        Hit(1, 3);
        g.players[1].hitAt = g.time;
        g.Kill(g.players[1], "fall");
        e = Events(g).Find("crown")!.Value;
        Assert.Equal((1.0, 3.0, 3), (e.Num("from"), e.Num("to"), g.crown));
        Assert.Equal(3, Match(g).Num("crown"));
        g.RemovePlayer(3);
        Assert.Null(g.crown);
        Assert.False(Match(g).TryGetProperty("crown", out _));
    }

    // 표지에서 바로 새 매치를 열어도 받음
    [Fact]
    public void Rematch_from_the_cover_gives_the_crown()
    {
        var g = Crowned(2, winner: 2);
        Assert.True(g.StartMatch());
        Assert.Equal(2, g.crown);
        Assert.Equal(2, Events(g).Find("crown")!.Value.Num("to"));
    }

    [Fact]
    public void Team_win_crowns_one_of_the_team_and_a_missing_winner_gets_nothing()
    {
        var g = Crowned(4, team: true);
        var team = g.Players().Where(p => p.team == g.players[1].team).ToList();
        team[1].matchKills = 5; // 이긴 판 수가 같으면 킬이 많은 사람
        Go(g, () => g.match == null);
        Assert.Equal(team[1].id, g.crown);

        g = Crowned(3);
        g.RemovePlayer(1);
        Go(g, () => g.match == null);
        Assert.Null(g.crown);
        Assert.False(Events(g).Has("crown"));
    }

    // ---------- 시뮬 --map ----------
    [Fact]
    public void Sim_takes_a_map_and_counts_causes_per_map()
    {
        var o = Sim.BotSim.ParseArgs(new[] { "--match", "on", "--rounds", "2", "--players", "2", "--seed", "7", "--workers", "2" });
        Assert.Throws<ArgumentException>(() => Sim.MatchSim.Plan(o, "pyramid"));
        Assert.All(Sim.MatchSim.Plan(o), j => Assert.Equal("mix", j.map));
        var s = Sim.MatchSim.Summarize(Sim.MatchSim.RunParallel(Sim.MatchSim.Plan(o, "subway"), o));
        var row = Assert.Single(s.byN[2].maps);
        Assert.Equal(("subway", s.byN[2].rounds, 0), (row.Key, row.Value.rounds, row.Value.draws));
        Assert.Contains("전철", Sim.MatchSim.Format(s));
        Assert.Equal(row.Value.rounds, JsonDocument.Parse(Sim.MatchSim.SummaryJson(null, o, s)).RootElement.GetProperty("summary").GetProperty("byN").GetProperty("2").GetProperty("maps").GetProperty("subway").Num("rounds"));
    }
}
