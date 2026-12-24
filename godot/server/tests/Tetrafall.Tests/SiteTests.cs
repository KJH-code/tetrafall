using System.Text.Json;
using Tetrafall.Core;
using Tetrafall.Core.Js;
using static Tetrafall.Tests.CharKit;
using static Tetrafall.Tests.SubwayTests;

namespace Tetrafall.Tests;

// 공사장 (Game.Site.cs): 철골 단·거푸집 벽·차오르는 시멘트·굳음
public class SiteTests
{
    // 다 철골 꼭대기에 세워 둠 (세 번째 오름까지 안 잠김)
    static Game OnTop(int n)
    {
        var g = Open("site", n);
        foreach (var p in g.Players()) Place(p, g.W / 2.0 + (p.id % 2 == 0 ? -0.6 : 0.6), g.D / 2.0 + (p.id > 2 ? -0.6 : 0.6), 0, g.ColumnTop(g.W / 2, g.D / 2));
        return g;
    }

    [Theory]
    [InlineData(2, 12, 4, 3)]
    [InlineData(3, 14, 4, 3)]
    [InlineData(4, 16, 6, 3)]
    [InlineData(5, 17, 7, 3)]
    [InlineData(6, 18, 6, 3)]
    [InlineData(7, 19, 7, 3)]
    [InlineData(8, 20, 6, 3)]
    public void Layout_for_every_size(int n, int size, int top, int high)
    {
        var g = Open("site", n);
        Assert.Equal(size, g.W);
        int from = (size - top) / 2;
        var props = Snap(g).GetProperty("roof").GetProperty("props").EnumerateArray().Select(q => $"{q.Str("k")} {q.Num("x")},{q.Num("y")} {q.Num("w")}x{q.Num("d")}x{q.Num("h")}").ToArray();
        Assert.Equal(size < 14 ? Array.Empty<string>() : new[] { "drum 1,4 1x1x1", $"drum {size - 2},{size - 5} 1x1x1" }, props);
        for (int x = 0; x < size; x++)
            for (int y = 0; y < size; y++)
            {
                int Out(int v) => Math.Max(0, Math.Max(from - v, v - (from + top - 1))); // 꼭대기에서 몇 칸 밖
                int want = x == 0 || y == 0 || x == size - 1 || y == size - 1 ? 2 : Math.Max(0, high - Math.Max(Out(x), Out(y)));
                if (size >= 14 && ((x == 1 && y == 4) || (x == size - 2 && y == size - 5))) want = 1;
                Assert.True(want == g.ColumnTop(x, y), $"({x},{y}) {g.ColumnTop(x, y)} ≠ {want}");
            }
        SpawnsAreFine(g);
        Assert.Equal((size - 2) * (size - 2), Reach(g, 1, 1));
    }

    [Fact]
    public void Example_snapshot_has_the_same_layout() => SameAsExample(Open("site", 3), "site");

    [Fact]
    public void Timetable_and_heights()
    {
        var g = OnTop(4);
        var ev = new List<(double at, JsonElement e)>();
        var seen = new List<string>();
        double first = C.SITE_FIRST_MS, every = C.SITE_EVERY_MS;
        double[] at = { first, first + every, first + 2 * every, first + 3 * every };
        Assert.Equal(at.Append(at[3] + C.SITE_FAST_MS).Append(at[3] + 2 * C.SITE_FAST_MS), Enumerable.Range(0, 6).Select(Game.SiteAt));
        for (int k = 0; k < 3; k++)
        {
            ev.AddRange(Until(g, at[k] + 700)); // 오르는 중
            var s = Snap(g).GetProperty("site");
            Assert.Equal((k + 1.0, JsonValueKind.Null, k + 3.0), (s.Num("step"), s.GetProperty("in").ValueKind, s.Num("rim")));
            Assert.Equal(k + 0.6, s.Num("top"), 6);
            Assert.InRange(s.Num("z"), k == 0 ? 0.01 : k - 0.4 + 0.1, k + 0.5);
            ev.AddRange(Until(g, at[k] + 1600)); // 다 오름
            s = Snap(g).GetProperty("site");
            Assert.Equal((k + 0.6, k + 1.6), (Math.Round(s.Num("z"), 6), Math.Round(s.Num("top"), 6)));
            Assert.InRange(s.Num("in"), at[k + 1] - at[k] - 1600 - 2 * TICK, at[k + 1] - at[k] - 1600 + 1e-6);
            Assert.Equal(k + 3, g.ColumnTop(0, 5)); // 벽도 한 칸씩
        }
        Assert.Equal(new[] { "mudWarn 1", "mudRise 1", "mudWarn 2", "mudRise 2", "mudWarn 3", "mudRise 3" }, ev.Where(e => e.e.Str("type")!.StartsWith("mud")).Select(e => $"{e.e.Str("type")} {e.e.Num("step")}"));
        foreach (var (a, e) in ev.Where(e => e.e.IsType("mudWarn") || e.e.IsType("mudRise")))
        {
            int k = (int)e.Num("step") - 1;
            Assert.Equal(k + 0.6, e.Num("z"), 6);
            Assert.InRange(a, at[k] - (e.IsType("mudWarn") ? 2000 : 0) - 1e-6, at[k] - (e.IsType("mudWarn") ? 2000 : 0) + 2 * TICK);
        }
        Assert.False(g.lava.active); // 옛 용암은 안 켬
        Assert.Equal(JsonValueKind.Null, Snap(g).GetProperty("roof").GetProperty("warn").ValueKind);
        Assert.All(g.Players(), p => Assert.True(p.alive));
    }

