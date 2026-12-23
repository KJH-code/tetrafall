# 인쇄 만화 화풍 수치 (P1, docs/remake/design.md 4절). core/config.gd 는 만든 파일이라 새 값은 여기에.
# 색은 ui/paper_config.gd (U1) 와 글자까지 같게 (docs/remake/interfaces.md 5절). px 는 전부 화면 높이 720 기준 (셰이더가 높이 비율로 키움).
# 셰이더 전역 값 (project.godot [shader_globals] pr_*) 은 globals() 와 같아야 함 — 테스트 tests/comic/test_print.gd
extends RefCounted

const INK := Color("0e0a1a")
const PAPER := Color("fffdf5")
const MINE := Color("fff3b0")
const RED := Color("e5402f")
const ORANGE := Color("f28a1e")
const YELLOW := Color("ffd400")
const GREEN := Color("3fae5a")
const SKY := Color("27b3d6")
const BLUE := Color("2f5fd0")
const PINK := Color("d6336c")
const SHADE := Color("3b2f7a") # 그늘 색 (바탕색에 곱함)
const SKIN := Color("f0b48a")

# 조각 색 (0xRRGGBB, C.SHAPE_COLORS 와 같은 모양)
const PIECE := {"I": 0x27b3d6, "O": 0xf6c21c, "T": 0xd6336c, "S": 0x3fae5a, "Z": 0xe5402f, "L": 0xf28a1e, "J": 0x2f5fd0}
const CONCRETE := 0xd8cfba # 모양 없는 칸 (지형) 색

# 망점: px 점 간격 · surf 면에 붙은 점은 간격을 이만큼 더 (사이사이 자라는 점 때문에 더 잘아 보여서) · r 점 반지름 계수 (간격 = 1, 반지름 = r × √밝기) · aa 점 가장자리 부드러움 (간격 = 1) · min_h 작은 화면 (초상) 도 이 높이로 봐서 점이 뭉개지지 않게
#   hard 이 밝기 사이에서 또렷하게 다 밝음 · soft 망점 한 점의 밝기 · v_gain 밝기 배율 · v_min 가장 어두운 곳에도 남는 점
#   fade 이 거리 (칸, 시야각 65° 기준) 사이에서 점이 같은 밝기의 평평한 색으로 바뀜
const DOT := {"px": 6.5, "surf": 1.2, "r": 0.62, "aa": 0.09, "min_h": 480.0, "hard": [0.42, 0.46], "soft": 0.85, "v_gain": 1.1, "v_min": 0.17, "fade": [10.0, 22.0]}
const FADE_FOV := 65.0

# 먹선 굵기 (px) 와 멀리서 줄어드는 바닥 값. 줄기 시작·끝 거리는 WC.OUTLINE_FAR (전역 g3_outline_far)
const INK_PX := {"default": 2.0, "person": 3.2, "piece": 2.8, "stack": 2.0, "prop": 1.8, "city": 1.2}
const INK_MIN := {"default": 1.0, "person": 2.0}

# 판에서 읽히게 (V1): 어느 쪽을 보든 사람·블록이 도시보다 또렷하고, 역광에서도 제 색이 남게
#   shade·v_min·graze 는 셰이더 상수 (shaders/print_dots.gdshaderinc PR_SHADE·PR_V_MIN·PR_GRAZE) 와 같은 값 — 테스트 tests/comic/test_read.gd
#   shade 그늘 색 (SHADE) 을 이만큼 밝게 · 그다음 흰 쪽으로 · v_min 가장 어두운 곳에도 남는 밝은 점 (DOT.v_min 보다 큰 쪽을 씀) = 그늘 점이 덮는 넓이의 상한 · graze 면이 눈과 이루는 각 (sin) 이 이 사이에서 점 → 평평한 색
#   rim 사람 먹선 바깥의 종이색 테 [px, 멀어도 이만큼 (px), 몸 뒤로 미는 양 (칸 — 팔과 몸통 사이엔 안 생기게)], 그래픽 낮춤이면 끔
#   min_edge·min_hue·max_city·tall: tools/read_shot.gd 사진 기준 — 사람 둘레와 배경의 밝기 차, 몸 색과 배경의 색 차, 도시 점 대비 ÷ 판 안 물건 점 대비 · tall 내 키 ÷ 화면 높이 [적어도, 많아야]
const READ := {"shade": Vector2(1.6, 0.15), "v_min": 0.3, "graze": Vector2(0.2, 0.55), "rim": [1.8, 1.3, 0.45], "min_edge": 0.3, "min_hue": 0.4, "max_city": 0.5, "tall": [0.22, 0.3]}

