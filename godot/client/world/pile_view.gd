# 곧 부서질 쌓인 블록 (넓은 판 Y3, docs/remake/interfaces-2.md 'H. 넓은 판'): pieceCrack 이면 그 조각 칸들에 먹 금이 번지고 색이 바래며 떨림, 끝에 두 번 번쩍 → pieceBreak 면 판자 조각.
# 떨어질 자리 그림자 (조각 색 점)·전철 화살 (빨강·흰 빗금) 과 안 헷갈리게 점·빗금·빨강은 안 씀.
# 칸은 grid_view 의 그 칸 자리를 그대로 흔들고 (새로 안 그림), 금만 MultiMesh 하나 = 그리기 1 (금이 있을 때만). 수치·금 모양 fx/fx_config.gd PILE, 소리 audio/audio.gd
extends Node3D

const City := preload("res://world/roof_city.gd")
const Co := preload("res://core/coords.gd")
const FXC := preload("res://fx/fx_config.gd")
const PR := preload("res://core/print_config.gd")
const G3 := preload("res://shaders/g3.gd")

const DIRS := [Vector3i(0, 0, 1), Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0)] # 밑면은 안 보임

var cells_view = null # grid_view.gd (칸 자리·색)
var bblocks = null # 판자 조각 (world/bblocks.gd)
var fx_node = null # fx.gd (없으면 "fx" 묶음에서 찾음)
var marks := MultiMeshInstance3D.new()
var list := {} # 조각 번호 → {cells: [Vector3i], cols: [Color], mid: Vector3, t0, ms, faces: [[몇째 칸, 방향, 돌림]], xf: 지금 칸 자리}
var clock := 0.0 # ms

var _grid := PackedByteArray()
var _dim := Vector3i.ZERO
var _next := 0.0
var _word_at := -INF
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 3
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = crack_mesh()
	marks.multimesh = mm
	marks.material_override = G3.toon_material(Color.WHITE, {"vertex_color": true, "dot_world": true, "ink": 0.0})
	marks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marks.visible = false
	add_child(marks)


# ---- 순수 계산 (테스트 tests/comic/test_pile.gd)
# 면 하나의 금 (칸 가운데 원점, 바깥 = +z): 네 줄기가 네 변 가운데까지 가서 이웃 면·이웃 칸의 금과 이어짐. 먹 줄 옆에 종이색 가는 줄 (파인 턱)
static func crack_mesh() -> ArrayMesh:
	var K: Dictionary = FXC.PILE
	var p := City.Parts.new()
	var ink := Co.color(FXC.COL.ink)
	for a in K.main:
		_ribbon(p, a, K.main_w, Vector2(K.edge[0], K.edge[1]), K.edge[2], 0.0, PR.PAPER)
	for a in K.main:
		_ribbon(p, a, K.main_w, Vector2.ZERO, 1.0, K.lift, ink)
	for a in K.twig:
		_ribbon(p, a, K.twig_w, Vector2.ZERO, 1.0, K.lift, ink)
	p.face(K.core.map(func(q): return Vector3(q.x, q.y, K.lift)), Vector3(0, 0, 1), ink)
	return p.mesh()


# 꺾인 줄을 한 띠로: 점마다 폭 (w × k)
static func _ribbon(p: City.Parts, pts: Array, w: Array, off: Vector2, k: float, z: float, col: Color) -> void:
	var l := []
	var r := []
	for i in pts.size():
		var a: Vector2 = pts[maxi(i - 1, 0)]
		var b: Vector2 = pts[mini(i + 1, pts.size() - 1)]
		var n := (b - a).normalized().orthogonal() * float(w[i]) * k * 0.5
		var c: Vector2 = pts[i] + off
		l.append(Vector3(c.x + n.x, c.y + n.y, z))
		r.append(Vector3(c.x - n.x, c.y - n.y, z))
	for i in pts.size() - 1:
		p.face([l[i], l[i + 1], r[i + 1], r[i]], Vector3(0, 0, 1), col)


# 금이 그려질 면: 이웃이 빈 칸인 쪽만 [몇째 칸, 방향, 돌림]. 이미 없는 칸은 뺌
static func faces_of(cells: Array, grid: PackedByteArray, dim: Vector3i) -> Array:
	var out := []
	for i in cells.size():
		var c: Vector3i = cells[i]
		if _at(c, grid, dim) == 0:
			continue
		for q in DIRS.size():
			if _at(c + DIRS[q], grid, dim) == 0:
				out.append([i, q, absi(c.x * 7 + c.y * 5 + c.z * 3 + q * 2) % 4])
	return out


