# 착지 신호 (P1, docs/remake/design.md 4절): 떨어질 자리 칸에 조각 색 망점이 남은 시간만큼 차오르고, 조각 바깥 윤곽엔 먹 테. 마지막 600ms 는 테가 굵어졌다 가늘어졌다 깜빡임.
# 내 머리 위 블록이면 그 조각 자리가 통째로 빨강. 그리는 곳 world/pieces_view.gd (칸 = shaders/print_land.gdshader, 테 = 띠 MultiMesh). 순수 계산만. 수치 core/print_config.gd LAND
extends RefCounted

const C := preload("res://core/config.gd")
const Co := preload("res://core/coords.gd")
const WC := preload("res://world/world_config.gd")
const PR := preload("res://core/print_config.gd")

const LIFT := 0.004 # 테는 채움 (WC.SHADOW_LIFT) 보다 이만큼 더 위
const DIRS := [[1, 0], [-1, 0], [0, 1], [0, -1]] # 변 방향 번호 0 +x · 1 −x · 2 +y · 3 −y


static func _have(cells: Array) -> Dictionary:
	var have := {}
	for c in cells:
		have[Vector2i(roundi(c[0]), roundi(c[1]))] = true
	return have


# 조각의 바깥 변: 그쪽에 같은 조각 칸이 없는 변만. cells = [[x, y, ...]] (같은 x·y 는 한 칸으로). 돌려줌 [[x, y, 방향 번호]]
static func outer_edges(cells: Array) -> Array:
	var have := _have(cells)
	var out := []
	for k in have:
		for d in DIRS.size():
			if not have.has(k + Vector2i(DIRS[d][0], DIRS[d][1])):
				out.append([k.x, k.y, d])
	return out


# 띠 조각들 [[가운데 x, 가운데 y, x 크기, y 크기]] (게임 좌표, 칸 왼쪽 아래가 x·y): 바깥 변마다 폭 w × 길이 1 띠를 칸 안쪽에,
# + 안으로 꺾이는 모서리 (두 이웃은 있고 대각선 칸이 없는 곳) 엔 w × w 조각 — 띠가 모서리에서 끊기지 않게
static func strips(cells: Array, w: float = PR.LAND.rim_w) -> Array:
	var out := []
	for e in outer_edges(cells):
		var dx: int = DIRS[e[2]][0]
		var dy: int = DIRS[e[2]][1]
		out.append([e[0] + 0.5 + dx * (0.5 - w / 2.0), e[1] + 0.5 + dy * (0.5 - w / 2.0), w if dx != 0 else 1.0, w if dy != 0 else 1.0])
	var have := _have(cells)
	for k in have:
		for sx in [-1, 1]:
			for sy in [-1, 1]:
				if have.has(k + Vector2i(sx, 0)) and have.has(k + Vector2i(0, sy)) and not have.has(k + Vector2i(sx, sy)):
					out.append([k.x + 0.5 + sx * (0.5 - w / 2.0), k.y + 0.5 + sy * (0.5 - w / 2.0), w, w])
	return out


# 띠 한 조각의 자리 (1×1 PlaneMesh 를 납작하게): z = 착지 높이
static func strip_xf(s: Array, land_z: float) -> Transform3D:
	return Transform3D(Basis().scaled(Vector3(s[2], 1.0, s[3])), Co.gxyz(s[0], s[1], land_z + WC.SHADOW_LIFT + LIFT))


# 한 조각의 띠 자리들
static func items(shadow: Array, land_z: float, w: float = PR.LAND.rim_w) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for s in strips(shadow, w):
		out.append(strip_xf(s, land_z))
	return out


# 남은 시간 (ms, 모르면 null) → 덮는 비율 0~1. 표 사이는 곧게
static func fill(eta) -> float:
	var tb: Array = PR.LAND.fill
	if eta == null or not is_finite(float(eta)) or float(eta) >= tb[0][0]:
		return tb[0][1]
	var t := maxf(float(eta), 0.0)
	for i in range(1, tb.size()):
		if t >= tb[i][0]:
			return lerpf(tb[i][1], tb[i - 1][1], (t - tb[i][0]) / (tb[i - 1][0] - tb[i][0]))
	return tb[-1][1]


# 간격 1 인 점 격자에서 반지름 r 인 점들이 덮는 넓이 (r > 0.5 면 이웃과 겹친 몫을 뺌)
static func cover(r: float) -> float:
	if r <= 0.5:
		return PI * r * r
	if r >= sqrt(0.5):
		return 1.0
	var a := acos(0.5 / r)
	return PI * r * r - 4.0 * r * r * (a - sin(a) * cos(a)) # 네 변 밖으로 나간 활꼴 넷


# 덮는 비율 → 점 반지름 (cover 의 거꾸로, 이분법)
static func radius(k: float) -> float:
	var lo := 0.0
	var hi := sqrt(0.5)
	if k >= 1.0:
		return hi + PR.DOT.aa # 가장자리 부드러움까지 다 덮음
	for i in 18:
		var m := (lo + hi) / 2.0
		if cover(m) < k:
			lo = m
		else:
			hi = m
	return (lo + hi) / 2.0


# 테 폭 (칸): 마지막 blink ms 동안 blink_ms 마다 굵게/가늘게
static func rim_width(eta) -> float:
	if eta == null or not is_finite(float(eta)) or float(eta) > PR.LAND.blink:
		return PR.LAND.rim_w
	return PR.LAND.rim_blink if int(maxf(float(eta), 0.0) / PR.LAND.blink_ms) % 2 == 0 else PR.LAND.rim_w
