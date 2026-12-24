using System.Text.Json;
using System.Text.RegularExpressions;
using Tetrafall.Core;
using Tetrafall.Core.Js;
using Tetrafall.Server;
using static Tetrafall.Tests.CharKit;

namespace Tetrafall.Tests;

// 꾸미기 (Looks.cs): 모자·승리 자세. 이름표일 뿐 판 결과에는 아무 일도 안 함
public class LookTests
{
    sealed class Sock : ISocket
    {
        public bool Open => true;
        public void Send(string text) { }
    }

    static (Rooms rooms, Conn host, Game g) Room(string first = "\"create\"", bool comic = true)
    {
        double t = 0;
        var rooms = new Rooms(rng: new Mulberry32(3).AsFunc(), now: () => t += 100, comic: comic);
        var c = rooms.Connect(new Sock());
        rooms.MessageText(c, $"{{\"type\":{first}}}");
        return (rooms, c, c.room!.game);
    }

    static void Look(Rooms rooms, Conn c, string body) => rooms.MessageText(c, $"{{\"type\":\"setLook\",{body}}}");

    static JsonElement Me(Game g, int id) => JsonDocument.Parse(g.Snapshot()).RootElement.GetProperty("players").EnumerateArray().First(p => p.Num("id") == id);

    static void To(Game g, string stage)
    {
        for (double t = 0; t < 20000 && g.match?.stage != stage; t += TICK) g.Tick(TICK);
        Assert.Equal(stage, g.match?.stage);
    }

    [Fact]
    public void Look_is_worn_and_taken_off_and_only_then_in_the_snapshot()
    {
        var (rooms, host, g) = Room();
        Assert.False(Me(g, host.id).TryGetProperty("hat", out _));
        Assert.False(Me(g, host.id).TryGetProperty("pose", out _));
        Look(rooms, host, "\"hat\":\"selfie\",\"pose\":\"dance\"");
        Assert.Equal(("selfie", "dance"), (Me(g, host.id).Str("hat"), Me(g, host.id).Str("pose")));
        Look(rooms, host, "\"hat\":\"\",\"pose\":\"kiss\"");
        Assert.False(Me(g, host.id).TryGetProperty("hat", out _));
        Assert.Equal("kiss", Me(g, host.id).Str("pose"));
        Look(rooms, host, "\"hat\":\"\",\"pose\":\"\"");
        Assert.False(Me(g, host.id).TryGetProperty("pose", out _));
        Assert.DoesNotContain("\"hat\"", g.Snapshot());
    }

    [Theory]
    [InlineData("\"hat\":\"nope\",\"pose\":\"kiss\"")] // 하나라도 모르면 전체 무시
    [InlineData("\"hat\":\"cone\",\"pose\":\"nope\"")]
    [InlineData("\"hat\":\"crown\",\"pose\":\"\"")] // 왕관은 고를 수 없음
    [InlineData("\"hat\":3,\"pose\":\"\"")]
    [InlineData("\"hat\":\"cone\",\"pose\":7")]
    [InlineData("\"hat\":[\"cone\"],\"pose\":\"\"")]
    [InlineData("\"hat\":null,\"pose\":null")]
    [InlineData("\"hat\":\"cone\"")]
    [InlineData("\"hat\":\"CONE\",\"pose\":\"\"")]
    public void Unknown_ids_and_other_types_are_ignored(string body)
    {
        var (rooms, host, g) = Room();
        Look(rooms, host, "\"hat\":\"bowl\",\"pose\":\"shake\"");
        Look(rooms, host, body);
        Look(rooms, host, $"\"hat\":\"{new string('가', 3000)}\",\"pose\":\"\"");
        Assert.Equal(("bowl", "shake"), (g.players[host.id].hat, g.players[host.id].pose));
    }

