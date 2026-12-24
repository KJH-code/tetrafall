using Tetrafall.Core.Js;
using static Tetrafall.Core.GameUtil;

namespace Tetrafall.Core;

// 날아가는 물건: 건축가 벽·기둥 (wall), 갈고리가 뽑은 난간 (rail)·소품 (prop)·블록 (block). 격자에서 빠진 판정 상자
public sealed class Slab
{
    public int id;
    public string k = "";
    public double x, y; // 가운데
    public int z, dx, dy, w, h; // 바닥 높이 · 네 방향 중 하나 · 나는 쪽과 직각인 폭 · 높이
    public int by; // 마지막에 찬 (던진) 사람 → 킬
    public double born, gone; // 만든 시각 · 날아온 거리
    public int rails; // 부순 난간 칸
    public readonly HashSet<int> hit = new(); // 이미 맞은 사람 (한 번만)
}

// 만화 판 건축가·갈고리만 쓰는 플레이어 상태
public sealed partial class Player
{
    public XY? wallDir; // 벌떡 벽을 세우는 쪽
    public bool hookAir; // 뚫어뻥을 공중에서 던졌는지 (땅 = 머리 위로, 공중 = 매달리기)
    public Zip? zip; // 매달리러 날아가는 중 (빠르기는 zipDir·zipUntil)
    public Swing? swing; // 빙글빙글 돌리는 중
    public int heldBy; // 나를 붙든 사람 (0 = 없음)
}

// 건축가·갈고리의 새 기술 (만화 판만). 여기는 다른 파일이 부르는 자리 (Crew…) 와 날아가는 물건. 집 앞면은 Game.CharBuilder.cs, 머리 위로·매달리기·빙글빙글은 Game.CharHook.cs, 수치 ConfigCrew.cs
// 부르는 줄은 Game.CxWire.cs·Game.Cmd.cs·Game.Physics.cs·Game.Round.cs·Game.Players.cs (docs/remake/interfaces-2.md F)
public sealed partial class Game
{
    public readonly List<Slab> slabs = new();

    // 네 방향 중 가까운 쪽
    static (int x, int y) FourWay(double dx, double dy) => Math.Abs(dx) >= Math.Abs(dy) ? (Sign(dx), 0) : (0, Sign(dy));

    // ---------- 부르는 자리 ----------
    // 모두 치움: 판 시작 (난간·맵을 놓기 전) · 판 끝. 붙들린 사람도 다 풂
    void CrewReset()
    {
        foreach (var p in Players())
        {
            if (p.swing != null) SwingDrop(p);
            p.heldBy = 0;
            ZipStop(p);
        }
        slabs.Clear();
        foreach (var f in facades.ToList()) FacadeRemove(f);
    }

    // 틱마다 (playing): 볼링 (UpdateBowl) 뒤. 날아가는 물건·집 앞면·빙글빙글
    void CrewTick(double dtMs)
    {
        foreach (var p in Players().ToList())
        {
            if (p.zip != null) ZipTick(p);
            if (p.swing != null) SwingTick(p);
        }
        foreach (var s in slabs.ToList()) SlabTick(s, dtMs / 1000);
        foreach (var f in facades.ToList()) FacadeTick(f);
    }

    // 이 사람에게 얽힌 것 (붙듦·붙들림·매달리기) 을 풂: 죽음·나감·제자리로·판 시작
    void CrewKill(Player p)
    {
        if (p.swing != null) SwingDrop(p);
        if (p.heldBy != 0 && GetPlayer(p.heldBy) is { swing: { } s } by && s.target == p.id) SwingDrop(by);
        p.heldBy = 0;
        ZipStop(p);
    }

    // t 가 맞은 뒤 (넉백이 들어간 뒤): 돌리던 갈고리면 놓침
    void CrewHit(Player t)
    {
        ZipStop(t);
        if (t.swing != null) SwingDrop(t);
    }

    // 날아온 사람이 칸 (hits) 에 부딪힘: 건축가 벽이면 벽이 대신 날아가고 사람은 거의 멈춤. 탱크 돌진은 벽을 치고 그대로 나아감
    void CrewWall(Player p, int axis, List<int[]> hits, double speed, ref bool pass)
    {
        if (bblocks.Count == 0) return;
        bool charge = time < p.chargeUntil, thrown = !charge && p.kbHit && time < p.stunUntil && speed >= C.SLAB_CATCH_SPEED;
        if (!charge && !thrown) return;
        double v = charge ? (axis == 0 ? p.chargeDir!.x : p.chargeDir!.y) : axis == 0 ? p.kbx : p.kby;
        if (charge && Math.Abs(v) < C.SLAB_CHARGE_DOT) return;
        BBlock? b = null;
        foreach (var h in hits) if (b == null) bblocks.TryGetValue(CellKey(h[0], h[1], h[2]), out b);
        if (b == null || !KickWall(b, axis == 0 ? v : 0, axis == 1 ? v : 0, charge ? p.id : p.lastHit?.by ?? b.owner)) return;
        var s = b.kind != "fac" ? slabs[^1] : null; // 방금 날아간 벽. 집 앞면은 기울기만 하고 그 자리에 있음
        pass = s != null;
        if (!thrown) return;
        p.kbx *= C.SLAB_CATCH_KEEP;
        p.kby *= C.SLAB_CATCH_KEEP;
        if (s == null) return;
        s.hit.Add(p.id); // 받아 준 벽에 또 맞지 않게
        Emit(o => o.P("type", "slabCatch").P("who", p.id).P("id", s.id));
        Log($"  [벽] {p.name} 을 벽이 받아 줌");
    }

