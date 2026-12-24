using System.Text.Json;
using Tetrafall.Core;
using Tetrafall.Core.Js;
using Tetrafall.Server;
using Tetrafall.Trace;
using static Tetrafall.Tests.CharKit;

namespace Tetrafall.Tests;

// 만화 판 입력 줄 (Game.Cmd.cs) · 스냅샷 pr · 예측 자료 predict.json
public class CmdTests
{
    static (Game g, Player p) Solo()
    {
        var g = new Game(null, characters: true, comic: true);
        g.AddPlayer(1);
        g.StartPractice();
        g.ResetArena(C.COMIC_MAP, new());
        var p = g.players[1];
        Place(p, 2, 5);
        return (g, p);
    }

    static CmdMsg Cmd(double seq, double fwd = 1, double yaw = 0, params string[] acts) => new() { seq = seq, input = new InputMsg { fwd = fwd, strafe = 0, yaw = yaw, pitch = 0 }, acts = acts.ToList() };

    static JsonElement? Pr(Game g, int id = 1)
    {
        var pl = JsonDocument.Parse(g.Snapshot()).RootElement.GetProperty("players").EnumerateArray().First(e => e.Num("id") == id);
        return pl.TryGetProperty("pr", out var pr) ? pr : null;
    }

    [Fact]
    public void One_input_per_tick_in_order()
    {
        var (g, p) = Solo();
        Assert.Null(Pr(g)); // 번호를 보내기 전에는 없음
        for (int i = 1; i <= 3; i++) Assert.True(g.QueueCmd(1, Cmd(i, 1, i * 0.1)));
        Assert.Equal(0, p.yaw); // 틱이 돌아야 씀
        for (int i = 1; i <= 3; i++)
        {
            g.Tick(TICK);
            Assert.Equal(i * 0.1, p.yaw, 9);
            Assert.Equal(i, Pr(g)!.Value.Num("q"));
        }
        g.Tick(TICK);
        Assert.Equal(3, Pr(g)!.Value.Num("q")); // 줄이 비면 번호는 그대로
    }

    [Fact]
    public void Old_and_duplicate_numbers_are_ignored()
    {
        var (g, p) = Solo();
        Assert.True(g.QueueCmd(1, Cmd(5)));
        foreach (var bad in new[] { 5, 4, 1, 0, -1, 5.5, double.NaN, double.PositiveInfinity, 1e300 }) Assert.False(g.QueueCmd(1, Cmd(bad, -1)));
        Assert.True(g.QueueCmd(1, Cmd(7)));
        g.Tick(TICK);
        g.Tick(TICK);
        Assert.Equal(7, p.cmd!.done);
        Assert.Equal(1, p.input.fwd);
    }

    [Fact]
    public void Flooding_inputs_does_not_walk_faster()
    {
        double Dist(int flood)
        {
            var (g, p) = Solo();
            int seq = 0;
            for (int i = 0; i < flood; i++) g.QueueCmd(1, Cmd(++seq));
            for (int i = 0; i < 30; i++)
            {
                g.QueueCmd(1, Cmd(++seq));
                g.Tick(TICK);
            }
            Assert.True(p.cmd!.queue.Count <= C.CMD_QUEUE_MAX);
            return p.x - 2;
        }
        double normal = Dist(0);
        Assert.Equal(C.MOVE_SPEED, normal, 6);
        Assert.Equal(normal, Dist(100), 9);
    }

    // 줄에서 덜어 낸 입력의 행동은 안 사라짐
    [Fact]
    public void Skipped_inputs_still_run_their_actions()
    {
        var (g, p) = Solo();
        g.QueueCmd(1, Cmd(1, 1, Math.PI / 2, "dash"));
        for (int i = 2; i <= 8; i++) g.QueueCmd(1, Cmd(i, 1, 0));
        g.Tick(TICK);
        Assert.True(p.kby > 4 && Math.Abs(p.kbx) < 1e-6); // 1번 메시지의 방향으로 대시
        Assert.True(p.dashReadyAt > g.time);
    }

    [Fact]
    public void Dash_goes_where_the_same_message_points()
    {
        var (g, p) = Solo();
        g.QueueCmd(1, Cmd(1, 1, 0));
        g.Tick(TICK);
        g.QueueCmd(1, Cmd(2, 1, -Math.PI / 2, "dash"));
        g.Tick(TICK);
        Assert.True(p.kby < -4 && Math.Abs(p.kbx) < 1e-6);
    }

