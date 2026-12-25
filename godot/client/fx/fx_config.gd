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

# 낱말. 때린 물건 (탱크 = 깡통, 닌자 = 슬리퍼, 건축가 = 왕망치, 갈고리 = 뚫어뻥) 마다 [날리기, 치명] · 그 밖은 까닭마다
const WORDS := {
	"ninja": ["퍽!", "퍼억!"], "tank": ["쾅!", "콰직!"], "other": ["퍽!", "쾅!"],
	"builder": ["꽝!", "콰앙!"], "hook": ["뻥!", "뻐엉!"],
	"skill": {"charge": "쾅!", "slam": "쾅!", "quake": "쾅!", "blink": "뻑!", "slab": "퍽!", "facade": "벌떡!", "hook": "영차!", "zip": "뻥!", "swing": "슈우웅!", "swingBump": "쿵!"},
	"crush": "납작!", "rail": "와장창!", "fall": "으아아~", "bowl": "쿵!", "land": "꽈당!", "wall": "쿵!",
	"fart": "뿌웅!", "stomp": "쿵!", "duck": "꽥!", "pot": "텅!", "swap": "바꿔!", "plant": "쨍그랑!", "pop": "펑!",
	"wall_up": "벌떡!", "slab": "부웅!", "slab_catch": "텅!", "slab_break": "우지끈!", "piece": "빠직!", "fac_up": "짠!", "fac_turn": "끼이익~", "fac_fall": "콰당!", "window": "쏙!",
	"stick": "뽁!", "swell": "부우욱!", "zip": "슈웅~", "spin": "빙글빙글~", "train_warn": "땡땡땡!", "train_go": "빠아앙!", "train": "쾅!", "saved": "휴~",
	"mud_warn": "삐- 삐-", "mud_rise": "꿀렁~", "mud_in": "철퍼덕!", "mud_out": "뽁!", "mud": "딱!", "last": "버텼다!", "crown": "왕관 내놔!",
}
# 글자 갈래 (px = 720 기준 글자 높이): plate = 별판 지름 ÷ 글자 높이 (0 = 별판 없음) · ms 떠 있는 시간 · rank 자리다툼 (큰 쪽이 남음) · up 맞은 자리에서 위로 (글자 높이 배)
#   fill 글자 색 · ink 먹 테 px · tint 별판 띠 색 · in_ms 찍히는 시간 (over 배에서 1 로) · out_ms 사라지는 시간
const TEXT := {
	"small": {"px": 46.0, "plate": 0.0, "ms": 380.0, "rank": 0, "up": 1.0, "fill": 0xfffdf5, "ink": 7.0, "tint": 0xffd400, "in_ms": 50.0, "over": 1.5, "out_ms": 80.0},
	"big": {"px": 92.0, "plate": 2.9, "ms": 450.0, "rank": 1, "up": 1.75, "fill": 0xe5402f, "ink": 8.0, "tint": 0xffd400, "in_ms": 60.0, "over": 1.45, "out_ms": 90.0},
	"bell": {"px": 104.0, "plate": 0.0, "ms": 560.0, "rank": -1, "up": 1.0, "fill": 0xffd400, "ink": 8.0, "tint": 0xffd400, "in_ms": 50.0, "over": 1.45, "out_ms": 80.0}, # 전철 종: 화면 어디서나 읽히게 크지만 자리다툼에서는 맨 뒤
	"ko": {"px": 116.0, "plate": 2.9, "ms": 620.0, "rank": 2, "up": 1.6, "fill": 0xe5402f, "ink": 9.0, "tint": 0xffd400, "in_ms": 60.0, "over": 1.6, "out_ms": 110.0},
}
const TEXT_MAX := 3 # 동시에 떠 있는 글자
const TEXT_NEAR := 2.4 # 이 거리 (칸) 안에 새 글자가 뜨면 앞 글자를 갈아치움 (별판이 안 겹치게)
const TEXT_BOX := 0.72 # 화면에서 겹치는지 볼 때 별판 지름의 이만큼을 몸통으로 봄 (뾰족한 끝끼리는 닿아도 됨)
const TEXT_GAP := 1.02 # 글자 사이 (글자 폭 배)
const TEXT_OTHERS := 0.6 # 내가 안 낀 글자 크기 배율
const TEXT_DIST := {"ref": 5.0, "min": 0.5, "max": 1.05} # 거리 배율 = ref ÷ 거리 (칸), 이 사이로 자름
const TEXT_FAR := 26.0 # 이보다 먼 것은 안 띄움 (칸)
const TEXT_BOIL_MS := 83.0 # 별판 두 장을 번갈아 (손그림이 살아 움직임)
const TEXT_TILT := [-11.0, -5.0] # 글자 기울기 (도) 사이
# 1인칭 (Y2): 글자는 작게, 조준점 둘레 (화면 높이 비, 반지름) 는 비우고 위나 옆으로 비킴. inner = 집중선 안쪽 빈 원 (FOCUS.inner 대신)
const TEXT_FIRST := {"k": 0.6, "clear": 0.17, "inner": [0.5, 0.74]}
const TEXT_EDGE := 0.03 # 화면 끝에서 이만큼은 안으로 (화면 높이 비)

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
# 쌓인 블록이 넘쳐서 부서짐 (world/pile_view.gd): 금이 단계로 번지고 떨리고 바래다가 끝에 번쩍. 떨어질 자리 (조각 색 점)·전철 화살 (빨강·흰 빗금) 과 다른 말투로
#   stages = [지난 몫, 금 크기 (칸 배)] · beat 이 간격 (ms) 으로 떨림이 바뀜 · shake·tilt = [처음, 끝] 칸·라디안 · loose 끝에 칸 사이가 벌어지는 양 · pale 바래는 몫 · blink = [이 몫부터, 한 번 (ms — 1초에 3번을 넘지 않게), 바래는 몫]
#   off 면에서 띄움 (칸) · late 부서졌다는 말이 이만큼 (ms) 늦으면 금을 지움 · foot 그 위에 서 있다고 보는 여유 (칸) · crumb·puff·line = 부스러기 [수, 빠르기, 크기]·먼지 [수, 크기]·튀는 줄 [수, 길이, ms]·덩어리 [칸마다 수, 빠르기, 크기] · shards 칸마다 판자 조각, light 조각 색을 밝게
#   word_near·word_gap = 내가 안 밟은 것은 이만큼 가까울 때 (칸), 이 간격 (ms) 으로만 글자
#   main·twig = 금 줄기·잔가지 (칸 가운데 원점, 줄기 끝 = 변 가운데), *_w 점마다 폭, core 가운데 팬 자리, edge = 종이색 턱 [옆으로, 아래로, 폭 배], lift 먹 줄이 턱보다 위로
const PILE := {"stages": [[0.0, 0.55], [0.2, 0.8], [0.42, 1.0]], "beat": 42.0, "shake": [0.012, 0.045], "tilt": [0.008, 0.045], "loose": 0.09, "pale": 0.22, "blink": [0.5, 340.0, 0.68],
	"off": 0.008, "late": 900.0, "foot": 0.3, "crumb": [2, 2.6, 0.17], "puff": [2, 0.95], "line": [8, 1.0, 180.0], "chunk": [2, 4.6, 0.2], "shards": 4, "light": 0.5, "speed": 4.6, "word_near": 5.0, "word_gap": 12000.0,
	"main": [[Vector2(0.05, -0.03), Vector2(-0.08, 0.15), Vector2(0.07, 0.31), Vector2(0.0, 0.5)], [Vector2(0.05, -0.03), Vector2(0.2, 0.08), Vector2(0.33, -0.07), Vector2(0.5, 0.0)],
		[Vector2(0.05, -0.03), Vector2(0.11, -0.2), Vector2(-0.06, -0.34), Vector2(0.0, -0.5)], [Vector2(0.05, -0.03), Vector2(-0.15, 0.03), Vector2(-0.3, -0.09), Vector2(-0.5, 0.0)]],
	"main_w": [0.12, 0.085, 0.065, 0.05],
	"twig": [[Vector2(-0.08, 0.15), Vector2(-0.24, 0.27), Vector2(-0.29, 0.41)], [Vector2(0.2, 0.08), Vector2(0.3, 0.22), Vector2(0.42, 0.27)], [Vector2(0.11, -0.2), Vector2(0.27, -0.27), Vector2(0.33, -0.41)], [Vector2(-0.3, -0.09), Vector2(-0.31, -0.24), Vector2(-0.42, -0.36)]],
	"twig_w": [0.06, 0.04, 0.008], "core": [Vector2(-0.04, -0.06), Vector2(0.06, -0.12), Vector2(0.14, -0.03), Vector2(0.08, 0.06), Vector2(-0.02, 0.05)], "edge": [0.032, -0.032, 0.8], "lift": 0.004}
