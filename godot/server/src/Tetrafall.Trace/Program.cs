using System.Diagnostics;
using System.Security.Cryptography;
using System.Text;
using Tetrafall.Trace;

// C# 판 기록 (JS godot/server/tools/trace.mjs · tools/game-hash.js 와 같은 판):
//   dotnet run --project src/Tetrafall.Trace -- --list
//   dotnet run --project src/Tetrafall.Trace -- trace <번호|이름 일부|s각본번호|cCS번호> cs.jsonl [--ticks N] → node tools/trace-diff.mjs js.jsonl cs.jsonl
//   dotnet run --project src/Tetrafall.Trace -- logs <폴더>                                  → 34판 로그를 방 로그 파일 모양으로 (tools/scenario-logs.mjs 와 같은 파일, npm run stats 비교)
//   dotnet run --project src/Tetrafall.Trace -- hash [--verbose]                             → node tools/game-hash.js 와 같은 해시면 34판 동등
//   dotnet run --project src/Tetrafall.Trace -- cshash [--verbose] [--write <경로>]          → 고도 판 전용 CS 판 해시 (C# 자체 기준선, fixtures/cs-hash.json)
//   dotnet run --project src/Tetrafall.Trace -- comichash [--verbose] [--write <경로>] [--map roof] [--chars ninja,tank] → 만화 판 (매치 + 카드 + 맵) 해시 (C# 자체 기준선, fixtures/comic-hash.json).
//                                                                                              --map·--chars 를 주면 그 맵·캐릭터로만 → 새 맵·캐릭터가 더해져도 옥상 + 닌자·탱크가 그대로인지 봄
//   dotnet run --project src/Tetrafall.Trace -- cards [--gd <경로>] [--check]                → 카드 12장 이름·설명 (Cards.cs) 을 클라 표 godot/client/core/cards.gd 로. --check 는 다르면 종료 코드 1
//   dotnet run --project src/Tetrafall.Trace -- predict [--write <경로>] [--check]           → 이동 예측 정답 자료 godot/client/tests/fixtures/predict.json (C# 이동 규칙 11장면, 틱마다)
var a = args.ToList();
if (a.Count == 0 || a[0] == "--list")
{
    for (int i = 0; i < Scenarios.ALL.Count; i++)
    {
        var s = Scenarios.ALL[i];
        Console.WriteLine($"{i}\t{s.name}\t맵 {s.map}\t시드 {s.seed}");
    }
    for (int i = 0; i < Scenarios.SCRIPTED.Count; i++) Console.WriteLine($"s{i}\t{Scenarios.SCRIPTED[i].name}\t맵 {Scenarios.SCRIPTED[i].map}\t시드 {Scenarios.SCRIPTED[i].seed}");
    for (int i = 0; i < Scenarios.CS.Count; i++) Console.WriteLine($"c{i}\t{Scenarios.CS[i].name}\t맵 {Scenarios.CS[i].map}\t시드 {Scenarios.CS[i].seed}");
    return 0;
}
int maxTicks = int.MaxValue;
int ti = a.IndexOf("--ticks");
if (ti >= 0)
{
    maxTicks = int.Parse(a[ti + 1]);
    a.RemoveRange(ti, 2);
}
if (a[0] == "trace")
{
    string key = a.Count > 1 ? a[1] : "0";
    if (key.StartsWith("tut:")) // 튜토리얼 판: trace tut:<캐릭터> (tools/tutorial-trace.mjs <캐릭터>)
    {
        string tp = a.Count > 2 ? a[2] : "cs.jsonl";
        using var tw = new StreamWriter(tp, false, new UTF8Encoding(false)) { NewLine = "\n" };
        try
        {
            var r = Scenarios.RunTutorial(key[4..], (t, logs, snap) => tw.WriteLine(Scenarios.TraceLine(t, logs, snap)), maxTicks);
            Console.WriteLine($"튜토리얼 {key[4..]}: {r.ticks}틱 {(r.done ? "끝" : "못 끝냄")} [{string.Join(" ", r.results)}] → {tp}");
        }
        catch (NotImplementedException e)
        {
            tw.Flush();
            Console.WriteLine($"튜토리얼 {key[4..]}: 여기서 멈춤 — {e.Message} → {tp} (그 앞까지)");
            return 2;
        }
        return 0;
    }
    bool scripted = key.Length > 1 && key[0] == 's' && key[1..].All(char.IsDigit);
    string name = scripted ? Scenarios.FindScripted(key).name : Scenarios.Find(key).name;
    string outPath = a.Count > 2 ? a[2] : "cs.jsonl";
    using var w = new StreamWriter(outPath, false, new UTF8Encoding(false)) { NewLine = "\n" };
    Action<int, List<string>, string> line = (t, logs, snap) => w.WriteLine(Scenarios.TraceLine(t, logs, snap));
    try
    {
        var (ticks, phase) = scripted ? Scenarios.RunScripted(Scenarios.FindScripted(key), line, maxTicks) : Scenarios.Run(Scenarios.Find(key), line, maxTicks);
        Console.WriteLine($"{name}: {ticks}틱 {phase} → {outPath}");
    }
    catch (NotImplementedException e)
    {
        w.Flush();
        Console.WriteLine($"{name}: 여기서 멈춤 — {e.Message} → {outPath} (그 앞까지)");
        return 2;
    }
    return 0;
}
if (a[0] == "logs")
{
    string dir = a.Count > 1 ? a[1] : "cs-logs";
    Directory.CreateDirectory(dir);
    for (int i = 0; i < Scenarios.ALL.Count; i++)
    {
        var lines = new StringBuilder();
        Scenarios.Run(Scenarios.ALL[i], (t, logs, snap) => { foreach (var l in logs) lines.Append("[0시 0분 0초] ").Append(l).Append('\n'); });
        File.WriteAllText(Path.Combine(dir, $"{i:00}_S{i:000}.txt"), lines.ToString(), new UTF8Encoding(false));
    }
    Console.WriteLine($"{Scenarios.ALL.Count}판 → {dir}");
    return 0;
}
if (a[0] == "hash")
{
    bool verbose = a.Contains("--verbose");
    using var all = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
    var sw = Stopwatch.StartNew();
    foreach (var sc in Scenarios.ALL)
    {
        string hx;
        int ticks;
        string phase;
        try
        {
            hx = Scenarios.Hash(sc, out ticks, out phase);
        }
        catch (NotImplementedException e)
        {
            Console.WriteLine($"(못 돎) {sc.name}: {e.Message}");
            return 2;
        }
        all.AppendData(Encoding.UTF8.GetBytes(hx));
        if (verbose) Console.WriteLine($"{hx[..16]}  {ticks,5}틱 {phase,-8} {sc.name}");
    }
    Console.WriteLine($"판 {Scenarios.ALL.Count}개 해시 {Convert.ToHexString(all.GetHashAndReset()).ToLowerInvariant()} ({sw.Elapsed.TotalSeconds:F1}초)");
    return 0;
}
if (a[0] is "cshash" or "comichash")
{
    // 고도 판 전용 C# 자체 기준선: 판마다 해시는 hash 와 같은 방식, 전체는 판 해시 글자를 이어 sha256.
    // --write: [[이름, 해시, 틱, phase], …] 한 판 한 줄 (BOM 없는 UTF-8, \n) → tests/Tetrafall.Tests/fixtures/cs-hash.json
    bool comic = a[0] == "comichash", verbose = a.Contains("--verbose");
    int wi = a.IndexOf("--write");
    string? writePath = wi >= 0 && wi + 1 < a.Count && !a[wi + 1].StartsWith("--") ? a[wi + 1] : null; // --write --verbose 를 경로로 안 받음
    if (wi >= 0 && writePath == null)
    {
        Console.Error.WriteLine($"{a[0]} --write <경로>");
        return 1;
    }
    string? Opt(string name) => a.IndexOf(name) is >= 0 and var i ? i + 1 < a.Count && !a[i + 1].StartsWith("--") ? a[i + 1] : "" : null; // 값이 빠졌으면 "" → 아래에서 '없음' 오류
    string? map = Opt("--map");
    string[]? chars = Opt("--chars")?.Split(',', StringSplitOptions.RemoveEmptyEntries);
    if (!comic && (map != null || chars != null))
    {
        Console.Error.WriteLine("--map·--chars 는 comichash 만");
        return 1;
    }
    using var all = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
    var sw = Stopwatch.StartNew();
    var rows = new List<string>();
    long tickSum = 0;
    int count = comic ? Scenarios.COMIC.Count : Scenarios.CS.Count;
    for (int i = 0; i < count; i++)
    {
        string name = comic ? Scenarios.COMIC[i].name : Scenarios.CS[i].name;
        string hx, phase;
        int ticks;
        try
        {
            hx = comic ? Scenarios.HashComic(Scenarios.COMIC[i], out ticks, out phase, null, map, chars) : Scenarios.Hash(Scenarios.CS[i], out ticks, out phase);
        }
        catch (ArgumentException e)
        {
            Console.Error.WriteLine(e.Message);
            return 1;
        }
        all.AppendData(Encoding.UTF8.GetBytes(hx));
        tickSum += ticks;
        rows.Add(new Tetrafall.Core.Js.JsonOut().Arr().Str(name).Str(hx).Num(ticks).Str(phase).EndArr().ToString());
        if (verbose) Console.WriteLine($"{hx[..16]}  {ticks,5}틱 {phase,-8} {name}");
    }
    if (writePath != null)
    {
        File.WriteAllText(writePath, "[\n" + string.Join(",\n", rows) + "\n]\n", new UTF8Encoding(false));
        if (verbose) Console.WriteLine($"→ {writePath}");
    }
    Console.WriteLine($"{(comic ? "만화" : "cs")} 판 {count}개 해시 {Convert.ToHexString(all.GetHashAndReset()).ToLowerInvariant()} (틱 합 {tickSum}, {sw.Elapsed.TotalSeconds:F1}초)");
    return 0;
}
if (a[0] == "cards")
{
    // 경로를 안 주면 레포의 클라 표 (어느 폴더에서 돌려도 위로 찾음)
    int gi = a.IndexOf("--gd");
    string path = gi >= 0 && gi + 1 < a.Count && !a[gi + 1].StartsWith("--") ? a[gi + 1] : ClientPath("core/cards.gd");
    string text = CardsGd();
    if (a.Contains("--check"))
    {
        bool same = File.Exists(path) && File.ReadAllText(path) == text;
        Console.WriteLine(same ? $"카드 표 같음: {path}" : $"카드 표가 다름: {path} — cards --gd 로 다시 만들 것");
        return same ? 0 : 1;
    }
    File.WriteAllText(path, text, new UTF8Encoding(false));
    Console.WriteLine($"카드 {Tetrafall.Core.Cards.ALL.Length}장 → {path}");
    return 0;
}
if (a[0] == "predict")
{
    int wi = a.IndexOf("--write");
    string path = wi >= 0 && wi + 1 < a.Count && !a[wi + 1].StartsWith("--") ? a[wi + 1] : ClientPath("tests/fixtures/predict.json");
    string text = PredictScenes.Json();
    if (a.Contains("--check"))
    {
        bool same = File.Exists(path) && File.ReadAllText(path) == text;
        Console.WriteLine(same ? $"예측 자료 같음: {path}" : $"예측 자료가 다름: {path} — predict 로 다시 만들 것");
        return same ? 0 : 1;
    }
    File.WriteAllText(path, text, new UTF8Encoding(false));
    Console.WriteLine($"예측 장면 {PredictScenes.ALL.Length}개 ({new FileInfo(path).Length / 1024}KB) → {path}");
    return 0;
}
Console.Error.WriteLine("명령: --list | trace <번호|c번호> <출력> [--ticks N] | hash [--verbose] | cshash [--verbose] [--write <경로>] | comichash [--verbose] [--write <경로>] [--map <맵>] [--chars <캐릭터,…>] | cards [--gd <경로>] [--check] | predict [--write <경로>] [--check]");
return 1;

