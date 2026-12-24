using Tetrafall.Core.Js;
using static Tetrafall.Core.GameUtil;

namespace Tetrafall.Core;

// server/char-hook.js — 갈고리 (S3)
public sealed partial class Game
{
    // 갈고리가 닿은 블록 칸 { x, y, z, d(수평 거리) }
    public sealed record HookHit(int x, int y, int z, double d);

    // 보는 방향 HOOK_RANGE 안 (반각 HOOK_HALF_ANGLE_DEG, 높이 차 2칸 안) 가장 가까운 상대
    public Player? HookTarget(Player p)
    {
        double fx = JsMath.Cos(p.yaw), fy = JsMath.Sin(p.yaw);
        double cosHalf = JsMath.Cos(C.HOOK_HALF_ANGLE_DEG * Math.PI / 180);
        Player? best = null;
        double bd = double.PositiveInfinity;
        foreach (var t in Players())
        {
            if (!Foe(p, t) || t.heldBy != 0) continue;
            var s = SeenPos(p, t); // 만화 판: 던진 사람이 보던 자리
            double dx = s.x - p.x, dy = s.y - p.y;
            double d = JsMath.Hypot(dx, dy);
            if (d > C.HOOK_RANGE || d < 0.3 || Math.Abs(s.z - p.z) > 2 || (dx * fx + dy * fy) / d < cosHalf) continue;
            if (d < bd)
            {
                bd = d;
                best = t;
            }
        }
        return best;
    }

    // 갈고리가 닿는 첫 블록 (격자 칸 또는 떨어지는 블록, 필드 바닥은 아님). 조준 방향(yaw + pitch) 3D 직선을 눈 높이에서 HOOK_RANGE 만큼.
    // 놓치면 보조로 발 층·한 칸 위 층을 수평으로. skip(x, y, z): 이 칸은 없는 셈 (R: 조종 중인 블록)
    public HookHit? HookRayBlock(Player p, double yaw, double pitch, Func<int, int, int, bool>? skip = null)
    {
        bool Solid(int x, int y, int z) => z >= 0 && z < H && ((InXY(x, y) && grid[Idx(x, y, z)] != 0) || pieceCells.ContainsKey(CellKey(x, y, z))) && !(skip != null && skip(x, y, z));
        double cp = JsMath.Cos(pitch);
        double dxr = JsMath.Cos(yaw) * cp, dyr = JsMath.Sin(yaw) * cp, dzr = JsMath.Sin(pitch);
        double ex = p.x, ey = p.y, ez = p.z + C.EYE_HEIGHT;
        for (double d = 0; d <= C.HOOK_RANGE + 1e-9; d += 0.05)
        {
            double px = ex + dxr * d, py = ey + dyr * d, pz = ez + dzr * d;
            if (pz < 0 && InXY((int)Math.Floor(px), (int)Math.Floor(py))) break; // 필드 바닥에 닿음
            int x = (int)Math.Floor(px), y = (int)Math.Floor(py), z = (int)Math.Floor(pz);
            if (Solid(x, y, z)) return new HookHit(x, y, z, JsMath.Hypot(px - p.x, py - p.y));
        }
        double fx = JsMath.Cos(yaw), fy = JsMath.Sin(yaw);
        for (double d = C.PLAYER_HALF; d <= C.HOOK_RANGE + 1e-9; d += 0.1)
        {
            int x = (int)Math.Floor(p.x + fx * d), y = (int)Math.Floor(p.y + fy * d);
            int z0 = (int)Math.Floor(p.z + 0.05);
            foreach (var z in new[] { z0, z0 + 1 }) if (Solid(x, y, z)) return new HookHit(x, y, z, d);
        }
        return null;
    }

    public static double Pitch0(Player p) => double.IsNaN(p.pitch) ? 0 : p.pitch; // JS p.pitch || 0

    // R 보조 판정: 보는 방향 반각 HOOK_GRAB_CONE_DEG, 수평 HOOK_RANGE 안, 발 층 -1 ~ +2 층의 블록 중 가장 가까운 것 (같으면 높은 칸)
    public HookHit? HookConeBlock(Player p, Func<int, int, int, bool>? skip = null)
    {
        double fx = JsMath.Cos(p.yaw), fy = JsMath.Sin(p.yaw);
        double cosHalf = JsMath.Cos(C.HOOK_GRAB_CONE_DEG * Math.PI / 180);
        int z0 = (int)Math.Floor(p.z + 0.05);
        HookHit? best = null;
        int R = (int)Math.Ceiling(C.HOOK_RANGE) + 1;
        for (int x = (int)Math.Floor(p.x) - R; x <= (int)Math.Floor(p.x) + R; x++)
        {
            for (int y = (int)Math.Floor(p.y) - R; y <= (int)Math.Floor(p.y) + R; y++)
            {
                double dx = x + 0.5 - p.x, dy = y + 0.5 - p.y;
                double d = JsMath.Hypot(dx, dy);
                if (d > C.HOOK_RANGE + 0.5 || d < 0.5 || (dx * fx + dy * fy) / d < cosHalf) continue;
                for (int z = Math.Max(0, z0 - 1); z <= Math.Min(H - 1, z0 + 2); z++)
                {
                    if (!((InXY(x, y) && grid[Idx(x, y, z)] != 0) || pieceCells.ContainsKey(CellKey(x, y, z))) || (skip != null && skip(x, y, z))) continue;
                    if (best == null || d < best.d - 1e-9 || (Math.Abs(d - best.d) < 1e-9 && z > best.z)) best = new HookHit(x, y, z, d);
                }
            }
        }
        return best;
    }

