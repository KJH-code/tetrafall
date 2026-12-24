using Tetrafall.Core.Js;
using static Tetrafall.Core.GameUtil;

namespace Tetrafall.Core;

// 카드 고르기 한 사람 몫: 보여 준 카드·받으면 될 단, 커서 (hover, −1 = 없음), 고른 번호 (null = 아직)
public sealed class Offer
{
    public int id;
    public List<CardDef> cards = new();
    public int[] lv = Array.Empty<int>();
    public int hover = -1;
    public int? pick;
    public double autoAt; // 봇·끊긴 사람이 고를 시각 (0 = 사람이 고름)
}

// 매치 진행. stage: play (카운트다운·판) → show (마지막 KO·승자) → pick → reveal → play … → 목표 승이면 show → cover (우승 표지) → 대기실
public sealed class MatchState
{
    public int n = 1; // 매치 안 몇째 판
    public string stage = "play";
    public double stageEndsAt, startedAt, goal;
    public int? winner;
    public string? winnerTeam;
    public List<Offer> offers = new();
    public bool fast; // 고를 사람이 다 골라 남은 봇을 서두르게 했는지
    public string? next; // 섞기: 다음 판의 맵 (판이 끝난 뒤 다음 판을 열 때까지)
    public readonly List<string> maps = new(); // 섞기: 맵 주머니에 남은 것
    public bool Won => winner != null || winnerTeam != null;
}

public sealed partial class Player
{
    public int matchKills; // 이번 매치에서 낸 킬 (팀 우승 때 왕관을 누가 쓸지)
}

// 만화 판 (comic) 매치 + 카드: 먼저 goal 승이면 우승, 판이 끝날 때마다 진 사람이 카드 3장 중 1장.
// match 가 null 이면 매치 없음 (대기실·연습·StartRound 를 바로 부른 시험 판)
public sealed partial class Game
{
    public MatchState? match;
    public Func<double> matchRng = Random.Shared.NextDouble; // 카드 뽑기·봇 고르기 전용 — 판 난수 (rng) 를 안 건드림
    public bool autoBots; // 봇 자동 채우기 (방이 켬, 방장이 봇을 직접 만지면 끔)
    bool matchStep; // 매치가 다음 판을 여는 중 (StartRound 가 봄)
    public int? crown; // 종이왕관을 쓴 사람: 지난 매치 우승자. 떨어뜨린 사람이 뺏음 (능력 없음)

    // 카운트다운·판 중 (매치의 판 사이는 아님)
    public bool RoundLive() => phase == "playing" || phase == "countdown";

    // 방장 '시작': 승수·카드를 비우고 새 매치. 우승 표지 중에도 됨
    public bool StartMatch()
    {
        if (!comic || mode == "practice" || !CanStart()) return false;
        var crowned = CrownWinner();
        match = null;
        if (phase != "lobby") phase = "lobby"; // 표지에서 바로 새 매치
        SyncAutoBots();
        foreach (var p in Players())
        {
            p.wins = p.matchKills = 0;
            p.teamPicked = false; // 매치를 시작했으니 다음부터는 다시 자동으로 맞춤
            ClearCards(p);
        }
        teamWins["red"] = teamWins["blue"] = 0;
        var ps = Participants();
        match = new MatchState { startedAt = time, goal = MatchGoal() }; // 목표는 지금 정하고 매치 동안 안 바뀜
        Log($"##### 매치 시작 ({ps.Count}명, 먼저 {JsNumber.ToJs(match.goal)}승) #####");
        OpenRound();
        if (match == null) return false;
        Emit(o => o.P("type", "matchStart")); // StartRound 가 events 를 비우니 그 뒤에
        if (crowned is { } c) EmitCrown(c.from, c.to);
        return true;
    }

    // 목표 승수: 지금 참가 인원으로
    public double MatchGoal() => ByCount(C.MATCH_WINS_BY_COUNT, Participants().Count);

    void OpenRound()
    {
        var m = match!;
        m.stage = "play";
        m.offers = new List<Offer>();
        m.fast = false;
        matchStep = true;
        bool ok = StartRound();
        matchStep = false;
        if (!ok) AbortMatch();
        else foreach (var p in Players()) p.newcomer = false; // 첫 판이 열렸으니 캐릭터·색이 잠김
    }

