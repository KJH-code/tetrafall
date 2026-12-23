# 만화 말칸: 종이 바탕 + 굵은 먹 테 + 흐림 없는 그림자, 네 꼭짓점을 고정 난수로 조금씩 어긋냄 (같은 seed 면 늘 같은 모양).
# 둥근 모서리·반투명·빛 없음. 눌림 (pressed) 이면 그림자 없이 PRESS 만큼 내려앉고 글도 같이 내려감.
# 만들 땐 ui_style.gd S.paper(kind, seed) — 여기선 그리기만
extends StyleBox

const P := preload("res://ui/paper_config.gd")

var kind := "pane"
var fill := P.PAPER
var ink := P.INK
var ink_w := 4.0
var shadow := Vector2(6, 7)
var jitter := P.JITTER
var seed_n := 0
var pressed := false
var slant_l := 0.0 # 왼 변: 위 꼭짓점을 안쪽 (+) 으로 — 대기실 캐릭터 칸 사이 사선
var slant_r := 0.0 # 오른 변: 아래 꼭짓점을 안쪽 (+) 으로 (− 면 위가 안쪽)
var dots = null # 아래로 갈수록 커지는 망점 {color, from (0 위~1 아래), step, r0, r1}
var tail := 0.0 # 왼쪽 말풍선 꼬리 길이 (0 없음), 자리 tail_at (칸 위에서 px)
var tail_at := 0.0


static func rnd(seed_v: int, i: int) -> float:
	return float(absi(hash([seed_v, i])) % 1000) / 999.0


# 네 꼭짓점 (왼쪽 위부터 시계 방향). 어긋남은 칸이 작으면 작게, 마주 보는 변이 반대로 기울어 사다리꼴 느낌
func corners(r: Rect2) -> PackedVector2Array:
	var a := minf(jitter, maxf(P.JITTER_MIN, minf(r.size.x, r.size.y) * P.JITTER_K)) if jitter > 0.0 else 0.0
	var s := 1.0 if rnd(seed_n, 9) < 0.5 else -1.0
	var o := func(i: int, sy: float) -> Vector2: return Vector2((rnd(seed_n, i) - 0.5) * a, sy * s * a * lerpf(0.35, 1.0, rnd(seed_n, i + 4)))
	var p := r.position + (P.PRESS * _k() if pressed else Vector2.ZERO)
	return PackedVector2Array([
		p + Vector2(maxf(slant_l, 0.0), 0) + o.call(0, 1.0),
		p + Vector2(r.size.x + minf(slant_r, 0.0), 0) + o.call(1, -1.0),
		p + r.size - Vector2(maxf(slant_r, 0.0), 0) + o.call(2, 1.0),
		p + Vector2(maxf(-slant_l, 0.0), r.size.y) + o.call(3, -1.0)])


# 눌림 깊이: 그림자가 작은 칸은 그만큼 얕게
func _k() -> float:
	return clampf(shadow.y / P.BIG[1].y, 0.35, 1.0)


func outline(r: Rect2) -> PackedVector2Array:
	var q := corners(r)
	if tail > 0.0:
		var y := clampf(tail_at, P.TAIL[1], maxf(P.TAIL[1], r.size.y - P.TAIL[1])) + r.position.y
		q.append(Vector2(r.position.x, y + P.TAIL[1] * 0.5))
		q.append(Vector2(r.position.x - tail, y + P.TAIL[1] * 0.3))
		q.append(Vector2(r.position.x, y - P.TAIL[1] * 0.5))
	return q


static func _closed(q: PackedVector2Array) -> PackedVector2Array:
	var c := q.duplicate()
	c.append(q[0])
	return c


