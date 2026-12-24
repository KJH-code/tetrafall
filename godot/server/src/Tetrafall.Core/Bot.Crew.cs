using Tetrafall.Core.Js;

namespace Tetrafall.Core;

// 만화 판 봇: 건축가·갈고리의 새 기술 (수치 ConfigCrew.cs BOT_*). 부르는 줄은 Bot.cs Think·UseSkills·CharRecover, Bot.Comic.cs ComicDangers.
// 난수는 건축가·갈고리 봇만 씀 → 닌자·탱크만 있는 판은 예전과 같음
public sealed partial class BotBrain
{
    double crewRollAt, crewRoll = 1; // 확률은 BOT_CREW_ROLL_MS 마다 한 번 굴림 (판단할 때마다 굴리면 거의 늘 하게 됨)
    double zipWishUntil; // 뛰어올라 매달리기로 날아가 차려는 중

    bool Roll(Game g, double chance)
    {
        if (g.time >= crewRollAt)
        {
            crewRollAt = g.time + C.BOT_CREW_ROLL_MS;
            crewRoll = rng();
        }
        return crewRoll < chance;
    }

    // 피할 칸 더하기: 쓰러질 집 앞면 (창문 칸은 안전)·날아오는 벽
    void CrewDangers(Game g, Player p, List<Danger> dangers)
    {
        foreach (var f in g.facades)
        {
            if (f.by == p.id || g.SameTeam(g.GetPlayer(f.by), p) || p.z > f.z + C.FAC_SAFE_H) continue;
            var cells = new List<int[]>();
            int r = (int)C.FAC_H;
            for (int x = f.x - r; x <= f.x + r; x++) for (int y = f.y - r; y <= f.y + r; y++) if (Game.FacadeCell(f, x, y) == false) cells.Add(new[] { x, y });
            dangers.Add(new Danger(cells, Math.Max(0, f.at - g.time), $"fac:{f.id}:{f.ax},{f.ay}"));
        }
        foreach (var s in g.slabs)
        {
            if (s.by == p.id || g.SameTeam(g.GetPlayer(s.by), p) || s.hit.Contains(p.id) || p.z >= s.z + s.h) continue;
            var cells = new List<int[]>();
            for (double a = 0; a <= C.SLAB_LEN - s.gone; a++)
                for (double k = 0.5 - s.w / 2.0; k < s.w / 2.0; k++) cells.Add(new[] { (int)Math.Floor(s.x + s.dx * a + (s.dy != 0 ? k : 0)), (int)Math.Floor(s.y + s.dy * a + (s.dx != 0 ? k : 0)) });
            double along = (p.x - s.x) * s.dx + (p.y - s.y) * s.dy;
            if (along > 0) dangers.Add(new Danger(cells, along / C.SLAB_SPEED * 1000, $"slab:{s.id}"));
        }
    }

    void Stand(double yaw, double fwd = 0)
    {
        input.yaw = yaw;
        input.pitch = 0;
        input.fwd = fwd;
        input.strafe = 0;
    }

    // 다른 판단보다 먼저: 붙들린 중·날아가는 중·돌리는 중·벽을 세우는 중. 할 일을 정했으면 true
    bool CrewStep(Game g, Player p, List<Player> enemies, List<int[]> avoid)
    {
        if (p.heldBy != 0)
        {
            Stand(p.yaw);
            return true;
        }
        if (p.zip != null)
        {
            var to = RecoverPoint(p);
            Stand(JsMath.Atan2(to.y - p.y, to.x - p.x), 1); // 튀어 오르면 바로 안쪽으로
            return true;
        }
        if (p.swing != null)
        {
            if (OverlapsCells(p, avoid)) return false; // 깔리느니 피함
            var near = Nearest(p, enemies);
            var dir = p.swing.target != 0 || near == null ? ExitDir(g, p) : new XY(near.x - p.x, near.y - p.y);
            Stand(JsMath.Atan2(dir.y, dir.x), p.swing.target != 0 && EdgeDist(p.x, p.y) > 2 ? 1 : 0);
            return true;
        }
        if (p.wallAt != 0 && !OverlapsCells(p, avoid))
        {
            Stand(p.yaw); // 제가 세울 벽 속으로 걸어 들어가지 않게
            return true;
        }
        if (g.time < zipWishUntil && !p.grounded && g.time >= p.skillReadyAt && Nearest(p, enemies) is { } t)
        {
            zipWishUntil = 0;
            Stand(JsMath.Atan2(t.y - p.y, t.x - p.x), 1);
            Send(g, p);
            Act(g, p, "skill");
            return true;
        }
        return false;
    }

