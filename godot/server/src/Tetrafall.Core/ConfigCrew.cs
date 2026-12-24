namespace Tetrafall.Core;

// 건축가·갈고리의 새 기술 수치 — 만화 판 (comic) 에서만 읽음. 설계 docs/remake/design-2.md '기술', 이름은 docs/remake/interfaces-2.md G
public static partial class C
{
    // ---------- 건축가 땅 F '벌떡 벽' (솟을 때 수치·쿨·수명은 Config.g.cs BUILDER_WALL_*·BUILDER_BLOCK_MS 그대로) ----------
    public const double CREW_WALL_H = 2; // 벽 높이 (칸)
    public const double CREW_WALL_WARN_MS = 350; // 솟기 예고

    // ---------- 날아가는 물건 (벽·기둥·난간·소품·블록) ----------
    public const double SLAB_SPEED = 11; // 칸/초
    public const double SLAB_LEN = 7; // 가장 멀리 (칸)
    public const double SLAB_KB = 6, SLAB_UP = 4, SLAB_DMG = 10, SLAB_STUN_MS = 600; // 맞은 사람 (날리기 타)
    public const double SLAB_THICK = 0.9; // 나는 쪽으로 물건 가운데와 사람 가운데가 이만큼 안이면 맞음
    public const double SLAB_SKIP_MS = 300; // 찬 사람은 이만큼 안 맞음
    public const int SLAB_RAILS = 3; // 난간은 이만큼까지 부수고 지나감, 그다음 난간에서 부서짐
    public const double SLAB_CATCH_SPEED = 4; // 이 속도부터 날아온 사람이 벽을 날림
    public const double SLAB_CATCH_KEEP = 0.15; // 벽이 받아 준 사람에게 남는 속도
    public const double SLAB_CHARGE_DOT = 0.5; // 탱크 돌진: 벽 쪽 성분이 이만큼은 돼야 침 (스치기는 빼고)
    public const double SLAB_REACH_PAD = 0.5; // 평타가 벽 칸 가운데에 닿는 거리에 더함 (칸 반쪽)

    // ---------- 건축가 R '집 앞면' ----------
    public const double FAC_H = 5; // 높이 (칸), 폭은 BUILDER_WALL_WIDTH
    public const int FAC_WINDOW = 3; // 창문은 가운데 줄 아래에서 몇째 칸
    public const double FAC_MS = 1600; // 가만두면 이만큼 뒤 앞으로 쓰러짐
    public const double FAC_TURN_MS = 800; // 치면 그때부터
    public const double FAC_MAX_MS = 4000; // 세운 뒤 아무리 늦어도
    public const double FAC_KICK_MS = 300; // 같은 사람은 이만큼에 한 번만
    public const double FAC_TURN_DOT = 0.4; // 친 쪽이 앞뒤로 이만큼은 향해야 기욺 (옆에서 치면 안 기욺)
    public const double FAC_SAFE_H = 2.5; // 쓰러진 바닥보다 이만큼 넘게 위면 안 깔림
    public const double FAC_SAFE_LOW = 0.5; // 판 바닥보다 이만큼 넘게 아래 (떨어지는 중) 면 안 깔림
    public const double FAC_POP_UP = 6, FAC_POP_STUN_MS = 500, FAC_POP_DMG = 5; // 세울 때 그 칸에 있던 상대

    // ---------- 갈고리 땅 F '머리 위로' (사거리·각도·날아가는 시간은 HOOK_RANGE·HOOK_HALF_ANGLE_DEG·HOOK_FLY_MS) ----------
    public const double OVER_WIND_MS = 150; // 던지기 준비
    public const double OVER_BACK = 3.5, OVER_PCT = 0.02; // 내 등 뒤로 넘어가는 거리 = (BACK + 상대 피해 % × PCT) × 넉백 배율
    public const double OVER_LIGHT = 0.5, OVER_LIGHT_K = 0.6; // 넉백 배율이 LIGHT 미만인 무거운 사람은 둘 사이 거리의 이만큼만
    public const double OVER_UP = 7, OVER_DMG = 8;

