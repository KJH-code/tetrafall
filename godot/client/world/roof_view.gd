# 옥상 맵 모습 (W1): 스냅샷 roof 객체 (docs/remake/interfaces.md 3절) → 타일 바닥·벽돌 난간 + 철망·금·구멍 끝 빗금 띠·소품·무너지는 줄, 뒤에 도시 (roof_city.gd).
# 상태로만 그림 (중간에 들어와도 맞음): edge 가 늘면 그 줄이 떨어지고, 난간 글자가 0 이 되면 벽돌이 튐. 이벤트는 방향·흔들림만 더함.
# 난간·소품 칸 (격자 값 TERRAIN) 은 여기서 그리므로 skip 에 넣어 격자 그리기 (grid_view) 가 건너뜀. 수치·색 WC.ROOF·WC.ROOF_PROP
# 맵 뷰 셋 (roof·subway·site) 이 같은 변수·함수를 가짐 — 약속은 docs/remake/interfaces-2.md H, 켜고 끄기는 world.gd map_view
extends Node3D

const C := preload("res://core/config.gd")
const Co := preload("res://core/coords.gd")
const WC := preload("res://world/world_config.gd")
const City := preload("res://world/roof_city.gd")
const Cells := preload("res://world/cells.gd")
const G3 := preload("res://shaders/g3.gd")
const PR := preload("res://core/print_config.gd")
const Cam := preload("res://world/cam_math.gd")