    static XY Four(double dx, double dy) => Math.Abs(dx) >= Math.Abs(dy) ? new XY(Math.Sign(dx), 0) : new XY(0, Math.Sign(dy));

    // 칸 (x, y) 에서 u 쪽 [from, to] 안, 옆으로 half 안에 t 가 있나
    static bool InLane(double x, double y, XY u, Player t, double from, double to, double half)
    {
        double along = (t.x - x) * u.x + (t.y - y) * u.y, side = Math.Abs((t.x - x) * u.y - (t.y - y) * u.x);
        return along >= from && along <= to && side <= half;
    }

    // ms 뒤 t 가 있을 자리: 눈에 보인 지난 BOT_LEAD_SEE_MS 의 움직임이 이어진다고 봄. 묶여 있으면 지금 자리
    static XY Lead(Game g, Player t, double ms)
    {
        if (g.time < t.stunUntil) return new XY(t.x, t.y);
        var (x, y, _) = t.track.At(g.time - C.BOT_LEAD_SEE_MS, g.time, t);
        double k = ms / C.BOT_LEAD_SEE_MS;
        return new XY(t.x + (t.x - x) * k, t.y + (t.y - y) * k);
    }

    bool CrewUse(Game g, Player p, string name)
    {
        Send(g, p);
        double before = p.ult;
        Act(g, p, name);
        return name == "ult" ? p.ult != before : p.skillReadyAt > g.time;
    }

    // 건축가: 상대 쪽으로 벽을 차거나 집을 기울임 → 묶였거나 가까운 상대에게 집 → 사이에 벽
    bool BuilderSkills(Game g, Player p, Player t, List<Player> enemies)
    {
        double dist = JsMath.Hypot(t.x - p.x, t.y - p.y);
        bool level = Math.Abs(t.z - p.z) < 1, tied = g.time < t.stunUntil;
        if (p.atk == null && g.time >= p.pushReadyAt)
        {
            foreach (var b in g.bblocks.Values)
            {
                double bx = b.x + 0.5 - p.x, by = b.y + 0.5 - p.y, db = JsMath.Hypot(bx, by);
                if (db > C.PUSH_RANGE || db < 0.2 || Math.Abs(b.z - p.z) > 1) continue;
                var u = Four(bx, by);
                if ((bx * u.x + by * u.y) / db < 0.8) continue; // 비스듬하면 다른 쪽으로 날아감
                bool good;
                if (g.facades.Find(f => f.id == b.group) is { } f)
                {
                    double s = f.ax * u.x + f.ay * u.y;
                    good = s != 0 && (s < 0 || !f.lean) && f.at - g.time > C.FAC_KICK_MS && InLane(f.x + 0.5, f.y + 0.5, u, t, 0.5, C.FAC_H + 0.5, 1.5); // 되밀거나 더 빨리 쓰러뜨림
                }
                else good = InLane(b.x + 0.5, b.y + 0.5, u, t, C.BOT_SLAB_NEAR, C.BOT_SLAB_FAR, b.kind == "wall" ? 1.5 : 0.7);
                if (!good) continue;
                Stand(JsMath.Atan2(by, bx));
                Send(g, p);
                Act(g, p, "push");
                return true;
            }
        }
        var to = Four(t.x - p.x, t.y - p.y);
        double cx = Math.Floor(p.x) + 0.5, cy = Math.Floor(p.y) + 0.5; // 벽·집은 내가 선 칸에서 줄을 맞춤
        if (p.ult >= g.UltMax(p) && p.grounded && FacadeDir(g, p, new XY(cx, cy), enemies) is { } fac)
        {
            Stand(JsMath.Atan2(fac.y, fac.x));
            return CrewUse(g, p, "ult");
        }
        if (g.time >= p.skillReadyAt && level && p.grounded && InLane(cx, cy, to, t, C.BOT_WALL_FROM, C.BOT_WALL_TO, 1.4) && (tied || dist < 2.2 || Roll(g, C.BOT_WALL_CHANCE)))
        {
            Stand(JsMath.Atan2(to.y, to.x));
            return CrewUse(g, p, "skill");
        }
        return false;
    }

    // 집을 세울 쪽: 쓰러질 자리에 상대가 가장 많은 쪽. 둘 이상이거나 묶인 사람이 있으면 바로, 한 명뿐이면 가끔. 없으면 null
    XY? FacadeDir(Game g, Player p, XY from, List<Player> enemies)
    {
        XY? best = null;
        int bn = 0;
        bool sure = false;
        foreach (var u in new[] { new XY(1, 0), new XY(-1, 0), new XY(0, 1), new XY(0, -1) })
        {
            var hit = enemies.Where(o => Math.Abs(o.z - p.z) < 1 && InLane(from.x, from.y, u, o, C.BOT_FAC_FROM, C.BOT_FAC_TO, 1.4)).ToList();
            if (hit.Count <= bn) continue;
            (best, bn, sure) = (u, hit.Count, hit.Count > 1 || hit.Any(o => g.time < o.stunUntil));
        }
        return best != null && (sure || Roll(g, C.BOT_FAC_CHANCE)) ? best : null;
    }

