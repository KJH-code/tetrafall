# 건축가 블록 모습 순수 계산 (shared/bblock-look.js 그대로, 2026-10-30 재혁 시안 A '공사장 나무 상자'): 칸 부품·솟기·금·깜빡임·R 준비·무너짐·조각 수.
# 게임 좌표 (z 위). world/bblocks.gd 가 그림, tests/test_bblocks.gd 가 JS 와 비교
extends RefCounted

const C := preload("res://core/config.gd")
const Co := preload("res://core/coords.gd")
const FXC := preload("res://fx/fx_config.gd")
const City := preload("res://world/roof_city.gd") # Parts: 정점 색 덩어리 짓기

const KINDS := ["wall", "pad", "third", "big"]


# 칸 한 개의 부품: {part, mat?, at [x,y,z] (칸 바닥 가운데에서), size [x,y,z]}. part: base (판자 상자) · corner (쇠 모서리) · band (줄무늬 띠) · plate (R 빛 판)
static func parts(kind: String) -> Array:
	var L: Dictionary = C.BB_LOOK
	var s: float = L.box.get(kind, L.box.wall)
	var mat := "woodPad" if kind == "pad" else ("woodBig" if kind == "big" else "wood")
	var out := [{"part": "base", "mat": mat, "at": [0.0, 0.0, s / 2], "size": [s, s, s]}]
	var c: float = L.corner
	var big := kind == "big"
	for sgn in [[1, 1], [-1, 1], [1, -1], [-1, -1]]:
		var o := 0.44 if big else s / 2 - 0.04
		out.append({"part": "corner", "at": [sgn[0] * o, sgn[1] * o, s / 2], "size": [c, c, s + 0.02]})
	var b: Dictionary = L.band.get(kind, L.band.wall)
	if kind == "third":
		out.append({"part": "band", "at": [0.0, 0.0, s / 2], "size": [s + 0.03, b.w, s + 0.03]})
	else:
		out.append({"part": "band", "at": [0.0, 0.0, s * b.z], "size": [s + 0.03, s + 0.03, b.h]})
	if big:
		out.append({"part": "plate", "at": [0.0, 0.0, s + L.plate.h / 2 - 0.01], "size": [L.plate.size, L.plate.size, L.plate.h]})
	return out


# 솟기: 바닥에서 위로 자라며 살짝 넘쳤다 돌아옴 (u = 0~1)
static func rise_scale(u: float) -> float:
	if u >= 1.0:
		return 1.0
	return maxf(0.05, 1.0 + 0.25 * sin(PI * u) - pow(1.0 - u, 3))


# 금 0 → 1: 사라지기 BB_CRACK_MS 전부터 (left = 남은 ms)
static func crack_of(left) -> float:
	if left == null or not is_finite(float(left)) or float(left) >= C.BB_CRACK_MS:
		return 0.0
	return clampf(1.0 - float(left) / C.BB_CRACK_MS, 0.0, 1.0)


# 하얗게 깜빡 (0 / 0.45): 사라지기 BB_BLINK_MS 전부터, 끝 1/3 은 빠르게
static func flash_of(left, now: float) -> float:
	if left == null or not is_finite(float(left)) or float(left) >= C.BB_BLINK_MS:
		return 0.0
	var period := 70.0 if float(left) < C.BB_BLINK_MS / 3 else 140.0
	return 0.45 if int(floor(now / period)) % 2 != 0 else 0.0


# R 대폭발 준비 (left = 터질 때까지 ms): {k, swell, glow}
static func big_prep(left: float, now: float) -> Dictionary:
	var k := 1.0 - clampf(left / C.BUILDER_BIG_FUSE_MS, 0.0, 1.0)
	var pulse := 0.5 + 0.5 * sin(now / (60.0 - 40.0 * k))
	return {"k": k, "swell": 1.0 + C.BB_BIG_SWELL * k * k + 0.03 * k * sin(now / 30.0), "glow": minf(1.0, 0.25 + 0.75 * k * (0.7 + 0.3 * pulse))}


# 수명 끝 무너짐 (u = 0~1): sz 높이 비율, sink 내려간 칸, tilt 라디안
static func collapse_at(u: float) -> Dictionary:
	var t := clampf(u, 0.0, 1.0)
	return {"sz": maxf(0.08, 1.0 - 0.92 * t * t), "sink": 0.15 * t, "tilt": 0.35 * t * (1.0 - 0.4 * t)}


# 터질 때·무너질 때 판자 조각 수
static func shard_count(kind: String, low := false) -> int:
	var n: float = C.BB_SHARDS.get(kind, C.BB_SHARDS.wall)
	return maxi(1 if low else 0, roundi(n * (C.BB_LOW_FX if low else 1.0)))