    [Fact]
    public void Empty_queue_repeats_for_a_while_then_stops()
    {
        var (g, p) = Solo();
        g.QueueCmd(1, Cmd(1));
        g.Tick(TICK);
        double x0 = p.x;
        Run(g, 1000);
        Assert.InRange((p.x - x0) / C.MOVE_SPEED * 1000, C.CMD_HOLD_MS - TICK, C.CMD_HOLD_MS + TICK);
        g.QueueCmd(1, Cmd(2, -1));
        g.Tick(TICK);
        Assert.True(p.x < x0 + C.MOVE_SPEED);
        Assert.Equal(-1, p.input.fwd);
    }

    // ---------- 방 메시지 ----------
    sealed class Sock : ISocket
    {
        public readonly List<string> msgs = new();
        public bool Open => true;
        public void Send(string text) => msgs.Add(text);
    }

    [Fact]
    public void Room_messages_queue_reset_and_survive_garbage()
    {
        double t = 0;
        var rooms = new Rooms(rng: new Mulberry32(3).AsFunc(), now: () => t += 100, newToken: () => "tok" + t, comic: true);
        var ws = new Sock();
        var c = rooms.Connect(ws);
        rooms.MessageText(c, "{\"type\":\"practice\"}");
        var g = c.room!.game;
        var p = g.players[c.id];
        foreach (var bad in new[] { "\"1\"", "-1", "0", "1.5", "1e999", "null", "[1]", "{}" }) rooms.MessageText(c, $"{{\"type\":\"input\",\"seq\":{bad},\"fwd\":0,\"acts\":{{\"a\":1}},\"vt\":\"x\"}}");
        Assert.Null(p.cmd?.queue.FirstOrDefault());
        rooms.MessageText(c, "{\"type\":\"input\",\"seq\":1,\"fwd\":1,\"strafe\":0,\"jump\":false,\"yaw\":0.3,\"pitch\":0.1,\"acts\":[\"dash\",\"emote\",5,null,\"push\"],\"vt\":-50}");
        Assert.Equal(new[] { "dash", "push" }, p.cmd!.queue.Peek().acts); // 아는 행동만
        rooms.Tick(TICK);
        Assert.Equal((0.3, 0.1), (p.yaw, p.pitch));
        Assert.True(p.dashReadyAt > g.time);
        Assert.NotNull(p.atk);
        Assert.Equal(1, Pr(g, c.id)!.Value.Num("q"));
        // 끊겼다 돌아오면 (새로고침) 번호가 1부터
        string code = c.room!.code, token = c.room!.seats.Get(c.id)!.token;
        rooms.Disconnect(c);
        Assert.Null(p.cmd);
        var c2 = rooms.Connect(new Sock());
        rooms.MessageText(c2, $"{{\"type\":\"rejoin\",\"code\":\"{code}\",\"token\":\"{token}\"}}");
        rooms.MessageText(c2, "{\"type\":\"input\",\"seq\":1,\"fwd\":-1}");
        rooms.Tick(TICK);
        Assert.Equal(-1, p.input.fwd);
        // 다른 창이 자리를 가져가도 1부터
        var c3 = rooms.Connect(new Sock());
        rooms.MessageText(c3, $"{{\"type\":\"rejoin\",\"code\":\"{code}\",\"token\":\"{token}\"}}");
        rooms.MessageText(c3, "{\"type\":\"input\",\"seq\":1,\"fwd\":0.5}");
        rooms.Tick(TICK);
        Assert.Equal(0.5, p.input.fwd);
        // 번호 없는 입력은 예전처럼 바로
        rooms.MessageText(c3, "{\"type\":\"input\",\"fwd\":0.25}");
        Assert.Equal(0.25, p.input.fwd);
        Assert.True(rooms.Has(code));
    }

    [Fact]
    public void Away_player_is_driven_by_the_proxy_not_the_queue()
    {
        var g = new Game(null, characters: true, comic: true) { rng = new Mulberry32(9).AsFunc() };
        g.AddPlayer(1);
        g.AddPlayer(2);
        g.StartMatch();
        g.QueueCmd(1, Cmd(1));
        g.SetAway(1, true);
        Assert.False(g.QueueCmd(1, Cmd(2)));
        var p = g.players[1];
        double moved = 0;
        for (int i = 0; i < 60 && p.alive; i++)
        {
            double x = p.x, y = p.y;
            g.Tick(TICK);
            moved += Math.Abs(p.x - x) + Math.Abs(p.y - y);
        }
        Assert.True(moved > 1); // 대리 봇이 움직임 (줄이 비었다고 멈추지 않음)
        Assert.Null(p.cmd);
    }

