# 판 쪽 연출 (render.js 의 renderer.* 중 판에 남는 것, main.js handleEvent 가 부르던 자리를 이벤트로 받음):
# 잔상 줄 trail · 위로 솟는 줄 streakUp · 예고 칸 markCells · 예고 원 markCircle (+ updateMarks 깜빡·사라짐)
# · 블록 출렁 blockPulse (+ blockNeighbors) · 탱크 R 솟는 땅 quakeRise·quakeFall·clearQuakes · 압사 납작 몸 crushFlat · 녹음 melt · 유령 투하 펑 ghostDropFx
# 줄·먼지는 fx/effects.gd 만화 그림 (World 가 넣어 줌, 없으면 안 냄), 예고 원·칸은 먹 테 + 망점 (F1). 몸 동작·흔들림·KO 는 다른 파일 몫
extends Node3D

const C := preload("res://core/config.gd")
const Stone := preload("res://world/chunk_tex.gd")
const Co := preload("res://core/coords.gd")
const WC := preload("res://world/world_config.gd")
const G3 := preload("res://shaders/g3.gd")
const PR := preload("res://core/print_config.gd")
const FXC := preload("res://fx/fx_config.gd")
const SC := preload("res://world/subway_config.gd")
const TC := preload("res://world/site_config.gd")
const City := preload("res://world/roof_city.gd")