    // 갈고리: 가까우면 잡아 돌리고, 등 뒤가 낭떠러지면 넘기고, 가끔 물건을 뽑아 던지거나 날아가 참
    bool HookSkills(Game g, Player p, Player t)
    {
        double dx = t.x - p.x, dy = t.y - p.y, dist = JsMath.Hypot(dx, dy), yaw = JsMath.Atan2(dy, dx);
        bool open = g.time >= t.iframeUntil && g.time >= t.shieldUntil && t.heldBy == 0;
        if (p.ult >= g.UltMax(p) && open)
        {
            if (dist <= C.SWING_RANGE - C.BOT_SWING_GAP && Math.Abs(t.z - p.z) < C.SWING_GRAB_H - C.BOT_SWING_GAP)
            {
                Stand(yaw);
                return CrewUse(g, p, "ult");
            }
            var u = Four(dx, dy);
            if (p.grounded && Math.Abs(t.z - p.z) < 1 && InLane(p.x, p.y, u, t, C.BOT_THROW_FROM, C.BOT_THROW_TO, 1.2) && Roll(g, C.BOT_THROW_CHANCE))
                for (int i = 0; i < 8; i++)
                {
                    double a = i * Math.PI / 4;
                    if (g.SwingThing(p, a) == null) continue;
                    Stand(a);
                    return CrewUse(g, p, "ult");
                }
        }
        if (g.time < p.skillReadyAt || !p.grounded || !open || dist < 1 || Math.Abs(t.z - p.z) >= 1.5) return false;
        var at = Lead(g, t, C.OVER_WIND_MS + C.HOOK_FLY_MS); // 뚫어뻥이 닿을 때 있을 자리
        (dx, dy) = (at.x - p.x, at.y - p.y);
        (dist, yaw) = (JsMath.Hypot(dx, dy), JsMath.Atan2(dy, dx));
        if (dist < 1 || dist > C.HOOK_RANGE * 0.9) return false;
        if (g.HookRayBlock(p, yaw, 0) is { } wall && wall.d < dist) return false; // 벽에 먼저 붙음
        double over = (C.OVER_BACK + t.damage * C.OVER_PCT) * (Game.HasCard(p, "magnet") ? -1 : 1);
        double lx = p.x - dx / dist * over, ly = p.y - dy / dist * over;
        if (BadSpot(g, lx, ly) || (g.time < t.stunUntil && t.comboHits > 0) || Roll(g, C.BOT_OVER_CHANCE))
        {
            Stand(yaw);
            return CrewUse(g, p, "skill");
        }
        if (dist < C.BOT_ZIP_FROM || !Roll(g, C.BOT_OVER_CHANCE + C.BOT_ZIP_CHANCE)) return false;
        Stand(yaw, 1);
        input.jump = true;
        zipWishUntil = g.time + C.BOT_CREW_ROLL_MS;
        return true;
    }

    // 넘긴 사람이 떨어지거나 (판 끝), 치이거나 (종이 울린 선로), 잠길 (곧 시멘트가 덮는 낮은 칸) 자리인가
    static bool BadSpot(Game g, double x, double y)
    {
        if (EdgeDist(x, y) < C.BOT_OVER_EDGE) return true;
        int cx = (int)Math.Floor(x), cy = (int)Math.Floor(y);
        if (g.OnTrack(cx)) return g.TrainLeft() is { } left && left <= C.SUB_WARN_MS;
        double mud = g.SiteNext() is { } n && n.left <= C.BOT_MUD_SEE_MS ? n.z : g.SiteTop();
        return g.Rule.id == "site" && g.ColumnTop(cx, cy) < mud;
    }

    // 떨어지는 갈고리가 지금 던지면 (닿을 때쯤) 붙을 곳이 있나: 난간·블록, 또는 판 옆면
    static bool HookSaves(Game g, Player p, double yaw)
    {
        if (g.HookRayBlock(p, yaw, 0) != null) return true;
        double s = C.HOOK_FLY_MS / 1000, z = p.z + p.vz * s - C.GRAVITY * s * s / 2;
        return z < C.ZIP_EDGE_HI - 0.1 && z > C.ZIP_EDGE_LO + 0.3 && Math.Max(Math.Max(-p.x, p.x - W), Math.Max(-p.y, p.y - D)) < C.HOOK_RANGE - 1;
    }
}