# R 빛 판 색: 차가움 → 뜨거움 → (0.7 넘으면) 하양
static func plate_color(glow: float) -> Color:
	var L: Dictionary = C.BB_LOOK
	var c := lerp_lin(Color.hex((int(L.plateCold) << 8) | 0xff), Color.hex((int(L.plateHot) << 8) | 0xff), minf(1.0, glow * 1.4))
	if glow > 0.7:
		c = lerp_lin(c, Color.hex((int(L.plateWhite) << 8) | 0xff), (glow - 0.7) / 0.3)
	return c


# 색 섞기 (sRGB 색 → 선형에서 섞고 → sRGB): three Color.lerp 는 선형 값끼리 (r152+ 색 관리) — 띠 주인 색 BB_TINT·깜빡임·빛 판
static func lerp_lin(a: Color, b: Color, t: float) -> Color:
	return a.srgb_to_linear().lerp(b.srgb_to_linear(), t).linear_to_srgb()


# ================= 만화 판 (둘째 조각 F1): 판자 벽 · 기둥 상자 · 집 앞면 =================
# 칸 하나의 덩어리 (게임 좌표, 원점 = 칸 바닥 가운데, x = 벽이 뻗은 쪽, y = 두께 쪽). 종류: plank 아랫칸 판자 · lattice 윗칸 격자 (뒤 사람이 비침) · crate 기둥·상자
const COMIC_KINDS := ["plank", "lattice", "crate"]


static func _col(hex) -> Color:
	return Co.color(int(hex))


static func comic_parts(kind: String) -> City.Parts:
	var K: Dictionary = FXC.PLANK
	var p := City.Parts.new()
	var post := _col(K.post)
	var gap := _col(K.gap)
	var t: float = K.t
	var tones: Array = K.wood
	match kind:
		"plank": # 가로 판자 셋 + 양 끝 기둥, 앞뒤 같음
			p.box(Vector3(0, 0, 0.5), Vector3(1.0, t * 0.55, 1.0), gap, Basis(), ["-x", "+x", "-z"])
			for i in 3:
				p.box(Vector3(0, 0, 0.17 + i * 0.33), Vector3(1.0, t * 0.8, 0.29), _col(tones[i % 3]), Basis.from_euler(Vector3(0, 0.025 * (i - 1), 0)))
			for sx in [-0.4, 0.4]:
				p.box(Vector3(sx, 0, 0.5), Vector3(0.15, t, 1.0), post, Basis(), ["-z"])
				for sy in [-1.0, 1.0]:
					for z in [0.17, 0.83]:
						p.plate(Vector3(sx, sy * (t / 2 + 0.004), z), Vector3(0.03, 0, 0), Vector3(0, 0, 0.03), Vector3(0, sy, 0), _col(K.nail))
		"lattice": # 굵은 테 + 엇갈린 살 둘
			for z in [0.07, 0.92]:
				p.box(Vector3(0, 0, z), Vector3(1.0, t * 0.8, 0.14), _col(tones[0 if z > 0.5 else 1]))
			for sx in [-0.4, 0.4]:
				p.box(Vector3(sx, 0, 0.5), Vector3(0.15, t, 1.0), post)
			for sg in [-1.0, 1.0]:
				p.box(Vector3(0, sg * t * 0.12, 0.5), Vector3(1.02, t * 0.2, 0.1), _col(tones[2]), Basis(Vector3(0, 1, 0), sg * 0.78))
		_: # crate: 나무 상자 (네 옆면 엇갈린 살)
			var s := 0.94
			p.box(Vector3(0, 0, 0.5), Vector3(s - 0.08, s - 0.08, 0.96), _col(tones[1]), Basis(), ["-z"])
			for sx in [-1.0, 1.0]:
				for sy in [-1.0, 1.0]:
					p.box(Vector3(sx * (s / 2 - 0.06), sy * (s / 2 - 0.06), 0.5), Vector3(0.13, 0.13, 1.0), post)
			for z in [0.07, 0.93]:
				for q in [[Vector3(0, s / 2 - 0.05, z), Vector3(s, 0.1, 0.14)], [Vector3(0, 0.05 - s / 2, z), Vector3(s, 0.1, 0.14)], [Vector3(s / 2 - 0.05, 0, z), Vector3(0.1, s, 0.14)], [Vector3(0.05 - s / 2, 0, z), Vector3(0.1, s, 0.14)]]:
					p.box(q[0], q[1], _col(tones[0]))
			for a in 4:
				var r := Basis(Vector3(0, 0, 1), a * PI / 2)
				p.box(r * Vector3(0, s / 2 - 0.05, 0.5), Vector3(s * 1.12, 0.06, 0.12), _col(tones[2]), r * Basis(Vector3(0, 1, 0), 0.72))
	return p


