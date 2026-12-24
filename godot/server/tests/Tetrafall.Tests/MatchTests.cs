using System.Text.Json;
using Tetrafall.Core;
using Tetrafall.Core.Js;
using Tetrafall.Server;
using static Tetrafall.Tests.CharKit;

namespace Tetrafall.Tests;

// 만화 판 매치 + 카드 (Game.Match.cs) 와 방 메시지
public class MatchTests
{
    static Game NewGame(int humans, int bots = 0, bool team = false, double countdownMs = 0)
    {
        var g = new Game(null, characters: true, countdownMs: countdownMs, comic: true) { rng = new Mulberry32(3).AsFunc(), matchRng = new Mulberry32(4).AsFunc() };
        for (int i = 0; i < humans; i++) g.AddPlayer(i + 1);
        for (int i = 0; i < bots; i++) g.AddBot();
        if (team) g.SetTeamMode(true);
        return g;
    }

    // winners 만 남기고 다 떨어뜨려 이번 판을 끝냄 (winners 가 없으면 마지막 한 명이 남음)
    static void WinRound(Game g, params int[] winners)
    {
        while (g.phase == "countdown") g.Tick(TICK);
        Assert.Equal("playing", g.phase);
        foreach (var p in g.Participants()) if (!winners.Contains(p.id)) g.Kill(p, "fall");
        g.CheckRoundEnd();
        Assert.Equal("over", g.phase);
        Assert.Equal("show", g.match!.stage);
    }

    static void To(Game g, string stage, double maxMs = 20000)
    {
        for (double t = 0; t < maxMs && g.match?.stage != stage; t += TICK) g.Tick(TICK);
        Assert.Equal(stage, g.match?.stage);
    }

    static void PickAll(Game g)
    {
        foreach (var o in g.match!.offers.ToList()) if (o.pick == null) Assert.True(g.CardPick(o.id, 0));
        g.Tick(TICK);
        Assert.Equal("reveal", g.match!.stage);
    }

    static JsonElement Snap(Game g) => JsonDocument.Parse(g.Snapshot()).RootElement;

    [Theory]
    [InlineData(2, 5)]
    [InlineData(5, 5)]
    [InlineData(6, 3)]
    [InlineData(8, 3)]
    public void Match_ends_when_someone_reaches_the_goal(int n, int goal)
    {
        var g = NewGame(n);
        Assert.True(g.StartMatch());
        Assert.Equal(goal, g.match!.goal);
        for (int r = 1; r <= goal; r++)
        {
            Assert.Equal(r, g.match!.n);
            WinRound(g, 1);
            Assert.Equal(r, g.players[1].wins);
            if (r == goal) break;
            To(g, "pick");
            PickAll(g);
            To(g, "play");
        }
        Assert.Equal(1, g.match!.winner);
        To(g, "cover");
        var ev = Events(g);
        Assert.True(ev.Has("matchEnd", e => e.Num("winner") == 1));
        Assert.Equal("over", g.phase);
        double t0 = g.time;
        while (g.match != null) g.Tick(TICK);
        Assert.InRange(g.time - t0, C.MATCH_COVER_MS - TICK, C.MATCH_COVER_MS + TICK);
        Assert.Equal("lobby", g.phase);
        Assert.All(g.Players(), p => { Assert.Empty(p.cards); Assert.True(p.alive); });
        Assert.False(g.InRound());
    }

    [Fact]
    public void Goal_is_fixed_when_the_match_starts()
    {
        var g = NewGame(6);
        g.StartMatch();
        Assert.Equal(3, g.match!.goal);
        g.RemovePlayer(6);
        g.RemovePlayer(5);
        WinRound(g, 1);
        Assert.Equal(3, g.match!.goal);
    }

    [Fact]
    public void Stage_times_and_countdowns()
    {
        var g = NewGame(2, countdownMs: C.ROUND_COUNTDOWN_MS);
        g.StartMatch();
        Assert.Equal(C.ROUND_COUNTDOWN_MS, g.countdownEndsAt - g.time, 6);
        WinRound(g, 1);
        double at = g.time;
        To(g, "pick");
        Assert.InRange(g.time - at, C.MATCH_SHOW_MS - 1e-6, C.MATCH_SHOW_MS + TICK);
        PickAll(g);
        at = g.time;
        To(g, "play");
        Assert.InRange(g.time - at, C.MATCH_REVEAL_MS - 1e-6, C.MATCH_REVEAL_MS + TICK);
        Assert.Equal("countdown", g.phase);
        Assert.Equal(C.MATCH_COUNTDOWN_MS, g.countdownEndsAt - g.time, 6);
        Assert.Equal(2, g.match!.n);
    }

