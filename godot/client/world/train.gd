# 전철 (W1): 웃는 앞유리의 주황 통근 열차 두 칸 + 뒤로 끌리는 만화 속도선. 메시 하나 (면 둘: 몸통 + 먹선 · 속도선), 선로마다 같은 메시를 하나씩 놓음 (world/subway_view.gd).
# 모양은 앞머리 가운데 바닥이 원점, +y 가 가는 쪽. 자리는 docs/remake/interfaces-2.md C 의 sub 식 그대로. 수치·색 world/subway_config.gd TRAIN
extends RefCounted

const Co := preload("res://core/coords.gd")
const G3 := preload("res://shaders/g3.gd")
const City := preload("res://world/roof_city.gd")
const SC := preload("res://world/subway_config.gd")

# 속도선: 1초에 몇 번씩만 자리를 바꿈 (만화 컷처럼 뚝뚝). UV.x = 줄 번호
const STREAK := """
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never; // 깊이를 안 쓰면 그림자도 안 던짐
uniform float fps = 14.0;
uniform float slim = 4.0; // 이보다 가까우면 그만큼 가늘게 (칸) — 카메라 앞에서 흰 널빤지가 되지 않게
float h1(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void vertex() {
	float t = mod(floor(TIME * fps), 512.0);
	float a = h1(vec2(UV.x, t));
	VERTEX.z += a * 2.2;
	VERTEX.y += (h1(vec2(UV.x + 3.1, t)) - 0.5) * 0.24;
	if (h1(vec2(UV.x + 7.7, t)) < 0.3) VERTEX = vec3(0.0, 0.5, 6.0); // 이번 컷에는 없음 (몸통 속 한 점)
	else VERTEX += NORMAL * UV.y * clamp(-(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z / slim, 0.0, 1.0); // NORMAL 옆 방향 · UV.y 반폭
}
void fragment() { ALBEDO = COLOR.rgb; }
"""


# ---- 자리 (순수 계산)
# 출발한 지 t ms 때 앞머리의 y. t 가 음수면 아직 굴 속 (같은 식을 뒤로 이음)
static func front_y(dir: int, t: float, d: float, v: float) -> float:
	var s := t / 1000.0 * v
	return -1.0 + s if dir > 0 else d + 1.0 - s


# 꼬리까지 굴 속으로 사라지는 때 (ms)
static func gone_ms(d: float, v: float, length: float) -> float:
	return (d + 2.0 + float(SC.CITY.end) + float(SC.CITY.tunnel) + length) / v * 1000.0


# 앞머리가 굴 끝 벽을 뚫고 나오는 때 (음수 ms). 그전에는 굴 끝에서 작게 커져 옴
static func seen_ms(v: float) -> float:
	return -(float(SC.CITY.end) + float(SC.CITY.tunnel) - 1.5) / v * 1000.0


# 선로 [x0, x1] 의 전철 자리 (고도 변환). t = 출발한 지 ms. 안 보일 때면 null
static func place(lane: Array, dir: int, t: float, d: float, v: float, length: float):
	var see := seen_ms(v)
	if t < -SC.WARN_MS or t > gone_ms(d, v, length):
		return null
	var k := 1.0
	if t < see: # 굴 끝 벽 앞에서 커짐: 진짜 거리 ÷ 만큼 작게
		k = clampf(inverse_lerp(-SC.WARN_MS, see, t), 0.0, 1.0)
		k = lerpf(float(SC.TRAIN.far), 1.0, k * k)
	var x := (float(lane[0]) + float(lane[-1]) + 1.0) / 2.0
	var b := Basis(Vector3(0, 0, 1), 0.0 if dir > 0 else PI) * Basis.from_scale(Vector3(k, k, k))
	return Transform3D(City.TO_GODOT.basis * b * City.TO_GODOT.basis.inverse(), Co.gxyz(x, front_y(dir, maxf(t, see), d, v), 0.12 if k < 1.0 else 0.0))


# 고도 자리 at 이 전철 상자 속인가
static func inside(xf: Transform3D, at: Vector3, length: float) -> bool:
	var q := xf.affine_inverse() * at
	var r := float(SC.TRAIN.near)
	return absf(q.x) < float(SC.TRAIN.w) + r and q.y < float(SC.TRAIN.h) + r and q.y > -r and q.z > -r and q.z < length + r


