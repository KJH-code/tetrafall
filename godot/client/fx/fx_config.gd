# 만화 효과 수치 (F1, 2026-12-23 다시 만들기 — docs/remake/design.md 6절 타격 시간표). 손맛 값은 전부 여기 한 곳.
# 강한 연출은 맞는 순간에만: 3단 (jab 잔타 = 흰 별 · smash 날리기·스킬 = 별판 글자 · crit 치명·난간·KO = 큰 글자 + 집중선). 가산 섞기·연기·빛 무리는 안 씀
# 재혁이 눈으로 맞출 값: HIT (타격 3단) · SCREEN (화면) · WORDS (글자) · FLY (날아가는 동안)
extends RefCounted

const PR := preload("res://core/print_config.gd")

# 그림판 (assets/fx/comic.png, tools/comic_atlas.gd) 칸 자리: [왼쪽, 위, 한 변] — 8×8 눈금
const CELLS := {
	"plate_a": [0, 0, 4], "plate_b": [4, 0, 4],
	"star_a": [0, 4, 2], "star_b": [2, 4, 2], "puff_a": [4, 4, 2], "puff_b": [6, 4, 2],
	"ring": [0, 6, 2], "dots": [2, 6, 2], "crack": [4, 6, 2],
	"chip": [6, 6, 1], "wedge": [7, 6, 1], "wire": [6, 7, 1], "twinkle": [7, 7, 1],
}
const MAX_STAMPS := 150 # 한 번에 떠 있는 그림 수 (넘으면 가장 오래된 것부터 지움). MultiMesh 하나라 그리기는 늘 1
const MAX_CHUNKS := 48 # 튀는 조각 상자 (MultiMesh 하나)

# 색 (0xRRGGBB). 먹·종이는 셰이더가 따로
const COL := {"paper": 0xfffdf5, "ink": 0x0e0a1a, "yellow": 0xffd400, "red": 0xe5402f, "orange": 0xf28a1e, "shade": 0xb9a9d8, "dust": 0xf0e6d6, "fart": 0xe9c70a, "green": 0x3fae5a, "brick": 0xb5482f, "sky": 0x27b3d6}

# 타격 3단. star = [크기 칸, ms] 맞은 자리 흰 별 · lines = [수, 길이 칸, ms] 맞은 쪽으로 튀는 쐐기 줄 · push = 별을 때린 쪽으로 당기는 칸
#   word = 글자 크기 갈래 ("" = 글자 없음) · focus = 집중선 (내가 낀 것만) · mis = [색 어긋남 px, ms]
#   shake = 카메라 흔들림 [때림, 맞음] 칸 · shake_ms · kick = 카메라 반동 (도) · fov = 시야 조임 · vm = 1인칭 팔 반동 (칸)
const HIT := {
	"jab": {"star": [0.8, 120.0], "lines": [3, 0.4, 110.0], "word": "", "focus": false, "mis": [1.5, 80.0], "shake": [0.02, 0.05], "shake_ms": 110.0, "kick": 0.3, "fov": 0.0, "vm": 0.02},
	"smash": {"star": [0.9, 130.0], "lines": [9, 0.9, 170.0], "word": "big", "focus": true, "mis": [5.0, 170.0], "shake": [0.07, 0.13], "shake_ms": 210.0, "kick": 1.2, "fov": 0.03, "vm": 0.04},
	"crit": {"star": [1.15, 150.0], "lines": [12, 1.15, 200.0], "word": "ko", "focus": true, "mis": [8.0, 230.0], "shake": [0.11, 0.2], "shake_ms": 280.0, "kick": 2.0, "fov": 0.05, "vm": 0.05},
}
const HIT_PUSH := 0.32 # 맞은 자리: 맞은 사람 가슴에서 때린 사람 쪽으로 (칸)
const HIT_NEAR := 1.3 # 1인칭으로 내가 맞았을 때 글자를 때린 사람 쪽으로 띄우는 거리 (칸)
const HIT_FRONT := 0.55 # 그림을 카메라 쪽으로 당김 (칸) — 몸에 안 가리게
const OTHERS_MS := 50.0 # 남끼리 맞은 것은 이만큼 늦게 (화면 보간 C.INTERP_DELAY_MS 와 같음 — 테스트)
const BODY_FLASH_MS := 50.0 # 맞은 몸 흰 번쩍 한 칸 (몸이 스스로 함 — chars/body.gd hit_flash)
const LOCAL_ATTACK_MS := 200.0 # 누른 프레임에 시작한 내 준비 자세를 서버 attack 이 이 안에 확인 안 해 주면 풂 (거절된 공격)
const STOP_MS := {"jab": 60.0, "smash": 150.0, "crit": 225.0} # 서버 멈칫 (ConfigComic COMIC_STOP_MS) — 날아가기 먼지는 이 뒤 (몸의 멈칫이 끝나는 때를 봄, 여기 값은 견본·테스트용)