    // 걷기 배율 (1 = 그대로). MudWalk 와 같은 두 자리에서 곱함
    double CrewWalk(Player p) => p.swing != null ? C.SWING_WALK : 1;

    // ---------- 벽 차기 ----------
    // 세게 친 평타 (마무리 타·지상 마지막 타·건축가 망치) 가 닿은 벽·기둥·집 앞면을 보는 쪽으로. 하나라도 쳤으면 true
    bool KickWalls(Player p, double range, double cosHalf)
    {
        double fx = JsMath.Cos(p.yaw), fy = JsMath.Sin(p.yaw);
        List<BBlock>? near = null; // 묶음마다 가장 먼저 닿은 칸 하나
        foreach (var b in bblocks.Values)
        {
            double dx = b.x + 0.5 - p.x, dy = b.y + 0.5 - p.y, dist = JsMath.Hypot(dx, dy);
            if (dist > range + C.SLAB_REACH_PAD || b.z + 1 < p.z - 0.1 || b.z > p.z + C.PLAYER_HEIGHT) continue;
            if (dist > C.BASIC_STEP_GAP + C.SLAB_REACH_PAD && (dx * fx + dy * fy) / dist < cosHalf) continue;
            if (near == null || near.All(q => q.group != b.group)) (near ??= new()).Add(b);
        }
        if (near == null) return false;
        bool any = false;
        foreach (var b in near) any |= KickWall(b, fx, fy, p.id);
        if (any) p.freezeUntil = Math.Max(p.freezeUntil, time + C.COMIC_STOP_MS["light"]); // 친 손맛
        return any;
    }

    // 건축가 블록 묶음을 (dx, dy) 쪽으로 날림. 집 앞면이면 그쪽으로 기울임. 날렸으면 (기울였으면) true. by = 친 사람 (킬)
    public bool KickWall(BBlock b, double dx, double dy, int by)
    {
        if (facades.Find(q => q.id == b.group) is { } f) return FacadeTurn(f, dx, dy, by);
        if (b.kind is not ("wall" or "pad" or "third") || (dx == 0 && dy == 0)) return false;
        var g = bblocks.Values.Where(q => q.group == b.group).ToList();
        if (g.Count == 0) return false;
        var cols = g.Select(q => (q.x, q.y)).Distinct().ToList();
        int z = g.Min(q => q.z), h = g.Max(q => q.z) - z + 1;
        foreach (var q in g)
        {
            bblocks.Remove(CellKey(q.x, q.y, q.z));
            grid[Idx(q.x, q.y, q.z)] = 0;
        }
        GridChanged();
        var (ux, uy) = FourWay(dx, dy);
        SlabStart("wall", cols.Average(c => c.x + 0.5), cols.Average(c => c.y + 0.5), z, ux, uy, cols.Count, h, by); // 어느 쪽으로 차도 넓은 면이 앞을 봄
        Log($"  [벽] {GetPlayer(by)?.name ?? "?"} {(b.kind == "pad" ? "기둥" : b.kind == "third" ? "상자" : "벽")} 날림{(b.owner != by ? " (남의 것)" : "")}");
        return true;
    }

    Slab SlabStart(string k, double x, double y, int z, int dx, int dy, int w, int h, int by)
    {
        var s = new Slab { id = ++bgroup, k = k, x = x, y = y, z = z, dx = dx, dy = dy, w = w, h = h, by = by, born = time };
        slabs.Add(s);
        Emit(o => o.P("type", "slab").P("id", s.id).P("k", k).P("by", by).P("x", x).P("y", y).P("z", z).P("dx", dx).P("dy", dy).P("w", w).P("h", h));
        return s;
    }

    // ---------- 날아가는 동안 ----------
    void SlabTick(Slab s, double dt)
    {
        double step = Math.Min(C.SLAB_SPEED * dt, C.SLAB_LEN - s.gone);
        s.x += s.dx * step;
        s.y += s.dy * step;
        s.gone += step;
        SlabHits(s);
        string? why = SlabCells(s);
        if (why == null && s.gone >= C.SLAB_LEN - EPS) why = "far";
        if (why == null) return;
        slabs.Remove(s);
        Emit(o => o.P("type", "slabEnd").P("id", s.id).P("x", s.x).P("y", s.y).P("why", why));
    }

