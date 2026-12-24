# 날아가는 물건과 집 앞면 (둘째 조각 F1). 스냅샷 slabs·fac·players[].swing (docs/remake/interfaces-2.md C) 을 스냅샷 자리 + 지난 시간으로 그림.
# · 벽·기둥 (k wall): 건축가 판자 부품을 다시 씀 — bblocks.flying 에 칸을 넣으면 world/bblocks.gd 가 같은 MultiMesh 로 그림 (그리기 수 그대로)
# · 난간·소품·블록 (갈고리가 뽑은 것): 돌리는 동안과 날아가는 동안 같은 메시 하나
# · 집 앞면: 골판지 집 한 채 (메시 하나) + 쓰러질 자리의 먹점과 노란 창문 칸. 누운 뒤 잠깐 남았다 구겨짐
# 글자·먼지·조각은 fx/fx.gd (group fx) 의 그림을 부름. 소리는 audio/audio.gd. 수치 fx/fx_config.gd SLAB·HOUSE·PLANK
extends Node3D

const Co := preload("res://core/coords.gd")
const FXC := preload("res://fx/fx_config.gd")
const BL := preload("res://world/bblock_look.gd")
const City := preload("res://world/roof_city.gd")
const Marks := preload("res://world/marks.gd")
const PR := preload("res://core/print_config.gd")
const G3 := preload("res://shaders/g3.gd")
const RV := preload("res://world/roof_view.gd")
const PROP_VIEWS := {"subway": "res://world/subway_view.gd", "site": "res://world/site_view.gd"}
const PROP_ANY := {"roof": {"k": "ac", "w": 2, "d": 1, "h": 1}, "subway": {"k": "bench", "w": 2, "d": 1, "h": 1}, "site": {"k": "drum", "w": 1, "d": 1, "h": 1}} # 무엇을 뽑았는지 못 찾았을 때 (스냅샷을 건너뜀·중간에 들어옴) 그 맵에 있는 것
const GRAB_R := 4.0 # 뽑힌 블록 칸을 찾는 범위 (칸, 갈고리에서)

var bblocks = null # 건축가 블록 (world/bblocks.gd) — 벽은 그 판자 부품을 다시 씀. 없으면 null
var grid_fn := Callable() # () -> PackedByteArray 지금 격자
var low := false
var houses := {} # 집 번호 → {node, spot, key, t0, lean, left, of, xf, tilt, shake}
var fallen: Array = [] # 누운 집 {node, t0, xf}
var things := {} # 날아가는 물건 번호 → {node, last}
var held := {} # 갈고리 id → {node, k, w, h, cells} 돌려지는 물건
var fx_node = null # fx/fx.gd (비면 묶음 fx 에서 찾음 — 테스트가 직접 넣음)
var _mat: Material
var _spot_mat: Array = [] # 쓰러질 자리 재질 [먹점, 노란 칸]
var _house_mesh: ArrayMesh
var _late := 0.0 # 마지막 스냅샷 뒤 지난 ms
var _time = null
var _clock := 0.0
var _seen := {} # 날아가는 물건 번호 → {t0, line, dust, turn} (화면 쪽 시각)
var _grid := PackedByteArray()
var _dim := Vector3i.ZERO
var _props: Array = []
var _eye = null # 카메라 자리 (게임 좌표), 없으면 null
var _spare: Array = [] # 미리 지어 둔 숨은 노드 (재질 미리 그리기가 훑음)


func _ready() -> void:
	_mat = G3.toon_material(Color.WHITE, {"vertex_color": true, "ink": PR.INK_PX.stack})
	var flat := StandardMaterial3D.new() # 노란 창문 칸·화살표와 같은 모양의 납작한 색 (정점 색)
	flat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flat.vertex_color_use_as_albedo = true
	flat.cull_mode = BaseMaterial3D.CULL_DISABLED
	flat.disable_fog = true
	_spot_mat = [Marks.dot_mat(Marks.PR_INK, FXC.HOUSE.shade[0]), flat]
	_house_mesh = BL.house_parts().mesh()
	_house_mesh.surface_set_material(0, _mat)
	var h := _node(_house_mesh)
	h.visible = false
	var s := _node(_spot_mesh([[0, 0, 0.0, false], [1, 0, 0.0, true]]))
	s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	s.visible = false
	_spare = [h, s]


