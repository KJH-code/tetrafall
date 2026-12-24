namespace Tetrafall.Core;

public sealed record CardDef(string id, string name, string desc1, string desc2, double botWeight);

// 카드 12장 표와 뽑기 (만화 판). 이름·설명은 여기가 원본 — 클라 표 godot/client/core/cards.gd 는 `Tetrafall.Trace -- cards --gd` 로 만듦.
// 효과는 S2 (Game.CardFx.cs). desc1 = 1단, desc2 = 2단 설명
public static class Cards
{
    public static readonly CardDef[] ALL =
    {
        new("fist", "왕주먹", "주먹이 커져 더 멀리 날립니다. 대신 때리기가 느려집니다.", "주먹이 더 커집니다. 스치기만 해도 날려 버립니다.", 1.2),
        new("bean", "콩알", "작고 빨라져 잘 안 맞습니다. 대신 맞으면 더 멀리 날아갑니다.", "더 작아지고 빨라집니다. 대신 맞으면 더 멀리 날아갑니다.", 1),
        new("spring", "스프링 신발", "높이 뜁니다. 높은 데서 착지하면 주변 상대가 튕겨 나갑니다.", "하늘 높이 뜁니다. 착지할 때 더 세게 튕겨 냅니다.", 1),
        new("weight", "10톤 엉덩이", "맞아도 덜 날아갑니다. 대신 느리고 2단 점프를 못 합니다.", "맞아도 거의 안 날아갑니다. 대신 더 느려집니다.", 1.1),
        new("fart", "방귀 대시", "대시를 더 자주 쓰고, 뒤에 있는 상대를 방귀로 날립니다.", "공중 대시를 세 번까지 씁니다. 방귀도 더 세게 날립니다.", 1),
        new("duck", "오리 튜브", "라운드마다 한 번, 떨어져도 꽥! 하고 튀어 오릅니다.", "라운드마다 두 번까지 튀어 오릅니다.", 1.2),
        new("pot", "냄비 모자", "라운드마다 두 번, 깔려도 텅! 하고 막고 주변 상대를 날립니다.", "라운드마다 네 번까지 막고, 주변 상대를 더 세게 날립니다.", 0.9),
        new("echo", "메아리 주먹", "주먹을 휘두른 자리에 잠시 뒤 주먹이 한 번 더 나갑니다.", "주먹이 두 번 더 나갑니다. 세기는 처음 주먹과 같습니다.", 1.1),
        new("magnet", "거꾸로 주먹", "맞은 사람이 내 등 뒤로 날아갑니다.", "맞은 사람이 내 등 뒤로 더 멀리 날아갑니다.", 0.7),
        new("balloon", "풍선 주먹", "맞힐 때마다 풍선이 달려 상대 몸이 둥실 뜹니다.", "풍선이 더 오래가고 상대가 더 멀리 둥둥 떠갑니다.", 1),
        new("plant", "화분 배달", "내가 세게 때린 사람 머리 위로 화분이 떨어집니다.", "화분 세 개가 줄줄이 떨어집니다.", 1),
        new("swap", "바꿔치기", "떨어지면 날 친 사람과 자리를 바꾸고 비틀댑니다. 라운드마다 한 번.", "라운드마다 두 번까지 자리를 바꿉니다.", 1.1),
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
