using System.Collections.Concurrent;
using System.Text;
using Tetrafall.Core;
using Tetrafall.Core.Js;

namespace Tetrafall.Sim;

// 만화 판 매치 시뮬 (--match on): 봇끼리 매치 (판 → 카드 → 다음 판 … 우승) 를 끝까지 돌려
// 매치당 판 수·매치 길이·판 길이·사망 원인 (맵마다)·난간 파손·역전률·캐릭터와 카드의 ×기대를 표로. --rounds 는 매치 수 (인원 수로 나눔).
// --map roof|subway|site 면 그 맵만, 안 주면 방 기본값 (섞기)
public sealed record MatchJob(int id, int n, uint seed, string[] chars, string map = C.COMIC_MAP_DEFAULT);

public sealed class SimRound
{
    public string map = C.COMIC_MAP;
    public double lenMs;
    public HashSet<int> winSeats = new(); // 비면 무승부
    public Dictionary<string, int> causes = new();
    public int railBreaks;
    public List<string>[] cards = Array.Empty<List<string>>(); // 자리마다 이 판에 들고 있던 카드
    public List<string>[] fresh = Array.Empty<List<string>>(); // 그중 바로 앞 고르기에서 받은 (또는 겹친) 카드
}

public sealed class MatchResult
{
    public MatchJob job = null!;
    public List<SimRound> rounds = new(); // 끝난 판만
    public double lenMs;
    public int winSeat = -1;
    public HashSet<int> trailed = new(); // 선두에 TRAIL_WINS 승 넘게 뒤진 적이 있는 자리
    public Dictionary<string, int> skills = new(); // 건축가·갈고리 기술을 쓴 수 (CrewCount)
    public Dictionary<string, Dictionary<string, int>> fights = new(); // 캐릭터 → 싸움 셈 (FightCount): hit:<때림 종류> · use:skill|ult · kill:<무기> · die:<원인>
    public bool timeout; // 한 판이 BotSim.SIM_ROUND_CAP_MS 안에 안 끝나서 매치를 그만둠
}

public sealed class MatchSummary
{
    public sealed class Row
    {
        public int matches, timeouts, rounds, draws, railBreaks, trailers, comebacks;
        public double medianRounds, minRounds, maxRounds, medianMatchMs, medianRoundMs, p90RoundMs, maxRoundMs;
        public SortedDictionary<string, int> causes = new(StringComparer.Ordinal);
        public Dictionary<string, int> skills = new();
        public SortedDictionary<string, SortedDictionary<string, int>> fights = new(StringComparer.Ordinal);
        public SortedDictionary<string, Tally> chars = new(StringComparer.Ordinal); // 판 승률
        public SortedDictionary<string, Tally> charMatches = new(StringComparer.Ordinal); // 매치 우승률
        public SortedDictionary<string, MapRow> maps = new(StringComparer.Ordinal); // 맵마다
    }

    public sealed class MapRow
    {
        public int rounds, draws;
        public double medianMs, maxMs;
        public SortedDictionary<string, int> causes = new(StringComparer.Ordinal);
        public SortedDictionary<string, Tally> chars = new(StringComparer.Ordinal);
    }
    public SortedDictionary<int, Row> byN = new();
    public SortedDictionary<string, Tally> next = new(StringComparer.Ordinal); // 카드를 받은 바로 다음 판
    public SortedDictionary<string, Tally> held = new(StringComparer.Ordinal); // 카드를 들고 있던 모든 판
    public int Timeouts => byN.Values.Sum(r => r.timeouts);
}

// 나온 판·이긴 판·기대 승 (판마다 1/인원) → ×기대
public sealed class Tally
{
    public double rounds, wins, expect;
    public double Ratio => expect > 0 ? wins / expect : 0;
    public void Add(bool won, int n)
    {
        rounds++;
        if (won) wins++;
        expect += 1.0 / n;
    }
}

public static class MatchSim
{
    const double TRAIL_WINS = 2;
    static readonly double TICK = 1000 / C.TICK_RATE;