func _node(m: Mesh) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = m
	add_child(n)
	return n


# 게임 좌표 변환 → 고도 노드 변환 (메시는 이미 고도 축)
static func to_godot(m: Transform3D) -> Transform3D:
	var t := City.TO_GODOT
	return t * m * t.affine_inverse()


func _fx():
	if fx_node != null:
		return fx_node
	return get_tree().get_first_node_in_group("fx") if is_inside_tree() else null


# ---------- 매 프레임 ----------
func update(st: Dictionary, dt: float) -> void:
	_clock += dt * 1000.0
	var time = st.get("time")
	_late = 0.0 if time != _time else _late + dt * 1000.0
	_time = time
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	_eye = Co.game(cam.global_position) if cam != null else null
	var fly := []
	_slabs(st, fly)
	_swings(st, fly)
	_houses(st)
	if bblocks != null:
		bblocks.flying = fly
	var f: Dictionary = st.get("field", {}) # 다음에 뽑힐 것을 알아보려고 지난 격자·소품을 기억
	_dim = Vector3i(int(f.get("w", 0)), int(f.get("d", 0)), int(f.get("h", 0)))
	_grid = grid_fn.call() if grid_fn.is_valid() else PackedByteArray()
	var roof = st.get("roof")
	_props = roof.get("props", []) if roof is Dictionary else []


# 눈이 그 물건 속에 있나 (1인칭으로 벽에 치이거나 집에 깔리는 순간 — 안에서 보면 먹선 껍질이 화면을 새까맣게 덮어서 그동안 안 그림). lo~hi = 물건 상자
static func eye_in(eye, xf: Transform3D, lo: Vector3, hi: Vector3) -> bool:
	if eye == null or absf(xf.basis.determinant()) < 1e-4:
		return false
	var m := Vector3.ONE * float(FXC.SLAB.eye)
	return AABB(lo - m, hi - lo + m * 2.0).has_point(xf.affine_inverse() * (eye as Vector3))


func _in_thing(xf: Transform3D, w: float, h: float, t: float) -> bool:
	return eye_in(_eye, xf, Vector3(-w / 2.0, -t / 2.0, 0), Vector3(w / 2.0, t / 2.0, h))


# 물건의 지금 자리 (게임 좌표, 바닥 가운데): 스냅샷 자리에서 SLAB.speed 로 더 나아감
static func slab_at(s: Dictionary, late_ms: float) -> Vector3:
	var go: float = float(FXC.SLAB.speed) * minf(late_ms, FXC.SLAB.lead_ms) / 1000.0
	return Vector3(float(s.x) + float(s.dx) * go, float(s.y) + float(s.dy) * go, float(s.z))


# 물건을 놓는 변환: x = 뻗은 쪽 (나는 쪽과 직각), 앞으로 lean 만큼 누움
static func slab_xf(at: Vector3, dx: float, dy: float, lean: float, spin := 0.0) -> Transform3D:
	var a := atan2(dx, -dy) + spin # 로컬 -y 가 나는 쪽
	return Transform3D(Basis(Vector3(-dy, dx, 0), lean) * Basis(Vector3(0, 0, 1), a), at)


# 벽 칸들: w 칸 × h 칸 (맨 위는 격자, 한 칸짜리는 상자)
func _wall(fly: Array, xf: Transform3D, w: int, h: int, owner) -> void:
	if _in_thing(xf, w, h, FXC.PLANK.t):
		return
	for i in w:
		for z in h:
			var kind := "crate" if w == 1 else "lattice" if z == h - 1 and h > 1 else "plank"
			fly.append({"kind": kind, "xf": xf * Transform3D(Basis(), Vector3(i - (w - 1) / 2.0, 0, z)), "owner": owner})


