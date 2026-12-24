using Tetrafall.Core.Js;
using static Tetrafall.Core.GameUtil;

namespace Tetrafall.Core;

// 옥상에서만 쓰는 플레이어 상태
public sealed partial class Player
{
    public bool railHit; // 이번에 날아가면서 난간에 이미 튕겼는지 (한 번 날 때 한 번만 금이 감)
    public readonly HashSet<int> bowled = new(); // 이번에 날아가면서 이미 쓰러뜨린 사람 id
    public double hitAt = double.NegativeInfinity; // 마지막으로 남에게 맞은 시각
}

// 소품: 격자에 TERRAIN 으로 놓고 스냅샷 roof.props 로도 알림. k = ac | stair | tank | step (옥상) · bench | vend (지하철) · drum (공사장)
public sealed class RoofProp
{
    public string k = "";
    public int x, y, w, d, h;
    public int z; // 바닥 높이 (맵 지형 위 — 지하철 승강장 1, 그 밖 0)
}

// 옥상 (만화 판): 난간·구멍·소품·볼링·붕괴. 지형은 평지로 시작하고 판이 열릴 때 격자에 놓음. 볼링·붕괴는 다른 맵도 같이 씀 (맵마다 켜고 끄기는 Rule)
public sealed partial class Game
{
    public const byte RAIL_NONE = 0, RAIL_OK = 1, RAIL_CRACKED = 2;
    public byte[] rails = Array.Empty<byte>(); // 둘레 한 바퀴 (RailIndex 순서)
    public List<RoofProp> props = new();
    int crumbleWarned = -1; // 마지막으로 알린 줄
    double sinkVersion = -1; // 기둥 높이를 마지막으로 본 gridVersion
    double lateSinkAt; // 다 무너진 뒤 한 층 더 내려앉을 수 있는 때
    double propsVersion = -1; // 소품을 마지막으로 맞춘 gridVersion

    // ---------- 만들기 ----------
    // 둘레 칸 번호: (0,0) → (W−1,0) → (W−1,D−1) → (0,D−1) → (0,1). 둘레가 아니면 −1
    public int RailIndex(int x, int y)
    {
        if (x < 0 || y < 0 || x >= W || y >= D) return -1;
        if (y == 0) return x;
        if (x == W - 1) return W - 1 + y;
        if (y == D - 1) return W - 1 + D - 1 + (W - 1 - x);
        return x == 0 ? 2 * (W - 1) + D - 1 + (D - 1 - y) : -1;
    }

    public byte RailAt(int x, int y)
    {
        int i = RailIndex(x, y);
        return i >= 0 && i < rails.Length ? rails[i] : RAIL_NONE;
    }

    // 네 변 가운데 구멍 칸인가
    bool IsGap(int x, int y)
    {
        static bool Mid(int v, int n)
        {
            int gap = n % 2 == 0 ? C.ROOF_GAP_EVEN : C.ROOF_GAP_ODD, from = (n - gap) / 2;
            return v >= from && v < from + gap;
        }
        return ((y == 0 || y == D - 1) && Mid(x, W)) || ((x == 0 || x == W - 1) && Mid(y, D));
    }

    IEnumerable<(int x, int y)> RimCells()
    {
        for (int x = 0; x < W; x++) for (int y = 0; y < D; y++) if (RailIndex(x, y) >= 0) yield return (x, y);
    }

    void RoofBuild()
    {
        PileReset();
        crumbleWarned = -1;
        sinkVersion = -1;
        lateSinkAt = 0;
        rails = Rule.rails ? new byte[2 * (W - 1) + 2 * (D - 1)] : Array.Empty<byte>();
        if (Rule.rails) foreach (var (x, y) in RimCells()) if (!IsGap(x, y)) SetRail(x, y);
        props = Rule.id == C.COMIC_MAP ? PropsFor(W, D) : new List<RoofProp>(); // 다른 맵의 소품은 MapBuild 가
        foreach (var q in props) for (int z = 0; z < q.h; z++) foreach (var (x, y) in PropCells(q)) grid[Idx(x, y, z)] = Pieces.CELL.TERRAIN;
        propsVersion = -1;
    }