    // 인원마다 매치 수 / 인원 종류 (올림). mirror 면 같은 시드로 자리만 거꾸로 한 매치를 하나 더 (그만큼 매치 수는 두 배가 아니라 나눠 씀)
    public static List<MatchJob> Plan(SimOptions o, string map = C.COMIC_MAP_DEFAULT)
    {
        if (map != C.COMIC_MAP_DEFAULT && !C.COMIC_MAPS.Contains(map)) throw new ArgumentException($"--map {map}: {C.COMIC_MAP_DEFAULT},{string.Join(",", C.COMIC_MAPS)} 중");
        var pool = o.chars.Where(C.COMIC_CHARS.Contains).ToList();
        if (pool.Count == 0) throw new ArgumentException($"--chars: 매치에서는 {string.Join(",", C.COMIC_CHARS)} 중");
        var jobs = new List<MatchJob>();
        foreach (int n in o.players.Select(x => (int)x))
        {
            int per = (int)Math.Ceiling(o.rounds / o.players.Count);
            for (int k = 0; jobs.Count(j => j.n == n) < per; k++)
            {
                uint seed = BotSim.HashSeed(o.seed, "match", (double)n, (double)k);
                var r = new Mulberry32(seed ^ 0x9e3779b9);
                var chars = Enumerable.Range(0, n).Select(_ => pool[(int)Math.Floor(r.Next() * pool.Count)]).ToArray();
                jobs.Add(new MatchJob(jobs.Count, n, seed, chars, map));
                if (o.mirror) jobs.Add(new MatchJob(jobs.Count, n, seed, chars.Reverse().ToArray(), map));
            }
        }
        return jobs;
    }

    public static MatchResult Run(MatchJob job, SimOptions o, Action<string>? log = null)
    {
        var g = new Game(log, characters: true, countdownMs: C.ROUND_COUNTDOWN_MS, tune: o.tune, comic: true)
        {
            rng = new Mulberry32(job.seed).AsFunc(),
            matchRng = new Mulberry32(job.seed ^ 0x5bd1e995).AsFunc(),
        };
        g.SetBotLevel(o.level);
        g.SetMap(job.map);
        var seats = new List<Player>();
        for (int i = 0; i < job.n; i++) seats.Add(g.AddBot()!);
        for (int i = 0; i < job.n; i++) g.SetChar(seats[i].id, job.chars[i]);
        var res = new MatchResult { job = job };
        if (!g.StartMatch()) throw new InvalidOperationException("매치가 시작 안 됨");
        double t0 = g.time;
        SimRound? r = null;
        int no = 0;
        var lastSlab = new Dictionary<int, string>();
        var before = seats.Select(_ => new Dictionary<string, double>()).ToList(); // 앞 판의 카드 단
        while (g.match is { } m && m.stage != "cover")
        {
            if (m.stage == "play" && r == null) // 새 판: 들고 시작하는 카드
            {
                no++;
                r = new SimRound { map = g.mapId, cards = seats.Select(p => p.cards.Select(c => c.id).ToList()).ToArray() };
                r.fresh = seats.Select((p, i) => p.cards.Where(c => c.lv > before[i].GetValueOrDefault(c.id)).Select(c => c.id).ToList()).ToArray();
                before = seats.Select(p => p.cards.ToDictionary(c => c.id, c => (double)c.lv)).ToList();
            }
            g.Tick(TICK);
            foreach (var e in g.DrainEvents())
            {
                if (r != null && e.Contains("\"type\":\"railBreak\"")) r.railBreaks++;
                if (r == null) continue;
                CrewCount(e, res.skills, lastSlab);
                FightCount(e, res.fights, id => g.GetPlayer(id)?.@char);
            }
            if (g.match == null) break;
            if (g.match.stage != "play" && r != null)
            {
                r.lenMs = g.roundEndTime - g.roundStartTime;
                foreach (var id in g.winnerIds.Count > 0 ? g.winnerIds : g.winnerId is { } w ? new List<int> { w } : new()) r.winSeats.Add(seats.FindIndex(p => p.id == id));
                foreach (var d in g.deaths) r.causes[d.cause] = r.causes.GetValueOrDefault(d.cause) + 1;
                res.rounds.Add(r);
                r = null;
                double top = seats.Max(p => p.wins);
                for (int i = 0; i < seats.Count; i++) if (top - seats[i].wins >= TRAIL_WINS) res.trailed.Add(i);
            }
            else if (r != null && g.phase == "playing" && g.time - g.roundStartTime >= BotSim.SIM_ROUND_CAP_MS)
            {
                log?.Invoke($"  시간 초과 → 매치 그만둠 ({no}판째)");
                res.timeout = true;
                return res;
            }
        }
        res.lenMs = g.time - t0;
        if (g.match?.winner is { } win) res.winSeat = seats.FindIndex(p => p.id == win);
        return res;
    }