func _slabs(st: Dictionary, fly: Array) -> void:
	var S: Dictionary = FXC.SLAB
	var live := {}
	for s in st.get("slabs", []):
		var id := int(s.id)
		live[id] = true
		if not _seen.has(id):
			_seen[id] = {"t0": _clock - float(s.get("age", 0)), "line": 0.0, "dust": 0.0}
		var q: Dictionary = _seen[id]
		var at := slab_at(s, _late)
		var u := clampf((_clock - float(q.t0)) / float(S.turn_ms), 0.0, 1.0)
		var xf := slab_xf(at, float(s.dx), float(s.dy), float(S.lean) * u * (1.0 + 0.25 * sin(_clock / 50.0)), (1.0 - u) * PI * 0.4)
		if str(s.k) == "wall":
			_wall(fly, xf, int(s.w), int(s.h), s.by)
		else:
			var n := _thing(id, s)
			n.transform = to_godot(xf)
			n.visible = not _in_thing(xf, int(s.w), int(s.h), 1.0)
		_trail(q, s, at)
	for id in things.keys():
		if not live.has(id):
			things[id].node.queue_free()
			things.erase(id)
	for id in _seen.keys():
		if not live.has(id) and _clock - float(_seen[id].t0) > 3000.0:
			_seen.erase(id)


# 뒤로 남는 쐐기 줄 + 바닥 먼지
func _trail(q: Dictionary, s: Dictionary, at: Vector3) -> void:
	var fx = _fx()
	if fx == null:
		return
	var S: Dictionary = FXC.SLAB
	var d := Vector3(float(s.dx), float(s.dy), 0)
	if _clock >= float(q.line):
		q.line = _clock + float(S.line[0])
		var side := Vector3(-d.y, d.x, 0) * randf_range(-0.5, 0.5) * float(s.w)
		var p := at + side + Vector3(0, 0, randf_range(0.2, float(s.h))) - d * (0.6 + float(S.line[1]) * 0.5)
		fx.effects.stamp("wedge", p, S.line[1], S.line[2], FXC.COL.paper, {"mode": fx.effects.ALONG, "vel": -d * 2.0, "wide": 0.2, "fade": 0.4})
	if _clock >= float(q.dust):
		q.dust = _clock + float(S.dust_ms)
		fx.effects.puffs(at - d * 0.4 + Vector3(0, 0, 0.1), 1, 0.5, 340.0, 0.8, 0.5)


# ---------- 뽑은 물건 (난간·소품·블록) ----------
func _thing(id: int, s: Dictionary) -> Node3D:
	if not things.has(id):
		var h = held.get(s.by)
		if h != null and str(h.k) == str(s.k): # 돌리던 것이 그대로 날아감
			held.erase(s.by)
			things[id] = h
		else:
			things[id] = {"k": s.k, "node": _make(str(s.k), {"w": int(s.w), "h": int(s.h), "map": _map_id()})}
	things[id].node.visible = true
	return things[id].node


static func _map_id() -> String:
	return str(Store.state.map.get("id", "roof")) if Store.state.get("map") is Dictionary else "roof"


func _make(k: String, o: Dictionary) -> MeshInstance3D:
	var m: ArrayMesh
	match k:
		"rail":
			m = BL.rail_parts(int(o.get("w", 1))).mesh()
		"prop":
			var map := str(o.get("map", "roof"))
			m = prop_mesh(o.get("prop", PROP_ANY.get(map, PROP_ANY.roof)), map)
		_:
			m = BL.block_parts(o.get("cells", [[0, 0, 0, FXC.COL.orange]])).mesh()
	m.surface_set_material(0, _mat)
	return _node(m)


# 소품 메시: 맵마다 있는 그 그림 그대로, 바닥 가운데가 원점이 되게 옮김
static func prop_mesh(q: Dictionary, map: String) -> ArrayMesh:
	var view = load(PROP_VIEWS[map]) if PROP_VIEWS.has(map) else RV
	var parts: City.Parts = view.drum_parts(q) if str(q.k) == "drum" else view.prop_parts(q)
	var p := City.Parts.new()
	p.add(parts, Transform3D(Basis(), Vector3(-float(q.w) / 2.0, -float(q.d) / 2.0, 0)))
	return p.mesh()


# 방금 사라진 소품 (지난 스냅샷에는 있고 지금은 없는 것 중 가장 가까운 것)
static func gone_prop(before: Array, now: Array, at: Vector2) -> Dictionary:
	var keep := {}
	for q in now:
		keep["%d,%d" % [q.x, q.y]] = true
	var best := {}
	for q in before:
		if not keep.has("%d,%d" % [q.x, q.y]) and (best.is_empty() or Vector2(q.x, q.y).distance_to(at) < Vector2(best.x, best.y).distance_to(at)):
			best = q
	return best