    // ---------- 갈고리 공중 F '매달리기' (빠르기는 HOOK_ZIP_SPEED) ----------
    public const double ZIP_FREEZE_MS = 100; // 붙은 뒤 대롱대롱
    public const double ZIP_KICK_KB = 5, ZIP_KICK_UP = 4, ZIP_KICK_DMG = 8, ZIP_KICK_STUN_MS = 500; // 사람에게 날아가 발차기
    public const double ZIP_KICK_R = 0.9; // 이만큼 가까워지면 참
    public const double ZIP_CHASE_MS = 200; // 줄이 붙은 사람이 달아나면 이만큼까지 더 쫓음
    public const double ZIP_UP = 9; // 물건에 닿으면 위로
    public const double ZIP_HANG = 1.2; // 매달린 발 높이 = 물건 꼭대기 − 이만큼
    public const int ZIP_TOP = 2; // 꼭대기는 붙은 칸에서 이만큼까지만 위로 봄 (난간 높이)
    public const double ZIP_GAP = 0.05; // 닿기 직전에 멈추는 틈
    public const double ZIP_EDGE_HI = -0.5, ZIP_EDGE_LO = -3; // 판 옆면은 발이 이 사이로 내려갔을 때만

    // ---------- 갈고리 R '빙글빙글' ----------
    public const double SWING_RANGE = 2.6; // 잡기 (물건은 칸 가운데까지)
    public const double SWING_COS = 0.6; // 앞쪽 약 53도 안
    public const double SWING_GRAB_H = 1.6; // 이만큼 넘게 위·아래면 안 잡힘
    public const double SWING_MS = 900, SWING_TURNS = 1.5, SWING_R = 1.5, SWING_LIFT = 0.6; // 도는 시간·바퀴·반지름·높이
    public const double SWING_WALK = 0.4; // 도는 동안 걷기
    public const double SWING_HOLD_MS = 200; // 붙들린 사람의 경직을 틱마다 이만큼 남김
    public const double SWING_KB = 11, SWING_UP = 5, SWING_DMG = 12, SWING_STUN_MS = 700; // 던지기 (날리기 타)
    public const double SWING_FRONT = 0.6; // 던질 때 갈고리 앞 이만큼에서
    public const double SWING_BUMP_KB = 7, SWING_BUMP_UP = 4, SWING_BUMP_DMG = 8, SWING_BUMP_STUN_MS = 600; // 도는 것에 닿은 사람
    public const double SWING_BUMP_R = 0.9, SWING_BUMP_H = 1.8;
    public const double SWING_DROP_Z = -1; // 갈고리가 떨어지면 놓음
    public const int SWING_RAILS = 3; // 뽑는 난간 칸 수
    public static readonly string[] CREW_ULT_KINDS = { "facade", "swing", "swingBump" }; // 필살기로 침 (탱크 아머를 깸)

    // ---------- 봇 (만화 판만) ----------
    public const double BOT_SLAB_NEAR = 1.2; // 벽을 찰 때 상대가 벽 앞 이만큼은 떨어져 있어야 (붙어 있으면 그냥 때림)
    public const double BOT_SLAB_FAR = 5.5; // 이 안의 상대에게 벽을 날림
    public const double BOT_WALL_FROM = 1.4, BOT_WALL_TO = 4.5; // 벽을 세울 상대 거리
    public const double BOT_WALL_CHANCE = 0.5; // 상대가 다가오거나 묶인 게 아니면 이만큼만
    public const double BOT_FAC_FROM = 1.3, BOT_FAC_TO = 5.4, BOT_FAC_CHANCE = 0.25; // 집을 세울 상대 거리 · 상대가 안 묶였을 때 세울 확률
    public const double BOT_OVER_EDGE = 1.2; // 넘긴 자리가 판 끝에서 이만큼 안이면 넘김
    public const double BOT_OVER_CHANCE = 0.12; // 그 밖에 그냥 넘길 확률
    public const double BOT_ZIP_FROM = 2.2, BOT_ZIP_CHANCE = 0.04; // 뛰어올라 날아가 차기
    public const double BOT_SWING_GAP = 0.2; // 잡기 거리에서 이만큼 안쪽일 때만
    public const double BOT_THROW_FROM = 2.8, BOT_THROW_TO = 6.5, BOT_THROW_CHANCE = 0.12; // 잡을 사람이 멀면 물건을 뽑아 던질 상대 거리·확률
    public const double BOT_LEAD_SEE_MS = 130; // 움직이는 상대 앞을 겨눌 때 보는 지난 시간
    public const double BOT_CREW_ROLL_MS = 600; // 위 확률을 다시 굴리는 간격
}
