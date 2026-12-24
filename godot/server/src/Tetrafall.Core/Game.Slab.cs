using Tetrafall.Core.Js;

namespace Tetrafall.Core;

// 건축가·갈고리의 새 기술 (만화 판만): 날아가는 물건 (벽·기둥·난간·소품·블록), 집 앞면, 매달리기, 빙글빙글.
// 부르는 줄은 Game.CxWire.cs·Game.Cmd.cs·Game.Physics.cs 에 이미 있음 — 본문만 채우면 됨 (docs/remake/interfaces-2.md F). 플레이어 칸은 여기 partial Player 에
public sealed partial class Game
{
    // 모두 치움: 판 시작 (난간·맵을 놓기 전) · 판 끝. 붙들린 사람도 다 풂
    void CrewReset() { }

    // 틱마다 (playing): 볼링 (UpdateBowl) 뒤. 날아가는 물건·집 앞면·빙글빙글
    void CrewTick(double dtMs) { }

    // 이 사람에게 얽힌 것 (붙듦·붙들림·매달리기) 을 풂: 죽음·나감·제자리로·판 시작
    void CrewKill(Player p) { }

    // t 가 맞은 뒤 (넉백이 들어간 뒤): 돌리던 갈고리면 놓침
    void CrewHit(Player t) { }

    // 날아온 사람이 칸 (hits) 에 부딪힘: 건축가 벽이면 벽이 대신 날아감. pass = true 면 막지 않고 지나가고 난간 판정도 건너뜀
    void CrewWall(Player p, int axis, List<int[]> hits, double speed, ref bool pass) { }

    // b 가 든 묶음 (벽·기둥·집 앞면) 을 (dx, dy) 쪽으로 참. 날렸거나 기울였으면 true. 전철도 부름 (by = 차인 사람이 없으면 0)
    public bool KickWall(BBlock b, double dx, double dy, int by) => false;

    // 걷기 배율 (1 = 그대로). MudWalk 와 같은 두 자리에서 곱함 — 빙글빙글 도는 동안 SWING_WALK
    double CrewWalk(Player p) => 1;

    // 스냅샷 맨 위 (맵 칸 뒤): slabs · fac
    void WriteCrew(JsonOut o) { }

    // 스냅샷 players[]: heldBy · swing
    void WriteCrewPlayer(JsonOut o, Player p) { }

    // 스냅샷 players[].pr 맨 끝: zip · zx · zy · hd (0 이 아닐 때만)
    void WriteCrewPr(JsonOut o, Player p) { }
}