    // ---------- 예측 자료 ----------
    [Fact]
    public void Predict_fixture_is_up_to_date()
    {
        Assert.Equal(11, PredictScenes.ALL.Length);
        Assert.Equal(new[] { "walk", "jump", "jump2", "dash", "wall", "block", "knock", "jumpmult", "gravity", "ziprail", "zipedge" }, PredictScenes.ALL.Select(s => s.id));
        Assert.Equal(PredictScenes.Json(), File.ReadAllText(ComicOffTests.ClientFile("tests/fixtures/predict.json")));
        Assert.Contains($"const ZIP_UP := {C.ZIP_UP:F1} ", File.ReadAllText(ComicOffTests.ClientFile("core/sim_move.gd"))); // 클라에 따로 적은 값이 서버와 같음
    }

    // pr + 입력 + 단단한 칸만으로 서버와 같은 자리가 나오는지 (클라 sim_move.gd 가 할 계산의 본보기). 어느 틱에서 시작해도 됨
    [Fact]
    public void Pr_is_enough_to_resimulate_every_scene()
    {
        var root = JsonDocument.Parse(PredictScenes.Json()).RootElement;
        double tick = root.Num("tick");
        foreach (var s in root.GetProperty("scenes").EnumerateArray())
        {
            var solid = s.GetProperty("cells").EnumerateArray().Select(c => (c[0].GetInt32(), c[1].GetInt32(), c[2].GetInt32())).ToHashSet();
            var steps = s.GetProperty("steps").EnumerateArray().ToList();
            for (int from = 0; from < steps.Count; from += 7)
            {
                var sim = new PrSim(from == 0 ? s.GetProperty("start") : steps[from - 1], solid, s.GetProperty("w").GetInt32(), s.GetProperty("d").GetInt32());
                for (int i = from; i < Math.Min(steps.Count, from + 12); i++)
                {
                    sim.Step(steps[i].GetProperty("in"), tick);
                    double err = Math.Max(Math.Max(Math.Abs(sim.x - steps[i].Num("x")), Math.Abs(sim.y - steps[i].Num("y"))), Math.Abs(sim.z - steps[i].Num("z")));
                    Assert.True(err <= 0.005, $"{s.Str("id")} {from}→{i}: 차이 {err:F4} (예측 {sim.x:F3},{sim.y:F3},{sim.z:F3} / 서버 {steps[i].Num("x"):F3},{steps[i].Num("y"):F3},{steps[i].Num("z"):F3})");
                }
            }
        }
    }

    sealed class PrSim
    {
        public double x, y, z;
        double vz, kx, ky, st, fz, aj, ad, dc, ch, cx, cy, sp, jv, av, gr, ka, ds, dm, am, xm, zip, zx, zy, buffer, t;
        bool g, wb, em;
        readonly HashSet<(int, int, int)> solid;
        readonly int w, d;

        public PrSim(JsonElement s, HashSet<(int, int, int)> solid, int w, int d)
        {
            (x, y, z) = (s.Num("x"), s.Num("y"), s.Num("z"));
            var p = s.GetProperty("pr");
            (vz, kx, ky, st, fz, aj, ad, dc) = (p.Num("vz"), p.Num("kx"), p.Num("ky"), p.Num("st"), p.Num("fz"), p.Num("aj"), p.Num("ad"), p.Num("dc"));
            (ch, cx, cy, sp, jv, av, gr, ka) = (p.Num("ch"), p.Num("cx"), p.Num("cy"), p.Num("sp"), p.Num("jv"), p.Num("av"), p.Num("gr"), p.Num("ka"));
            (ds, dm, am, xm) = (p.Num("ds"), p.Num("dm"), p.Num("am"), p.Num("xm"));
            (g, wb, em) = (p.GetProperty("g").GetBoolean(), p.GetProperty("wb").GetBoolean(), p.GetProperty("em").GetBoolean());
            (zip, zx, zy) = (p.NumOr("zip") ?? 0, p.NumOr("zx") ?? 0, p.NumOr("zy") ?? 0);
            (this.solid, this.w, this.d) = (solid, w, d);
        }