# 방금 비워진 블록 칸들 → [[x, y, z, 색]…] (가운데 아래 기준). 지형은 빼고
static func gone_cells(before: PackedByteArray, now: PackedByteArray, dim: Vector3i, at: Vector2) -> Array:
	var GV = load("res://world/grid_view.gd")
	var got := []
	if before.size() != now.size() or dim.x <= 0:
		return []
	for i in before.size():
		if before[i] <= 1 or now[i] != 0:
			continue
		var c := Vector3i(i % dim.x, i / dim.x % dim.y, i / (dim.x * dim.y))
		if Vector2(c.x + 0.5, c.y + 0.5).distance_to(at) <= GRAB_R:
			got.append([c, GV.shape_color(before[i], G3.PIECE_COLORS).to_rgba32() >> 8])
	if got.is_empty():
		return []
	var lo: Vector3i = got[0][0]
	var hi: Vector3i = got[0][0]
	for g in got:
		lo = lo.min(g[0])
		hi = hi.max(g[0])
	return got.map(func(g): return [g[0].x - (lo.x + hi.x) / 2.0, g[0].y - (lo.y + hi.y) / 2.0, g[0].z - lo.z, g[1]])


# 도는 물건·사람의 자리 (게임 좌표): 갈고리 둘레. a = 지난 스냅샷 각, late 뒤까지 이어 돎
static func swing_at(c: Vector3, a: float, late_ms: float) -> Vector3:
	var R: Dictionary = FXC.ROPE
	var b := a + minf(late_ms, FXC.SLAB.lead_ms) / float(R.swing_ms) * float(R.turns) * TAU
	return c + Vector3(cos(b) * float(R.radius), sin(b) * float(R.radius), float(R.lift))


func _swings(st: Dictionary, fly: Array) -> void:
	var live := {}
	for p in st.get("players", []):
		var s = p.get("swing")
		if not s is Dictionary or str(s.get("k", "")) == "":
			continue
		live[p.id] = true
		var c := Vector3(p.x, p.y, p.z)
		var at := swing_at(c, float(s.a), _late)
		var d := Vector2(at.x - c.x, at.y - c.y).normalized()
		var h: Dictionary = held.get(p.id, {})
		var xf := slab_xf(at, d.x, d.y, 0.35)
		if str(s.k) == "wall":
			_wall(fly, xf, int(h.get("w", 3)), int(h.get("h", 2)), p.id)
		elif h.get("node") != null:
			h.node.visible = not _in_thing(xf, int(h.get("w", 1)), int(h.get("h", 1)), 1.0)
			h.node.transform = to_godot(xf)
	for who in held.keys():
		if not live.has(who) and _clock - float(held[who].t0) > 200.0:
			if held[who].node != null:
				held[who].node.queue_free()
			held.erase(who)


# ---------- 집 앞면 ----------
func _column_top(x: int, y: int, from: int) -> float:
	if x < 0 or y < 0 or x >= _dim.x or y >= _dim.y or _grid.is_empty():
		return INF
	for z in range(mini(from, _dim.z - 1), -1, -1):
		if _grid[(z * _dim.y + y) * _dim.x + x] != 0:
			return z + 1.0
	return 0.0


# 쓰러질 자리 그림: cells = [[x, y, 윗면, 창문인가]…]. 겉 = 먹점, 창문 칸 = 노란 칸 + 먹 테
func _spot_mesh(cells: Array) -> ArrayMesh:
	var dots := City.Parts.new()
	var win := City.Parts.new()
	for c in cells:
		var at := Vector3(c[0] + 0.5, c[1] + 0.5, c[2])
		if c[3]:
			win.plate(at + Vector3(0, 0, 0.05), Vector3(0.5, 0, 0), Vector3(0, 0.5, 0), Vector3(0, 0, 1), Co.color(FXC.COL.ink))
			win.plate(at + Vector3(0, 0, 0.06), Vector3(0.41, 0, 0), Vector3(0, 0.41, 0), Vector3(0, 0, 1), Co.color(FXC.HOUSE.win_floor))
		else:
			dots.plate(at + Vector3(0, 0, 0.05), Vector3(0.5, 0, 0), Vector3(0, 0.5, 0), Vector3(0, 0, 1), Color.WHITE)
	var m := dots.mesh()
	var n := 0
	if not dots.pos.is_empty():
		m.surface_set_material(0, _spot_mat[0])
		n = 1
	if not win.pos.is_empty():
		win.mesh("", m)
		m.surface_set_material(n, _spot_mat[1])
	return m


