using Tetrafall.Core.Js;

namespace Tetrafall.Core;

// 만화 판 연결점 (Game.cs 가 선언, 부르는 자리는 여기저기) 의 본문. 여기서는 나눠 주기만: 옥상은 Game.Roof.cs, 쌓인 블록 상한은 Game.Pile.cs, 카드는 Game.CardFx.cs,
// 맵마다 다른 것은 Game.MapRules.cs (Map…), 건축가·갈고리는 Game.Slab.cs (Crew…). 차례는 docs/remake/interfaces-2.md F
public sealed partial class Game
{
    static Game()
    {
        foreach (var (kind, name) in C.COMIC_WEAPON_LOG) GameUtil.WEAPON_LOG[kind] = name; // 킬 로그에 만화 판 공격 이름
    }

    partial void CxRoundStart()
    {
        CrewReset();
        RoofBuild();
        MapBuild();
        CardRoundStart();
    }

    partial void CxResetPlayer(Player p)
    {
        FlightReset(p);
        CardReset(p);
        MapReset(p);
        CrewKill(p);
        if (mode == "practice" && phase == "playing") RailsRestore(); // 연습: 누가 제자리로 돌아가면 난간도 다시
    }

    partial void CxCardsChanged(Player p) => CardsApply(p);

    partial void CxTick(double dtMs)
    {
        MapTick(dtMs); // 전철이 치우고 간 줄이 그 틱에 무너지게 붕괴 앞
        UpdateCrumble();
        SinkRoof();
        SyncProps();
        UpdatePile();
        UpdateBowl();
        CrewTick(dtMs);
        UpdateCards();
    }

    partial void CxHitBefore(Player t, Player? by, Src? src, ref double dx, ref double dy, ref double speed, ref double up, ref double gain) =>
        CardHitBefore(t, by, src, ref dx, ref dy);

    partial void CxHitAfter(Player t, Player? by, Src? src, double power, bool launch)
    {
        FlightReset(t);
        LateHit(t);
        CardHitAfter(t, by, src, launch);
        CrewHit(t);
    }

    partial void CxBasic(Player p, Atk atk, bool landed) => EchoBasic(p, atk);
    partial void CxDash(Player p) => FartDash(p);

    partial void CxLand(Player p, double fallSpeed)
    {
        p.hitAir = false;
        SpringLand(p, fallSpeed);
    }

    partial void CxWall(Player p, int axis, List<int[]> hits, double speed, ref bool pass)
    {
        CrewWall(p, axis, hits, speed, ref pass);
        if (!pass) RailHit(p, axis, hits, speed, ref pass);
    }

    partial void CxVoid(Player p, ref bool saved) => saved = SaveVoid(p, true);
    partial void CxCrush(Player p, Piece piece, ref bool saved) => saved = PotCrush(p, piece);

    partial void CxKill(Player p, string cause)
    {
        CardKill(p);
        CrewKill(p);
    }

    partial void CxGravity(Player p, ref double grav, ref double airDamp) => BalloonGravity(p, ref grav, ref airDamp);

    partial void CxSnapshot(JsonOut o)
    {
        WriteRoof(o);
        WriteMap(o);
        WriteCrew(o);
    }

    partial void CxSnapshotPlayer(JsonOut o, Player p)
    {
        if (p.balloons > 0) o.P("bal", p.balloons);
        WriteMapPlayer(o, p);
        WriteCrewPlayer(o, p);
    }
}