const PR_INK := 0x0e0a1a
const DOTS := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
#include "res://shaders/print_dots.gdshaderinc"
uniform vec3 color : source_color;
uniform float cover = 0.35;
void fragment() {
	float rho = pr_screen_rho(FRAGCOORD.xy, pr_step(VIEWPORT_SIZE.y));
	ALBEDO = color;
	ALPHA = 1.0 - smoothstep(cover - 0.06, cover + 0.06, rho);
}
"""
static var _dot_shader: Shader = null
const TRAIL_W := 0.16 # 쐐기 줄 굵은 쪽 폭 (칸)

var effects = null # G5 fx/effects.gd (burst·ring), 없으면 null
var solid: Callable # World.solid_at (blockNeighbors)
var bodies = null # world/bodies.gd (crushFlat 이 몸을 복제)
var marks := [] # {node, until, ms, pulse, grow, mats}
var pulses := [] # {node (칸 여럿 = MultiMesh 하나), mat, t0, ms, jolt, at: 칸 가운데들, opacity}
var quakes := [] # {id, cells, t0, ms, sink_at, node}
var flats := [] # {node, t0}
var _pulse_mesh: BoxMesh
var _quake_mat: Material
var _chunks := {} # 만화 판: 맵 id → [바닥 덩이 메시, 재질]
var make_mat = null # Callable(Color) -> Material (G3 툰, 솟는 땅), 없으면 StandardMaterial3D


func _ready() -> void:
	_pulse_mesh = BoxMesh.new()
	_pulse_mesh.size = Vector3.ONE * 1.04
	Store.game_event.connect(on_event)


static func now_ms() -> float: # 재연·견본의 가상 시계도 따름
	return Net.now_ms()


static func flat_mat(color: int, opacity: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = false
	m.disable_fog = true
	m.albedo_color = Color(Co.color(color), opacity)
	m.render_priority = 8
	return m


func _p(id) -> Dictionary:
	return Store.player(id) if id != null else {}


# ---------- 이벤트 (main.js handleEvent 의 renderer.* 줄) ----------
func on_event(e: Dictionary) -> void:
	var t := str(e.get("type", ""))
	match t:
		"leapWarn": # 사냥꾼 추적 도약 예고: 덮칠 대상까지 바닥에 빨간 줄
			var a := _p(e.get("who"))
			var tg := _p(e.get("target"))
			if not a.is_empty() and not tg.is_empty():
				trail(Vector3(a.x, a.y, a.z + 0.08), Vector3(tg.x, tg.y, tg.z + 0.08), 0xff3020, float(e.get("ms", 0)) + C.HUNTER_LEAP_MS)
		"blink": # 닌자 순간 베기: 지나간 길에 쐐기 줄 하나 (잔상은 body_fx.gd)
			trail(Vector3(e.from.x, e.from.y, e.to.z + 0.9), Vector3(e.to.x, e.to.y, e.to.z + 0.9), 0xffffff, 220)
		"wallKick": # 닌자 벽 차기: 위로 솟는 줄
			streak_up(Vector3(e.x, e.y, e.z + 0.2), 2.4, 0xffffff, 300)
		"quakeRise":
			quake_rise(e.cells, float(e.get("ms", C.TANK_RING_MS)), e.get("id"))
		"quakeFall":
			var g = e.get("gone") if e.get("gone") != null else e.get("cells")
			quake_fall(g if g != null else [], e.get("id"))
		"mapChange":
			clear_quakes()
		"ninjaTouch": # 닌자가 밟은 떨어지는 블록이 번쩍하며 꾹 눌림
			for pc in Store.state.get("pieces", []):
				if pc.get("id") == e.get("piece"):
					block_pulse(pc.cells, 0xffffff, C.BLOCK_PULSE_MS * 0.8, -C.BLOCK_JOLT * 1.5, 0.6)
		"slamWarn": # 탱크 내려찍기: 떨어질 범위
			mark_circle(e.x, e.y, e.z, e.r, 0xff3020, float(e.ms) + C.WARN_TAIL_MS)
		"wallWarn": # 건축가 솟는 벽: 솟을 자리를 노랗게
			mark_cells(e.cells, 0xffd23a, float(e.ms))
		"hook": # 갈고리가 블록에 걸림: 블록이 들썩 + 끌려가는 길에 바람 줄
			if e.get("target") == null and e.get("block") != null:
				block_pulse([e.block], 0xffffff, C.BLOCK_PULSE_MS, 0.08, 0.75)
				var a := _p(e.get("who"))
				if not a.is_empty():
					var c := Vector3(e.block[0] + 0.5, e.block[1] + 0.5, e.block[2] + 0.5)
					trail(Vector3(a.x, a.y, a.z + 0.9), Vector3(c.x, c.y, a.z + 0.9), 0xffffff, 260)
		"ghostDrop": # 유령 블록 생김: 그 사람 색 연기 펑 + 하얀 고리
			if effects != null:
				var pos := Vector3(e.x + 0.5, e.y + 0.5, e.z + 0.5)
				var ci = e.get("color", e.get("slot", 0))
				var col := int(C.PLAYER_PALETTE[int(ci if ci != null else 0) % C.PLAYER_PALETTE.size()])
				effects.burst(pos, null, col, 14, 2.5, 0.14, 0.6)
				effects.burst(pos, null, 0xffffff, 10, 1.6, 0.1, 0.5)
				effects.ring(pos, 0xffffff, 1.4, 0.3, true)
		"melt": # 하늘 계단 블록이 용암에 녹음
			var cells := []
			for c in e.get("cells", []):
				cells.append(c)
			if not cells.is_empty():
				block_pulse(cells, 0xff7020, C.BLOCK_PULSE_MS * 1.6, 0.0, 0.8)
				if effects != null:
					for c in cells:
						var p := Vector3(c[0] + 0.5, c[1] + 0.5, c[2] + 0.3)
						effects.burst(p, null, 0xffa030, 6, 3, 0.08, 0.4)
						effects.burst(p + Vector3(0, 0, 0.4), {"x": 0, "y": 0}, 0x555555, 5, 1.2, 0.18, 1.1)
		"death":
			if str(e.get("cause", "")) == "crush":
				crush_flat(e.get("who"))


# 판 시작·끝 (서버가 솟은 땅을 이벤트 없이 버림): World 가 phase 가 바뀔 때 부름
func phase_changed() -> void:
	clear_quakes()


# ---------- 표시 (render.js addMark·trail·streakUp·markCells·markCircle·updateMarks) ----------
func add_mark(node: Node3D, ms: float, pulse := true, grow := 0.0) -> void:
	add_child(node)
	var mats := []
	for n in [node] + node.find_children("*", "MeshInstance3D", true, false):
		if n is MeshInstance3D and n.material_override is StandardMaterial3D:
			mats.append([n.material_override, n.material_override.albedo_color.a])
	marks.append({"node": node, "until": now_ms() + ms, "ms": ms, "pulse": pulse, "grow": grow, "mats": mats})


func _mi(mesh: Mesh, mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return m


# 두 점 사이 잔상 (베기·화살): 쐐기 그림 하나 (뾰족한 쪽이 a). 굵기는 WC 대신 여기 TRAIL_W 칸
func trail(a: Vector3, b: Vector3, _color: int, ms: float) -> void:
	var len := a.distance_to(b)
	if effects == null or not effects.has_method("stamp") or len < 0.05:
		return
	effects.stamp("wedge", (a + b) / 2.0, len, ms, 0xffffff, {"mode": effects.ALONG, "vel": (b - a) / len * 0.01, "wide": minf(0.25, TRAIL_W / len), "fade": 0.35})


# 위로 솟는 줄 (벽 차기)
func streak_up(a: Vector3, len: float, color: int, ms: float) -> void:
	trail(a, a + Vector3(0, 0, len), color, ms)


# 칸들 바닥 (기둥마다 맨 아래 높이) 에 망점 판
func mark_cells(cells: Array, color: int, ms: float) -> void:
	var low := {}
	for c in cells:
		var k := int(c[0]) * 100 + int(c[1])
		if not low.has(k) or c[2] < low[k][2]:
			low[k] = c
	var pm := PlaneMesh.new()
	pm.size = Vector2(WC.MARK_CELL, WC.MARK_CELL)
	for c in low.values():
		var m := _mi(pm, dot_mat(color, 0.6))
		m.position = Co.gxyz(c[0] + 0.5, c[1] + 0.5, c[2] + 0.05)
		add_mark(m, ms)


# 바닥에 둥근 범위 (먹 테 + 색 띠 + 망점 속)
func mark_circle(x: float, y: float, z: float, r: float, color: int, ms: float) -> void:
	var g := Node3D.new()
	g.position = Co.gxyz(x, y, z + 0.06)
	var ink := _mi(disc_mesh(r - 0.17, r + 0.05), flat_mat(PR_INK, 1.0))
	ink.material_override.render_priority = 7
	g.add_child(ink)
	g.add_child(_mi(disc_mesh(r - 0.12, r), flat_mat(color, 1.0)))
	g.add_child(_mi(disc_mesh(0.0, r - 0.17), dot_mat(color, 0.35)))
	add_mark(g, ms)


# 망점 속: cover 만큼 덮는 색 점 (반투명 대신)
static func dot_mat(color: int, cover: float) -> ShaderMaterial:
	if _dot_shader == null:
		_dot_shader = Shader.new()
		_dot_shader.code = DOTS
	var m := ShaderMaterial.new()
	m.shader = _dot_shader
	m.render_priority = 8
	m.set_shader_parameter("color", Co.color(color))
	m.set_shader_parameter("cover", cover)
	return m


# 바닥에 눕힌 고리 (inner 0 이면 원판), 고도 xz 평면
static func disc_mesh(inner: float, outer: float, seg := 40) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var o0 := Vector3(cos(a0) * outer, 0, sin(a0) * outer)
		var o1 := Vector3(cos(a1) * outer, 0, sin(a1) * outer)
		var i0 := Vector3(cos(a0) * inner, 0, sin(a0) * inner)
		var i1 := Vector3(cos(a1) * inner, 0, sin(a1) * inner)
		for v in [o0, i0, o1, o1, i0, i1]:
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
	return st.commit()


# ---------- 블록 출렁 (render.js blockPulse·blockNeighbors·updatePulses) ----------
func block_pulse(cells: Array, color := 0xffffff, ms: float = C.BLOCK_PULSE_MS, jolt := 0.0, opacity := 0.75) -> void:
	if cells.is_empty():
		return
	var mat := flat_mat(color, opacity)
	mat.render_priority = 5
	var at := PackedVector3Array()
	for c in cells:
		if c != null and c.size() >= 3:
			at.append(Vector3(c[0] + 0.5, c[1] + 0.5, c[2] + 0.5))
	if at.is_empty():
		return
	var node := MultiMeshInstance3D.new() # 칸 여럿 = 그리기 한 번 (칸마다 노드면 탱크 R 한 번에 그리기가 34번 늘었음)
	node.multimesh = MultiMesh.new()
	node.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	node.multimesh.mesh = _pulse_mesh
	node.multimesh.instance_count = at.size()
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	var p := {"node": node, "mat": mat, "t0": now_ms(), "ms": ms, "jolt": jolt, "at": at, "opacity": opacity}
	_pulse_pose(p, 0.0)
	pulses.append(p)


func _pulse_pose(p: Dictionary, u: float) -> void:
	var b := Basis.from_scale(Vector3.ONE * (1 + 0.25 * u))
	var up: float = p.jolt * sin(PI * minf(1.0, u * 2))
	for i in p.at.size():
		var c: Vector3 = p.at[i]
		p.node.multimesh.set_instance_transform(i, Transform3D(b, Co.gxyz(c.x, c.y, c.z + up)))


# cells 바로 옆 (6방향) 에 붙은 격자 블록
func neighbors(cells: Array) -> Array:
	var own := {}
	for c in cells:
		own[Vector3i(int(c[0]), int(c[1]), int(c[2]))] = true
	var out := {}
	for c in cells:
		for d in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
			var q: Vector3i = Vector3i(int(c[0]), int(c[1]), int(c[2])) + d
			if q.z >= 0 and not own.has(q) and solid.is_valid() and solid.call(q.x + 0.5, q.y + 0.5, q.z + 0.5):
				out[q] = [q.x, q.y, q.z]
	return out.values()


# ---------- 탱크 R 솟는 땅 (render.js quakeRise·quakeFall·clearQuakes·updateQuakes) ----------
func quake_rise(cells: Array, ms: float, id) -> void:
	var look := _chunk_look() if Store.state.get("comic", false) else _stone_look()
	var node := MultiMeshInstance3D.new() # 칸 여럿 = 그리기 한 벌 (칸마다 노드면 8명 판에서 탱크 둘이 R 을 쓸 때 100번 넘게 늘었음 — Z1)
	node.multimesh = MultiMesh.new()
	node.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	node.multimesh.use_colors = look.size() > 2
	node.multimesh.mesh = look[0]
	node.multimesh.instance_count = cells.size()
	node.material_override = look[1]
	var lean := []
	for j in cells.size():
		lean.append(chunk_basis(cells[j], look[3]) if look.size() > 2 else Basis())
		if look.size() > 2:
			node.multimesh.set_instance_color(j, look[2] if (int(cells[j][0]) + int(cells[j][1])) % 2 else Color.WHITE) # 바닥처럼 두 색이 번갈아
	add_child(node)
	quakes.append({"id": id, "cells": cells, "t0": now_ms(), "ms": ms, "sink_at": 0.0, "node": node, "lean": lean})
	block_pulse(cells, 0xffe8c0, C.QUAKE_RISE_MS + 120, 0.0, 0.5)


# 예전 판: 돌 그림 상자 [메시, 재질]
func _stone_look() -> Array:
	if _quake_mat == null:
		if make_mat != null:
			_quake_mat = make_mat.call(Co.color(C.QUAKE_COLOR))
			if _quake_mat is ShaderMaterial: # W35: JS toon({ color, map: tex.stone }) — 돌 그림 (예전엔 색만)
				_quake_mat.set_shader_parameter("albedo_tex", Stone.stone())
				_quake_mat.set_shader_parameter("use_tex", true)
		else:
			var sm := StandardMaterial3D.new()
			sm.albedo_color = Co.color(C.QUAKE_COLOR)
			_quake_mat = sm
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	return [bm, _quake_mat]


# 만화 판: 지금 맵의 바닥이 통째로 들려 올라온 덩이 [메시, 재질, 옆 칸 색 배율, 판자 결이 있나]. 색은 그 맵이 바닥에 쓰는 것 그대로
func _chunk_look() -> Array:
	var id := str(Store.state.map.get("id", "")) if Store.state.get("map") is Dictionary else ""
	if not _chunks.has(id):
		var L := floor_look(id)
		var ink: float = {SC.ID: SC.STAGE.ink_px}.get(id, WC.ROOF.ink_px)
		_chunks[id] = [chunk_mesh(L), G3.toon_material(Color.WHITE, {"vertex_color": true, "dot_world": true, "ink": ink})]
	var L := floor_look(id)
	var a := Co.color(L.a)
	var b := Co.color(L.b)
	return _chunks[id] + [Color(b.r / a.r, b.g / a.g, b.b / a.b), L.planks > 0]


# 맵 id → 바닥 색: a·b 번갈아 놓인 두 색 · line 칸 줄 · edge 깨진 단면의 바닥 두께 · side 그 밑 속 두 켜 [위, 아래] · planks 판자 수 (0 = 타일). 모르는 맵 (연습·튜토리얼 평지) 은 옥상 바닥
static func floor_look(id: String) -> Dictionary:
	match id:
		SC.ID:
			return {"a": SC.STAGE.a, "b": SC.STAGE.b, "line": SC.STAGE.line, "edge": SC.STAGE.lip, "side": [SC.STAGE.side, SC.STAGE.bed], "planks": 0}
		TC.MAP:
			return {"a": TC.STEEL.plank[0], "b": TC.STEEL.plank[1], "line": TC.STEEL.gap_col, "edge": TC.WALL.ply, "side": [TC.FLOOR.a, TC.FLOOR.rim], "planks": TC.STEEL.plank_n}
	return {"a": PR.FLOOR.a, "b": PR.FLOOR.b, "line": PR.FLOOR.line, "edge": WC.ROOF.cope, "side": [WC.ROOF.brick, WC.ROOF.brick_dark], "planks": 0}


# 바닥 덩이 한 칸 (가운데가 원점, 게임 좌표): 윗면은 바닥 그대로 판판하고, 옆은 바닥 두께가 들쭉날쭉 떨어져 나간 자리와 그 밑의 깨진 속
static func chunk_mesh(L: Dictionary) -> ArrayMesh:
	var K: Dictionary = FXC.CHUNK
	var p := City.Parts.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(K.seed)
	var top := Co.color(L.a)
	var line := Co.color(L.line)
	var per: int = K.side_n # 한 변을 몇 조각으로
	var rings := [[], [], [], []] # 윗면 · 바닥 두께 끝 · 속 가운데 · 밑
	var out := []
	for i in per * 4:
		var u := (float(i % per) / per - 0.5) * 2.0
		var side := i / per
		var corner := i % per == 0
		var at: Vector2 = [Vector2(u, -1), Vector2(1, u), Vector2(-u, 1), Vector2(-1, -u)][side] * 0.5
		out.append(Vector3(at.x, at.y, 0).normalized())
		var bite: float = 0.0 if corner else rng.randf_range(0.0, K.bite)
		rings[0].append(Vector3(at.x, at.y, 0) * (1.0 - bite) + Vector3(0, 0, 0.5))
		rings[1].append(Vector3(at.x, at.y, 0) * (1.0 - bite * 1.6) + Vector3(0, 0, 0.5 - float(K.cap) * rng.randf_range(0.6, 1.4)))
		rings[2].append(Vector3(at.x, at.y, 0) * (1.0 - rng.randf_range(K.cave[0], K.cave[1])) + Vector3(0, 0, rng.randf_range(-0.12, 0.12)))
		rings[3].append(Vector3(at.x, at.y, 0) * (1.0 - rng.randf_range(0.0, K.cave[1])) + Vector3(0, 0, -0.5))
	var n := out.size()
	var up := Vector3(0, 0, 1)
	for i in n:
		var j := (i + 1) % n
		p.face([Vector3(0, 0, 0.5), rings[0][i], rings[0][j]], up, top, [up, (out[i] + up).normalized(), (out[j] + up).normalized()])
		var mid: Vector3 = (out[i] + out[j]).normalized()
		p.face([rings[0][i], rings[0][j], rings[1][j], rings[1][i]], mid, Co.color(L.edge), [(out[i] + up).normalized(), (out[j] + up).normalized(), out[j], out[i]])
		for q in 2:
			var col := Co.color(L.side[q]) # 바닥 밑 속은 두 켜
			var a: Array = [rings[q + 1][i], rings[q + 1][j], rings[q + 2][j], rings[q + 2][i]]
			p.face([a[0], a[1], a[2]], mid, col, [out[i], out[j], out[j]]) # 어긋난 네모라 세모 둘로
			p.face([a[0], a[2], a[3]], mid, col, [out[i], out[j], out[i]])
	var w := float(K.line)
	var put := func(c: Vector2, hu: float, hv: float): p.plate(Vector3(c.x, c.y, 0.504), Vector3(hu, 0, 0), Vector3(0, hv, 0), up, line)
	if L.planks > 0: # 판자 틈 + 못
		for i in range(1, L.planks):
			put.call(Vector2(0, float(i) / L.planks - 0.5), 0.47, w)
		for i in L.planks:
			for s: float in [-1.0, 1.0]:
				put.call(Vector2(s * 0.4, (i + 0.5) / L.planks - 0.5), w, w)
	for c in K.cracks: # 들리면서 간 금: 가장자리에서 안으로 가늘어지는 쐐기 [시작, 꺾인 곳, 끝, 폭]
		for e in [[c[0], c[1], c[3], c[3] * 0.6], [c[1], c[2], c[3] * 0.6, 0.0]]:
			var d: Vector2 = (e[1] - e[0]).orthogonal().normalized()
			var pts := []
			for v in [e[0] + d * e[2], e[1] + d * e[3], e[1] - d * e[3], e[0] - d * e[2]]:
				pts.append(Vector3(v.x, v.y, 0.506))
			p.face(pts if e[3] > 0.0 else [pts[0], pts[1], pts[3]], up, Co.color(PR_INK))
	return p.mesh()


# 칸마다 다르게 돌리고 (판자는 결이 안 꺾이게 반 바퀴씩) 살짝 기울임. 자리로 정해져 녹화·재연에서도 같음
static func chunk_basis(c: Array, planks: bool) -> Basis:
	var h := absi(hash(Vector2i(int(c[0]), int(c[1]))))
	var tilt := float(FXC.CHUNK.tilt)
	return Basis(Vector3(1, 0, 0), ((h / 7) % 200 / 100.0 - 1.0) * tilt) * Basis(Vector3(0, 0, 1), ((h / 1409) % 200 / 100.0 - 1.0) * tilt) * Basis(Vector3.UP, PI * 0.5 * (h % 2 * 2 if planks else h % 4))


# id 로 맞춰 가라앉힘. id 가 없으면 칸으로, 못 맞추면 가장 먼저 솟은 것 (화면에만 남는 유령 블록이 안 되게)
func quake_fall(cells: Array, id) -> void:
	var now := now_ms()
	if id != null:
		for q in quakes:
			if q.id == id and q.sink_at == 0.0:
				q.sink_at = now
		return
	var gone := {}
	for c in cells:
		gone[str(c)] = true
	var any := false
	for q in quakes:
		if q.sink_at == 0.0:
			for c in q.cells:
				if gone.has(str(c)):
					q.sink_at = now
					any = true
					break
	if not any:
		for q in quakes:
			if q.sink_at == 0.0:
				q.sink_at = now
				break


func clear_quakes() -> void:
	for q in quakes:
		q.node.queue_free()
	quakes.clear()


# ---------- 압사 납작 몸 (render.js crushFlat·updateFlats) ----------
func crush_flat(who) -> void:
	if bodies == null or who == null or not bodies.nodes.has(int(who)):
		return
	var n: Dictionary = bodies.nodes[int(who)]
	var root: Node3D = n.root
	var flat: Node3D = root.duplicate(0) # 몸 노드 그대로 복제 (스크립트 없이 — 지금 자세로 굳음)
	for l in flat.find_children("*", "Label3D", true, false):
		l.queue_free()
	flat.visible = true
	flat.top_level = true
	add_child(flat)
	flat.global_transform = root.global_transform
	flat.position += Vector3(0, 0.02, 0)
	flat.set_meta("base", flat.basis)
	flats.append({"node": flat, "t0": now_ms()})
	_flat_scale(flat, 1.5, C.CRUSH_FLAT_Z)


func _flat_scale(f: Node3D, s: float, z: float) -> void:
	f.basis = (f.get_meta("base") as Basis).orthonormalized() * Basis().scaled(Vector3(s, z, s)) # 게임 z (위) = 고도 y


# ---------- 매 프레임 ----------
func step() -> void:
	var now := now_ms()
	for i in range(marks.size() - 1, -1, -1):
		var mk: Dictionary = marks[i]
		var left: float = mk.until - now
		if left <= 0:
			mk.node.queue_free()
			marks.remove_at(i)
			continue
		var k: float = 0.7 + 0.3 * sin(now / maxf(40.0, left / 6.0)) if mk.pulse else left / mk.ms
		if mk.grow > 0:
			var sc: float = 1 + mk.grow * (1 - left / mk.ms)
			mk.node.scale = Vector3(sc, mk.node.scale.y, sc)
		for pair in mk.mats:
			pair[0].albedo_color.a = pair[1] * k
	for i in range(pulses.size() - 1, -1, -1):
		var p: Dictionary = pulses[i]
		var u: float = (now - p.t0) / p.ms
		if u >= 1:
			p.node.queue_free()
			pulses.remove_at(i)
			continue
		_pulse_pose(p, u)
		p.mat.albedo_color.a = p.opacity * (1 - u) * (1 - u)
	for i in range(quakes.size() - 1, -1, -1):
		var q: Dictionary = quakes[i]
		if q.sink_at == 0.0 and q.id == null and now - q.t0 > q.ms + C.QUAKE_FALL_GRACE_MS:
			q.sink_at = now
		var h: float
		if q.sink_at > 0.0:
			var u: float = (now - q.sink_at) / C.QUAKE_SINK_MS
			if u >= 1:
				q.node.queue_free()
				quakes.remove_at(i)
				continue
			h = 1 - u * u
		else:
			var u := minf(1.0, (now - q.t0) / C.QUAKE_RISE_MS)
			h = 1 + 0.3 * sin(PI * u) - (1 - u) * (1 - u) if u < 1 else 1.0
		var shake: float = C.QUAKE_SINK_SHAKE if q.sink_at > 0.0 else 0.0
		for j in q.cells.size():
			var c: Array = q.cells[j]
			q.node.multimesh.set_instance_transform(j, Transform3D(q.lean[j], Co.gxyz(c[0] + 0.5 + (randf() - 0.5) * shake, c[1] + 0.5 + (randf() - 0.5) * shake, c[2] - 0.5 + h)))
	for i in range(flats.size() - 1, -1, -1):
		var f: Dictionary = flats[i]
		var age: float = now - f.t0
		if age > C.CRUSH_FLAT_MS:
			f.node.queue_free()
			flats.remove_at(i)
			continue
		# 처음엔 납작하게 퍼졌다가 (살짝 튐) 끝 0.3초에 종잇장처럼 얇아지며 사라짐
		var pop := 1 + 0.25 * sin(PI * age / 120.0) if age < 120 else 1.0
		var fade := maxf(0.0, (age - (C.CRUSH_FLAT_MS - 300)) / 300.0)
		_flat_scale(f.node, 1.5 * pop, C.CRUSH_FLAT_Z * (1 - fade * 0.9))
