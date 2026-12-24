# 지하철 맵 모습 (W1): 스냅샷 sub·roof (docs/remake/interfaces-2.md C) → 승강장·선로·스크린도어·소품·무너지는 줄·예고 빗금·전철, 뒤에 역 (subway_city.gd).
# 상태로만 그림 (중간에 들어와도 맞음). 전철 자리는 sub.on 식 그대로이고 스냅샷 사이만 잇는다. 이벤트는 받아도 할 일이 없음 (소리·글자는 fx/ 몫, 전철 자리는 train_front 로 물어봄).
# 맵 메시 묶음 여섯: 역 · 판 · 스크린도어 · 전철 · 무너지는 타일 · 떨어지는 블록 (뒤 둘은 무너질 때만). 맵이 놓은 격자 칸은 다 여기서 그려서 skip 에 넣음
extends Node3D

const C := preload("res://core/config.gd")
const Co := preload("res://core/coords.gd")
const WC := preload("res://world/world_config.gd")
const PR := preload("res://core/print_config.gd")
const G3 := preload("res://shaders/g3.gd")
const RV := preload("res://world/roof_view.gd")
const Roof := preload("res://world/roof_city.gd")
const SC := preload("res://world/subway_config.gd")
const City := preload("res://world/subway_city.gd")
const Train := preload("res://world/train.gd")

const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const LEAD_MS := 100.0 # 다음 스냅샷이 늦으면 전철을 이만큼까지만 앞질러 그림

# 선로 바닥: 평소엔 침목과 자갈, 예고부터는 가는 쪽을 가리키는 화살 빗금. UV = (선로 가운데에서 옆으로, 들어오는 끝에서 앞으로) 칸
# 같은 면에 예고 띠 (승강장 끝 + 선로 옆벽) 도 붙임 — UV2.x 1, UV2.y 전철이 가는 쪽. 승강장 안쪽에서는 한 칸 낮은 선로 바닥이 안 보여서 (review-2 14번). 평소엔 길이가 0 이라 안 보임, 그리기 수 그대로
const BED := """
shader_type spatial;
#define TOON_CUSTOM
#include "res://shaders/toon_common.gdshaderinc"
uniform vec3 bed : source_color;
uniform vec3 stone : source_color;
uniform vec3 sleeper : source_color;
uniform vec2 sleeper_at; // 가운데에서 옆 끝까지 · 폭 (칸)
uniform vec3 hatch_a : source_color;
uniform vec3 hatch_b : source_color;
uniform vec3 hatch; // 덮인 길이 (칸) · 흐른 길이 (칸) · 빗금 한 벌 (칸)
uniform vec3 band_a : source_color; // 예고 띠의 지금 두 색 (깜빡임은 update 가 바꿔 줌)
uniform vec3 band_b : source_color;
varying vec2 q;
varying float band;
float h1(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void vertex() {
	q = UV;
	band = UV2.x;
	if (band > 0.5) { // 오는 쪽부터 덮인 데까지만
		q.y = min(UV.y, hatch.x);
		VERTEX.z -= (q.y - UV.y) * UV2.y; // 게임 y = 고도 −z
	}
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	vec3 n = pr_facet(dFdx(VERTEX), dFdy(VERTEX), VIEW);
	NORMAL = n;
	vec2 fw = fwidth(q) + 1e-4;
	vec2 g = q * vec2(2.5, 3.0);
	vec2 id = floor(g);
	vec2 r = vec2(0.08 + 0.1 * h1(id + 3.0), 0.07 + 0.08 * h1(id + 5.0));
	vec2 o = abs(fract(g) - 0.5 - (vec2(h1(id), h1(id + 9.0)) - 0.5) * 0.6);
	v_base = mix(bed, stone, o.x < r.x && o.y < r.y && h1(id + 1.0) < 0.6 ? 1.0 - smoothstep(0.05, 0.12, fw.y) : 0.0); // 멀면 잔 자갈은 안 그림 (반짝임 막기)
	vec2 a = vec2(abs(q.x), abs(fract(q.y) - 0.5));
	vec2 k = 1.0 - smoothstep(sleeper_at * vec2(1.0, 0.5) - fw * 0.5, sleeper_at * vec2(1.0, 0.5) + fw * 0.5, a);
	v_base = mix(v_base, sleeper, k.x * k.y);
	if (band > 0.5 || q.y + abs(q.x) < hatch.x) {
		float s = (q.y + abs(q.x) - hatch.y) / hatch.z;
		float w = fwidth(s) + 1e-4;
		float f = abs(fract(s) - 0.5) * 2.0;
		v_base = mix(band > 0.5 ? band_a : hatch_a, band > 0.5 ? band_b : hatch_b, mix(smoothstep(0.5 - w, 0.5 + w, f), 0.5, smoothstep(0.6, 1.4, w)));
	}
	v_amb = vec3(0.0);
	v_rho = pr_world_rho(pr_face(v_wp, world_n), pr_surf(VIEWPORT_SIZE.y));
	v_even = max(pr_flat(-VERTEX.z, PROJECTION_MATRIX[1][1]), pr_graze(dot(n, VIEW)));
	ALBEDO = vec3(1.0);
	EMISSION = g3_sun_on > 0.5 ? vec3(0.0) : pr_unlit(v_base, v_amb);
}
"""
# 유리: 옅은 청록 한 겹 + 비스듬한 빛 줄 둘 (만화 유리). 줄이 화소보다 가늘어지면 사라짐
const GLASS := """
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;
uniform vec4 col : source_color;
uniform float shine;
varying vec3 wp;
varying vec3 tint;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	tint = COLOR.rgb;
}
void fragment() {
	float s = (wp.x + wp.z) * 0.5 + wp.y * 0.55;
	float w = fwidth(s) + 1e-4;
	float f = fract(s);
	float k = smoothstep(0.0, w, f) - smoothstep(0.1, 0.1 + w, f) + smoothstep(0.16, 0.16 + w, f) - smoothstep(0.19, 0.19 + w, f);
	k *= 1.0 - smoothstep(0.08, 0.3, w);
	ALBEDO = mix(col.rgb, vec3(1.0), clamp(k, 0.0, 1.0)) * tint;
	ALPHA = mix(col.a, shine, clamp(k, 0.0, 1.0));
}
"""