    // 상대를 내 앞 HOOK_PULL_TO 거리까지 끌어옴 (블록에 막히면 거기까지). 콤보 한 타 (넉백 없이 경직 + 피해)
    public bool PullTo(Player p, Player t, double stunMs, double gain, string kind)
    {
        if (Invulnerable(t)) return false;
        double dx = p.x - t.x, dy = p.y - t.y;
        double d = JsMath.Hypot(dx, dy);
        if (d == 0) d = 1;
        double go = Math.Max(0, d - C.HOOK_PULL_TO);
        MoveAxis(t, 0, dx / d * go);
        MoveAxis(t, 1, dy / d * go);
        bool hit = ApplyKnockback(t, dx, dy, 0, 0, stunMs, gain, new Src(p.id, kind));
        t.kbx = 0;
        t.kby = 0;
        return hit;
    }

    // F: 갈고리를 던짐. 판정은 HOOK_FLY_MS 뒤 갈고리가 닿는 순간 (HookLand). 빗나가도 쿨타임
    public bool HookPull(Player p)
    {
        p.hookFly = new Windup { at = time + C.HOOK_FLY_MS, yaw = p.yaw };
        Emit(o => o.P("type", "hookThrow").P("who", p.id).P("yaw", p.yaw).P("ms", C.HOOK_FLY_MS));
        return true;
    }

    // 갈고리가 닿는 순간: 던진 방향, 지금 내 위치에서 상대·블록 판정
    public void HookLand(Player p)
    {
        double yaw = p.yaw;
        p.yaw = p.hookFly!.yaw;
        p.hookFly = null;
        if (!comic) HookResolve(p);
        else if (p.hookAir) HookZip(p);
        else HookOver(p);
        p.yaw = yaw;
    }

    public bool HookResolve(Player p)
    {
        var t = HookTarget(p);
        var block = HookRayBlock(p, p.yaw, Pitch0(p));
        double td = t != null ? JsMath.Hypot(t.x - p.x, t.y - p.y) : double.PositiveInfinity;
        if (block != null && block.d < td)
        {
            double go = Math.Max(0, block.d - C.PLAYER_HALF - 0.05);
            p.zipDir = new XY(JsMath.Cos(p.yaw), JsMath.Sin(p.yaw)); // 던진 방향
            p.zipUntil = time + go / C.HOOK_ZIP_SPEED * 1000;
            p.vz = Math.Max(p.vz, C.HOOK_ZIP_UP);
            p.grounded = false;
            p.kbx = 0;
            p.kby = 0;
            Emit(o => o.P("type", "hook").P("who", p.id).PNull("target").Key("block").Arr().Num(block.x).Num(block.y).Num(block.z).EndArr().P("yaw", p.yaw));
            Log($"  [스킬] {p.name} 갈고리 → 블록 ({block.x},{block.y},{block.z}) {JsNumber.ToFixed(go, 1)}칸 끌려감");
            return true;
        }
        Emit(o =>
        {
            o.P("type", "hook").P("who", p.id).Key("target");
            if (t != null) o.Num(t.id); else o.Null();
            o.PNull("block").P("yaw", p.yaw);
        });
        if (t == null)
        {
            Log($"  [스킬] {p.name} 갈고리 빗나감");
            return true; // 빗나가도 쿨타임
        }
        bool hit = PullTo(p, t, C.HOOK_STUN_MS, C.HOOK_DAMAGE, "hook");
        if (hit && !p.loaded)
        {
            p.loaded = true; // 끌어오면 장전
            Emit(o => o.P("type", "reload").P("who", p.id));
        }
        Log($"  [스킬] {p.name} 갈고리 → {t.name}{(hit ? $" ({t.name} {JsNumber.ToJs(t.damage)}%) 장전" : " 무적이라 무시")}");
        return true;
    }

    // game-util.js pieceCellValue: 떨어지는 블록 칸의 격자 값
    public static byte PieceCellValue(Piece pc)
    {
        if (pc.ghostBy is int gb && gb != 0) return (byte)(Pieces.CELL.GHOST_BASE + pc.ghostColor);
        return pc.thrownBy is int tb && tb != 0 ? Pieces.CELL.THROWN : Pieces.CellOfShape(pc.shape);
    }

