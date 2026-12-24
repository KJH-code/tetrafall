using Tetrafall.Core.Js;

namespace Tetrafall.Core;

// 꾸미기 (docs/remake/design-2.md): 모자·승리 자세 이름표만 들고 다님. 판 규칙은 어디서도 안 읽음 (능력 없음).
// 가졌는지는 안 봄 — 받는 규칙은 화면 쪽 (godot/client/ui/awards_calc.gd), 속여도 이득이 없음. 목록은 godot/client/chars/hats.gd 와 같음 (LookTests)
public static class Looks
{
    public static readonly string[] HATS = { "rail", "bowl", "fart", "stomp", "squash", "selfie", "flown", "throw", "cone", "gimbap" };
    public static readonly string[] POSES = { "shake", "dance", "kiss" }; // 기본 자세는 빈 글자

    public static bool Known(string? hat, string? pose) => hat != null && pose != null && (hat == "" || HATS.Contains(hat)) && (pose == "" || POSES.Contains(pose));
}

public sealed partial class Game
{
    // 매치 밖이거나 우승 표지 중 (연습은 아무 때나, 매치 중에 막 들어온 사람은 첫 판 전까지). 하나라도 모르는 id 면 전체 무시
    public bool SetLook(int id, string? hat, string? pose)
    {
        var p = GetPlayer(id);
        if (!comic || p == null || p.dummy || !Looks.Known(hat, pose)) return false;
        if (mode != "practice" && InRound() && match?.stage != "cover" && !Newcomer(p)) return false;
        if (p.hat == hat && p.pose == pose) return true;
        (p.hat, p.pose) = (hat!, pose!);
        Log($"{p.name} 꾸밈: 모자 {(hat == "" ? "없음" : hat)}, 자세 {(pose == "" ? "기본" : pose)}");
        return true;
    }

    // players[] 끝: 꾸민 것만 실음 (안 꾸몄으면 스냅샷이 그대로)
    static void WriteLook(JsonOut o, Player p)
    {
        if (p.hat != "") o.P("hat", p.hat);
        if (p.pose != "") o.P("pose", p.pose);
    }
}