    [Fact]
    public void Only_losers_pick_and_cards_apply()
    {
        var g = NewGame(3);
        g.StartMatch();
        WinRound(g, 2);
        To(g, "pick");
        Assert.Equal(new[] { 1, 3 }, g.match!.offers.Select(o => o.id));
        Assert.False(g.CardPick(2, 0)); // 이긴 사람
        var o1 = g.match.offers[0];
        Assert.Equal(3, o1.cards.Select(c => c.id).Distinct().Count());
        Assert.All(o1.lv, v => Assert.Equal(1, v));
        Assert.True(g.CardHover(1, 2));
        Assert.Equal(2, Snap(g).GetProperty("match").GetProperty("offers")[0].GetProperty("hover").GetInt32());
        g.DrainEvents();
        Assert.True(g.CardPick(1, 1));
        Assert.False(g.CardPick(1, 0)); // 한 번만
        Assert.False(g.CardHover(1, 0));
        Assert.Equal(o1.cards[1].id, Assert.Single(g.players[1].cards).id);
        Assert.True(Events(g).Has("cardPicked", e => e.Num("who") == 1 && e.Str("card") == o1.cards[1].id && e.Num("lv") == 1));
        g.Tick(TICK);
        Assert.Equal("pick", g.match.stage); // 아직 한 명 남음
        Assert.True(g.CardPick(3, 0));
        g.Tick(TICK);
        Assert.Equal("reveal", g.match.stage);
        Assert.Equal(1, Snap(g).GetProperty("match").GetProperty("offers")[0].GetProperty("pick").GetInt32());
        To(g, "play");
        Assert.Empty(Snap(g).GetProperty("match").GetProperty("offers").EnumerateArray());
        Assert.Equal(o1.cards[1].id, Snap(g).GetProperty("players")[0].GetProperty("cards")[0][0].GetString());
    }

    [Fact]
    public void Picking_times_out_to_a_random_card()
    {
        var g = NewGame(3);
        g.StartMatch();
        WinRound(g, 1);
        To(g, "pick");
        double t0 = g.time;
        var offers = g.match!.offers;
        To(g, "reveal");
        Assert.InRange(g.time - t0, C.MATCH_PICK_MS - 1e-6, C.MATCH_PICK_MS + TICK);
        Assert.All(offers, o => Assert.Equal(o.cards[o.pick!.Value].id, Assert.Single(g.players[o.id].cards).id));
    }

    [Fact]
    public void Everyone_down_at_once_still_has_a_winner()
    {
        var g = NewGame(3);
        g.StartMatch();
        WinRound(g);
        Assert.Equal(new double[] { 0, 0, 1 }, g.Players().Select(p => p.wins));
        To(g, "pick");
        Assert.Equal(new[] { 1, 2 }, g.match!.offers.Select(o => o.id));
    }

    [Fact]
    public void Team_match_counts_team_wins_and_the_losing_team_picks()
    {
        var g = NewGame(4, team: true);
        g.StartMatch();
        var red = g.Players().Where(p => p.team == "red").Select(p => p.id).ToArray();
        var blue = g.Players().Where(p => p.team == "blue").Select(p => p.id).ToArray();
        for (int r = 1; r <= 5; r++)
        {
            WinRound(g, red);
            Assert.Equal(r, g.teamWins["red"]);
            if (r == 5) break;
            To(g, "pick");
            Assert.Equal(blue, g.match!.offers.Select(o => o.id));
            PickAll(g);
            To(g, "play");
        }
        To(g, "cover");
        Assert.Equal("red", g.match!.winnerTeam);
        Assert.Null(g.match.winner);
        Assert.Equal("red", Snap(g).GetProperty("match").GetProperty("winnerTeam").GetString());
    }

    [Fact]
    public void Leaving_while_picking()
    {
        var g = NewGame(3);
        g.StartMatch();
        WinRound(g, 1);
        To(g, "pick");
        g.CardPick(2, 0);
        g.RemovePlayer(3); // 남은 한 명이 고르던 중 나감 → 바로 다음으로
        g.Tick(TICK);
        Assert.Equal("reveal", g.match!.stage);
        To(g, "play");
        WinRound(g, 1);
        To(g, "pick");
        g.RemovePlayer(2); // 혼자 남음 → 우승 없이 대기실로
        g.DrainEvents();
        g.Tick(TICK);
        Assert.Null(g.match);
        Assert.Equal("lobby", g.phase);
        Assert.True(Events(g).Has("matchEnd", e => e.GetProperty("winner").ValueKind == JsonValueKind.Null));
        Assert.True(g.players[1].alive);
    }

