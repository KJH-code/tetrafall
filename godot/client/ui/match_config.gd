# 매치 화면 (판 HUD · 카드 고르기 · 판 끝 도장 · 우승 표지) 수치는 전부 여기 (docs/remake/design.md 8절). 색·글자 크기는 paper_config.gd
extends RefCounted

const P := preload("res://ui/paper_config.gd")

# ---------- 판 HUD (1280×720 자리, 화면 배율 k 를 곱함) ----------
const PLATE := {
	"w": 206.0, "h": 72.0, "gap": 14.0, # 아래 사람 칸: 낮고 납작하게 (3인칭 내 몸의 허리 위가 안 가리게 — world/cam_math.gd TP.waist 와 짝)
	"side": 20.0, "bottom": 14.0, # 화면 가장자리에서
	"min_gap": 7.0, # 8명이면 칸 사이를 여기까지 좁힘
	"min_h": 60.0, # 폭이 줄면 높이도 따라 줄지만 이만큼은
	"face": [0.345, 0.275], # 왼쪽 색 칸: 위·아래 폭 (칸 폭 배) — 사선
	"face_px": 128, # 얼굴 그림 크기
	"face_zoom": 1.24, # 얼굴 그림을 색 칸보다 크게 (배)
	"name": 15.0, "pct": 39.0, "ko": 31.0,
	"sticker": 34.0, "sticker_step": 30.0, "sticker_up": 0.86, # 카드 딱지: 크기·간격·칸 위로 나온 몫
	"jolt": 0.22, # 맞은 순간 % 가 커졌다 돌아오는 초
	"jolt_k": 0.38,
}
const PCT_HOT := 110.0 # 이 % 부터 새빨강 (0% 먹색에서 이어짐)
const SLAB := {"w": 74.0, "h": 72.0, "gap": 12.0, "right": 46.0, "above": 52.0, "fs": 36.0, "tilt": [0.045, -0.05], "why": 17.0} # F·R 칸
const SCORE := {"top": 10.0, "fs": 40.0, "name": 17.0, "stamp": 26.0, "max": 4, "swatch": 18.0} # 위 점수 칸: 셋 이상이면 이긴 적 있는 사람만 max 명
const FEED := {"top": 54.0, "right": 14.0, "max": 3, "gap": 7.0, "fs": 17.0, "swatch": 12.0, "in": 26.0}
const COUNT := {"y": 0.27, "fs": 150.0, "go_fs": 120.0, "go_s": 0.7, "pop": 1.5} # 카운트다운·시작 글자
const COMBO := {"x": 0.83, "y": 0.36, "fs": 52.0, "min": 3} # 이어 때린 수: 화면 오른쪽 (가운데 60% 밖), 3타부터
const NOTE_UP := 34.0 # '클릭하면 계속' 이 사람 칸 위로 뜬 만큼 (딱지 위)
const GHOST_CD_MS := 3500.0 # 유령 투하 쿨 (서버 ConfigComic.cs COMIC_GHOST_CD_MS 와 같음)
const RING := {"r": 25.0, "w": 5.0, "ink": 10.0, "dot": 3.0, "dot_ink": 5.0} # 조준점과 대시 쿨

