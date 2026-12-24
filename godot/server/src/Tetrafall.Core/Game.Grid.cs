using Tetrafall.Core.Js;

namespace Tetrafall.Core;

// server/game-grid.js — 격자: 칸 읽기·판 크기·기둥 높이
public sealed partial class Game
{
    // edge: 무너진 바깥 줄 (만화 판만, 보통 0)
    public bool InXY(int cx, int cy) => cx >= edge && cx < W - edge && cy >= edge && cy < D - edge;

    // 자동 블록·층 지우기가 안 쓰는 바깥 줄 수: 만화 판은 난간 줄 하나 (구멍이 막히지 않게) 또는 무너진 줄까지
    public int PlayMargin() => comic ? Math.Max(1, edge) : 0;

    bool InPlay(int cx, int cy)
    {
        int m = PlayMargin();
        return cx >= m && cx < W - m && cy >= m && cy < D - m;
    }

    // 판 크기: 필드에 나가는 사람·봇 수 → FIELD_SIZES (블록 마스터는 마스터 빼고). 만화 판은 COMIC_FIELD_SIZES, 그 연습 방은 늘 같은 크기
    public double FieldSizeFor(double n) => !comic ? GameUtil.ByCount(C.FIELD_SIZES, n) : mode == "practice" ? C.COMIC_PRACTICE_SIZE : GameUtil.ByCount(C.COMIC_FIELD_SIZES, n);

    public void SetFieldSize(double size)
    {
        H = (int)(sky ? C.SKY_GRID_H : C.GRID_H);
        W = (int)size;
        D = (int)size;
        spawnPoints = C.spawnPointsFor(size, size);
        grid = new byte[W * D * H];
        gridPiece = new int[grid.Length];
    }

    // 넓이 배율 (10×10 = 1)
    public double AreaScale() => (double)((W - 2 * edge) * (D - 2 * edge)) / (C.GRID_W * C.GRID_D);

    public double ItemMax() => JsMath.Round(C.ITEM_MAX_ON_FIELD * AreaScale());

    public int Idx(int cx, int cy, int cz) => (cz * D + cy) * W + cx;

    public int GridAt(int cx, int cy, int cz)
    {
        if (!InXY(cx, cy) || cz < 0 || cz >= H) return 0;
        return grid[Idx(cx, cy, cz)];
    }

    // 플레이어 충돌용: 바닥, 쌓인 블록, 떨어지는 블록
    public bool SolidAt(int cx, int cy, int cz)
    {
        if (cz < 0) return InXY(cx, cy); // 필드 안은 바닥, 밖은 허공
        if (InXY(cx, cy) && cz < H && grid[Idx(cx, cy, cz)] != 0) return true;
        return pieceCells.ContainsKey(GameUtil.CellKey(cx, cy, cz));
    }

    // 그 기둥에서 가장 높은 블록 바로 위 z (블록 없으면 0)
    public int ColumnTop(int cx, int cy)
    {
        if (!InXY(cx, cy)) return 0; // 판 밖은 블록 없음 (격자 번호가 옆 칸으로 새지 않게)
        for (int z = H - 1; z >= 0; z--)
        {
            if (grid[Idx(cx, cy, z)] != 0) return z + 1;
        }
        return 0;
    }

    // 격자가 바뀐 뒤: 떨어지는 블록 착지점, 아이템·폭탄 높이 다시 계산
    public void GridChanged()
    {
        gridVersion++;
        gridDirty = true;
        foreach (var pc in pieces) UpdateLanding(pc);
        foreach (var it in items) it.z = ColumnTop(it.x, it.y);
        foreach (var b in bombs) b.z = ColumnTop(b.x, b.y);
    }
}
