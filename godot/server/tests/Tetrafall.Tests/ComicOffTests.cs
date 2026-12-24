using System.Text.Json;
using Tetrafall.Core;
using Tetrafall.Core.Js;
using Tetrafall.Server;
using static Tetrafall.Tests.CharKit;

namespace Tetrafall.Tests;

// 만화 판 스위치 (comic) 를 끄면 예전과 글자까지 같음. 34판 해시 (Trace hash·cshash) 와 함께 회귀 그물
public class ComicOffTests
{
    static readonly string[] NEW_KEYS = { "\"comic\"", "\"match\"", "\"roof\"", "\"pr\"", "\"cards\"", "\"dashMax\"", "\"bal\"" };

    static Game Bots(bool comic, int n = 4)
    {
        var g = new Game(null, characters: true, comic: comic) { rng = new Mulberry32(7).AsFunc() };
        for (int i = 0; i < n; i++) g.AddBot();
        g.StartRound();
        return g;
    }

    [Fact]
    public void Snapshot_has_no_comic_keys_when_off()
    {
        var g = Bots(false);
        for (int i = 0; i < 300; i++)
        {
            g.Tick(TICK);
            var s = g.Snapshot(i == 0, o => { o.Key("events").Arr(); foreach (var e in g.DrainEvents()) o.Raw(e); o.EndArr(); });
            foreach (var k in NEW_KEYS) Assert.DoesNotContain(k + ":", s);
            Assert.DoesNotContain("\"type\":\"launch\"", s);
        }
        Assert.All(g.Players(), p => Assert.Null(p.mods));
        Assert.Equal(0, g.edge);
    }

    // 끈 방에 번호 붙은 입력이 와도 예전 처리: 번호·acts 는 안 보고 곧바로 p.input 에
    [Fact]
    public void Seq_input_in_classic_room_is_the_old_input()
    {
        var a = Walk("{\"type\":\"input\",\"fwd\":1,\"strafe\":0,\"jump\":false,\"yaw\":0.5,\"pitch\":0}");
        var b = Walk("{\"type\":\"input\",\"seq\":1,\"fwd\":1,\"strafe\":0,\"jump\":false,\"yaw\":0.5,\"pitch\":0,\"acts\":[\"dash\"],\"vt\":0}");
        Assert.Equal(a, b);
    }

    static string Walk(string input)
    {
        var rooms = new Rooms(rng: new Mulberry32(3).AsFunc(), now: () => 0);
        var ws = new Sock();
        var c = rooms.Connect(ws);
        rooms.MessageText(c, "{\"type\":\"create\",\"name\":\"t\"}");
        c.room!.game.rng = new Mulberry32(5).AsFunc();
        rooms.MessageText(c, "{\"type\":\"addBot\"}");
        rooms.MessageText(c, "{\"type\":\"start\"}");
        rooms.MessageText(c, input);
        for (int i = 0; i < 20; i++) rooms.Tick(TICK);
        return c.room!.game.Snapshot(true);
    }

    sealed class Sock : ISocket
    {
        public bool Open => true;
        public void Send(string text) { }
    }

    [Fact]
    public void Map_names_come_from_the_old_table_except_comic_maps()
    {
        foreach (var id in Maps.MAP_IDS) Assert.Equal(Maps.MAPS[id], Maps.InfoOf(id));
        Assert.Equal(("옥상", "옥상"), Maps.InfoOf(C.COMIC_MAP));
        foreach (var id in C.COMIC_MAPS)
        {
            Assert.Equal((Game.MAP_RULES[id].name, Game.MAP_RULES[id].name), Maps.InfoOf(id));
            Assert.DoesNotContain(id, Maps.MAP_IDS); // 무작위 맵이 난수에 걸려 해시가 바뀌지 않게
            Assert.Empty(Maps.MapColumns(id, 14, 14));
        }
    }

    // godot/client/<rel> (테스트 실행 폴더에서 위로 찾음)
    public static string ClientFile(string rel)
    {
        for (var d = new DirectoryInfo(AppContext.BaseDirectory); d != null; d = d.Parent)
            if (Directory.Exists(Path.Combine(d.FullName, "godot", "client", "core"))) return Path.Combine(d.FullName, "godot", "client", rel);
        throw new DirectoryNotFoundException("godot/client");
    }

    [Fact]
    public void Client_card_table_matches_server()
    {
        var gd = File.ReadAllText(ClientFile("core/cards.gd"));
        foreach (var c in Cards.ALL) Assert.Contains($"\"{c.id}\": {{\"name\": \"{c.name}\", \"desc\": [\"{c.desc1}\", \"{c.desc2}\"]}}", gd);
        Assert.Contains($"const ORDER := [{string.Join(", ", Cards.ALL.Select(c => $"\"{c.id}\""))}]", gd);
        Assert.Equal(new[] { "fist", "bean", "spring", "weight", "fart", "duck", "pot", "echo", "magnet", "balloon", "plant", "swap" }, Cards.ALL.Select(c => c.id));
    }
}