    // R 으로 뽑을 덩어리: 떨어지는 블록이면 통째로, 쌓인 블록이면 같은 블록 id·같은 색으로 6방향 이어진 칸 전부, 시작 지형·건축가 블록·id 없는 칸은 1칸
    public (Piece? piece, List<GrabCell> cells) HookGroup(HookHit b)
    {
        long key = CellKey(b.x, b.y, b.z);
        if (pieceCells.TryGetValue(key, out int pid))
        {
            var pc = pieces.First(x => x.id == pid);
            byte pv = PieceCellValue(pc);
            return (pc, PieceWorldCells(pc).Select(c => new GrabCell { x = c[0], y = c[1], z = c[2], v = pv, meta = null }).ToList());
        }
        int i0 = Idx(b.x, b.y, b.z);
        byte v = grid[i0];
        int id = gridPiece[i0];
        var meta = bblocks.TryGetValue(key, out var bb) ? bb : null;
        if (id == 0 || meta != null || !(v == Pieces.CELL.THROWN || v >= Pieces.CELL.SHAPE_BASE)) return (null, new List<GrabCell> { new() { x = b.x, y = b.y, z = b.z, v = v, meta = meta } });
        var cells = new List<GrabCell>();
        var seen = new HashSet<long> { key };
        var stack = new List<int[]> { new[] { b.x, b.y, b.z } };
        while (stack.Count > 0)
        {
            var c = stack[^1];
            stack.RemoveAt(stack.Count - 1);
            cells.Add(new GrabCell { x = c[0], y = c[1], z = c[2], v = v, meta = null });
            foreach (var dd in DIR6)
            {
                int nx = c[0] + dd[0], ny = c[1] + dd[1], nz = c[2] + dd[2];
                long k = CellKey(nx, ny, nz);
                if (seen.Contains(k) || !InXY(nx, ny) || nz < 0 || nz >= H) continue;
                seen.Add(k);
                int j = Idx(nx, ny, nz);
                if (grid[j] == v && gridPiece[j] == id) stack.Add(new[] { nx, ny, nz });
            }
        }
        return (null, cells);
    }

    // R 블록 내려찍기 1단계: 보는 방향 첫 블록의 덩어리를 뽑음 (격자에서 빠짐). 없으면 false (게이지 그대로)
    public bool HookGrab(Player p)
    {
        bool Skip(int x, int y, int z) => ControlledCell(x, y, z); // 조종 중인 블록은 안 잡음
        var b = HookRayBlock(p, p.yaw, Pitch0(p), Skip) ?? HookConeBlock(p, Skip);
        if (b == null) return false;
        var (piece, cells) = HookGroup(b);
        if (piece != null) RemovePiece(piece);
        else
        {
            foreach (var c in cells)
            {
                grid[Idx(c.x, c.y, c.z)] = 0;
                if (c.meta != null) bblocks.Remove(CellKey(c.x, c.y, c.z));
            }
            GridChanged();
        }
        foreach (var pc in pieces.ToList()) UpdateLanding(pc);
        var meta = cells.Count == 1 ? cells[0].meta : null; // 건축가 블록은 속성 그대로 옮김
        p.grab = new Grab { at = time + C.HOOK_GRAB_MS, cells = cells, meta = meta, from = new double[] { b.x, b.y, b.z }, dir = new XY(JsMath.Cos(p.yaw), JsMath.Sin(p.yaw)) };
        Emit(o =>
        {
            o.P("type", "blockGrab").P("who", p.id).Key("from").Arr().Num(b.x).Num(b.y).Num(b.z).EndArr();
            WriteCells(o, "cells", cells.Select(c => new[] { c.x, c.y, c.z }));
            o.P("v", cells[0].v).P("ms", C.HOOK_GRAB_MS).P("builder", meta != null).P("sky", piece != null && piece.sky);
        });
        Log($"  [필살] {p.name} 블록 뽑기 ({b.x},{b.y},{b.z}){(cells.Count > 1 ? $" {cells.Count}칸" : "")}{(piece != null ? (piece.sky ? " 하늘 블록" : " 떨어지는 블록") : "")}");
        return true;
    }

    // 조종 중인 블록의 칸인가
    public bool ControlledCell(int x, int y, int z)
    {
        if (!pieceCells.TryGetValue(CellKey(x, y, z), out int id)) return false;
        var pc = pieces.FirstOrDefault(q => q.id == id);
        return pc != null && pc.controller != null;
    }