    // 건축가·갈고리 기술: 쓴 수와 맞힌 수를 이벤트로 셈. lastSlab = 사람마다 마지막에 날린 물건 (벽을 찬 것인지 뽑아 던진 것인지)
    static void CrewCount(string e, Dictionary<string, int> n, Dictionary<int, string> lastSlab)
    {
        void Add(string k, int by = 1) => n[k] = n.GetValueOrDefault(k) + by;
        if (!(e.StartsWith("{\"type\":\"slab") || e.StartsWith("{\"type\":\"facade") || e.StartsWith("{\"type\":\"hook") || e.StartsWith("{\"type\":\"wallRise\"") || e.StartsWith("{\"type\":\"padBoost\"") || e.StartsWith("{\"type\":\"skillWindup\"") || e.StartsWith("{\"type\":\"hit\""))) return;
        var j = System.Text.Json.JsonDocument.Parse(e).RootElement;
        string S(string k) => j.TryGetProperty(k, out var v) && v.ValueKind == System.Text.Json.JsonValueKind.String ? v.GetString()! : "";
        switch (S("type"))
        {
            case "wallRise": if (j.GetProperty("cells").GetArrayLength() > C.CREW_WALL_H) Add("wall"); break; // 3타 상자 (1칸)·기둥은 빼고
            case "padBoost": Add("pad"); break;
            case "slab":
                lastSlab[j.GetProperty("by").GetInt32()] = S("k");
                Add(S("k") == "wall" ? "slab" : "thing");
                break;
            case "slabCatch": Add("catch"); break;
            case "facade": Add("facade"); break;
            case "facadeTurn": Add("facadeTurn"); break;
            case "facadeFall":
                if (j.GetProperty("hit").GetArrayLength() > 0) Add("facadeHit");
                Add("facadeKill", j.GetProperty("hit").GetArrayLength());
                Add("window", j.GetProperty("window").GetArrayLength());
                break;
            case "skillWindup": if (S("kind") == "hook") Add("over"); break;
            case "hookOver": Add("overHit"); break;
            case "hookZip": Add(S("k") == "who" ? "zipWho" : "zipThing"); break;
            case "hookSwing": Add(S("k") == "" ? "swingWho" : "swingThing"); break;
            case "hit":
                if (S("kind") == "slab") Add(lastSlab.GetValueOrDefault(j.GetProperty("by").GetInt32()) == "wall" ? "slabHit" : "thingHit");
                else if (S("kind") == "zip") Add("zipHit");
                else if (S("kind") == "swingBump") Add("bump");
                else if (S("kind") == "swing") Add("swingThrow");
                break;
        }
    }

    // 캐릭터마다 싸움: 맞힌 수 (때림 종류마다)·F 와 R 을 쓴 수·죽인 수 (무기마다)·죽은 수 (원인마다)
    static void FightCount(string e, Dictionary<string, Dictionary<string, int>> all, Func<int, string?> charOf)
    {
        if (!(e.StartsWith("{\"type\":\"hit\"") || e.StartsWith("{\"type\":\"skill\"") || e.StartsWith("{\"type\":\"skillWindup\"") || e.StartsWith("{\"type\":\"ult\"") || e.StartsWith("{\"type\":\"kill\""))) return;
        var j = System.Text.Json.JsonDocument.Parse(e).RootElement;
        void Add(string who, string k)
        {
            if (!j.TryGetProperty(who, out var v) || v.ValueKind != System.Text.Json.JsonValueKind.Number || charOf(v.GetInt32()) is not { } c) return;
            if (!all.TryGetValue(c, out var n)) n = all[c] = new();
            n[k] = n.GetValueOrDefault(k) + 1;
        }
        switch (j.GetProperty("type").GetString())
        {
            case "hit": if (j.GetProperty("ok").GetBoolean()) Add("by", "hit:" + (j.TryGetProperty("star", out _) ? "star" : j.GetProperty("kind").GetString())); break;
            case "skill": if (j.GetProperty("char").GetString() != "hook") Add("who", "use:skill"); break; // 갈고리는 맞힌 때도 늦게 나서 던진 순간으로 셈
            case "skillWindup": if (j.GetProperty("kind").GetString() == "hook") Add("who", "use:skill"); break;
            case "ult": Add("who", "use:ult"); break;
            case "kill":
                Add("killer", "kill:" + (j.TryGetProperty("weapon", out var w) ? w.GetString() : ""));
                Add("victim", "die:" + j.GetProperty("cause").GetString());
                break;
        }
    }

