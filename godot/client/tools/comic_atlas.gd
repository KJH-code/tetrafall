# 만화 효과 그림판 (F1): 별판·잔타 별·먼지·고리·점구름·금·조각·집중 쐐기·철망·반짝을 한 장 (assets/fx/comic.png 1024×1024) 에 그림.
#   godot --headless --path godot/client -s res://tools/comic_atlas.gd      (그린 뒤 --import)
# 색을 안 굽고 몫만 넣음: R = 종이 흰색 몫 · G = 칸 색 몫 · 나머지 = 먹 · A = 모양 (fx/comic.gdshader 가 섞음). 칸 자리는 fx/fx_config.gd CELLS (8×8 눈금)
# 난수 씨앗이 정해져 있어 다시 그려도 같은 그림
extends SceneTree

const FXC := preload("res://fx/fx_config.gd")
const OUT := "res://assets/fx/comic.png"
const SIZE := 1024
const AA := 1.6 # 가장자리 부드러움 (화소)

var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
var rng := RandomNumberGenerator.new()


func _initialize() -> void:
	img.fill(Color(0, 0, 0, 0))
	for name in FXC.CELLS:
		rng.seed = hash(name)
		call("_" + str(name), _rect(name))
	var err := img.save_png(OUT)
	print("만화 그림판 %s (%d×%d) 오류 %d" % [OUT, SIZE, SIZE, err])
	quit(err)


static func _rect(name: String) -> Rect2i:
	var c: Array = FXC.CELLS[name]
	var u := SIZE / 8
	return Rect2i(c[0] * u, c[1] * u, c[2] * u, c[2] * u)


# 칸을 화소마다: f(칸 좌표 -1~1) → [모양 거리, 종이 몫, 칸 색 몫] (거리는 칸 좌표, 안이 음수)
func _fill(r: Rect2i, f: Callable) -> void:
	var px := 2.0 / r.size.x
	for y in r.size.y:
		for x in r.size.x:
			var v: Array = f.call(Vector2((x + 0.5) * px - 1.0, (y + 0.5) * px - 1.0))
			var a := clampf(0.5 - v[0] / (px * AA), 0.0, 1.0)
			img.set_pixel(r.position.x + x, r.position.y + y, Color(clampf(v[1], 0, 1), clampf(v[2], 0, 1), 0.0, a))


static func _in(d: float, px: float) -> float: # 거리 → 안쪽 몫
	return clampf(0.5 - d / (px * AA), 0.0, 1.0)


# 다각형까지의 거리 (안이 음수)
static func _poly(p: PackedVector2Array, q: Vector2) -> float:
	var best := INF
	var s := 1.0
	var j := p.size() - 1
	for i in p.size():
		var e := p[j] - p[i]
		var w := q - p[i]
		best = minf(best, (w - e * clampf(w.dot(e) / e.length_squared(), 0.0, 1.0)).length_squared())
		var c := [q.y >= p[i].y, q.y < p[j].y, e.x * w.y > e.y * w.x]
		if (c[0] and c[1] and c[2]) or (not c[0] and not c[1] and not c[2]):
			s = -s
		j = i
	return s * sqrt(best)


# 뾰족한 별: 가시 n 개, 가시 길이 r1 사이, 골 r0 사이, 각도를 흔듦
func _burst(n: int, r0: Vector2, r1: Vector2, wob := 0.3) -> PackedVector2Array:
	var out := PackedVector2Array()
	var off := rng.randf() * TAU
	for i in n:
		var a := off + TAU * (i + rng.randf_range(-wob, wob)) / n
		var b := off + TAU * (i + 0.5 + rng.randf_range(-wob, wob) * 0.6) / n
		out.append(Vector2.from_angle(a) * rng.randf_range(r1.x, r1.y))
		out.append(Vector2.from_angle(b) * rng.randf_range(r0.x, r0.y))
	return out


static func _scaled(p: PackedVector2Array, k: float) -> PackedVector2Array:
	var o := PackedVector2Array()
	for v in p:
		o.append(v * k)
	return o


# 별 한 장: 먹 테 → 칸 색 띠 → 종이 속 (속은 가시가 더 깊은 다른 별)
func _star(r: Rect2i, outer: PackedVector2Array, inner: PackedVector2Array, ink: float) -> void:
	var px := 2.0 / r.size.x
	_fill(r, func(q: Vector2) -> Array:
		var d := _poly(outer, q)
		if d > px * 2.0:
			return [d, 0.0, 0.0]
		var body := _in(d + ink, px)
		var core := _in(_poly(inner, q), px) * body
		return [d, core, body - core])