static string CardsGd()
{
    static string Q(string v) => "\"" + v.Replace("\\", "\\\\").Replace("\"", "\\\"") + "\"";
    var sb = new StringBuilder();
    sb.Append("extends RefCounted\n");
    sb.Append("# 만들어진 파일 — 고치지 않음. 원본은 godot/server/src/Tetrafall.Core/Cards.cs\n");
    sb.Append("# 다시 만들기: (godot/server 에서) dotnet run --project src/Tetrafall.Trace -- cards --gd ../client/core/cards.gd\n\n");
    sb.Append("const CARDS := {\n");
    foreach (var c in Tetrafall.Core.Cards.ALL) sb.Append($"\t{Q(c.id)}: {{\"name\": {Q(c.name)}, \"desc\": [{Q(c.desc1)}, {Q(c.desc2)}]}},\n");
    sb.Append("}\n\nconst ORDER := [").Append(string.Join(", ", Tetrafall.Core.Cards.ALL.Select(c => Q(c.id)))).Append("]\n");
    return sb.ToString();
}

// godot/client/<rel> — 지금 폴더나 실행 파일 폴더에서 위로 찾음
static string ClientPath(string rel)
{
    foreach (var start in new[] { Environment.CurrentDirectory, AppContext.BaseDirectory })
        for (var d = new DirectoryInfo(start); d != null; d = d.Parent)
            if (Directory.Exists(Path.Combine(d.FullName, "godot", "client", "core"))) return Path.Combine(d.FullName, "godot", "client", rel);
    throw new DirectoryNotFoundException("godot/client 를 못 찾음 — --gd <경로> 로 줄 것");
}