    [Fact]
    public void Disconnected_player_gets_a_random_card_without_waiting()
    {
        var g = NewGame(3);
        g.StartMatch();
        WinRound(g, 1);
        To(g, "pick");
        g.SetAway(2, true);
        g.CardPick(3, 0);
        double t0 = g.time;
        To(g, "reveal");
        Assert.True(g.time - t0 < C.MATCH_BOT_PICK_MS[1] + 2 * TICK);
        Assert.Single(g.players[2].cards);
        To(g, "play");
        Assert.True(g.players[2].alive); // 자리는 그대로, 봇이 대신
    }

    [Fact]
    public void Joining_mid_match_waits_and_gets_the_smallest_card_count()
    {
        var g = NewGame(3);
        g.StartMatch();
        foreach (var id in new[] { "fist", "fist", "duck" }) g.GiveCard(g.players[1], id);
        foreach (var id in new[] { "bean", "pot" }) g.GiveCard(g.players[2], id);
        foreach (var id in new[] { "swap", "echo", "fart" }) g.GiveCard(g.players[3], id);
        var p = g.AddPlayer(9)!;
        Assert.False(p.alive);
        Assert.Equal(0, p.wins);
        Assert.Equal(2, p.cards.Sum(c => c.lv)); // 가장 적은 장수 (단까지 셈)
        WinRound(g, 1);
        To(g, "pick");
        Assert.Equal(new[] { 2, 3, 9 }, g.match!.offers.Select(o => o.id)); // 참가자라 다음 카드부터 같이 고름
        PickAll(g);
        To(g, "play");
        Assert.True(p.alive);
    }

    [Fact]
    public void Nothing_can_be_changed_between_rounds()
    {
        var g = NewGame(2, bots: 1);
        g.StartMatch();
        WinRound(g, 1);
        foreach (var stage in new[] { "show", "pick" })
        {
            To(g, stage);
            Assert.True(g.InRound());
            Assert.False(g.SetChar(1, "ninja"));
            Assert.False(g.SetColor(1, 7.0));
            Assert.Null(g.AddBot());
            Assert.False(g.RemoveBot());
            Assert.False(g.SetTeamMode(true));
            Assert.False(g.SetTeam(1, "blue"));
            Assert.False(g.SetBotLevel("hard"));
            Assert.False(g.SetSpectator(1, true));
            Assert.False(g.StartRound());
            Assert.False(g.StartMatch());
            Assert.False(g.CanStart());
        }
    }

    [Fact]
    public void Start_during_the_cover_is_a_new_match()
    {
        var g = NewGame(2);
        g.StartMatch();
        g.players[1].wins = 4;
        g.GiveCard(g.players[2], "fist");
        WinRound(g, 1);
        To(g, "cover");
        Assert.True(g.CanStart());
        g.DrainEvents();
        Assert.True(g.StartMatch());
        Assert.Equal("play", g.match!.stage);
        Assert.Equal(1, g.match.n);
        Assert.Equal("playing", g.phase);
        Assert.All(g.Players(), p => { Assert.Equal(0, p.wins); Assert.Empty(p.cards); });
        Assert.True(Events(g).Has("matchStart"));
    }

    [Fact]
    public void Bots_pick_by_themselves_and_hurry_after_the_humans()
    {
        var g = NewGame(1, bots: 3);
        g.StartMatch();
        WinRound(g, g.bots.Keys.First());
        To(g, "pick");
        Assert.Equal(3, g.match!.offers.Count);
        double t0 = g.time;
        g.CardPick(1, 2);
        To(g, "reveal");
        Assert.InRange(g.time - t0, C.MATCH_BOT_PICK_FAST_MS - 1e-6, C.MATCH_BOT_PICK_FAST_MS + 2 * TICK);
        To(g, "play");
        WinRound(g, 1); // 사람이 이기면 봇끼리 천천히 (구경)
        To(g, "pick");
        t0 = g.time;
        To(g, "reveal");
        Assert.InRange(g.time - t0, C.MATCH_BOT_PICK_MS[0], C.MATCH_BOT_PICK_MS[1] + 2 * TICK);
    }

