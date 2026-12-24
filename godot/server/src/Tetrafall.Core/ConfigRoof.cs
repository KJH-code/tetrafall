namespace Tetrafall.Core;

// 옥상 판 (난간·소품·붕괴·볼링) 과 카드 12장 효과의 수치 — 만화 판 (comic) 에서만 읽음. 설계 docs/remake/design.md, 이름은 docs/remake/interfaces.md 5절
public static partial class C
{
    // ---------- 난간 (맞아서 경직 중에 날아갈 때만. 걷기·대시로는 그냥 벽) ----------
    public const int RAIL_H = 2; // 벽돌 1 + 철망 1
    public const double RAIL_CRACK_SPEED = 3; // 이 속도부터 금 (그 아래는 보통 벽). 금 간 칸은 이 속도로도 부서짐
    public const double RAIL_BREAK_SPEED = 5; // 이 속도부터 바로 부서짐
    public const double RAIL_KEEP = 0.7; // 뚫고 나간 뒤 그 축에 남는 속도
    public const int ROOF_GAP_EVEN = 2, ROOF_GAP_ODD = 3; // 네 변 가운데 구멍 폭 (짝수 판·홀수 판)

    // ---------- 붕괴 (용암 대신 바깥 줄부터) ----------
    public static readonly Dictionary<string, double> CRUMBLE_START_BY_COUNT = new() { ["2"] = 25000, ["4"] = 24000, ["6"] = 20000 };
    public const double CRUMBLE_EVERY_MS = 5000;
    public const double CRUMBLE_WARN_MS = 3000;
    public static readonly Dictionary<string, int> CRUMBLE_MIN_BY_COUNT = new() { ["2"] = 5, ["4"] = 6 }; // 이보다 좁아지지 않을 때까지 (짝수 판 6×6, 홀수 판 7×7) CRUMBLE_EVERY_MS 마다
    public const double CRUMBLE_LATE_EVERY_MS = 15000; // 그 뒤로는 이만큼에 한 줄씩 CRUMBLE_LATE_MIN 까지 (6×6 → 4×4, 7×7 → 5×5)
    public const int CRUMBLE_LATE_MIN = 4;
    public const double LATE_KB_PER_SEC = 0.05; // 더 무너질 줄이 없으면, 다음 줄이 무너질 차례였던 때부터 초마다 넉백 배율이 이만큼씩 커짐 (안 끝나는 판 막기). 연타 중간 타는 빼고
    public const double ROOF_SINK_H = 6; // 무너지기 시작한 뒤 기둥이 이만큼 쌓이면 맨 아래 층을 지움 (구덩이에 갇혀 안 끝나는 판 막기)
    public const double ROOF_SINK_LATE_H = 3, ROOF_SINK_LATE_MS = 1000; // 넉백이 커지기 시작한 뒤에는 (LATE_KB_PER_SEC) 이 높이부터, 이 간격으로 한 층씩 — 4×4 에 쌓인 벽 사이에 갇혀 서로 못 때리지 않게

    // ---------- 볼링 (날아가는 사람에게 부딪힘) ----------
    public const double BOWL_MIN_SPEED = 4.5;
    public const double BOWL_RADIUS = 0.75;
    public const double BOWL_K = 0.6; // 부딪힌 사람의 속도 = 날아온 속도 × K
    public const double BOWL_UP = 4;
    public const double BOWL_DMG = 6;
    public const double BOWL_SKIP_BY_MS = 300; // 처음 때린 사람은 이만큼 뒤부터 부딪힘