    void SlabHits(Slab s)
    {
        foreach (var t in Players().ToList())
        {
            if (!OnField(t) || t.heldBy != 0 || s.hit.Contains(t.id) || (t.id == s.by && time - s.born < C.SLAB_SKIP_MS) || SameTeam(GetPlayer(s.by), t)) continue;
            double rx = t.x - s.x, ry = t.y - s.y;
            if (Math.Abs(rx * s.dx + ry * s.dy) > C.SLAB_THICK || Math.Abs(rx * s.dy - ry * s.dx) > s.w / 2.0 + C.PLAYER_HALF) continue;
            if (t.z > s.z + s.h - EPS || t.z + C.PLAYER_HEIGHT < s.z + EPS) continue; // 위에 섰거나 (뛰어넘거나) 아래로 떨어지는 중
            s.hit.Add(t.id);
            bool hit = ApplyKnockback(t, s.dx, s.dy, C.SLAB_KB, C.SLAB_UP, C.SLAB_STUN_MS, C.SLAB_DMG, new Src(s.by, "slab"), true);
            Emit(o => o.P("type", "hit").P("kind", "slab").P("by", s.by).P("target", t.id).P("ok", hit));
            if (hit) Log($"  [벽] {GetPlayer(s.by)?.name ?? "?"} → {t.name} {(s.k == "wall" ? "벽" : s.k == "rail" ? "난간" : s.k == "prop" ? "소품" : "블록")}에 맞음 ({t.name} {JsNumber.ToJs(t.damage)}%)");
        }
    }

    // 앞면이 들어간 칸: 난간은 부수며 지나감 · 다른 벽은 그 벽이 이어서 날아감 · 그 밖은 부서짐. 부서질 까닭을 돌려줌 (계속 날면 null)
    string? SlabCells(Slab s)
    {
        string? why = null;
        bool broke = false;
        for (double k = 0.5 - s.w / 2.0; k < s.w / 2.0; k++)
        {
            int x = (int)Math.Floor(s.x + s.dx * 0.5 + (s.dy != 0 ? k : 0)), y = (int)Math.Floor(s.y + s.dy * 0.5 + (s.dx != 0 ? k : 0));
            for (int z = s.z; z < s.z + s.h; z++)
            {
                if (bblocks.TryGetValue(CellKey(x, y, z), out var b))
                {
                    KickWall(b, s.dx, s.dy, s.by);
                    why ??= "slab";
                }
                else if (RailAt(x, y) != RAIL_NONE && z < C.RAIL_H && GridAt(x, y, z) == Pieces.CELL.TERRAIN)
                {
                    if (s.rails >= C.SLAB_RAILS) why ??= "rail";
                    else if (BreakRail(x, y, s.by, s.dx, s.dy))
                    {
                        s.rails++;
                        broke = true;
                    }
                }
                else if (z >= 0 && SolidAt(x, y, z)) why ??= "block";
            }
        }
        if (broke) GridChanged();
        return why;
    }

    // ---------- 스냅샷 ----------
    // 맨 위 (맵 칸 뒤): slabs · fac (있을 때만)
    void WriteCrew(JsonOut o)
    {
        if (slabs.Count > 0)
        {
            o.Key("slabs").Arr();
            foreach (var s in slabs) o.Obj().P("id", s.id).P("k", s.k).P("x", s.x).P("y", s.y).P("z", s.z).P("dx", s.dx).P("dy", s.dy).P("w", s.w).P("h", s.h).P("by", s.by).P("age", time - s.born).EndObj();
            o.EndArr();
        }
        if (facades.Count > 0)
        {
            o.Key("fac").Arr();
            foreach (var f in facades) o.Obj().P("id", f.id).P("x", f.x).P("y", f.y).P("z", f.z).P("ax", f.ax).P("ay", f.ay).P("in", Math.Max(0, f.at - time)).P("of", f.of).P("by", f.by).EndObj();
            o.EndArr();
        }
    }

    // players[]: heldBy · swing (있을 때만)
    void WriteCrewPlayer(JsonOut o, Player p)
    {
        if (p.heldBy != 0) o.P("heldBy", p.heldBy);
        if (p.swing is { } s) o.Key("swing").Obj().P("t", s.target != 0 ? s.target : null).P("k", s.k).P("a", s.a).P("in", Math.Max(0, s.end - time)).EndObj();
    }

    // players[].pr 맨 끝: zip · zx · zy · hd (0 이 아닐 때만)
    void WriteCrewPr(JsonOut o, Player p)
    {
        if (time < p.zipUntil && p.zipDir != null) o.P("zip", p.zipUntil - time).P("zx", p.zipDir.x * C.HOOK_ZIP_SPEED).P("zy", p.zipDir.y * C.HOOK_ZIP_SPEED);
        if (p.heldBy != 0) o.P("hd", 1);
    }
}