# 집을 놓는 변환: 원점 = 가운데 줄 칸 바닥 가운데. tilt 만큼 (ax, ay) 쪽으로, 앞 모서리를 축으로 넘어감
static func house_xf(x: int, y: int, z: float, ax: int, ay: int, tilt: float, sz := 1.0) -> Transform3D:
	var pivot := Vector3(0, float(FXC.HOUSE.t) / 2.0, 0)
	var slide := Vector3(0, (0.5 - pivot.y) * sin(minf(tilt, PI / 2.0)), 0) # 넘어가며 앞으로 미끄러져 다음 칸부터 납작하게 덮음
	var turn := Basis(Vector3(0, 0, 1), atan2(-ax, ay)) # 로컬 y → (ax, ay)
	var drop := Transform3D(Basis(Vector3(1, 0, 0), -tilt), Vector3.ZERO)
	return Transform3D(turn, Vector3(x + 0.5, y + 0.5, z)) * Transform3D(Basis(), pivot + slide) * drop * Transform3D(Basis.from_scale(Vector3(1, 1, sz)), -pivot)


func _houses(st: Dictionary) -> void:
	var K: Dictionary = FXC.HOUSE
	var live := {}
	for f in st.get("fac", []):
		var id := int(f.id)
		live[id] = true
		if not houses.has(id):
			houses[id] = {"node": _node(_house_mesh), "spot": _node(null), "key": "", "t0": _clock, "lean": float(f.of) - float(f["in"]) > 400.0 and float(f.of) < 1500.0, "from": 0.0, "at": -1e9, "ax": int(f.ax), "ay": int(f.ay)}
			houses[id].spot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var h: Dictionary = houses[id]
		var left := float(f["in"]) - _late
		var tilt := BL.house_tilt(left, float(f.of), h.lean, _clock)
		if h.ax != int(f.ax) or h.ay != int(f.ay): # 되밀림: 반대로 기운 데서 이어서 넘어옴
			h.from = -float(h.tilt)
			h.at = _clock
			h.ax = int(f.ax)
			h.ay = int(f.ay)
		var back := clampf(1.0 - (_clock - float(h.at)) / 180.0, 0.0, 1.0)
		tilt = lerpf(tilt, h.from, back * back)
		h.tilt = tilt
		h.f = f
		var u: float = (_clock - float(h.t0)) / float(K.rise_ms)
		var xf := house_xf(int(f.x), int(f.y), float(f.z), h.ax, h.ay, tilt, BL.rise_scale(u) if u < 1.0 else 1.0)
		(h.node as Node3D).transform = to_godot(xf)
		h.node.visible = not _in_thing(xf, K.w, K.h, K.t)
		_spot(h, f, left)
	for id in houses.keys():
		if not live.has(id): # 쓰러짐은 facadeFall 이 이미 가져갔음. 여기는 줄이 무너지거나 판이 끝난 것
			_drop_house(id)
	for i in range(fallen.size() - 1, -1, -1):
		var q: Dictionary = fallen[i]
		var age: float = _clock - float(q.t0)
		if age >= float(K.lie_ms):
			q.node.queue_free()
			fallen.remove_at(i)
			continue
		var bounce := 0.05 * sin(minf(1.0, age / 160.0) * PI) # 콰당 하고 살짝 튐
		var gone := clampf((age - (float(K.lie_ms) - float(K.gone_ms))) / float(K.gone_ms), 0.0, 1.0)
		var xf := house_xf(int(q.f.x), int(q.f.y), float(q.f.z) + 0.02, int(q.f.ax), int(q.f.ay), PI / 2 - bounce + float(q.sag) * minf(1.0, age / float(K.sag_ms)))
		q.node.transform = to_godot(xf * Transform3D(Basis.from_scale(Vector3(1.0 - gone * 0.9, 1.0, 1.0 - gone * 0.9)), Vector3(0, 0, gone * 2.0)))
		q.node.visible = not _in_thing(xf, K.w, K.h, K.t)