    // ---------- 소품 (판 크기별, 칸). 가운데 4×4 (홀수 5×5)·시작 자리·구멍 앞은 비움 ----------
    // ac = 실외기 하나 {x, y, w, d} — 다른 하나는 판 가운데로 반 바퀴 돌린 자리. stair = 계단실 {x, y} (2×2), 디딤돌은 그 왼쪽 칸.
    // tank = 물탱크 받침이 계단실을 반 바퀴 돌린 자리에 있는지
    public sealed record RoofPlan(int[] ac, int[]? stair = null, bool tank = false);
    public const int ROOF_AC_H = 1, ROOF_BOX_H = 2, ROOF_STEP_H = 1, ROOF_BOX_W = 2;
    public static readonly Dictionary<string, RoofPlan> ROOF_PLANS = new()
    {
        ["12"] = new(new[] { 3, 3, 1, 2 }),
        ["14"] = new(new[] { 4, 4, 1, 2 }),
        ["16"] = new(new[] { 4, 5, 2, 1 }, new[] { 11, 4 }),
        ["17"] = new(new[] { 4, 5, 2, 1 }, new[] { 12, 4 }, true),
        ["18"] = new(new[] { 5, 6, 2, 1 }, new[] { 13, 4 }, true),
        ["19"] = new(new[] { 5, 6, 2, 1 }, new[] { 14, 4 }, true),
        ["20"] = new(new[] { 6, 7, 2, 1 }, new[] { 15, 4 }, true),
    };

    // ---------- 카드 12장 ([1단, 2단]) ----------
    // 왕주먹: 주는 넉백 · 평타 사거리 더하기 · 평타 후딜
    public static readonly double[] CARD_FIST_KB = { 1.35, 1.7 }, CARD_FIST_REACH = { 0.4, 0.6 }, CARD_FIST_REC = { 1.15, 1.2 };
    // 콩알: 걷기 · 대시 쿨 · 나를 때리는 사거리 더하기 · 받는 넉백
    public static readonly double[] CARD_BEAN_WALK = { 1.25, 1.4 }, CARD_BEAN_DASH_CD = { 0.6, 0.45 }, CARD_BEAN_REACH_TAKEN = { -0.45, -0.6 }, CARD_BEAN_KB_TAKEN = { 1.05, 1.1 };
    // 스프링 신발: 점프 속도 · 세게 착지할 때 (CARD_STOMP_FALL 이상) 둘레 반경·피해·넉백
    public static readonly double[] CARD_SPRING_JUMP = { 10, 11.5 }, CARD_STOMP_R = { 1.6, 2.4 }, CARD_STOMP_DMG = { 5, 8 }, CARD_STOMP_KB = { 4.5, 6 };
    public const double CARD_STOMP_FALL = 9, CARD_STOMP_UP = 5, CARD_STOMP_CD_MS = 500;
    // 10톤 엉덩이: 받는 넉백 · 걷기 (2단 점프 없음)
    public static readonly double[] CARD_WEIGHT_KB_TAKEN = { 0.35, 0.2 }, CARD_WEIGHT_WALK = { 0.95, 0.9 };
    // 방귀 대시: 대시 쿨 ms · 공중 대시 수 · 대시 속도 · 뒤쪽 구름 반경·피해·넉백
    public static readonly double[] CARD_FART_CD_MS = { 700, 450 }, CARD_FART_AIR = { 2, 3 }, CARD_FART_DASH = { 1.2, 1.35 }, CARD_FART_R = { 1.4, 1.9 }, CARD_FART_DMG = { 5, 8 }, CARD_FART_KB = { 7, 9 };
    public const double CARD_FART_BACK = 0.8, CARD_FART_UP = 4;
    // 오리 튜브: 판마다 몇 번 · 위로 · 안쪽으로
    public static readonly double[] CARD_DUCK_USES = { 1, 2 };
    public const double CARD_DUCK_UP = 13, CARD_DUCK_IN = 3.5;
    // 냄비 모자: 판마다 몇 번 · 둘레 반경·피해·넉백 · 내 필살기 게이지
    public static readonly double[] CARD_POT_USES = { 2, 4 }, CARD_POT_R = { 2, 2.6 }, CARD_POT_KB = { 6, 8 };
    public const double CARD_POT_DMG = 8, CARD_POT_UP = 4, CARD_POT_ULT = 25;
    // 메아리 주먹: 몇 ms 뒤에 또 · 세기
    public static readonly double[][] CARD_ECHO_MS = { new double[] { 600 }, new double[] { 500, 1000 } };
    public static readonly double[] CARD_ECHO_K = { 0.7, 1 };
    // 거꾸로 주먹: 주는 넉백 (방향은 늘 반대)
    public static readonly double[] CARD_MAGNET_KB = { 1.35, 1.7 };
    // 풍선 주먹: 풍선 수마다 중력 (둥실 뜸) · 가는 시간 · 공중 넉백 감쇠 · 주는 넉백
    public static readonly double[] CARD_BALLOON_GRAV = { 0.6, 0.42, 0.3 }, CARD_BALLOON_MS = { 3000, 4000 }, CARD_BALLOON_AIR = { 0.5, 0.3 }, CARD_BALLOON_KB = { 1.35, 1.65 };
    public const double CARD_BALLOON_STEER = 0.4; // 떠 있는 동안 버둥거려 걷는 힘이 이만큼만
    public const double CARD_BALLOON_POP_Z = -0.3; // 지붕 밖에서 이보다 내려가면 펑 터지고 뚝 떨어짐
    public const double CARD_BALLOON_HEAD = 0.05; // 머리 위 이만큼 안에 블록이 있으면 터짐
    // 화분 배달: 몇 개 · 맞고 몇 ms 뒤 · 화분 사이 · 몇 칸 위에서 · 한 칸 떨어지는 ms · 한 사람당 쿨 · 아직 경직이면 풀릴 때까지 이만큼은 더 기다림
    public static readonly double[] CARD_PLANT_N = { 1, 3 };
    public const double CARD_PLANT_DELAY_MS = 500, CARD_PLANT_GAP_MS = 250, CARD_PLANT_UP = 5, CARD_PLANT_STEP_MS = 240, CARD_PLANT_CD_MS = 5000, CARD_PLANT_WAIT_MS = 1500;
    public static readonly string[] CARD_PLANT_SKILLS = { "charge", "slash", "wallkick", "hook" }; // 날리기 타가 아니어도 화분이 가는 F
    // 바꿔치기: 판마다 몇 번 · 마지막으로 맞은 지 이 안이거나, 맞은 뒤 아직 발이 땅에 안 닿았으면 (풍선에 매달려 오래 떠도) 됨
    public static readonly double[] CARD_SWAP_USES = { 1, 2 };
    public const double CARD_SWAP_HIT_MS = 2000;
    // 바뀐 뒤: 상대는 지붕 끝에서 이만큼 안, 이 높이로 당겨 놓고 (공중 점프·대시로 돌아올 틈) · 쓴 사람은 새 자리에서 이만큼 어질어질하고 피해 % 가 늚
    public const double CARD_SWAP_OUT = 1, CARD_SWAP_Z = 1, CARD_SWAP_DIZZY_MS = 1000, CARD_SWAP_DMG = 20;

