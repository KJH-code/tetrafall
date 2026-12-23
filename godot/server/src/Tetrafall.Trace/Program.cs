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
//   dotnet run --project src/Tetrafall.Trace -- cards [--gd <경로>] [--check]                → 카드 12장 이름·설명 (Cards.cs) 을 클라 표 godot/client/core/cards.gd 로. --check 는 다르면 종료 코드 1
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
if (a[0] == "cshash")
{
    // 고도 판 전용 C# 자체 기준선: 판마다 해시는 hash 와 같은 방식, 전체는 판 해시 글자를 이어 sha256.
    // --write: [[이름, 해시, 틱, phase], …] 한 판 한 줄 (BOM 없는 UTF-8, \n) → tests/Tetrafall.Tests/fixtures/cs-hash.json
    bool verbose = a.Contains("--verbose");
    int wi = a.IndexOf("--write");
    string? writePath = wi >= 0 && wi + 1 < a.Count && !a[wi + 1].StartsWith("--") ? a[wi + 1] : null; // --write --verbose 를 경로로 안 받음
    if (wi >= 0 && writePath == null)
    {
        Console.Error.WriteLine("cshash --write <경로>");
        return 1;
    }
    using var all = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
    var sw = Stopwatch.StartNew();
    var rows = new List<string>();
    long tickSum = 0;
    foreach (var sc in Scenarios.CS)
    {
        string hx = Scenarios.Hash(sc, out int ticks, out string phase);
        all.AppendData(Encoding.UTF8.GetBytes(hx));
        tickSum += ticks;
        rows.Add(new Tetrafall.Core.Js.JsonOut().Arr().Str(sc.name).Str(hx).Num(ticks).Str(phase).EndArr().ToString());
        if (verbose) Console.WriteLine($"{hx[..16]}  {ticks,5}틱 {phase,-8} {sc.name}");
    }
    if (writePath != null)
    {
        File.WriteAllText(writePath, "[\n" + string.Join(",\n", rows) + "\n]\n", new UTF8Encoding(false));
        if (verbose) Console.WriteLine($"→ {writePath}");
    }
    Console.WriteLine($"cs 판 {Scenarios.CS.Count}개 해시 {Convert.ToHexString(all.GetHashAndReset()).ToLowerInvariant()} (틱 합 {tickSum}, {sw.Elapsed.TotalSeconds:F1}초)");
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
Console.Error.WriteLine("명령: --list | trace <번호|c번호> <출력> [--ticks N] | hash [--verbose] | cshash [--verbose] [--write <경로>] | cards [--gd <경로>] [--check]");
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