# ---- 모양
static func _flat(p: City.Parts, pts: Array, n: Vector3, k: Color) -> void:
	var i0 := p.idx.size()
	p.face(pts, n, k)
	p.flats.append([i0, p.idx.size()])


static func _oval(p: City.Parts, c: Vector3, u: Vector3, v: Vector3, n: Vector3, k: Color, seg := 14) -> void:
	var pts := []
	for i in seg:
		var a := TAU * i / seg
		pts.append(c + u * cos(a) + v * sin(a))
	_flat(p, pts, n, k)


# 단면: 모서리를 깎은 네모 여덟 점 (앞에서 볼 때 오른쪽 아래부터 한 바퀴)
static func _ring(y: float, hw: float, z0: float, z1: float, ct: float, cb: float) -> Array:
	return [Vector3(hw - cb, y, z0), Vector3(hw, y, z0 + cb), Vector3(hw, y, z1 - ct), Vector3(hw - ct, y, z1), Vector3(ct - hw, y, z1), Vector3(-hw, y, z1 - ct), Vector3(-hw, y, z0 + cb), Vector3(cb - hw, y, z0)]


static func _mid(r: Array) -> Vector3:
	return (r[1] + r[2] + r[5] + r[6]) / 4.0


# 두 단면 사이 (a 가 앞). cols = 면 여덟의 색
static func _loft(p: City.Parts, a: Array, b: Array, cols: Array) -> void:
	var c := (_mid(a) + _mid(b)) / 2.0
	for i in 8:
		var j := (i + 1) % 8
		var pts := [a[i], a[j], b[j], b[i]]
		var n: Vector3 = (a[j] - a[i]).cross(b[i] - a[i])
		if n.length() < 1e-5:
			n = (a[j] - a[i]).cross(b[j] - a[j])
		n = n.normalized()
		if n.dot((a[i] + b[j]) / 2.0 - c) < 0.0:
			n = -n
		p.face(pts, n, cols[i], pts.map(func(q): return (Vector3(q.x, q.y - c.y, q.z - c.z) * Vector3(1.0, 0.15, 1.0)).normalized()))


static func _cap(p: City.Parts, r: Array, n: Vector3, k: Color) -> void:
	var c := _mid(r)
	p.face(r, n, k, r.map(func(q): return (q - c + n * 0.8).normalized()))


static func parts(length: float) -> City.Parts:
	var K: Dictionary = SC.TRAIN
	var p := City.Parts.new()
	var body := Co.color(K.body)
	var low := Co.color(K.low)
	var roof := Co.color(K.roof)
	var dark := Co.color(K.dark)
	var hw := float(K.w)
	var h := float(K.h)
	# 면 차례: 아래 모서리 · 오른쪽 · 위 모서리 · 지붕 · 위 모서리 · 왼쪽 · 아래 모서리 · 바닥
	var cols := [low, body, body, roof, body, body, low, dark]
	var snub := [low, body, body, body, body, body, low, dark]
	var car := float(K.car)
	var a := _ring(0.0, hw * 0.8, 0.34, 1.36, 0.1, 0.14)
	var b := _ring(-0.16, hw * 0.97, 0.24, 1.52, 0.1, 0.14)
	var c := _ring(-0.8, hw, 0.24, 2.62, 0.36, 0.12)
	var d := _ring(-1.35, hw, 0.24, h, 0.42, 0.12)
	_cap(p, a, Vector3(0, 1, 0), body)
	_loft(p, a, b, snub)
	_loft(p, b, c, snub)
	_loft(p, c, d, snub)
	var n := maxi(1, roundi((length + float(K.gap)) / (car + float(K.gap))))
	var step := (length + float(K.gap)) / n
	for i in n:
		var y0 := -step * i
		var y1 := y0 - (step - float(K.gap))
		var r0 := d if i == 0 else _ring(y0, hw, 0.24, h, 0.42, 0.12)
		var r1 := _ring(y1, hw, 0.24, h, 0.42, 0.12)
		if i > 0:
			_cap(p, r0, Vector3(0, 1, 0), low)
			_loft(p, _ring(y0 + float(K.gap), hw * 0.8, 0.5, h - 0.3, 0.3, 0.1), _ring(y0, hw * 0.8, 0.5, h - 0.3, 0.3, 0.1), [dark, dark, dark, dark, dark, dark, dark, dark]) # 이음 주름
		_loft(p, r0, r1, cols)
		_cap(p, r1, Vector3(0, -1, 0), low)
		_side(p, (y0 - 1.5) if i == 0 else y0, y1, i)
		for q in [0.3, 0.7]: # 지붕 냉방기 · 바퀴 대차
			var y := lerpf(r0[0].y, y1, q)
			p.box(Vector3(0, y, h + 0.08), Vector3(1.0, 1.1, 0.2), Co.color(K.roof_dark), Basis(), ["-z"])
			p.box(Vector3(0, y, 0.15), Vector3(1.5, 1.3, 0.24), dark, Basis(), ["-z", "+z"])
	_face(p)
	_tail(p, -length)
	return p


