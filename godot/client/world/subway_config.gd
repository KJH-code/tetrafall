# 지하철 맵 모습의 색·수치 (W1 2026-12-24, docs/remake/design-2.md '지하철'). 그리기 world/subway_view.gd · 역 배경 world/subway_city.gd · 전철 world/train.gd
# 색은 네 덩어리: 청록 (문틀·기둥·벽 아래) / 크림 (타일) / 보라 (터널·선로·천장) / 주황 (전철). 노랑은 안전선과 불빛에만. 길이는 칸, 시간은 ms, 색 0xRRGGBB
extends RefCounted

const ID := "subway" # 서버 맵 id
const BUILD_MS := 5.0 # 역을 미리 지을 때 한 프레임에 쓰는 시간 (world/subway_view.gd)
const WARN_MS := 2500.0 # 종이 울리고 전철이 들어올 때까지 (서버 ConfigMaps.cs SUB_WARN_MS)
const SPEED := 22.0 # 스냅샷에 v·len 이 없을 때만
const LEN := 12.0
const PLATFORM := 1 # 승강장 높이 (칸) · 그 위 스크린도어 높이. 도어의 맨 윗칸이 유리
const DOOR := 2

# 판: 승강장 바닥 두 색·줄 · 선로 바닥·침목 · 옆면
const STAGE := {
	"a": 0xe6e8dd, "b": 0xd3dcd4, "line": 0x5d7883, "line_a": 0.6,
	"side": 0x8a80a6, "lip": 0xf3ecda, "under": 0x4d4279, "under_band": 0x8a80a6, "depth": 9.0, "floor": 0.6, # depth 바닥에서 구덩이까지
	"bed": 0x625379, "bed_stone": 0x776789, "sleeper": 0x4a3d63, "sleeper_w": [0.86, 0.28], "rail": 0xd8d2e2, "rail_at": 0.56, "rail_w": 0.09, "rail_h": 0.1, # sleeper_w 가운데에서 옆 끝까지·폭 · rail_at 선로 가운데에서 레일까지
	"safe": 0xf4c51c, "safe_dark": 0xc8930f, "safe_at": 0.2, "safe_w": 0.3, "bumps": 3, # 노란 안전선 (점자 블록): 승강장 끝에서 · 폭 · 한 칸의 점 줄 수
	"end": [0xf4c51c, 0x2a2440], "end_w": 0.34, # 선로 끝 (터널 앞 빈 곳) 빗금 띠
	"ink": 0x2a2440, "ink_px": 1.8, "dots": 1.0}
# 예고: 선로 바닥에 화살 빗금 (전철이 가는 쪽을 가리킴)이 오는 쪽 터널부터 덮임. a·b 두 색 · step 빗금 한 벌 (칸) · sweep 다 덮기까지 · rate 흐르는 빠르기 (칸/초, 처음 → 끝)
#   승강장 끝과 선로 옆벽의 띠 (안쪽에서도 보이게): top 승강장 윗면에서의 폭 · blink 1초에 깜빡이는 수 (처음 → 끝, 눈부심 막으려 3 아래) · off_a·off_b 꺼진 순간의 두 색 (안전선 노랑·선로 먹보라)
const HATCH := {"a": 0xe5402f, "b": 0xfff1d6, "step": 1.0, "sweep": 420.0, "rate": [1.5, 6.0], "top": 0.6, "blink": [1.6, 2.8], "off_a": 0xf4c51c, "off_b": 0x4a3d63}
# 스크린도어 한 칸
const GATE := {"frame": 0x2b8c94, "frame_dark": 0x20656f, "tile": 0xeadfc4, "tile_dark": 0xd2c19c, "post": 0.055, "sill": 0.05, "top": 0.055, "ink_px": 1.2, "mark": 0xf4c51c,
	"glass": 0xbfe9ea, "glass_a": 0.16, "shine": 0.5, # 유리 바탕·빛 줄 진하기
	"rattle": 0.022, "rattle_hz": 23.0} # 전철이 지날 때 덜컹 (칸, 빠르기)
