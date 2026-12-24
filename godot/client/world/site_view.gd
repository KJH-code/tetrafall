# 공사장 맵 모습 (W2): 스냅샷 site {z, step, in, rim, top} (docs/remake/interfaces-2.md C) 와 격자 → 철골 단·드럼통·거푸집 벽 + 안전망·차오르는 시멘트·다음 높이 점선·눈금자, 뒤에 짓다 만 동네 (site_city.gd).
# 상태로만 그림 (중간에 들어와도 맞음). 이벤트는 흔들림만 더함. 지형 칸 (격자 값 TERRAIN) 은 여기서 그리므로 skip 에 넣어 격자 그리기 (grid_view) 가 건너뜀.
# 단·벽 높이는 격자에서 읽음 (배치 식을 여기 또 적지 않음). 수치·색 world/site_config.gd. 맵 뷰 약속은 interfaces-2.md H
# 메시 묶음 여섯: 배경 · 바닥판 (판 것을 빌려 재질만 바꿈) · 철골 단 (드럼통 포함) · 벽 층 · 안전망 · 시멘트 (표면·점선·눈금자·자국·쏟아지는 기둥)
extends Node3D

const C := preload("res://core/config.gd")
const Co := preload("res://core/coords.gd")
const Cells := preload("res://world/cells.gd")
const SC := preload("res://world/site_config.gd")
const WC := preload("res://world/world_config.gd")
const Town := preload("res://world/site_city.gd")
const City := preload("res://world/roof_city.gd")
const G3 := preload("res://shaders/g3.gd")
const PR := preload("res://core/print_config.gd")
const CEMENT := preload("res://shaders/cement.gdshader")
const UP := Vector3(0, 0, 1)