    [Fact]
    public void Card_draw_rules()
    {
        var rng = new Mulberry32(11).AsFunc();
        var own = new List<CardOwn> { new() { id = "fist", lv = 2 }, new() { id = "bean", lv = 1 } };
        var seen = new HashSet<string>();
        for (int i = 0; i < 300; i++)
        {
            var d = Cards.Draw(own, rng);
            Assert.Equal(3, d.Select(c => c.id).Distinct().Count());
            Assert.DoesNotContain(d, c => c.id == "fist"); // 2단까지 찬 카드
            foreach (var c in d) seen.Add(c.id);
        }
        Assert.Equal(Cards.ALL.Length - 1, seen.Count);
        own = new() { new() { id = "fist", lv = 2 }, new() { id = "bean", lv = 1 }, new() { id = "duck", lv = 2 }, new() { id = "pot", lv = 1 }, new() { id = "swap", lv = 2 } };
        Assert.Equal(new[] { "bean", "pot" }, Cards.Draw(own, rng).Select(c => c.id).Order()); // 종류가 5개면 가진 것의 다음 단만
        foreach (var c in own) c.lv = 2;
        Assert.Empty(Cards.Draw(own, rng));
    }

    [Fact]
    public void Full_players_are_skipped_and_the_round_goes_on()
    {
        var g = NewGame(2);
        g.StartMatch();
        foreach (var id in new[] { "fist", "bean", "duck", "pot", "swap" }) for (int k = 0; k < 2; k++) g.GiveCard(g.players[2], id);
        WinRound(g, 1);
        To(g, "play");
        Assert.Equal(2, g.match!.n);
    }

    [Fact]
    public void Snapshot_shape()
    {
        var g = NewGame(2);
        var s = Snap(g);
        Assert.True(s.GetProperty("comic").GetBoolean());
        Assert.Equal("none", s.GetProperty("match").GetProperty("stage").GetString());
        Assert.Equal("{\"n\":0,\"stage\":\"none\",\"left\":null,\"goal\":5,\"winner\":null,\"winnerTeam\":null,\"offers\":[]}", s.GetProperty("match").GetRawText());
        Assert.Equal("roof", s.GetProperty("map").GetProperty("id").GetString());
        Assert.Equal("mix", s.GetProperty("map").GetProperty("choice").GetString());
        Assert.Equal("옥상", s.GetProperty("map").GetProperty("name").GetString());
        Assert.Equal("survival", s.GetProperty("mode").GetString());
        Assert.False(s.GetProperty("skyStairs").GetBoolean());
        Assert.Equal(C.DASH_COOLDOWN_MS, s.GetProperty("players")[0].GetProperty("dashMax").GetDouble());
        g.StartMatch();
        WinRound(g, 1);
        To(g, "pick");
        var m = Snap(g).GetProperty("match");
        Assert.Equal(C.MATCH_PICK_MS, m.GetProperty("left").GetDouble(), 6);
        Assert.Matches("^\\{\"id\":2,\"cards\":\\[\"\\w+\",\"\\w+\",\"\\w+\"\\],\"lv\":\\[1,1,1\\],\"hover\":-1,\"pick\":null\\}$", m.GetProperty("offers")[0].GetRawText());
    }

    // ---------- 방 ----------
    sealed class Sock : ISocket
    {
        public readonly List<string> msgs = new();
        public bool Open => true;
        public void Send(string text) => msgs.Add(text);
        public JsonElement Last(string type) => msgs.Select(m => JsonDocument.Parse(m).RootElement).Last(e => e.IsType(type));
    }

    static (Rooms rooms, Conn host, Sock ws, Game g) Room(bool comic = true)
    {
        double t = 0;
        var rooms = new Rooms(rng: new Mulberry32(3).AsFunc(), now: () => t += 100, comic: comic);
        var ws = new Sock();
        var c = rooms.Connect(ws);
        rooms.MessageText(c, "{\"type\":\"create\",\"nick\":\"재혁\"}");
        c.room!.game.rng = new Mulberry32(5).AsFunc();
        c.room.game.matchRng = new Mulberry32(6).AsFunc();
        return (rooms, c, ws, c.room.game);
    }

    static Conn Join(Rooms rooms, Conn host)
    {
        var c = rooms.Connect(new Sock());
        rooms.MessageText(c, $"{{\"type\":\"join\",\"code\":\"{host.room!.code}\"}}");
        Assert.NotNull(c.room);
        return c;
    }