    // 1.5초 잠기면 굳음, 가장 낮은 사람부터 0.6초 간격
    [Fact]
    public void Sets_after_a_while_lowest_first()
    {
        var g = OnTop(4);
        Until(g, C.SITE_FIRST_MS + 9000);
        double t0 = At(g);
        Place(g.players[1], 1.5, 4.5, 0, 1); // 드럼통 위 (1칸)
        Place(g.players[2], 2.5, 11.5, 0);
        Place(g.players[3], 11.5, 2.5, 0);
        g.players[3].damage = 50; // 높이가 같으면 피해가 큰 사람부터
        var ev = Until(g, C.SITE_FIRST_MS + 12500);
        var dead = ev.Where(e => e.e.IsType("death")).ToList();
        Assert.Equal(new[] { 3.0, 2, 1 }, dead.Select(e => e.e.Num("who")));
        Assert.All(dead, e => Assert.Equal("mud", e.e.Str("cause")));
        Assert.InRange(dead[0].at - t0, 1500 - 1e-6, 1500 + 2 * TICK);
        Assert.InRange(dead[1].at - dead[0].at, 600 - 1e-6, 600 + 2 * TICK);
        Assert.InRange(dead[2].at - dead[1].at, 600 - 1e-6, 600 + 2 * TICK);
        Assert.Equal(3, ev.Count(e => e.e.IsType("mudIn")));
        Assert.Equal(("over", 4), (g.phase, g.winnerId));
    }

    [Fact]
    public void Time_in_the_mud_drains_and_walking_is_slow()
    {
        var g = OnTop(4);
        Until(g, C.SITE_FIRST_MS + 2000);
        var p = g.players[1];
        Place(p, 2.5, 11.5, 0);
        Until(g, C.SITE_FIRST_MS + 3000);
        Assert.InRange(p.mud, 1000 - 2 * TICK, 1000 + TICK);
        Assert.InRange(Snap(g).GetProperty("players").EnumerateArray().First(q => q.Num("id") == 1).Num("mud"), 900, 1040);

        // 같은 시간 걸은 거리: 시멘트 속은 절반
        double Walk(double x, double y, double z)
        {
            Place(p, x, y, Math.PI / 2, z);
            p.mud = 0;
            g.HandleInput(1, new InputMsg { fwd = 1, yaw = -Math.PI / 2 });
            double y0 = p.y;
            Until(g, At(g) + 500);
            g.HandleInput(1, new InputMsg());
            return y0 - p.y;
        }
        double wet = Walk(2.5, 11.5, 0);
        g.siteZ = -1;
        var (dry, _) = (Dry(), 0);
        Assert.InRange(wet / dry, 0.45, 0.55);
        double Dry() // 시멘트가 없는 같은 자리
        {
            var h = OnTop(4);
            Place(h.players[1], 2.5, 11.5, Math.PI / 2);
            h.HandleInput(1, new InputMsg { fwd = 1, yaw = -Math.PI / 2 });
            Until(h, 500);
            return 11.5 - h.players[1].y;
        }

        Until(g, At(g) + TICK);
        p.mud = 1000;
        Place(p, 7.6, 7.6, 0, 3); // 나오면 절반 빠르기로 줄어듦
        var ev = Until(g, At(g) + 1000);
        Assert.InRange(p.mud, 500 - 2 * TICK, 500 + 2 * TICK);
        Until(g, At(g) + 1200);
        Assert.Equal(0, p.mud);
        Assert.False(Snap(g).GetProperty("players").EnumerateArray().First(q => q.Num("id") == 1).TryGetProperty("mud", out _));
    }

