# 말칸 (인쇄 만화 UI) 수치는 전부 여기 (docs/remake/design.md 8절, interfaces.md 5절). 색은 core/print_config.gd 와 글자까지 같게
extends RefCounted

const INK := Color("0e0a1a")
const PAPER := Color("fffdf5")
const MINE := Color("fff3b0") # 내 것
const RED := Color("e5402f")
const ORANGE := Color("f28a1e")
const YELLOW := Color("ffd400") # 주 버튼 (한 화면에 하나)
const GREEN := Color("3fae5a")
const SKY := Color("27b3d6")
const BLUE := Color("2f5fd0")
const PINK := Color("d6336c")
const SHADE := Color("3b2f7a")
const SKIN := Color("f0b48a")
const GREY := Color("dcd6c8") # 못 누름·준비 중 바탕
const INK_SOFT := Color("6a6273") # 흐린 글 (종이 위에서 대비 4.5 넘음)

# 글자 크기: Black Han Sans 40·28·22·17, Noto Sans KR 15 이상. 작은 창 (배율 < 1) 에서도 FS_MIN 아래로 안 줄임
const FS_XL := 40
const FS_L := 28
const FS_M := 22
const FS_S := 17
const FS_BODY := 15
const FS_MIN := 13

# 화면 배치 배율: 1280×720 기준 자리 × fit(화면)
const BASE := Vector2(1280, 720)
const FIT_MIN := 0.7
const FIT_MAX := 1.25

# 말칸 [테 굵기, 그림자] — 큰 칸·보통·작은 칸
const BIG := [5.0, Vector2(8, 9)]
const MID := [4.0, Vector2(6, 7)]
const SMALL := [3.0, Vector2(3, 4)]
const JITTER := 4.0 # 꼭짓점 어긋남 (px, 이 안)
const JITTER_K := 0.055 # 작은 칸은 짧은 변 × 이만큼까지
const JITTER_MIN := 0.8
const PRESS := Vector2(4, 5) # 누르면 그림자 없이 이만큼 내려앉음

# 종류: [바탕, 테, 글자, 그림자 있나]
const KINDS := {
	"pane": [PAPER, INK, INK, true],
	"mine": [MINE, INK, INK, true],
	"go": [YELLOW, INK, INK, true],
	"danger": [RED, INK, PAPER, true],
	"on": [INK, INK, PAPER, false], # 고른 칸 (자동·보통 …) — 노랑은 주 버튼 하나만
	"off": [GREY, INK_SOFT, INK_SOFT, false],
	"dup": [PAPER, RED, RED, false], # 겹친 키
	"note": [MINE, INK, INK, false], # 해설 칸
	"flat": [PAPER, INK, INK, false],
	"stamp": [Color(1, 1, 1, 0), RED, RED, false],
}
# 버튼 종류 → 말칸 종류 (예전 이름 그대로 부르는 곳)
const BUTTONS := {"ghost": "pane", "big": "pane", "go": "go", "leave": "pane", "armed": "danger", "dup": "dup", "on": "on"}
const HOVER := {"pane": MINE, "mine": YELLOW, "go": Color("ffe45c"), "danger": Color("f2604f"), "on": SHADE, "dup": MINE}

# 망점: [칸 간격, 가장 작은 반지름, 가장 큰 반지름] (px)
const DOTS := [8.0, 0.8, 3.4]
const DOT_TEX := 32 # 부드러운 점 그림 크기
const FEATHER := 1.25 # 먹 테 가장자리 부드러운 폭 (고도 polyline antialiased 와 같은 값)
const MITER_MAX := 3.0 # 꼭짓점이 테 폭의 이 배보다 길게 튀어나오면 (아주 뾰족) 고도 polyline 으로 그림
const TONE_PX := 8 # 창 뒤 덮는 먹 망점 무늬 [간격, 반지름]
const TONE_R := 2.3

# 로고 글자마다 색·기울기·위아래 (기준 그림 mock/ui.gd logo)
const LOGO := "TETRAFALL"
const LOGO_COLORS := [RED, ORANGE, Color("f6c21c"), GREEN, SKY, BLUE, PINK, RED, ORANGE]
const LOGO_TILT := [-0.05, 0.04, -0.03, 0.05, -0.04, 0.03, -0.05, 0.02, 0.09]
const LOGO_DY := [0.0, -6.0, 4.0, -4.0, 5.0, -5.0, 2.0, 6.0, 22.0] # 글자 138px 기준
const LOGO_FS := 138.0
const LOGO_GAP := 0.035 # 글자 사이 (글자 크기 배)
const LOGO_INK := 26.0 # 먹 외곽선·흰 외곽선·그림자 (138px 기준)
const LOGO_WHITE := 9.0
const LOGO_SHADOW := Vector2(8, 9)

# 도장
const STAMP_TILT := -0.055
const STAMP_W := 4.0
const STAMP_SPECKS := 26 # 잉크가 덜 묻은 자리 수
const STAMP_PAD := Vector2(14, 5)

# 메뉴 (1280×720 자리): 로고, 버튼 [x, y, 폭, 높이, 글자], 오른쪽 위 회차 표, 이름 칸
const MENU_LOGO := Vector2(62, 34)
const MENU_BTNS := {
	"create": [70, 236, 330, 74, 40], "code": [77, 328, 266, 58, 28], "list": [84, 404, 290, 58, 28],
	"practice": [91, 480, 266, 58, 28], "settings": [98, 556, 290, 58, 28]}