func _plate_a(r: Rect2i) -> void:
	_star(r, _burst(15, Vector2(0.46, 0.54), Vector2(0.64, 0.98)), _burst(15, Vector2(0.32, 0.38), Vector2(0.48, 0.68)), 0.016)


func _plate_b(r: Rect2i) -> void:
	_star(r, _burst(17, Vector2(0.46, 0.54), Vector2(0.62, 0.98)), _burst(15, Vector2(0.32, 0.38), Vector2(0.46, 0.7)), 0.016)


func _star_a(r: Rect2i) -> void:
	_star(r, _burst(8, Vector2(0.3, 0.38), Vector2(0.72, 0.95), 0.2), _burst(8, Vector2(0.16, 0.2), Vector2(0.4, 0.56), 0.2), 0.05)


func _star_b(r: Rect2i) -> void:
	_star(r, _burst(6, Vector2(0.28, 0.34), Vector2(0.75, 0.95), 0.2), _burst(6, Vector2(0.14, 0.18), Vector2(0.4, 0.56), 0.2), 0.05)


# 먼지 뭉치: 동그라미 여럿 + 아래쪽 망점 그늘 (칸 색)
func _puff(r: Rect2i, n: int) -> void:
	var cs := [[Vector2.ZERO, 0.5]]
	for i in n:
		var a := TAU * (i + rng.randf_range(-0.25, 0.25)) / n
		cs.append([Vector2.from_angle(a) * rng.randf_range(0.42, 0.54), rng.randf_range(0.27, 0.4)])
	var px := 2.0 / r.size.x
	_fill(r, func(q: Vector2) -> Array:
		var d := INF
		var lit := INF
		for c in cs:
			d = minf(d, q.distance_to(c[0]) - c[1])
			lit = minf(lit, q.distance_to(c[0] + Vector2(-0.12, -0.17)) - c[1] * 0.96)
		var body := _in(d + 0.05, px)
		var g := (Vector2(q.x + q.y, q.x - q.y) * 0.7071 / 0.115)
		var dot := Vector2(g.x - roundf(g.x), g.y - roundf(g.y)).length()
		var sh := body * clampf((lit + 0.02) / 0.03, 0.0, 1.0) * clampf((0.45 - dot) / 0.12, 0.0, 1.0)
		return [d, body - sh, sh])


func _puff_a(r: Rect2i) -> void:
	_puff(r, 7)


func _puff_b(r: Rect2i) -> void:
	_puff(r, 6)


# 손으로 그은 고리: 굵기가 다른 붓 자국 넷, 사이가 끊김. 종이 심 + 먹 테
func _ring(r: Rect2i) -> void:
	var px := 2.0 / r.size.x
	var arcs := []
	for i in 5:
		arcs.append([TAU * (i + rng.randf_range(-0.1, 0.1)) / 5.0, rng.randf_range(0.42, 0.56), rng.randf_range(0.05, 0.085), rng.randf_range(0.84, 0.88)])
	_fill(r, func(q: Vector2) -> Array:
		var d := INF
		for a in arcs:
			var t: float = wrapf(q.angle() - a[0], -PI, PI) / a[1]
			if absf(t) < 1.0:
				d = minf(d, absf(q.length() - a[3]) - a[2] * sqrt(1.0 - t * t))
		var core := _in(d + 0.028, px)
		return [d if d < INF else 1.0, core, 0.0])


# 점구름 (방귀·메아리·그늘): 가운데가 큰 망점, 테 없음
func _dots(r: Rect2i) -> void:
	var lump := [rng.randf() * TAU, rng.randf() * TAU]
	_fill(r, func(q: Vector2) -> Array:
		var s := 0.15
		var g := Vector2(q.x + q.y, q.x - q.y) * 0.7071 / s
		var c := Vector2(roundf(g.x), roundf(g.y))
		var w := Vector2(c.x + c.y, c.x - c.y) * 0.7071 * s # 점 가운데
		var ang := w.angle()
		var edge := 0.82 + 0.09 * sin(ang * 5.0 + lump[0]) + 0.06 * sin(ang * 3.0 + lump[1])
		var k := clampf((edge - w.length()) / 0.55, 0.0, 1.0)
		var rad := s * 0.49 * sqrt(k)
		return [q.distance_to(w) - rad if k > 0.02 else 1.0, 0.0, 1.0])