    [Fact]
    public void Look_is_locked_during_the_match_and_open_on_the_cover()
    {
        var (rooms, host, g) = Room();
        Look(rooms, host, "\"hat\":\"rail\",\"pose\":\"\"");
        rooms.MessageText(host, "{\"type\":\"start\"}");
        void Locked(string at)
        {
            Look(rooms, host, "\"hat\":\"cone\",\"pose\":\"kiss\"");
            Assert.True((g.players[host.id].hat, g.players[host.id].pose) == ("rail", ""), at);
        }
        Locked("카운트다운");
        while (g.phase == "countdown") g.Tick(TICK);
        Locked("판 중");
        g.match!.goal = 1;
        foreach (var p in g.Participants()) if (p.id != host.id) g.Kill(p, "fall");
        g.CheckRoundEnd();
        Locked("판 끝");
        To(g, "cover");
        Look(rooms, host, "\"hat\":\"cone\",\"pose\":\"kiss\"");
        Assert.Equal(("cone", "kiss"), (g.players[host.id].hat, g.players[host.id].pose));
        while (g.match != null) g.Tick(TICK);
        Look(rooms, host, "\"hat\":\"gimbap\",\"pose\":\"kiss\"");
        Assert.Equal("gimbap", g.players[host.id].hat);
    }

    [Fact]
    public void Someone_who_joins_mid_match_brings_their_look_and_practice_is_always_open()
    {
        var (rooms, host, g) = Room();
        rooms.MessageText(host, "{\"type\":\"start\"}");
        var late = rooms.Connect(new Sock());
        rooms.MessageText(late, $"{{\"type\":\"join\",\"code\":\"{host.room!.code}\"}}");
        Look(rooms, late, "\"hat\":\"fart\",\"pose\":\"\""); // 아직 한 판도 안 뜀 (캐릭터·색과 같은 때)
        Assert.Equal("fart", g.players[late.id].hat);
        var (pr, me, pg) = Room("\"practice\",\"char\":\"ninja\"");
        for (int i = 0; i < 300 && pg.phase != "playing"; i++) pg.Tick(TICK);
        Look(pr, me, "\"hat\":\"throw\",\"pose\":\"\"");
        Assert.Equal("throw", pg.players[me.id].hat);
        var (cr, ch, cg) = Room(comic: false);
        Look(cr, ch, "\"hat\":\"throw\",\"pose\":\"\"");
        Assert.DoesNotContain("\"hat\"", cg.Snapshot());
    }

    // 능력 없음: 모자·자세를 다 쓴 봇 매치 = 안 쓴 봇 매치 (꾸밈 칸만 빼면 글자까지)
    [Fact]
    public void Hats_do_not_change_the_match()
    {
        List<string> Run(bool worn)
        {
            var rnd = new Mulberry32(77);
            var g = new Game(null, characters: true, countdownMs: 0, comic: true) { rng = rnd.AsFunc(), matchRng = new Mulberry32(78).AsFunc() };
            for (int i = 0; i < 8; i++) g.AddBot();
            int k = 0;
            foreach (var p in g.Players()) if (worn) Assert.True(g.SetLook(p.id, Looks.HATS[k % Looks.HATS.Length], Looks.POSES[k++ % Looks.POSES.Length]));
            g.StartMatch();
            var o = new List<string>();
            for (int i = 0; i < 1500; i++)
            {
                g.Tick(TICK);
                var e = string.Join("", g.DrainEvents());
                if (i % 10 == 0) o.Add(g.Snapshot() + e);
            }
            return o;
        }
        var plain = Run(false);
        var hats = Run(true);
        Assert.Contains("\"hat\":\"rail\",\"pose\":\"shake\"", hats[0]);
        Assert.Equal(plain, hats.Select(s => Regex.Replace(s, ",\"hat\":\"\\w+\",\"pose\":\"\\w+\"", "")).ToList());
    }

    [Fact]
    public void Client_lists_match_the_server()
    {
        var gd = File.ReadAllText(ComicOffTests.ClientFile("chars/hats.gd"));
        string[] Ids(string table) => Regex.Matches(Regex.Match(gd, $"^const {table} := \\{{(.*?)^\\}}", RegexOptions.Multiline | RegexOptions.Singleline).Groups[1].Value, "^\\t\"(\\w*)\": \\{", RegexOptions.Multiline).Select(m => m.Groups[1].Value).ToArray();
        Assert.Equal(Looks.HATS, Ids("HATS"));
        Assert.Equal(new[] { "" }.Concat(Looks.POSES), Ids("POSES"));
    }
}