    public void HookSlam(Player p)
    {
        var g = p.grab!;
        p.grab = null;
        var dir = g.dir!;
        int n = 0;
        foreach (var t in Players().ToList())
        {
            if (!Foe(p, t) || Math.Abs(t.z - p.z) > 2) continue;
            double along = (t.x - p.x) * dir.x + (t.y - p.y) * dir.y;
            double side = Math.Abs((t.x - p.x) * dir.y - (t.y - p.y) * dir.x);
            if (along < 0.3 || along > C.HOOK_SLAM_LEN + 0.5 || side > C.HOOK_SLAM_WIDTH) continue;
            bool hit = ApplyKnockback(t, dir.x, dir.y, C.HOOK_SLAM_KB_SPEED, C.HOOK_SLAM_KB_UP, C.HOOK_SLAM_STUN_MS, C.HOOK_SLAM_DAMAGE, new Src(p.id, "blockslam"), true);
            if (hit) n++;
            Emit(o => o.P("type", "hit").P("kind", "blockslam").P("by", p.id).P("target", t.id).P("ok", hit));
        }
        // 덩어리를 뽑은 모양 그대로 끝 칸을 중심으로, 모양 칸 아래 가장 높은 기둥 위에 박음. 필드 밖·떨어지는 블록과 겹치는 칸은 버림
        int ex = (int)Math.Floor(p.x + dir.x * C.HOOK_SLAM_LEN), ey = (int)Math.Floor(p.y + dir.y * C.HOOK_SLAM_LEN);
        int cx = (int)JsMath.Round(g.cells.Aggregate(0.0, (a, c) => a + c.x) / g.cells.Count - 0.5);
        int cy = (int)JsMath.Round(g.cells.Aggregate(0.0, (a, c) => a + c.y) / g.cells.Count - 0.5);
        var at = g.cells.Select(c => new GrabCell { x = ex + c.x - cx, y = ey + c.y - cy, z = c.z, v = c.v, meta = c.meta }).Where(c => InXY(c.x, c.y)).ToList();
        int z = 0;
        foreach (var c in at) z = Math.Max(z, ColumnTop(c.x, c.y));
        var placed = z < H ? at.Where(c => !pieceCells.ContainsKey(CellKey(c.x, c.y, z))).ToList() : new List<GrabCell>();
        int id = placed.Count > 1 ? ++pieceCounter : 0; // 다시 덩어리로 잡히게 새 id (1칸은 id 없음)
        foreach (var c in placed)
        {
            int i = Idx(c.x, c.y, z);
            grid[i] = c.v;
            gridPiece[i] = id;
            if (c.meta != null) bblocks[CellKey(c.x, c.y, z)] = new BBlock { x = c.x, y = c.y, z = z, owner = c.meta.owner, kind = c.meta.kind, group = c.meta.group, expiresAt = c.meta.expiresAt, born = c.meta.born };
        }
        var cells = placed.Select(c => new[] { c.x, c.y, z }).ToList();
        if (cells.Count > 0)
        {
            landed["hook"]++;
            GridChanged();
            foreach (var pc in pieces.ToList()) UpdateLanding(pc);
            // 박힌 칸 사람은 압사 대신 밀쳐냄 (내려찍은 방향으로 덩어리 밖, 막히면 블록 위로)
            foreach (var t in Players().ToList())
            {
                if (!OnField(t) || !cells.Any(c => OverlapsCell(t, c[0], c[1], z))) continue;
                XY? moved = null;
                for (double d = 0.1; d <= 4.5 && moved == null; d += 0.1)
                {
                    double mx = t.x + dir.x * d, my = t.y + dir.y * d;
                    if (OverlappingSolid(AabbAt(mx, my, t.z)).Count == 0) moved = new XY(mx, my);
                }
                if (moved != null) (t.x, t.y) = (moved.x, moved.y);
                else EjectFromBlocks(t);
            }
        }
        Emit(o =>
        {
            o.P("type", "blockSlam").P("who", p.id).Key("dir").Obj().P("x", dir.x).P("y", dir.y).EndObj().P("len", C.HOOK_SLAM_LEN).Key("cell");
            if (cells.Count > 0) o.Arr().Num(cells[0][0]).Num(cells[0][1]).Num(cells[0][2]).EndArr(); else o.Null();
            WriteCells(o, "cells", cells);
            o.P("builder", g.meta != null);
        });
        string where = cells.Count == 0 ? " → 필드 밖으로 사라짐" : cells.Count == 1 ? $" → ({string.Join(",", cells[0])}) 박힘" : $" → {cells.Count}칸 박힘 ({string.Join(",", cells[0])})";
        Log($"  [필살] {p.name} 블록 내려찍기 ({n}명){where}");
        ClearLayers();
    }

    // 뽑는 중에 맞음: 덩어리를 제자리로 (빈 칸만)
    public void HookGrabDrop(Player p)
    {
        var g = p.grab!;
        p.grab = null;
        int id = g.cells.Count > 1 ? ++pieceCounter : 0;
        foreach (var c in g.cells)
        {
            if (c.z >= H || grid[Idx(c.x, c.y, c.z)] != 0 || pieceCells.ContainsKey(CellKey(c.x, c.y, c.z))) continue;
            grid[Idx(c.x, c.y, c.z)] = c.v;
            gridPiece[Idx(c.x, c.y, c.z)] = id;
            if (c.meta != null) bblocks[CellKey(c.x, c.y, c.z)] = new BBlock { x = c.x, y = c.y, z = c.z, owner = c.meta.owner, kind = c.meta.kind, group = c.meta.group, expiresAt = c.meta.expiresAt, born = c.meta.born };
        }
        GridChanged();
        foreach (var pc in pieces.ToList()) UpdateLanding(pc);
    }

    // ---------- 만화 판 (수치 ConfigCrew.cs OVER_*·ZIP_*·SWING_*) ----------
    // 뚫어뻥이 먼저 닿은 것: 사람 (t) 또는 칸 (block), 둘 다 아니면 허공. 이벤트 hook 까지
    (Player? t, HookHit? block) HookTouch(Player p)
    {
        var t = HookTarget(p);
        var block = HookRayBlock(p, p.yaw, Pitch0(p));
        if (t != null && block != null && block.d < JsMath.Hypot(t.x - p.x, t.y - p.y)) t = null;
        if (t != null) block = null;
        Emit(o =>
        {
            o.P("type", "hook").P("who", p.id).P("target", t?.id).Key("block");
            if (block != null) o.Arr().Num(block.x).Num(block.y).Num(block.z).EndArr(); else o.Null();
            o.P("yaw", p.yaw);
        });
        return (t, block);
    }