var floor_mesh: MeshInstance3D = null # 판 공통 바닥판 (world.gd) — 여기 바닥은 판 메시가 다 그리므로 숨기고, 나갈 때 도로 켬
var grid_fn := Callable() # () -> PackedByteArray 지금 격자 (떨어지는 줄에 쌓여 있던 블록 색)
var skip := {} # 여기서 그리는 격자 칸 번호
var skip_ver := 0 # skip 이 바뀐 번 수
var low := false
var field := Vector3i.ZERO
var edge := 0
var warn := -1.0 # 다음 줄이 무너지기까지 (ms), 없으면 −1
var lanes: Array = [] # [[x0, x1], …]
var dirs: Array = []
var props: Array = []
var alarm := 0.0 # 예고가 얼마나 찼나 0~1 (0 = 평소), 전철이 지나는 동안 1
var clock := -INF # 전철 시계: 출발한 지 ms (음수 = 오기 전)

var city := MeshInstance3D.new()
var stage := MeshInstance3D.new()
var gates := MultiMeshInstance3D.new()
var train := MultiMeshInstance3D.new()
var ring := MultiMeshInstance3D.new()
var fall_box := MultiMeshInstance3D.new()

var _on := false
var _t := 0.0
var _mats := {}
var _city_key := ""
var _stage_key := ""
var _skip_key := ""
var _train_len := 0.0
var _speed := SC.SPEED
var _gate_at: Array = [] # [칸, 보는 쪽]
var _grid_last := PackedByteArray()
var _falls: Array = [] # {mm, i, xf, delay, axis, mid} · 소품은 {node, …}
var _fall_t := -1.0
var _snap_time = null
var _late := 0.0
var _ran := false # 전철이 지나가는 중이거나 꼬리가 아직 굴로 빠지는 중
var _hatch := 0.0
var _blink := 0.0 # 예고 띠가 깜빡인 번 수 (소수는 지금 번의 어디쯤)
var _lit := true
var _rng := RandomNumberGenerator.new()


static func is_map(st: Dictionary) -> bool:
	return str((st.map as Dictionary).get("id", "")) == SC.ID if st.get("map") is Dictionary else false


# ---- 순수 계산 (테스트 tests/comic/test_subway.gd)
# 스냅샷에 sub 가 없을 때의 선로 (docs/remake/design-2.md 계산식)
static func lanes_of(w: int) -> Array:
	var c := w / 2
	if w % 2 == 1:
		return [[c - 2, c - 1], [c + 1, c + 2]]
	return [[c - 1, c]] if w <= 12 else [[c - 2, c - 1], [c, c + 1]]


static func on_lane(ls: Array, x: int) -> bool:
	return lane_at(ls, x) >= 0


# x 줄이 몇 번째 선로인가 (아니면 −1)
static func lane_at(ls: Array, x: int) -> int:
	for i in ls.size():
		if x >= int(ls[i][0]) and x <= int(ls[i][-1]):
			return i
	return -1


# 맵 지형 높이 (칸): 선로 0 · 승강장 1 · 바깥 줄 (선로 자리 빼고) 은 벽까지 3 · 무너진 줄과 판 밖은 −1
static func height(ls: Array, w: int, d: int, e: int, x: int, y: int) -> int:
	var r := mini(mini(x, y), mini(w - 1 - x, d - 1 - y))
	if r < e:
		return -1
	if on_lane(ls, x):
		return 0
	return SC.PLATFORM + (SC.DOOR if r == 0 else 0)


# 맵이 차지한 격자 칸 번호 (지형 + 소품)
static func cells_of(ls: Array, f: Vector3i, e: int, ps: Array) -> Dictionary:
	var out := {}
	for y in f.y:
		for x in f.x:
			for z in maxi(0, height(ls, f.x, f.y, e, x, y)):
				out[(z * f.y + y) * f.x + x] = true
	for q in ps:
		for y in range(int(q.y), int(q.y) + int(q.d)):
			for x in range(int(q.x), int(q.x) + int(q.w)):
				var g := maxi(0, height(ls, f.x, f.y, e, x, y))
				for z in range(g, g + int(q.h)):
					out[(z * f.y + y) * f.x + x] = true
	return out


# 스크린도어 자리 [칸, 보는 쪽]: 벽 칸에서 벽이 아닌 안쪽 이웃을 보는 면마다 하나. 모퉁이는 옆 벽 쪽으로 하나
static func gates_of(ls: Array, w: int, d: int, e := 0) -> Array:
	var out := []
	if e > 0:
		return out
	for y in d:
		for x in w:
			if height(ls, w, d, 0, x, y) <= SC.PLATFORM:
				continue
			if (x == 0 or x == w - 1) and (y == 0 or y == d - 1):
				out.append([Vector2i(x, y), Vector2i(1 if x == 0 else -1, 0)])
				continue
			for q: Vector2i in DIRS:
				var h := height(ls, w, d, 0, x + q.x, y + q.y)
				if h >= 0 and h <= SC.PLATFORM:
					out.append([Vector2i(x, y), q])
	return out


# ---- 만들기
func _ready() -> void:
	_build()
	visible = _on