func _spot(h: Dictionary, f: Dictionary, left: float) -> void:
	var cells := []
	var key := ""
	for c in BL.house_cells(int(f.x), int(f.y), int(f.ax), int(f.ay)):
		var top := _column_top(c[0], c[1], int(f.z) + 2)
		if top != INF:
			cells.append([c[0], c[1], top, c[2]])
			key += "%d,%d,%d;" % [c[0], c[1], int(top)]
	if key != h.key:
		h.key = key
		h.spot.mesh = _spot_mesh(cells) if not cells.is_empty() else null
	var K: Dictionary = FXC.HOUSE
	var u := clampf(1.0 - left / maxf(1.0, float(f.of)), 0.0, 1.0)
	(_spot_mat[0] as ShaderMaterial).set_shader_parameter("cover", lerpf(K.shade[0], K.shade[1], u)) # 재질 하나를 나눠 씀 — 두 채가 같이 서면 뒤 것 값


# 난간·소품·단 위에 세운 집이 낮은 바닥으로 쓰러지면 공중에 안 뜨게 더 기울여 끝을 바닥에 댐. drops = 앞으로 1칸, 2칸, … 자리에서 집 밑바닥 − 그 칸 윗면 (밖이면 null)
static func sag_of(drops: Array) -> float:
	var a := INF
	for i in drops.size():
		if drops[i] != null:
			a = minf(a, atan2(maxf(0.0, float(drops[i])), i + 1.0))
	return 0.0 if a == INF else a


func _drops(f: Dictionary) -> Array:
	var out := []
	for i in int(FXC.HOUSE.h):
		var top := -INF
		for k in [-1, 0, 1]:
			var c := _column_top(int(f.x) + int(f.ax) * (i + 1) - int(f.ay) * k, int(f.y) + int(f.ay) * (i + 1) + int(f.ax) * k, int(f.z) + 2)
			if c != INF:
				top = maxf(top, c)
		out.append(null if top == -INF else float(f.z) - top)
	return out


func _drop_house(id: int) -> void:
	var h: Dictionary = houses[id]
	h.node.queue_free()
	h.spot.queue_free()
	houses.erase(id)


# 판이 숨거나 방을 나감
func clear() -> void:
	for id in houses.keys():
		_drop_house(id)
	for q in fallen:
		q.node.queue_free()
	fallen.clear()
	for id in things:
		things[id].node.queue_free()
	things.clear()
	for who in held:
		if held[who].node != null:
			held[who].node.queue_free()
	held.clear()
	_seen.clear()
	if bblocks != null:
		bblocks.flying = []


# ---------- 이벤트 ----------
func on_event(e: Dictionary) -> void:
	match str(e.get("type", "")):
		"hookSwing": # 뽑힌 것이 무엇인지: 지난 격자·소품과 견줌 (사람이면 할 일 없음)
			_pull(e)
		"slab":
			_kicked(e)
		"slabCatch":
			var fx = _fx()
			var p := Store.player(e.get("who"))
			if fx != null and not p.is_empty():
				var at := Vector3(p.x, p.y, p.z + 1.0)
				fx.effects.star(at, 1.1, 140.0, FXC.COL.yellow)
				fx.effects.lines(at, Vector3.ZERO, FXC.count(6, fx.effects.lv), 0.6, 150.0, 1.0, 0.5)
				fx.word("slab_catch", at + Vector3(0, 0, 0.7), "big", fx._mine(e))
		"slabEnd":
			_broke(e)
		"facade":
			var fx = _fx()
			var p := Store.player(e.get("who"))
			if fx != null and not p.is_empty():
				fx.word("fac_up", Vector3(p.x, p.y, p.z + 2.6) + Vector3(cos(p.yaw), sin(p.yaw), 0), "big", fx._mine(e))
				fx.effects.puffs(Vector3(p.x, p.y, p.z + 0.1) + Vector3(cos(p.yaw), sin(p.yaw), 0), FXC.count(6, fx.effects.lv), 0.7, 440.0, 3.2, 0.5)
		"facadeTurn":
			_turned(e)
		"facadeFall":
			_fell(e)