static func _at(c: Vector3i, grid: PackedByteArray, dim: Vector3i) -> int:
	if c.x < 0 or c.y < 0 or c.z < 0 or c.x >= dim.x or c.y >= dim.y or c.z >= dim.z:
		return 0
	var i := (c.z * dim.y + c.y) * dim.x + c.x
	return grid[i] if i < grid.size() else 0


# 금이 얼마나 번졌나 (칸 크기 배): u = 금이 간 뒤 지난 몫 0~1. 손그림처럼 단계로
static func grow(u: float) -> float:
	var s := 0.0
	for q in FXC.PILE.stages:
		if u >= float(q[0]):
			s = float(q[1])
	return s


# 종이색으로 바래는 몫: 금이 가자마자 조금, 끝에 가까우면 번쩍
static func pale(u: float, ms: float) -> float:
	var B: Array = FXC.PILE.blink
	if u >= float(B[0]) and fmod((u - float(B[0])) * ms, float(B[1])) < float(B[1]) * 0.5:
		return float(B[2])
	return float(FXC.PILE.pale)


# 내가 그 조각 위에 서 있나
static func on_top(p: Dictionary, cells: Array) -> bool:
	if p.is_empty() or not p.get("alive", false):
		return false
	var r := 0.5 + float(FXC.PILE.foot)
	for c in cells:
		if absf(float(p.x) - c.x - 0.5) < r and absf(float(p.y) - c.y - 0.5) < r and absf(float(p.get("z", 0.0)) - c.z - 1.0) < float(FXC.PILE.foot):
			return true
	return false


# ---- 이벤트
func on_event(e: Dictionary) -> void:
	match str(e.get("type", "")):
		"pieceCrack":
			var cells := _cells(e)
			if not cells.is_empty():
				_restore(int(e.id))
				var o := {"cells": cells, "cols": [], "mid": Vector3.ZERO, "t0": clock, "ms": maxf(1.0, float(e.get("ms", 1200.0))), "faces": [], "xf": []}
				for c in cells:
					o.mid += (Vector3(c) + Vector3.ONE * 0.5) / cells.size()
					o.cols.append(_color(c))
				list[int(e.id)] = o
				o.faces = faces_of(cells, _grid, _dim)
				_next = 0.0
				var fx = _fx()
				if fx != null:
					fx.cards.piece_crack(o.cells, o.cols)
		"pieceBreak":
			var o: Dictionary = list.get(int(e.id), {})
			var cells := _cells(e)
			if cells.is_empty():
				_restore(int(e.id))
				return
			list.erase(int(e.id))
			_next = 0.0
			_broke(cells, cells.map(func(c): return o.cols[o.cells.find(c)] if not o.is_empty() and o.cells.has(c) else _color(c)))


static func _cells(e: Dictionary) -> Array:
	return (e.get("cells", []) as Array).map(func(c): return Vector3i(int(c[0]), int(c[1]), int(c[2])))


func _color(c: Vector3i) -> Color:
	var v := _at(c, _grid, _dim)
	return cells_view.shape_color(v, cells_view.piece_colors) if v != 0 and cells_view != null else Co.color(FXC.PLANK.wood[0])


# 부서짐: 칸마다 판자 조각 + 먼지. 글자는 내가 그 위에 있었거나, 가까운 데서 아주 드물게
func _broke(cells: Array, cols: Array) -> void:
	var K: Dictionary = FXC.PILE
	var fx = _fx()
	if bblocks != null:
		for i in cells.size():
			var k := _hex((cols[i] as Color).lightened(K.light)) # 판자 나뭇결이 곱해져 어두워지는 만큼 밝게
			bblocks.spawn_shards(Vector3(cells[i]) + Vector3.ONE * 0.5, null, maxi(1, FXC.count(K.shards, fx.effects.lv) if fx != null else int(K.shards)), [k, k, _hex(cols[i]), int(FXC.PLANK.wood[2])], K.speed)
	if fx == null:
		return
	var me := Store.me()
	var mine := on_top(me, cells)
	var say := mine
	if not mine and not me.is_empty() and clock - _word_at > float(K.word_gap):
		say = Vector3(cells[0]).distance_to(Vector3(me.x, me.y, me.get("z", 0.0))) < float(K.word_near)
	if say:
		_word_at = clock
	fx.cards.piece_break(cells, cols, say, mine)