# 묶음의 칸들이 뻗은 쪽: 0 = x, 1 = y (한 줄 기둥이면 x)
static func wall_axis(cells: Array) -> int:
	for c in cells:
		if int(c.y) != int(cells[0].y):
			return 1
	return 0


# 칸 목록 (스냅샷 bblocks, 집 앞면 fac 는 뺌) → [{b, kind, turn}] (turn = z 축으로 돌릴 각)
static func comic_cells(list: Array) -> Array:
	var groups := {}
	for b in list:
		if str(b.kind) != "fac":
			groups.get_or_add(b.get("group"), []).append(b)
	var out := []
	for g in groups.values():
		var turn := PI / 2 if wall_axis(g) == 1 else 0.0
		var top := -INF
		var low := INF
		for b in g:
			top = maxf(top, float(b.z))
			low = minf(low, float(b.z))
		for b in g:
			var kind := "crate"
			if str(b.kind) == "wall":
				kind = "lattice" if float(b.z) == top and top > low else "plank"
			out.append({"b": b, "kind": kind, "turn": turn})
	return out


# ---------- 집 앞면 ----------
# 쓰러지는 각 (0 섬 ~ PI/2 누움): 마지막 drop_ms 에 넘어가 left 0 에 딱 누움 (서버 판정과 같은 때). 그 전엔 기운 채 (leaned) 점점 크게 흔들
static func house_tilt(left: float, of: float, leaned: bool, now: float) -> float:
	var K: Dictionary = FXC.HOUSE
	var u := 1.0 - clampf(left / maxf(1.0, of), 0.0, 1.0)
	var sway: float = lerpf(K.sway[0], K.sway[1], u)
	var stand: float = (float(K.lean) if leaned else 0.0) + sway * (0.6 + sin(now / 95.0))
	if left >= float(K.drop_ms):
		return stand
	var k := 1.0 - maxf(0.0, left) / float(K.drop_ms)
	return lerpf(stand, PI / 2, pow(k, 2.2))


# 쓰러질 자리: [칸 x, 칸 y, 창문인가] 열다섯 (서버 FacadeCell 과 같은 식)
static func house_cells(x: int, y: int, ax: int, ay: int) -> Array:
	var K: Dictionary = FXC.HOUSE
	var out := []
	var half := int(K.w) / 2
	for a in range(1, int(K.h) + 1):
		for i in range(-half, half + 1):
			out.append([x + ax * a + ay * i, y + ay * a - ax * i, i == 0 and a == int(K.win)])
	return out