        public void Step(JsonElement n, double tick)
        {
            t += tick; // pr 시각에서 지난 ms
            double yaw = n.Num("yaw"), f = n.Num("fwd"), s = n.Num("strafe");
            double mx = Math.Cos(yaw) * f + Math.Sin(yaw) * s, my = Math.Sin(yaw) * f - Math.Cos(yaw) * s, len = Math.Sqrt(mx * mx + my * my);
            if (len > 0) (mx, my) = (mx / len, my / len);
            bool air2 = false;
            foreach (var a in n.GetProperty("acts").EnumerateArray())
            {
                if (a.GetString() == "jump")
                {
                    if (g) buffer = t + C.JUMP_BUFFER_MS;
                    else air2 = true;
                }
                else if (a.GetString() == "dash" && t >= st && t >= dc && (g || ad > 0))
                {
                    var (dx, dy) = len > 0 ? (mx, my) : (Math.Cos(yaw), Math.Sin(yaw));
                    (kx, ky, dc) = (dx * ds, dy * ds, t + dm);
                    if (!g) ad--;
                }
            }
            if (t < fz) return; // 멈칫 (누른 2단 점프는 남음 — 장면에는 없음)
            double dt = tick / 1000, ix = 0, iy = 0;
            if (g) (aj, ad) = (am, xm);
            if (t < ch) (ix, iy) = (cx * C.TANK_CHARGE_SPEED, cy * C.TANK_CHARGE_SPEED);
            else if (t < zip) (ix, iy) = (zx, zy);
            else if (t >= st && !em)
            {
                (ix, iy) = (mx * C.MOVE_SPEED * sp, my * C.MOVE_SPEED * sp);
                if ((n.GetProperty("jump").GetBoolean() || t < buffer) && g) (vz, g, buffer) = (jv, false, 0);
                else if (air2 && !g && aj > 0) (vz, aj) = (av, aj - 1);
            }
            double damp = Math.Exp(-(g ? C.KB_DAMPING_GROUND : C.KB_DAMPING_AIR * ka) * dt);
            (kx, ky) = (kx * damp, ky * damp);
            if (Math.Abs(kx) < 0.01) kx = 0;
            if (Math.Abs(ky) < 0.01) ky = 0;
            vz -= C.GRAVITY * gr * dt;
            Move(0, (ix + kx) * dt);
            Move(1, (iy + ky) * dt);
            g = false;
            Move(2, vz * dt);
            if (zip > 0 && t >= zip) (vz, g, zip) = (C.ZIP_UP, false, 0); // 매달리기 끝: 위로 튀어 오름
        }

        bool Solid(int cx, int cy, int cz) => cz < 0 ? cx >= 0 && cx < w && cy >= 0 && cy < d : solid.Contains((cx, cy, cz));

        void Move(int axis, double delta)
        {
            if (delta == 0) return;
            if (axis == 0) x += delta;
            else if (axis == 1) y += delta;
            else z += delta;
            const double E = 1e-6, H = C.PLAYER_HALF;
            var hits = new List<int[]>();
            for (int cz = (int)Math.Floor(z + E); cz <= Math.Floor(z + C.PLAYER_HEIGHT - E); cz++)
                for (int yy = (int)Math.Floor(y - H + E); yy <= Math.Floor(y + H - E); yy++)
                    for (int xx = (int)Math.Floor(x - H + E); xx <= Math.Floor(x + H - E); xx++)
                        if (Solid(xx, yy, cz)) hits.Add(new[] { xx, yy, cz });
            if (hits.Count == 0) return;
            if (axis == 2)
            {
                if (delta < 0) (z, g) = (hits.Max(h => h[2]) + 1, true);
                else z = hits.Min(h => h[2]) - C.PLAYER_HEIGHT;
                vz = 0;
                return;
            }
            double v = delta > 0 ? hits.Min(h => h[axis]) - H : hits.Max(h => h[axis]) + 1 + H;
            if (axis == 0) x = v;
            else y = v;
            double speed = Math.Abs(axis == 0 ? kx : ky);
            if (t < st && speed >= C.WALL_BOUNCE_MIN_SPEED)
            {
                if (!wb) (wb, vz, g) = (true, Math.Max(vz, Math.Min(C.WALL_BOUNCE_MAX_UP, speed * C.WALL_BOUNCE_RATIO)), false);
                if (vz > 0) return;
            }
            if (axis == 0) kx = 0;
            else ky = 0;
        }
    }
}