# 낱말. 때린 물건 (탱크 = 깡통, 닌자 = 슬리퍼) 마다 [날리기, 치명] · 그 밖은 까닭마다
const WORDS := {
	"ninja": ["퍽!", "뻑!"], "tank": ["쾅!", "콰직!"], "other": ["퍽!", "쾅!"],
	"skill": {"charge": "쾅!", "slam": "쾅!", "quake": "쾅!", "blink": "뻑!"},
	"crush": "콰직!", "rail": "와장창!", "fall": "으아아~", "bowl": "뻑!", "land": "철퍼덕!", "wall": "쿵!",
	"fart": "뿌웅!", "stomp": "쿵!", "duck": "꽥!", "pot": "텅!", "swap": "바꿔!", "plant": "쨍그랑!", "pop": "펑!",
}
# 글자 갈래 (px = 720 기준 글자 높이): plate = 별판 지름 ÷ 글자 높이 (0 = 별판 없음) · ms 떠 있는 시간 · rank 자리다툼 (큰 쪽이 남음) · up 맞은 자리에서 위로 (글자 높이 배)
#   fill 글자 색 · ink 먹 테 px · tint 별판 띠 색 · in_ms 찍히는 시간 (over 배에서 1 로) · out_ms 사라지는 시간
const TEXT := {
	"small": {"px": 46.0, "plate": 0.0, "ms": 380.0, "rank": 0, "up": 1.0, "fill": 0xfffdf5, "ink": 7.0, "tint": 0xffd400, "in_ms": 50.0, "over": 1.5, "out_ms": 80.0},
	"big": {"px": 92.0, "plate": 2.9, "ms": 450.0, "rank": 1, "up": 1.75, "fill": 0xe5402f, "ink": 8.0, "tint": 0xffd400, "in_ms": 60.0, "over": 1.45, "out_ms": 90.0},
	"ko": {"px": 116.0, "plate": 2.9, "ms": 620.0, "rank": 2, "up": 1.6, "fill": 0xe5402f, "ink": 9.0, "tint": 0xffd400, "in_ms": 60.0, "over": 1.6, "out_ms": 110.0},
}
const TEXT_MAX := 3 # 동시에 떠 있는 글자
const TEXT_NEAR := 2.4 # 이 거리 (칸) 안에 새 글자가 뜨면 앞 글자를 갈아치움 (별판이 안 겹치게)
const TEXT_GAP := 1.02 # 글자 사이 (글자 폭 배)
const TEXT_OTHERS := 0.6 # 내가 안 낀 글자 크기 배율
const TEXT_DIST := {"ref": 5.0, "min": 0.5, "max": 1.05} # 거리 배율 = ref ÷ 거리 (칸), 이 사이로 자름
const TEXT_FAR := 26.0 # 이보다 먼 것은 안 띄움 (칸)
const TEXT_BOIL_MS := 83.0 # 별판 두 장을 번갈아 (손그림이 살아 움직임)
const TEXT_TILT := [-11.0, -5.0] # 글자 기울기 (도) 사이
const TEXT_EDGE := 0.08 # 화면 끝에서 이만큼은 안으로 (화면 높이 비)

# 집중선: ms · inner = 안쪽 빈 원 반지름 (화면 높이 비, 줄마다 이 사이) · len 줄 길이 · n 줄 수 · w 바깥 끝 폭 (화면 높이 비)
const FOCUS := {"ms": 180.0, "inner": [0.3, 0.56], "len": [0.22, 0.6], "n": 38.0, "w": 0.0155, "ink": 0.0}

# 화면: 움직임 줄이기면 흔들림·반동·집중선·색 어긋남 없음 (글자·별은 그대로)
const REDUCED := {"shake": 0.0, "kick": 0.0, "fov": 0.0, "focus": 0.0, "mis": 0.0}
const KICK := {"ms": 170.0, "hurt_pitch": 1.0, "hurt_roll": 0.8, "hit_pitch": -0.45, "hit_yaw": 0.25, "third": 0.45}
const VM_KICK_MS := 160.0

# 날아가는 몸 (멈칫이 끝난 뒤): out = 튀어나간 자리 먼지 [수, 크기] · trail = 꼬리 먼지 [간격 ms, 크기, 수명 ms, 이 속도보다 빠를 때 (칸/초)]
#   land = 떨어진 자리 [먼지 수, 크기] · wall = 벽에 박힘 [별 크기, 먼지 수]
const FLY := {"out": [6, 0.55], "trail": [60.0, 0.42, 300.0, 3.5], "land": [6, 0.6], "wall": [1.1, 5], "word_ms": 350.0}

# KO. final = 마지막 킬 느린 화면 [ms, 배율] (화면 시계를 만지는 곳은 여기 하나) · star_ms = 낙사 별 반짝 (소리 audio/comic/comic.json starMs 와 같음)
#   star = [크기, ms] · star_out = 떨어진 쪽으로 이만큼 · star_z 높이 · fall_ms 멀어지는 비명 글자
const KO := {"final": [1200.0, 0.25], "star_ms": 1100.0, "star": [4.6, 420.0], "star_out": 8.0, "star_z": 4.2, "fall_ms": 900.0, "crush_puffs": [8, 0.9], "crush_chunks": [8, 6.0, 0.22], "crush_ring": 3.2}