    [Fact]
    public void New_room_has_three_bots_and_one_leaves_per_friend()
    {
        var (rooms, host, ws, g) = Room();
        Assert.Equal(3, g.bots.Count);
        Assert.Equal(new[] { "봇 두부", "봇 만두", "봇 김치" }, g.Players().Where(p => p.isBot).Select(p => p.name));
        Assert.All(g.Players().Where(p => p.isBot), p => Assert.Contains(p.@char, C.COMIC_CHARS));
        Assert.Equal(4, ws.Last("state").GetProperty("players").GetArrayLength()); // 첫 화면부터 봇이 보임
        var a = Join(rooms, host);
        Assert.Equal(2, g.bots.Count);
        var b = Join(rooms, host);
        var c = Join(rooms, host);
        Assert.Empty(g.bots);
        Join(rooms, host);
        Assert.Equal(5, g.players.Count);
        rooms.MessageText(b, "{\"type\":\"leave\"}");
        rooms.MessageText(c, "{\"type\":\"leave\"}");
        Assert.Single(g.bots); // 3명 남음 → 봇 1
        rooms.MessageText(host, "{\"type\":\"addBot\"}"); // 방장이 직접 만지면 그 뒤로는 자동으로 안 바뀜
        Assert.Equal(2, g.bots.Count);
        rooms.MessageText(a, "{\"type\":\"leave\"}");
        Assert.Equal(2, g.bots.Count);
    }

    [Fact]
    public void Friend_joining_mid_match_replaces_a_bot_after_the_match()
    {
        var (rooms, host, _, g) = Room();
        rooms.MessageText(host, "{\"type\":\"start\"}");
        Assert.NotNull(g.match);
        Join(rooms, host);
        Assert.Equal(3, g.bots.Count);
        g.match!.goal = 1;
        WinRound(g, host.id);
        To(g, "cover");
        rooms.MessageText(host, "{\"type\":\"start\"}"); // 표지에서 새 매치
        Assert.Equal(2, g.bots.Count);
        Assert.Equal(4, g.Participants().Count);
        Assert.Equal(1, g.match!.n);
    }

    static int Gap(Game g) => g.Participants().Sum(p => p.team == "red" ? 1 : -1);

    static void Say(Rooms rooms, Conn c, string body) => rooms.MessageText(c, $"{{\"type\":{body}}}");

    // 자동 봇이 빠질 때 많은 팀에서 빠지고, 그래도 어긋나면 옮겨 맞춤. 팀전을 먼저 켜도 나중에 켜도
    [Theory]
    [InlineData(1, false)]
    [InlineData(1, true)]
    [InlineData(2, false)]
    [InlineData(2, true)]
    [InlineData(3, false)]
    [InlineData(3, true)]
    [InlineData(5, true)]
    public void Teams_stay_even_as_friends_come_and_go(int friends, bool teamFirst)
    {
        var (rooms, host, _, g) = Room();
        if (teamFirst) Say(rooms, host, "\"teamMode\",\"on\":true");
        var guests = new List<Conn>();
        for (int i = 0; i < friends; i++)
        {
            guests.Add(Join(rooms, host));
            if (teamFirst) Assert.InRange(Gap(g), -1, 1);
        }
        if (!teamFirst) Say(rooms, host, "\"teamMode\",\"on\":true");
        Assert.InRange(Gap(g), -1, 1);
        foreach (var c in guests)
        {
            Say(rooms, c, "\"leave\"");
            Assert.InRange(Gap(g), -1, 1);
        }
    }

    // 방장이 직접 정한 팀은 그대로 두고 나머지만 옮김. 매치가 끝나도 드나든 사람이 없으면 안 섞음
    [Fact]
    public void Hand_picked_teams_are_kept()
    {
        var (rooms, host, _, g) = Room();
        Say(rooms, host, "\"teamMode\",\"on\":true");
        var bots = g.Players().Where(p => p.isBot).ToList();
        foreach (var b in bots) Say(rooms, host, $"\"setTeam\",\"target\":{b.id},\"team\":\"blue\"");
        Say(rooms, host, $"\"setTeam\",\"target\":{host.id},\"team\":\"red\"");
        Assert.Equal(-2, Gap(g)); // 1 대 3
        var a = Join(rooms, host); // 빨강으로 → 많은 파랑의 봇이 빠져 2 대 2
        Assert.Equal((0, 2, "red"), (Gap(g), g.bots.Count, g.players[a.id].team));
        Say(rooms, host, $"\"setTeam\",\"target\":{a.id},\"team\":\"blue\""); // 다시 1 대 3 으로
        Say(rooms, host, "\"start\"");
        Assert.Equal(-2, Gap(g));
        g.match!.goal = 1;
        while (g.phase == "countdown") g.Tick(TICK);
        WinRound(g, host.id);
        To(g, "cover");
        while (g.match != null) g.Tick(TICK);
        Assert.Equal(-2, Gap(g));
        Join(rooms, host); // 새로 드나들면 다시 맞춤
        Assert.InRange(Gap(g), -1, 1);
    }