    // 땅 F: 붙은 상대를 끌어와 내 머리 위로 넘겨 등 뒤로. 벽·소품에 먼저 닿으면 거기 붙고 끝
    void HookOver(Player p)
    {
        var (t, block) = HookTouch(p);
        if (t == null)
        {
            Log($"  [스킬] {p.name} 뚫어뻥 {(block != null ? "벽에 붙음" : "빗나감")}");
            return;
        }
        double dx = p.x - t.x, dy = p.y - t.y, dist = JsMath.Hypot(dx, dy);
        double take = (p.mods?.kbDealt ?? 1) * (t.mods?.kbTaken ?? 1);
        double go = (HasCard(p, "magnet") ? 0 : dist) + (C.OVER_BACK + t.damage * C.OVER_PCT) * take; // 거꾸로 주먹: 앞으로 넘김 (방향은 CardHitBefore 가 뒤집음)
        if (take < C.OVER_LIGHT) go = dist * C.OVER_LIGHT_K;
        var (grav, damp) = ComicGravity(t);
        double air = 2 * C.OVER_UP / grav, v = go * damp / (1 - JsMath.Exp(-damp * air)); // 떠 있는 동안 (공중 감속) 딱 그만큼 가는 속도
        bool hit = ApplyKnockback(t, dx, dy, v, C.OVER_UP, air * 1000 + C.COMIC_STOP_MS["single"], C.OVER_DMG, new Src(p.id, "hook"), false, new KbOpts(true, false, true)); // 고정 넉백
        Emit(o => o.P("type", "hit").P("kind", "hook").P("by", p.id).P("target", t.id).P("ok", hit));
        if (hit)
        {
            t.hitFixed = false; // 멈칫은 연타 중간 타가 아니라 한 방
            ComicStopBoth(p, t);
            t.bowled.Add(p.id); // 내 머리 위로 넘어가는 사람에게 내가 안 부딪히게
            Emit(o => o.P("type", "hookOver").P("who", p.id).P("target", t.id));
            if (!p.loaded)
            {
                p.loaded = true;
                Emit(o => o.P("type", "reload").P("who", p.id));
            }
        }
        Log($"  [스킬] {p.name} 머리 위로 → {t.name}{(hit ? $" ({JsNumber.ToFixed(go, 1)}칸, {t.name} {JsNumber.ToJs(t.damage)}%) 장전" : " 무적이라 무시")}");
    }

    // ---------- 공중 F '매달리기' ----------
    bool Rails(int x, int y, int z) => z < C.RAIL_H && RailAt(x, y) != RAIL_NONE && GridAt(x, y, z) == Pieces.CELL.TERRAIN;

    RoofProp? PropAt(int x, int y, int z) => props.Find(q => z < q.h && x >= q.x && x < q.x + q.w && y >= q.y && y < q.y + q.d);

    // 판 밖에서 판 바닥보다 아래로 내려간 사람에게 가장 가까운 판 모서리 (HOOK_RANGE 안). 없으면 null
    public XY? HookEdge(Player p)
    {
        if (p.z > C.ZIP_EDGE_HI || p.z < C.ZIP_EDGE_LO) return null;
        double x = Math.Clamp(p.x, edge, W - edge), y = Math.Clamp(p.y, edge, D - edge);
        return JsMath.Hypot(x - p.x, y - p.y) <= C.HOOK_RANGE ? new XY(x, y) : null;
    }

    // 공중 F: 붙은 곳으로 날아감. 사람이면 발차기, 난간·소품·블록·판 옆면이면 매달렸다가 위로
    void HookZip(Player p)
    {
        var (t, block) = HookTouch(p);
        if (t != null)
        {
            ZipStart(p, "who", t, new XYZ(t.x, t.y, t.z + C.PLAYER_HEIGHT / 2), new XYZ(t.x, t.y, t.z), C.ZIP_KICK_R);
            return;
        }
        int bx, by, bz;
        XY at; // 줄이 붙은 자리
        string k;
        if (block != null)
        {
            (bx, by, bz) = (block.x, block.y, block.z);
            at = new XY(p.x + JsMath.Cos(p.yaw) * block.d, p.y + JsMath.Sin(p.yaw) * block.d);
            k = Rails(bx, by, bz) ? "rail" : PropAt(bx, by, bz) != null ? "prop" : "block";
        }
        else if (HookEdge(p) is { } e)
        {
            // 모서리 안쪽 칸 (난간이 서 있으면 그 꼭대기까지)
            (bx, by, bz) = (Math.Clamp((int)Math.Floor(e.x), edge, W - edge - 1), Math.Clamp((int)Math.Floor(e.y), edge, D - edge - 1), -1);
            at = e;
            k = "edge";
        }
        else
        {
            Log($"  [스킬] {p.name} 뚫어뻥 빗나감");
            return;
        }
        int top = bz + 1;
        while (top <= bz + C.ZIP_TOP && SolidAt(bx, by, top)) top++;
        // 몸 가운데는 붙은 자리에서 몸 반쪽만큼 앞 (모서리는 두 축 다 판 밖일 수 있음)
        double gap = C.PLAYER_HALF + C.ZIP_GAP, dx = at.x - p.x, dy = at.y - p.y, d = JsMath.Hypot(dx, dy), go = Math.Max(0, d - gap);
        var to = k == "edge" ? new XYZ(at.x + Sign(p.x - at.x) * gap, at.y + Sign(p.y - at.y) * gap, 0) : new XYZ(d > 0 ? p.x + dx / d * go : p.x, d > 0 ? p.y + dy / d * go : p.y, 0);
        to.z = Math.Max(p.z, top - C.ZIP_HANG);
        ZipStart(p, k, null, new XYZ(at.x, at.y, block != null ? bz + 0.5 : 0), to, 0);
    }