func _build() -> void:
	if not _mats.is_empty():
		return
	_rng.seed = 7
	var S: Dictionary = SC.STAGE
	var K: Dictionary = SC.CITY
	var toon := func(ink: float) -> ShaderMaterial: return G3.toon_material(Color.WHITE, {"vertex_color": true, "dot_world": true, "ink": ink, "dots": S.dots})
	_mats.solid = toon.call(S.ink_px)
	_mats.flat = toon.call(0.0)
	_mats.gate = toon.call(SC.GATE.ink_px)
	_mats.city = toon.call(K.ink_px)
	_mats.city_flat = toon.call(0.0)
	for k in ["city", "city_flat"]: # 역은 점 없이 2단 색 (사람·블록만 눈에 띄게 — 옥상의 도시와 같음)
		(_mats[k] as ShaderMaterial).set_shader_parameter("flat_two", K.flat)
	var deck: ShaderMaterial = G3.floor_material(null)
	deck.set_shader_parameter("f_a", Co.color(S.a))
	deck.set_shader_parameter("f_b", Co.color(S.b))
	deck.set_shader_parameter("f_line", Color(Co.color(S.line), S.line_a))
	_mats.deck = deck
	_mats.bed = _shader(BED, {"bed": Co.color(S.bed), "stone": Co.color(S.bed_stone), "sleeper": Co.color(S.sleeper), "sleeper_at": Vector2(S.sleeper_w[0], S.sleeper_w[1]), "hatch_a": Co.color(SC.HATCH.a), "hatch_b": Co.color(SC.HATCH.b), "hatch": Vector3(0, 0, SC.HATCH.step), "band_a": Co.color(SC.HATCH.a), "band_b": Co.color(SC.HATCH.b), "dots": S.dots})
	_mats.glass = _shader(GLASS, {"col": Color(Co.color(SC.GATE.glass), SC.GATE.glass_a), "shine": SC.GATE.shine})
	city.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for n in [city, stage]:
		add_child(n)
	_mm(gates, gate_mesh(), true)
	gates.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # 문살 그림자가 바닥을 어지럽힘
	for i in 3:
		(gates.multimesh.mesh as ArrayMesh).surface_set_material(i, [_mats.gate, _mats.flat, _mats.glass][i])
	_mm(train, Train.mesh(SC.LEN), false)
	_train_len = SC.LEN
	_mm(ring, ring_mesh(), false)
	ring.material_override = _mats.solid
	_mm(fall_box, G3.print_piece_mesh(), true)
	fall_box.material_override = G3.print_piece_material({"ink": PR.INK_PX.stack})
	var ls := lanes_of(10) # 재질 미리 그리기 (world/warm_comic.gd) 가 훑을 자리 — 판이 오면 바로 다시 지음
	_city_parts = Roof.Parts.new()
	_city_parts.box(Vector3.ZERO, Vector3.ONE, Color.WHITE)
	_city_parts.plate(Vector3.ZERO, Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1), Color.WHITE)
	city.mesh = _city_mesh()
	stage.mesh = stage_mesh(Vector3i(10, 10, 1), ls, [1], 3, [], _mats, city.mesh)


static func _shader(code: String, params: Dictionary) -> ShaderMaterial:
	var s := Shader.new()
	s.code = code
	var m := ShaderMaterial.new()
	m.shader = s
	for k in params:
		m.set_shader_parameter(k, params[k])
	return m


func _mm(n: MultiMeshInstance3D, mesh: Mesh, colors: bool) -> void:
	var m := MultiMesh.new()
	m.transform_format = MultiMesh.TRANSFORM_3D
	m.use_colors = colors
	m.mesh = mesh
	n.multimesh = m
	n.visible = false
	add_child(n)


var _city_parts: Roof.Parts


# 역 + 판의 바닥 (타일·선로 바닥은 stage_mesh 가 여기 붙임: 그림자를 안 던지는 것끼리 한 묶음 — 그림자 그리기를 아낌)
func _city_mesh() -> ArrayMesh:
	var m := _city_parts.mesh("flat", _city_parts.mesh("body"))
	m.surface_set_material(0, _mats.city)
	m.surface_set_material(1, _mats.city_flat)
	return m


# 스크린도어 한 칸: 칸 가운데 승강장 높이가 원점, −y 가 판 안쪽. 안쪽 변에 얇게 서고, 아래 타일은 안에서만 보임 (밖의 카메라에서는 문틀과 유리만 → 몸이 안 가림)
static func gate_mesh() -> ArrayMesh:
	var K: Dictionary = SC.GATE
	var p := Roof.Parts.new()
	var fr := Co.color(K.frame)
	var dk := Co.color(K.frame_dark)
	var h := float(SC.DOOR)
	var y := -0.5
	var inn := Vector3(0, -1, 0)
	var b := float(K.post)
	var ym := y + b / 2.0 + 0.01
	for x in [-0.5, 0.5]:
		p.box(Vector3(x, ym, h / 2.0), Vector3(b, b, h), fr, Basis(), ["-z"])
	p.box(Vector3(0, ym, 1.0), Vector3(1.0 - b, b * 1.1, float(K.sill)), fr, Basis(), ["-x", "+x"])
	p.box(Vector3(0, ym, h - float(K.top) / 2.0), Vector3(1.0 - b, b * 1.1, float(K.top)), fr, Basis(), ["-x", "+x"])
	var wall := func(x: float, z: float, hu: float, hv: float, o: float, k: Color): p.plate(Vector3(x, y + 0.03 - o, z), Vector3(hu, 0, 0), Vector3(0, 0, hv), inn, k)
	wall.call(0.0, 0.5, 0.5, 0.5, 0.0, Co.color(K.tile))
	wall.call(0.0, 0.09, 0.5, 0.09, 0.005, dk)
	wall.call(0.0, 0.83, 0.5, 0.05, 0.005, Co.color(SC.CITY.line))
	for q in [[-0.27, 0.6], [0.2, 0.41], [-0.05, 0.28], [0.33, 0.66]]:
		wall.call(q[0], q[1], 0.13, 0.055, 0.005, Co.color(K.tile_dark))
	for i in 3: # 유리의 노란 표시 (부딪히지 말라는 띠)
		p.plate(Vector3((i - 1) * 0.26, ym - 0.012, 1.48), Vector3(0.08, 0, 0), Vector3(0, 0, 0.035), inn, Co.color(K.mark))
	var m := p.mesh("flat", p.mesh("body"))
	var pos := PackedVector3Array()
	var idx := PackedInt32Array()
	for q in [[Vector3(0, ym, (1.0 + h) / 2.0), Vector3(0.5, 0, 0), Vector3(0, 0, (h - 1.0) / 2.0)], [Vector3(0, 0, h - 0.05), Vector3(0.5, 0, 0), Vector3(0, 0.48, 0)]]:
		var i0 := pos.size()
		pos.append_array([q[0] - q[1] - q[2], q[0] + q[1] - q[2], q[0] + q[1] + q[2], q[0] - q[1] + q[2]])
		idx.append_array([i0, i0 + 1, i0 + 2, i0, i0 + 2, i0 + 3])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = Roof.TO_GODOT * pos
	arr[Mesh.ARRAY_INDEX] = idx
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