func _pull(e: Dictionary) -> void:
	var k := str(e.get("k", ""))
	if k == "" or e.get("who") == null:
		return
	var p := Store.player(e.who)
	if p.is_empty():
		return
	var at := Vector2(p.x, p.y)
	var o := {"k": k, "node": null, "w": 1, "h": 1, "t0": _clock}
	var st: Dictionary = Store.state
	match k:
		"rail":
			o.w = 3
			o.node = _make(k, {"w": 3})
		"prop":
			var roof = st.get("roof")
			var q := gone_prop(_props, roof.get("props", []) if roof is Dictionary else [], at)
			o.node = _make(k, {"map": _map_id()}.merged({"prop": q} if not q.is_empty() else {}))
		"block":
			var cells := gone_cells(_grid, grid_fn.call() if grid_fn.is_valid() else PackedByteArray(), _dim, at)
			o.node = _make(k, {"cells": cells} if not cells.is_empty() else {})
		"wall":
			o.w = 3
			o.h = 2
	if held.has(e.who) and held[e.who].node != null:
		held[e.who].node.queue_free()
	held[e.who] = o
	var fx = _fx()
	if fx != null:
		fx.effects.chunks(Vector3(at.x, at.y, p.z + 0.3) + Vector3(cos(p.yaw), sin(p.yaw), 0), null, FXC.COL.dust, FXC.count(FXC.SLAB.chunk[0], fx.effects.lv), FXC.SLAB.chunk[1], FXC.SLAB.chunk[2])
		fx.effects.puffs(Vector3(at.x, at.y, p.z + 0.2) + Vector3(cos(p.yaw), sin(p.yaw), 0), 3, 0.6, 400.0)


# 벽이 차여 날아가기 시작 / 던져짐: 친 쪽에 별, 나는 쪽으로 줄, 따라가는 '부웅!'
func _kicked(e: Dictionary) -> void:
	var fx = _fx()
	if fx == null:
		return
	var S: Dictionary = FXC.SLAB
	var d := Vector3(float(e.dx), float(e.dy), 0)
	var mid := Vector3(float(e.x), float(e.y), float(e.z) + float(e.h) * 0.5)
	fx.effects.star(mid - d * 0.6, 1.3, 140.0)
	fx.effects.lines(mid - d * 0.5, d, FXC.count(8, fx.effects.lv), 1.1, 180.0, 0.5, 0.4)
	fx.effects.puffs(Vector3(mid.x, mid.y, float(e.z) + 0.1), FXC.count(4, fx.effects.lv), 0.6, 400.0, 2.6)
	fx.word("slab", mid + Vector3(0, 0, 0.9), "small", fx._mine(e, "by"), {"vel": d * float(S.speed) * float(S.word_v), "ms": 520.0})


# 부서짐: 판자는 나무 조각, 난간은 벽돌·철망, 나머지는 덩어리
func _broke(e: Dictionary) -> void:
	var id := int(e.id)
	var s := {}
	for q in Store.prev_state.get("slabs", []):
		if int(q.id) == id:
			s = q
	var k := str(s.get("k", "wall"))
	var d := {"x": float(s.get("dx", 0)), "y": float(s.get("dy", 0))}
	var w := int(s.get("w", 1))
	var h := int(s.get("h", 1))
	var at := Vector3(float(e.x), float(e.y), float(s.get("z", 0)))
	var fx = _fx()
	for i in w:
		var c := at + Vector3(-d.y, d.x, 0) * (i - (w - 1) / 2.0) + Vector3(0, 0, h * 0.5)
		if k == "wall" and bblocks != null:
			bblocks.break_wood(c, d, int(FXC.SLAB.shards) * h, 5.5)
		elif fx != null:
			var S: Array = FXC.SLAB.chunk
			fx.effects.chunks(c, d, FXC.COL.brick if k == "rail" else FXC.COL.dust, FXC.count(S[0], fx.effects.lv), S[1], S[2])
			if k == "rail":
				fx.effects.bits("wire", c + Vector3(0, 0, 0.5), d, FXC.count(3, fx.effects.lv), 5.0, 0.4, FXC.COL.green, 700.0)
	if fx == null:
		return
	fx.effects.puffs(at + Vector3(0, 0, 0.3), FXC.count(3 + w, fx.effects.lv), 0.8, 480.0, 2.8, 0.6)
	if str(e.get("why", "")) != "far": # 힘이 빠져 멈춘 것은 조용히 무너짐
		var mine: bool = fx._mine(s, "by")
		fx.effects.star(at + Vector3(0, 0, h * 0.5), 1.2, 140.0, FXC.COL.yellow)
		fx.word("slab_break", at + Vector3(0, 0, h + 0.4), "big", mine)