namespace Tetrafall.Trace
{
    using Tetrafall.Core;
    using Tetrafall.Core.Js;

    // 이동 예측 정답 자료: 클라 (core/sim_move.gd) 가 pr + 입력만으로 같은 자리를 내는지 보는 장면.
    // 장면마다 { id, name, w, d, h, edge, cells: [[x,y,z], …](단단한 칸), start: {x,y,z,pr}, steps: [{ in: {fwd,strafe,jump,yaw,acts}, x, y, z, pr }] }.
    // steps[i].in 을 넣고 한 틱 (tick ms) 돌린 뒤가 steps[i] 의 x·y·z·pr. pr 은 스냅샷 players[].pr 과 같은 모양
    public static class PredictScenes
    {
        public sealed record In(double fwd = 0, double strafe = 0, bool jump = false, double yaw = 0, string? act = null);
        public sealed record Scene(string id, string name, int ticks, (int x, int y, int h)[] cols, (double x, double y, double z) start, Func<int, In> input, Action<Game, Player>? setup = null, string ch = "ninja", bool outside = false); // outside: 판 밖에서 시작해 돌아오는 장면

        const double SIZE = 19; // 장면이 판 밖으로 안 나가게 가장 큰 판에서
        static readonly (int, int, int)[] FLAT = Array.Empty<(int, int, int)>();