    // 매치 중에 들어온 친구가 접속 직후 보내는 이름·캐릭터·색. 첫 판이 열리면 캐릭터·색은 잠기고 이름은 늘 됨
    [Fact]
    public void Friend_joining_mid_match_can_introduce_himself()
    {
        var (rooms, host, _, g) = Room();
        Say(rooms, host, "\"start\"");
        var c = Join(rooms, host);
        var p = g.players[c.id];
        Assert.False(p.alive);
        Say(rooms, c, "\"setName\",\"name\":\"친구\"");
        Say(rooms, c, "\"setChar\",\"char\":\"ninja\"");
        Say(rooms, c, "\"setColor\",\"color\":9");
        Assert.Equal(("친구", "ninja", 9), (p.nick, p.@char, p.color));
        Say(rooms, c, $"\"setColor\",\"color\":{g.players[host.id].color}"); // 쓰는 색은 그대로 안 됨
        Say(rooms, c, "\"setChar\",\"char\":\"bard\"");
        Say(rooms, host, "\"setChar\",\"char\":\"ninja\""); // 뛰고 있던 사람은 매치 동안 못 바꿈
        Say(rooms, host, "\"setColor\",\"color\":8");
        Assert.Equal(("ninja", 9, "tank", 0), (p.@char, p.color, g.players[host.id].@char, g.players[host.id].color));
        WinRound(g, host.id);
        To(g, "pick");
        Say(rooms, c, "\"setChar\",\"char\":\"tank\""); // 아직 한 판도 안 뜀
        Assert.Equal("tank", p.@char);
        To(g, "play");
        Assert.True(p.alive);
        Say(rooms, c, "\"setChar\",\"char\":\"ninja\"");
        Say(rooms, c, "\"setColor\",\"color\":8");
        Say(rooms, c, "\"setName\",\"name\":\"새이름\"");
        Say(rooms, host, "\"setName\",\"name\":\"방장\"");
        Assert.Equal(("새이름", "tank", 9, "방장"), (p.nick, p.@char, p.color, g.players[host.id].nick));
    }

    // 방장은 매치의 아무 단계에서나 사람을 내보냄 (끊겨 자리만 남은 사람도). 봇·자기 자신·방장이 아닌 사람은 안 됨
    [Theory]
    [InlineData("play")]
    [InlineData("show")]
    [InlineData("pick")]
    [InlineData("reveal")]
    [InlineData("cover")]
    public void Host_can_remove_people_in_any_stage(string stage)
    {
        var (rooms, host, _, g) = Room();
        var (a, b) = (Join(rooms, host), Join(rooms, host));
        Say(rooms, host, "\"start\"");
        if (stage != "play")
        {
            if (stage == "cover") g.match!.goal = 1;
            WinRound(g, host.id);
            if (stage == "reveal")
            {
                To(g, "pick");
                foreach (var o in g.match!.offers.ToList()) g.CardPick(o.id, 0);
            }
            To(g, stage);
        }
        else while (g.phase == "countdown") g.Tick(TICK);
        int bot = g.bots.Keys.First();
        string Kick(int id) => $"\"kick\",\"target\":{id}";
        Say(rooms, a, Kick(b.id));
        Say(rooms, host, Kick(bot));
        Say(rooms, host, Kick(host.id));
        Assert.Equal(4, g.players.Count);
        Say(rooms, host, Kick(a.id));
        Assert.Equal((3, true), (g.players.Count, a.room == null));
        Assert.Contains("내보냈습니다", ((Sock)a.ws).Last("left").Str("reason"));
        rooms.Disconnect(b); // 자리만 남음
        Assert.True(g.players[b.id].away);
        Say(rooms, host, Kick(b.id));
        Assert.Equal(new[] { host.id, bot }, g.players.Keys);
        Assert.Single(g.bots); // 매치 중에는 봇을 안 채움
        if (stage == "play") Assert.Equal(2, g.deaths.Count(d => d.cause == "disconnect"));
        for (int i = 0; i < 30; i++) g.Tick(TICK);
        Assert.NotNull(g.match); // 둘이 남아 매치는 이어짐
    }