# 곧 무너질 한 칸 (윗면 z 0): 빨간 빗금 뚜껑 + 두꺼운 콘크리트
static func ring_mesh() -> ArrayMesh:
	var R: Dictionary = WC.ROOF
	var p := Roof.Parts.new()
	var t := float(SC.RING.depth)
	p.box(Vector3(0, 0, -t / 2.0), Vector3(0.96, 0.96, t), Co.color(SC.RING.side), Basis(), [], Co.color(R.warn[1]))
	City.hatch(p, Vector3(0, 0, 0.006), Vector3(1, 0, 0), Vector3(0, 1, 0), 0.48, 0.48, Vector3(0, 0, 1), Co.color(R.warn[0]))
	return p.mesh()


# 판 하나 (안쪽 여백 i). 승강장 바닥 타일·선로 바닥은 ground 에 면으로 붙이고, 나머지 (옆면·레일·소품) 를 돌려줌
static func stage_mesh(f: Vector3i, ls: Array, ds: Array, i: int, ps: Array, mats: Dictionary, ground: ArrayMesh) -> ArrayMesh:
	var S: Dictionary = SC.STAGE
	var p := Roof.Parts.new()
	var deck := Roof.Parts.new()
	var up := Vector3(0, 0, 1)
	var y0 := float(i)
	var y1 := float(f.y - i)
	var ln := y1 - y0
	var mid := (y0 + y1) / 2.0
	var h := float(SC.PLATFORM)
	var t := float(S.floor)
	var ink := Co.color(S.ink)
	var side := Co.color(S.side)
	var edges := [] # 선로 쪽 승강장 끝 [x, 선로가 있는 쪽, 예고 띠 폭]
	# 승강장 덩이 (선로 사이마다)
	var x := i
	while x < f.x - i:
		if on_lane(ls, x):
			x += 1
			continue
		var x2 := x
		while x2 < f.x - i and not on_lane(ls, x2):
			x2 += 1
		var c := Vector3((x + x2) / 2.0, mid, 0)
		var w := float(x2 - x)
		p.box(c + Vector3(0, 0, (h - t) / 2.0), Vector3(w, ln, h + t), side, Basis(), ["+z", "-z"])
		deck.face([Vector3(x, y0, h), Vector3(x2, y0, h), Vector3(x2, y1, h), Vector3(x, y1, h)], up, Color.WHITE)
		for s: float in [-1.0, 1.0]: # 선로 쪽 끝: 흰 턱 + 노란 안전선
			var ex := float(x if s < 0 else x2)
			if not on_lane(ls, int(ex) - (1 if s < 0 else 0)):
				continue
			p.plate(Vector3(ex + s * 0.012, mid, h - 0.1), Vector3(0, ln / 2.0, 0), Vector3(0, 0, 0.1), Vector3(s, 0, 0), Co.color(S.lip))
			p.plate(Vector3(ex + s * 0.012, mid, 0.14), Vector3(0, ln / 2.0, 0), Vector3(0, 0, 0.14), Vector3(s, 0, 0), side.darkened(0.25))
			var thin := w < 1.5 # 한 칸짜리 섬은 안전선 두 줄이 겹치지 않게 가늘게
			var sw := float(S.safe_w) * (0.6 if thin else 1.0)
			var sx := ex - s * (float(S.safe_at) * (0.5 if thin else 1.0) + sw / 2.0)
			p.plate(Vector3(sx, mid, h + 0.008), Vector3(sw / 2.0, 0, 0), Vector3(0, ln / 2.0, 0), up, Co.color(S.safe))
			edges.append([ex, s, minf(float(SC.HATCH.top), w / 2.0)])
			for k in int(ln) * int(S.bumps):
				var by := y0 + (k + 0.5) / float(S.bumps)
				for q in [-0.25, 0.25]:
					p.plate(Vector3(sx + q * sw, by, h + 0.014), Vector3(sw * 0.13, 0, 0), Vector3(0, 0.07, 0), up, Co.color(S.safe_dark))
		x = x2
	# 선로
	var bed := []
	bed.resize(Mesh.ARRAY_MAX)
	var bp := PackedVector3Array()
	var bn := PackedVector3Array()
	var bu := PackedVector2Array()
	var bw := PackedVector2Array() # 예고 띠 표시
	var bi := PackedInt32Array()
	for e in edges: # 예고 띠: 승강장 끝 윗면 + 선로 옆벽
		var j := lane_at(ls, int(e[0]) - (1 if e[1] < 0 else 0))
		var fwd := int(ds[j]) > 0 if j < ds.size() else true
		var up_at := Vector3(e[0] + e[1] * 0.02, 0, h + 0.022)
		for f2 in [[up_at, up_at - Vector3(e[1] * e[2], 0, 0), up, e[2]], [up_at, Vector3(up_at.x, 0, 0.0), Vector3(e[1], 0, 0), h]]:
			var i0 := bp.size()
			for q in [[f2[0], 0.0, 0.0], [f2[1], f2[3], 0.0], [f2[1], f2[3], ln], [f2[0], 0.0, ln]]:
				bp.append(q[0] + Vector3(0, y0 + q[2] if fwd else y1 - q[2], 0))
				bn.append(f2[2])
				bu.append(Vector2(q[1], q[2]))
				bw.append(Vector2(1.0, 1.0 if fwd else -1.0))
			var turn: bool = (bp[i0 + 1] - bp[i0]).cross(bp[i0 + 2] - bp[i0]).dot(f2[2]) > 0.0 # 고도 앞면 = 시계 방향
			bi.append_array([i0, i0 + 2, i0 + 1, i0, i0 + 3, i0 + 2] if turn else [i0, i0 + 1, i0 + 2, i0, i0 + 2, i0 + 3])
	for j in ls.size():
		var a := float(ls[j][0])
		var b := float(ls[j][-1]) + 1.0
		var cx := (a + b) / 2.0
		p.box(Vector3(cx, mid, -t / 2.0), Vector3(b - a, ln, t), side, Basis(), ["+z", "-z"])
		var fwd := int(ds[j]) > 0 if j < ds.size() else true
		var i0 := bp.size()
		for q in [Vector2(a, y0), Vector2(b, y0), Vector2(b, y1), Vector2(a, y1)]:
			bp.append(Vector3(q.x, q.y, 0.0))
			bn.append(up)
			bu.append(Vector2(q.x - cx, q.y - y0 if fwd else y1 - q.y))
			bw.append(Vector2.ZERO)
		bi.append_array([i0, i0 + 2, i0 + 1, i0, i0 + 3, i0 + 2])
		var e := float(SC.CITY.end)
		for s: float in [-1.0, 1.0]:
			p.box(Vector3(cx + s * float(S.rail_at), f.y / 2.0, float(S.rail_h) / 2.0), Vector3(S.rail_w, f.y + 2.0 * e, S.rail_h), Co.color(S.rail)) # 레일만 굴까지 이어짐 → 그 사이는 빈 곳
			var ey := y0 if s < 0 else y1
			var ew := float(S.end_w) / 2.0
			p.plate(Vector3(cx, ey - s * ew, 0.018), Vector3((b - a) / 2.0, 0, 0), Vector3(0, ew, 0), up, Co.color(S.end[0]))
			City.hatch(p, Vector3(cx, ey - s * ew, 0.024), Vector3(1, 0, 0), Vector3(0, 1, 0), (b - a) / 2.0, ew, up, Co.color(S.end[1]))
	# 판 밑: 구덩이까지 내려가는 콘크리트
	var u := float(S.depth) - t
	p.box(Vector3(f.x / 2.0, mid, -t - u / 2.0), Vector3(f.x - 2.0 * i - 0.3, ln - 0.3, u), Co.color(S.under), Basis(), ["-z", "+z"])
	for q in ps:
		p.add(prop_parts(q), Transform3D(Basis(), Vector3(q.x, q.y, height(ls, f.x, f.y, 0, int(q.x), int(q.y)))))
	bed[Mesh.ARRAY_VERTEX] = Roof.TO_GODOT * bp
	bed[Mesh.ARRAY_NORMAL] = Roof.TO_GODOT * bn
	bed[Mesh.ARRAY_TEX_UV] = bu
	bed[Mesh.ARRAY_TEX_UV2] = bw
	bed[Mesh.ARRAY_INDEX] = bi
	if not deck.pos.is_empty():
		deck.mesh("", ground)
		ground.surface_set_material(ground.get_surface_count() - 1, mats.deck)
	ground.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, bed)
	ground.surface_set_material(ground.get_surface_count() - 1, mats.bed)
	var m := p.mesh()
	m.surface_set_material(0, mats.solid)
	return m