        public static readonly Scene[] ALL =
        {
            new("walk", "걷기", 60, FLAT, (3.5, 3.5, 0), i => i < 20 ? new(1, 0, false, 0.4) : i < 40 ? new(1, -1, false, 1.2) : i < 50 ? new(-0.5, 0.5, false, 2) : new()),
            new("jump", "점프", 60, FLAT, (2.5, 5, 0), i => new(1, 0, i is >= 5 and < 8 or >= 40, 0.1, i == 5 ? "jump" : null)),
            new("jump2", "2단 점프", 60, FLAT, (2.5, 5, 0), i => new(1, i > 20 ? 1 : 0, i is >= 3 and < 6, 0.2, i is 3 or 14 or 20 ? "jump" : null)),
            new("dash", "대시", 80, FLAT, (2, 2, 0), i => new(i < 30 ? 1 : i < 50 ? 0 : -1, 0, false, 0.7, i switch { 5 or 12 or 57 => "dash", 54 => "jump", _ => null })),
            new("wall", "벽", 60, new[] { (6, 4, 2), (6, 5, 2), (6, 6, 2), (7, 6, 1) }, (4.5, 4.6, 0), i => new(1, i > 30 ? 0.6 : 0, false, 0.5, i is 10 or 35 ? "dash" : null)),
            new("block", "블록 위", 90, new[] { (5, 5, 1), (6, 5, 2), (7, 5, 2) }, (3.6, 5.5, 0), i => new(1, 0, i is >= 6 and < 12 or >= 26 and < 32, 0, i is 6 or 26 ? "jump" : null)),
            new("knock", "넉백 중 조작", 80, new[] { (7, 5, 3), (7, 4, 3) }, (3.5, 5.2, 0), i => new(1, i > 45 ? 1 : 0, false, 2.6, i is 30 ? "jump" : i is 50 ? "dash" : null), (g, p) =>
            {
                // 맞은 직후: 멈칫 → 벽에 박혀 위로 튕김 → 경직이 풀리면 조작
                (p.kbx, p.kby, p.vz, p.grounded, p.kbHit, p.wallBounced) = (9, 0.8, 7, false, true, false);
                p.stunUntil = g.time + 640;
                p.freezeUntil = g.time + 150;
            }),
            new("jumpmult", "점프 배율", 70, new[] { (6, 5, 2) }, (3.2, 5.4, 0), i => new(1, 0, false, 0, i is 4 or 16 ? "jump" : i is 40 ? "dash" : null), (_, p) => p.mods = new Mods { jump = 10 / C.JUMP_SPEED, walk = 0.88, dash = 1.2, dashCd = 0.5, airDashes = 2 }),
            new("gravity", "중력 배율", 80, FLAT, (12, 5, 0), i => new(i > 25 ? 1 : 0, 0, false, 3, i is 3 ? "jump" : null), (_, p) =>
            {
                (p.gravMult, p.airMult) = (0.42, 0.6);
                (p.kbx, p.kby, p.vz, p.grounded, p.kbHit) = (3, -1, 3, false, true);
            }),
            // 갈고리 공중 F: 뚫어뻥이 막 붙은 때부터 → 멈칫 → 날아감 → 튀어 오름 → 안쪽으로
            new("ziprail", "난간에 매달리기", 70, new[] { (18, 8, 2), (18, 9, 2), (18, 10, 2) }, (13.7, 9.3, 0.6), i => new(1, 0, false, i < 14 ? 0.03 : 3.1, i is 18 ? "jump" : null), (g, p) =>
            {
                foreach (int y in new[] { 8, 9, 10 }) g.rails[g.RailIndex(18, y)] = Game.RAIL_OK;
                Zip(g, p, 2, 0.03);
            }, "hook"),
            new("zipedge", "판 옆면에 매달리기", 70, FLAT, (-1.9, 9.5, -0.7), i => new(1, 0, false, i < 10 ? 3 : 0.2, i is 25 ? "jump" : null), (g, p) => Zip(g, p, -4, 3), "hook", true),
        };