    // 잠깐 매달려 있다가 to 까지 곧게 (HOOK_ZIP_SPEED). 틱 수에 딱 맞춰 끝나게 속도를 맞춤 → 클라 예측도 같은 자리. shy = 이만큼 앞까지만
    void ZipStart(Player p, string k, Player? t, XYZ at, XYZ to, double shy)
    {
        double dt = 1 / C.TICK_RATE, dx = to.x - p.x, dy = to.y - p.y, dz = to.z - p.z, len = JsMath.Hypot(dx, dy, dz);
        double part = len > 0 ? Math.Max(0, len - shy) / len : 0;
        int n = Math.Max(1, (int)Math.Ceiling(len * part / C.HOOK_ZIP_SPEED / dt - EPS));
        double T = n * dt;
        p.zip = new Zip { k = k, target = t?.id ?? 0 };
        p.zipDir = new XY(dx * part / T / C.HOOK_ZIP_SPEED, dy * part / T / C.HOOK_ZIP_SPEED);
        p.vz = dz * part / T + ComicGravity(p).grav * (T + dt) / 2; // 나는 동안의 중력을 미리 갚음
        p.kbx = p.kby = 0;
        p.kbHit = p.grounded = false;
        p.freezeUntil = time + C.ZIP_FREEZE_MS - 1; // 틱 끝과 겹치지 않게 (몇 틱인지가 서버·클라 같게)
        p.zipUntil = time + C.ZIP_FREEZE_MS + (T - dt / 2) * 1000;
        p.zip.end = p.zipUntil + (t != null ? C.ZIP_CHASE_MS : 0);
        Emit(o => o.P("type", "hookZip").P("who", p.id).P("k", k).Key("to").Arr().Num(at.x).Num(at.y).Num(at.z).EndArr().P("ms", C.ZIP_FREEZE_MS + T * 1000));
        Log($"  [스킬] {p.name} 매달리기 → {(t != null ? t.name : k switch { "rail" => "난간", "prop" => "소품", "edge" => "판 옆면", _ => "블록" })} ({JsNumber.ToFixed(len, 1)}칸)");
    }

    static void ZipStop(Player p)
    {
        if (p.zip == null) return;
        p.zip = null;
        p.zipUntil = 0;
    }

    void ZipTick(Player p)
    {
        var z = p.zip!;
        if (p.zipUntil == 0) ZipStop(p); // 맞거나 카드가 옮겨 놓음
        if (p.zip == null || time < p.freezeUntil) return;
        if (z.target == 0)
        {
            if (time < p.zipUntil) return;
            ZipStop(p);
            p.vz = C.ZIP_UP;
            p.grounded = false;
            return;
        }
        if (GetPlayer(z.target) is not { } t || !OnField(t) || t.heldBy != 0)
        {
            ZipStop(p);
            return;
        }
        double dx = t.x - p.x, dy = t.y - p.y, dz = t.z - p.z, flat = JsMath.Hypot(dx, dy), len = JsMath.Hypot(dx, dy, dz);
        if (flat <= C.ZIP_KICK_R && Math.Abs(dz) <= C.PLAYER_HEIGHT)
        {
            var dir = flat > 0.05 ? new XY(dx, dy) : p.zipDir!;
            ZipStop(p);
            bool hit = ApplyKnockback(t, dir.x, dir.y, C.ZIP_KICK_KB, C.ZIP_KICK_UP, C.ZIP_KICK_STUN_MS, C.ZIP_KICK_DMG, new Src(p.id, "zip"));
            if (hit) ComicStopBoth(p, t);
            p.vz = C.HOOK_ZIP_UP; // 차고 튀어 오름
            p.grounded = false;
            Emit(o => o.P("type", "hit").P("kind", "zip").P("by", p.id).P("target", t.id).P("ok", hit));
            Log($"  [스킬] {p.name} 매달려 차기 → {t.name}{(hit ? $" ({t.name} {JsNumber.ToJs(t.damage)}%)" : " 무적이라 무시")}");
            return;
        }
        if (time >= z.end)
        {
            ZipStop(p);
            return;
        }
        // 줄이 붙은 사람을 계속 따라감
        p.zipDir = new XY(dx / len, dy / len);
        p.vz = dz / len * C.HOOK_ZIP_SPEED + ComicGravity(p).grav / C.TICK_RATE;
        double left = Math.Max(1, Math.Ceiling((flat - C.ZIP_KICK_R) / C.HOOK_ZIP_SPEED * C.TICK_RATE)); // 닿을 때까지 남은 틱
        p.zipUntil = time + (left + 0.5) * 1000 / C.TICK_RATE;
    }

    // ---------- R '빙글빙글' ----------
    // 잡을 사람: 앞쪽 가장 가까운 상대
    public Player? SwingTarget(Player p)
    {
        double fx = JsMath.Cos(p.yaw), fy = JsMath.Sin(p.yaw), bd = C.SWING_RANGE;
        Player? best = null;
        foreach (var t in Players())
        {
            if (!Foe(p, t) || t.heldBy != 0 || Invulnerable(t)) continue;
            var s = SeenPos(p, t);
            double dx = s.x - p.x, dy = s.y - p.y, d = JsMath.Hypot(dx, dy);
            if (d > bd || Math.Abs(s.z - p.z) > C.SWING_GRAB_H || (d > 0.3 && (dx * fx + dy * fy) / d < C.SWING_COS)) continue;
            bd = d;
            best = t;
        }
        return best;
    }