    [Fact]
    public void Bad_card_messages_are_ignored()
    {
        var (rooms, host, _, g) = Room();
        var guest = Join(rooms, host);
        string code = host.room!.code;
        var bad = new[] { "", ",\"i\":9", ",\"i\":-1", ",\"i\":1.5", ",\"i\":\"0\"", ",\"i\":null", ",\"i\":[0]", ",\"i\":{\"a\":1}", ",\"i\":1e300", ",\"i\":true" };
        void SendBad()
        {
            foreach (var b in bad) rooms.MessageText(guest, $"{{\"type\":\"cardPick\"{b}}}");
            foreach (var b in new[] { "", ",\"i\":-2", ",\"i\":3", ",\"i\":\"x\"" }) rooms.MessageText(guest, $"{{\"type\":\"cardHover\"{b}}}");
            foreach (var b in new[] { "", ",\"id\":\"fist\",\"lv\":1", ",\"id\":5,\"lv\":\"a\"" }) rooms.MessageText(guest, $"{{\"type\":\"practiceCard\"{b}}}"); // 연습 방이 아님
        }
        SendBad(); // 대기실
        rooms.MessageText(host, "{\"type\":\"start\"}");
        SendBad(); // 판 중
        WinRound(g, host.id);
        To(g, "pick");
        SendBad();
        Assert.True(rooms.Has(code));
        Assert.Empty(g.players[guest.id].cards);
        Assert.Null(g.match!.offers.First(o => o.id == guest.id).pick);
        rooms.MessageText(guest, "{\"type\":\"cardHover\",\"i\":1}");
        rooms.MessageText(guest, "{\"type\":\"cardPick\",\"i\":2}");
        Assert.Equal(2, g.match.offers.First(o => o.id == guest.id).pick);
        Assert.Single(g.players[guest.id].cards);
    }

    [Fact]
    public void Lobby_options_and_hidden_characters_are_refused()
    {
        var (rooms, host, _, g) = Room();
        foreach (var m in new[] { "\"setMode\",\"mode\":\"kills\"", "\"setMap\",\"map\":\"pyramid\"", "\"skyStairs\",\"on\":true", "\"hpMode\",\"on\":true", "\"roundEvents\",\"on\":true", "\"fieldItems\",\"on\":true", "\"setChar\",\"char\":\"bard\"" })
            rooms.MessageText(host, $"{{\"type\":{m}}}");
        Assert.Equal(("survival", "mix", false, false, false, false, "tank"), (g.mode, g.mapChoice, g.skyStairs, g.hpMode, g.roundEvents, g.fieldItems, g.players[host.id].@char));
        rooms.MessageText(host, "{\"type\":\"setChar\",\"char\":\"ninja\"}");
        Assert.Equal("ninja", g.players[host.id].@char);
    }

    [Fact]
    public void Practice_room_is_comic_without_a_match_and_can_wear_cards()
    {
        double t = 0;
        var rooms = new Rooms(rng: new Mulberry32(3).AsFunc(), now: () => t += 100, comic: true);
        var c = rooms.Connect(new Sock());
        rooms.MessageText(c, "{\"type\":\"practice\",\"char\":\"ninja\"}");
        var g = c.room!.game;
        Assert.True(g.comic);
        Assert.Equal("roof", g.mapId);
        Assert.False(Snap(g).TryGetProperty("match", out _));
        foreach (var lv in new[] { 1, 2, 0, 1 }) rooms.MessageText(c, $"{{\"type\":\"practiceCard\",\"id\":\"duck\",\"lv\":{lv}}}");
        rooms.MessageText(c, "{\"type\":\"practiceCard\",\"id\":\"nope\",\"lv\":1}");
        rooms.MessageText(c, "{\"type\":\"practiceCard\",\"id\":\"fist\",\"lv\":3}");
        Assert.Equal("[[\"duck\",1,1]]", Snap(g).GetProperty("players")[0].GetProperty("cards").GetRawText());
        var tut = rooms.Connect(new Sock());
        rooms.MessageText(tut, "{\"type\":\"tutorial\"}");
        Assert.False(tut.room!.game.comic); // 튜토리얼 방은 예전 그대로
    }