    // EndRound 끝에서: 우승이면 표지로 갈 것을 적어 두고 show
    void MatchRoundEnd()
    {
        var m = match!;
        if (teamMode)
        {
            if (winnerTeam != null && teamWins[winnerTeam] >= m.goal) m.winnerTeam = winnerTeam;
        }
        else if (GetPlayer(winnerId) is { } w && w.wins >= m.goal) m.winner = w.id;
        if (!m.Won) NextMap();
        SetStage("show", C.MATCH_SHOW_MS);
    }

    void SetStage(string stage, double ms)
    {
        match!.stage = stage;
        match.stageEndsAt = time + ms;
    }

    // 틱마다 (phase over 인 매치)
    void UpdateMatch()
    {
        var m = match!;
        switch (m.stage)
        {
            case "show":
                if (time < m.stageEndsAt) return;
                if (m.Won) StartCover();
                else StartPick();
                return;
            case "pick":
                UpdatePick();
                return;
            case "reveal":
                if (!CanPlay()) AbortMatch();
                else if (time >= m.stageEndsAt)
                {
                    m.n++;
                    OpenRound();
                }
                return;
            case "cover":
                if (time >= m.stageEndsAt) MatchToLobby();
                return;
        }
    }

    // ---------- 카드 고르기 ----------
    // 진 사람 = 이긴 사람 (팀) 이 아닌 참가자 전부. 무승부면 모두
    public List<Player> RoundLosers() => Participants().Where(p => teamMode ? winnerTeam == null || p.team != winnerTeam : !winnerIds.Contains(p.id)).ToList();

    void StartPick()
    {
        if (!CanPlay())
        {
            AbortMatch();
            return;
        }
        var m = match!;
        m.fast = false;
        m.offers = new List<Offer>();
        foreach (var p in RoundLosers())
        {
            var cards = Cards.Draw(p.cards, matchRng);
            if (cards.Count > 0) m.offers.Add(new Offer { id = p.id, cards = cards, lv = cards.Select(c => Cards.LvOf(p.cards, c.id) + 1).ToArray() });
        }
        if (m.offers.Count == 0) // 줄 카드가 없으면 바로 다음 판
        {
            m.n++;
            OpenRound();
            return;
        }
        SetStage("pick", C.MATCH_PICK_MS);
    }

    double BotPickDelay() => C.MATCH_BOT_PICK_MS[0] + matchRng() * (C.MATCH_BOT_PICK_MS[1] - C.MATCH_BOT_PICK_MS[0]);

    void UpdatePick()
    {
        var m = match!;
        m.offers.RemoveAll(o => !players.ContainsKey(o.id)); // 고르는 중에 나간 사람
        if (!CanPlay())
        {
            AbortMatch();
            return;
        }
        bool human = false, waiting = false;
        foreach (var o in m.offers)
        {
            var p = players[o.id];
            if (p.isBot || p.away)
            {
                if (o.autoAt == 0) o.autoAt = time + BotPickDelay();
                continue;
            }
            o.autoAt = 0; // 끊겼다 돌아온 사람은 다시 직접
            human = true;
            if (o.pick == null) waiting = true;
        }
        if (human && !waiting && !m.fast)
        {
            m.fast = true;
            foreach (var o in m.offers) if (o.autoAt != 0) o.autoAt = Math.Min(o.autoAt, time + C.MATCH_BOT_PICK_FAST_MS);
        }
        bool late = time >= m.stageEndsAt;
        foreach (var o in m.offers)
        {
            if (o.pick != null || !(late || (o.autoAt != 0 && time >= o.autoAt))) continue;
            // 봇은 가중치로, 끊긴 사람·시간이 넘은 사람은 그냥 무작위
            int i = players[o.id].isBot && !late ? Cards.BotPick(o.cards, matchRng) : Math.Min(o.cards.Count - 1, (int)Math.Floor(matchRng() * o.cards.Count));
            TakeOffer(o, i);
        }
        if (m.offers.All(o => o.pick != null)) SetStage("reveal", C.MATCH_REVEAL_MS);
    }

    // 받은 번호 (JS 숫자) 그대로: 고르는 때가 아니거나 이미 골랐거나 없는 번호면 조용히 무시
    public bool CardPick(int id, double? raw)
    {
        var o = OfferOf(id);
        if (o == null || o.pick != null || raw is not double i || i != Math.Floor(i) || i < 0 || i >= o.cards.Count) return false;
        TakeOffer(o, (int)i);
        return true;
    }