const MENU_TAG := Rect2(1094, 14, 162, 86)
const MENU_NICK := Rect2(944, 640, 304, 54)
const MENU_MSG := Vector2(70, 648)
const MENU_CODE := Rect2(424, 312, 380, 92) # '코드로 들어가기' 말풍선
const MENU_LIST := Rect2(424, 372, 500, 330) # '공개 방' 말풍선
const MENU_ROW_H := 66.0 # 방 한 줄 + 사이
const MENU_LIST_HEAD := 62.0 # 말풍선 제목 줄 + 안쪽 여백
const TAIL := [26.0, 24.0] # 말풍선 꼬리 [길이, 폭]

# 대기실 (오른쪽 한 쪽, 1280×720 자리 — 쪽 왼쪽 위 기준)
const LOBBY_W := 540.0
const LOBBY_H := 680.0
const LOBBY_RIGHT := 24.0
const LOBBY_CODE := Rect2(0, 4, 196, 60)
const LOBBY_TOOLS := Rect2(214, 0, 326, 66)
const LOBBY_CELLS := Rect2(0, 80, 540, 380) # 캐릭터 네 칸 (두 줄)
const LOBBY_SKILL_GAP := 8.0 # 기술 줄 사이 (빈 줄의 글자 크기)
const LOBBY_SKILL := Rect2(0, 80, 540, 500) # 기술 설명 종이 (캐릭터 칸·이름 줄·방장 줄을 덮음 — 건축가 네 줄이 스크롤 없이)
const LOBBY_SKILL_BTN := Vector2(92, 28) # 고른 칸 맨 아래 띠 오른쪽의 "기술 설명"·"꾸미기" (두 줄)
const LOBBY_STRIP := {"h": 60.0, "gap": 4.0, "pad": 12.0, "tuck": 8.0} # 고른 칸 맨 아래 띠 (이름표 + 버튼): 높이·두 버튼 사이·칸 끝에서 띄움·몸 자리가 띠 뒤로 들어간 만큼 — 몸은 띠 위에 온전히 섬
const LOBBY_ME := Rect2(0, 476, 540, 38)
const LOBBY_ROOM := Rect2(0, 522, 540, 50) # 종이 한 장, 칸은 안쪽 LOBBY_ROOM_PAD
const LOBBY_ROOM_PAD := Vector2(12, 8)
const LOBBY_NOTE := Rect2(0, 588, 176, 84)
const LOBBY_START := Rect2(190, 584, 350, 88)
const LOBBY_PICK := [0.64, 0.10] # 고른 칸 폭 (쪽 폭 배), 칸 사이 사선이 기운 만큼
const LOBBY_ROWS := [0.72, 0.53] # 고른 칸이 있는 줄의 높이 (네 칸 높이 배), 다른 줄에서 왼쪽 칸 폭 (쪽 폭 배)
const LOBBY_SIDE := 0.78 # 고른 칸 옆 높은 칸의 초상 크기 (자리 높이 배) — 고른 몸이 가장 크게 보이게
const LOBBY_GUTTER := 12.0
const LOBBY_LIST := Vector2(24, 24) # 플레이어 판 자리 (방장)
const PLAYABLE := ["ninja", "tank", "builder", "hook"] # 고를 수 있는 캐릭터 (대기실 칸 차례: 왼쪽 위·오른쪽 위·왼쪽 아래·오른쪽 아래)
const CHAR_FALLBACK := "ninja"
const CHAR_ART_PX := 256 # 칸 초상 크기

# 설정 창
const SET_W := 620.0
const SCROLL_INSET := Vector2i(12, 4) # 스크롤 칸 안 오른쪽·위아래 여백
const SCROLL_W := 8.0 # 스크롤 막대 폭
const SET_LABEL_W := 124.0
const SET_KICK_NAME_W := 100.0 # 설정 창 '내보내기' 줄: 이름 폭 · 버튼 폭
const SET_KICK_BTN_W := 92.0

# 하늘 (paper_sky.gdshader — roof_stage.gd 가 없을 때)
const SKY_BASE := Color("ffd84a")
const SKY_DOT := Color("ff8a2b")
const SKY_CITY := Color("5a4a9c")
const SKY_CITY2 := Color("b5677a")
const SKY_WIN := Color("f3d57a")
const SKY_FLOOR := Color("f4ebe0")
const SKY_LINE := Color("cdbfc9")

# 화면 전환 (만화 칸 가르기): 칸 수·사선 기울기 (화면 높이 배)·칸 사이 흰 틈
const WIPE := {"short": [3, [YELLOW, PAPER, ORANGE]], "big": [4, [RED, YELLOW, SKY, PAPER]]}
const WIPE_SLANT := 0.22
const WIPE_WAIT_MS := 2500.0 # 다 덮은 채 판이 지어지길 기다리는 상한
const WIPE_GUTTER := 14.0
const WIPE_INK := 8.0


# 화면 크기 → 배치 배율 (기준 자리에 곱함)
static func fit(view: Vector2) -> float:
	return clampf(minf(view.x / BASE.x, view.y / BASE.y), FIT_MIN, FIT_MAX)


# 글자 크기 × 배율 (FS_MIN 아래로 안 감)
static func fs(size: float, k: float) -> int:
	return maxi(FS_MIN, roundi(size * k))


static func at(r: Rect2, k: float) -> Rect2:
	return Rect2(r.position * k, r.size * k)