    // 매치마다 시드가 따로라 워커 수와 상관없이 같은 결과. 로그는 매치 번호 순서로 한 파일
    public static List<MatchResult> RunParallel(List<MatchJob> jobs, SimOptions o, string? logDir = null, Action<int, int>? onProgress = null)
    {
        var bag = new ConcurrentBag<(MatchResult r, string log)>();
        int done = 0;
        Parallel.ForEach(Partitioner.Create(jobs, EnumerablePartitionerOptions.NoBuffering), new ParallelOptions { MaxDegreeOfParallelism = Math.Max(1, o.workers) }, job =>
        {
            var sb = logDir != null ? new StringBuilder() : null;
            bag.Add((Run(job, o, sb != null ? s => sb.Append(s).Append('\n') : null), sb?.ToString() ?? ""));
            onProgress?.Invoke(Interlocked.Increment(ref done), jobs.Count);
        });
        var all = bag.OrderBy(x => x.r.job.id).ToList();
        if (logDir != null) File.WriteAllText(Path.Combine(logDir, "match.txt"), string.Concat(all.Select(x => x.log)), new UTF8Encoding(false));
        return all.Select(x => x.r).ToList();
    }

    public static MatchSummary Summarize(List<MatchResult> results)
    {
        var s = new MatchSummary();
        static Tally Of(SortedDictionary<string, Tally> d, string k) => d.TryGetValue(k, out var t) ? t : d[k] = new Tally();
        foreach (var grp in results.GroupBy(r => r.job.n))
        {
            int n = grp.Key;
            var row = s.byN[n] = new MatchSummary.Row { matches = grp.Count(), timeouts = grp.Count(r => r.timeout) };
            var rounds = grp.SelectMany(r => r.rounds.Select(x => (r.job, x))).ToList(); // 그만둔 매치도 끝난 판은 셈
            var full = grp.Where(r => !r.timeout).ToList();
            row.rounds = rounds.Count;
            foreach (var r in grp) foreach (var (k, v) in r.skills) row.skills[k] = row.skills.GetValueOrDefault(k) + v;
            foreach (var (c, n1) in grp.SelectMany(r => r.fights))
            {
                if (!row.fights.TryGetValue(c, out var to)) to = row.fights[c] = new(StringComparer.Ordinal);
                foreach (var (k, v) in n1) to[k] = to.GetValueOrDefault(k) + v;
            }
            row.draws = rounds.Count(x => x.x.winSeats.Count == 0);
            row.railBreaks = rounds.Sum(x => x.x.railBreaks);
            row.medianRounds = BotSim.Median(full.Select(r => (double)r.rounds.Count).ToList());
            row.minRounds = full.Count > 0 ? full.Min(r => r.rounds.Count) : 0;
            row.maxRounds = full.Count > 0 ? full.Max(r => r.rounds.Count) : 0;
            row.medianMatchMs = BotSim.Median(full.Select(r => r.lenMs).ToList());
            var lens = rounds.Select(x => x.x.lenMs).OrderBy(x => x).ToList();
            row.medianRoundMs = BotSim.Median(lens);
            row.p90RoundMs = lens.Count > 0 ? lens[(int)(lens.Count * 0.9)] : 0;
            row.maxRoundMs = lens.Count > 0 ? lens[^1] : 0;
            foreach (var m in rounds.GroupBy(x => x.x.map))
            {
                var mr = row.maps[m.Key] = new MatchSummary.MapRow { rounds = m.Count(), draws = m.Count(x => x.x.winSeats.Count == 0), medianMs = BotSim.Median(m.Select(x => x.x.lenMs).ToList()), maxMs = m.Max(x => x.x.lenMs) };
                foreach (var (k, v) in m.SelectMany(x => x.x.causes)) mr.causes[k] = mr.causes.GetValueOrDefault(k) + v;
                foreach (var (job, x) in m) for (int i = 0; i < n; i++) Of(mr.chars, job.chars[i]).Add(x.winSeats.Contains(i), n);
            }
            row.trailers = full.Sum(r => r.trailed.Count);
            row.comebacks = full.Count(r => r.trailed.Contains(r.winSeat));
            foreach (var r in full) for (int i = 0; i < n; i++) Of(row.charMatches, r.job.chars[i]).Add(r.winSeat == i, n);
            foreach (var (job, x) in rounds)
            {
                foreach (var (k, v) in x.causes) row.causes[k] = row.causes.GetValueOrDefault(k) + v;
                for (int i = 0; i < n; i++)
                {
                    bool won = x.winSeats.Contains(i);
                    Of(row.chars, job.chars[i]).Add(won, n);
                    foreach (var c in x.cards[i]) Of(s.held, c).Add(won, n);
                    foreach (var c in x.fresh[i]) Of(s.next, c).Add(won, n);
                }
            }
        }
        return s;
    }