    // 커서만 (다른 사람이 구경). −1 = 카드 밖
    public bool CardHover(int id, double? raw)
    {
        var o = OfferOf(id);
        if (o == null || o.pick != null || raw is not double i || i != Math.Floor(i) || i < -1 || i >= o.cards.Count) return false;
        o.hover = (int)i;
        return true;
    }

    Offer? OfferOf(int id) => match?.stage == "pick" ? match.offers.FirstOrDefault(o => o.id == id) : null;

    void TakeOffer(Offer o, int i)
    {
        o.pick = i;
        o.hover = i;
        GiveCard(players[o.id], o.cards[i].id);
    }

    // 카드 한 장: 있으면 다음 단, 없으면 새로
    public CardOwn? GiveCard(Player p, string cardId, bool announce = true)
    {
        var def = Cards.Get(cardId);
        if (def == null) return null;
        var own = p.cards.FirstOrDefault(c => c.id == cardId);
        if (own == null) p.cards.Add(own = new CardOwn { id = cardId });
        own.lv = Math.Min((int)C.CARD_LV_MAX, own.lv + 1);
        CxCardsChanged(p);
        if (announce) Emit(o => o.P("type", "cardPicked").P("who", p.id).P("card", cardId).P("lv", own.lv));
        Log($"  [카드] {p.name} ← {def.name} {own.lv}단");
        return own;
    }

    void ClearCards(Player p)
    {
        if (p.cards.Count == 0 && p.mods == null) return;
        p.cards.Clear();
        p.mods = null;
        CxCardsChanged(p);
    }

    // 매치 중에 들어온 사람: 승 0 + 참가자 중 가장 적은 장수만큼 무작위 카드 (다음 판부터 뜀)
    void JoinMatch(Player p)
    {
        p.newcomer = true;
        int n = Participants().Where(o => o != p).Select(o => o.cards.Sum(c => c.lv)).DefaultIfEmpty(0).Min();
        for (int i = 0; i < n; i++)
        {
            var got = Cards.Draw(p.cards, matchRng, 1);
            if (got.Count == 0) break;
            GiveCard(p, got[0].id, false);
        }
    }

    // ---------- 우승·끝 ----------
    void StartCover()
    {
        var m = match!;
        SetStage("cover", C.MATCH_COVER_MS);
        string who = m.winnerTeam != null ? $"{TEAM_KO[m.winnerTeam]}팀" : GetPlayer(m.winner)?.name ?? "(나감)";
        Log($"##### 매치 끝 | 우승: {who} | {m.n}판 | 길이 {FmtTime(time - m.startedAt)} #####");
        Emit(o => o.P("type", "matchEnd").P("winner", m.winner).P("winnerTeam", m.winnerTeam));
    }

    // 상대가 다 나가 이어갈 수 없음: 우승 없이 대기실로
    void AbortMatch()
    {
        Log($"##### 매치 멈춤 (이어갈 사람이 모자람, {match!.n}판) #####");
        Emit(o => o.P("type", "matchEnd").P("winner", (int?)null).P("winnerTeam", (string?)null));
        MatchToLobby();
    }

    void MatchToLobby()
    {
        if (CrownWinner() is { } c) EmitCrown(c.from, c.to);
        match = null;
        phase = "lobby";
        pieces = new List<Piece>();
        RefreshPieceCells();
        foreach (var p in Players())
        {
            ClearCards(p);
            p.alive = !p.spectator;
            p.deathCause = null;
        }
        SyncAutoBots();
    }

    // ---------- 종이왕관 ----------
    // 표지가 끝날 때 (다음 매치 앞): 우승자에게. 팀이 이겼으면 그 팀에서 판을 가장 많이 이긴 사람 (같으면 킬이 많은 사람). 우승자가 나갔으면 없어짐
    (int? from, int to)? CrownWinner()
    {
        if (match is not { stage: "cover" } m) return null;
        var from = crown;
        crown = m.winnerTeam != null ? Participants().Where(p => p.team == m.winnerTeam).OrderByDescending(p => p.wins).ThenByDescending(p => p.matchKills).FirstOrDefault()?.id : GetPlayer(m.winner)?.id;
        return crown is { } to && to != from ? (from, to) : null;
    }

    void EmitCrown(int? from, int to)
    {
        Emit(o => o.P("type", "crown").P("from", from).P("to", to));
        Log($"  [왕관] {GetPlayer(from)?.name ?? "(없음)"} → {GetPlayer(to)?.name}");
    }