const CRUMBLE := {"every": 1.3, "size": 1.5, "ms": 700.0, "z": 0.5} # 무너진 줄을 따라 이 간격 (칸) 으로 먼지, z 높이
const CARD := {"fart": [8, 1.35, 700.0], "stomp": [7, 0.6], "echo": [0.9, 420.0], "duck": [6, 5.0, 0.22], "pot": [9, 6.0, 0.17], "swap": [6, 0.7], "pop": [1.1, 150.0, 3, 5.5, 0.34, 8, 0.8, 170.0]} # pop = [별 크기, ms, 색마다 조각 수, 빠르기, 크기, 튀는 줄 수, 길이, ms]
const POT_WAIT_MS := 2500 # 화분이 떨어지길 이만큼만 기다림 (소리 표 plantWaitMs 와 같음)
const POP_COLORS := [0x0e0a1a, 0xe5402f, 0xffd400, 0x3fae5a] # 풍선 조각: 먹 + 풍선 색 (chars/card_props.gd balloons)

# ---------- 둘째 조각: 건축가·갈고리 새 기술, 지하철·공사장 ----------
# 날아가는 물건 (world/slab_view.gd). speed·len 은 서버 ConfigCrew.cs SLAB_SPEED·SLAB_LEN 과 같은 값 (테스트)
#   lead_ms 다음 스냅샷이 늦어도 이만큼까지만 앞질러 그림 · lean 앞으로 눕는 각·turn_ms 넓은 면이 앞을 보게 도는 시간 · line = [간격 ms, 길이, ms] 뒤로 남는 쐐기 줄 · dust_ms 바닥 먼지 간격
#   word_v 글자가 물건을 따라가는 몫 · shards 부서질 때 칸마다 조각 수 · chunk = [조각 수, 빠르기, 크기] 난간·소품·블록 · eye 눈이 이만큼 (칸) 안으로 들어온 물건은 안 그림
const SLAB := {"speed": 11.0, "len": 7.0, "lead_ms": 100.0, "lean": 0.2, "turn_ms": 90.0, "line": [32.0, 2.0, 170.0], "dust_ms": 90.0, "word_v": 0.8, "shards": 5, "chunk": [6, 6.0, 0.2], "eye": 0.2}
# 건축가 판자 벽 (world/bblock_look.gd 가 모양을 만듦): 색 (0xRRGGBB) · t 벽 두께 · shake 곧 사라질 때 떨림 (칸) · pop = 솟는 시간 ms
const PLANK := {"wood": [0xe9b266, 0xdb9c4e, 0xf2c47e], "post": 0xb8742f, "gap": 0x6b3f22, "nail": 0x3a2a3a, "t": 0.62, "band": 0.16, "shake": 0.035, "pop": 230.0, "blink": 1500.0}
# 집 앞면: 골판지에 매직으로 그린 집. w·h·win (창문은 아래에서 몇째 칸) 은 서버 BUILDER_WALL_WIDTH·FAC_H·FAC_WINDOW
#   t 두께 · rise_ms 벌떡 · sway 서서 흔들 [처음, 끝] 라디안 · lean 친 쪽으로 기운 각 · drop_ms 넘어가는 시간 (끝나는 때 = 서버 판정) · lie_ms 누워 있는 시간 · gone_ms 그 끝에 구겨짐 · sag_ms 낮은 바닥에 끝이 닿을 때까지 · peek_ms 창문에서 산 사람 글자는 '콰당!' 이 사라진 뒤
#   shade 쓰러질 자리 먹점이 덮는 비율 [처음, 끝] · dust = [먼지 수, 크기] · chunks 골판지 조각
const HOUSE := {"w": 3, "h": 5, "win": 3, "t": 0.24, "rise_ms": 260.0, "sway": [0.015, 0.07], "lean": 0.13, "drop_ms": 330.0, "lie_ms": 850.0, "gone_ms": 180.0, "sag_ms": 120.0, "peek_ms": 640.0, "shade": [0.28, 0.5], "dust": [12, 0.8], "chunks": [9, 5.5, 0.2],
	"card": 0xdcae72, "card2": 0xb98650, "edge": 0x8f6238, "roof": 0xe5402f, "door": 0x2f5fd0, "shut": 0x3fae5a, "paper": 0xfffdf5, "knob": 0xffd400, "ink": 0x0e0a1a, "win_floor": 0xffd400}
