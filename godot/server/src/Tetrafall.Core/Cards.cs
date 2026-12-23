namespace Tetrafall.Core;

public sealed record CardDef(string id, string name, string desc1, string desc2, double botWeight);

// 카드 12장 표와 뽑기 (만화 판). 이름·설명은 여기가 원본 — 클라 표 godot/client/core/cards.gd 는 `Tetrafall.Trace -- cards --gd` 로 만듦.
// 효과는 S2 (Game.CardFx.cs). desc1 = 1단, desc2 = 2단 설명
public static class Cards
{
    public static readonly CardDef[] ALL =
    {
        new("fist", "왕주먹", "주먹이 커져 더 멀리 날림. 대신 다음 주먹이 조금 느림", "주먹이 더 커짐. 스치기만 해도 날아감", 1.2),
        new("bean", "콩알", "작아져서 빠르고 잘 안 맞음. 대신 더 멀리 날아감", "더 작고 더 빠름. 맞으면 더 멀리", 1),
        new("spring", "스프링 신발", "높이 뜀. 세게 밟으면 둘레가 튕겨 나감", "지붕 위까지 뜀. 밟는 힘도 커짐", 1),
        new("weight", "10톤 엉덩이", "덜 날아감. 대신 느리고 2단 점프를 못 함", "거의 안 날아감. 더 느림", 1.1),
        new("fart", "방귀 대시", "대시가 자주 나가고 뒤에 있던 사람이 날아감", "대시를 세 번까지. 방귀도 더 독함", 1),
        new("duck", "오리 튜브", "판마다 한 번, 떨어져도 꽥 하고 튀어 오름", "판마다 두 번 튀어 오름", 1.2),
        new("pot", "냄비 모자", "블록에 깔려도 텅! 두 번까지 막고 둘레를 날림", "네 번까지 막음. 더 세게 튕겨 냄", 0.9),
        new("echo", "메아리 주먹", "주먹을 낸 자리에서 한 박자 뒤 또 한 대", "두 대 더, 처음 주먹만큼 셈", 1.1),
        new("magnet", "거꾸로 주먹", "맞은 사람이 내 등 뒤로 날아감", "거꾸로 더 세게 날아감", 0.7),
        new("balloon", "풍선 주먹", "맞힐 때마다 풍선이 달려 몸이 둥실 뜸", "풍선이 오래 가고 더 멀리 떠내려감", 1),
        new("plant", "화분 배달", "세게 맞은 사람 머리 위로 화분이 떨어짐", "화분 세 개가 잇달아 떨어짐", 1),
        new("swap", "바꿔치기", "판마다 한 번, 떨어질 때 나를 친 사람과 자리 바꿈. 대신 잠깐 어질어질", "판마다 두 번 바꿈", 1.1),
    };

    static readonly Dictionary<string, CardDef> byId = ALL.ToDictionary(c => c.id);

    public static CardDef? Get(string? id) => id != null && byId.TryGetValue(id, out var c) ? c : null;

    public static int LvOf(List<CardOwn> own, string id) => own.FirstOrDefault(c => c.id == id)?.lv ?? 0;

    // 지금 받을 수 있는 카드: 끝 단까지 찬 것 빼고, 종류가 CARD_KINDS_MAX 개면 가진 것의 다음 단만
    public static List<CardDef> Eligible(List<CardOwn> own)
    {
        bool full = own.Count >= C.CARD_KINDS_MAX;
        return ALL.Where(c => LvOf(own, c.id) is var lv && lv < C.CARD_LV_MAX && (!full || lv > 0)).ToList();
    }

    // 서로 다른 n 장 (받을 것이 모자라면 있는 만큼, 없으면 빈 목록)
    public static List<CardDef> Draw(List<CardOwn> own, Func<double> rng, int n = (int)C.CARD_OFFER)
    {
        var pool = Eligible(own);
        var got = new List<CardDef>();
        while (got.Count < n && pool.Count > 0)
        {
            int i = Math.Min(pool.Count - 1, (int)Math.Floor(rng() * pool.Count));
            got.Add(pool[i]);
            pool.RemoveAt(i);
        }
        return got;
    }

    // 봇: botWeight 로 가중 무작위. 반환 = 번호
    public static int BotPick(IReadOnlyList<CardDef> cards, Func<double> rng)
    {
        double x = rng() * cards.Sum(c => c.botWeight);
        for (int i = 0; i < cards.Count; i++)
        {
            x -= cards[i].botWeight;
            if (x < 0) return i;
        }
        return cards.Count - 1;
    }
}