# 철망: 마름모 줄만 칠하고 나머지는 비침. 줄은 화면에서 px 아래로 안 가늘어지고, 멀어서 줄이 뭉개지면 고른 옅은 색. INSTANCE_CUSTOM.x = 1 이면 찢어진 구멍
const FENCE_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;
uniform vec4 col : source_color;
uniform vec4 look; // 칸마다 마름모 · 줄 px · 줄 폭 (칸) · 진하기
varying vec3 wp;
varying float torn;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	torn = INSTANCE_CUSTOM.x;
}
void fragment() {
	float a = wp.x + wp.z;
	vec2 p = vec2(a + wp.y, a - wp.y) * look.x * 0.5;
	vec2 fw = fwidth(p) + 1e-5;
	vec2 w = max(vec2(look.z * look.x * 0.35), fw * look.y * VIEWPORT_SIZE.y / 720.0 * 0.5);
	vec2 d = abs(fract(p - 0.5) - 0.5);
	vec2 l = 1.0 - smoothstep(w - fw * 0.5, w + fw * 0.5, d);
	float k = mix(max(l.x, l.y), 0.42, smoothstep(0.3, 0.6, max(fw.x, fw.y)));
	if (torn > 0.5) {
		vec2 h = vec2(UV.x - 0.55, UV.y - 0.45) * vec2(1.0, 0.8);
		float ang = atan(h.y, h.x);
		if (length(h) < 0.27 + 0.07 * sin(ang * 5.0) + 0.04 * sin(ang * 9.0 + 1.0)) discard;
	}
	ALBEDO = col.rgb;
	ALPHA = k * look.w;
}
"""

var floor_mesh: MeshInstance3D = null # 바닥판 (world.gd 가 grid_view 것을 줌, 없으면 스스로 만듦) — 무너지면 줄어듦
var grid_fn := Callable() # () -> PackedByteArray 지금 격자 (떨어지는 줄에 쌓여 있던 블록 색)
var skip := {} # 여기서 그리는 격자 칸 번호
var skip_ver := 0 # skip 이 바뀐 번 수
var low := false
var field := Vector3i.ZERO
var edge := 0
var rails := ""
var props: Array = []
var warn := -1.0 # 다음 줄이 무너지기까지 (ms), 없으면 −1

var city := MeshInstance3D.new()
var city_flat := MeshInstance3D.new() # 도시의 창·차선 (먹선 없음)
var body := MeshInstance3D.new()
var prop_mesh := MeshInstance3D.new()
var brick := MultiMeshInstance3D.new()
var brick_crack := MultiMeshInstance3D.new()
var frame := MultiMeshInstance3D.new()
var wire := MultiMeshInstance3D.new()
var strip := MultiMeshInstance3D.new()
var stump := MultiMeshInstance3D.new()
var warn_tiles := MultiMeshInstance3D.new()
var fall_tiles := MultiMeshInstance3D.new()
var fall_brick := MultiMeshInstance3D.new()
var fall_box := MultiMeshInstance3D.new()
var bits := MultiMeshInstance3D.new()

var _on := false
var _own_floor := false
var _t := 0.0
var _city_key := ""
var _inner := -1 # 지금 바닥판이 깔린 안쪽 여백
var _grid_last := PackedByteArray()
var _skip_key := ""
var _falls: Array = [] # {mm, i, xf, delay, axis} · 소품은 {node, …}
var _fall_t := -1.0
var _bits: Array = [] # {p, v, r, s, c, t}
var _wobble := {} # 칸 → 남은 ms
var _burst := {} # 이벤트로 이미 튄 칸
var _rng := RandomNumberGenerator.new()


static func is_map(st: Dictionary) -> bool:
	return str((st.get("map", {}) as Dictionary).get("id", "") if st.get("map") is Dictionary else "") == WC.ROOF_MAP


# ---- 순수 계산 (테스트 tests/comic/test_roof.gd)
static func rail_count(w: int, d: int) -> int:
	return 2 * (w - 1) + 2 * (d - 1)


# 난간 글자열 i 번째의 칸: (0,0) → (W−1,0) → (W−1,D−1) → (0,D−1) → (0,1) 한 바퀴
static func rail_xy(i: int, w: int, d: int) -> Vector2i:
	if i < w - 1:
		return Vector2i(i, 0)
	i -= w - 1
	if i < d - 1:
		return Vector2i(w - 1, i)
	i -= d - 1
	if i < w - 1:
		return Vector2i(w - 1 - i, d - 1)
	return Vector2i(0, d - 1 - (i - (w - 1)))


static func rail_index(x: int, y: int, w: int, d: int) -> int:
	if y == 0 and x < w - 1:
		return x
	if x == w - 1 and y < d - 1:
		return w - 1 + y
	if y == d - 1 and x > 0:
		return w - 1 + d - 1 + (w - 1 - x)
	if x == 0:
		return 2 * (w - 1) + d - 1 + (d - 1 - y)
	return -1


# 그 칸이 접한 바깥쪽 방향들 (모퉁이는 둘)
static func rail_sides(x: int, y: int, w: int, d: int) -> Array:
	var out := []
	if y == 0:
		out.append(Vector2i(0, -1))
	if x == w - 1:
		out.append(Vector2i(1, 0))
	if y == d - 1:
		out.append(Vector2i(0, 1))
	if x == 0:
		out.append(Vector2i(-1, 0))
	return out


# 바깥에서 ring 번째 줄의 칸 전부
static func ring_cells(w: int, d: int, ring: int) -> Array:
	var out := []
	for y in range(ring, d - ring):
		for x in range(ring, w - ring):
			if x == ring or y == ring or x == w - 1 - ring or y == d - 1 - ring:
				out.append(Vector2i(x, y))
	return out


static func tiles_left(w: int, d: int, e: int) -> int:
	return maxi(0, w - 2 * e) * maxi(0, d - 2 * e)


# 난간·소품이 차지한 격자 칸 번호 (난간 2칸 높이, 0 이 아닌 글자만)
static func cells_of(roof: Dictionary, f: Vector3i, rail_h := 2) -> Dictionary:
	var out := {}
	var s := str(roof.get("rails", ""))
	if int(roof.get("edge", 0)) == 0:
		for i in mini(s.length(), rail_count(f.x, f.y)):
			if s[i] != "0":
				var c := rail_xy(i, f.x, f.y)
				for z in rail_h:
					out[(z * f.y + c.y) * f.x + c.x] = true
	for p in roof.get("props", []):
		for z in int(p.h):
			for y in range(int(p.y), int(p.y) + int(p.d)):
				for x in range(int(p.x), int(p.x) + int(p.w)):
					out[(z * f.y + y) * f.x + x] = true
	return out


# ---- 만들기
func _ready() -> void:
	_build()
	visible = _on


func _build() -> void:
	if brick.multimesh != null:
		return
	_rng.seed = 7
	var R: Dictionary = WC.ROOF
	var solid := G3.toon_material(Color.WHITE, {"vertex_color": true, "dot_world": true, "ink": R.ink_px, "dots": R.dots})
	var flat := G3.toon_material(Color.WHITE, {"vertex_color": true, "dot_world": true, "ink": 0.0, "dots": R.dots})
	city.material_override = G3.toon_material(Color.WHITE, {"vertex_color": true, "dot_world": true, "ink": WC.CITY.ink_px})
	(city.material_override as ShaderMaterial).set_shader_parameter("flat_two", WC.CITY.flat) # 도시·우리 건물 벽·먼 배경: 점 없이 2단 색 (사람·블록만 눈에 띄게)
	city.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	city_flat.material_override = G3.toon_material(Color.WHITE, {"vertex_color": true, "dot_world": true, "ink": 0.0})
	(city_flat.material_override as ShaderMaterial).set_shader_parameter("flat_two", WC.CITY.flat)
	city_flat.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.material_override = city.material_override
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	prop_mesh.material_override = solid
	for n in [city, city_flat, body, prop_mesh]:
		add_child(n)
	for q in [[brick, false], [brick_crack, true]]: # 벽돌 무늬 네모는 먹선 없는 재질 (표면 둘)
		_mm(q[0], brick_mesh(q[1]), null, true)
		(q[0].multimesh.mesh as ArrayMesh).surface_set_material(0, solid)
		(q[0].multimesh.mesh as ArrayMesh).surface_set_material(1, flat)
	_mm(frame, frame_mesh(), solid)
	_mm(wire, wire_mesh(), fence_material(), false, true)
	_mm(strip, strip_mesh(), flat)
	_mm(stump, stump_mesh(), solid)
	_mm(warn_tiles, warn_mesh(), solid)
	_mm(fall_tiles, warn_mesh(), solid)
	_mm(fall_brick, brick.multimesh.mesh, null)
	_mm(fall_box, G3.print_piece_mesh(), G3.print_piece_material({"ink": PR.INK_PX.stack}), true)
	var bm := City.Parts.new()
	bm.box(Vector3.ZERO, Vector3.ONE, Color.WHITE)
	_mm(bits, bm.mesh(), solid, true)
	for n in [wire, strip]:
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _mm(n: MultiMeshInstance3D, mesh: Mesh, mat: Material, colors := false, custom := false) -> void:
	var m := MultiMesh.new()
	m.transform_format = MultiMesh.TRANSFORM_3D
	m.use_colors = colors
	m.use_custom_data = custom
	m.mesh = mesh
	n.multimesh = m
	n.material_override = mat
	n.visible = false
	add_child(n)


static func fence_material() -> ShaderMaterial:
	var s := Shader.new()
	s.code = FENCE_SHADER
	var m := ShaderMaterial.new()
	m.shader = s
	var R: Dictionary = WC.ROOF
	m.set_shader_parameter("col", Co.color(R.fence).darkened(0.12))
	m.set_shader_parameter("look", Vector4(R.mesh_cells, R.mesh_px[0], R.mesh_px[1], R.mesh_a))
	return m


# 난간 조각들은 칸 가운데 바닥이 원점, +y = 바깥
static func brick_mesh(cracked: bool) -> ArrayMesh:
	var R: Dictionary = WC.ROOF
	var p := City.Parts.new()
	var k := Co.color(R.brick)
	var dk := Co.color(R.brick_dark)
	var ink := Co.color(R.ink)
	var ch := float(R.cope_h)
	var y := 0.5 - float(R.brick_in)
	p.box(Vector3(0, 0, (1.0 - ch) / 2.0), Vector3(1.0, y * 2.0, 1.0 - ch), k, Basis(), ["-z"])
	# 짙은 벽돌 몇 장 (만화처럼 군데군데)
	for s in [-1.0, 1.0]:
		var n := Vector3(0, s, 0)
		for q in [[-0.31, 0.7], [-0.07, 0.53], [0.27, 0.2], [0.02, 0.2], [0.35, 0.66]]:
			p.plate(Vector3(q[0] * s, s * (y + 0.004), q[1]), Vector3(0.115, 0, 0), Vector3(0, 0, 0.06), n, dk)
		n = Vector3(s, 0, 0)
		for q in [[-0.25, 0.66], [0.1, 0.45], [0.24, 0.2]]:
			p.plate(Vector3(s * 0.504, q[0], q[1]), Vector3(0, 0.12, 0), Vector3(0, 0, 0.06), n, dk)
	if not cracked:
		p.box(Vector3(0, 0, 1.0 - ch / 2.0), Vector3(1.0, 1.0, ch), Co.color(R.cope))
		return p.mesh("flat", p.mesh("body"))
	# 금: 갓돌이 두 토막으로 갈라져 기울고, 앞뒤 벽에 먹 갈라짐
	p.box(Vector3(-0.27, 0, 1.0 - ch / 2.0 - 0.01), Vector3(0.44, 1.02, ch), Co.color(R.cope), Basis(Vector3(0, 1, 0), 0.07))
	p.box(Vector3(0.28, 0.05, 1.0 - ch / 2.0 - 0.05), Vector3(0.4, 0.98, ch), Co.color(R.cope), Basis(Vector3(0, 1, 0), -0.16) * Basis(Vector3(0, 0, 1), 0.08))
	for s in [-1.0, 1.0]:
		var line := [Vector2(0.03, 0.92), Vector2(-0.1, 0.7), Vector2(0.09, 0.52), Vector2(-0.07, 0.3), Vector2(0.05, 0.04)]
		var wd := [0.1, 0.07, 0.075, 0.05, 0.015]
		for i in 4:
			_seg(p, line[i], line[i + 1], wd[i], wd[i + 1], s, y + 0.008, ink)
		_seg(p, line[1], Vector2(-0.36, 0.52), 0.05, 0.01, s, y + 0.008, ink)
		_seg(p, line[2], Vector2(0.38, 0.4), 0.055, 0.01, s, y + 0.008, ink)
		_seg(p, line[3], Vector2(-0.33, 0.14), 0.04, 0.01, s, y + 0.008, ink)
	return p.mesh("flat", p.mesh("body"))


static func _seg(p: City.Parts, a: Vector2, b: Vector2, wa: float, wb: float, s: float, y: float, k: Color) -> void:
	var t := (b - a).normalized().orthogonal()
	var pts := []
	for q in [a - t * wa * 0.5, b - t * wb * 0.5, b + t * wb * 0.5, a + t * wa * 0.5]:
		pts.append(Vector3(q.x * s, s * y, q.y))
	p.face(pts, Vector3(0, s, 0), k)


# 철망 틀: 기둥 둘 (이웃과 겹침) + 윗대·아랫대
static func frame_mesh() -> ArrayMesh:
	var R: Dictionary = WC.ROOF
	var p := City.Parts.new()
	var k := Co.color(R.fence)
	var y := -0.5 + float(R.fence_at)
	var b := float(R.post)
	var top := float(R.fence_top)
	for x in [-0.5, 0.5]:
		p.box(Vector3(x, y, (1.0 + top + 0.04) / 2.0), Vector3(b * 1.5, b * 1.5, top + 0.04 - 1.0), k, Basis(), ["-z"])
	p.box(Vector3(0, y, top - b * 0.5), Vector3(1.0, b, b), k, Basis(), ["-x", "+x"]) # 양 끝은 기둥 속
	p.box(Vector3(0, y, 1.06), Vector3(1.0, b * 0.7, b * 0.7), k, Basis(), ["-x", "+x"])
	return p.mesh()


static func wire_mesh() -> ArrayMesh:
	var R: Dictionary = WC.ROOF
	var y := -0.5 + float(R.fence_at)
	var top := float(R.fence_top)
	var pos := PackedVector3Array()
	var uv := PackedVector2Array()
	for q in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
		pos.append(Vector3(q.x - 0.5, y, lerpf(1.0, top, q.y)))
		uv.append(q)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = City.TO_GODOT * pos
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


# 비스듬한 띠 (45도, 간격 0.5 칸 → 이웃 칸과 이어짐)를 네모 안에: x0~x1 × y0~y1
static func _hatch(p: City.Parts, x0: float, x1: float, y0: float, y1: float, z: float, k: Color, w := 0.25) -> void:
	var box := PackedVector2Array([Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)])
	for i in range(-4, 5):
		var s := i * 0.5
		var band := PackedVector2Array([Vector2(s - 3.0, -3.0), Vector2(s - 3.0 + w, -3.0), Vector2(s + 3.0 + w, 3.0), Vector2(s + 3.0, 3.0)])
		for poly in Geometry2D.intersect_polygons(box, band):
			var pts := []
			for q in poly:
				pts.append(Vector3(q.x, q.y, z))
			p.face(pts, Vector3(0, 0, 1), k)


# 구멍 끝: 노랑·먹 빗금 띠
static func strip_mesh() -> ArrayMesh:
	var R: Dictionary = WC.ROOF
	var p := City.Parts.new()
	var y0 := 0.5 - float(R.stripe_w)
	p.plate(Vector3(0, (0.5 + y0) / 2.0, 0.012), Vector3(0.5, 0, 0), Vector3(0, float(R.stripe_w) / 2.0, 0), Vector3(0, 0, 1), Co.color(R.stripe[0]))
	_hatch(p, -0.5, 0.5, y0, 0.5, 0.02, Co.color(R.stripe[1]))
	return p.mesh()


# 부서진 자리: 바닥에 남은 낮은 벽돌 조각 (발에 안 걸리는 높이)
static func stump_mesh() -> ArrayMesh:
	var R: Dictionary = WC.ROOF
	var p := City.Parts.new()
	var k := Co.color(R.brick)
	for q in [[-0.42, 0.1, 0.16, 0.24, 0.16, 0.3], [0.41, 0.2, 0.18, 0.22, 0.13, -0.4], [-0.2, 0.36, 0.2, 0.12, 0.08, 0.9], [0.14, 0.12, 0.13, 0.1, 0.07, 0.2], [-0.32, -0.2, 0.12, 0.1, 0.07, 1.2], [0.3, -0.12, 0.16, 0.1, 0.06, -0.8]]:
		p.box(Vector3(q[0], q[1], q[4] / 2.0), Vector3(q[2], q[3], q[4]), k if q[4] > 0.07 else Co.color(R.rubble), Basis(Vector3(0, 0, 1), q[5]), ["-z"])
	return p.mesh()


# 곧 무너질 타일: 빨간 빗금이 그려진 바닥 한 칸 (윗면 z 0)
static func warn_mesh() -> ArrayMesh:
	var R: Dictionary = WC.ROOF
	var p := City.Parts.new()
	var t := float(R.floor)
	p.box(Vector3(0, 0, -t / 2.0), Vector3(0.96, 0.96, t), Co.color(PR.FLOOR.rim), Basis(), [], Co.color(R.warn[1]))
	_hatch(p, -0.48, 0.48, -0.48, 0.48, 0.006, Co.color(R.warn[0]))
	return p.mesh()


# 소품 하나 (칸 모서리가 원점)
static func prop_parts(q: Dictionary) -> City.Parts:
	var K: Dictionary = WC.ROOF_PROP
	var p := City.Parts.new()
	var w := float(q.w)
	var d := float(q.d)
	var h := float(q.h)
	var e := float(K.inset)
	var c := Vector3(w / 2.0, d / 2.0, 0)
	var ink := Co.color(WC.ROOF.ink)
	match str(q.k):
		"ac":
			var k := Co.color(K.ac)
			var dk := Co.color(K.ac_dark)
			for x in [0.18, w - 0.18]:
				for y in [0.18, d - 0.18]:
					p.box(Vector3(x, y, 0.06), Vector3(0.16, 0.16, 0.12), dk, Basis(), ["-z"])
			p.box(c + Vector3(0, 0, (h + 0.12) / 2.0), Vector3(w - e * 2, d - e * 2, h - 0.12), k)
			var along := Vector3(1, 0, 0) if w >= d else Vector3(0, 1, 0)
			var out := Vector3(0, 1, 0) if w >= d else Vector3(1, 0, 0)
			var half := (d if w >= d else w) / 2.0 - e
			var n := int(maxf(w, d))
			for s: float in [-1.0, 1.0]:
				for i in n:
					var o := c + along * (i - (n - 1) / 2.0) + out * s * half + Vector3(0, 0, h * 0.54)
					p.tube(o, o + out * s * 0.03, 0.34, 0.34, 12, dk)
					p.tube(o + out * s * 0.03, o + out * s * 0.05, 0.27, 0.27, 12, ink, true, ink.lightened(0.12))
					for b in 3: # 날개
						var a := TAU * b / 3.0 + i
						var u := along * cos(a) + Vector3(0, 0, sin(a))
						p.plate(o + out * s * 0.056 + u * 0.14, u * 0.12, u.cross(out).normalized() * 0.05, out * s, k)
			for i in n * 2 + 1: # 윗면 살
				p.plate(c + along * (i - n) * 0.3 + Vector3(0, 0, h + 0.004), along * 0.05, out * half * 0.7, Vector3(0, 0, 1), dk)
		"stair":
			var k := Co.color(K.stair)
			p.box(c + Vector3(0, 0, (h - 0.16) / 2.0), Vector3(w - 0.12, d - 0.12, h - 0.16), k, Basis(), ["-z"])
			p.box(c + Vector3(0, 0, h - 0.08), Vector3(w, d, 0.16), Co.color(WC.ROOF.cope))
			var dh := minf(1.46, h - 0.24) / 2.0 # 문 높이 절반
			for s: float in [-1.0, 1.0]: # 문 (앞뒤), 창 (양옆 — 2칸 높이일 때만)
				var y := d / 2.0 + s * (d / 2.0 - 0.06 + 0.02)
				p.plate(Vector3(w * 0.5, y - s * 0.012, dh + 0.03), Vector3(w * 0.25, 0, 0), Vector3(0, 0, dh + 0.03), Vector3(0, s, 0), ink)
				p.plate(Vector3(w * 0.5, y, dh + 0.01), Vector3(w * 0.22, 0, 0), Vector3(0, 0, dh - 0.03), Vector3(0, s, 0), Co.color(K.door))
				p.plate(Vector3(w * (0.5 + 0.14 * s), y + s * 0.01, dh), Vector3(0.05, 0, 0), Vector3(0, 0, 0.05), Vector3(0, s, 0), Co.color(WC.ROOF.stripe[0]))
				if h < 1.6:
					continue
				var x := w / 2.0 + s * (w / 2.0 - 0.06 + 0.012)
				p.plate(Vector3(x, d * 0.5, 1.2), Vector3(0, 0.36, 0), Vector3(0, 0, 0.26), Vector3(s, 0, 0), ink)
				p.plate(Vector3(x + s * 0.01, d * 0.5, 1.2), Vector3(0, 0.3, 0), Vector3(0, 0, 0.2), Vector3(s, 0, 0), Co.color(WC.ROOF.window))
		"tank":
			var k := Co.color(K.tank)
			var fr := Co.color(K.frame)
			for x in [0.12, w - 0.12]:
				for y in [0.12, d - 0.12]:
					p.box(Vector3(x, y, (h - 0.14) / 2.0), Vector3(0.14, 0.14, h - 0.14), fr, Basis(), ["-z"])
			p.box(c + Vector3(0, 0, h - 0.07), Vector3(w - e, d - e, 0.14), fr.lightened(0.2)) # 발판 (여기 올라섬)
			var r := minf(w, d) / 2.0 - 0.16
			p.tube(c + Vector3(0, 0, 0.3), c + Vector3(0, 0, h - 0.14), r, r, 12, k)
			for z in [0.55, 1.05, 1.55]:
				if z < h - 0.2:
					p.tube(c + Vector3(0, 0, z), c + Vector3(0, 0, z + 0.07), r + 0.03, r + 0.03, 12, Co.color(K.tank_dark), false)
			p.box(c + Vector3(0, 0, 0.24), Vector3(w - 0.24, d - 0.24, 0.12), fr)
		_: # step: 나무 상자
			var k := Co.color(K.step)
			var dk := Co.color(K.step_dark)
			p.box(c + Vector3(0, 0, h / 2.0), Vector3(w - e * 2, d - e * 2, h), k, Basis(), ["-z"])
			for s in [-1.0, 1.0]:
				for z in [0.31, 0.64]:
					p.plate(Vector3(w / 2.0, d / 2.0 + s * (d / 2.0 - e + 0.006), h * z), Vector3(w / 2.0 - e, 0, 0), Vector3(0, 0, 0.022), Vector3(0, s, 0), ink)
					p.plate(Vector3(w / 2.0 + s * (w / 2.0 - e + 0.006), d / 2.0, h * z), Vector3(0, d / 2.0 - e, 0), Vector3(0, 0, 0.022), Vector3(s, 0, 0), ink)
				for x in [0.13, w - 0.13]:
					p.plate(Vector3(x, d / 2.0 + s * (d / 2.0 - e + 0.012), h / 2.0), Vector3(0.09, 0, 0), Vector3(0, 0, h / 2.0), Vector3(0, s, 0), dk)
				for y in [0.13, d - 0.13]:
					p.plate(Vector3(w / 2.0 + s * (w / 2.0 - e + 0.012), y, h / 2.0), Vector3(0, 0.09, 0), Vector3(0, 0, h / 2.0), Vector3(s, 0, 0), dk)
			for i in 3:
				p.plate(c + Vector3((i - 1) * w * 0.3 + w * 0.15, 0, h + 0.005), Vector3(0.012, 0, 0), Vector3(0, d / 2.0 - e, 0), Vector3(0, 0, 1), dk)
	return p


# 우리 건물 몸통: 거리까지 내려가는 벽 + 창, 무너진 뒤엔 가장자리에 매달린 콘크리트 토막
static func body_parts(w: int, d: int, e: int) -> City.Parts:
	var R: Dictionary = WC.ROOF
	var p := City.Parts.new()
	var hw := w / 2.0 - e - 0.12
	var hd := d / 2.0 - e - 0.12
	var top := -float(R.floor)
	var h := float(R.depth) + top
	var k := Co.color(R.body)
	p.box(Vector3(0, 0, top - h / 2.0), Vector3(hw * 2, hd * 2, h), k, Basis(), ["-z", "+z"])
	p.box(Vector3(0, 0, top - 0.35), Vector3(hw * 2 + 0.12, hd * 2 + 0.12, 0.34), Co.color(R.body_band), Basis(), ["+z"])
	var r := RandomNumberGenerator.new()
	r.seed = 3 + e
	for q in 4:
		var n := Vector3(Vector2(0, -1).rotated(q * PI / 2.0).x, Vector2(0, -1).rotated(q * PI / 2.0).y, 0).round()
		var u := Vector3(absf(n.y), absf(n.x), 0)
		var at: float = hd if q % 2 == 0 else hw
		var ln: float = (hw if q % 2 == 0 else hd) * 2.0
		City.windows(p, r, n * at + Vector3(0, 0, -float(R.depth)), u, n, ln, h - 0.7, Co.color(R.window), 0.5)
		if e > 0:
			var x := -ln / 2.0
			while x < ln / 2.0:
				var s := r.randf_range(0.18, 0.5)
				p.box(n * (at + 0.12) + u * (x + s / 2.0) + Vector3(0, 0, -r.randf_range(0.25, 0.5)), Vector3(s, s, r.randf_range(0.2, 0.42)), Co.color(R.rubble if r.randf() < 0.6 else R.brick_dark), Basis(Vector3(0, 0, 1), r.randf_range(-0.6, 0.6)) * Basis(u, r.randf_range(-0.4, 0.4)))
				x += s + r.randf_range(0.05, 0.5)
	return p


# ---- 매 프레임
func update(st: Dictionary, dt: float) -> void:
	var on := is_map(st) and st.has("field")
	visible = on
	if not on:
		clear()
		return
	_build()
	_t += dt
	var f: Dictionary = st.field
	var fs := Vector3i(int(f.w), int(f.d), int(f.get("h", C.GRID_H)))
	var roof: Dictionary = st.roof if st.get("roof") is Dictionary else {}
	var e := int(roof.get("edge", 0))
	var s := str(roof.get("rails", ""))
	var pr: Array = roof.get("props", []) if roof.get("props") is Array else []
	var w = roof.get("warn")
	var fresh := not _on or fs != field or e < edge # 처음 봄·판 크기 바뀜·새 판
	_on = true
	if fresh:
		_stop_falls()
		_bits.clear()
		_wobble.clear()
	var grid: PackedByteArray = grid_fn.call() if grid_fn.is_valid() else PackedByteArray()
	field = fs
	_sync_city()
	if not fresh and e > edge:
		for r in range(edge, e):
			_drop_ring(r, pr)
	elif not fresh and e == 0 and s != rails:
		_break_rails(s)
	var moved := fresh or e != edge or s != rails
	var props_new := fresh or str(pr) != str(props)
	edge = e
	rails = s
	props = pr
	warn = float(w) if w != null else -1.0
	var inner := edge + (1 if warn >= 0.0 else 0)
	if fresh or moved or inner != _inner:
		_floor(inner)
		if fresh or moved:
			_body()
	if props_new:
		_props()
	_skip(roof, fs)
	_warn_tiles()
	for c in _wobble.keys():
		_wobble[c] -= dt * 1000.0
		if _wobble[c] <= 0.0:
			_wobble.erase(c)
	if moved or not _wobble.is_empty() or _wob_was or (edge == 0 and warn >= 0.0) or _warn_was:
		_place_rails()
	_wob_was = not _wobble.is_empty()
	_warn_was = warn >= 0.0
	_step_falls(dt)
	_step_bits(dt)
	_grid_last = grid


var _wob_was := false
var _warn_was := false


func clear() -> void:
	if not _on:
		return
	_on = false
	visible = false
	_stop_falls()
	_bits.clear()
	_burst.clear()
	_wobble.clear()
	rails = ""
	props = []
	edge = 0
	warn = -1.0
	_inner = -1
	if not skip.is_empty():
		skip = {}
		_skip_key = ""
		skip_ver += 1
	if floor_mesh != null and field.x > 0:
		_floor(0)
	_inner = -1


func on_event(e: Dictionary) -> void:
	if not _on:
		return
	match str(e.get("type", "")):
		"railCrack":
			var c := Vector2i(int(e.x), int(e.y))
			_wobble[c] = float(WC.ROOF.wobble_ms)
			_chips(c, Vector2.ZERO, int(WC.ROOF.crack_n), 0.45)
		"railBreak":
			var c := Vector2i(int(e.x), int(e.y))
			_burst[c] = true
			_chips(c, Vector2(float(e.get("dx", 0)), float(e.get("dy", 0))), int(WC.ROOF.bit_n), 1.0)


# 카메라가 가림으로 안 세는 칸: 난간 윗칸 (철망). 난간 글자가 바뀔 때만 다시 만듦
var _wires := {}
var _wires_key := ""


func wire_cells(st: Dictionary) -> Dictionary:
	var s := str((st.roof as Dictionary).get("rails", "")) if st.get("roof") is Dictionary else ""
	var f: Dictionary = st.get("field", {})
	var key := "%s %s %s" % [f.get("w"), f.get("d"), s]
	if key != _wires_key:
		_wires_key = key
		_wires = Cam.wire_cells(s, int(f.get("w", 0)), int(f.get("d", 0)))
	return _wires


static func city_key(w: float, d: float, low_gfx: bool) -> String:
	return "%.1f %s" % [maxf(w, d) / 2.0, low_gfx]


# 도시를 새로 지어야 하나 (판 크기·화질이 바뀜 — world.gd 가 입장 쪼개기 한 칸으로 침)
func stale(st: Dictionary) -> bool:
	return is_map(st) and st.has("field") and city_key(st.field.w, st.field.d, low) != _city_key


func _sync_city() -> void:
	var half := maxf(field.x, field.y) / 2.0
	var key := city_key(field.x, field.y, low)
	if key == _city_key:
		return
	_city_key = key
	var parts := City.build(half, low)
	city.mesh = parts.mesh("body")
	city_flat.mesh = parts.mesh("flat")
	city.position = Co.gxyz(field.x / 2.0, field.y / 2.0, 0)
	city_flat.position = city.position


func _body() -> void:
	body.mesh = body_parts(field.x, field.y, edge).mesh()
	body.position = Co.gxyz(field.x / 2.0, field.y / 2.0, 0)


func _floor(inner: int) -> void:
	_inner = inner
	if floor_mesh == null:
		_own_floor = true
		floor_mesh = MeshInstance3D.new()
		floor_mesh.mesh = BoxMesh.new()
		floor_mesh.material_override = G3.floor_material(null)
		add_child(floor_mesh)
	var t := float(WC.FLOOR_THICK)
	(floor_mesh.mesh as BoxMesh).size = Vector3(maxf(field.x - 2.0 * inner, 0.01), t, maxf(field.y - 2.0 * inner, 0.01))
	floor_mesh.position = Co.gxyz(field.x / 2.0, field.y / 2.0, -t / 2.0)


func _skip(roof: Dictionary, fs: Vector3i) -> void:
	var key := "%s|%s|%d|%s" % [fs, rails, edge, props]
	if key == _skip_key:
		return
	_skip_key = key
	skip = cells_of(roof, fs, 2)
	skip_ver += 1


func _props() -> void:
	var all := City.Parts.new()
	for q in props:
		all.add(prop_parts(q), Transform3D(Basis(), Vector3(q.x, q.y, 0)))
	prop_mesh.mesh = all.mesh()
	prop_mesh.visible = not props.is_empty()


# 난간 칸 자리: 칸 가운데 바닥, +y 가 바깥 (dir) 을 봄. gdscript 변환은 고도 좌표로
static func rail_xf(c: Vector2i, dir: Vector2i, off := Vector3.ZERO, tilt := 0.0, sx := 1.0, dx := 0.0) -> Transform3D:
	var a := atan2(-dir.x, dir.y) # (0, 1) → dir
	var b := Basis(Vector3(0, 0, 1), a)
	var o := Vector3(c.x + 0.5, c.y + 0.5, 0) + b * Vector3(dx, 0, 0) + off
	return Transform3D(City.TO_GODOT.basis * b * Basis(Vector3(1, 0, 0), -tilt) * Basis.from_scale(Vector3(sx, 1, 1)) * City.TO_GODOT.basis.inverse(), Co.gpos(o))


# 떨림 (칸): 무너지기까지 남은 시간이 줄수록 크게
func _shake(c: Vector2i) -> Vector3:
	if warn < 0.0:
		return Vector3.ZERO
	var R: Dictionary = WC.ROOF
	var k: float = lerpf(R.shake[1], R.shake[0], clampf(warn / 3000.0, 0.0, 1.0))
	var p := c.x * 12.9 + c.y * 7.3
	var t := _t * float(R.shake_hz)
	return Vector3(sin(t * 1.3 + p), sin(t * 1.7 + p * 1.7), sin(t + p * 2.3) - 0.6) * k


func _place_rails() -> void:
	var R: Dictionary = WC.ROOF
	var ok := []
	var bad := []
	var fr := []
	var wi := []
	var st := []
	var su := []
	var at := float(R.fence_at)
	if edge == 0:
		var gaps := {}
		for c in start_gaps(field.x, field.y):
			gaps[c] = true
		for i in mini(rails.length(), rail_count(field.x, field.y)):
			var c := rail_xy(i, field.x, field.y)
			var sides := rail_sides(c.x, c.y, field.x, field.y)
			var k := rails[i]
			if k == "0":
				if warn < 0.0:
					for sd in sides:
						st.append(rail_xf(c, sd))
				if not gaps.has(c):
					su.append(rail_xf(c, sides[0], _shake(c)))
			if k != "1" and k != "2":
				continue
			var off := _shake(c)
			if _wobble.has(c):
				var wt := float(_wobble[c]) / float(R.wobble_ms)
				off += Vector3(sides[0].x, sides[0].y, 0) * sin(wt * TAU * 2.5) * wt * float(R.wobble)
			var cracked := k == "2"
			(bad if cracked else ok).append(rail_xf(c, sides[0], off))
			for j in sides.size():
				var tilt := 0.13 if cracked else 0.0
				if sides.size() == 1:
					fr.append(rail_xf(c, sides[j], off, tilt))
				else: # 모퉁이: 안쪽 변에서 철망 자리까지만 짧게, 두 쪽
					var o: Vector2i = sides[1 - j]
					var b := Basis(Vector3(0, 0, 1), atan2(-sides[j].x, sides[j].y))
					var sg := signf((b.inverse() * Vector3(o.x, o.y, 0)).x)
					fr.append(rail_xf(c, sides[j], off, 0.0, at, -sg * (0.5 - at / 2.0)))
				wi.append(1.0 if cracked and sides.size() == 1 else 0.0)
	_put(brick, ok)
	_put(brick_crack, bad)
	# 난간 줄이 곧 무너지면 벽 전체가 빨갛게 깜빡임 (안쪽에서는 타일 빗금이 벽에 가려 안 보임)
	var red := Color.WHITE
	if warn >= 0.0:
		red = Color.WHITE.lerp(Color(R.warn_tint[0], R.warn_tint[1], R.warn_tint[2]), 0.45 + 0.55 * absf(sin(_t * PI * lerpf(R.warn_hz[1], R.warn_hz[0], clampf(warn / 3000.0, 0.0, 1.0)))))
	for n in [brick, brick_crack]:
		for i in n.multimesh.instance_count:
			n.multimesh.set_instance_color(i, red)
	_put(frame, fr)
	_put(wire, fr)
	for i in wi.size():
		wire.multimesh.set_instance_custom_data(i, Color(wi[i], 0, 0, 0))
	_put(strip, st)
	_put(stump, su)


static func _put(n: MultiMeshInstance3D, list: Array) -> void:
	var m := n.multimesh
	if m.instance_count != list.size():
		m.instance_count = list.size()
	for i in list.size():
		m.set_instance_transform(i, list[i])
	n.visible = not list.is_empty()


# 처음부터 뚫린 구멍: 네 변 가운데 (짝수 판 2칸, 홀수 판 3칸)
static func start_gaps(w: int, d: int) -> Array:
	var out := []
	for q in [[w, true, 0], [w, true, d - 1], [d, false, 0], [d, false, w - 1]]:
		var n := 2 if int(q[0]) % 2 == 0 else 3
		var a := (int(q[0]) - n) / 2
		for i in n:
			out.append(Vector2i(a + i, q[2]) if q[1] else Vector2i(q[2], a + i))
	return out


# ---- 무너지는 줄
func _warn_tiles() -> void:
	if warn < 0.0:
		warn_tiles.visible = false
		return
	var list := []
	for c in ring_cells(field.x, field.y, edge):
		var o := _shake(c)
		var tl := float(WC.ROOF.tilt) * (1.0 - clampf(warn / 3000.0, 0.0, 1.0))
		var b := Basis(Vector3(1, 0, 0), sin(_t * 13.0 + c.x * 3.1 + c.y) * tl) * Basis(Vector3(0, 0, 1), sin(_t * 15.0 + c.y * 2.7) * tl)
		list.append(Transform3D(b, Co.gxyz(c.x + 0.5 + o.x, c.y + 0.5 + o.y, minf(o.z, 0.0))))
	_put(warn_tiles, list)


# ring 번째 줄이 떨어짐: 타일 + 그 줄의 난간·쌓인 블록 (지난 격자) + 사라진 소품
func _drop_ring(ring: int, new_props: Array) -> void:
	_stop_falls()
	_fall_t = 0.0
	var GV = load("res://world/grid_view.gd") # 자동 로드 (Store) 를 쓰는 파일이라 미리 읽지 않음 (견본 도구가 이 파일을 먼저 읽음)
	var tiles := []
	var br := []
	var bx := []
	var cols := []
	for c: Vector2i in ring_cells(field.x, field.y, ring):
		var dl := _rng.randf() * float(WC.ROOF.fall_wait)
		var ax := Vector3(_rng.randf_range(-1, 1), 0.2, _rng.randf_range(-1, 1)).normalized()
		_falls.append({"mm": fall_tiles.multimesh, "i": tiles.size(), "xf": Transform3D(Basis(), Co.gxyz(c.x + 0.5, c.y + 0.5, 0)), "delay": dl, "axis": ax, "mid": Vector3(0, -0.3, 0)})
		tiles.append(_falls[-1].xf)
		if ring == 0:
			var i := rail_index(c.x, c.y, field.x, field.y)
			if i >= 0 and i < rails.length() and rails[i] != "0":
				_falls.append({"mm": fall_brick.multimesh, "i": br.size(), "xf": rail_xf(c, rail_sides(c.x, c.y, field.x, field.y)[0]), "delay": dl, "axis": ax, "mid": Vector3(0, 0.5, 0)})
				br.append(_falls[-1].xf)
		for z: int in field.z:
			var g: int = (z * field.y + c.y) * field.x + c.x
			if g < _grid_last.size() and _grid_last[g] != 0 and not skip.has(g):
				_falls.append({"mm": fall_box.multimesh, "i": bx.size(), "xf": Transform3D(Basis(), Co.gxyz(c.x + 0.5, c.y + 0.5, z + 0.5)), "delay": dl, "axis": ax, "mid": Vector3.ZERO})
				bx.append(_falls[-1].xf)
				cols.append(GV.shape_color(_grid_last[g], G3.PIECE_COLORS))
	_put(fall_tiles, tiles)
	_put(fall_brick, br)
	_put(fall_box, bx)
	for i in cols.size():
		fall_box.multimesh.set_instance_color(i, cols[i])
	var keep := {}
	for q in new_props:
		keep["%d,%d" % [q.x, q.y]] = true
	for q in props:
		if not keep.has("%d,%d" % [q.x, q.y]):
			var n := MeshInstance3D.new()
			n.mesh = prop_parts(q).mesh()
			n.material_override = prop_mesh.material_override
			add_child(n)
			_falls.append({"node": n, "xf": Transform3D(Basis(), Co.gxyz(q.x, q.y, 0)), "delay": _rng.randf() * float(WC.ROOF.fall_wait), "axis": Vector3(_rng.randf_range(-1, 1), 0.1, _rng.randf_range(-1, 1)).normalized(), "mid": Vector3(q.w / 2.0, q.h / 2.0, -q.d / 2.0)})


# 떨어지는 것 하나의 t 초 뒤 자리 (고도 좌표). 도는 가운데 = mid
static func fall_xf(o: Dictionary, t: float) -> Transform3D:
	var k := maxf(0.0, t - float(o.delay) / 1000.0)
	var x: Transform3D = o.xf
	var m: Vector3 = o.mid
	var b := Basis(o.axis, float(WC.ROOF.fall_spin) * k * minf(1.0, k * 2.0))
	return Transform3D(b * x.basis, x.origin + m - b * m + Vector3(0, -0.5 * float(WC.ROOF.fall_g) * k * k, 0))


func _step_falls(dt: float) -> void:
	if _fall_t < 0.0:
		return
	_fall_t += dt
	if _fall_t * 1000.0 > float(WC.ROOF.fall_ms):
		_stop_falls()
		return
	for o in _falls:
		if o.has("node"):
			(o.node as Node3D).transform = fall_xf(o, _fall_t)
		else:
			(o.mm as MultiMesh).set_instance_transform(o.i, fall_xf(o, _fall_t))


func _stop_falls() -> void:
	_fall_t = -1.0
	for o in _falls:
		if o.has("node"):
			o.node.queue_free()
	_falls.clear()
	for n in [fall_tiles, fall_brick, fall_box]:
		n.visible = false


# ---- 부서지기
func _break_rails(now: String) -> void:
	for i in mini(now.length(), rails.length()):
		var c := rail_xy(i, field.x, field.y)
		if now[i] != "0":
			_burst.erase(c) # 새 판에 다시 선 난간
		elif rails[i] != "0" and not _burst.has(c):
			_chips(c, Vector2(rail_sides(c.x, c.y, field.x, field.y)[0]), int(WC.ROOF.bit_n), 1.0)


# 벽돌·철망 조각을 튀김. dir = 나가는 쪽 (0 이면 사방으로 조금), k = 세기
func _chips(c: Vector2i, dir: Vector2, n: int, k: float) -> void:
	var R: Dictionary = WC.ROOF
	var o := dir.normalized()
	for i in n:
		if _bits.size() >= int(R.bits):
			_bits.pop_front()
		var bar := k >= 1.0 and i % 4 == 3 # 철망 막대
		var a := _rng.randf() * TAU
		var v := o * _rng.randf_range(R.bit_v[0], R.bit_v[1]) * k + Vector2(cos(a), sin(a)) * 1.6 * k
		_bits.append({"p": Vector3(c.x + _rng.randf(), c.y + _rng.randf(), _rng.randf_range(0.2, 1.7 if bar else 1.0)), "v": Vector3(v.x, v.y, _rng.randf_range(R.bit_up[0], R.bit_up[1]) * k),
			"r": Vector3(_rng.randf_range(-9, 9), _rng.randf_range(-9, 9), _rng.randf_range(-9, 9)), "a": Vector3.ZERO, "t": 0.0,
			"s": Vector3(0.06, 0.06, _rng.randf_range(0.5, 0.95)) if bar else Vector3(R.bit_s[0], R.bit_s[1], R.bit_s[2]) * _rng.randf_range(0.6, 1.3),
			"c": Co.color(R.fence if bar else (R.brick if i % 3 else R.cope))})


func _step_bits(dt: float) -> void:
	if _bits.is_empty():
		bits.visible = false
		return
	var R: Dictionary = WC.ROOF
	var keep := []
	for b in _bits:
		b.t += dt * 1000.0
		if b.t > float(R.bit_ms):
			continue
		b.v.z -= float(R.bit_g) * dt
		b.p += b.v * dt
		b.a += b.r * dt
		var on_floor: bool = b.p.x > edge and b.p.y > edge and b.p.x < field.x - edge and b.p.y < field.y - edge
		if on_floor and b.p.z < 0.07 and b.p.z > -0.5 and b.v.z < 0.0:
			b.p.z = 0.07
			b.v = Vector3(b.v.x * 0.5, b.v.y * 0.5, -b.v.z * 0.3 if b.v.z < -2.0 else 0.0)
			b.r *= 0.4
		keep.append(b)
	_bits = keep
	var m := bits.multimesh
	m.instance_count = _bits.size()
	for i in _bits.size():
		var b: Dictionary = _bits[i]
		var k := clampf((float(R.bit_ms) - b.t) / 250.0, 0.01, 1.0) # 끝에 줄어들며 사라짐
		m.set_instance_transform(i, Transform3D(City.TO_GODOT.basis * Basis.from_euler(b.a) * Basis.from_scale(b.s * k), Co.gpos(b.p)))
		m.set_instance_color(i, b.c)
	bits.visible = not _bits.is_empty()