# 소품 하나 (칸 모서리가 원점). bench = 나무 살 의자 (윗면이 딛는 자리) · vend = 자판기
static func prop_parts(q: Dictionary) -> Roof.Parts:
	var K: Dictionary = SC.PROP
	var p := Roof.Parts.new()
	var w := float(q.w)
	var d := float(q.d)
	var h := float(q.h)
	var e := float(K.inset)
	var ink := Co.color(SC.STAGE.ink)
	var c := Vector3(w / 2.0, d / 2.0, 0)
	if str(q.k) == "vend":
		var k := Co.color(K.vend)
		p.box(c + Vector3(0, 0, h / 2.0), Vector3(w - e * 2, d - e * 2, h), k, Basis(), ["-z"], Co.color(K.vend_dark))
		for s: float in [-1.0, 1.0]: # 앞뒤가 같은 얼굴 (어느 쪽에서 봐도 자판기)
			var n := Vector3(s, 0, 0)
			var o := Vector3(w / 2.0 + s * (w / 2.0 - e + 0.008), d / 2.0, 0)
			var u := Vector3(0, 1, 0)
			var put := func(y: float, z: float, hu: float, hv: float, l: float, col: Color): p.plate(o + u * y + Vector3(s * l, 0, z), u * hu, Vector3(0, 0, hv), n, col)
			put.call(0.0, h * 0.66, 0.36, h * 0.25, 0.0, ink)
			put.call(0.0, h * 0.66, 0.33, h * 0.235, 0.004, Co.color(K.vend_glass))
			for r in 3:
				for i in 4:
					put.call((i - 1.5) * 0.15, h * (0.5 + r * 0.155), 0.05, 0.085, 0.008, Co.color(K.cans[(i + r * 3) % K.cans.size()]))
				put.call(0.0, h * (0.445 + r * 0.155), 0.33, 0.014, 0.008, Co.color(K.vend))
			put.call(0.0, h * 0.95, 0.36, 0.05, 0.0, Co.color(SC.GATE.mark))
			put.call(-0.1, h * 0.17, 0.22, 0.12, 0.0, ink)
			put.call(0.28, h * 0.27, 0.05, 0.1, 0.0, Co.color(SC.STAGE.lip))
		return p
	var wood := Co.color(K.bench)
	var dk := Co.color(K.bench_dark)
	var along := Vector3(0, 1, 0) if d >= w else Vector3(1, 0, 0)
	var out := Vector3(1, 0, 0) if d >= w else Vector3(0, 1, 0)
	var ln := maxf(w, d)
	var hw := minf(w, d) / 2.0 - e
	for s: float in [-1.0, 1.0]: # 다리판
		p.box(c + along * s * (ln / 2.0 - 0.2) + Vector3(0, 0, (h - 0.14) / 2.0), (out * (hw * 2.0 - 0.1) + along * 0.14 + Vector3(0, 0, h - 0.14)).abs(), Co.color(K.leg), Basis(), ["-z"])
	p.box(c + Vector3(0, 0, h * 0.42), (out * (hw * 2.0 - 0.24) + along * (ln - 0.5) + Vector3(0, 0, 0.1)).abs(), dk)
	for i in 4: # 나무 살 넷
		var o := (i - 1.5) * hw * 0.5
		p.box(c + out * o + Vector3(0, 0, h - 0.07), (out * hw * 0.42 + along * (ln - e * 2.0) + Vector3(0, 0, 0.14)).abs(), wood)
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
	var sub: Dictionary = st.sub if st.get("sub") is Dictionary else {}
	var e := int(roof.get("edge", 0))
	var pr: Array = roof.get("props", []) if roof.get("props") is Array else []
	var w = roof.get("warn")
	var fresh := not _on or fs != field or e < edge # 처음 봄·판 크기 바뀜·새 판
	_on = true
	if fresh:
		_stop_falls()
		clock = -INF
		_ran = false
	var grid: PackedByteArray = grid_fn.call() if grid_fn.is_valid() else PackedByteArray()
	field = fs
	lanes = sub.lanes if sub.get("lanes") is Array and not sub.lanes.is_empty() else lanes_of(fs.x)
	dirs = sub.dir if sub.get("dir") is Array else [1, -1]
	_sync_city()
	if fresh or e != edge:
		_gate_at = gates_of(lanes, fs.x, fs.y, e)
	if not fresh and e > edge:
		for r in range(edge, e):
			_drop_ring(r, pr)
	edge = e
	props = pr
	warn = float(w) if w != null else -1.0
	_sync_stage()
	if floor_mesh != null:
		floor_mesh.visible = false
	_sync_skip()
	_train(sub, st.get("time"), dt)
	_place_gates()
	_place_ring()
	_step_falls(dt)
	_grid_last = grid