    // 진짜 서버: 환경 변수를 안 주면 만화 판 (새 방에 봇 3명), TF_CLASSIC=1 이면 예전 방
    [Theory]
    [InlineData("0", 4)]
    [InlineData("1", 1)]
    public async Task Server_is_comic_unless_TF_CLASSIC(string classic, int players)
    {
        using var srv = new ServerProcessTests.Server(new Dictionary<string, string> { ["TF_CLASSIC"] = classic });
        Assert.Equal(classic != "1", srv.Saw("만화 판: 매치 + 카드"));
        Assert.True(srv.Saw("밸런스 표: "));
        Assert.Equal(classic != "1", srv.Saw("튜토리얼 방만")); // 만화 판 대전 방은 밸런스 표를 안 씀
        using var ws = new System.Net.WebSockets.ClientWebSocket();
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(10));
        await ws.ConnectAsync(new Uri($"ws://127.0.0.1:{srv.port}/"), cts.Token);
        await ws.SendAsync(System.Text.Encoding.UTF8.GetBytes("{\"type\":\"create\"}"), System.Net.WebSockets.WebSocketMessageType.Text, true, cts.Token);
        var buf = new byte[1 << 20];
        for (; ; )
        {
            int n = 0;
            System.Net.WebSockets.WebSocketReceiveResult r;
            do
            {
                r = await ws.ReceiveAsync(new ArraySegment<byte>(buf, n, buf.Length - n), cts.Token);
                n += r.Count;
            } while (!r.EndOfMessage);
            var e = JsonDocument.Parse(buf.AsMemory(0, n)).RootElement;
            if (!e.IsType("state")) continue;
            Assert.Equal(classic != "1", e.TryGetProperty("comic", out _));
            Assert.Equal(players, e.GetProperty("players").GetArrayLength());
            return;
        }
    }

    [Fact]
    public void Classic_rooms_ignore_match_messages()
    {
        var (rooms, host, _, g) = Room(comic: false);
        Assert.Empty(g.bots);
        rooms.MessageText(host, "{\"type\":\"addBot\"}");
        rooms.MessageText(host, "{\"type\":\"start\"}");
        rooms.MessageText(host, "{\"type\":\"cardPick\",\"i\":0}");
        Assert.Null(g.match);
        Assert.Equal("playing", g.phase);
    }

    // ---------- 매치 시뮬 (Sim --match on) ----------
    [Fact]
    public void Match_sim_is_seeded_and_independent_of_workers()
    {
        var o = Sim.BotSim.ParseArgs(new[] { "--match", "on", "--rounds", "4", "--players", "2", "--seed", "7", "--workers", "1" });
        string One(int workers)
        {
            o.workers = workers;
            var s = Sim.MatchSim.Summarize(Sim.MatchSim.RunParallel(Sim.MatchSim.Plan(o), o));
            o.workers = 1; // summary.json 의 옵션 줄은 같게
            return Sim.MatchSim.SummaryJson(null, o, s);
        }
        string a = One(1);
        Assert.Equal(a, One(3));
        var row = JsonDocument.Parse(a).RootElement.GetProperty("summary").GetProperty("byN").GetProperty("2");
        Assert.Equal(4, row.Num("matches"));
        Assert.InRange(row.Num("minRounds"), 5, 9); // 먼저 5승, 둘이면 무승부 없이 많아야 9판
    }

    [Fact]
    public void Match_sim_counts_comebacks_cards_and_timeouts()
    {
        static Sim.SimRound R(int win, string? fresh = null) => new()
        {
            lenMs = 1000,
            winSeats = new() { win },
            cards = new[] { new List<string>(), fresh != null ? new List<string> { fresh } : new() },
            fresh = new[] { new List<string>(), fresh != null ? new List<string> { fresh } : new() },
        };
        var job = new Sim.MatchJob(0, 2, 1, new[] { "ninja", "tank" });
        var s = Sim.MatchSim.Summarize(new()
        {
            new() { job = job, rounds = { R(0), R(0), R(1, "duck"), R(1) }, winSeat = 1, trailed = { 1 } }, // 두 승 뒤졌다가 우승
            new() { job = job, rounds = { R(0), R(0) }, winSeat = 0, trailed = { 1 } },
            new() { job = job, rounds = { R(0) }, timeout = true }, // 그만둔 매치: 끝난 판만 세고 역전·길이에서는 뺌
        });
        var r = s.byN[2];
        Assert.Equal((3, 1, 7, 2, 1), (r.matches, r.timeouts, r.rounds, r.trailers, r.comebacks));
        Assert.Equal(1, s.Timeouts);
        Assert.Equal(2.0, s.next["duck"].Ratio, 9); // 한 판 나와 이김 ÷ 기대 0.5
        Assert.Equal(5 / 3.5, r.chars["ninja"].Ratio, 9);
        Assert.Contains("50.0%", Sim.MatchSim.Format(s));
    }

    [Fact]
    public void Match_sim_option_is_off_by_default_and_rejects_nonsense()
    {
        Assert.False(Sim.BotSim.ParseArgs(Array.Empty<string>()).match);
        var o = new JsonOut();
        Sim.BotSim.ParseArgs(new[] { "--match", "off" }).Write(o);
        Assert.DoesNotContain("match", o.ToString());
        foreach (var bad in new[] { "--match yes", "--match on --mode kills", "--match on --hp on", "--match on --balance on" }) Assert.Throws<ArgumentException>(() => Sim.BotSim.ParseArgs(bad.Split(' ')));
        Assert.Throws<ArgumentException>(() => Sim.MatchSim.Plan(Sim.BotSim.ParseArgs(new[] { "--match", "on", "--chars", "bard" })));
    }
}
