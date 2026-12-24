namespace Tetrafall.Core;

// 판 크기·지하철·공사장·맵 섞기·종이왕관·쌓인 블록 상한 수치 — 만화 판 (comic) 에서만 읽음. 설계 docs/remake/design-2.md 맵, 이름은 docs/remake/interfaces-2.md G
public static partial class C
{
    // ---------- 판 크기 (예전 판은 FIELD_SIZES 그대로) ----------
    public static readonly Dictionary<string, double> COMIC_FIELD_SIZES = new() { ["2"] = 12, ["3"] = 14, ["4"] = 16, ["5"] = 17, ["6"] = 18, ["7"] = 19, ["8"] = 20 };
    public const double COMIC_PRACTICE_SIZE = 16; // 연습 방은 혼자여도 4명 판 크기

    // ---------- 쌓인 블록 상한 (Game.Pile.cs): 넘으면 오래된 조각부터 금이 가고 부서짐. 떨어지는 양은 그대로 ----------
    public const double PILE_MAX = 0.25; // 착지한 블록이 덮은 칸 ÷ 남은 바닥 (난간·벽 줄 안쪽)
    public const double PILE_CRACK_MS = 1200; // 금이 간 뒤 부서질 때까지
    public const double PILE_GAP_MS = 400; // 한 조각씩 이 간격으로 금이 감

    // ---------- 맵 고르기 ----------
    public static readonly string[] COMIC_MAPS = { "roof", "subway", "site" };
    public const string COMIC_MAP_DEFAULT = "mix"; // 방 기본값: 첫 판 옥상, 그 뒤 주머니에서 하나씩
    public static readonly string[] CROWN_CAUSES = { "fall", "train", "mud" }; // 왕관 쓴 사람이 이렇게 죽으면 죽인 사람이 뺏음 (밀어서 죽인 것. 압사는 아님)
    public const int MAP_PROPS_FROM = 14; // 이 크기부터 소품 (2명 판은 좁아서 없음)

    // ---------- 지하철: 배치 ----------
    public const int SUB_ONE_LANE_MAX = 12; // 짝수 판은 이 크기까지 선로 한 줄
    public const int SUB_FLOOR_H = 1; // 승강장 높이 (선로는 0)
    public const int SUB_WALL_H = 2; // 바깥 줄 벽: 승강장 위로 (안 부서짐, 바깥 줄이 무너지면 같이 없어짐)
    public const double SUB_SPAWN_OUT = 1.5; // 짝수 판의 5·6번째 시작 자리: 선로 바깥 줄에서 이만큼 승강장 쪽
    public const int SUB_VEND_Y = 3, SUB_VEND_H = 2, SUB_BENCH_D = 2;

    // ---------- 지하철: 전철 (모든 선로에 동시에) ----------
    public const double SUB_FIRST_MS = 7000; // 판 시작부터 첫 전철
    public const double SUB_EVERY_MS = 10000; // 다 지나간 때부터 다음 전철
    public const double SUB_CRUMBLE_EVERY_MS = 6500; // 바깥 줄이 무너지기 시작한 뒤
    public const double SUB_LAST_EVERY_MS = 4000; // 마지막 한 줄 전부터
    public const double SUB_WARN_MS = 2500; // 종
    public const double SUB_SPEED = 22; // 칸/초
    public const double SUB_LEN = 12;
    public const double SUB_OUT = 1; // 판 끝에서 이만큼 밖에서 나타나고, 꼬리가 이만큼 나가면 끝
    public const double SUB_HIT_H = 2.2; // 발 높이가 이 이하면 치임
    public const double SUB_EDGE_OK = 0.1; // 몸이 선로 안으로 이만큼까지는 봐줌
    public const double SUB_SAFE_MS = 900; // 오리 튜브·바꿔치기로 산 뒤 다시 안 치이는 동안

    // ---------- 공사장: 배치 ----------
    // 가운데 철골 단 (판 크기별 {꼭대기 폭, 높이}): 바깥으로 한 칸마다 한 층 낮아짐
    public static readonly Dictionary<string, int[]> SITE_HILL = new() { ["12"] = new[] { 4, 3 }, ["14"] = new[] { 4, 3 }, ["16"] = new[] { 6, 3 }, ["17"] = new[] { 7, 3 }, ["18"] = new[] { 6, 3 }, ["19"] = new[] { 7, 3 }, ["20"] = new[] { 6, 3 } };
    public const int SITE_RIM_H = 2; // 바깥 줄 거푸집 벽: 시멘트가 오를 때마다 한 칸씩 자람 (안 부서짐)
    public const int SITE_DRUM_Y = 4;

    // ---------- 공사장: 시멘트 ----------
    public const double SITE_FIRST_MS = 18000; // 판 시작부터 첫 오름
    public const double SITE_EVERY_MS = 7000;
    public const int SITE_FAST_FROM = 4; // 네 번째 오름 뒤부터
    public const double SITE_FAST_MS = 3500; // 이 간격
    public const double SITE_RISE_MS = 1500; // 한 번 오르는 데
    public const double SITE_WARN_MS = 2000;
    public const double SITE_DIP = 0.4; // k번째 높이 = k − 이만큼
    public const double SITE_TOUCH = 0.05; // 발이 표면보다 이만큼 아래면 잠긴 것
    public const double SITE_SET_MS = 1500; // 이만큼 잠겨 있으면 굳음
    public const double SITE_DRAIN = 0.5; // 빠져나오면 잠긴 시간이 이 빠르기로 줄어듦
    public const double SITE_GAP_MS = 600; // 한 명 굳은 뒤 다음 사람까지
    public const double SITE_WALK = 0.5; // 잠긴 동안 걷기 (점프는 그대로)
    public const double SITE_LATE_MS = 45000; // 이때부터 넉백이 초마다 LATE_KB_PER_SEC 씩 커짐

    // ---------- 봇 ----------
    public const double BOT_TRAIN_DODGE_MS = 1200; // 전철이 이 안에 오면 선로에서 나옴 (알아채는 시간은 난이도)
    public const double BOT_TRAIN_MISS = 0.25; // 전철마다 이 확률로 종을 못 듣고 하던 싸움을 함
    public const double BOT_TRAIN_PUSH_MS = 5000; // 전철이 이 안에 오면 상대를 무너진 변보다 선로로 밂
    public const double BOT_MUD_SEE_MS = 3500; // 다음 오름이 이 안이면 잠길 칸을 피함
    public const double BOT_MUD_CLIMB = 2.5; // 시멘트가 발밑 이만큼 안이면 걸어서 이어진 가장 높은 칸으로
    public const double BOT_MUD_WADE = 2, BOT_MUD_WADE_MS = 700; // 블록이 이 안에 떨어지면 잠길 칸으로도 피함. 그 칸은 이만큼 먼 셈
    public const double BOT_MUD_DASH_MS = 300; // 그때 대시는 이만큼 급할 때만 (멀리 가면 못 올라옴)
    public const double BOT_MUD_NEAR = 1.2, BOT_MUD_FAR = 3.5; // 상대를 어느 쪽 낮은 곳으로 떨어뜨릴지 볼 때 재는 거리
}