# 바닥·벽에 간 금 (먹): 가운데서 뻗는 꺾은 줄
func _crack(r: Rect2i) -> void:
	var segs := []
	for i in 7:
		var a := TAU * (i + rng.randf_range(-0.25, 0.25)) / 7.0
		var p := Vector2.from_angle(a) * 0.08
		var w := 0.055
		var n := rng.randi_range(2, 3)
		for j in n:
			a += rng.randf_range(-0.5, 0.5)
			var q := p + Vector2.from_angle(a) * rng.randf_range(0.2, 0.34)
			segs.append([p, q, w, w * 0.5])
			if j == 1:
				var b := a + (0.9 if i % 2 else -0.9)
				segs.append([p, p + Vector2.from_angle(b) * 0.2, w * 0.7, 0.0])
			p = q
			w *= 0.5
	_fill(r, func(q: Vector2) -> Array:
		var d := INF
		for s in segs:
			var e: Vector2 = s[1] - s[0]
			var t: float = clampf((q - s[0]).dot(e) / e.length_squared(), 0.0, 1.0)
			d = minf(d, q.distance_to(s[0] + e * t) - lerpf(s[2], s[3], t))
		return [d, 0.0, 0.0])


# 각진 조각 (먹 테 + 칸 색 + 밝은 모서리)
func _chip(r: Rect2i) -> void:
	var p := PackedVector2Array([Vector2(-0.8, -0.35), Vector2(-0.1, -0.85), Vector2(0.82, -0.3), Vector2(0.55, 0.62), Vector2(-0.45, 0.8)])
	var hi := PackedVector2Array([Vector2(-0.62, -0.32), Vector2(-0.1, -0.68), Vector2(0.55, -0.3), Vector2(-0.2, 0.02)])
	var px := 2.0 / r.size.x
	_fill(r, func(q: Vector2) -> Array:
		var d := _poly(p, q)
		var body := _in(d + 0.13, px)
		var h := _in(_poly(hi, q), px) * body * 0.75
		return [d, h, body - h])


# 쐐기 줄: 왼쪽 끝이 뾰족, 오른쪽이 굵음 (종이 + 얇은 먹 테). 길이 쪽으로 늘여 씀
func _wedge(r: Rect2i) -> void:
	var p := PackedVector2Array([Vector2(-0.98, 0.0), Vector2(0.9, -0.72), Vector2(0.97, 0.0), Vector2(0.86, 0.72)])
	var inner := PackedVector2Array([Vector2(-0.8, 0.0), Vector2(0.87, -0.5), Vector2(0.94, 0.0), Vector2(0.83, 0.5)]) # 길게 늘여 쓰므로 먹 테를 끝 쪽은 얇게, 옆은 두껍게
	var px := 2.0 / r.size.x
	_fill(r, func(q: Vector2) -> Array:
		return [_poly(p, q), _in(_poly(inner, q), px), 0.0])


# 철망 쪼가리: 마름모 그물 두어 칸 (칸 색 줄 + 먹 테)
func _wire(r: Rect2i) -> void:
	var px := 2.0 / r.size.x
	var segs := [[Vector2(-0.8, -0.1), Vector2(0.1, 0.8)], [Vector2(-0.3, -0.7), Vector2(0.75, 0.35)], [Vector2(-0.75, 0.45), Vector2(0.45, -0.75)], [Vector2(-0.1, 0.8), Vector2(0.85, -0.1)]]
	_fill(r, func(q: Vector2) -> Array:
		var d := INF
		for s in segs:
			var e: Vector2 = s[1] - s[0]
			d = minf(d, q.distance_to(s[0] + e * clampf((q - s[0]).dot(e) / e.length_squared(), 0.0, 1.0)) - 0.13)
		return [d, 0.0, _in(d + 0.07, px)])


# 낙사 별 반짝: 네 갈래 긴 별 + 짧은 사선 넷
func _twinkle(r: Rect2i) -> void:
	var p := PackedVector2Array()
	for i in 16:
		var l: float = 0.24 if i % 2 else (0.97 if i % 4 == 0 else 0.5)
		p.append(Vector2.from_angle(TAU * i / 16.0) * l)
	var px := 2.0 / r.size.x
	_fill(r, func(q: Vector2) -> Array:
		var d := _poly(p, q)
		var body := _in(d + 0.035, px)
		var core := _in(_poly(_scaled(p, 0.55), q), px) * body
		return [d, core, body - core])