    [Fact]
    public void Growing_wall_pushes_people_inside()
    {
        var g = OnTop(4);
        Until(g, C.SITE_FIRST_MS - 100);
        Place(g.players[1], 0.5, 0.5, 0, 2); // 벽 모퉁이 위
        Place(g.players[2], 15.4, 7, 0, 2);
        Place(g.players[3], 1.31, 9, 0); // 벽 안쪽 바닥에 붙어 선 사람은 그대로
        Until(g, C.SITE_FIRST_MS + 200);
        Assert.Equal(1, g.siteZ > 0 ? 1 : 0);
        foreach (int id in new[] { 1, 2 })
        {
            var p = g.players[id];
            Assert.InRange(p.x, 1.3, 14.7);
            Assert.InRange(p.y, 1.3, 14.7);
            Assert.Empty(g.OverlappingSolid(g.Aabb(p)));
        }
        Assert.InRange(g.players[3].x, 1.3, 1.32);
    }

    // 벽 위에서만 버티려는 사람·봇도 끝이 남
    [Fact]
    public void Nobody_can_wait_on_the_wall()
    {
        var g = Open("site", 4);
        while (g.phase == "playing" && At(g) < 60000)
        {
            foreach (var p in g.Players().Where(p => p.alive && At(g) < 60000 && p.z >= g.ColumnTop(0, 0) - 0.01)) (p.kbx, p.kby) = (0, 0);
            if (At(g) < 100) foreach (var p in g.Players()) Place(p, p.id % 2 == 0 ? 0.5 : 13.5, 2 + 2 * p.id, 0, 2);
            g.Tick(TICK);
        }
        Assert.Equal("over", g.phase);
        for (uint seed = 1; seed <= 4; seed++)
        {
            g = Open("site", 4, bots: true, seed: seed);
            foreach (var p in g.Players()) Place(p, p.slot % 2 == 0 ? 0.5 : 13.5, 3 + 2 * p.slot, 0, 2);
            Until(g, 60000);
            Assert.True(g.phase == "over", $"시드 {seed}: 60초에 안 끝남");
        }
    }

    [Fact]
    public void Duck_saves_and_starts_over()
    {
        var g = OnTop(4);
        g.GiveCard(g.players[1], "duck");
        Until(g, C.SITE_FIRST_MS + 2000);
        Place(g.players[1], 2.5, 11.5, 0);
        var ev = Until(g, C.SITE_FIRST_MS + 3700);
        Assert.Equal(1, Assert.Single(ev, e => e.e.IsType("mudSave")).e.Num("who"));
        Assert.True(g.players[1].alive);
        Assert.InRange(g.players[1].mud, 0, 300);
    }

    // 연습: 철골 꼭대기가 남을 때까지 오르고 빠졌다가 처음부터
    [Fact]
    public void Practice_cement_drains_and_repeats()
    {
        var g = new Game(null, characters: true, comic: true) { rng = new Mulberry32(5).AsFunc() };
        g.AddPlayer(1);
        Assert.True(g.StartPractice());
        Assert.True(g.SetMap("site"));
        var steps = new HashSet<double>();
        int drops = 0;
        double last = -1;
        for (double t = 0; t < 80000; t += TICK)
        {
            g.Tick(TICK);
            if (g.siteZ < last) drops++;
            last = g.siteZ;
            steps.Add(Snap(g).GetProperty("site").Num("step"));
        }
        Assert.Equal((int)(80000 / Game.SiteAt(3)), drops); // 연습 (16칸) 은 세 번 오르고 네 번째 오를 때마다 다시
        Assert.Equal(3, steps.Max());
        Assert.True(steps.Contains(0) && g.phase == "playing");
        Assert.Equal(2 + Snap(g).GetProperty("site").Num("step"), g.ColumnTop(0, 0));
    }
}
