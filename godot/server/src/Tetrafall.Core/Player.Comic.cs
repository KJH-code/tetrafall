namespace Tetrafall.Core;

// 만화 판 (comic) 에서만 쓰는 플레이어 상태. comic 이 꺼지면 아무 데서도 안 읽음 (mods 는 늘 null)
public sealed partial class Player
{
    public Mods? mods; // 카드로 바뀐 배율 (null = 없음 → 곱셈 자체를 안 함). CxCardsChanged 가 다시 계산
    public List<CardOwn> cards = new(); // 붙은 카드 (받은 순서)
    public double gravMult = 1, airMult = 1; // 중력·공중 넉백 감쇠 배율 (기본 1, CxGravity 와 곱해짐 — 예측 자료·시험)
    public bool hitLaunch, hitFixed; // 마지막으로 맞은 타: 날리기였는지·연타 중간 타 (고정 넉백) 였는지 — 멈칫 길이용
    public CmdState? cmd; // 입력 줄 (번호 붙은 입력을 보낸 사람만 — Game.Cmd.cs)
    public bool newcomer; // 매치 중에 들어와 아직 한 판도 안 뜀 → 캐릭터·색을 고를 수 있음 (첫 판이 열리면 잠김)
    public bool teamPicked; // 방장이 직접 정한 팀 → 매치를 시작할 때까지 자동 맞추기가 안 옮김
    public string hat = "", pose = ""; // 꾸미기 (Looks.cs): 모자·승리 자세 id, 빈 글자 = 없음. 보이기만 함
    public double viewLag; // 이 사람 화면의 상대가 서버보다 늦은 만큼 (되감기, 0 = 안 씀)
    public readonly PosTrack track = new(); // 지난 자리 (되감기)
}

public sealed class CardOwn
{
    public string id = "";
    public int lv;
    public int left = -1; // 이번 판에 남은 횟수 (−1 = 횟수 없는 카드)
}

// 카드 효과를 합친 배율. reach = 내 평타 사거리에 더함, reachTaken = 나를 때리는 사거리에 더함 (−면 덜 닿음)
public sealed class Mods
{
    public double kbDealt = 1, kbTaken = 1, walk = 1, jump = 1, dash = 1, dashCd = 1, rec = 1, reach = 0, reachTaken = 0;
    public int airJumps = (int)C.AIR_JUMPS, airDashes = (int)C.AIR_DASHES;
}

// 지난 자리 몇 틱 (되감기 REWIND_MAX_MS 만큼 + 앞뒤 한 칸). 틱 끝 = 스냅샷에 실린 자리와 같음
public sealed class PosTrack
{
    static readonly int SIZE = (int)Math.Ceiling(C.REWIND_MAX_MS * C.TICK_RATE / 1000) + 2;
    readonly (double at, double x, double y, double z)[] buf = new (double, double, double, double)[SIZE];
    int count, head; // head = 다음에 쓸 칸

    public void Clear() => count = head = 0;

    public void Add(double at, Player p)
    {
        buf[head] = (at, p.x, p.y, p.z);
        head = (head + 1) % SIZE;
        if (count < SIZE) count++;
    }

    // 시각 at 의 자리: 앞뒤 기록 사이를 보간. now = 지금 자리 (가장 새 기록). 기록보다 옛날이면 가장 오래된 기록
    public (double x, double y, double z) At(double at, double nowAt, Player p)
    {
        var next = (at: nowAt, p.x, p.y, p.z);
        for (int i = 0; i < count; i++)
        {
            var b = buf[(head - 1 - i + SIZE) % SIZE];
            if (b.at <= at)
            {
                double span = next.at - b.at;
                double k = span > 0 ? Math.Min(1, (at - b.at) / span) : 1;
                return (b.x + (next.x - b.x) * k, b.y + (next.y - b.y) * k, b.z + (next.z - b.z) * k);
            }
            next = b;
        }
        return (next.x, next.y, next.z);
    }
}