    void SetRail(int x, int y)
    {
        rails[RailIndex(x, y)] = RAIL_OK;
        for (int z = 0; z < C.RAIL_H; z++) grid[Idx(x, y, z)] = Pieces.CELL.TERRAIN;
    }

    static IEnumerable<(int x, int y)> PropCells(RoofProp q)
    {
        for (int x = q.x; x < q.x + q.w; x++) for (int y = q.y; y < q.y + q.d; y++) yield return (x, y);
    }

    // 판 크기의 소품 (ROOF_PLANS). 표에 없는 크기면 없음
    static List<RoofProp> PropsFor(int W, int D)
    {
        var out_ = new List<RoofProp>();
        if (W != D || !C.ROOF_PLANS.TryGetValue(W.ToString(), out var plan)) return out_;
        void Add(string k, int x, int y, int w, int d, int h) => out_.Add(new RoofProp { k = k, x = x, y = y, w = w, d = d, h = h });
        void Turned(string k, int x, int y, int w, int d, int h) => Add(k, W - x - w, D - y - d, w, d, h); // 반 바퀴
        var a = plan.ac;
        Add("ac", a[0], a[1], a[2], a[3], C.ROOF_AC_H);
        Turned("ac", a[0], a[1], a[2], a[3], C.ROOF_AC_H);
        if (plan.stair is { } s)
        {
            Add("stair", s[0], s[1], C.ROOF_BOX_W, C.ROOF_BOX_W, C.ROOF_BOX_H);
            Add("step", s[0] - 1, s[1], 1, 1, C.ROOF_STEP_H);
            if (plan.tank)
            {
                Turned("tank", s[0], s[1], C.ROOF_BOX_W, C.ROOF_BOX_W, C.ROOF_BOX_H);
                Turned("step", s[0] - 1, s[1], 1, 1, C.ROOF_STEP_H);
            }
        }
        return out_;
    }

    // 연습: 부서진 난간을 다시 세움 (사람이 걸친 칸은 둠)
    void RailsRestore()
    {
        if (edge > 0 || rails.Length != 2 * (W - 1) + 2 * (D - 1)) return;
        bool any = false;
        foreach (var (x, y) in RimCells())
        {
            if (IsGap(x, y) || RailAt(x, y) == RAIL_OK) continue;
            if (Players().Any(p => OnField(p) && Enumerable.Range(0, C.RAIL_H).Any(z => OverlapsCell(p, x, y, z)))) continue;
            SetRail(x, y);
            any = true;
        }
        if (any) GridChanged();
    }

    // ---------- 난간에 부딪힘 ----------
    // 맞아서 경직 중에 날아갈 때만. RAIL_CRACK_SPEED 이상이면 튕기고 금, 금 간 칸이거나 RAIL_BREAK_SPEED 이상이면 부서지고 뚫고 나감.
    // 두 칸에 걸쳐 부딪히면 한 덩어리로 봄 (한쪽만 부서져 모서리에 걸리지 않게)
    void RailHit(Player p, int axis, List<int[]> hits, double speed, ref bool pass)
    {
        if (p.railHit || speed < C.RAIL_CRACK_SPEED || !p.kbHit || time >= p.stunUntil) return;
        var cells = new List<(int x, int y)>();
        foreach (var h in hits)
            if (h[2] >= 0 && h[2] < C.RAIL_H && RailAt(h[0], h[1]) != RAIL_NONE && GridAt(h[0], h[1], h[2]) == Pieces.CELL.TERRAIN && !cells.Contains((h[0], h[1]))) cells.Add((h[0], h[1]));
        if (cells.Count == 0) return;
        if (speed < C.RAIL_BREAK_SPEED && cells.All(c => RailAt(c.x, c.y) == RAIL_OK))
        {
            p.railHit = true;
            foreach (var (x, y) in cells)
            {
                rails[RailIndex(x, y)] = RAIL_CRACKED;
                Emit(o => o.P("type", "railCrack").P("x", x).P("y", y));
            }
            return;
        }
        double len = JsMath.Hypot(p.kbx, p.kby);
        double dx = p.kbx / len, dy = p.kby / len;
        foreach (var (x, y) in cells) BreakRail(x, y, p.id, dx, dy);
        GridChanged();
        if (axis == 0) p.kbx *= C.RAIL_KEEP;
        else p.kby *= C.RAIL_KEEP;
        Log($"  [난간] {p.name} ({cells[0].x},{cells[0].y}) 뚫고 나감 (속도 {JsNumber.ToFixed(speed, 1)})");
        pass = true;
    }