    // 뽑을 물건: 앞쪽 가장 가까운 난간·소품·쌓인 블록·건축가 벽의 칸 (몸 높이 두 층). 맵 지형과 집 앞면은 못 뽑음
    public (string k, int x, int y, int z)? SwingThing(Player p, double yaw)
    {
        double fx = JsMath.Cos(yaw), fy = JsMath.Sin(yaw), bd = C.SWING_RANGE;
        int z0 = Math.Max(0, (int)Math.Floor(p.z + 0.05)), R = (int)Math.Ceiling(C.SWING_RANGE);
        (string, int, int, int)? best = null;
        for (int x = (int)Math.Floor(p.x) - R; x <= (int)Math.Floor(p.x) + R; x++)
            for (int y = (int)Math.Floor(p.y) - R; y <= (int)Math.Floor(p.y) + R; y++)
            {
                double dx = x + 0.5 - p.x, dy = y + 0.5 - p.y, d = JsMath.Hypot(dx, dy);
                if (d >= bd || (dx * fx + dy * fy) / Math.Max(d, EPS) < C.SWING_COS) continue;
                for (int z = z0; z <= z0 + 1; z++)
                {
                    int v = GridAt(x, y, z);
                    if (v == 0) continue;
                    string? k = bblocks.TryGetValue(CellKey(x, y, z), out var b) ? (b.kind == "fac" ? null : "wall") : Rails(x, y, z) ? "rail" : v != Pieces.CELL.TERRAIN ? "block" : PropAt(x, y, z) != null ? "prop" : null;
                    if (k == null) continue;
                    bd = d;
                    best = (k, x, y, z);
                    break;
                }
            }
        return best;
    }

    // 격자에서 뽑아 냄: 난간 3칸 · 소품 하나 · 블록 한 층 · 벽 하나. 돌려줌: 폭·높이
    (int w, int h) PullThing(Player p, string k, int x, int y, int z)
    {
        int w = 1, h = 1;
        if (k == "rail")
        {
            bool alongX = y == 0 || y == D - 1;
            BreakRail(x, y, p.id);
            foreach (int d in new[] { 1, -1 })
                for (int i = 1; w < C.SWING_RAILS && i <= C.SWING_RAILS / 2; i++) if (BreakRail(x + (alongX ? d * i : 0), y + (alongX ? 0 : d * i), p.id)) w++;
            h = C.RAIL_H;
        }
        else if (k == "prop")
        {
            var q = PropAt(x, y, z)!;
            (w, h) = (Math.Max(q.w, q.d), q.h);
            props.Remove(q);
            foreach (var (cx, cy) in PropCells(q))
            {
                if (bblocks.Values.Any(b => b.x == cx && b.y == cy)) for (int i = 0; i < q.h; i++) grid[Idx(cx, cy, i)] = 0; // 위에 건축가 블록이 있으면 그 자리에 둠
                else DropColumn(cx, cy, q.h);
            }
        }
        else
        {
            var cells = k == "wall" ? bblocks.Values.Where(b => b.group == bblocks[CellKey(x, y, z)].group).Select(b => new[] { b.x, b.y, b.z }).ToList()
                : HookGroup(new HookHit(x, y, z, 0)).cells.Where(c => c.z == z).Select(c => new[] { c.x, c.y, c.z }).ToList();
            w = Math.Max(cells.Select(c => c[0]).Distinct().Count(), cells.Select(c => c[1]).Distinct().Count());
            h = cells.Select(c => c[2]).Distinct().Count();
            foreach (var c in cells)
            {
                grid[Idx(c[0], c[1], c[2])] = 0;
                gridPiece[Idx(c[0], c[1], c[2])] = 0;
                bblocks.Remove(CellKey(c[0], c[1], c[2]));
            }
        }
        GridChanged();
        return (w, h);
    }

    // R: 앞의 상대를 잡아 돌림. 사람이 없으면 물건. 아무것도 없으면 false (게이지 그대로)
    bool SwingStart(Player p)
    {
        var t = SwingTarget(p);
        var s = new Swing { start = time, end = time + C.SWING_MS, a0 = p.yaw, dashAt = p.dashReadyAt };
        string what;
        if (t != null)
        {
            if (!ApplyKnockback(t, t.x - p.x, t.y - p.y, 0, 0, C.SWING_MS + C.SWING_HOLD_MS, 0, new Src(p.id, "swing"), false, new KbOpts(true, false, true))) return false;
            if (JsMath.Hypot(t.x - p.x, t.y - p.y) > 0.05) s.a0 = JsMath.Atan2(t.y - p.y, t.x - p.x);
            s.target = t.id;
            t.heldBy = p.id;
            what = t.name;
        }
        else if (SwingThing(p, p.yaw) is { } g)
        {
            s.k = g.k;
            (s.w, s.h) = PullThing(p, g.k, g.x, g.y, g.z);
            what = g.k switch { "rail" => "난간", "prop" => "소품", "wall" => "벽", _ => "블록" };
        }
        else return false;
        s.a = s.a0;
        p.swing = s;
        p.atkQueued = false;
        p.dashReadyAt = Math.Max(p.dashReadyAt, s.end); // 도는 동안 대시 없음 (pr.dc 로 클라도 앎)
        Emit(o => o.P("type", "hookSwing").P("who", p.id).P("target", t?.id).P("k", s.k).P("ms", C.SWING_MS));
        Log($"  [필살] {p.name} 빙글빙글 ({what})");
        return true;
    }