#   arcs 도는 것 뒤 초승달 [반지름, 높이, 폭, 처음 각, 끝 각]
# 갈고리 줄 (만화 판): r 줄 반지름 · 색은 줄넘기 분홍, 컵·자루 (chars/cast_config.gd 와 같은 색) · over_ms 넘기는 동안 줄이 붙어 있는 시간 · trail = [간격 ms, 길이, ms] 도는 것·날아가는 몸 뒤 줄
#   turns·swing_ms·radius·lift 는 서버 SWING_TURNS·SWING_MS·SWING_R·SWING_LIFT · arrow 던질 쪽 화살표 [시작, 끝, 폭] 칸
const ROPE := {"r": 0.045, "color": 0xf08aa8, "cup": 0xd8483a, "cup2": 0x8f2430, "stick": 0xc89a5c, "over_ms": 520.0, "trail": [40.0, 0.9, 170.0], "turns": 1.5, "swing_ms": 900.0, "radius": 1.5, "lift": 0.6, "arrow": [0.95, 2.7, 0.42], "arrow_col": 0xffd400,
	"arcs": [[2.55, 1.6, 0.3, 0.55, 2.4], [2.9, 1.05, 0.2, 0.6, 1.9], [2.2, 0.6, 0.16, 0.6, 1.7]],
	"whirl": {"out": 0.7, "in": 0.12, "back": 0.08, "r": 0.05, "gap": 0.05, "stick": 0.26, "cup": 1.25, "bow": 0.24, "sag": 0.16, "wave": 0.035, "tail": 0.36, "tail_n": 4},
	"spin": [[1.4, 0.95, 0.4, 0.0, 2.6], [1.05, 0.6, 0.22, 0.2, 2.0]], "spin_turns": 1.0, "swell_wait": 160.0, "eye_hand": Vector3(0.3, -0.34, -0.7), "eye_near": 0.9, "eye_ahead": 1.8} # 공중 평타 초승달 (arcs 와 같은 칸) · 도는 바퀴 수 · 붙은 뒤 컵이 부풀 때까지 ms (소리 표 swell 과 같음)