# 뒤: 창 하나 + 빨간 꼬리등 둘 + 크림 띠
static func _tail(p: City.Parts, y: float) -> void:
	var K: Dictionary = SC.TRAIN
	var n := Vector3(0, -1, 0)
	var put := func(x: float, z: float, hu: float, hv: float, o: float, k: Color): p.plate(Vector3(x, y - o, z), Vector3(hu, 0, 0), Vector3(0, 0, hv), n, k)
	var dark := Co.color(K.dark)
	put.call(0.0, 1.28, float(K.w) - 0.02, 0.11, 0.006, Co.color(K.band))
	put.call(0.0, 1.36, 0.34, 1.0, 0.012, dark) # 뒷문
	put.call(0.0, 1.36, 0.3, 0.96, 0.018, Co.color(K.band))
	put.call(0.0, 1.88, 0.2, 0.34, 0.024, Co.color(K.glass))
	for s: float in [-1.0, 1.0]:
		put.call(s * 0.63, 1.96, 0.2, 0.32, 0.012, dark)
		put.call(s * 0.63, 1.96, 0.16, 0.28, 0.018, Co.color(K.glass))
		_oval(p, Vector3(s * 0.66, y - 0.012, 0.72), Vector3(0.15, 0, 0), Vector3(0, 0, 0.15), n, dark, 12)
		_oval(p, Vector3(s * 0.66, y - 0.02, 0.72), Vector3(0.11, 0, 0), Vector3(0, 0, 0.11), n, Co.color(K.tail), 12)


# 옆면: 크림 띠 · 창 · 문 · 창 안 사람 머리
static func _side(p: City.Parts, y0: float, y1: float, seed_i: int) -> void:
	var K: Dictionary = SC.TRAIN
	var hw := float(K.w) + 0.006
	var dark := Co.color(K.dark)
	var n := maxi(3, int((y0 - y1) / 1.0))
	var w := (y0 - y1) / n
	for s: float in [-1.0, 1.0]:
		var out := Vector3(s, 0, 0)
		var x := s * hw
		p.plate(Vector3(x, (y0 + y1) / 2.0, 1.28), Vector3(0, (y0 - y1) / 2.0, 0), Vector3(0, 0, 0.11), out, Co.color(K.band))
		for i in n:
			var c := Vector3(x + s * 0.006, y0 - w * (i + 0.5), 0)
			var u := Vector3(0, w * 0.5, 0)
			if (i + seed_i) % 3 == 1: # 문
				p.plate(c + Vector3(0, 0, 1.36), u * 0.96, Vector3(0, 0, 1.0), out, dark)
				for q: float in [-0.5, 0.5]:
					p.plate(c + Vector3(s * 0.006, 0, 1.36) + u * q * 0.92, u * 0.41, Vector3(0, 0, 0.95), out, Co.color(K.band))
					p.plate(c + Vector3(s * 0.012, 0, 1.86) + u * q * 0.92, u * 0.26, Vector3(0, 0, 0.3), out, Co.color(K.glass))
				continue
			p.plate(c + Vector3(0, 0, 1.94), u * 0.86, Vector3(0, 0, 0.36), out, dark)
			p.plate(c + Vector3(s * 0.006, 0, 1.94), u * 0.78, Vector3(0, 0, 0.31), out, Co.color(K.glass))
			for q: float in [-0.42, 0.3]: # 창 안의 머리와 어깨
				if (i * 7 + int(q * 10.0) + seed_i) % 3 == 0:
					continue
				var m := c + Vector3(s * 0.011, 0, 1.63) + u * q
				p.plate(m + Vector3(0, 0, 0.09), u * 0.3, Vector3(0, 0, 0.09), out, Co.color(K.people))
				_oval(p, m + Vector3(0, 0, 0.28), Vector3(0, 0.115, 0), Vector3(0, 0, 0.13), out, Co.color(K.people), 8)
			_flat(p, [c + Vector3(s * 0.016, 0, 2.25) + u * 0.45, c + Vector3(s * 0.016, 0, 2.25) + u * 0.7, c + Vector3(s * 0.016, 0, 1.63) + u * 0.3, c + Vector3(s * 0.016, 0, 1.63) + u * 0.05], out, Co.color(K.glass_hi))