func _turned(e: Dictionary) -> void:
	var h = houses.get(int(e.id))
	if h != null:
		h.lean = true
	var fx = _fx()
	if fx == null or h == null or not h.has("f"):
		return
	var f: Dictionary = h.f
	var at := Vector3(f.x + 0.5, f.y + 0.5, float(f.z) + 1.2)
	var d := Vector3(float(e.ax), float(e.ay), 0)
	fx.effects.star(at - d * 0.4, 1.0, 130.0)
	fx.effects.lines(at, d, FXC.count(5, fx.effects.lv), 0.8, 170.0, 0.5, 0.4)
	fx.word("fac_turn", at + Vector3(0, 0, 3.0), "small", fx._mine(e, "by"), {"ms": 520.0, "vel": d * 1.5})


# 콰당!: 누운 집을 잠깐 남기고 둘레로 먼지·골판지 조각
func _fell(e: Dictionary) -> void:
	var id := int(e.id)
	var h = houses.get(id)
	if h == null or not h.has("f"):
		return
	var f: Dictionary = h.f.duplicate()
	f.ax = int(e.ax)
	f.ay = int(e.ay)
	h.spot.queue_free()
	houses.erase(id)
	fallen.append({"node": h.node, "t0": _clock, "f": f, "sag": sag_of(_drops(f))})
	var fx = _fx()
	if fx == null:
		return
	var K: Dictionary = FXC.HOUSE
	var d := Vector3(f.ax, f.ay, 0)
	var side := Vector3(-d.y, d.x, 0)
	var base := Vector3(f.x + 0.5, f.y + 0.5, float(f.z) + 0.1)
	var mid := base + d * (0.5 + float(K.h) / 2.0)
	var n := FXC.count(K.dust[0], fx.effects.lv)
	for i in n: # 가장자리를 따라 바깥으로
		var u := float(i) / n
		var sg := 1.0 if i % 2 else -1.0
		var p := base + d * (0.6 + u * float(K.h)) + side * sg * float(K.w) * 0.55
		fx.effects.stamp("puff_a" if i % 3 else "puff_b", p, float(K.dust[1]) * 0.6, 520.0, FXC.COL.shade, {"to": float(K.dust[1]) * randf_range(0.9, 1.3), "vel": side * sg * 2.8 + d * u * 1.5 + Vector3(0, 0, 0.7), "drag": 5.0, "order": 0, "fade": 0.5, "rot": randf_range(-0.4, 0.4)})
	fx.effects.chunks(mid + Vector3(0, 0, 0.3), null, K.card2, FXC.count(K.chunks[0], fx.effects.lv), K.chunks[1], K.chunks[2])
	fx.effects.lines(mid, Vector3(0, 0, 0.2), FXC.count(9, fx.effects.lv), 1.2, 200.0, 1.0, 1.6)
	var hit: Array = e.get("hit", [])
	var win: Array = e.get("window", [])
	var me = Store.my_id
	var mine: bool = fx._mine(e, "by") or (me != null and (hit.has(float(me)) or win.has(float(me)) or hit.has(me) or win.has(me)))
	fx.word("fac_fall", mid + Vector3(0, 0, 1.3), "ko", mine)
	if mine and not hit.is_empty():
		fx.text.focus_at(mid)
	if mine:
		fx.effects.shake(FXC.HIT.smash.shake[0], FXC.HIT.smash.shake_ms)
	for id2 in win: # 창문에 쏙
		var p := Store.player(id2)
		if not p.is_empty():
			fx._later(K.peek_ms, fx.word.bind("window", Vector3(p.x, p.y, p.z + 2.8), "small", fx._mine({"who": id2}), {"fill": FXC.COL.yellow, "ms": 700.0}))