    // F·R 이 맞히는 때림 종류 (R 물건 던지기는 벽과 같은 종류라 아래 기술 표에서 봄)
    static readonly Dictionary<string, (List<string> f, List<string> r)> MOVES = new()
    {
        ["tank"] = (new() { "charge" }, new() { "slam", "quake" }),
        ["ninja"] = (new() { "slash", "wallkick" }, new() { "star" }),
        ["builder"] = (new() { "wall", "slab" }, new() { "facade" }),
        ["hook"] = (new() { "hook", "zip" }, new() { "swing", "swingBump" }),
    };

    static readonly (string id, string name)[] CAUSES = { ("fall", "낙사"), ("crush", "압사"), ("train", "전철"), ("mud", "굳음") };

    static List<string> CauseCells(SortedDictionary<string, int> causes)
    {
        double all = causes.Values.Sum();
        var row = new List<string> { JsNumber.ToJs(all) };
        row.AddRange(CAUSES.Select(c => BotSim.Pct(causes.GetValueOrDefault(c.id), all)));
        row.Add(BotSim.Pct(all - CAUSES.Sum(c => causes.GetValueOrDefault(c.id)), all));
        return row;
    }

    public static string Format(MatchSummary s)
    {
        string X(Tally t) => t.expect > 0 ? JsNumber.ToFixed(t.Ratio, 2) : "-";
        string N(double x) => JsNumber.ToJs(x);
        string Min(double ms) => $"{(int)(ms / 60000)}:{(int)(ms / 1000) % 60:00}";
        var o = new List<string>();
        o.Add($"매치 {s.byN.Values.Sum(r => r.matches)} · 판 {s.byN.Values.Sum(r => r.rounds)} · 시간 초과 {s.Timeouts} (한 판이 {BotSim.SIM_ROUND_CAP_MS / 60000}분을 넘어 그만둔 매치)");
        o.Add("");
        o.Add("== 인원별 (역전 = 선두에 두 승 넘게 뒤진 적 있는 사람 중 우승한 비율) ==");
        o.Add(BotSim.Table(new List<string> { "인원", "매치", "매치당 판", "적게~많게", "매치 길이", "판 길이", "90%", "가장 긴", "무승부", "난간 파손/판", "뒤진 사람", "역전", "시간 초과" }, s.byN.Select(kv =>
        {
            var r = kv.Value;
            return new List<string> { $"{kv.Key}인", N(r.matches), N(r.medianRounds), $"{N(r.minRounds)}~{N(r.maxRounds)}", Min(r.medianMatchMs), BotSim.Sec(r.medianRoundMs), BotSim.Sec(r.p90RoundMs), BotSim.Sec(r.maxRoundMs), N(r.draws), JsNumber.ToFixed(r.rounds > 0 ? (double)r.railBreaks / r.rounds : 0, 2), N(r.trailers), BotSim.Pct(r.comebacks, r.trailers), N(r.timeouts) };
        }).ToList()));
        o.Add("");
        o.Add("== 사망 원인 ==");
        var causeHead = new List<string> { "사망" };
        causeHead.AddRange(CAUSES.Select(c => c.name));
        causeHead.Add("그 밖");
        o.Add(BotSim.Table(causeHead.Prepend("인원").ToList(), s.byN.Select(kv => CauseCells(kv.Value.causes).Prepend($"{kv.Key}인").ToList()).ToList()));
        o.Add("");
        o.Add("== 맵마다 ==");
        o.Add(BotSim.Table(new[] { "인원", "맵", "판", "판 길이", "가장 긴", "무승부" }.Concat(causeHead).ToList(), s.byN.SelectMany(kv => kv.Value.maps.Select(m =>
            new[] { $"{kv.Key}인", Game.MAP_RULES[m.Key].name, N(m.Value.rounds), BotSim.Sec(m.Value.medianMs), BotSim.Sec(m.Value.maxMs), N(m.Value.draws) }.Concat(CauseCells(m.Value.causes)).ToList())).ToList()));
        o.Add("");
        o.Add("== 캐릭터 ×기대: 판 승 (매치 우승). 1.00 이 평균 ==");
        var head = new List<string> { "캐릭터" };
        head.AddRange(s.byN.Keys.Select(n => $"{n}인"));
        o.Add(BotSim.Table(head, s.byN.Values.SelectMany(r => r.chars.Keys).Distinct().OrderBy(c => c, StringComparer.Ordinal).Select(c =>
        {
            var row = new List<string> { (C.CHAR_NAMES.TryGetValue(c, out var nm) ? nm : c) };
            row.AddRange(s.byN.Values.Select(r => $"{(r.chars.TryGetValue(c, out var a) ? X(a) : "-")} ({(r.charMatches.TryGetValue(c, out var b) ? X(b) : "-")})"));
            return row;
        }).ToList()));
        o.Add("");
        o.Add("== 맵마다 캐릭터 ×기대 (판 승) ==");
        var ids = s.byN.Values.SelectMany(r => r.chars.Keys).Distinct().OrderBy(c => c, StringComparer.Ordinal).ToList();
        string Name(string c) => C.CHAR_NAMES.TryGetValue(c, out var nm) ? nm : c;
        o.Add(BotSim.Table(new[] { "인원", "맵" }.Concat(ids.Select(Name)).ToList(), s.byN.SelectMany(kv => kv.Value.maps.Select(m =>
            new[] { $"{kv.Key}인", Game.MAP_RULES[m.Key].name }.Concat(ids.Select(c => m.Value.chars.TryGetValue(c, out var t) ? X(t) : "-")).ToList())).ToList()));
        o.Add("");
        o.Add("== 캐릭터마다 한 명이 한 판에 (맞힘 = 맞은 사람 수) ==");
        o.Add(BotSim.Table(new List<string> { "인원", "캐릭터", "킬", "평타 맞힘", "F 쓴 수", "F 맞힘/회", "R 쓴 수", "R 맞힘/회", "죽인 무기", "죽은 원인" }, s.byN.SelectMany(kv => kv.Value.fights.Select(f =>
        {
            double rounds = kv.Value.chars[f.Key].rounds;
            int N1(string k) => f.Value.GetValueOrDefault(k);
            int Sum(string pre) => f.Value.Where(x => x.Key.StartsWith(pre)).Sum(x => x.Value);
            string Per(double x, double by) => by > 0 ? JsNumber.ToFixed(x / by, 2) : "-";
            string Top(string pre, int top, Func<string, string> name) => string.Join(" ", f.Value.Where(x => x.Key.StartsWith(pre)).OrderByDescending(x => x.Value).Take(top).Select(x => $"{name(x.Key[pre.Length..])} {JsNumber.ToFixed(100.0 * x.Value / Sum(pre), 0)}%"));
            var (fk, rk) = MOVES.GetValueOrDefault(f.Key);
            return new List<string> { $"{kv.Key}인", Name(f.Key), Per(Sum("kill:"), rounds), Per(N1("hit:push") + N1("hit:star"), rounds), Per(N1("use:skill"), rounds), Per((fk ?? new()).Sum(k => N1("hit:" + k)), N1("use:skill")), Per(N1("use:ult"), rounds), Per((rk ?? new()).Sum(k => N1("hit:" + k)), N1("use:ult")), Top("kill:", 4, k => GameUtil.WEAPON_LOG.GetValueOrDefault(k, k)), Top("die:", 4, GameUtil.CauseKo) };
        })).ToList()));
        o.Add("");
        o.Add("== 건축가·갈고리 기술: 그 캐릭터 한 명이 한 판에 쓴 수 (맞힌 비율) ==");
        o.Add(BotSim.Table(new List<string> { "인원", "벌떡 벽", "벽 날리기 (사람/벽)", "받아 줌", "기둥", "집", "되밀기", "창문", "머리 위로", "매달리기 사람", "물건·옆면", "빙글 사람", "부딪힘/회", "빙글 물건" }, s.byN.Select(kv =>
        {
            var k = kv.Value.skills;
            double bu = kv.Value.chars.GetValueOrDefault("builder")?.rounds ?? 0, ho = kv.Value.chars.GetValueOrDefault("hook")?.rounds ?? 0;
            string Per(string id, double by) => by > 0 ? JsNumber.ToFixed(k.GetValueOrDefault(id) / by, 2) : "-";
            string Hit(string hit, string use) => $" ({BotSim.Pct(k.GetValueOrDefault(hit), k.GetValueOrDefault(use))})";
            return new List<string> { $"{kv.Key}인", Per("wall", bu), Per("slab", bu) + Hit("slabHit", "slab"), Per("catch", bu), Per("pad", bu), Per("facade", bu) + Hit("facadeHit", "facade"), Per("facadeTurn", bu), Per("window", bu), Per("over", ho) + Hit("overHit", "over"), Per("zipWho", ho) + Hit("zipHit", "zipWho"), Per("zipThing", ho), Per("swingWho", ho) + Hit("swingThrow", "swingWho"), Hit("bump", "swingWho").Trim(' ', '(', ')'), Per("swingThing", ho) + Hit("thingHit", "thing") };
        }).ToList()));
        o.Add("");
        o.Add("== 카드 ×기대: 받은 바로 다음 판 · 들고 있던 모든 판 (진 사람이 고르니 1 보다 낮게 시작할 수 있음) ==");
        o.Add(BotSim.Table(new List<string> { "카드", "다음 판", "×기대", "든 판", "×기대" }, Cards.ALL.Select(d =>
        {
            var a = s.next.GetValueOrDefault(d.id) ?? new Tally();
            var b = s.held.GetValueOrDefault(d.id) ?? new Tally();
            return new List<string> { d.name, N(a.rounds), X(a), N(b.rounds), X(b) };
        }).ToList()));
        return string.Join("\n", o);
    }

