# 네 캐릭터 새 몸 수치 (B1, docs/remake/design.md 5절 · design-2.md '두 몸'). 길이는 몸 단위 (SHAPE.scale 을 곱하면 m), 각은 도, 시간은 초.
# 좌표 = 게임 몸 좌표: 앞 +x, 왼쪽 +y, 위 +z. [오른쪽, 왼쪽] 순서
extends RefCounted

const PR := preload("res://core/print_config.gd")

const CHARS := ["ninja", "tank", "builder", "hook"]
const BUCKET_PLAYER_COLOR := true # 탱크 양동이도 플레이어 색 (2026-12-23 재혁)

# 색 (정점 색). player = 플레이어 색 그대로, dark = 플레이어 색에 PLAYER_DARK 를 곱한 어두운 톤 (목도리·망토·옷깃)
const PLAYER_DARK := Color(0.56, 0.42, 0.66)
const COL := {
	"skin": PR.SKIN, "white": PR.PAPER, "ink": Color("15101f"), "navy": Color("2b3570"), "navy2": Color("1d2450"), "slip": PR.BLUE,
	"tin": Color("b4c1c8"), "tin2": Color("8d9ba6"), "boot": Color("f6c21c"), "boot2": Color("d99a12"), "pants": Color("5a4a86"),
	"red": PR.RED, "orange": PR.ORANGE, "yellow": PR.YELLOW, "green": PR.GREEN, "sky": PR.SKY, "blue": PR.BLUE, "pink": PR.PINK,
	"hard": Color("f2c230"), "hard2": Color("cf9a1c"), "vest": Color("f07a2a"), "glow": Color("f6ef9a"), "vestin": Color("b9bcc6"), "jeans": Color("4a5f8a"), "work": Color("a8794a"), "work2": Color("6d4a33"), "stache": Color("2a2440"),
	"news": Color("e9e1cd"), "robe": Color("6fb0a8"), "robe2": Color("f3e7d2"), "cup": Color("d8483a"), "cup2": Color("8f2430"), "stick": Color("c89a5c"), "rope": Color("f08aa8"),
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
	"builder": { # 넓은 역삼각형: 어깨 = 닌자의 1.35배, 짧고 굵은 다리 (키의 28%), 넓고 납작한 머리
		"scale": 1.13, "foot": 0.11, "shin": 0.185, "thigh": 0.2, "hipY": 0.145, "waistUp": 0.02, "torso": 0.52, "shoulderZ": 0.4, "shoulderY": 0.304,
		"upper": 0.25, "lower": 0.225, "hand": 0.15, "head": 0.62, "headZ": 0.24, "headR": [0.3, 0.335, 0.265],
		"armR": 0.1, "foreR": 0.088, "legR": 0.135, "waistR": 0.23, "chestR": 0.34, "headW": 0.7, "depth": 0.85, "hunch": 0.05, "spread": 0.35, "bend": 0.3,
	},
	"hook": { # 마르고 길쭉: 어깨 = 닌자의 0.95배, 가운이 무릎까지 퍼짐
		"scale": 1.13, "foot": 0.08, "shin": 0.265, "thigh": 0.275, "hipY": 0.095, "waistUp": 0.03, "torso": 0.4, "shoulderZ": 0.33, "shoulderY": 0.214,
		"upper": 0.25, "lower": 0.24, "hand": 0.125, "head": 0.54, "headZ": 0.26, "headR": [0.265, 0.25, 0.285],
		"armR": 0.08, "foreR": 0.065, "legR": 0.08, "waistR": 0.16, "chestR": 0.22, "headW": 0.55, "depth": 0.7, "hunch": 0.2, "spread": 0.28, "bend": 0.3,
	},
}