# 집 (원점 = 가운데 줄 칸 바닥 가운데, y = 쓰러질 쪽). 앞뒤 같은 그림
static func house_parts() -> City.Parts:
	var K: Dictionary = FXC.HOUSE
	var p := City.Parts.new()
	var t: float = K.t
	var card := _col(K.card)
	var card2 := _col(K.card2)
	var ink := _col(K.ink)
	var hw := float(K.w) / 2.0
	var z0 := float(K.win) - 1.0
	var eave := float(K.h) - 1.15
	# 벽: 창문 둘레 네 조각 (구멍은 진짜 뚫림)
	p.box(Vector3(-(hw + 0.5) / 2.0, 0, eave / 2.0), Vector3(hw - 0.5, t, eave), card, Basis(), ["-z", "+x"])
	p.box(Vector3((hw + 0.5) / 2.0, 0, eave / 2.0), Vector3(hw - 0.5, t, eave), card, Basis(), ["-z", "-x"])
	p.box(Vector3(0, 0, z0 / 2.0), Vector3(1.0, t, z0), card, Basis(), ["-z", "-x", "+x"])
	p.box(Vector3(0, 0, (z0 + 1.0 + eave) / 2.0), Vector3(1.0, t, eave - z0 - 1.0), card, Basis(), ["-x", "+x"])
	# 지붕: 세모 판 + 빨간 처마 둘
	var tip := Vector3(0, 0, float(K.h))
	for sy in [-1.0, 1.0]:
		var o := Vector3(0, sy * t / 2.0, 0)
		p.face([Vector3(-hw, 0, eave) + o, Vector3(hw, 0, eave) + o, tip + o], Vector3(0, sy, 0), card2)
	var run := Vector3(hw + 0.16, 0, float(K.h) - eave + 0.12)
	for sx in [-1.0, 1.0]:
		var a := atan2(run.z, run.x)
		p.box(Vector3(sx * run.x / 2.0, 0, eave - 0.06 + run.z / 2.0), Vector3(run.length(), t + 0.16, 0.24), _col(K.roof), Basis(Vector3(0, 1, 0), sx * a))
	# 창틀: 흰 종이 테 (살아남는 자리)
	for q in [[Vector3(0, 0, z0 + 0.04), Vector3(1.24, t + 0.1, 0.13)], [Vector3(0, 0, z0 + 0.96), Vector3(1.24, t + 0.1, 0.13)], [Vector3(-0.54, 0, z0 + 0.5), Vector3(0.13, t + 0.1, 1.0)], [Vector3(0.54, 0, z0 + 0.5), Vector3(0.13, t + 0.1, 1.0)]]:
		p.box(q[0], q[1], _col(K.paper))
	for sy in [-1.0, 1.0]:
		var n := Vector3(0, sy, 0)
		var y: float = sy * (t / 2.0 + 0.012)
		var u := Vector3(1, 0, 0)
		var v := Vector3(0, 0, 1)
		# 덧창 둘 · 문 · 손잡이 · 매직으로 그은 벽돌 줄 · 테이프
		for sx in [-1.0, 1.0]:
			p.plate(Vector3(sx * 0.92, y, z0 + 0.5), u * 0.24, v * 0.46, n, ink)
			p.plate(Vector3(sx * 0.92, y * 1.05, z0 + 0.5), u * 0.19, v * 0.41, n, _col(K.shut))
			for i in 3:
				p.plate(Vector3(sx * 0.92, y * 1.1, z0 + 0.24 + i * 0.26), u * 0.14, v * 0.025, n, ink)
			p.plate(Vector3(sx * 1.08, y, 0.62), u * 0.26, v * 0.025, n, ink)
			p.plate(Vector3(sx * 1.2, y, 0.9), u * 0.2, v * 0.025, n, ink)
			p.plate(Vector3(sx * 1.14, y, 1.18), u * 0.25, v * 0.025, n, ink)
		p.plate(Vector3(0, y, 0.72), u * 0.4, v * 0.72, n, ink)
		p.plate(Vector3(0, y * 1.05, 0.7), u * 0.34, v * 0.68, n, _col(K.door))
		p.plate(Vector3(0.2, y * 1.1, 0.7), u * 0.06, v * 0.06, n, _col(K.knob))
		p.plate(Vector3(0, y, eave + 0.42), u * 0.2, v * 0.2, n, ink) # 다락 동그란 창 (그린 것)
		p.plate(Vector3(0, y * 1.05, eave + 0.42), u * 0.14, v * 0.14, n, _col(K.knob))
	# 골판지 옆면 줄
	for sx in [-1.0, 1.0]:
		for i in 5:
			p.plate(Vector3(sx * (hw + 0.004), 0, 0.4 + i * (eave - 0.6) / 4.0), Vector3(0, t * 0.5, 0), Vector3(0, 0, 0.05), Vector3(sx, 0, 0), _col(K.edge))
	return p


# 뽑힌 난간 w 칸 (원점 = 바닥 가운데, x = 뻗은 쪽): 벽돌 턱 + 초록 철망 기둥
static func rail_parts(w: int) -> City.Parts:
	var p := City.Parts.new()
	var brick := _col(FXC.COL.brick)
	var green := _col(FXC.COL.green)
	p.box(Vector3(0, 0, 0.42), Vector3(w - 0.04, 0.34, 0.84), brick)
	p.box(Vector3(0, 0, 0.9), Vector3(w + 0.06, 0.46, 0.14), _col(FXC.COL.dust))
	for i in w + 1:
		p.box(Vector3(-w / 2.0 + i + (0.06 if i == 0 else -0.06 if i == w else 0.0), 0, 1.42), Vector3(0.1, 0.1, 0.96), green)
	for z in [1.2, 1.5, 1.86]:
		p.box(Vector3(0, 0, z), Vector3(w, 0.07, 0.07), green)
	return p


# 뽑힌 블록 칸들: cells = [[x, y, z, 색 0xRRGGBB]…] (원점 = 바닥 가운데)
static func block_parts(cells: Array) -> City.Parts:
	var p := City.Parts.new()
	for c in cells:
		var at := Vector3(c[0], c[1], c[2] + 0.5)
		var k := _col(c[3])
		p.box(at, Vector3.ONE * 0.96, k, Basis(), [], k.lerp(Color.WHITE, 0.2))
	return p