#   whirl = 빙글빙글 줄: out 붙들린 몸을 화면에서만 더 바깥에 (칸 — 줄이 보일 자리), in·back 나가고 돌아오는 시간 (초) · r 줄 굵기 · gap 얼굴에서 컵 입구까지 · stick 자루를 더 길게 · cup 컵 크기 · bow·sag 뒤로 휨·처짐 (길이 배) · wave 출렁 (칸) · tail 주먹 밑 남은 줄
#   내 1인칭: eye_hand 줄이 나오는 손 (카메라 기준) · eye_near 이보다 짧은 줄은 안 그림 · eye_ahead 놓을 때 별·줄을 이만큼 더 앞에 (칸)
# 전철·시멘트. scrap 전철이 지나간 뒤 날리는 종이 [수, 빠르기, 크기] · hit 앞유리에 붙음 [별, 줄 수] · word_v 치인 글자가 전철을 따라가는 몫, word_up 맞은 자리에서 위로 (칸, 얼굴을 안 가리게) · near 이만큼 가까우면 화면이 살짝 떨림 (칸), shake = [세기, ms]
#   warn_every 예고 '땡땡땡!' 을 되풀이하는 간격 (ms), warn_z 굴 앞 글자 높이
const TRAIN := {"warn_every": 800.0, "warn_z": 2.2, "scrap": [7, 5.0, 0.3], "hit": [1.6, 10], "word_ms": 700.0, "word_v": 0.8, "word_up": 1.7, "near": 2.6, "shake": [0.045, 260.0], "puff": [3, 0.7]}
#   in·out·splash = [방울 수, 빠르기, 크기] 튀는 방울 · ring 퍼지는 자국 반지름 · rise = [자리 수, 늦춤 ms] 차오를 때 벽을 따라 · set 굳음 [금 크기, 조각 수]
const MUD := {"col": 0xa9a3c4, "dark": 0x6f688f, "in": [10, 5.4, 0.36], "out": [6, 4.2, 0.3], "ring": 1.1, "rise": [11, 1100.0], "splash": [5, 4.6, 0.4], "set": [2.2, 8], "word_near": 7.0}
const LAST := {"lines": [12, 1.1, 260.0], "after": 720.0, "z": 2.1, "ms": 900.0} # 마지막 한 명: after = 마지막 킬 글자 (OTHERS_MS + TEXT.ko.ms) 가 지나간 뒤 (느린 그림이면 글자처럼 느리게 셈)
const CROWN := {"bits": [8, 5.0, 0.26], "z": 2.1} # z = 글자 높이 (승자 클로즈업에서 위 점수 띠에 안 걸리게)