    // 난간 한 칸을 부숨: 그 판 내내 구멍. 부쉈으면 true, 난간이 없는 칸이면 false. who = 뚫고 나간 (부순) 사람.
    // (dx, dy) = 조각이 튀는 쪽 (단위 벡터), 안 주면 판 바깥쪽. 여러 칸을 부순 뒤 GridChanged() 는 부르는 쪽이 한 번
    public bool BreakRail(int x, int y, int who, double? dx = null, double? dy = null)
    {
        if (RailAt(x, y) == RAIL_NONE) return false;
        rails[RailIndex(x, y)] = RAIL_NONE;
        for (int z = 0; z < H; z++) // 위에 얹힌 블록도 같이 떨어짐
        {
            grid[Idx(x, y, z)] = 0;
            bblocks.Remove(CellKey(x, y, z));
        }
        double ox = x == 0 ? -1 : x == W - 1 ? 1 : 0, oy = y == 0 ? -1 : y == D - 1 ? 1 : 0, len = JsMath.Hypot(ox, oy);
        Emit(o => o.P("type", "railBreak").P("x", x).P("y", y).P("who", who).P("dx", dx ?? ox / len).P("dy", dy ?? oy / len));
        return true;
    }

    // ---------- 붕괴 ----------
    // 남길 수 있는 만큼 다 무너뜨리면 멈추는 줄 수
    public int CrumbleMax() => RowsTo(C.CRUMBLE_LATE_MIN);

    // min 칸보다 좁아지지 않게 무너뜨릴 수 있는 줄 수
    int RowsTo(int min) => Math.Max(0, (Math.Min(W, D) - min) / 2);

    // ring 번째 줄이 무너지는 판 시각: CRUMBLE_MIN_BY_COUNT 까지는 CRUMBLE_EVERY_MS 마다, 그 뒤는 CRUMBLE_LATE_EVERY_MS 마다
    public double CrumbleAt(int ring)
    {
        int late = Math.Max(0, ring + 1 - RowsTo(ByCount(C.CRUMBLE_MIN_BY_COUNT, roundPlayerCount)));
        return ByCount(C.CRUMBLE_START_BY_COUNT, roundPlayerCount) + (ring - late) * C.CRUMBLE_EVERY_MS + late * C.CRUMBLE_LATE_EVERY_MS;
    }

    // 다음 줄이 무너지기까지 ms (안 무너지는 맵·다 무너짐·매치 판이 아니면 null)
    double? CrumbleLeft() => !Rule.crumble || mode == "practice" || phase != "playing" || edge >= CrumbleMax() ? null : roundStartTime + CrumbleAt(edge) - time;

    // 곧 무너질 줄까지의 ms (CRUMBLE_WARN_MS 안일 때만)
    public double? CrumbleWarn() => CrumbleLeft() is { } left && left <= C.CRUMBLE_WARN_MS ? Math.Max(0, left) : null;

    // 다 무너진 뒤의 넉백 배율: 다음 줄이 무너질 차례였던 때부터 (안 무너지는 맵은 SITE_LATE_MS 부터) 천천히 커짐
    public double LateKb() => mode == "practice" ? 1 : 1 + Math.Max(0, Elapsed() - (Rule.crumble ? CrumbleAt(CrumbleMax()) : C.SITE_LATE_MS)) / 1000 * C.LATE_KB_PER_SEC;