# 앞 얼굴: 비스듬한 앞유리 속 두 눈 + 이를 드러낸 웃음 + 전조등
static func _face(p: City.Parts) -> void:
	var K: Dictionary = SC.TRAIN
	var hw := float(K.w)
	var dark := Co.color(K.dark)
	var white := Co.color(K.eye)
	var a := Vector3(0, -0.16, 1.52) # 앞유리 비탈의 아래·위 가운데
	var b := Vector3(0, -0.8, 2.62)
	var up := (b - a).normalized()
	var n := Vector3(0, -up.z, up.y) * -1.0
	if n.y < 0.0:
		n = -n
	var ln := (b - a).length()
	var at := func(x: float, v: float, o: float) -> Vector3: return a + up * (ln * v) + Vector3(x, 0, 0) + n * o
	_flat(p, [at.call(-hw * 0.88, 0.05, 0.01), at.call(hw * 0.88, 0.05, 0.01), at.call(hw * 0.86, 0.6, 0.01), at.call(hw * 0.56, 0.95, 0.01), at.call(-hw * 0.56, 0.95, 0.01), at.call(-hw * 0.86, 0.6, 0.01)], n, dark)
	for s: float in [-1.0, 1.0]:
		_oval(p, at.call(s * 0.37, 0.47, 0.02), Vector3(0.31, 0, 0), up * 0.44, n, white, 16)
		_oval(p, at.call(s * 0.25, 0.4, 0.03), Vector3(0.13, 0, 0), up * 0.2, n, dark, 12)
		_oval(p, at.call(s * 0.21, 0.47, 0.035), Vector3(0.045, 0, 0), up * 0.06, n, white, 8)
		# 눈꺼풀 (안쪽이 낮은 비스듬한 판): 신나서 달려드는 얼굴
		_flat(p, [at.call(s * 0.03, 0.62, 0.04), at.call(s * 0.03, 0.97, 0.04), at.call(s * 0.72, 0.97, 0.04), at.call(s * 0.72, 0.8, 0.04)], n, Co.color(K.body))
		_flat(p, [at.call(s * 0.03, 0.62, 0.045), at.call(s * 0.03, 0.68, 0.045), at.call(s * 0.72, 0.86, 0.045), at.call(s * 0.72, 0.8, 0.045)], n, dark)
		# 전조등
		var f := Vector3(0, 1, 0)
		_oval(p, Vector3(s * 0.56, 0.01, 1.12), Vector3(0.17, 0, 0), Vector3(0, 0, 0.17), f, dark, 14)
		_oval(p, Vector3(s * 0.56, 0.02, 1.12), Vector3(0.125, 0, 0), Vector3(0, 0, 0.125), f, Co.color(K.lamp), 14)
	var f2 := Vector3(0, 1, 0)
	# 웃는 입: 먹 반달 + 흰 이
	var mouth := func(r: float, y: float, k: Color, cut: float):
		var pts := []
		for i in 13:
			var t := PI + PI * i / 12.0
			pts.append(Vector3(cos(t) * 0.56 * r, y, 0.98 - cut + sin(t) * 0.48 * r))
		_flat(p, pts, f2, k)
	mouth.call(1.0, 0.012, dark, 0.0)
	mouth.call(0.86, 0.02, white, 0.03)
	for i in 5:
		var x := (i - 2) * 0.185
		p.plate(Vector3(x, 0.03, 0.77), Vector3(0.013, 0, 0), Vector3(0, 0, 0.19), f2, dark)
	p.plate(Vector3(0, 0.03, 0.78), Vector3(0.46, 0, 0), Vector3(0, 0, 0.013), f2, dark)
	# 이마의 행선지 판 (비탈 위쪽)
	var a2 := Vector3(0, -0.8, 2.62)
	var b2 := Vector3(0, -1.35, float(K.h))
	var up2 := (b2 - a2).normalized()
	var n2 := Vector3(0, up2.z, -up2.y)
	var m := (a2 + b2) / 2.0
	p.plate(m + n2 * 0.01, Vector3(0.44, 0, 0), up2 * 0.24, n2, dark)
	p.plate(m + n2 * 0.016, Vector3(0.41, 0, 0), up2 * 0.21, n2, Co.color(K.eye))
	text(p, str(K.sign), m + n2 * 0.024, Vector3(-1, 0, 0), up2, n2, 0.3, dark)


