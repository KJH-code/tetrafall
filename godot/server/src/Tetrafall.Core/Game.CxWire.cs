using Tetrafall.Core.Js;

namespace Tetrafall.Core;

// 만화 판 연결점 (Game.cs 가 선언, 부르는 자리는 여기저기) 의 본문. 여기서는 나눠 주기만: 옥상은 Game.Roof.cs, 카드는 Game.CardFx.cs
public sealed partial class Game
{
    static Game()
    {
        foreach (var (kind, name) in C.COMIC_WEAPON_LOG) GameUtil.WEAPON_LOG[kind] = name; // 킬 로그에 만화 판 공격 이름
    }

    partial void CxRoundStart()
    {
        RoofBuild();
        CardRoundStart();
    }

    partial void CxResetPlayer(Player p)
    {
        FlightReset(p);
        CardReset(p);
        if (mode == "practice" && phase == "playing") RailsRestore(); // 연습: 누가 제자리로 돌아가면 난간도 다시
    }

    partial void CxCardsChanged(Player p) => CardsApply(p);

    partial void CxTick(double dtMs)
    {
        UpdateCrumble();
        SinkRoof();
        SyncProps();
        UpdateBowl();
        UpdateCards();
    }

    partial void CxHitBefore(Player t, Player? by, Src? src, ref double dx, ref double dy, ref double speed, ref double up, ref double gain) =>
        CardHitBefore(t, by, src, ref dx, ref dy);

    partial void CxHitAfter(Player t, Player? by, Src? src, double power, bool launch)
    {
        FlightReset(t);
        LateHit(t);
        CardHitAfter(t, by, src, launch);
    }

    partial void CxBasic(Player p, Atk atk, bool landed) => EchoBasic(p, atk);
    partial void CxDash(Player p) => FartDash(p);

    partial void CxLand(Player p, double fallSpeed)
    {
        p.hitAir = false;
        SpringLand(p, fallSpeed);
    }

    partial void CxWall(Player p, int axis, List<int[]> hits, double speed, ref bool pass) => RailHit(p, axis, hits, speed, ref pass);

    // 둘 다 있으면 바꿔치기 먼저
    partial void CxVoid(Player p, ref bool saved) => saved = SwapVoid(p) || DuckVoid(p);
    partial void CxCrush(Player p, Piece piece, ref bool saved) => saved = PotCrush(p, piece);
    partial void CxKill(Player p, string cause) => CardKill(p);
    partial void CxGravity(Player p, ref double grav, ref double airDamp) => BalloonGravity(p, ref grav, ref airDamp);
    partial void CxSnapshot(JsonOut o) => WriteRoof(o);

    partial void CxSnapshotPlayer(JsonOut o, Player p)
    {
        if (p.balloons > 0) o.P("bal", p.balloons);
    }
}