# 난간·붕괴·볼링·카드
const RAIL := {"bricks": [7, 6.0, 0.2], "wires": [5, 5.0, 0.4], "puffs": [5, 0.7], "crack_ms": 260.0, "near": 7.0}
const CRUMBLE := {"every": 1.3, "size": 1.5, "ms": 700.0, "z": 0.5} # 무너진 줄을 따라 이 간격 (칸) 으로 먼지, z 높이
const CARD := {"fart": [8, 1.35, 700.0], "stomp": [7, 0.6], "echo": [0.9, 420.0], "duck": [6, 5.0, 0.22], "pot": [9, 6.0, 0.17], "swap": [6, 0.7], "pop": [1.1, 150.0, 3, 5.5, 0.34, 8, 0.8, 170.0]} # pop = [별 크기, ms, 색마다 조각 수, 빠르기, 크기, 튀는 줄 수, 길이, ms]
const POT_WAIT_MS := 2500 # 화분이 떨어지길 이만큼만 기다림 (소리 표 plantWaitMs 와 같음)
const POP_COLORS := [0x0e0a1a, 0xe5402f, 0xffd400, 0x3fae5a] # 풍선 조각: 먹 + 풍선 색 (chars/card_props.gd balloons)

# 화질별 그림 수 배율 (글자·별은 그대로)
const LEVELS := {"high": {"mult": 1.0}, "medium": {"mult": 0.8}, "low": {"mult": 0.5}}
const NEAR_FADE := [0.5, 1.4] # 카메라 바로 앞이면 점으로 흩어져 사라짐 (칸)
const SCREEN_CAP := 0.42 # 그림 하나가 화면 높이의 이 비율까지만 (바닥에 눕힌 것·글자 제외)
const FADE_FROM := 0.55 # 수명의 이 뒤부터 점이 커지며 사라짐
# 조각 상자 면 밝기 (윗면·옆 둘·밑)
const CHUNK_TONES := {"top": 1.0, "side_a": 0.78, "side_b": 0.6, "bottom": 0.5}

# 폭발 크기 (건축가·대포수 — 지금은 숨긴 캐릭터): 별판 크기·먼지·조각에 곱함
const BOOM_K := {"boom": 1.0, "shell": 0.55, "bigShell": 1.25, "groundShot": 0.6, "bblock": 0.5, "bigBomb": 1.3, "amp": 0.8, "muzzle": 0.35}
const BOOM := {"star": [2.2, 170.0], "puffs": [7, 1.0], "chunks": [8, 7.0, 0.18], "lines": [8, 1.0, 180.0]}
const QUAKE := {"ring": [2.0, 320.0], "puffs": [8, 0.7], "chunks": [6, 5.0, 0.16]}
# 갈고리 사슬 (world/hook_fx.gd — 숨긴 캐릭터)
const HOOK_TENSION := {"color": 0xfffdf5, "hot": 0xffd400, "size": 0.2, "ms": 120.0, "a": 0.85, "every": 90.0, "dots": 1, "end_size": 0.6}

# 맞은 몸 번쩍 (chars/body.gd 가 읽음): 소리 단계마다 ms. 색 = 종이 흰색, 치명은 노랑을 섞음
const HIT_TIERS := {"light": {"body": BODY_FLASH_MS}, "medium": {"body": BODY_FLASH_MS}, "heavy": {"body": BODY_FLASH_MS}, "crit": {"body": BODY_FLASH_MS}}
const HIT_BODY_COLOR := 0xffffff
const HIT_FLASH_COLOR := {"crit": 0xffd400}


# 그림 수준 (화질·설정)
static func level_of(gfx_level: String, low_gfx: bool) -> Dictionary:
	return LEVELS.low if low_gfx else LEVELS.get(gfx_level, LEVELS.medium)


static func count(n: float, lv: Dictionary) -> int:
	return 0 if n <= 0.0 else maxi(1, roundi(n * float(lv.get("mult", 1.0))))


# 카메라·팔 반동: t_ms 뒤 남은 세기 (1-t)²
static func kick_k(t_ms: float, ms: float) -> float:
	if t_ms < 0.0 or t_ms >= ms:
		return 0.0
	var u := 1.0 - t_ms / ms
	return u * u


static func tier(name: String) -> Dictionary:
	return HIT_TIERS.get(name, HIT_TIERS.medium)


static func reduced_k(key: String, reduced: bool) -> float:
	return float(REDUCED.get(key, 1.0)) if reduced else 1.0


# 그림판 칸 → UV (왼쪽 위 x, y, 한 변)
static func uv(cell: String) -> Vector3:
	var c: Array = CELLS[cell]
	return Vector3(c[0], c[1], c[2]) / 8.0
