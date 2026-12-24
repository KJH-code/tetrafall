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

    // 서 있을 자리로 고를 칸: 난간 줄·무너진 (무너질) 줄은 빼고
    static bool Standable(Game g, int x, int y)
    {
        int m = Math.Max(g.PlayMargin(), e_);
        return x >= m && y >= m && x < W - m && y < D - m;
    }

    void ComicDangers(Game g, Player p, List<Danger> dangers)
    {
        if (braveRound != g.roundNumber)
        {
            braveRound = g.roundNumber;
            brave = rng() < C.BOT_POT_BRAVE;
        }
        if (brave && Game.UsesLeft(p, "pot") > 0) dangers.Clear(); // 깔려도 냄비가 막음
        MapDangers(g, p, dangers);
        CrewDangers(g, p, dangers);
        if (g.CrumbleWarn() is not { } left) return;
        dangers.Add(new Danger(Ring(g.edge), left, $"crumble:{g.edge}"));
    }

    // 맵의 위험 (전철이 올 선로·차오를 시멘트) 을 피할 칸에 더함
    void MapDangers(Game g, Player p, List<Danger> dangers) { }

    // 피할 것을 다 피한 뒤, 싸우기 전: 맵이 시키는 움직임 (높은 곳으로 오르기·선로 건너기). 할 일을 정했으면 true
    bool MapStep(Game g, Player p, List<Player> enemies, List<int[]> avoid) => false;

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

    // 상대를 몰아갈 쪽: 가까운 구멍 (BOT_HOLE_RANGE 안, BOT_HOLE_BONUS 만큼 가까운 셈) 과 가까운 변 중에서
    static XY ExitDir(Game g, Player t)
    {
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