# 안전망: 가로 띠가 굵은 플라스틱 그물. 멀어서 뭉개지면 고른 옅은 색 (옥상 철망과 같은 수)
const NET_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;
uniform vec4 col : source_color;
uniform vec4 look; // 칸마다 그물눈 가로·세로 · 줄 px · 줄 폭 (칸)
uniform vec4 tone; // 진하기 · 뭉개졌을 때 비율 · 벽 밖에서 볼 때 진하기·줄 폭 배율 (카메라가 벽 너머로 물러났을 때 내 몸이 보이게)
void fragment() {
	vec2 p = UV * look.xy;
	bool inside = FRONT_FACING;
	vec2 fw = fwidth(p) + 1e-5;
	vec2 w = max(vec2(look.w) * look.xy * vec2(0.5, 0.9) * (inside ? 1.0 : tone.w), fw * look.z * VIEWPORT_SIZE.y / 720.0 * 0.5);
	vec2 d = abs(fract(p - 0.5) - 0.5);
	vec2 l = 1.0 - smoothstep(w - fw * 0.5, w + fw * 0.5, d);
	float k = mix(max(l.x, l.y), inside ? tone.y : tone.y * 0.5, smoothstep(0.3, 0.6, max(fw.x, fw.y)));
	float band = step(0.9, UV.y) + step(UV.y, 0.1); // 위아래 꿰맨 단
	ALBEDO = col.rgb;
	ALPHA = max(k, min(band, 1.0)) * (inside ? tone.x : tone.z);
}
"""

var floor_mesh: MeshInstance3D = null # 바닥판 (world.gd 가 grid_view 것을 줌, 없으면 스스로 만듦) — 켜진 동안 철근 바닥 재질
var grid_fn := Callable() # () -> PackedByteArray 지금 격자
var skip := {} # 여기서 그리는 격자 칸 번호
var skip_ver := 0
var low := false
var field := Vector3i.ZERO
var rim := 0
var surf := -1.0 # 시멘트 표면 (= site.z)
var top := 0.0 # 다음에 멈출 높이 (= site.top)
var steps := PackedByteArray() # 칸마다 단 높이 (소품 빼고)
var props: Array = []

var town := MeshInstance3D.new()
var steel := MeshInstance3D.new()
var wall := MultiMeshInstance3D.new()
var net := MeshInstance3D.new()
var cement := MeshInstance3D.new()

var _on := false
var _town_key := ""
var _size_key := ""
var _steel_key := ""
var _band_key := ""
var _grid := PackedByteArray()
var _floor_mat: ShaderMaterial = null
var _floor_was: Material = null
var _own_floor := false
var _solid_tex: ImageTexture = null
var _solid_n := 0
var _grow := 1.0 # 벽 맨 위 층이 밀려 올라온 만큼 0~1
var _clock := 0.0
var _t := 0.0
var _stir := 0.0
var _pour := 0.0
var _men := {} # 사람 번호 → {p, dent, k, pulse}
var _sky_set := false
var _built := false


static func is_map(st: Dictionary) -> bool:
	return str((st.map as Dictionary).get("id", "") if st.get("map") is Dictionary else "") == SC.MAP


# ---- 순수 계산 (테스트 tests/comic/test_site.gd)
static func on_rim(x: int, y: int, w: int, d: int) -> bool:
	return x == 0 or y == 0 or x == w - 1 or y == d - 1


# 칸마다 이어진 지형 높이 (z 0 부터). 소품이 선 칸은 소품 높이를 뺌. 바깥 줄은 벽이라 0
static func step_heights(g: PackedByteArray, f: Vector3i, prop_list: Array) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(f.x * f.y)
	for y in range(1, f.y - 1):
		for x in range(1, f.x - 1):
			var i := y * f.x + x
			var h := 0
			while h < f.z and g[h * f.x * f.y + i] == Cells.TERRAIN:
				h += 1
			out[i] = h
	for p in prop_list:
		for y in range(int(p.y), int(p.y) + int(p.d)):
			for x in range(int(p.x), int(p.x) + int(p.w)):
				if not on_rim(x, y, f.x, f.y):
					out[y * f.x + x] = maxi(0, out[y * f.x + x] - int(p.h))
	return out


# 여기서 그리는 격자 칸 번호: 벽 높이 아래의 바깥 줄 · 단 · 소품. 그 밖의 지형 값은 격자 그리기에 맡김
static func cells_of(g: PackedByteArray, f: Vector3i, rim_h: int, hs: PackedByteArray, prop_list: Array) -> Dictionary:
	var out := {}
	var a := f.x * f.y
	var extra := {} # 소품 칸 → 높이
	for p in prop_list:
		for y in range(int(p.y), int(p.y) + int(p.d)):
			for x in range(int(p.x), int(p.x) + int(p.w)):
				extra[y * f.x + x] = int(p.h)
	var i := g.find(Cells.TERRAIN)
	while i >= 0:
		var c := i % a
		var z := i / a
		if z < (rim_h if on_rim(c % f.x, c / f.x, f.x, f.y) else hs[c] + int(extra.get(c, 0))):
			out[i] = true
		i = g.find(Cells.TERRAIN, i + 1)
	return out


# 높이 z 에서 빈 안쪽 칸과 막힌 이웃 사이의 면: [칸 x, 칸 y, 이웃 쪽 dx, dy, 벽인가]
static func faces_at(g: PackedByteArray, f: Vector3i, z: int) -> Array:
	var out := []
	if z < 0 or z >= f.z:
		return out
	var o := z * f.x * f.y
	for y in range(1, f.y - 1):
		for x in range(1, f.x - 1):
			if g[o + y * f.x + x] != 0:
				continue
			for q in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if g[o + (y + q.y) * f.x + x + q.x] != 0:
					out.append([x, y, q.x, q.y, on_rim(x + q.x, y + q.y, f.x, f.y)])
	return out


# 오르기 전 예고 중인가
static func warning(site: Dictionary) -> bool:
	return site.get("in") != null and float(site.get("in")) <= float(SC.MARK.warn_ms)


# ---- 만들기
func _ready() -> void:
	_build()
	visible = _on


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_inside_tree() and not is_visible_in_tree():
		_sky(false) # 메뉴·다른 맵으로 가면 하늘을 되돌림


func _build() -> void:
	if _built:
		return
	_built = true
	var K: Dictionary = SC.CITY
	var solid := G3.toon_material(Color.WHITE, {"vertex_color": true, "dot_world": true, "ink": WC.ROOF.ink_px})
	var far := G3.toon_material(Color.WHITE, {"vertex_color": true, "dot_world": true, "ink": K.ink_px})
	far.set_shader_parameter("flat_two", K.flat)
	_mats = {"solid": solid, "far": far, "net": net_material()}
	town.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	net.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cement.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cement.material_override = cement_material()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	wall.multimesh = mm
	for n in [town, steel, wall, net, cement]:
		add_child(n)
	_floor_mat = G3.floor_material(null)
	for k in ["a", "b", "rim"]:
		_floor_mat.set_shader_parameter("f_" + k, Co.color(SC.FLOOR[k]))
	_floor_mat.set_shader_parameter("f_line", Color(0, 0, 0, 0)) # 칸 줄은 철근 (rebar)
	_sized(Vector3i(C.FIELD_SIZES.values()[0], C.FIELD_SIZES.values()[0], int(C.GRID_H))) # 재질 미리 그리기 (warm_comic) 가 훑게 메시까지


var _mats := {}


static func net_material() -> ShaderMaterial:
	var s := Shader.new()
	s.code = NET_SHADER
	var m := ShaderMaterial.new()
	m.shader = s
	var N: Dictionary = SC.NET
	m.set_shader_parameter("col", Co.color(N.col))
	m.set_shader_parameter("look", Vector4(N.cells[0], N.cells[1], N.line[0], N.line[1]))
	m.set_shader_parameter("tone", Vector4(N.a, N.far, N.outside[0], N.outside[1]))
	return m


static func cement_material() -> ShaderMaterial:
	var K: Dictionary = SC.CEMENT
	var M: Dictionary = SC.MARK
	var m := ShaderMaterial.new()
	m.shader = CEMENT
	for q in [["col", K.col], ["col_low", K.low], ["col_high", K.high], ["col_ink", K.ink], ["col_stone", K.stone], ["mark_calm", M.calm], ["mark_warn", M.warn], ["paper", M.paper]]:
		m.set_shader_parameter(q[0], Co.color(q[1]))
	m.set_shader_parameter("look", Vector4(K.lump, K.shade, K.stroke[0], K.stroke[1]))
	m.set_shader_parameter("stone_k", Vector4(K.stone_k[0], K.stone_k[1], K.stone_k[2], K.stone_k[3]))
	m.set_shader_parameter("edge", Vector4(K.edge[0], K.edge[1], K.smear[0], K.smear[1]))
	m.set_shader_parameter("man_k", Vector4(K.body[0], K.body[1], K.body[2], 0.0))
	m.set_shader_parameter("dash", Vector4(M.dash[0], M.dash[1], M.h[0], M.h[1]))
	m.set_shader_parameter("tick", M.tick)
	var P: Dictionary = SC.POUR
	m.set_shader_parameter("pour_k", Vector4(P.r[0], P.r[1], P.mound[0], P.mound[1]))
	return m


# 메시 하나 = 표면 하나 (면 + 먹선 두 번 그림). 납작한 네모도 같이 넣음 — 따로 빼면 그리기 (해 그림자까지) 가 묶음마다 하나씩 늘어남
func _one(p: City.Parts, mat: String) -> ArrayMesh:
	var m := p.mesh()
	if m.get_surface_count() > 0:
		m.surface_set_material(0, _mats[mat])
	return m


# 네 변을 도는 틀: 변 가운데 자리와 방향 (u 변을 따라, n 안쪽), 변 길이
static func sides(w: float, d: float) -> Array:
	return [[Vector3(w / 2.0, 0, 0), Vector3(1, 0, 0), Vector3(0, 1, 0), w], [Vector3(w, d / 2.0, 0), Vector3(0, 1, 0), Vector3(-1, 0, 0), d],
		[Vector3(w / 2.0, d, 0), Vector3(-1, 0, 0), Vector3(0, -1, 0), w], [Vector3(0, d / 2.0, 0), Vector3(0, -1, 0), Vector3(1, 0, 0), d]]


# 거푸집 벽 한 층 (높이 1칸, 판 전체 둘레): 안은 합판 + 폼타이 자국, 밖은 각목
static func wall_parts(w: int, d: int) -> City.Parts:
	var K: Dictionary = SC.WALL
	var p := City.Parts.new()
	var ply := [Co.color(K.ply), Co.color(K.ply_b)]
	var rib := Co.color(K.rib)
	var seam := Co.color(K.seam)
	var tie := Co.color(K.tie)
	var in_ := 1.0 - float(K.in_)
	for q in 4:
		var s: Array = sides(w, d)[q]
		var u: Vector3 = s[1]
		var n: Vector3 = s[2]
		var ln: float = s[3]
		var rot := Basis(u, n, UP) if u.cross(n).z > 0.0 else Basis(-u, n, UP)
		var full := ln if q % 2 == 0 else ln - 2.0 * in_ # 모퉁이는 두 변만 차지
		p.box(s[0] + n * in_ / 2.0 + UP * 0.5, Vector3(full, in_, 1.0), Co.color(K.outer), rot, ["-z"], ply[1])
		var inner := ln - 2.0
		var cnt := int(ceilf(inner / float(K.panel)))
		for i in cnt:
			var x0 := -inner / 2.0 + i * float(K.panel)
			var x1 := minf(x0 + float(K.panel), inner / 2.0)
			var c: Vector3 = s[0] + n * (in_ + 0.004) + u * (x0 + x1) / 2.0 + UP * 0.5
			p.plate(c, u * (x1 - x0) / 2.0, UP * 0.5, n, ply[(i + q) % 2])
			p.plate(s[0] + n * (in_ + 0.008) + u * x0 + UP * 0.5, u * float(K.seam_w), UP * 0.5, n, seam)
			for h in [0.27, 0.76]:
				for e in ([0.2, 0.8] if x1 - x0 > 1.5 else [0.5]):
					var o: Vector3 = s[0] + n * (in_ + 0.008) + u * lerpf(x0, x1, e) + UP * h
					var pts := []
					for j in 6:
						pts.append(o + (u * cos(TAU * j / 6.0) + UP * sin(TAU * j / 6.0)) * float(K.tie_r))
					p.face(pts, n, tie)
		p.plate(s[0] + n * (in_ + 0.008) + UP * float(K.seam_w), u * inner / 2.0, UP * float(K.seam_w), n, seam)
		for h in [0.25, 0.75]: # 바깥 가로 각목
			p.box(s[0] - n * 0.05 + UP * h, Vector3(ln + 0.2, 0.1, K.rib_h), rib, rot)
		for i in int(ln / 2.0) + 1:
			p.plate(s[0] - n * 0.004 + u * (-ln / 2.0 + 0.5 + i * (ln - 1.0) / int(ln / 2.0)) + UP * 0.5, u * 0.07, UP * 0.5, -n, rib)
	return p


# 벽 맨 위 칸: 발판 + 관 기둥·난간대 (먹선) 와 그물 한 장씩. 원점 = 그 칸 바닥
func _net_mesh(w: int, d: int) -> ArrayMesh:
	var K: Dictionary = SC.NET
	var p := City.Parts.new()
	var pipe := Co.color(K.pipe)
	var r := float(K.pipe_r)
	var top_z := float(K.top)
	var at := 1.0 - float(K.at)
	var pos := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	for q in 4:
		var s: Array = sides(w, d)[q]
		var u: Vector3 = s[1]
		var n: Vector3 = s[2]
		var ln: float = s[3] - 2.0 * at
		var o: Vector3 = s[0] + n * at
		var cnt := maxi(1, int(round(ln / float(K.every))))
		for i in cnt: # 모퉁이 기둥은 한 변이 하나씩
			var c := o + u * (-ln / 2.0 + ln * i / cnt)
			p.tube(c, c + UP * (top_z + 0.05), r, r, 5, pipe)
		for z: float in [top_z, 0.5]:
			p.tube(o - u * ln / 2.0 + UP * z, o + u * ln / 2.0 + UP * z, r * 0.8, r * 0.8, 4, pipe, false)
		var i0 := pos.size()
		for e in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
			pos.append(o + n * 0.02 + u * (e.x - 0.5) * ln + UP * lerpf(0.04, top_z, e.y))
			uv.append(Vector2(e.x * ln, e.y))
		idx.append_array([i0, i0 + 1, i0 + 2, i0, i0 + 2, i0 + 3])
	var m := p.mesh()
	m.surface_set_material(0, _mats.solid)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = City.TO_GODOT * pos
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_INDEX] = idx
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.surface_set_material(1, _mats.net)
	return m


# 철골 단: 층마다 나무 발판 + 옆면은 노란 보·기둥·엑스자 살과 그 안의 그늘 (속이 빈 뼈대로 보이게). 같은 높이로 이어진 칸은 한 조각으로
static func steel_parts(hs: PackedByteArray, f: Vector3i, prop_list: Array) -> City.Parts:
	var K: Dictionary = SC.STEEL
	var p := City.Parts.new()
	var y0 := Co.color(K.yellow)
	var y1 := Co.color(K.yellow_dark)
	var dark := Co.color(K.void)
	var planks := [Co.color(K.plank[0]), Co.color(K.plank[1])]
	var gap := Co.color(K.gap_col)
	var peak := 0
	for h in hs:
		peak = maxi(peak, h)
	var at := func(x: int, y: int) -> int: return hs[y * f.x + x] if x >= 0 and y >= 0 and x < f.x and y < f.y else 0
	# 발판 (줄마다, 같은 높이가 이어진 만큼)
	var pn := int(K.plank_n)
	var ph := float(K.plank_h)
	for y in range(1, f.y - 1):
		var x := 1
		while x < f.x - 1:
			var h: int = at.call(x, y)
			var x1 := x
			while x1 < f.x - 1 and at.call(x1, y) == h:
				x1 += 1
			if h > 0:
				for j in pn:
					var yc := y + (j + 0.5) / pn
					p.box(Vector3((x + x1) / 2.0, yc, h - ph / 2.0), Vector3(x1 - x, 1.0 / pn, ph), planks[(y * pn + j) % 2], Basis(), ["-z"])
					p.plate(Vector3((x + x1) / 2.0, y + float(j) / pn, h + 0.004), Vector3((x1 - x) / 2.0, 0, 0), Vector3(0, float(K.gap) / 2.0, 0), UP, gap)
			x = x1
	_rebar(p, f)
	# 옆면: 네 방향마다 높이 차가 이어진 구간
	for q in 4:
		var n: Vector2i = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)][q]
		var u := Vector2i(absi(n.y), absi(n.x))
		for line in range(1, (f.y if u.x else f.x) - 1):
			var i := 1
			var ln := (f.x if u.x else f.y) - 1
			while i < ln:
				var c := Vector2i(i, line) if u.x else Vector2i(line, i)
				var h: int = at.call(c.x, c.y)
				var h2: int = at.call(c.x + n.x, c.y + n.y)
				var j := i
				while j < ln:
					var e := Vector2i(j, line) if u.x else Vector2i(line, j)
					if at.call(e.x, e.y) != h or at.call(e.x + n.x, e.y + n.y) != h2:
						break
					j += 1
				if h > h2:
					var mid := Vector3(c.x + 0.5 + u.x * (j - i - 1) / 2.0 + n.x * 0.5, c.y + 0.5 + u.y * (j - i - 1) / 2.0 + n.y * 0.5, 0)
					for z in range(h2, h):
						_riser(p, mid, Vector3(u.x, u.y, 0), Vector3(n.x, n.y, 0), j - i, z, h == peak and z == h - 1 and peak > 1, z == h - 1, [y0, y1, dark])
				i = j
	for q in prop_list:
		var under: int = at.call(int(q.x), int(q.y))
		p.add(drum_parts(q), Transform3D(Basis(), Vector3(q.x, q.y, under)))
	return p


# 바닥 칸 줄마다 녹슨 철근 한 가닥 (납작한 네모 + 그늘), 엇갈린 곳에 묶은 매듭
static func _rebar(p: City.Parts, f: Vector3i) -> void:
	var K: Dictionary = SC.FLOOR
	var k := Co.color(K.rust)
	var ink := Co.color(SC.CEMENT.ink)
	var b := float(K.bar) / 2.0
	var s := float(K.under) / 2.0
	for i in range(2, f.x - 1):
		p.plate(Vector3(i, f.y / 2.0, 0.014), Vector3(b, 0, 0), Vector3(0, f.y / 2.0 - 1.0, 0), UP, k)
		p.plate(Vector3(i + b + s, f.y / 2.0, 0.014), Vector3(s, 0, 0), Vector3(0, f.y / 2.0 - 1.0, 0), UP, ink)
	for i in range(2, f.y - 1):
		p.plate(Vector3(f.x / 2.0, i, 0.022), Vector3(f.x / 2.0 - 1.0, 0, 0), Vector3(0, b, 0), UP, k)
		p.plate(Vector3(f.x / 2.0, i + b + s, 0.018), Vector3(f.x / 2.0 - 1.0, 0, 0), Vector3(0, s, 0), UP, ink)
		for j in range(2, f.x - 1):
			if (i + j) % 2 == 0:
				p.plate(Vector3(j, i, 0.028), Vector3(K.knot, K.knot, 0), Vector3(-0.018, 0.018, 0), UP, ink)


# 단 옆면 한 층 (높이 1칸, 길이 ln 칸)
static func _riser(p: City.Parts, c: Vector3, u: Vector3, n: Vector3, ln: int, z: int, mark: bool, deck: bool, k: Array) -> void:
	var K: Dictionary = SC.STEEL
	var rot := Basis(u, n, UP) if u.cross(n).z > 0.0 else Basis(-u, n, UP)
	var o := c + UP * z
	var bh := float(K.beam)
	var ph := float(K.plank_h) if deck else 0.0
	var b := float(K.back)
	var w := float(K.post)
	p.plate(o - n * b + UP * 0.5, u * (ln / 2.0 - b), UP * 0.5, n, k[2]) # 모퉁이에서 옆면 것과 안쪽에서 만남
	p.box(o - n * b / 2.0 + UP * (1.0 - ph - bh / 2.0), Vector3(ln, b, bh), k[0], rot, ["-y"])
	p.box(o - n * b / 2.0 + UP * float(K.foot) / 2.0, Vector3(ln, b, K.foot), k[1], rot, ["-y"])
	var lo := float(K.foot)
	var hi := 1.0 - ph - bh
	for i in ln + 1:
		var x := clampf(-ln / 2.0 + i, -ln / 2.0 + w / 2.0, ln / 2.0 - w / 2.0)
		p.box(o - n * b * 0.55 + u * x + UP * (lo + hi) / 2.0, Vector3(w, b * 0.9, hi - lo), k[0], rot, ["-z", "+z", "-y"])
	for i in ln:
		var x0 := -ln / 2.0 + i + w / 2.0
		var x1 := x0 + 1.0 - w
		var a := [Vector2(x0, lo), Vector2(x1, hi)] if i % 2 == 0 else [Vector2(x0, hi), Vector2(x1, lo)]
		var d: Vector3 = (u * (a[1].x - a[0].x) + UP * (a[1].y - a[0].y)) / 2.0
		p.plate(o - n * b * 0.6 + u * (a[0].x + a[1].x) / 2.0 + UP * (a[0].y + a[1].y) / 2.0, d, d.cross(n).normalized() * float(K.brace), n, k[1])
	if mark: # 꼭대기 테: 노랑·먹 빗금 (여기가 제일 높은 자리)
		var ink := Co.color(K.stripe[1])
		var m := ln * 4
		for i in m:
			var x := -ln / 2.0 + (i + 0.5) * ln / m
			if i % 2 == 0:
				var s := bh / 2.0
				var e := 0.125
				var f := o + n * 0.006 + u * x + UP * (1.0 - ph - s)
				p.face([f + u * (-e - 0.05) - UP * s, f + u * (e - 0.05) - UP * s, f + u * (e + 0.05) + UP * s, f + u * (-e + 0.05) + UP * s], n, ink)


# 드럼통 (칸 모서리가 원점)
static func drum_parts(q: Dictionary) -> City.Parts:
	var K: Dictionary = SC.DRUM
	var p := City.Parts.new()
	var c := Vector3(float(q.w) / 2.0, float(q.d) / 2.0, 0)
	var h := float(q.h)
	var r := float(K.r) * minf(q.w, q.d)
	var sg := int(K.seg)
	p.tube(c, c + UP * (h - 0.02), r, r, sg, Co.color(K.col), true, Co.color(K.lid))
	for z: float in [0.04, 0.36, 0.68, 0.96]:
		p.tube(c + UP * (h * z - 0.03), c + UP * (h * z + 0.03), r + 0.03, r + 0.03, sg, Co.color(K.band), z > 0.9, Co.color(K.band))
	p.tube(c + UP * (h - 0.01), c + UP * (h + 0.005), r - 0.05, r - 0.05, sg, Co.color(K.lid))
	p.tube(c + Vector3(r * 0.5, 0, h), c + Vector3(r * 0.5, 0, h + 0.03), 0.07, 0.07, 6, Co.color(K.band))
	for i in 4: # 노란 마름모 딱지
		var n := Vector3(cos(TAU * (i + 0.05) / 4.0), sin(TAU * (i + 0.05) / 4.0), 0)
		var t := UP.cross(n)
		p.plate(c + n * (r + 0.012) + UP * h * 0.52, (t + UP) * 0.085, (UP - t) * 0.085, n, Co.color(K.mark))
	return p


# ---- 시멘트 메시: 표면 0 = 표면 격자 + 눈금자 + 쏟아지는 기둥 (판 크기마다 한 번), 표면 1 = 점선·들러붙은 자국 (막힌 칸이 바뀔 때)
static func _arrays(pos: PackedVector3Array, nrm: PackedVector3Array, uv: PackedVector2Array, uv2: PackedVector2Array, idx: PackedInt32Array) -> Array:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = pos
	arr[Mesh.ARRAY_NORMAL] = nrm
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	arr[Mesh.ARRAY_INDEX] = idx
	return arr


static func cement_base(w: int, d: int, seg: int) -> Array:
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var idx := PackedInt32Array()
	var nx := (w - 2) * seg + 1
	var ny := (d - 2) * seg + 1
	for y in ny:
		for x in nx:
			pos.append(Vector3(1.0 + float(x) / seg, 0, -1.0 - float(y) / seg))
			nrm.append(Vector3.UP)
			uv.append(Vector2(x, y) / seg)
			uv2.append(Vector2.ZERO)
	for y in ny - 1:
		for x in nx - 1:
			var i := y * nx + x
			idx.append_array([i, i + nx, i + nx + 1, i, i + nx + 1, i + 1] if (x + y) % 2 else [i, i + nx, i + 1, i + 1, i + nx, i + nx + 1])
	for s in sides(w, d): # 눈금자: 변마다 하나, 가운데에서 조금 비켜
		var c: Vector3 = s[0] + s[2] * (1.0 + float(SC.MARK.off)) + s[1] * (floorf(float(s[3]) * 0.22) + 0.0)
		_quad(pos, nrm, uv, uv2, idx, c - s[1] * float(SC.MARK.rod) / 2.0, c + s[1] * float(SC.MARK.rod) / 2.0, s[2], 0.0, 1.0, 2.0)
	var sg := 8 # 쏟아지는 기둥: 자리는 셰이더가 정함 (pour_at)
	var i0 := pos.size()
	var rows := 15
	for r in rows:
		for j in sg:
			var a := TAU * j / sg
			pos.append(Vector3(1.0, 0, -1.0))
			nrm.append(Vector3(cos(a), 0, sin(a)))
			uv.append(Vector2(float(j) / sg, float(r) / (rows - 1)))
			uv2.append(Vector2(5.0, 0))
	for r in rows - 1:
		for j in sg:
			var a := i0 + r * sg + j
			var b := i0 + r * sg + (j + 1) % sg
			idx.append_array([a, a + sg, b, b, a + sg, b + sg])
	return _arrays(pos, nrm, uv, uv2, idx)


# 세로 네모 하나 (높이는 셰이더가 UV.y 로). a → b 는 벽을 따라 (게임 좌표), n 바깥, u0~u1 줄 자리
static func _quad(pos: PackedVector3Array, nrm: PackedVector3Array, uv: PackedVector2Array, uv2: PackedVector2Array, idx: PackedInt32Array, a: Vector3, b: Vector3, n: Vector3, u0: float, u1: float, part: float) -> void:
	var i := pos.size()
	for q in [[a, u0, 0.0], [b, u1, 0.0], [b, u1, 1.0], [a, u0, 1.0]]:
		pos.append(Co.gpos(q[0]))
		nrm.append(Co.gpos(n))
		uv.append(Vector2(q[1], q[2]))
		uv2.append(Vector2(part, 0))
	idx.append_array([i, i + 1, i + 2, i, i + 2, i + 3])


# 점선 (다음 높이의 면) 과 들러붙은 자국 (지금 표면의 면)
static func band_arrays(now: Array, next: Array) -> Array:
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var idx := PackedInt32Array()
	var off := float(SC.MARK.off)
	for k in 2:
		for q in [now, next][k]:
			var n := Vector3(-q[2], -q[3], 0)
			var u := Vector3(absi(q[3]), absi(q[2]), 0)
			var c := Vector3(q[0] + 0.5 + q[2] * 0.5, q[1] + 0.5 + q[3] * 0.5, 0) + n * (off * (0.6 if k == 0 else 1.4))
			var s: float = q[0] if u.x > 0.0 else q[1]
			_quad(pos, nrm, uv, uv2, idx, c - u * 0.5, c + u * 0.5, n, s, s + 1.0, 4.0 if k == 0 else (1.0 if q[4] else 3.0))
	return [] if pos.is_empty() else _arrays(pos, nrm, uv, uv2, idx)


# ---- 매 프레임
func update(st: Dictionary, dt: float) -> void:
	var on := is_map(st) and st.has("field")
	visible = on
	if not on:
		clear()
		return
	_build()
	var f: Dictionary = st.field
	var fs := Vector3i(int(f.w), int(f.d), int(f.get("h", C.GRID_H)))
	var site: Dictionary = st.site if st.get("site") is Dictionary else {}
	var roof: Dictionary = st.roof if st.get("roof") is Dictionary else {}
	var pr: Array = roof.get("props", []) if roof.get("props") is Array else []
	var fresh := not _on or fs != field
	_on = true
	field = fs
	_t += dt
	_sync_town()
	_sized(fs)
	_floor()
	_sky(is_visible_in_tree())
	if fresh:
		_men.clear()
		_stir = 0.0
		_pour = 0.0
	surf = float(site.get("z", -1.0))
	top = float(site.get("top", -1.0))
	var r := int(site.get("rim", 2))
	_grow = 1.0 if fresh or r < rim else (0.0 if r > rim else minf(1.0, _grow + dt * 1000.0 / float(SC.WALL.grow_ms)))
	var rim_new := fresh or r != rim
	rim = r
	var g: PackedByteArray = grid_fn.call() if grid_fn.is_valid() else PackedByteArray()
	if g.size() == fs.x * fs.y * fs.z and (fresh or rim_new or g != _grid or str(pr) != str(props)):
		_grid = g
		props = pr
		steps = step_heights(g, fs, pr)
		var key := "%s|%s|%s" % [fs, steps.hex_encode(), pr]
		if key != _steel_key:
			_steel_key = key
			steel.mesh = _one(steel_parts(steps, fs, pr), "solid")
		skip = cells_of(g, fs, rim, steps, pr)
		skip_ver += 1
		_band_key = ""
	_warn = warning(site)
	var rising := site.get("in", 0) == null
	_place_wall()
	_bands()
	_step_cement(st, rising, dt)


var _warn := false


# 판 크기가 바뀔 때만: 벽 한 층·안전망·시멘트 격자
func _sized(fs: Vector3i) -> void:
	var key := "%d %d %s" % [fs.x, fs.y, low]
	if key == _size_key:
		return
	_size_key = key
	wall.multimesh.mesh = _one(wall_parts(fs.x, fs.y), "solid")
	net.mesh = _net_mesh(fs.x, fs.y)
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, cement_base(fs.x, fs.y, int(SC.CEMENT.seg_low if low else SC.CEMENT.seg)))
	m.custom_aabb = AABB(Vector3(0, -1, -fs.y), Vector3(fs.x, C.GRID_H + 2.0, fs.y)) # 높이는 셰이더가 정함
	cement.mesh = m
	_band_key = ""
	var cm := cement.material_override as ShaderMaterial
	cm.set_shader_parameter("field", Vector2(fs.x, fs.y))
	cm.set_shader_parameter("detail", not low)
	var h := Town.hose_at(maxf(fs.x, fs.y) / 2.0)
	cm.set_shader_parameter("pour_at", Vector4(fs.x / 2.0 + h.x, fs.y / 2.0 + h.y, h.z, 0))


func _place_wall() -> void:
	var m := wall.multimesh
	var n := maxi(rim - 1, 0)
	if m.instance_count != n:
		m.instance_count = n
	var k := 1.0 - pow(1.0 - _grow, 3.0)
	for i in n:
		m.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(1, maxf(k, 0.02) if i == n - 1 else 1.0, 1)), Vector3(0, i, 0)))
	var shake := sin(_t * 41.0) * 0.018 if _warn else 0.0
	net.position = Vector3(shake, n - 1.0 + k, shake * 0.6)
	wall.visible = n > 0


# 표면 높이의 막힌 칸 그림과 점선·자국 띠: 층이 바뀌거나 격자가 바뀔 때만
func _bands() -> void:
	var a := floori(surf) if surf > 0.0 else 0
	var b := floori(top)
	var key := "%d %d %d" % [skip_ver, a, b]
	if key == _band_key or _grid.is_empty():
		return
	_band_key = key
	var m := cement.mesh as ArrayMesh
	if m.get_surface_count() > 1:
		m.surface_remove(1)
	var arr := band_arrays(faces_at(_grid, field, a), faces_at(_grid, field, b))
	if not arr.is_empty():
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var n := field.x * field.y
	var z := clampi(a, 0, field.z - 1)
	var img := Image.create_from_data(field.x, field.y, false, Image.FORMAT_R8, _grid.slice(z * n, (z + 1) * n))
	if _solid_tex == null or _solid_n != n:
		_solid_tex = ImageTexture.create_from_image(img)
		_solid_n = n
		(cement.material_override as ShaderMaterial).set_shader_parameter("solid_tex", _solid_tex)
	else:
		_solid_tex.update(img)


func _step_cement(st: Dictionary, rising: bool, dt: float) -> void:
	var K: Dictionary = SC.CEMENT
	var e := 1.0 - exp(-dt * float(K.ease))
	_stir = lerpf(_stir, 1.0 if rising else (0.35 if _warn else 0.0), e)
	_pour = lerpf(_pour, 1.0 if rising and surf < float(SC.POUR.z) - 0.5 else 0.0, e)
	_clock = fmod(_clock + dt * lerpf(K.drift[0], K.drift[1], _stir), 512.0)
	var men := []
	var seen := {}
	for p in st.get("players", []):
		if not p.get("alive", false) or p.get("master", false) or p.get("spectator", false):
			continue
		var sub := surf - float(p.z)
		if sub <= 0.0 and not _men.has(p.id):
			continue
		var at := Vector2(p.x, p.y)
		var o: Dictionary = _men.get_or_add(p.id, {"p": at, "dent": 0.0, "k": 0.0, "pulse": 0.0})
		seen[p.id] = true
		o.p = at if o.p.distance_to(at) > 2.0 else (o.p as Vector2).lerp(at, minf(1.0, dt * 14.0))
		o.dent = lerpf(o.dent, maxf(0.0, sub - float(K.body[3])) if sub > 0.0 else 0.0, e)
		o.k = lerpf(o.k, 1.0 if sub > 0.0 else 0.0, e)
	for id in _men.keys():
		var o: Dictionary = _men[id]
		o.pulse = maxf(0.0, o.pulse - dt * 2.0)
		if not seen.has(id): # 굳거나 나간 사람: 파인 자리가 메워짐
			o.dent = lerpf(o.dent, 0.0, e)
			o.k = lerpf(o.k, 0.0, e)
		if o.k < 0.01 and (not seen.has(id) or o.dent < 0.01):
			_men.erase(id)
			continue
		if men.size() < int(K.bodies):
			men.append(Vector4(o.p.x, o.p.y, o.dent, o.k * (1.0 + o.pulse)))
	while men.size() < int(K.bodies):
		men.append(Vector4.ZERO)
	var m := cement.material_override as ShaderMaterial
	m.set_shader_parameter("surf", surf if surf > float(K.hide) else -1.0)
	m.set_shader_parameter("next_z", top)
	m.set_shader_parameter("rod_h", maxf(0.0, rim - 2.0 + _grow))
	m.set_shader_parameter("amp", lerpf(K.amp[0], K.amp[1], _stir))
	m.set_shader_parameter("clock", _clock)
	m.set_shader_parameter("alarm", 1.0 if _warn else 0.0)
	m.set_shader_parameter("blink", 1.0 if fmod(_t * 1000.0, float(SC.MARK.blink_ms)) < float(SC.MARK.blink_ms) * 0.5 else 0.0)
	m.set_shader_parameter("pour", _pour)
	m.set_shader_parameter("men", men)


func clear() -> void:
	if not _on:
		return
	_on = false
	visible = false
	_sky(false)
	_men.clear()
	_grid = PackedByteArray()
	props = []
	rim = 0
	surf = -1.0
	_band_key = ""
	if not skip.is_empty():
		skip = {}
		skip_ver += 1
	if floor_mesh != null and not _own_floor and floor_mesh.material_override == _floor_mat:
		floor_mesh.material_override = _floor_was
	_floor_was = null


func on_event(e: Dictionary) -> void:
	if not _on:
		return
	match str(e.get("type", "")):
		"mudRise":
			_stir = 1.0
		"mudIn":
			if _men.has(e.get("who")):
				_men[e.who].pulse = 1.0


# 카메라가 가림으로 안 세는 칸: 벽 맨 윗칸 (안전망). 벽이 자랄 때만 다시 만듦
var _wires := {}
var _wires_key := ""


func wire_cells(st: Dictionary) -> Dictionary:
	var f: Dictionary = st.get("field", {})
	var w := int(f.get("w", 0))
	var d := int(f.get("d", 0))
	var r := int((st.site as Dictionary).get("rim", 0)) if st.get("site") is Dictionary else 0
	var key := "%d %d %d" % [w, d, r]
	if key != _wires_key:
		_wires_key = key
		_wires = {}
		if r > 0:
			for y in d:
				for x in w:
					if on_rim(x, y, w, d):
						_wires[Vector3i(x, y, r - 1)] = true
	return _wires


static func town_key(w: float, d: float, low_gfx: bool) -> String:
	return "%.1f %s" % [maxf(w, d) / 2.0, low_gfx]


# 배경을 새로 지어야 하나 (판 크기·화질이 바뀜 — world.gd 가 입장 쪼개기 한 칸으로 침)
func stale(st: Dictionary) -> bool:
	return is_map(st) and st.has("field") and town_key(st.field.w, st.field.d, low) != _town_key


func _sync_town() -> void:
	_build_town(field.x, field.y)
	town.position = Co.gxyz(field.x / 2.0, field.y / 2.0, 0)


# 동네는 프레임마다 BUILD_MS 만큼 나눠 지음 (한 번에 지으면 첫 프레임이 20ms 넘게 걸림)
var _town_steps := City.Steps.new()


func _build_town(w: float, d: float) -> void:
	var key := town_key(w, d, low)
	if key == _town_key:
		return
	if _town_steps.key != key:
		var p := City.Parts.new()
		var list: Array = Town.steps(p, maxf(w, d) / 2.0, low)
		list.append(func(): town.mesh = _one(p, "far"))
		_town_steps.start(key, list)
	if _town_steps.run(SC.BUILD_MS):
		_town_key = key


# 다음 판이 공사장이면 판 사이 (고르기·전환) 에 미리: 동네 → 벽·그물·시멘트
func _process(_dt: float) -> void:
	var store := City.auto("Store")
	var n := Vector2i.ZERO if _on or store == null else City.next_size(store.state, SC.MAP)
	if n.x <= 0:
		return
	low = City.low_now(low)
	if town_key(n.x, n.y, low) != _town_key:
		_build_town(n.x, n.y)
	else:
		_sized(Vector3i(n.x, n.y, int(store.state.field.get("h", C.GRID_H))))


func _floor() -> void:
	if floor_mesh == null:
		_own_floor = true
		floor_mesh = MeshInstance3D.new()
		floor_mesh.mesh = BoxMesh.new()
		add_child(floor_mesh)
	if floor_mesh.material_override != _floor_mat:
		_floor_was = floor_mesh.material_override
		floor_mesh.material_override = _floor_mat
	var t := float(WC.FLOOR_THICK)
	(floor_mesh.mesh as BoxMesh).size = Vector3(field.x, t, field.y)
	floor_mesh.position = Co.gxyz(field.x / 2.0, field.y / 2.0, -t / 2.0)


# 하늘색 바꾸기·되돌리기 (G3 하늘 구는 맵끼리 나눠 씀). 켜진 동안은 매번 봄 — 화질을 바꾸면 G3 가 하늘 값을 다시 넣음
func _sky(on: bool) -> void:
	if (not on and not _sky_set) or get_parent() == null:
		return
	var n := get_parent().get_node_or_null("G3Env/Sky") as MeshInstance3D
	if n == null:
		return
	_sky_set = on
	var m := n.material_override as ShaderMaterial
	var base: Color = Co.color(SC.SKY.base) if on else PR.SKY_LOOK.base
	if m.get_shader_parameter("base_col") != base:
		m.set_shader_parameter("base_col", base)
		m.set_shader_parameter("dot_col", Co.color(SC.SKY.dot) if on else PR.SKY_LOOK.dot)