const PROP := {"bench": 0xc98a4b, "bench_dark": 0x8d5f3c, "leg": 0x2b8c94, "vend": 0x4a6fb5, "vend_dark": 0x33508a, "vend_glass": 0x1f2a4a, "cans": [0xe5644f, 0xf4c51c, 0x5fb57a, 0xf3ecda], "inset": 0.04}
# 무너지는 줄은 옥상과 같은 느낌 (WC.ROOF 의 shake·fall_*). chunk 떨어지는 덩이의 두께·옆 색
const RING := {"depth": 1.6, "side": 0x8a80a6}
# 역 배경: 판 끝에서 end 앞뒤 벽까지 · side 옆벽까지 · walk 건너편 승강장 폭 · pit 구덩이 바닥 · ceil 천장 · hole 천장 구멍 [판보다 넓게, 테 높이 — 큰 판의 전체 보기는 천장 위에서 보니 테가 높으면 허공에 뜬 띠로 보임] · light 형광등 높이 · tunnel 굴 깊이 · dark 바깥 어둠 상자
const CITY := {"seed": 5, "end": 6.0, "side": 8.0, "walk": 2.7, "pit": -9.0, "ceil": 12.5, "hole": [1.0, 0.45], "light": 10.0, "tunnel": 15.0, "dark": 90.0,
	"band": 2.3, "stripe": 0.34, "tile_top": 9.2, # 벽: 청록 띠 높이 (승강장에서) · 노선 띠 폭 · 크림 타일 끝
	"teal": 0x3b8089, "teal_dark": 0x2f6a76, "tile": 0xc4bb9d, "tile_dark": 0xb0a586, "tile_light": 0xd2caae, "line": 0xd9773a, "upper": 0x51467f, "concrete": 0x574b80, "pit_col": 0x2d2356, "sky": 0x33285f,
	"walk_col": 0xa9b0ac, "ceil_col": 0x5b4f8a, "beam": 0x463b73, "lamp": 0xfff6d8, "ink": 0x2a2440, "paper": 0xf3ecda, "safe": 0xd9b02c,
	"bore": 0x46368a, "rib": 0x6250ad, "bore_end": 0x160f2c, "bore_top": 4.3, "bore_pad": 0.35, "rib_step": 2.4, "rib_w": 0.45, "frame_w": 0.5,
	"pillar": 0.8, "pillar_step": 4.6, "tiles": 46, "light_len": 3.0, "light_gap": 1.5,
	"flat": Vector2(1.08, 1.2), "ink_px": 1.3}
const SIGN := {"name": "왕만두", "prev": "물만두", "next": "통만두", "posters": ["싸우지 마세요", "1+1", "한 줄 서기", "단무지 무한"]}
const FONT := "res://assets/fonts/ui_font.tres"
# 전철: 칸 폭 2 인 선로에 꽉 참. h 지붕 높이 · nose 앞머리 비탈이 시작하는 뒤쪽 · far 굴 안쪽에서 처음 보일 때의 크기 (멀어서 작음) · ink_px 사람보다 살짝 가는 먹선
const TRAIN := {"w": 0.95, "h": 3.0, "car": 5.8, "gap": 0.4, "body": 0xf07a22, "low": 0xc9551f, "band": 0xf6ead2, "roof": 0xd9cfe0, "roof_dark": 0x9a8fb0, "dark": 0x2a2440, "glass": 0x2f3566, "glass_hi": 0x6f86b8, "lamp": 0xffe66b, "tail": 0xe5402f, "eye": 0xfffdf5, "people": 0x55489a,
	"near": 0.2, # 카메라가 이만큼까지 붙으면 속으로 침 (칸)
	"far": 0.22, "ink_px": 2.6, "dots": 0.9, "sign": "만두행",
	"streaks": 26, "streak_fps": 14.0, "streak_len": [2.5, 7.0], "streak_w": [0.03, 0.1], "streak_slim": 4.0, "streak": 0xfffdf5} # 속도선: 수 · 1초에 바뀌는 횟수 (손으로 그린 떨림) · 길이 · 반폭 · 이보다 가까우면 가늘게 (칸)