    public static string SummaryJson(string? commit, SimOptions o, MatchSummary s)
    {
        var j = new JsonOut();
        void T(string key, SortedDictionary<string, Tally> d)
        {
            j.Key(key).Obj();
            foreach (var (k, t) in d) j.Key(k).Obj().P("rounds", t.rounds).P("wins", t.wins).P("expect", t.expect).P("ratio", t.Ratio).EndObj();
            j.EndObj();
        }
        j.Obj().P("commit", commit).Key("options");
        o.Write(j);
        j.Key("summary").Obj().P("timeouts", s.Timeouts).Key("byN").Obj();
        foreach (var (n, r) in s.byN)
        {
            j.Key(n.ToString()).Obj().P("matches", r.matches).P("timeouts", r.timeouts).P("rounds", r.rounds).P("draws", r.draws).P("railBreaks", r.railBreaks);
            j.P("medianRounds", r.medianRounds).P("minRounds", r.minRounds).P("maxRounds", r.maxRounds).P("medianMatchMs", r.medianMatchMs).P("medianRoundMs", r.medianRoundMs).P("p90RoundMs", r.p90RoundMs).P("maxRoundMs", r.maxRoundMs);
            j.P("trailers", r.trailers).P("comebacks", r.comebacks).Key("causes").Obj();
            foreach (var (k, v) in r.causes) j.P(k, v);
            j.EndObj().Key("maps").Obj();
            foreach (var (map, m) in r.maps)
            {
                j.Key(map).Obj().P("rounds", m.rounds).P("draws", m.draws).P("medianMs", m.medianMs).P("maxMs", m.maxMs).Key("causes").Obj();
                foreach (var (k, v) in m.causes) j.P(k, v);
                j.EndObj();
                T("chars", m.chars);
                j.EndObj();
            }
            j.EndObj();
            T("chars", r.chars);
            T("charMatches", r.charMatches);
            j.Key("fights").Obj();
            foreach (var (c, n1) in r.fights)
            {
                j.Key(c).Obj();
                foreach (var (k, v) in n1) j.P(k, v);
                j.EndObj();
            }
            j.EndObj();
            j.EndObj();
        }
        j.EndObj();
        T("cardNext", s.next);
        T("cardHeld", s.held);
        j.EndObj().EndObj();
        return BotSim.Pretty(j.ToString());
    }
}