    // 왕관 쓴 사람을 떨어뜨리면 (전철·시멘트 속으로 민 것도) 뺏어 씀. 킬이 없으면 그대로
    void CrownKill(Player p, Player? killer, string cause)
    {
        if (killer == null) return;
        killer.matchKills++;
        if (crown != p.id || !C.CROWN_CAUSES.Contains(cause)) return;
        crown = killer.id;
        EmitCrown(p.id, killer.id);
    }

    // ---------- 봇 자동 채우기 ----------
    // 사람 1명이면 AUTO_BOTS 명, 한 명 늘 때마다 하나 빠짐 (사람이 많은 팀의 봇부터). 매치 중에는 그대로 두고 끝나면 맞춤.
    // moved = 사람이 드나듦. 드나든 사람도 바뀐 봇도 없으면 팀은 안 건드림
    public void SyncAutoBots(bool moved = false)
    {
        if (!autoBots || !comic || mode == "practice" || InRound()) return;
        int humans = HumanCount();
        if (humans == 0) return;
        int want = Math.Max(0, (int)C.AUTO_BOTS - (humans - 1));
        for (; bots.Count > want; moved = true)
        {
            int gap = TeamGap();
            var big = bots.Keys.Where(id => gap == 0 || players[id].team == (gap > 0 ? "red" : "blue")).ToList();
            RemovePlayer(big.Count > 0 ? big.Min() : bots.Keys.Min()); // 음수라 가장 작은 게 가장 최근
        }
        while (bots.Count < want && AddBot() != null) moved = true;
        if (moved && teamMode) BalanceTeams();
    }

    // 빨강이 파랑보다 몇 명 많은지 (관전자 빼고)
    int TeamGap() => Participants().Sum(p => p.team == "red" ? 1 : -1);

    // 두 팀이 두 명 넘게 차이 나면 많은 쪽에서 옮김: 가장 최근 봇부터, 봇이 없으면 가장 늦게 온 사람. 방장이 직접 정한 사람은 안 옮김
    void BalanceTeams()
    {
        for (int gap = TeamGap(); Math.Abs(gap) >= 2; gap = TeamGap())
        {
            string big = gap > 0 ? "red" : "blue";
            var free = Participants().Where(p => p.team == big && !p.teamPicked).ToList();
            if ((free.LastOrDefault(p => p.isBot) ?? free.LastOrDefault()) is not { } p) return;
            p.team = big == "red" ? "blue" : "red";
            Log($"[팀] {p.name} {TEAM_KO[p.team]}팀으로 (인원 맞춤)");
        }
    }

    // 만화 판 봇 이름: 방에서 안 쓰는 첫 이름
    string ComicBotName(int slot)
    {
        var used = new HashSet<string>(Players().Select(p => p.name));
        foreach (var n in C.BOT_NAMES) if (!used.Contains(C.BOT_NAME_PREFIX + n)) return C.BOT_NAME_PREFIX + n;
        return $"{C.BOT_NAME_PREFIX}{slot + 1}";
    }

    // ---------- 스냅샷 ----------
    void WriteMatch(JsonOut o)
    {
        var m = match;
        o.Key("match").Obj().P("n", m?.n ?? 0).P("stage", m?.stage ?? "none");
        o.P("left", m != null && m.stage != "play" ? Math.Max(0, m.stageEndsAt - time) : null);
        o.P("goal", m?.goal ?? MatchGoal()).P("winner", m?.winner).P("winnerTeam", m?.winnerTeam);
        o.Key("offers").Arr();
        if (m != null)
        {
            foreach (var f in m.offers)
            {
                o.Obj().P("id", f.id).Key("cards").Arr();
                foreach (var c in f.cards) o.Str(c.id);
                o.EndArr().Key("lv").Arr();
                foreach (var v in f.lv) o.Num(v);
                o.EndArr().P("hover", f.hover).P("pick", f.pick).EndObj();
            }
        }
        o.EndArr();
        WriteMapMatch(o); // next · crown (Game.MapRules.cs)
        o.EndObj();
    }

    // players[] 의 만화 판 칸
    void WriteComicPlayer(JsonOut o, Player p)
    {
        o.Key("cards").Arr();
        foreach (var c in p.cards) o.Arr().Str(c.id).Num(c.lv).Num(c.left).EndArr();
        o.EndArr().P("dashMax", DashCdMs(p));
        CxSnapshotPlayer(o, p);
        if (p.cmd != null) WritePr(o, p); // 번호 붙은 입력을 보낸 사람만
    }
}