# ---------- 카드 ----------
# 카드마다 바탕색 · 그 카드를 단 내 몸이 되풀이하는 짓 (cards_ui.gd LiveBody: act 이름, every 초) · 카메라 (보는 곳 높이·거리 배·도는 각) · 물건 딱지 각도 · 그림 속 소리 글자와 자리 [x, y (그림 칸 배), 기울기]
const CARD := {
	"fist": {"bg": P.RED, "act": "punch", "every": 1.5, "cam": [0.42, 0.86, 34.0], "prop": [-28.0, 8.0, 0.52], "word": "퍽!", "word_at": [0.82, 0.24, 0.14]},
	"bean": {"bg": P.GREEN, "act": "run", "every": 1.0, "cam": [0.5, 0.86, 48.0], "prop": [-35.0, 6.0, 0.72], "word": "쪼르르", "word_at": [0.75, 0.09, 0.06]},
	"spring": {"bg": P.SKY, "act": "jump", "every": 1.15, "cam": [0.62, 1.12, 30.0], "prop": [-20.0, 8.0], "word": "띠용!", "word_at": [0.8, 0.22, -0.12]},
	"weight": {"bg": P.BLUE, "act": "slow", "every": 2.2, "cam": [0.42, 0.9, 140.0], "prop": [-150.0, 12.0, 1.12], "word": "쿵!", "word_at": [0.82, 0.24, 0.1]},
	"fart": {"bg": P.YELLOW, "act": "dash", "every": 1.4, "cam": [0.44, 0.94, 128.0], "prop": [-150.0, 14.0], "word": "뿌웅!", "word_at": [0.24, 0.36, -0.14]},
	"duck": {"bg": P.SKY, "act": "wave", "every": 2.2, "cam": [0.42, 0.84, 26.0], "prop": [-40.0, 18.0, 0.9], "word": "꽥!", "word_at": [0.83, 0.3, 0.14]},
	"pot": {"bg": P.ORANGE, "act": "bonk", "every": 1.6, "cam": [0.62, 0.82, 26.0], "prop": [14.0, 32.0, 0.92, "bowl"], "word": "텅!", "word_at": [0.83, 0.24, 0.16]},
	"echo": {"bg": P.SHADE, "act": "twice", "every": 2.0, "cam": [0.44, 0.94, 40.0], "prop": [-74.0, 10.0, 0.98], "word": "퍽! 퍽!", "word_at": [0.73, 0.08, 0.05]},
	"magnet": {"bg": P.PINK, "act": "pull", "every": 1.6, "cam": [0.42, 0.86, 34.0], "prop": [-24.0, 18.0], "word": "휙!", "word_at": [0.82, 0.24, -0.1]},
	"balloon": {"bg": P.SKY, "act": "punch", "every": 1.5, "cam": [0.42, 0.86, 36.0], "prop": [0.0, 6.0], "word": "둥실", "word_at": [0.82, 0.24, 0.08]},
	"plant": {"bg": P.GREEN, "act": "taunt", "every": 2.4, "cam": [0.55, 0.96, 116.0], "prop": [-150.0, 8.0], "word": "쨍그랑!", "word_at": [0.76, 0.2, 0.08]},
	"swap": {"bg": P.PINK, "act": "taunt", "every": 2.4, "cam": [0.68, 0.74, 20.0], "prop": [-12.0, 4.0], "word": "바꿔!", "word_at": [0.8, 0.8, -0.1]},
}
const WORD := {"ink": 0.3, "rim": 0.56, "gap": 0.06, "wild": 0.16, "drop": [0.06, 0.1]} # 소리 글자 (글자 크기 배): 먹 테·종이 테 굵기 (지름), 글자 사이, 글자마다 기우는 각, 먹 그림자 자리
const PUNCH := {"ninja": ["찌르기", "반대 찌르기", "올려 차기"], "tank": ["주먹", "어깨 박치기", "방패 올려치기"]} # 카드 그림에서 휘두르는 동작
const PROP_PX := 96 # 물건 딱지 그림 크기
const BOWL_HOLE := 0.44 # 냄비 딱지의 어두운 속: 반지름 (폭 배)
const LIVE_ROOM := 1.35 # 살아 있는 몸 그림의 위쪽·옆 여유 (뛰거나 팔을 들어도 안 잘리게)
const LIVE_HZ := 30.0 # 안 가리킨 카드의 그림을 다시 그리는 빈도 (가리킨 카드는 매 프레임)

const FACE := { # 카드 한 장 (300×420 자리)
	"w": 300.0, "h": 408.0,
	"art": 262.0, # 그림 칸 높이
	"name_y": 246.0, "name_fs": 40.0, "desc_y": 318.0, "desc_fs": 21.0, "word_fs": 42.0, "key_fs": 30.0, "key": 54.0,
	"tilt": [-0.07, 0.025, 0.085], "dy": [14.0, -12.0, 22.0], "gap": 26.0, # 세 장이 꽂힌 기울기·높낮이
	"in_ms": 420.0, "in_step": 90.0, # 날아와 꽂히는 시간·차례
	"hover": 1.07, "hover_up": 18.0,
	"stamp_ms": 170.0, "stamp_from": 3.4, "stamp_px": 128.0,
	"crumple_ms": 260.0, "fall_ms": 620.0, "ball": 74.0,
}
const HAND := {"px": 78.0, "ease": 9.0} # 손가락 커서 크기·따라가는 빠르기

# ---------- 판 끝·고르기 쪽 (round_page.gd) ----------
const PAGE := {
	"full_ms": 12000.0, # 심지가 다 남은 시간 (서버 MATCH_PICK_MS)
	"in_ms": 300.0, "out_ms": 280.0, # 쪽이 밀려 들어오고 나가는 시간
	"title": 58.0, "sub": 20.0,
	"rays": 22, "low_s": 3.0, # 바탕 집중선 수, 남은 시간이 이 아래면 빨강
	"fuse": Vector2(250, 20),
	"net_y": 150.0, # 렉·끊김 알림 자리 (오른쪽 위 폭탄·표지 딱지 아래)
}
const WIN := {"x": 58.0, "y": 420.0, "fs": 76.0, "slot": 58.0, "slot_gap": 12.0, "in_ms": 220.0, "stamp_at": 260.0, "stamp_ms": 130.0, "stamp_from": 3.2} # 승자 도장판

# ---------- 우승 표지 (cover_page.gd) ----------
const COVER := {"in_ms": 320.0, "body": Rect2(420, 60, 640, 660), "title": 92.0, "head": 0.4, "award": [26.0, 22.0, 20.0], "lock_ms": 900.0} # head: 키에서 머리가 차지하는 몫, lock_ms: 뜬 직후 잘못 누르기 막기


# 피해 % 글자색: 먹 → 검붉음 → 빨강
static func pct_color(d: float) -> Color:
	return P.INK.lerp(P.RED, pow(clampf(d / PCT_HOT, 0.0, 1.0), 0.75))