# 글자를 납작한 면으로 (전철 행선지·역 이름판). u 는 읽는 사람의 오른쪽, v 는 위, h 는 글자 높이 (칸)
static func text(p: City.Parts, s: String, c: Vector3, u: Vector3, v: Vector3, n: Vector3, h: float, k: Color) -> void:
	var t := TextMesh.new()
	t.font = load(SC.FONT)
	t.font_size = 32
	t.pixel_size = h / 32.0
	t.depth = 0.0
	t.curve_step = 4.0
	t.text = s
	var arr := t.get_mesh_arrays()
	if arr.is_empty() or arr[Mesh.ARRAY_VERTEX] == null:
		return
	var pos: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var ix = arr[Mesh.ARRAY_INDEX]
	var i0 := p.pos.size()
	var j0 := p.idx.size()
	for q in pos:
		p.pos.append(c + u * q.x + v * q.y)
		p.nrm.append(n)
		p.col.append(k)
	for i in (ix.size() if ix != null else pos.size()):
		p.idx.append(i0 + (ix[i] if ix != null else i))
	p.flats.append([j0, p.idx.size()])


# 속도선 면: 꼬리 뒤로 끌리는 긴 칼날 + 옆구리·지붕을 스치는 짧은 칼날
static func _streaks(length: float) -> Array:
	var K: Dictionary = SC.TRAIN
	var r := RandomNumberGenerator.new()
	r.seed = 3
	var pos := PackedVector3Array()
	var nor := PackedVector3Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()
	var idx := PackedInt32Array()
	for i in int(K.streaks):
		var back := i % 2 == 0
		var l := r.randf_range(K.streak_len[0], K.streak_len[1]) * (1.0 if back else 0.6)
		var w := r.randf_range(K.streak_w[0], K.streak_w[1])
		var y := -length - 0.2 if back else -r.randf_range(1.0, length * 0.7)
		var s := 1.0 if i % 4 < 2 else -1.0
		var at := Vector3(r.randf_range(-0.85, 0.85), y, r.randf_range(0.5, float(K.h) - 0.1))
		var side := Vector3(0, 0, 1)
		if not back:
			at = Vector3(s * (float(K.w) + 0.07), y, r.randf_range(1.2, float(K.h) - 0.5)) if i % 6 != 5 else Vector3(r.randf_range(-0.6, 0.6), y, float(K.h) + 0.26)
			if i % 6 == 5:
				side = Vector3(1, 0, 0)
		var i0 := pos.size()
		for q in [[0.0, 0.0], [0.18, w], [0.18, -w], [1.0, 0.0]]: # 양 끝이 뾰족한 붓 자국
			pos.append(at - Vector3(0, l * q[0], 0))
			nor.append(side)
			uv.append(Vector2(i, q[1]))
			col.append(Co.color(K.streak))
		idx.append_array([i0, i0 + 1, i0 + 2, i0 + 1, i0 + 3, i0 + 2])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = City.TO_GODOT * pos
	arr[Mesh.ARRAY_NORMAL] = City.TO_GODOT * nor
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_COLOR] = col
	arr[Mesh.ARRAY_INDEX] = idx
	return arr


static func mesh(length: float) -> ArrayMesh:
	var K: Dictionary = SC.TRAIN
	var m := parts(length).mesh() # 닫힌 몸통이라 창·띠도 먹선 껍질과 같이 그려도 안 보임 → 그리기 하나
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _streaks(length))
	m.surface_set_material(0, G3.toon_material(Color.WHITE, {"vertex_color": true, "ink": K.ink_px, "dots": K.dots}))
	var s := Shader.new()
	s.code = STREAK
	var sm := ShaderMaterial.new()
	sm.shader = s
	sm.set_shader_parameter("fps", K.streak_fps)
	sm.set_shader_parameter("slim", K.streak_slim)
	m.surface_set_material(1, sm)
	m.custom_aabb = AABB(Vector3(-1.4, -0.2, -0.3), Vector3(2.8, 4.0, length + 10.5))
	return m
