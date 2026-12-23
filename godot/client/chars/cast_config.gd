# 닌자·탱크 새 몸 수치 (B1, docs/remake/design.md 5절). 길이는 몸 단위 (SHAPE.scale 을 곱하면 m), 각은 도, 시간은 초.
# 좌표 = 게임 몸 좌표: 앞 +x, 왼쪽 +y, 위 +z. [오른쪽, 왼쪽] 순서
extends RefCounted

const PR := preload("res://core/print_config.gd")

const CHARS := ["ninja", "tank"]
const BUCKET_PLAYER_COLOR := true # 탱크 양동이도 플레이어 색 (2026-12-23 재혁)

# 색 (정점 색). player = 플레이어 색 그대로, dark = 플레이어 색에 PLAYER_DARK 를 곱한 어두운 톤 (목도리·망토·옷깃)
const PLAYER_DARK := Color(0.56, 0.42, 0.66)
const COL := {
	"skin": PR.SKIN, "white": PR.PAPER, "ink": Color("15101f"), "navy": Color("2b3570"), "navy2": Color("1d2450"), "slip": PR.BLUE,
	"tin": Color("b4c1c8"), "tin2": Color("8d9ba6"), "boot": Color("f6c21c"), "boot2": Color("d99a12"), "pants": Color("5a4a86"),
	"red": PR.RED, "orange": PR.ORANGE, "yellow": PR.YELLOW, "green": PR.GREEN, "sky": PR.SKY, "blue": PR.BLUE, "pink": PR.PINK,
	"brass": Color("d9b13b"), "wood": Color("a8703a"), "iron": Color("3f3a55"), "leaf": Color("3fae5a"), "clay": Color("c8623a"), "mouth": Color("6e1430"), "tongue": Color("f0708a"),
}

# 체형. hip·torso … 관절 사이 길이, *R 굵기, seg_defs (ragdoll.gd) 가 쓰는 이름은 예전 FIGURE_BODIES 와 같게
const SHAPE := {
	"ninja": {
		"scale": 1.13, "foot": 0.095, "shin": 0.27, "thigh": 0.275, "hipY": 0.11, "waistUp": 0.04, "torso": 0.4, "shoulderZ": 0.33, "shoulderY": 0.225,
		"upper": 0.245, "lower": 0.225, "hand": 0.13, "head": 0.6, "headZ": 0.29, "headR": [0.31, 0.3, 0.32],
		"armR": 0.082, "foreR": 0.07, "legR": 0.112, "waistR": 0.17, "chestR": 0.24, "headW": 0.6, "depth": 0.75, "hunch": 0.18, "spread": 0.3, "bend": 0.3,
	},
	"tank": {
		"scale": 1.12, "foot": 0.115, "shin": 0.17, "thigh": 0.17, "hipY": 0.2, "waistUp": 0.0, "torso": 0.74, "shoulderZ": 0.55, "shoulderY": 0.47,
		"upper": 0.26, "lower": 0.24, "hand": 0.16, "head": 0.6, "headZ": 0.19, "headR": [0.265, 0.275, 0.235],
		"armR": 0.115, "foreR": 0.1, "legR": 0.15, "waistR": 0.4, "chestR": 0.47, "headW": 0.7, "depth": 1.0, "hunch": 0.0, "spread": 0.4, "bend": 0.2,
	},
}

# 눈: [앞, 옆, 위] 머리 노드 기준 자리 · r 흰자 · pupil 눈동자 (흰자 배율) · uneven 왼눈 배율 (일부러 어긋나게)
const EYE := {
	"ninja": {"at": [0.265, 0.12, 0.345], "r": 0.112, "pupil": 0.46, "uneven": 1.1},
	"tank": {"at": [0.335, 0.125, 0.42], "r": 0.118, "pupil": 0.44, "uneven": 0.9},
}

# 동작
const STRIKE_HOLD_S := 0.09 # 타격 자세를 붙드는 시간 (기준 83ms 에 한 프레임 반올림 여유)
const SMEAR_S := 0.034 # 주먹 1.5배·팔 1.25배인 시간 (두 프레임)
const LEG_STRETCH := 1.22 # 차기에서 다리가 늘어나는 한계 (땅에 디딘 발은 안 늘림 — 골반이 내려감)
# 칸 무리별 스프링 [빠르기 /초, 감쇠비]
const SPRING := {"pel": [24.0, 0.62], "pr": [22.0, 0.7], "ch": [20.0, 0.62], "hd": [16.0, 0.5], "hR": [19.0, 0.52], "hL": [18.0, 0.52], "eR": [16.0, 0.9], "eL": [16.0, 0.9],
	"fR": [26.0, 0.9], "fL": [26.0, 0.9], "tR": [26.0, 0.9], "tL": [26.0, 0.9], "rig": [18.0, 1.0], "sh": [17.0, 0.55], "sz": [40.0, 0.8], "st": [40.0, 1.0], "sq": [30.0, 0.4]}
const WALK_BLEND := 14.0 # 걷기 발로 섞이는 빠르기 (/초)
const FLIP_S := 0.42 # 2단 점프 공중제비
const TOE := {"ninja": [0.17, 0.09], "tank": [0.2, 0.1]} # 발목에서 앞꿈치·뒤꿈치까지 (뒤꿈치를 들 때 돌아가는 점)
# 멈칫 (ConfigComic.cs COMIC_STOP_MS 와 같은 값)
const STOP_MS := {"light": 60.0, "single": 100.0, "launch": 150.0}
const HIT_WHITE_MS := 50.0 # 맞은 몸이 하얀 시간
const FLY_MIN_SPEED := 4.0 # launch 이벤트 없이도 경직 중 이 속도 (m/s) 로 떠 있으면 날아가는 자세
const FLAT_SPEED := 4.5 # 이보다 빨리 날다 옆 속도가 죽으면 벽에 납작
const SCARED_ETA_MS := 700.0 # 머리 위 블록이 이만큼 남으면 겁먹음
const RAG_GROUND_SNAP := 0.72 # 땅에 떨어진 몸: 열쇠 자세 몫 (나머지는 래그돌)
const RAG_GROUND_MOTOR := 0.5
const ECHO_S := 0.34 # 메아리 그림자가 보이는 시간