# 그릴 것 모음: 채움·먹 테·망점을 삼각형 한 벌로 (망점 그림의 가운데 = 흰색이라 색만 칠함) → 칸 하나 = 그리기 한 번.
# (Z1 2026-12-23) 고도 polyline 은 부드러운 테 하나가 그리기 세 번이라 8명 판 사람 칸만 100번이 넘었음
class Batch extends RefCounted:
	var pts := PackedVector2Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()

	static var _dot_tex: ImageTexture = null

	# 부드러운 점 하나 (망점을 그림 한 장 + 네모들로 — 그리기 한 번)
	static func dot_tex() -> ImageTexture:
		if _dot_tex == null:
			var n := P.DOT_TEX
			var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
			for y in n:
				for x in n:
					var d := Vector2(x + 0.5 - n / 2.0, y + 0.5 - n / 2.0).length()
					img.set_pixel(x, y, Color(1, 1, 1, clampf((n / 2.0 - 1.0 - d) / 3.0, 0.0, 1.0)))
			_dot_tex = ImageTexture.create_from_image(img)
		return _dot_tex

	func add(p: PackedVector2Array, c: PackedColorArray, tri: PackedInt32Array) -> void:
		var b := pts.size()
		pts.append_array(p)
		cols.append_array(c)
		for i in p.size():
			uvs.append(Vector2(0.5, 0.5))
		for i in tri:
			idx.append(b + i)

	func fill(q: PackedVector2Array, c: Color) -> void:
		var tri := Geometry2D.triangulate_polygon(q)
		if tri.is_empty():
			return
		var cs := PackedColorArray()
		cs.resize(q.size())
		cs.fill(c)
		add(q, cs, tri)

	# 닫힌 먹 테: 안쪽 흐림 → 안쪽 → 바깥 → 바깥 흐림 네 겹의 띠. 너무 뾰족한 꼭짓점이 있으면 거짓 (부르는 쪽이 예전 polyline 으로)
	func outline(q: PackedVector2Array, c: Color, w: float) -> bool:
		var n := q.size()
		var out := PackedVector2Array()
		var cs := PackedColorArray()
		var clear := Color(c, 0.0)
		for i in n:
			var d0 := (q[i] - q[(i + n - 1) % n]).normalized()
			var d1 := (q[(i + 1) % n] - q[i]).normalized()
			var m := d0.orthogonal() + d1.orthogonal()
			if d0 == Vector2.ZERO or d1 == Vector2.ZERO or m.length() < 2.0 / P.MITER_MAX:
				return false
			m *= 2.0 / m.length_squared()
			var h := w * 0.5
			for o in [-h - P.FEATHER, -h, h, h + P.FEATHER]:
				out.append(q[i] + m * o)
			cs.append_array(PackedColorArray([clear, c, c, clear]))
		var tri := PackedInt32Array()
		for i in n:
			var a := i * 4
			var b := ((i + 1) % n) * 4
			for j in 3:
				tri.append_array([a + j, a + j + 1, b + j + 1, a + j, b + j + 1, b + j])
		add(out, cs, tri)
		return true

	# 부드러운 선 하나
	func line(a: Vector2, b: Vector2, c: Color, w: float) -> void:
		var m := (b - a).normalized().orthogonal()
		var h := w * 0.5
		var out := PackedVector2Array()
		for at in [a, b]:
			for o in [-h - P.FEATHER, -h, h, h + P.FEATHER]:
				out.append(at + m * o)
		var clear := Color(c, 0.0)
		add(out, PackedColorArray([clear, c, c, clear, clear, c, c, clear]), PackedInt32Array([0, 1, 5, 0, 5, 4, 1, 2, 6, 1, 6, 5, 2, 3, 7, 2, 7, 6]))

	func dot(at: Vector2, rad: float, c: Color) -> void:
		var b := pts.size()
		for q in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			pts.append(at + q * rad)
			uvs.append((q + Vector2.ONE) * 0.5)
			cols.append(c)
		idx.append_array([b, b + 1, b + 2, b, b + 2, b + 3])

	func flush(ci: RID) -> void:
		if not idx.is_empty():
			RenderingServer.canvas_item_add_triangle_array(ci, idx, pts, cols, uvs, PackedInt32Array(), PackedFloat32Array(), dot_tex().get_rid())
		pts.clear()
		uvs.clear()
		cols.clear()
		idx.clear()


# 채움 + 먹 테. bat 이 있으면 거기에 모으기만 (순서 그대로), 없으면 바로 그림
static func poly(ci: RID, q: PackedVector2Array, fill_c: Color, ink_c: Color, w: float, bat: Batch = null) -> void:
	var b := bat if bat != null else Batch.new()
	if fill_c.a > 0.0:
		b.fill(q, fill_c)
	if w > 0.0 and not b.outline(q, ink_c, w):
		b.flush(ci)
		RenderingServer.canvas_item_add_polyline(ci, _closed(q), PackedColorArray([ink_c]), w, true)
	if bat == null:
		b.flush(ci)


# 네모 r 안 망점 (45° 엇갈린 격자, 위 r0 → 아래 r1). clip 이 있으면 그 안에 든 점만. bat 은 poly 와 같음
static func dot_field(ci: RID, r: Rect2, c: Color, step: float, r0: float, r1: float, clip := PackedVector2Array(), bat: Batch = null) -> void:
	var b := bat if bat != null else Batch.new()
	var rows := int(ceil(r.size.y / (step * 0.5)))
	var n := int(ceil(r.size.x / step)) + 1
	for y in rows:
		var rad := lerpf(r0, r1, (y + 0.5) / rows)
		for x in n:
			var at := r.position + Vector2((x + (0.5 if y % 2 == 1 else 0.0)) * step, y * step * 0.5)
			if clip.is_empty() or Geometry2D.is_point_in_polygon(at, clip):
				b.dot(at, rad, c)
	if bat == null:
		b.flush(ci)


func _draw(ci: RID, r: Rect2) -> void:
	var b := Batch.new()
	put(ci, r, b)
	b.flush(ci)


# 칸 모양을 bat 에 모음 (그 위에 더 그려 한 번에 낼 때는 이걸 직접 부름 — hud.gd 사람 칸)
func put(ci: RID, r: Rect2, b: Batch) -> void:
	var q := outline(r)
	if shadow != Vector2.ZERO and not pressed:
		var s := PackedVector2Array()
		for v in q:
			s.append(v + shadow)
		poly(ci, s, P.INK, P.INK, ink_w, b)
	poly(ci, q, fill, ink, 0.0, b)
	if dots is Dictionary:
		var f: float = dots.get("from", 0.5)
		var inner := Geometry2D.offset_polygon(corners(r), -ink_w * 0.5)
		if not inner.is_empty():
			dot_field(ci, Rect2(r.position + Vector2(0, r.size.y * f), Vector2(r.size.x, r.size.y * (1.0 - f))), dots.color, dots.get("step", P.DOTS[0]), dots.get("r0", P.DOTS[1]), dots.get("r1", P.DOTS[2]), inner[0], b)
	poly(ci, q, Color(0, 0, 0, 0), ink, ink_w, b)


func _get_draw_rect(r: Rect2) -> Rect2:
	var g := r.grow(ink_w + jitter)
	g.size += shadow
	g.position.x -= tail
	g.size.x += tail
	return g


# 글 여백. 눌린 칸은 글도 같이 내려감 (최소 크기는 그대로)
func pad(h: float, v: float) -> StyleBox:
	var d: Vector2 = P.PRESS * _k() if pressed else Vector2.ZERO
	content_margin_left = h + d.x
	content_margin_right = maxf(h - d.x, 0.0)
	content_margin_top = v + d.y
	content_margin_bottom = maxf(v - d.y, 0.0)
	return self
