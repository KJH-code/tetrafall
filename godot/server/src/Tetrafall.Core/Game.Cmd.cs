using Tetrafall.Core.Js;

namespace Tetrafall.Core;

// 만화 판 (comic): 번호 붙은 입력 줄 · 스냅샷 pr (내 조작 즉시 반응) · 때린 순간 되감기
public sealed class CmdState
{
}

public sealed partial class Game
{
    // ---------- 되감기: 때린 사람이 보던 상대 자리 ----------
    void RecordTrack()
    {
        foreach (var p in Players()) p.track.Add(time, p);
    }

    // 사람이 때린 순간 화면에 보이던 상대 자리 (최대 REWIND_MAX_MS 전). 봇·대리·만화 판 아님이면 지금 자리
    public (double x, double y, double z) SeenPos(Player viewer, Player t)
    {
        if (!comic || viewer.isBot || viewer.away || viewer.viewLag <= 0) return (t.x, t.y, t.z);
        return t.track.At(time - Math.Min(C.REWIND_MAX_MS, viewer.viewLag), time, t);
    }
}
