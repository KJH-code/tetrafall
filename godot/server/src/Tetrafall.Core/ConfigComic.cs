namespace Tetrafall.Core;

// 만화 판 (comic) 수치 — 고도 판 전용 (shared/config.js 에 없음, gen-config 가 안 만듦).
// Game(comic: true) 일 때만 읽음 → 끄면 34판 해시·JS 정답 자료 그대로. 설계 docs/remake/design.md, 이름은 docs/remake/interfaces.md 5절
public static partial class C
{
    // ---------- 넉백·날아가기 ----------
    public const double COMIC_KB_PER_PERCENT = 0.014; // 넉백 배율 = DAMAGE_KB_BASE + 피해 % × 이 값
    public const double LAUNCH_UP_BASE = 3.5; // 날리기 타의 위 속도 = max(원래, min(LAUNCH_UP_MAX, BASE + K × 최종 옆 속도))
    public const double LAUNCH_UP_K = 0.55;
    public const double LAUNCH_UP_MAX = 11;
    public const double LAUNCH_STUN_K = 0.9; // 날리기 타의 경직 = max(원래, min(LAUNCH_STUN_MAX_MS, 체공 시간 × K))
    public const double LAUNCH_STUN_MAX_MS = 1400;
    public static readonly string[] LAUNCH_KINDS = { "charge" }; // 마무리·무거운 타가 아니어도 날리기로 치는 공격 (탱크 돌진)
    // 멈칫 (때린 쪽·맞은 쪽 둘만): 연타 중간 타 · 한 방·스킬 · 날리기
    public static readonly Dictionary<string, double> COMIC_STOP_MS = new() { ["light"] = 60, ["single"] = 100, ["launch"] = 150 };
    public const double COMIC_STOP_MULT = 1.5; // 치명타·카운터히트마다 곱함
    public const double COMIC_STOP_MAX_MS = 240;
    public const double COMIC_VOID_Z = -1.5; // 이보다 아래로 떨어진 틱마다 CxVoid (오리 튜브·바꿔치기)

    // 캐릭터별 넉백 배율 (인원별 표, '그 인원 이하 중 가장 큰 칸'). 예전 방 밸런스 표 (ConfigBalance.cs) 는 만화 판에 안 씀 — 밸런스는 S2 가 여기 숫자로
    public static readonly Dictionary<string, Dictionary<string, double>> COMIC_KB_DEALT_BY_COUNT = new()
    {
        ["2"] = new() { ["ninja"] = 0.96, ["tank"] = 0.96, ["builder"] = 0.96, ["hook"] = 0.96 }, // 둘이면 한 번 떨어져서 판이 끝남: 조금 덜 날려야 블록에 깔릴 틈이 있음
        ["3"] = new(),
    };
    public static readonly Dictionary<string, Dictionary<string, double>> COMIC_KB_TAKEN_BY_COUNT = new()
    {
        ["2"] = new() { ["ninja"] = 1.05, ["tank"] = 0.93 },
        ["4"] = new() { ["ninja"] = 1, ["tank"] = 0.93, ["hook"] = 1.05 },
        ["6"] = new() { ["ninja"] = 0.87, ["tank"] = 0.9, ["hook"] = 1.1, ["builder"] = 0.95 }, // 여럿이 섞이면 닌자의 이어치기는 자주 끊기고 갈고리의 빙글빙글은 볼링이 됨
    };

    // ---------- 매치 + 카드 ----------
    public static readonly Dictionary<string, double> MATCH_WINS_BY_COUNT = new() { ["2"] = 5, ["6"] = 3 }; // 먼저 몇 승이면 우승 (매치 시작 때 참가 인원으로)
    public const double MATCH_SHOW_MS = 2600; // 판 끝: 마지막 KO 슬로 + 승자
    public const double MATCH_PICK_MS = 12000; // 카드 고르기 (모두 고르면 바로 끝)
    public const double MATCH_REVEAL_MS = 900;
    public const double MATCH_COUNTDOWN_MS = 1600; // 둘째 판부터 카운트다운 (첫 판은 방 설정 ROUND_COUNTDOWN_MS)
    public const double MATCH_COVER_MS = 9000; // 우승 표지
    public static readonly double[] MATCH_BOT_PICK_MS = { 1200, 2800 }; // 봇이 고르기까지 (사이에서 무작위)
    public const double MATCH_BOT_PICK_FAST_MS = 400; // 고를 사람이 다 골랐으면 남은 봇은 이만큼 뒤
    public const double CARD_OFFER = 3; // 한 번에 보여 주는 장수
    public const double CARD_KINDS_MAX = 5; // 한 사람이 가지는 카드 종류
    public const double CARD_LV_MAX = 2;
    public const double COMIC_GHOST_CD_MS = 3500; // 유령 투하 쿨 (예전 GHOST_DROP_CD_MS 6초)

    // ---------- 입력 줄·되감기 ----------
    public const double CMD_QUEUE_MAX = 3; // 입력 줄이 이보다 길면 오래된 것은 행동만 처리하고 줄임
    public const double CMD_HOLD_MS = 200; // 줄이 비면 마지막 입력을 이만큼 되풀이, 그 뒤엔 멈춤
    public const double CMD_ACTS_MAX = 6; // 메시지 하나에 실을 수 있는 행동 수
    public const double CMD_SEQ_MAX = 9007199254740991; // 번호 상한 (JS 안전 정수)
    public const double REWIND_MAX_MS = 150; // 때린 순간 되감기 상한 (사람만)

    // ---------- 방 ----------
    public const string COMIC_MAP = "roof";
    public static readonly string[] COMIC_CHARS = { "ninja", "tank", "builder", "hook" }; // 고를 수 있는 캐릭터 (봇도)
    public const double AUTO_BOTS = 3; // 새 방에 자동으로 넣는 봇. 사람이 한 명 늘 때마다 하나 빠짐
    public static readonly string[] BOT_NAMES = { "두부", "만두", "김치", "순대", "어묵", "단무지", "호떡" };
    public const string BOT_NAME_PREFIX = "봇 ";
}