static func _hex(c: Color) -> int:
	return c.to_html(false).hex_to_int()


func _fx():
	if fx_node != null:
		return fx_node
	return get_tree().get_first_node_in_group("fx") if is_inside_tree() else null


# ---- 매 프레임 (world.gd 가 격자를 깐 뒤)
# 격자를 다시 깔았음: 드러난 면이 바뀌었을 수 있음
func regrid(grid: PackedByteArray, dim: Vector3i) -> void:
	_grid = grid
	if dim != _dim:
		list.clear()
	_dim = dim
	for id in list:
		list[id].faces = faces_of(list[id].cells, grid, dim)
	_next = 0.0


func step(st: Dictionary, dt: float) -> void:
	clock += dt * 1000.0
	if list.is_empty():
		marks.visible = false
		return
	if str(st.get("phase", "")) != "playing": # 판이 끝나면 부서졌다는 말이 안 옴
		clear()
		return
	for id in list.keys():
		if clock - float(list[id].t0) > float(list[id].ms) + float(FXC.PILE.late):
			_restore(id)
	if clock >= _next:
		_next = clock + float(FXC.PILE.beat)
		_place()


func _place() -> void:
	var K: Dictionary = FXC.PILE
	var half := float(PR.BLOCK.size) / 2.0
	var out: Array[Transform3D] = []
	var slots := _slots()
	for id in list:
		var o: Dictionary = list[id]
		var u := clampf((clock - float(o.t0)) / float(o.ms), 0.0, 1.0)
		var amp := lerpf(K.shake[0], K.shake[1], u)
		var tilt := lerpf(K.tilt[0], K.tilt[1], u)
		var s := grow(u) * half * 2.0
		var white := pale(u, o.ms)
		var push := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(0, 1)) * amp # 조각 통째로 + 칸마다 조금씩
		var xfs := []
		for i in o.cells.size():
			var c := Vector3(o.cells[i]) + Vector3.ONE * 0.5
			var away: Vector3 = (c - o.mid) * float(K.loose) * u
			away.z = absf(away.z)
			var at := c + away + push + Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), 0) * amp * 0.5
			var xf := Transform3D(Basis.from_euler(Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * tilt), Co.gpos(at))
			xfs.append(xf)
			var q = slots.get(_index(o.cells[i]))
			if q != null:
				(q[0] as MultiMesh).set_instance_transform(q[1], xf)
				(q[0] as MultiMesh).set_instance_color(q[1], (o.cols[i] as Color).lerp(PR.PAPER, white))
		o.xf = xfs
		for f in o.faces:
			out.append(xfs[f[0]] * face_xf(f[1], f[2], s, half + float(K.off)))
	var mm := marks.multimesh
	if mm.instance_count != out.size():
		mm.instance_count = out.size()
	for i in out.size():
		mm.set_instance_transform(i, out[i])
	marks.visible = not out.is_empty()


# 칸 가운데에서 본 그 면의 금 자리: 금 그림의 +y (고도) 가 면 바깥
static func face_xf(dir: int, turn: int, s: float, at: float) -> Transform3D:
	var n := Co.gpos(Vector3(DIRS[dir]))
	var u := Vector3.RIGHT if absf(n.x) < 0.5 else Vector3.UP
	return Transform3D(Basis(u, n, u.cross(n)) * Basis(Vector3.UP, turn * PI / 2.0) * Basis.from_scale(Vector3(s, 1.0, s)), n * at)


func _index(c: Vector3i) -> int:
	return (c.z * _dim.y + c.y) * _dim.x + c.x


func _slots() -> Dictionary:
	if cells_view == null:
		return {}
	var want := {}
	for id in list:
		for c in list[id].cells:
			want[_index(c)] = true
	return cells_view.slots(want)


# 금만 지움: 남은 칸은 제자리·제 색으로
func _restore(id: int) -> void:
	if not list.has(id):
		return
	var o: Dictionary = list[id]
	var slots := _slots()
	for i in o.cells.size():
		var q = slots.get(_index(o.cells[i]))
		if q != null:
			(q[0] as MultiMesh).set_instance_transform(q[1], Transform3D(Basis(), Co.gpos(Vector3(o.cells[i]) + Vector3.ONE * 0.5)))
			(q[0] as MultiMesh).set_instance_color(q[1], q[2])
	list.erase(id)
	_next = 0.0


func clear() -> void:
	for id in list.keys():
		_restore(id)
	marks.visible = false