# 오른손에 쥔 무기의 각 (손 기준, 도 [x, y, z] — cast.gd _quat): 밑 자세에서 자루가 어깨 바깥 위로, 머리·얼굴을 안 가리게
const HOLD := {"builder": Vector3(-140, -37, -82), "hook": Vector3(157, -8, -95)}
# 눈: [앞, 옆, 위] 머리 노드 기준 자리 · r 흰자 · pupil 눈동자 (흰자 배율) · uneven 왼눈 배율 (일부러 어긋나게) · right 오른눈 배율 · back 오른눈을 안으로 (안대 밑) · lid 눈꺼풀 색 · shut 감은 눈 [색, 굵기]
const EYE := {
	"ninja": {"at": [0.265, 0.12, 0.345], "r": 0.112, "pupil": 0.46, "uneven": 1.1, "lid": "player", "shut": ["ink", 0.012]},
	"tank": {"at": [0.335, 0.125, 0.42], "r": 0.118, "pupil": 0.44, "uneven": 0.9, "lid": "player" if BUCKET_PLAYER_COLOR else "red", "shut": ["white", 0.022]}, # 검은 눈구멍 위에선 흰 줄
	"builder": {"at": [0.262, 0.122, 0.275], "r": 0.1, "pupil": 0.46, "uneven": 1.08, "lid": "skin", "shut": ["ink", 0.014]},
	"hook": {"at": [0.225, 0.108, 0.3], "r": 0.11, "pupil": 0.44, "uneven": 1.12, "right": 0.62, "back": 0.03, "lid": "skin", "shut": ["ink", 0.013]}, # 오른눈은 안대 밑 콩알 눈
}

# 동작
const STRIKE_HOLD_S := 0.09 # 타격 자세를 붙드는 시간 (기준 83ms 에 한 프레임 반올림 여유)
const SMEAR_S := 0.034 # 주먹 1.5배·팔 1.25배인 시간 (두 프레임)
const LEG_STRETCH := 1.22 # 차기에서 다리가 늘어나는 한계 (땅에 디딘 발은 안 늘림 — 골반이 내려감)
# 칸 무리별 스프링 [빠르기 /초, 감쇠비]
const SPRING := {"pel": [24.0, 0.62], "pr": [22.0, 0.7], "ch": [20.0, 0.62], "hd": [16.0, 0.5], "hR": [19.0, 0.52], "hL": [18.0, 0.52], "eR": [16.0, 0.9], "eL": [16.0, 0.9],
	"fR": [26.0, 0.9], "fL": [26.0, 0.9], "tR": [26.0, 0.9], "tL": [26.0, 0.9], "rig": [18.0, 1.0], "sh": [17.0, 0.55], "sz": [40.0, 0.8], "st": [40.0, 1.0], "sq": [30.0, 0.4], "g2": [30.0, 1.0]}