    // 로그 '킬 …' 에 쓰는 이름 (GameUtil.WEAPON_LOG 에 더함)
    public static readonly Dictionary<string, string> COMIC_WEAPON_LOG = new() { ["bowl"] = "볼링", ["stomp"] = "스프링착지", ["fart"] = "방귀", ["echo"] = "메아리", ["pot"] = "냄비", ["swap"] = "바꿔치기", ["slab"] = "벽날리기", ["facade"] = "집앞면", ["swing"] = "빙글빙글", ["swingBump"] = "빙글볼링", ["zip"] = "매달려차기" };

    // ---------- 봇 (만화 판만) ----------
    public const double BOT_ROOF_MARGIN = 1.45; // 난간이 서 있는 동안 설 자리는 판 끝에서 이만큼 안
    public const double BOT_HOLE_RANGE = 5; // 상대가 이 안의 구멍으로 몰 수 있으면 구멍 쪽으로 (멀면 가까운 난간으로)
    public const double BOT_HOLE_BONUS = 2.5; // 몰아갈 곳을 고를 때 구멍은 난간보다 이만큼 가까운 셈
    public const double BOT_MAGNET_INSET = 2.6; // 거꾸로 주먹 봇: 상대가 변에서 이보다 안쪽일 때만 구멍 쪽으로 돌아가 섬
    public const double BOT_TRICK_MS = 900; // 카드 재주 (방귀·밟기) 를 노리는 간격
    public const double BOT_TRICK_CHANCE = 0.5;
    public const double BOT_FART_INSET = 1.6; // 방귀 대시로 가는 쪽이 이만큼은 안쪽이어야 함
    public const double BOT_POT_BRAVE = 0.6; // 냄비가 남은 봇이 떨어지는 블록을 안 피할 확률
}
