using Tetrafall.Core.Js;

namespace Tetrafall.Core;

// 만화 판 (comic): 번호 붙은 입력 줄 · 스냅샷 pr (내 조작 즉시 반응) · 때린 순간 되감기.
// 클라는 30Hz 고정 걸음으로 입력을 만들고 메시지 하나에 번호·방향·점프·시점·누른 행동을 같이 실음. 서버는 틱마다 하나씩 씀
// → 스냅샷의 pr.q (쓴 번호) 뒤의 입력만 클라가 다시 돌리면 서버와 같은 자리

// 입력 하나 { seq, fwd, strafe, jump, yaw, pitch, acts, vt }. vt = 그 화면에 그리던 상대의 서버 시각
public sealed class CmdMsg
{
    public double seq;
    public InputMsg input = new();
    public List<string> acts = new();
    public double? vt;
}

public sealed class CmdState
{
    public readonly Queue<CmdMsg> queue = new();
    public double last; // 받은 가장 큰 번호 (그 아래는 옛것·중복이라 버림)
    public double done; // 쓴 가장 큰 번호 → pr.q
    public double usedAt; // 마지막으로 새 입력을 쓴 시각
}

public sealed partial class Game
{
    // 한 입력에 실을 수 있는 행동 (그 밖의 행동 — 이모트·블록 조종 — 은 예전처럼 action 메시지로)
    public static readonly HashSet<string> CMD_ACTS = new() { "jump", "dash", "push", "fire", "skill", "ult" };

    // 입력 하나를 줄에 세움. 번호가 정수가 아니거나 이미 받은 번호면 버림 (조용히)
    public bool QueueCmd(int id, CmdMsg m)
    {
        var p = GetPlayer(id);
        if (!comic || p == null || p.isBot || p.away) return false;
        if (!double.IsFinite(m.seq) || m.seq != Math.Floor(m.seq) || m.seq < 1 || m.seq > C.CMD_SEQ_MAX) return false;
        var c = p.cmd ??= new CmdState { usedAt = time };
        if (m.seq <= c.last) return false;
        c.last = m.seq;
        c.queue.Enqueue(m);
        return true;
    }

    // 자리를 다른 접속이 이어받음·끊김: 번호가 1부터 다시 시작하니 줄을 버림
    public void ResetCmds(int id)
    {
        if (GetPlayer(id) is not { } p) return;
        p.cmd = null;
        p.viewLag = 0;
    }

    // 틱 처음에: 사람마다 입력 하나. 줄이 비면 마지막 입력을 CMD_HOLD_MS 까지 되풀이 (번호는 그대로), 그 뒤엔 멈춤.
    // 줄이 CMD_QUEUE_MAX 보다 길면 오래된 것은 행동만 처리하고 줄임 → 한꺼번에 보내도 걷는 거리는 틱 수만큼
    void UseCmds()
    {
        foreach (var p in Players().ToList())
        {
            if (p.cmd is not { } c) continue;
            while (c.queue.Count > C.CMD_QUEUE_MAX) UseCmd(p, c.queue.Dequeue());
            if (c.queue.Count > 0) UseCmd(p, c.queue.Dequeue());
            else if (time - c.usedAt > C.CMD_HOLD_MS + GameUtil.EPS)
            {
                p.input.fwd = p.input.strafe = 0;
                p.input.jump = false;
            }
        }
    }

    // 방향·시점을 먼저 넣고 행동 → 대시·공격 방향이 같은 메시지의 방향
    void UseCmd(Player p, CmdMsg m)
    {
        var c = p.cmd!;
        c.done = m.seq;
        c.usedAt = time;
        p.viewLag = m.vt is double vt && double.IsFinite(vt) ? Math.Max(0, Math.Min(C.REWIND_MAX_MS, time - vt)) : 0;
        HandleInput(p.id, m.input);
        foreach (var name in m.acts) HandleAction(p.id, new ActionMsg { name = name });
    }

    // 걷기 배율 (카드·평타 마무리 감속·둔화 등을 다 곱한 값) — IntegratePlayer 의 speed ÷ MOVE_SPEED
    public double WalkMult(Player p) =>
        (time < p.speedUntil ? C.SPEED_MULT : 1) *
        (p.atk != null && p.atk.def.finish ? C.BASIC_FINISH_MOVE_MULT : 1) *
        (p.spin != null ? C.BERSERKER_SPIN_MOVE_MULT : 1) *
        (p.amp != null ? C.BARD_AMP_MOVE_MULT : 1) *
        (time < p.slowUntil ? 1 - C.BARD_SLOW : 1) *
        (p.dive != null ? C.BARD_DIVE_MOVE_MULT : 1) *
        (p.mods != null ? p.mods.walk : 1) *
        BalloonSteer(p) *
        MudWalk(p) *
        CrewWalk(p);

    // 스냅샷 players[].pr: 받은 번호 + 클라가 그 뒤 입력을 다시 돌리는 데 필요한 값 (번호를 보낸 사람만)
    public void WritePr(JsonOut o, Player p)
    {
        var (grav, airDamp) = ComicGravity(p);
        double jump = p.mods != null ? p.mods.jump : 1;
        bool charge = time < p.chargeUntil && p.chargeDir != null;
        o.Key("pr").Obj().P("q", p.cmd?.done ?? 0).P("vz", p.vz).P("kx", p.kbx).P("ky", p.kby).P("g", p.grounded);
        o.P("st", Math.Max(0, p.stunUntil - time)).P("fz", Math.Max(0, p.freezeUntil - time)).P("aj", p.airJumps).P("ad", p.airDashes).P("dc", Math.Max(0, p.dashReadyAt - time));
        o.P("hb", p.kbHit).P("wb", p.wallBounced).P("ch", charge ? p.chargeUntil - time : 0).P("cx", charge ? p.chargeDir!.x : 0).P("cy", charge ? p.chargeDir!.y : 0);
        o.P("sp", WalkMult(p)).P("jv", (time < p.jumpUntil ? C.JUMP_BOOST_SPEED : C.JUMP_SPEED) * jump).P("av", C.AIR_JUMP_SPEED * jump);
        o.P("gr", grav / C.GRAVITY).P("ka", airDamp / C.KB_DAMPING_AIR).P("ds", DashSpeed(p)).P("dm", DashCdMs(p)).P("am", AirJumpsMax(p)).P("xm", AirDashesMax(p)).P("em", IsEmoting(p));
        WriteCrewPr(o, p);
        o.EndObj();
    }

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
