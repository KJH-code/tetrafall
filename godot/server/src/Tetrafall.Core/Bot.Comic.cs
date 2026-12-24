using Tetrafall.Core.Js;

namespace Tetrafall.Core;

// 만화 판 봇: 난간의 구멍·곧 무너질 줄·카드를 알고 움직임 (수치 ConfigRoof.cs BOT_*). comic 일 때만 불림 → 예전 판의 난수·행동은 그대로
public sealed partial class BotBrain
{
    double nextTrickAt;
    double braveRound = -1; // 냄비를 믿고 블록을 안 피할지 정한 판
    bool brave;

    // 곧 무너질 줄은 이미 없는 셈
    static void LookComic(Game g)
    {
        e_ = g.edge + (g.CrumbleWarn() != null ? 1 : 0);
        margin_ = e_ == 0 ? C.BOT_ROOF_MARGIN : e_ + C.BOT_EDGE_MARGIN;
    }

    // 지금 올라설 수 있는 높이 (칸): 스프링 신발·10톤 엉덩이까지
    static double ComicJumpReach(Player p)
    {
        double k = p.mods != null ? p.mods.jump * p.mods.jump : 1;
        return 1.05 * k + (Game.AirJumpsMax(p) > 0 ? k : 0);
    }

    // 서 있을 자리로 고를 칸: 난간 줄·무너진 (무너질) 줄은 빼고. 지하철 선로도 뺌 (마지막 한 줄 전부터는 남은 자리가 거의 선로라 됨)
    static bool Standable(Game g, int x, int y)
    {
        int m = Math.Max(g.PlayMargin(), e_);
        return x >= m && y >= m && x < W - m && y < D - m && (!g.OnTrack(x) || g.edge >= g.CrumbleMax() - 1);
    }

    void ComicDangers(Game g, Player p, List<Danger> dangers)
    {
        if (braveRound != g.roundNumber)
        {
            braveRound = g.roundNumber;
            brave = rng() < C.BOT_POT_BRAVE;
        }
        if (brave && Game.UsesLeft(p, "pot") > 0) dangers.Clear(); // 깔려도 냄비가 막음
        CrewDangers(g, p, dangers);
        MapDangers(g, p, dangers);
        if (g.CrumbleWarn() is not { } left) return;
        dangers.Add(new Danger(Ring(g.edge), left, $"crumble:{g.edge}"));
    }

    double wadeZ = -1; // 깔릴 자리라 시멘트로 내려가도 되는 중: 이 높이 아래 칸은 갈 수는 있지만 먼 셈 (−1 = 아님)
    ((double round, int n) at, bool dodge) heard; // 마지막 전철 종을 들었는지

    // 맵의 위험 (전철이 올 선로·차오를 시멘트) 을 피할 칸에 더함. 알아채는 시간은 떨어지는 블록과 같음 (난이도)
    void MapDangers(Game g, Player p, List<Danger> dangers)
    {
        wadeZ = -1;
        if (g.TrainLeft() is { } left && left <= C.BOT_TRAIN_DODGE_MS)
        {
            var bell = (g.roundNumber, g.trainN);
            if (heard.at != bell) heard = (bell, rng() >= C.BOT_TRAIN_MISS); // 싸우느라 종을 못 들을 때가 있음
            if (heard.dodge) dangers.Add(new Danger(Cells((x, _) => g.OnTrack(x)), left, $"train:{g.trainN}"));
        }
        if (g.Rule.id != "site") return;
        var next = g.SiteNext() is { } n && n.left <= C.BOT_MUD_SEE_MS ? n : (left: 0, z: g.SiteTop());
        if (next.z < 0) return;
        if (dangers.Any(d => d.eta < C.BOT_MUD_WADE_MS && OverlapsCells(p, d.cells)))
        {
            wadeZ = next.z; // 깔리느니 잠깐 빠졌다 올라옴 (굳기까지 SITE_SET_MS). 좁은 꼭대기에서 갈 곳이 없다고 서서 깔리던 것
            return;
        }
        var low = Cells((x, y) => g.ColumnTop(x, y) < next.z);
        if (low.Count < W * D) dangers.Add(new Danger(low, next.left, $"mud:{JsNumber.ToJs(next.z)}"));
    }

    static List<int[]> Cells(Func<int, int, bool> pick)
    {
        var out_ = new List<int[]>();
        for (int x = 0; x < W; x++) for (int y = 0; y < D; y++) if (pick(x, y)) out_.Add(new[] { x, y });
        return out_;
    }

