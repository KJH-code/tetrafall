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

static var _dot_tex: ImageTexture = null


static func rnd(seed_v: int, i: int) -> float:
	return float(absi(hash([seed_v, i])) % 1000) / 999.0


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


static func poly(ci: RID, q: PackedVector2Array, fill_c: Color, ink_c: Color, w: float) -> void:
	if fill_c.a > 0.0:
		RenderingServer.canvas_item_add_polygon(ci, q, PackedColorArray([fill_c]))
	if w > 0.0:
		RenderingServer.canvas_item_add_polyline(ci, _closed(q), PackedColorArray([ink_c]), w, true)


# 네모 r 안 망점 (45° 엇갈린 격자, 위 r0 → 아래 r1). clip 이 있으면 그 안에 든 점만
static func dot_field(ci: RID, r: Rect2, c: Color, step: float, r0: float, r1: float, clip := PackedVector2Array()) -> void:
	var pts := PackedVector2Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var rows := int(ceil(r.size.y / (step * 0.5)))
	var n := int(ceil(r.size.x / step)) + 1
	for y in rows:
		var rad := lerpf(r0, r1, (y + 0.5) / rows)
		for x in n:
			var at := r.position + Vector2((x + (0.5 if y % 2 == 1 else 0.0)) * step, y * step * 0.5)
			if not clip.is_empty() and not Geometry2D.is_point_in_polygon(at, clip):
				continue
			var b := pts.size()
			for q in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				pts.append(at + q * rad)
				uvs.append((q + Vector2.ONE) * 0.5)
				cols.append(c)
			idx.append_array([b, b + 1, b + 2, b, b + 2, b + 3])
	if not idx.is_empty():
		RenderingServer.canvas_item_add_triangle_array(ci, idx, pts, cols, uvs, PackedInt32Array(), PackedFloat32Array(), dot_tex().get_rid())


func _draw(ci: RID, r: Rect2) -> void:
	var q := outline(r)
	if shadow != Vector2.ZERO and not pressed:
		var s := PackedVector2Array()
		for v in q:
			s.append(v + shadow)
		poly(ci, s, P.INK, P.INK, ink_w)
	poly(ci, q, fill, ink, 0.0)
	if dots is Dictionary:
		var f: float = dots.get("from", 0.5)
		var inner := Geometry2D.offset_polygon(corners(r), -ink_w * 0.5)
		if not inner.is_empty():
			dot_field(ci, Rect2(r.position + Vector2(0, r.size.y * f), Vector2(r.size.x, r.size.y * (1.0 - f))), dots.color, dots.get("step", P.DOTS[0]), dots.get("r0", P.DOTS[1]), dots.get("r1", P.DOTS[2]), inner[0])
	poly(ci, q, Color(0, 0, 0, 0), ink, ink_w)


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
