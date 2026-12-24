using System.Text.Json;
using Tetrafall.Core;
using Tetrafall.Core.Js;
using Tetrafall.Trace;
using static Tetrafall.Tests.CharKit;

namespace Tetrafall.Tests;

// 맵 규칙표 (Game.MapRules.cs) 와 난간 부수기 한 함수 (Game.Roof.cs BreakRail), 해시 도구의 --map·--chars
public class MapRuleTests
{
    // 사람 2명 판 (10칸, 블록은 안 떨어짐). map 은 고르는 길 (SetMap) 을 안 거치고 바로 넣음
    static Game On(string map)
    {
        var g = new Game(null, characters: true, comic: true) { rng = new Mulberry32(11).AsFunc() };
        g.AddPlayer(1);
        g.AddPlayer(2);
        Assert.True(g.StartRound());
        g.nextSpawnAt = double.PositiveInfinity;
        g.mapId = map;
        g.DrainEvents();
        return g;
    }

    static List<JsonElement> Events(Game g, string type) => g.DrainEvents().Select(e => JsonDocument.Parse(e).RootElement).Where(e => e.Str("type") == type).ToList();

    [Fact]
    public void Rule_table()
    {
        Assert.Equal(new[] { new MapRule("roof", "옥상", true, true, false), new MapRule("subway", "지하철", true, false, true), new MapRule("site", "공사장", false, false, false) }, Game.MAP_RULES.Values);
        Assert.All(Game.MAP_RULES, kv => Assert.Equal(kv.Key, kv.Value.id));
        Assert.All(Game.MAP_RULES.Keys, id => Assert.DoesNotContain(id, Maps.MAP_IDS)); // 무작위 맵이 난수에 걸려 예전 판 해시가 바뀌지 않게
        Assert.Equal("roof", On("roof").Rule.id);
        Assert.Equal("roof", On("flat").Rule.id); // 표에 없는 맵 (튜토리얼 평지) 은 옥상 규칙
    }

    // 바깥 줄이 무너지는 맵과 아닌 맵: 첫 줄 예고 시각과 그 뒤
    [Theory]
    [InlineData("roof", true)]
    [InlineData("subway", true)]
    [InlineData("site", false)]
    public void Crumble_follows_the_rule(string map, bool crumble)
    {
        var g = On(map);
        g.time = g.roundStartTime + g.CrumbleAt(0) - C.CRUMBLE_WARN_MS / 2;
        Assert.Equal(crumble, g.CrumbleWarn() != null);
        g.time = g.roundStartTime + g.CrumbleAt(g.CrumbleMax());
        Assert.Equal(crumble, g.CrumbleWarn() != null);
    }

    [Fact]
    public void BreakRail_opens_the_column_once_and_tells_who()
    {
        var g = On("roof");
        g.grid[g.Idx(0, 2, C.RAIL_H)] = Pieces.CELL.SHAPE_BASE; // 난간 위에 얹힌 블록
        Assert.True(g.BreakRail(0, 2, 2));
        Assert.Equal(Game.RAIL_NONE, g.RailAt(0, 2));
        Assert.Equal(0, g.ColumnTop(0, 2));
        var e = Assert.Single(Events(g, "railBreak"));
        Assert.Equal((0.0, 2.0, 2.0, -1.0, 0.0), (e.Num("x"), e.Num("y"), e.Num("who"), e.Num("dx"), e.Num("dy"))); // 방향을 안 주면 바깥쪽
        Assert.False(g.BreakRail(0, 2, 2)); // 이미 구멍
        Assert.False(g.BreakRail(5, 0, 2)); // 처음부터 구멍 (12칸 판 변 가운데)
        Assert.False(g.BreakRail(3, 3, 2)); // 난간 줄이 아님
        Assert.Empty(g.DrainEvents());
        Assert.True(g.BreakRail(11, 11, 1, 0.6, 0.8)); // 모퉁이, 방향을 주면 그대로
        e = Assert.Single(Events(g, "railBreak"));
        Assert.Equal((0.6, 0.8), (e.Num("dx"), e.Num("dy")));
    }

    // 난간이 없는 맵에서 판을 열면: 난간 글자는 비고 부술 것도 없음
    [Theory]
    [InlineData("subway")]
    [InlineData("site")]
    public void Maps_without_rails(string map)
    {
        var g = On("roof");
        g.EndRound(null);
        g.mapId = g.mapChoice = map;
        typeof(Game).GetMethod("RoofBuild", System.Reflection.BindingFlags.NonPublic | System.Reflection.BindingFlags.Instance)!.Invoke(g, null);
        Assert.Empty(g.rails);
        Assert.Empty(g.props); // 옥상 소품은 안 놓음
        Assert.False(g.BreakRail(0, 2, 1));
    }