func clear() -> void:
	if not _on:
		return
	_on = false
	visible = false
	_stop_falls()
	edge = 0
	warn = -1.0
	alarm = 0.0
	clock = -INF
	_ran = false
	props = []
	_snap_time = null
	train.visible = false
	if not skip.is_empty():
		skip = {}
		_skip_key = ""
		skip_ver += 1
	if floor_mesh != null and field.x > 0:
		floor_mesh.visible = true
		(floor_mesh.mesh as BoxMesh).size = Vector3(field.x, WC.FLOOR_THICK, field.y)
		floor_mesh.position = Co.gxyz(field.x / 2.0, field.y / 2.0, -WC.FLOOR_THICK / 2.0)


func on_event(_e: Dictionary) -> void:
	pass # 전철·무너짐은 스냅샷만으로 그림


# 역을 새로 지어야 하나 (판 크기·화질이 바뀜 — world.gd 가 입장 쪼개기 한 칸으로 침)
func stale(st: Dictionary) -> bool:
	return is_map(st) and st.has("field") and city_key(int(st.field.w), int(st.field.d), low) != _city_key


static func city_key(w: int, d: int, low_gfx: bool) -> String:
	return "%d %d %s" % [w, d, low_gfx]


func _sync_city() -> void:
	var key := city_key(field.x, field.y, low)
	if key == _city_key:
		return
	_start_city(field.x, field.y, lanes)
	_city_steps.run(INF) # 미리 못 지었으면 남은 것을 한 번에 (승강장 메시가 역을 끼고 만들어져 반쪽으로는 못 그림)
	_city_key = key
	_stage_key = ""


var _city_steps := Roof.Steps.new()


func _start_city(w: int, d: int, ls: Array) -> void:
	var key := city_key(w, d, low)
	if _city_steps.key != key:
		_city_parts = Roof.Parts.new()
		_city_steps.start(key, City.steps(_city_parts, w, d, ls, low))


# 다음 판이 지하철이면 판 사이 (고르기·전환) 에 프레임마다 조금씩 미리 지음
func _process(_dt: float) -> void:
	var store := Roof.auto("Store")
	var n := Vector2i.ZERO if _on or store == null else Roof.next_size(store.state, SC.ID)
	low = Roof.low_now(low)
	if n.x > 0 and city_key(n.x, n.y, low) != _city_key:
		_start_city(n.x, n.y, lanes_of(n.x))
		_city_steps.run(SC.BUILD_MS)


func _sync_stage() -> void:
	var inner := edge + (1 if warn >= 0.0 else 0) # 곧 무너질 줄은 따로 떨리는 타일로 그림
	var key := "%s|%d|%s|%s|%s" % [field, inner, lanes, dirs, props]
	if key == _stage_key:
		return
	_stage_key = key
	city.mesh = _city_mesh()
	stage.mesh = stage_mesh(field, lanes, dirs, inner, props, _mats, city.mesh)