    void SwingTick(Player p)
    {
        var s = p.swing!;
        var t = s.target != 0 ? GetPlayer(s.target) : null;
        if (time < p.stunUntil || p.z < C.SWING_DROP_Z || (s.target != 0 && (t == null || !OnField(t) || t.heldBy != p.id)))
        {
            SwingDrop(p);
            return;
        }
        s.a = s.a0 + C.SWING_TURNS * 2 * Math.PI * Math.Min(1, (time - s.start) / C.SWING_MS);
        double x = p.x + JsMath.Cos(s.a) * C.SWING_R, y = p.y + JsMath.Sin(s.a) * C.SWING_R;
        if (t != null)
        {
            (t.x, t.y, t.z) = (x, y, p.z + C.SWING_LIFT);
            t.vz = t.kbx = t.kby = 0;
            t.kbHit = t.grounded = false;
            t.stunUntil = Math.Max(t.stunUntil, time + C.SWING_HOLD_MS);
        }
        foreach (var o in Players().ToList())
        {
            if (o == t || !Foe(p, o) || o.heldBy != 0 || s.hit.Contains(o.id) || JsMath.Hypot(o.x - x, o.y - y) > C.SWING_BUMP_R || Math.Abs(o.z - p.z) > C.SWING_BUMP_H) continue;
            s.hit.Add(o.id);
            bool hit = ApplyKnockback(o, o.x - p.x, o.y - p.y, C.SWING_BUMP_KB, C.SWING_BUMP_UP, C.SWING_BUMP_STUN_MS, C.SWING_BUMP_DMG, new Src(p.id, "swingBump"), true);
            Emit(e => e.P("type", "hit").P("kind", "swingBump").P("by", p.id).P("target", o.id).P("ok", hit));
            if (hit) Log($"  [필살] {p.name} 빙글볼링 → {o.name} ({o.name} {JsNumber.ToJs(o.damage)}%)");
        }
        if (time >= s.end - EPS) SwingThrow(p, s, t);
    }

    // 다 돌림: 보는 쪽으로 던짐. 물건은 날아가는 물건이 됨 (네 방향)
    void SwingThrow(Player p, Swing s, Player? t)
    {
        p.swing = null;
        double fx = JsMath.Cos(p.yaw), fy = JsMath.Sin(p.yaw);
        Emit(o => o.P("type", "hookSwingEnd").P("who", p.id).P("target", t?.id).P("ok", true));
        if (t == null)
        {
            var (dx, dy) = FourWay(fx, fy);
            int cx = (int)Math.Floor(p.x), cy = (int)Math.Floor(p.y);
            double mid = s.w % 2 == 0 ? 0 : 0.5; // 짝수 폭은 칸 사이에 가운데
            SlabStart(s.k, cx + (dy != 0 ? mid : 0.5), cy + (dx != 0 ? mid : 0.5), Math.Max(0, (int)Math.Floor(p.z + 0.05)), dx, dy, s.w, s.h, p.id);
            Log($"  [필살] {p.name} 빙글빙글 던짐 (물건)");
            return;
        }
        t.heldBy = 0;
        // 앞이 막혔으면 갈고리 자리에서 (난간이면 그대로 뚫고 나감)
        (t.x, t.y) = (p.x + fx * C.SWING_FRONT, p.y + fy * C.SWING_FRONT);
        if (OverlappingSolid(Aabb(t)).Count > 0) (t.x, t.y) = (p.x, p.y);
        EjectFromBlocks(t);
        bool hit = ApplyKnockback(t, fx, fy, C.SWING_KB, C.SWING_UP, C.SWING_STUN_MS, C.SWING_DMG, new Src(p.id, "swing"), true, new KbOpts(false, false, true));
        if (hit)
        {
            ComicStopBoth(p, t);
            t.bowled.Add(p.id);
        }
        Emit(o => o.P("type", "hit").P("kind", "swing").P("by", p.id).P("target", t.id).P("ok", hit));
        Log($"  [필살] {p.name} 빙글빙글 던짐 → {t.name} ({t.name} {JsNumber.ToJs(t.damage)}%)");
    }

    // 놓침: 맞음·떨어짐·죽음·나감·판 끝. 붙들렸던 사람은 그 자리에서 바로 움직일 수 있음, 물건은 부서짐
    void SwingDrop(Player p)
    {
        var s = p.swing!;
        p.swing = null;
        p.dashReadyAt = Math.Min(p.dashReadyAt, Math.Max(time, s.dashAt));
        if (GetPlayer(s.target) is { } t && t.heldBy == p.id)
        {
            t.heldBy = 0;
            t.vz = t.kbx = t.kby = 0;
            t.stunUntil = t.freezeUntil = time;
            if (t.alive) EjectFromBlocks(t);
        }
        Emit(o => o.P("type", "hookSwingEnd").P("who", p.id).P("target", s.target != 0 ? s.target : null).P("ok", false));
        Log($"  [필살] {p.name} 빙글빙글 놓침");
    }
}

// 매달리러 날아가는 중: k = who | rail | block | prop | edge, target = 붙은 사람 (0 = 물건), end = 그만 쫓는 때
public sealed class Zip
{
    public string k = "";
    public int target;
    public double end;
}

// 빙글빙글: target = 붙든 사람 (0 = 물건 k, 폭 w·높이 h), a = 지금 각도 (판 좌표)
public sealed class Swing
{
    public int target, w, h;
    public string k = "";
    public double a0, a, start, end, dashAt;
    public readonly HashSet<int> hit = new(); // 이미 부딪힌 사람
}