        static void Zip(Game g, Player p, double vz, double yaw)
        {
            (p.vz, p.grounded, p.yaw, p.hookAir) = (vz, false, yaw, true);
            p.hookFly = new Windup { at = g.time, yaw = yaw };
            g.HookLand(p);
            if (p.zip == null) throw new InvalidOperationException("매달리지 못함 — 장면을 고칠 것");
        }

        public static string Json()
        {
            var o = new JsonOut(1 << 16);
            o.Obj().P("tick", 1000 / C.TICK_RATE).Key("scenes").Arr();
            foreach (var s in ALL) Write(o, s);
            o.EndArr().EndObj();
            // 소수 6자리까지 (자료 크기), 장면·틱마다 한 줄
            string t = System.Text.RegularExpressions.Regex.Replace(o.ToString(), @"-?\d+\.\d{7,}(e-?\d+)?|-?\d+(\.\d+)?e-\d+", m => JsNumber.ToJs(Math.Round(double.Parse(m.Value, System.Globalization.CultureInfo.InvariantCulture), 6) + 0.0));
            return t.Replace("{\"id\":", "\n{\"id\":").Replace("{\"in\":", "\n{\"in\":") + "\n";
        }

        static void Write(JsonOut o, Scene s)
        {
            var g = new Game(null, characters: true, comic: true);
            g.AddPlayer(1);
            g.SetChar(1, s.ch);
            g.StartPractice();
            g.SetFieldSize(SIZE);
            var cells = new List<(int, int, int, byte)>();
            foreach (var (x, y, h) in s.cols) for (int z = 0; z < h; z++) cells.Add((x, y, z, Pieces.CELL.TERRAIN));
            g.ResetArena(C.COMIC_MAP, cells); // 난간·소품 없이 장면에 적은 칸만
            g.rails = new byte[2 * (g.W - 1) + 2 * (g.D - 1)];
            g.props.Clear();
            Array.Clear(g.grid);
            foreach (var (x, y, z, v) in cells) g.grid[g.Idx(x, y, z)] = v;
            var p = g.players[1];
            (p.x, p.y, p.z, p.vz, p.grounded) = (s.start.x, s.start.y, s.start.z, 0, true);
            s.setup?.Invoke(g, p);
            o.Obj().P("id", s.id).P("name", s.name).P("w", g.W).P("d", g.D).P("h", g.H).P("edge", g.edge).Key("cells").Arr();
            foreach (var (x, y, z, _) in cells) o.Arr().Num(x).Num(y).Num(z).EndArr();
            o.EndArr().Key("start").Obj();
            State(o, g, p);
            o.EndObj().Key("steps").Arr();
            for (int i = 0; i < s.ticks; i++)
            {
                var n = s.input(i);
                var m = new CmdMsg { seq = i + 1, input = new InputMsg { fwd = n.fwd, strafe = n.strafe, jump = n.jump, yaw = n.yaw, pitch = 0 } };
                if (n.act != null) m.acts.Add(n.act);
                if (!g.QueueCmd(1, m)) throw new InvalidOperationException($"{s.id} {i}: 입력이 안 들어감");
                g.Tick(1000 / C.TICK_RATE);
                if (!s.outside && (p.z < 0 || p.x < 0 || p.y < 0 || p.x > g.W || p.y > g.D)) throw new InvalidOperationException($"{s.id} {i}: 판 밖으로 나감 ({p.x:F2}, {p.y:F2}, {p.z:F2}) — 장면을 고칠 것"); // 연습 판은 떨어지면 제자리로 옮겨서 예측 자료가 안 됨
                o.Obj().Key("in").Obj().P("fwd", n.fwd).P("strafe", n.strafe).P("jump", n.jump).P("yaw", n.yaw).Key("acts").Arr();
                if (n.act != null) o.Str(n.act);
                o.EndArr().EndObj();
                State(o, g, p);
                o.EndObj();
            }
            if (p.z < 0) throw new InvalidOperationException($"{s.id}: 판으로 못 돌아옴 ({p.x:F2}, {p.y:F2}, {p.z:F2})");
            o.EndArr().EndObj();
        }

        static void State(JsonOut o, Game g, Player p)
        {
            o.P("x", p.x).P("y", p.y).P("z", p.z);
            g.WritePr(o, p);
        }
    }
}
