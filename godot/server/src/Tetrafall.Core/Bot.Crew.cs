namespace Tetrafall.Core;

// 만화 판 봇: 건축가·갈고리의 새 기술 (만화 판만). 부르는 줄은 Bot.cs Think·Bot.Comic.cs ComicDangers 에 이미 있음
public sealed partial class BotBrain
{
    // 피할 칸 더하기: 쓰러질 집 앞면·날아오는 벽
    void CrewDangers(Game g, Player p, List<Danger> dangers) { }

    // 다른 판단보다 먼저: 돌리는 중·붙들린 중. 할 일을 정했으면 true
    bool CrewStep(Game g, Player p, List<Player> enemies, List<int[]> avoid) => false;
}