    void LateHit(Player t)
    {
        if (t.hitFixed || LateKb() is var k && k == 1) return;
        t.kbx *= k;
        t.kby *= k;
    }

    void UpdateCrumble()
    {
        if (CrumbleLeft() is not { } left) return;
        if (left <= C.CRUMBLE_WARN_MS && crumbleWarned < edge)
        {
            crumbleWarned = edge;
            Emit(o => o.P("type", "crumbleWarn").P("ring", edge).P("ms", Math.Max(0, left)));
        }
        if (left <= 0) Crumble();
    }

    // 바깥 줄 하나가 떨어짐: 난간·쌓인 블록·걸친 소품까지. 그 위 사람은 그냥 떨어짐
    void Crumble()
    {
        int ring = edge++;
        Array.Clear(rails);
        for (int x = 0; x < W; x++) for (int y = 0; y < D; y++) if (!InXY(x, y)) for (int z = 0; z < H; z++) grid[Idx(x, y, z)] = 0;
        foreach (var q in props.Where(q => PropCells(q).Any(c => !InXY(c.x, c.y))).ToList()) RemoveProp(q);
        foreach (var b in bblocks.Where(b => !InXY(b.Value.x, b.Value.y)).Select(b => b.Key).ToList()) bblocks.Remove(b);
        foreach (var pc in pieces.Where(pc => pc.cells.All(c => !InXY(pc.px + c[0], pc.py + c[1]))).ToList()) RemovePiece(pc); // 받칠 바닥이 없는 블록
        GridChanged();
        Emit(o => o.P("type", "crumble").P("ring", ring));
        Log($"  [붕괴] 바깥 {ring + 1}줄째 무너짐 @ {FmtTime(Elapsed())} (남은 {W - 2 * edge}×{D - 2 * edge})");
    }

    // 소품 하나를 치움 (무너진 줄에 걸침·갈고리가 뽑음). 소품 칸 (바닥 q.z 부터 q.h 칸) 만 비고 얹힌 블록은 내려앉음.
    // 그 기둥에 건축가 블록이 있으면 아무것도 안 내려앉고 그 자리에 뜸 (벽·집은 한 덩어리라 한 줄만 어긋나지 않게)
    void RemoveProp(RoofProp q)
    {
        props.Remove(q);
        foreach (var (x, y) in PropCells(q))
        {
            if (!InXY(x, y)) continue;
            if (bblocks.Values.Any(b => b.x == x && b.y == y)) for (int z = q.z; z < Math.Min(H, q.z + q.h); z++) grid[Idx(x, y, z)] = 0;
            else DropColumn(x, y, q.z, q.h);
        }
    }

    // 기둥에서 z0 층부터 n 칸을 빼고 위 칸을 그만큼 내림. 탱크 R 로 솟은 땅의 표도 같이 (안 그러면 가라앉을 때 못 찾아 블록이 남음)
    void DropColumn(int x, int y, int z0, int n)
    {
        for (int z = z0; z < H; z++)
        {
            grid[Idx(x, y, z)] = z + n < H ? grid[Idx(x, y, z + n)] : (byte)0;
            gridPiece[Idx(x, y, z)] = z + n < H ? gridPiece[Idx(x, y, z + n)] : 0;
        }
        foreach (var q in quakes) q.cells = q.cells.Where(c => c[0] != x || c[1] != y || c[2] < z0 || c[2] >= z0 + n).Select(c => c[0] == x && c[1] == y && c[2] >= z0 ? new[] { x, y, c[2] - n } : c).ToList();
    }