func _sync_skip() -> void:
	var key := "%s|%d|%s|%s" % [field, edge, lanes, props]
	if key == _skip_key:
		return
	_skip_key = key
	skip = cells_of(lanes, field, edge, props)
	skip_ver += 1


# 카메라가 가림으로 안 세는 칸: 스크린도어 윗칸 (유리). 같은 판이면 같은 사전
var _wires := {}
var _wires_key := ""


func wire_cells(st: Dictionary) -> Dictionary:
	var f: Dictionary = st.get("field", {})
	var e := int((st.roof as Dictionary).get("edge", 0)) if st.get("roof") is Dictionary else 0
	var w := int(f.get("w", 0))
	var d := int(f.get("d", 0))
	var ls: Array = st.sub.lanes if st.get("sub") is Dictionary and st.sub.get("lanes") is Array else lanes_of(w)
	var key := "%d %d %d %s" % [w, d, e, ls]
	if key != _wires_key:
		_wires_key = key
		_wires = {}
		if e == 0:
			for y in d:
				for x in w:
					var h := height(ls, w, d, 0, x, y)
					if h > SC.PLATFORM:
						_wires[Vector3i(x, y, h - 1)] = true
	return _wires


# ---- 전철
func _train(sub: Dictionary, time, dt: float) -> void:
	var on = sub.get("on")
	var inn = sub.get("in")
	var v := float(sub.get("v", SC.SPEED))
	var ln := float(sub.get("len", SC.LEN))
	_speed = v
	if not is_equal_approx(ln, _train_len):
		_train_len = ln
		train.multimesh.mesh = Train.mesh(ln)
	var fresh: bool = _snap_time == null or time != _snap_time
	_snap_time = time
	_late = 0.0 if fresh else _late + dt * 1000.0
	var gone := Train.gone_ms(field.y, v, ln)
	_ran = on != null or (_ran and clock < gone)
	if _ran and on == null:
		clock += dt * 1000.0 # 판정이 끝난 뒤 꼬리까지 굴로 들어감
	else:
		var want: float = float(on) if on != null else (-float(inn) if inn != null else -INF)
		if fresh and (clock == -INF or want == -INF or absf(want - clock) > LEAD_MS * 1.5):
			clock = want
		elif _late < LEAD_MS:
			clock += dt * 1000.0
			if fresh:
				clock += (want - clock) * 0.25 # 스냅샷이 들쭉날쭉 와도 고르게 달림
	alarm = 1.0 if on != null else 0.0 if _ran else clampf(1.0 + clock / SC.WARN_MS, 0.0, 1.0)
	# 빗금: 오는 쪽부터 덮이고 점점 빨리 흐름
	var K: Dictionary = SC.HATCH
	_hatch = _hatch + dt * lerpf(K.rate[0], K.rate[1], alarm) if alarm > 0.0 else 0.0
	(_mats.bed as ShaderMaterial).set_shader_parameter("hatch", Vector3(alarm * SC.WARN_MS / float(K.sweep) * (field.y + 2.0), fposmod(_hatch, float(K.step)), K.step))
	# 띠는 깜빡 (움직임 줄이기면 켜진 채)
	_blink = _blink + dt * lerpf(K.blink[0], K.blink[1], alarm) if alarm > 0.0 else 0.0
	var view := Roof.auto("View")
	var lit := fposmod(_blink, 1.0) < 0.5 or view != null and bool(view.settings.get("reducedMotion", false))
	if lit != _lit:
		_lit = lit
		for c in ["a", "b"]:
			(_mats.bed as ShaderMaterial).set_shader_parameter("band_" + c, Co.color(K[c] if lit else K["off_" + c]))
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	var list := []
	for i in lanes.size():
		var x = Train.place(lanes[i], _dir(i), clock, field.y, v, ln)
		if x != null and (cam == null or not Train.inside(x, cam.global_position, ln)): # 카메라를 지나는 동안은 안 그림 (속에서는 먹선 껍질이 화면을 덮음)
			list.append(x)
	RV._put(train, list)


func _dir(i: int) -> int:
	return int(dirs[i]) if i < dirs.size() else 1


# i 번째 선로의 전철 앞머리 (게임 좌표, 선로 바닥 가운데). 판에 없으면 null — 앞유리에 붙는 사람·바람 (fx/) 이 씀
func train_front(i: int):
	if not train.visible or i >= lanes.size() or clock <= Train.seen_ms(_speed):
		return null
	return Vector3((float(lanes[i][0]) + float(lanes[i][-1]) + 1.0) / 2.0, Train.front_y(_dir(i), clock, field.y, _speed), 0.0)


# ---- 스크린도어·무너지는 줄
func _shake(c: Vector2i) -> Vector3:
	if warn < 0.0:
		return Vector3.ZERO
	var R: Dictionary = WC.ROOF
	var k: float = lerpf(R.shake[1], R.shake[0], clampf(warn / 3000.0, 0.0, 1.0))
	var p := c.x * 12.9 + c.y * 7.3
	var t := _t * float(R.shake_hz)
	return Vector3(sin(t * 1.3 + p), sin(t * 1.7 + p * 1.7), sin(t + p * 2.3) - 0.6) * k


static func gate_xf(g: Array, off := Vector3.ZERO) -> Transform3D:
	return RV.rail_xf(g[0], -g[1], off + Vector3(0, 0, SC.PLATFORM))


var _gate_state := ""