    [Fact]
    public void Hash_tool_takes_map_and_chars()
    {
        var sc = Scenarios.COMIC[2] with { maxTicks = 90 };
        string roof = Scenarios.HashComic(sc, out _, out _, null, "roof", new[] { "ninja", "tank" });
        Assert.Equal(roof, Scenarios.HashComic(sc, out _, out _, null, "roof", new[] { "ninja", "tank" }));
        var chars = new HashSet<string>();
        Assert.NotEqual(roof, Scenarios.HashComic(sc, out _, out _, snap =>
        {
            foreach (var p in JsonDocument.Parse(snap).RootElement.GetProperty("players").EnumerateArray()) chars.Add(p.Str("char")!);
        }, "roof", new[] { "tank" }));
        Assert.Equal(new[] { "tank" }, chars);
        Assert.Throws<ArgumentException>(() => Scenarios.HashComic(sc, out _, out _, null, "없는맵", null));
        Assert.Throws<ArgumentException>(() => Scenarios.HashComic(sc, out _, out _, null, null, new[] { "없는캐릭터" }));
    }

    // 클라 단위가 서버 없이 쓰는 예시 스냅샷 (godot/client/tools/map_shot.gd --write): 칸 이름이 진짜 스냅샷에 있는 것이거나 약속 (interfaces-2.md C) 의 새 칸
    [Theory]
    [InlineData("subway", "sub")]
    [InlineData("site", "site")]
    public void Example_snapshots_use_real_names(string map, string extra)
    {
        static HashSet<string> Keys(JsonElement o) => o.EnumerateObject().Select(k => k.Name).ToHashSet();
        var real = JsonDocument.Parse(On("roof").Snapshot(true, o => o.Key("events").Arr().EndArr())).RootElement;
        foreach (var at in JsonDocument.Parse(File.ReadAllText(ComicOffTests.ClientFile($"tests/fixtures/map_{map}.json"))).RootElement.EnumerateObject())
        {
            var st = at.Value;
            Assert.Equal(new[] { extra }, Keys(st).Except(Keys(real)));
            Assert.Empty(Keys(st.GetProperty("round")).Except(Keys(real.GetProperty("round"))));
            Assert.Empty(Keys(st.GetProperty("match")).Except(Keys(real.GetProperty("match"))));
            Assert.Equal(Keys(real.GetProperty("roof")), Keys(st.GetProperty("roof")));
            foreach (var p in st.GetProperty("players").EnumerateArray()) Assert.Empty(Keys(p).Except(Keys(real.GetProperty("players")[0])).Except(new[] { "mud" }));
            Assert.Equal(Game.MAP_RULES[map].name, st.GetProperty("map").Str("name"));
            Assert.Equal(st.GetProperty("field").Num("w") * st.GetProperty("field").Num("d") * st.GetProperty("field").Num("h"), st.GetProperty("grid").GetArrayLength());
        }
    }

    // 넓은 판: 만화 판 매치만 COMIC_FIELD_SIZES, 연습 방은 혼자여도 16칸. 예전 판과 튜토리얼 (만화 방에서도 예전 판으로 엶) 은 그대로
    [Fact]
    public void Field_size_follows_the_players()
    {
        Assert.Equal(new[] { 12, 14, 16, 17, 18, 19, 20 }, Enumerable.Range(2, 7).Select(n => SubwayTests.Open("roof", n).W));
        int[] old = { 10, 12, 14, 16, 17, 18, 19 };
        for (int n = 1; n <= 8; n++)
        {
            var g = new Game(null, characters: true);
            for (int i = 1; i <= n; i++) g.AddPlayer(i);
            Assert.Equal(old[Math.Max(0, n - 2)], g.FieldSizeFor(n));
            if (n > 1) Assert.True(g.StartRound());
            Assert.Equal(old[Math.Max(0, n - 2)], g.W);
        }
        foreach (var map in C.COMIC_MAPS)
        {
            var g = new Game(null, characters: true, comic: true);
            g.AddPlayer(1);
            Assert.True(g.StartPractice());
            Assert.True(g.SetMap(map));
            Assert.Equal((16, 16), (g.W, g.D));
            SubwayTests.SpawnsAreFine(g);
        }
        var t = new Game(null, characters: true);
        t.AddPlayer(1);
        Assert.True(t.StartTutorial(1));
        Assert.Equal(10, t.W);
    }
}