    // 피할 것을 다 피한 뒤, 싸우기 전: 맵이 시키는 움직임. 할 일을 정했으면 true.
    // 공사장: 시멘트가 BOT_MUD_CLIMB 안이면 더 높은 곳으로 (꼭대기면 그대로 싸움 — 잠길 칸은 avoid 라 안 내려감)
    bool MapStep(Game g, Player p, List<Player> enemies, List<int[]> avoid) => g.siteZ >= 0 && g.Rule.id == "site" && p.z - g.siteZ <= C.BOT_MUD_CLIMB && ClimbUp(g, p, avoid);

    // 걸어서 (점프로) 이어진 칸 중 가장 높은 곳으로 한 걸음. 바깥 벽은 빼고 — 자랄 때 안으로 밀림. 더 높은 곳이 없으면 false
    bool ClimbUp(Game g, Player p, List<int[]> avoid)
    {
        double reach = JumpReach(g, p), h0 = StandHeight(g, p);
        var bad = new HashSet<(int, int)>(avoid.Select(c => (c[0], c[1])));
        var start = (x: Math.Clamp((int)Math.Floor(p.x), 0, W - 1), y: Math.Clamp((int)Math.Floor(p.y), 0, D - 1));
        var seen = new Dictionary<(int x, int y), (double h, int steps, (int x, int y) first)> { [start] = (h0, 0, start) };
        var queue = new Queue<(int x, int y)>();
        queue.Enqueue(start);
        var (best, bh, bn) = (start, h0, 0);
        while (queue.Count > 0)
        {
            var c = queue.Dequeue();
            var (h, steps, first) = seen[c];
            if (h > bh || (h == bh && steps < bn)) (best, bh, bn) = (c, h, steps);
            foreach (var (dx, dy) in new[] { (1, 0), (-1, 0), (0, 1), (0, -1) })
            {
                var q = (x: c.x + dx, y: c.y + dy);
                if (seen.ContainsKey(q) || bad.Contains(q) || !Standable(g, q.x, q.y)) continue;
                int top = g.ColumnTop(q.x, q.y);
                if (top > h + reach || (top <= g.siteZ && h0 > g.siteZ)) continue; // 벌써 잠겼으면 잠긴 칸을 디디고라도 올라감
                seen[q] = (top, steps + 1, steps == 0 ? q : first);
                queue.Enqueue(q);
            }
        }
        if (bh <= h0 + 0.5) return false;
        var to = seen[best].first;
        MoveTo(g, p, new XY(to.x + 0.5, to.y + 0.5), avoid);
        return true;
    }

    static List<int[]> Ring(int k)
    {
        var out_ = new List<int[]>();
        for (int x = k; x < W - k; x++)
            for (int y = k; y < D - k; y++)
                if (x == k || y == k || x == W - 1 - k || y == D - 1 - k) out_.Add(new[] { x, y });
        return out_;
    }

    // 피할 칸 + 난간 구멍 (무너진 뒤에는 바로 바깥 줄)
    static List<int[]> WithHoles(Game g, List<int[]> avoid)
    {
        var out_ = new List<int[]>(avoid);
        out_.AddRange(g.edge > 0 ? Ring(g.edge - 1) : Ring(0).Where(c => g.ColumnTop(c[0], c[1]) == 0));
        return out_;
    }

    // 지하철: 상대를 가까운 선로로. 전철이 멀고 무너진 변이 선로보다 가까우면 null → 변으로
    static XY? TrackDir(Game g, Player t)
    {
        double Gap(int[] l) => Math.Max(0, Math.Max(l[0] - t.x, t.x - l[1] - 1));
        var lane = g.lanes.MinBy(Gap)!;
        bool soon = g.TrainLeft() is { } left && left <= C.BOT_TRAIN_PUSH_MS;
        if (g.edge > 0 && !soon && EdgeDist(t.x, t.y) < Gap(lane)) return null;
        if (Gap(lane) == 0) return new XY(0, t.y < D / 2.0 == (soon || g.edge > 0) ? 1 : -1); // 선로에 남게 안쪽으로. 벽이 서 있고 전철이 멀면 가까운 터널 밖으로
        return new XY(lane[0] > t.x ? 1 : -1, 0);
    }