# 화질별 그림 수 배율 (글자·별은 그대로)
const LEVELS := {"high": {"mult": 1.0}, "medium": {"mult": 0.8}, "low": {"mult": 0.5}}
const NEAR_FADE := [0.5, 1.4] # 카메라 바로 앞이면 점으로 흩어져 사라짐 (칸)
const SCREEN_CAP := 0.42 # 그림 하나가 화면 높이의 이 비율까지만 (바닥에 눕힌 것·글자 제외)
const FADE_FROM := 0.55 # 수명의 이 뒤부터 점이 커지며 사라짐
# 조각 상자 면 밝기 (윗면·옆 둘·밑)
const CHUNK_TONES := {"top": 1.0, "side_a": 0.78, "side_b": 0.6, "bottom": 0.5}

# 폭발 크기 (예전 판·숨긴 캐릭터): 별판 크기·먼지·조각에 곱함
const BOOM_K := {"boom": 1.0, "shell": 0.55, "bigShell": 1.25, "groundShot": 0.6, "bblock": 0.5, "bigBomb": 1.3, "amp": 0.8, "muzzle": 0.35}
const BOOM := {"star": [2.2, 170.0], "puffs": [7, 1.0], "chunks": [8, 7.0, 0.18], "lines": [8, 1.0, 180.0]}
# 탱크 R 로 들려 올라온 바닥 덩이 (world/marks.gd chunk_mesh, 칸 기준): side_n 한 변의 조각 수 · bite 가장자리가 떨어져 나간 깊이 · cap 바닥 두께 · cave 그 밑 속이 파인 깊이 [적게, 많게] · line 틈·못 반폭 · tilt 칸마다 기운 각 (라디안) · cracks 금 [시작, 꺾인 곳, 끝, 반폭]
const CHUNK := {"seed": 5, "side_n": 4, "bite": 0.07, "cap": 0.2, "cave": [0.1, 0.3], "line": 0.016, "tilt": 0.05,
	"cracks": [[Vector2(-0.48, -0.12), Vector2(-0.22, 0.02), Vector2(-0.05, -0.1), 0.028], [Vector2(0.14, 0.49), Vector2(0.2, 0.24), Vector2(0.36, 0.1), 0.024]]}
const QUAKE := {"ring": [2.0, 320.0], "puffs": [8, 0.7], "chunks": [6, 5.0, 0.16]}
# 갈고리 사슬 (world/hook_fx.gd — 예전 판만)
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