    // 무너지기 시작한 뒤 쌓인 기둥이 ROOF_SINK_H 에 닿으면 맨 아래 층을 지워 다 같이 한 칸 내려앉음 (킬 점수전 SinkIfTall 과 같은 뜻):
    // 좁아진 옥상에 블록이 천장까지 차면 깊은 구덩이에 서로 갇혀 판이 안 끝남. 다 무너지고도 오래 가는 판은 ROOF_SINK_LATE_H 까지 천천히 더 낮춤
    void SinkRoof()
    {
        bool late = LateKb() > 1 && time >= lateSinkAt;
        if (edge == 0 || (sinkVersion == gridVersion && !late)) return;
        int floor = Rule.keepFloorLayer ? 1 : 0; // 지하철: 승강장 바로 위층을 지움 (승강장은 남음)
        while (MaxColumnTop() >= C.ROOF_SINK_H + floor) DropLayers(new List<int> { floor });
        if (late && MaxColumnTop() >= C.ROOF_SINK_LATE_H + floor)
        {
            DropLayers(new List<int> { floor });
            lateSinkAt = time + C.ROOF_SINK_LATE_MS;
        }
        if (sinkVersion != gridVersion) foreach (var pc in pieces) UpdateLanding(pc);
        sinkVersion = gridVersion;
    }

    // 층이 지워져 소품이 내려앉거나 사라졌으면 표도 맞춤 (격자가 바뀐 틱에만)
    void SyncProps()
    {
        if (propsVersion == gridVersion) return;
        propsVersion = gridVersion;
        foreach (var q in props)
        {
            int h = q.h;
            foreach (var (x, y) in PropCells(q))
            {
                int n = 0;
                while (n < q.h && GridAt(x, y, q.z + n) == Pieces.CELL.TERRAIN) n++;
                h = Math.Min(h, n);
            }
            q.h = h;
        }
        props.RemoveAll(q => q.h == 0);
    }

    // ---------- 볼링 ----------
    void FlightReset(Player p)
    {
        p.railHit = false;
        p.bowled.Clear();
    }

    // 맞아서 빠르게 날아가는 사람에게 스치면 같이 날아감. 킬은 처음 때린 사람 것. 부딪힐 때마다 ×BOWL_K 라 몇 번 만에 끝남
    void UpdateBowl()
    {
        foreach (var f in Players())
        {
            if (!OnField(f) || !f.kbHit || time >= f.stunUntil || time < f.freezeUntil) continue;
            double speed = JsMath.Hypot(f.kbx, f.kby);
            if (speed < C.BOWL_MIN_SPEED || GetPlayer(f.lastHit?.by) is not { } by) continue;
            foreach (var v in Players())
            {
                if (v == f || !OnField(v) || f.bowled.Contains(v.id) || (v == by && time - f.hitAt < C.BOWL_SKIP_BY_MS)) continue;
                if (JsMath.Hypot(v.x - f.x, v.y - f.y) > C.BOWL_RADIUS || Math.Abs(v.z - f.z) >= C.PLAYER_HEIGHT) continue;
                double k = C.BOWL_K * (v.mods != null ? v.mods.kbTaken : 1); // 무거운 사람은 덜 밀림
                double stun = Math.Max(C.STUN_MS, 2 * C.BOWL_UP / C.GRAVITY * 1000 * C.LAUNCH_STUN_K);
                f.bowled.Add(v.id);
                if (!ApplyKnockback(v, f.kbx, f.kby, speed * k, C.BOWL_UP, stun, C.BOWL_DMG, new Src(by.id, "bowl"), false, new KbOpts(true, false, true))) continue; // 고정 넉백
                v.bowled.Add(f.id);
                Emit(o => o.P("type", "bowl").P("who", f.id).P("target", v.id).P("by", by.id));
                Log($"  [볼링] {f.name} → {v.name} ({v.name} {JsNumber.ToJs(v.damage)}%, 킬은 {by.name})");
            }
        }
    }

    // ---------- 스냅샷 ----------
    void WriteRoof(JsonOut o)
    {
        o.Key("roof").Obj().P("edge", edge).P("warn", CrumbleWarn());
        o.P("rails", string.Create(rails.Length, rails, (s, r) => { for (int i = 0; i < s.Length; i++) s[i] = (char)('0' + r[i]); }));
        o.Key("props").Arr();
        foreach (var q in props) o.Obj().P("k", q.k).P("x", q.x).P("y", q.y).P("w", q.w).P("d", q.d).P("h", q.h).EndObj();
        o.EndArr().EndObj();
    }
}