func _place_gates() -> void:
	if _fall_t >= 0.0 and edge > 0: # 떨어지는 중 (_step_falls 가 옮김)
		return
	var run := _ran and not _gate_at.is_empty()
	var state := "%s %d %s" % [field, _gate_at.size(), "움직임 %f" % _t if run or warn >= 0.0 else ""]
	if state == _gate_state:
		return
	_gate_state = state
	var R: Dictionary = WC.ROOF
	var K: Dictionary = SC.GATE
	var tint := Color.WHITE
	if warn >= 0.0:
		tint = Color.WHITE.lerp(Color(R.warn_tint[0], R.warn_tint[1], R.warn_tint[2]), 0.45 + 0.55 * absf(sin(_t * PI * lerpf(R.warn_hz[1], R.warn_hz[0], clampf(warn / 3000.0, 0.0, 1.0)))))
	var list := []
	for g in _gate_at:
		var o := _shake(g[0])
		if run: # 전철 바람에 덜컹
			o += Vector3(g[1].x, g[1].y, 0) * sin(_t * float(K.rattle_hz) + (g[0].x + g[0].y) * 2.1) * float(K.rattle)
		list.append(gate_xf(g, o))
	RV._put(gates, list)
	for i in list.size():
		gates.multimesh.set_instance_color(i, tint)


func _ring_top(c: Vector2i) -> float:
	return 0.0 if on_lane(lanes, c.x) else float(SC.PLATFORM)


func _place_ring() -> void:
	if _fall_t >= 0.0:
		return
	if warn < 0.0:
		ring.visible = false
		return
	var list := []
	for c: Vector2i in RV.ring_cells(field.x, field.y, edge):
		var o := _shake(c)
		var tl := float(WC.ROOF.tilt) * (1.0 - clampf(warn / 3000.0, 0.0, 1.0))
		var b := Basis(Vector3(1, 0, 0), sin(_t * 13.0 + c.x * 3.1 + c.y) * tl) * Basis(Vector3(0, 0, 1), sin(_t * 15.0 + c.y * 2.7) * tl)
		list.append(Transform3D(b, Co.gxyz(c.x + 0.5 + o.x, c.y + 0.5 + o.y, _ring_top(c) + minf(o.z, 0.0))))
	RV._put(ring, list)


# ring 번째 줄이 떨어짐: 타일 + (첫 줄이면) 스크린도어 + 그 줄에 쌓인 블록 + 사라진 소품
func _drop_ring(r: int, new_props: Array) -> void:
	_stop_falls()
	_fall_t = 0.0
	_gate_state = ""
	var GV = load("res://world/grid_view.gd") # 자동 로드 (Store) 를 쓰는 파일이라 미리 읽지 않음 (roof_view.gd 와 같은 까닭)
	var tiles := []
	var boxes := []
	var cols := []
	var when := {}
	for c: Vector2i in RV.ring_cells(field.x, field.y, r):
		var o := {"delay": _rng.randf() * float(WC.ROOF.fall_wait), "axis": Vector3(_rng.randf_range(-1, 1), 0.2, _rng.randf_range(-1, 1)).normalized()}
		when[c] = o
		tiles.append(_fall(ring, tiles.size(), Transform3D(Basis(), Co.gxyz(c.x + 0.5, c.y + 0.5, _ring_top(c))), o, Vector3(0, -0.5, 0)))
		for z: int in field.z:
			var g: int = (z * field.y + c.y) * field.x + c.x
			if g < _grid_last.size() and _grid_last[g] != 0 and not skip.has(g):
				boxes.append(_fall(fall_box, boxes.size(), Transform3D(Basis(), Co.gxyz(c.x + 0.5, c.y + 0.5, z + 0.5)), o, Vector3.ZERO))
				cols.append(GV.shape_color(_grid_last[g], G3.PIECE_COLORS))
	var doors := []
	for g in gates_of(lanes, field.x, field.y) if r == 0 else []:
		doors.append(_fall(gates, doors.size(), gate_xf(g), when[g[0]], Vector3(0, 0.7, 0)))
	RV._put(ring, tiles)
	RV._put(fall_box, boxes)
	RV._put(gates, doors)
	for i in cols.size():
		fall_box.multimesh.set_instance_color(i, cols[i])
	for i in doors.size():
		gates.multimesh.set_instance_color(i, Color.WHITE)
	for q in props:
		if not new_props.any(func(b): return b.x == q.x and b.y == q.y):
			var n := MeshInstance3D.new()
			n.mesh = prop_parts(q).mesh()
			n.material_override = _mats.solid
			add_child(n)
			_falls.append({"node": n, "xf": Transform3D(Basis(), Co.gxyz(q.x, q.y, SC.PLATFORM)), "delay": _rng.randf() * float(WC.ROOF.fall_wait), "axis": Vector3(_rng.randf_range(-1, 1), 0.1, _rng.randf_range(-1, 1)).normalized(), "mid": Vector3(q.w / 2.0, q.h / 2.0, -q.d / 2.0)})


func _fall(n: MultiMeshInstance3D, i: int, xf: Transform3D, o: Dictionary, mid: Vector3) -> Transform3D:
	_falls.append({"mm": n.multimesh, "i": i, "xf": xf, "delay": o.delay, "axis": o.axis, "mid": mid})
	return xf


func _step_falls(dt: float) -> void:
	if _fall_t < 0.0:
		return
	_fall_t += dt
	if _fall_t * 1000.0 > float(WC.ROOF.fall_ms):
		_stop_falls()
		return
	for o in _falls:
		if o.has("node"):
			(o.node as Node3D).transform = RV.fall_xf(o, _fall_t)
		else:
			(o.mm as MultiMesh).set_instance_transform(o.i, RV.fall_xf(o, _fall_t))


func _stop_falls() -> void:
	_fall_t = -1.0
	for o in _falls:
		if o.has("node"):
			o.node.queue_free()
	_falls.clear()
	_gate_state = ""
	for n in [ring, fall_box, gates]:
		n.visible = false