# 해 (게임 좌표, 해가 있는 쪽): 앞면 (−y) 은 다 밝음, 왼면 (−x) 은 중간 망점, 나머지 두 면은 어두운 망점
const SUN_DIR := [-0.31, -0.62, 0.72]
const SUN_BIAS := 0.08
const SUN_NORMAL_BIAS := 2.2
const SUN_BLUR := 0.6
const SHADOW_MAP := {"pc": 2048, "web": 1024}

# 하늘: 노랑 바탕 + 위로 갈수록 커지는 주황 점. px 점 간격 · r 점 반지름 (간격 = 1) 이 이 높이 (고도각 sin × gain) 사이에서 커짐
const SKY_LOOK := {"base": Color("ffd84a"), "dot": Color("ff8a2b"), "px": 13.0, "gain": 1.6, "h": [0.02, 0.95], "r": 0.78, "aa": 0.05}

# 블록 칸: size 상자 한 변 · panel 안쪽 판 자리 (칸 가장자리에서) · top/side 안쪽 판이 흰 쪽으로 밝아지는 양 · side_k 옆면 바탕색 배율
#   panel_px 안쪽 판 테 · panel_a 그 진하기 · cell_px 칸이 화면에서 이 크기 (px) 사이일 때 안쪽 판 테가 나타남 (먼 칸은 지저분해지지 않게)
const BLOCK := {"size": 0.985, "panel": 0.16, "top": 0.2, "side": 0.12, "side_k": 0.96, "panel_px": 1.3, "panel_a": 0.75, "cell_px": [16.0, 40.0]}

# 바닥 타일 (테마 없는 판 = 옥상): 두 칸 색 (선형 아님) · 칸 줄 색·진하기·굵기 (px) · 옆면 색 · dots 망점 세기
const FLOOR := {"a": 0xe8dcc6, "b": 0xddcfb8, "line": 0x6b5a7a, "line_a": 0.55, "line_px": 1.6, "rim": 0xb5482f, "dots": 0.95}

# 착지 신호: fill 남은 시간 (ms) → 덮는 비율 (사이는 곧게) · px 점 간격 · blink 마지막 이 ms 동안 먹 테가 깜빡임 · blink_ms 한 번 켜짐/꺼짐
#   rim_w 먹 테 폭 (칸) · rim_blink 깜빡일 때 폭 · mine 내가 조종하는 블록 자리의 덮는 비율 · warn_* 내 머리 위 '위!' 말풍선 (높이·크기·테 = 칸, 그리는 순서)
const LAND := {"fill": [[4000.0, 0.15], [2000.0, 0.3], [1000.0, 0.6], [300.0, 0.95], [0.0, 1.0]], "px": 10.0, "blink": 600.0, "blink_ms": 100.0,
	"rim_w": 0.05, "rim_blink": 0.13, "alpha": 0.95, "mine": 0.6,
	"warn_up": 2.5, "warn_text": "위!", "warn_size": Vector2(0.95, 0.62), "warn_ink": 0.06, "warn_font": 96, "warn_order": 20}

# 후처리: mis 색 어긋남 (px, 가운데 mid 배 ~ 가장자리로 갈수록 edge 배 더) · grain 종이 알갱이 세기 · grain_px 알갱이 크기 · web 웹에서도 켤지 (느리면 여기만 끔)
const POST := {"mis": 2.6, "mid": 0.35, "edge": 1.8, "grain": 0.04, "grain_px": 1.5, "web": true, "layer": -8}


# 셰이더 전역 값 (이름 → 값)
static func globals() -> Dictionary:
	var s := Vector3(SHADE.r, SHADE.g, SHADE.b)
	var l := Color(1.0 - SHADE.r, 1.0 - SHADE.g, 1.0 - SHADE.b).linear_to_srgb() # 빛 몫 = (1 − 그늘 색), 두 장을 겹쳐 찍은 밝기
	return {
		"pr_shade": s,
		"pr_lit": s + Vector3(l.r, l.g, l.b),
		"pr_dot": Vector4(DOT.px, DOT.r * sqrt(DOT.v_gain), DOT.aa, DOT.min_h),
		"pr_tone": Vector4(DOT.hard[0], DOT.hard[1], DOT.soft, DOT.v_min / DOT.v_gain),
		"pr_fade": Vector4(DOT.fade[0], DOT.fade[1], tan(deg_to_rad(FADE_FOV / 2.0)), DOT.surf),
	}
