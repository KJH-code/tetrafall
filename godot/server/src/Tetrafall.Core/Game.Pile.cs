using static Tetrafall.Core.GameUtil;

namespace Tetrafall.Core;

// 쌓인 블록 상한 (만화 판): 착지한 블록이 덮은 칸이 남은 바닥의 PILE_MAX 를 넘으면 위에 아무것도 안 얹힌 가장 오래된 조각부터 금이 가고 (pieceCrack),
// PILE_CRACK_MS 뒤 부서져 사라짐 (pieceBreak). 건축가 블록·지형·소품은 안 셈. 부서지는 조각 위에는 아무것도 없으니 공중에 남는 것도 없고, 사람은 그냥 떨어짐
public sealed partial class Game
{
    sealed class Crack
    {
        public int id; // gridPiece 번호
        public double at; // 부서질 때
        public List<int[]> cells = new();
    }

    readonly List<Crack> cracks = new();
    double pileVersion = -1; // 마지막으로 센 gridVersion
    double pileNextAt; // 다음 조각에 금이 갈 수 있는 때
    bool pileOver; // 금 간 것을 빼고도 상한을 넘음

    // 남은 금을 다 지움 (판 시작·연습에서 맵 바꾸기)
    void PileReset()
    {
        foreach (var c in cracks) BreakEvent(c.id, new());
        cracks.Clear();
        pileVersion = -1;
        pileNextAt = 0;
        pileOver = false;
    }

    // 격자에 남은 조각마다 그 칸 (번호 순 = 오래된 순)
    SortedDictionary<int, List<int[]>> PilePieces()
    {
        var out_ = new SortedDictionary<int, List<int[]>>();
        for (int z = 0; z < H; z++)
            for (int y = edge; y < D - edge; y++)
                for (int x = edge; x < W - edge; x++)
                {
                    int i = Idx(x, y, z);
                    if (grid[i] < Pieces.CELL.THROWN || gridPiece[i] == 0) continue;
                    if (!out_.TryGetValue(gridPiece[i], out var cells)) cells = out_[gridPiece[i]] = new();
                    cells.Add(new[] { x, y, z });
                }
        return out_;
    }

    // 조각 위에 다른 것 (블록·건축가 벽·솟은 땅) 이 얹혔는지
    bool Topped(int id, List<int[]> cells) => cells.Any(c => c[2] + 1 < H && grid[Idx(c[0], c[1], c[2] + 1)] is var v && v != 0 && (v < Pieces.CELL.THROWN || gridPiece[Idx(c[0], c[1], c[2] + 1)] != id));

    void UpdatePile()
    {
        if (pileVersion == gridVersion && !(pileOver && time >= pileNextAt) && !cracks.Any(c => time >= c.at)) return;
        var all = PilePieces();
        bool broke = false;
        foreach (var c in cracks.ToList())
        {
            var left = all.GetValueOrDefault(c.id) ?? new();
            // 다 뽑혔거나 (무너졌거나), 층이 내려앉아 자리가 바뀌었거나, 그새 위에 뭐가 얹혔으면 금만 지움 (넘치면 다시 고름)
            bool gone = left.Count == 0 || left.Any(q => !c.cells.Any(o => o[0] == q[0] && o[1] == q[1] && o[2] == q[2])) || Topped(c.id, left);
            if (!gone && time < c.at) continue;
            cracks.Remove(c);
            BreakEvent(c.id, gone ? new() : left);
            if (gone) continue;
            foreach (var q in left) grid[Idx(q[0], q[1], q[2])] = 0;
            foreach (var q in left) gridPiece[Idx(q[0], q[1], q[2])] = 0;
            all.Remove(c.id);
            broke = true;
        }
        if (broke) GridChanged();
        pileVersion = gridVersion;
        int m = PlayMargin(), floor = Math.Max(0, W - 2 * m) * Math.Max(0, D - 2 * m);
        bool Dry(int[] q) => Rule.id != "site" || q[2] + 1 > siteZ; // 시멘트에 잠긴 칸은 안 보이니 안 셈
        var covered = new HashSet<(int, int)>();
        foreach (var (id, cells) in all) if (!cracks.Any(c => c.id == id)) foreach (var q in cells) if (Dry(q)) covered.Add((q[0], q[1]));
        pileOver = covered.Count > floor * C.PILE_MAX;
        if (!pileOver || time < pileNextAt) return;
        foreach (var (id, cells) in all)
        {
            if (cracks.Any(c => c.id == id) || !cells.Any(Dry) || Topped(id, cells)) continue;
            cracks.Add(new Crack { id = id, at = time + C.PILE_CRACK_MS, cells = cells });
            pileNextAt = time + C.PILE_GAP_MS;
            Emit(o =>
            {
                o.P("type", "pieceCrack").P("id", id);
                WriteCells(o, "cells", cells);
                o.P("ms", C.PILE_CRACK_MS);
            });
            return;
        }
    }

    // cells = 실제로 사라진 칸 (비면 금만 지움)
    void BreakEvent(int id, List<int[]> cells) => Emit(o =>
    {
        o.P("type", "pieceBreak").P("id", id);
        WriteCells(o, "cells", cells);
    });
}