const WALK_BLEND := 14.0 # 걷기 발로 섞이는 빠르기 (/초)
const FLIP_S := 0.42 # 2단 점프 공중제비
const TOE := {"ninja": [0.17, 0.09], "tank": [0.2, 0.1], "builder": [0.19, 0.1], "hook": [0.17, 0.09]} # 발목에서 앞꿈치·뒤꿈치까지 (뒤꿈치를 들 때 돌아가는 점)
# 누른 프레임의 준비 자세: 기술 [땅 F, 공중 F, R]
const PRESS := {"ninja": ["ninjaDash", "ninjaDash", "ninjaSeal"], "tank": ["tankCharge", "tankCharge", "tankSlam"], "builder": ["builderWall", "builderPad", "builderHouse"], "hook": ["hookThrow", "hookThrow", "hookSwing"]}
const PRESS_WIND_S := 0.12 # 서버 예고가 없는 기술의 준비 자세로 들어가는 시간 (확인이 오면 바로 타격)
# 기술 동작의 표정 [준비·타격, 따라감] — 없으면 노려봄
const ACT_FACE := {"builderHouse": ["glare", "win"], "hookOver": ["glare", "fly"], "hookFling": ["glare", "hit"], "hookZip": ["scared", "scared"], "hookKick": ["glare", "win"]}
# 든 무기: grip 왼손이 쥐는 자리 (자루 길이 방향) · smear 타격 순간 손 크기를 따라 커지는 몫
const WEAPON := {"builder": {"grip": 0.2, "smear": 0.6}, "hook": {"grip": 0.19, "smear": 0.6}}
# 모자·콧수염·안대·컵 (맞으면 뜨고 곤두서고 돌아감): 스프링 [빠르기 제곱, 감쇠] · cap 뜨는 높이 [맞음, 날아감] · stache 곤두서는 각 · patch 왼눈으로 넘어가는 각 · cup 장전 크기
const PART := {"spring": [420.0, 17.0], "cap": [0.09, 0.17], "stache": 1.15, "bob": 0.5, "patch": 0.8, "cup": 1.25, "cheek": 0.07}
# 빙글빙글 (ConfigCrew.cs SWING_*): 도는 빠르기 (rad/s) · 반지름·높이 (칸) · in 자세로 들어가는 시간 (초) · out 붙들린 몸을 바깥으로 미는 거리 (몸 단위) · step 발 구르기 (/초)
const RING := {"rate": 1.5 * TAU / 0.9, "r": 1.5, "lift": 0.6, "in": 0.07, "out": 0.62, "step": 5.5}
# 멈칫 (ConfigComic.cs COMIC_STOP_MS 와 같은 값)
const STOP_MS := {"light": 60.0, "single": 100.0, "launch": 150.0}
const HIT_WHITE_MS := 50.0 # 맞은 몸이 하얀 시간
const HIT_WHITE_FIRST := Vector2(3.0, 5.0) # 1인칭에선 이 거리 (칸) [이보다 가까우면 테두리만, 이보다 멀면 온몸]
const FLY_MIN_SPEED := 4.0 # launch 이벤트 없이도 경직 중 이 속도 (m/s) 로 떠 있으면 날아가는 자세
const MAX_DROP := 0.17 # 디딘 발에 맞춰 골반을 내리는 한도 — 그보다 멀면 다리를 늘임 (무릎 꿇는 모양 막기)
const FLAT_SPEED := 4.5 # 이보다 빨리 날다 옆 속도가 죽으면 벽에 납작
const SCARED_ETA_MS := 700.0 # 머리 위 블록이 이만큼 남으면 겁먹음
const SCARED_FAC := [5.6, 1.6] # 쓰러질 집 앞면에서 이만큼 [앞, 옆] 안이면 겁먹음 (칸)
# 굳은 동상·전철 앞유리에 붙은 몸 (world/bodies.gd): gray 돌 색 · flat 두께 · glass 유리에서 나온 거리 · at 발 높이 (m) · side 여럿이면 옆으로 (칸)
const STONE := {"gray": Color("a7a3ad"), "flat": 0.12, "glass": 0.1, "at": 0.85, "side": 0.62, "sunk": 0.72, "hit_ms": 140.0} # sunk 시멘트 위로 이만큼은 늘 나와 있게 잠김 (m)
const RAG_GROUND_SNAP := 0.72 # 땅에 떨어진 몸: 열쇠 자세 몫 (나머지는 래그돌)
const RAG_GROUND_MOTOR := 0.5
const ECHO_S := 0.34 # 메아리 그림자가 보이는 시간
const ECHO_CUT := Vector2(0.9, 1.6) # 메아리 그림자의 가까운 몸 깎기 (칸): [다 버림, 다 그림]. 무늬 없는 먹색이라 다른 몸 (G3K.NEAR_CUT) 보다 멀리서부터 — 1인칭에서 코앞에 서면 화면이 새까매지던 것
# 1인칭 (viewmodel.gd): 카메라를 가슴 가운데 앞 cam [앞으로, 위로] 에 둠 (몸 단위) — 어깨는 화면 밖, 손은 fwd 만큼 더 앞으로 뻗고 팔은 그만큼 늘어남.
# rest = 쉬는 손을 옮기는 양 [오른손, 왼손] · hide = 이보다 뒤 (카메라 앞 거리) 로 뺀 팔은 안 그림 · shield 뚜껑 크기 · kick = 이만큼 앞·위로 나간 발만 보임 · bob = 걸을 때 출렁
const VM := {
	"ninja": {"cam": [0.06, 0.2], "scale": 0.6, "fwd": 0.46, "rest": [[0.12, -0.08, -0.02], [-0.02, 0.18, -0.05]], "hide": 0.24, "shield": 1.0, "kick": [0.3, 0.12], "bob": 0.02},
	"tank": {"cam": [0.06, 0.3], "scale": 0.5, "fwd": 0.62, "rest": [[0.1, 0.16, -0.03], [0.0, 0.14, -0.06]], "hide": 0.3, "shield": 0.72, "kick": [0.4, 0.12], "bob": 0.028},
	"builder": {"cam": [0.06, 0.27], "scale": 0.55, "fwd": 0.5, "rest": [[0.06, -0.02, -0.1], [0.34, -0.08, 0.12]], "sh": [26, -44, 60], "weapon": 0.8, "near": 0.78, "high": 0.06, "low": -0.13, "turn": 0.25, "hide": 0.26, "shield": 1.0, "kick": [0.3, 0.12], "bob": 0.026},
	"hook": {"cam": [0.06, 0.2], "scale": 0.6, "fwd": 0.46, "rest": [[0.04, -0.06, -0.08], [0.06, 0.24, -0.06]], "sh": [10, -40, 0], "weapon": 1.0, "near": 0.66, "high": 0.04, "low": -0.16, "turn": 0.25, "hide": 0.24, "shield": 1.0, "kick": [0.3, 0.12], "bob": 0.02},
}
# sh 쉴 때 무기가 가리키는 쪽 [돌림, 숙임, 굴림] (도) · weapon 무기 크기 · near 손이 이보다 카메라에 안 붙음 · high 손이 이보다 안 올라감 · low 동작 중 손이 이보다 안 내려감 · turn 어깨가 도는 몫 (다 화면을 덜 덮게)
const VM_STRETCH := 2.4 # 1인칭 팔·차는 다리가 늘어나는 한계
const VM_LOW := -0.24 # 1인칭 손은 가슴에서 이보다 아래로 안 내려감 (내려치기도 화면 안)
const VM_DIP := 0.42 # 1인칭 무기는 이보다 (rad) 아래로 안 숙임 (내려친 망치가 화면 안)
const VM_LEG := [0.34, 0.58, 0.84, 0.2] # 차는 발을 앞으로 내미는 양 · 바닥에서 가장 낮은 높이 · 가장 높은 높이 (올려 차기의 다리가 화면을 위아래로 가르지 않게) · 제 쪽으로 비키는 양 (조준점을 덜 가리게)
const VM_REST_BLEND := 12.0 # 쉬는 손 ↔ 동작 섞이는 빠르기 (/초)
# 카드 소품이 몸마다 붙는 치수 (card_props.gd). spring 코일 반지름 · weight 추 자리 · butt 빵빵한 엉덩이 [반지름, 앞뒤, 색] · can 가스통 앞뒤 · duck 튜브 [반지름, 굵기 배율] ·
# pot 냄비 [반지름, 높이 자리] · echo 확성기 둘 사이 · pump 펌프 자리 · plant 화분 자리 · swap 가면 [앞으로, 반너비, 반높이]
const FIT := {
	"ninja": {"spring": 0.12, "weight": Vector3.ZERO, "butt": [0.17, 0.0, "navy"], "can": -0.17, "duck": [0.3, 1.0], "pot": [0.33, -0.115], "echo": 0.34, "pump": Vector3(0.06, -0.33, -0.02), "plant": Vector3(-0.2, 0, -0.12), "swap": [0.12, 0.32, 0.27]},
	"tank": {"spring": 0.15, "weight": Vector3(-0.14, 0, 0.04), "butt": [0.23, -0.08, "pants"], "can": -0.34, "duck": [0.52, 1.12], "pot": [0.31, -0.02], "echo": 0.46, "pump": Vector3(0.34, -0.42, 0.02), "plant": Vector3(-0.24, 0, 0), "swap": [0.09, 0.31, 0.24]},
	"builder": {"spring": 0.135, "weight": Vector3(-0.08, 0, 0.02), "butt": [0.2, -0.04, "jeans"], "can": -0.22, "duck": [0.36, 1.05], "pot": [0.37, -0.14], "echo": 0.42, "pump": Vector3(0.08, -0.4, -0.02), "plant": Vector3(-0.2, 0, -0.04), "swap": [0.12, 0.34, 0.25]},
	"hook": {"spring": 0.115, "weight": Vector3(-0.12, 0, -0.04), "butt": [0.17, -0.08, "robe"], "can": -0.24, "duck": [0.32, 1.0], "pot": [0.31, -0.2], "echo": 0.32, "pump": Vector3(0.08, -0.34, -0.02), "plant": Vector3(-0.2, 0, -0.1), "swap": [0.12, 0.3, 0.27]},
}
# 카드가 바꾸는 몸 (docs/remake/design.md 카드 표) — [1단, 2단] 배율. 보이는 크기만, 부딪히는 상자는 그대로
const CARD_FIST := [1.8, 2.4]
const CARD_SHIELD := 1.3
const CARD_BEAN := [0.62, 0.5]
const CARD_BEAN_HEAD := 0.85 # 콩알탄이어도 머리는 이만큼 (월드 배율)
const CARD_CAPE := 0.62 # 탱크: 엉덩이 소품 (추·가스통) 이 있으면 망토가 그 위로 걸쳐 들림 (rad)
const CARD_SPRING := [0.24, 0.36] # 용수철 높이 (몸 단위)
const CARD_DRAG := 0.16 # 왕주먹이 걸을 때 처지는 손 (땅에 끌림)