    // 공사장: 둘레 여덟 쪽 중 가장 낮은 쪽 (벽은 막힌 셈)
    static XY LowDir(Game g, Player t)
    {
        XY dir = new(1, 0);
        double low = double.PositiveInfinity;
        for (int k = 0; k < 8; k++)
        {
            double a = k * Math.PI / 4, ux = JsMath.Cos(a), uy = JsMath.Sin(a), sum = 0;
            for (double r = C.BOT_MUD_NEAR; r < C.BOT_MUD_FAR; r++)
            {
                int x = (int)Math.Floor(t.x + ux * r), y = (int)Math.Floor(t.y + uy * r);
                sum += Standable(g, x, y) ? g.ColumnTop(x, y) : g.H;
            }
            if (sum >= low) continue;
            low = sum;
            dir = new XY(ux, uy);
        }
        return dir;
    }

    // 상대를 몰아갈 쪽: 가까운 구멍 (BOT_HOLE_RANGE 안, BOT_HOLE_BONUS 만큼 가까운 셈) 과 가까운 변 중에서. 지하철·공사장은 위 둘
    static XY ExitDir(Game g, Player t)
    {
        if (g.Rule.id == "site") return LowDir(g, t);
        if (g.lanes.Count > 0 && TrackDir(g, t) is { } track) return track;
        int e = g.edge;
        XY dir = new(-1, 0);
        double best = double.PositiveInfinity;
        foreach (var (d, x, y) in new[] { (t.x - e, -1.0, 0.0), (W - e - t.x, 1.0, 0.0), (t.y - e, 0.0, -1.0), (D - e - t.y, 0.0, 1.0) })
        {
            if (d >= best) continue;
            best = d;
            dir = new XY(x, y);
        }
        if (e > 0) return dir;
        foreach (var c in Ring(0))
        {
            if (g.ColumnTop(c[0], c[1]) > 0) continue;
            double dx = c[0] + 0.5 - t.x, dy = c[1] + 0.5 - t.y, d = JsMath.Hypot(dx, dy);
            if (d < 0.3 || d > C.BOT_HOLE_RANGE || d - C.BOT_HOLE_BONUS >= best) continue;
            best = d - C.BOT_HOLE_BONUS;
            dir = new XY(dx / d, dy / d);
        }
        return dir;
    }

    // 카드 재주: 방귀로 뒤의 상대를 날림 · 멀면 대시로 다가감 · 스프링으로 밟음. 했으면 true
    bool CardTrick(Game g, Player p, Player t, List<Player> enemies, List<int[]> avoid)
    {
        if (p.mods == null || !p.grounded || p.atk != null || g.time < nextTrickAt || g.time < p.stunUntil) return false;
        double dist = JsMath.Hypot(t.x - p.x, t.y - p.y);
        bool level = Math.Abs(t.z - p.z) <= C.PLAYER_HEIGHT;
        bool dashReady = g.time >= p.dashReadyAt;
        double r = Game.FartRadius(p);
        if (r > 0 && dashReady && level && dist > 0.1 && dist <= r + C.CARD_FART_BACK * 0.5 && g.time >= t.iframeUntil)
        {
            double ux = (p.x - t.x) / dist, uy = (p.y - t.y) / dist; // 상대를 등지고
            if (EdgeDist(p.x + ux * 1.5, p.y + uy * 1.5) >= C.BOT_FART_INSET && Trick())
            {
                DashTo(g, p, JsMath.Atan2(uy, ux));
                return true;
            }
        }
        if (dashReady && dist > 3 && dist < 8 && Game.DashCdMs(p) < C.DASH_COOLDOWN_MS && !PathHits(p, JsMath.Atan2(t.y - p.y, t.x - p.x), 2, WithHoles(g, avoid)))
        {
            DashTo(g, p, JsMath.Atan2(t.y - p.y, t.x - p.x));
            return true;
        }
        r = Game.StompRadius(p);
        if (r > 0 && level && dist <= r && g.time >= t.iframeUntil && Trick())
        {
            MoveTo(g, p, new XY(t.x, t.y), avoid);
            input.jump = true;
            return true;
        }
        return false;
    }

    // 간격마다 한 번 마음먹음
    bool Trick()
    {
        bool yes = rng() < C.BOT_TRICK_CHANCE;
        nextTrickAt = nextThinkAt + C.BOT_TRICK_MS * (yes ? 1 : 0.4);
        return yes;
    }

    void DashTo(Game g, Player p, double yaw)
    {
        input.yaw = yaw;
        input.pitch = 0;
        input.fwd = 1;
        input.strafe = 0;
        Send(g, p);
        Act(g, p, "dash");
    }
}
