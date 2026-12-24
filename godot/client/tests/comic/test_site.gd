# W2 공사장 화면: 단·벽 높이 = 스냅샷 격자 (판 크기 일곱), 시멘트 표면 = site.z · 다음 높이 점선 = site.top (docs/remake/interfaces-2.md C), 맵 뷰 약속 (H). 사진은 tools/map_shot.gd -- --map site
extends RefCounted

const C := preload("res://core/config.gd")
const Cells := preload("res://world/cells.gd")
const SC := preload("res://world/site_config.gd")
const SV := preload("res://world/site_view.gd")
const Town := preload("res://world/site_city.gd")
const MapShot := preload("res://tools/map_shot.gd")
const World := preload("res://world/world.gd")
const PR := preload("res://core/print_config.gd")

const SIZES := [10, 12, 14, 16, 17, 18, 19, 20]

var errors: Array = []


func check(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


func _view():
	var v = SV.new()
	Engine.get_main_loop().root.add_child(v)
	v._build() # 러너는 첫 프레임 전이라 _ready 가 아직 안 불림
	return v


func _put(v, st: Dictionary, dt := 0.016) -> void:
	var g := PackedByteArray(st.grid)
	v.grid_fn = func(): return g
	v.update(st, dt)


# 그 칸 가운데를 덮는 윗면 가운데 가장 높은 것 (게임 좌표)
static func _top_over(pos: PackedVector3Array, idx: PackedInt32Array, x: float, y: float) -> float:
	var hi := 0.0
	var p := Vector2(x, y)
	for i in range(0, idx.size(), 3):
		var a := pos[idx[i]]
		var b := pos[idx[i + 1]]
		var c := pos[idx[i + 2]]
		if absf(a.z - b.z) < 0.001 and absf(a.z - c.z) < 0.001 and a.z > hi and Geometry2D.point_is_inside_triangle(p, Vector2(a.x, a.y), Vector2(b.x, b.y), Vector2(c.x, c.y)):
			hi = a.z
	return hi


# 단·벽·드럼통이 격자와 같은 높이, 지형 칸은 빠짐없이 여기서 그림 (skip)
func test_heights_match_grid() -> void:
	for n: int in SIZES:
		for at: String in MapShot.MOMENTS:
			var v = _view()
			var st := MapShot.snap("site", n, at)
			_put(v, st)
			var step := int(st.site.step)
			var g: PackedByteArray = v.grid_fn.call()
			var f := Vector3i(n, n, int(C.GRID_H))
			var parts = SV.steel_parts(v.steps, f, [])
			var bad := []
			for y in n:
				for x in n:
					var real := 0 # 격자에서 이어진 지형 높이
					while real < f.z and g[(real * n + y) * n + x] == Cells.TERRAIN:
						real += 1
					if SV.on_rim(x, y, n, n):
						if real != v.rim:
							bad.append("벽 (%d,%d) %d" % [x, y, real])
						continue
					for p in st.roof.props:
						if x == int(p.x) and y == int(p.y):
							real -= int(p.h)
					var shown := _top_over(parts.pos, parts.idx, x + 0.31, y + 0.27)
					if v.steps[y * n + x] != real or absf(shown - real) > 0.03:
						bad.append("단 (%d,%d) 격자 %d · 그림 %.2f" % [x, y, real, shown])
			check(bad.is_empty(), "%d칸 %s: %s" % [n, at, bad.slice(0, 4)])
			check(v.rim == MapShot.site_rim(step) and v.rim == int(st.site.rim), "%d칸 %s: 벽 %d" % [n, at, v.rim])
			check(v.wall.multimesh.instance_count == v.rim - 1 and is_equal_approx(v.net.position.y, v.rim - 1.0) or v._warn, "%d칸 %s: 단단한 층 %d + 안전망 한 칸" % [n, at, v.wall.multimesh.instance_count])
			var miss := 0
			for i in g.size():
				if (g[i] == Cells.TERRAIN) != v.skip.has(i):
					miss += 1
			check(miss == 0, "%d칸 %s: 지형 칸은 모두 여기서, 블록은 격자 그리기에서 (어긋난 칸 %d)" % [n, at, miss])
			v.free()


# 벽 한 층은 높이 1칸, 안쪽 면은 바깥 줄 칸 안에 있음 (밟거나 부딪히는 자리와 그림이 같게)
func test_wall_shape() -> void:
	for n: int in [10, 19, 20]:
		var p = SV.wall_parts(n, n)
		var hi := 0.0
		var lo := 1.0
		for q in p.pos:
			hi = maxf(hi, q.z)
			lo = minf(lo, q.z)
			check(minf(minf(q.x, q.y), minf(n - q.x, n - q.y)) < 1.001, "%d칸: 벽이 판 안쪽으로 안 나옴 %s" % [n, q])
		check(is_equal_approx(hi, 1.0) and is_equal_approx(lo, 0.0), "%d칸: 한 층 높이 %.2f~%.2f" % [n, lo, hi])


# 시멘트 표면 = site.z, 다음 높이 점선 = site.top. 점선은 그 높이의 벽 면마다, 자국은 지금 표면의 막힌 면마다
func test_cement_height() -> void:
	var v = _view()
	var cm: ShaderMaterial = v.cement.material_override
	for n: int in [14, 19, 20]:
		for at: String in MapShot.MOMENTS:
			var st := MapShot.snap("site", n, at)
			_put(v, st)
			check(is_equal_approx(cm.get_shader_parameter("surf"), st.site.z) and is_equal_approx(v.surf, st.site.z), "%d칸 %s: 표면 %s" % [n, at, cm.get_shader_parameter("surf")])
			check(is_equal_approx(cm.get_shader_parameter("next_z"), st.site.top), "%d칸 %s: 점선 %s" % [n, at, cm.get_shader_parameter("next_z")])
			check(cm.get_shader_parameter("rod_h") <= v.rim - 1.0, "눈금자는 단단한 벽까지")
			var arr: Array = v.cement.mesh.surface_get_arrays(1)
			var parts := {}
			for q in arr[Mesh.ARRAY_TEX_UV2]:
				parts[int(q.x)] = int(parts.get(int(q.x), 0)) + 1
			var hid := 2 if float(st.site.top) < 1.0 else 0 # 첫 높이에서는 드럼통 둘이 벽 한 칸씩 가림
			check(int(parts.get(1, 0)) == 4 * (4 * (n - 2) - hid), "%d칸 %s: 벽 점선이 네 변을 다 두름 %s" % [n, at, parts])
			check(int(parts.get(4, 0)) > 4 * 4 * (n - 2) - 60, "%d칸 %s: 벽·단에 들러붙은 자국 %s" % [n, at, parts])
	# 오르는 동안 스냅샷마다 그대로 따라감
	var st := MapShot.snap("site", 14, "run")
	for z: float in [0.6, 0.93, 1.27, 1.6]:
		st.site.z = z
		_put(v, st)
		check(is_equal_approx(cm.get_shader_parameter("surf"), z), "표면 %.2f" % z)
	st.site.z = -1.0
	_put(v, st)
	check(cm.get_shader_parameter("surf") == -1.0, "아직 없으면 안 그림")
	v.free()


# 예고: 오르기 2초 전부터, 오르는 중 (in = null) 에는 아님
func test_warning() -> void:
	check(not SV.warning({"in": 2100.0}) and SV.warning({"in": 2000.0}) and SV.warning({"in": 0.0}) and not SV.warning({"in": null}) and not SV.warning({}), "예고 때")
	var v = _view()
	for q in [["calm", 0.0], ["warn", 1.0], ["run", 0.0]]:
		_put(v, MapShot.snap("site", 14, q[0]))
		check(v.cement.material_override.get_shader_parameter("alarm") == q[1], "%s: 점선·눈금자 깜빡임 %s" % q)
	v.free()


# 벽이 자람: 새 층이 밀려 올라오고 안전망이 그 위에. 처음 봤을 때는 곧바로 제 높이
func test_wall_grows() -> void:
	var v = _view()
	_put(v, MapShot.snap("site", 14, "calm"))
	check(is_equal_approx(v.net.position.y, 1.0) and v._grow == 1.0, "처음부터 제 높이")
	_put(v, MapShot.snap("site", 14, "run"))
	check(v._grow == 0.0 and v.net.position.y < 3.0 - 0.5 and v.wall.multimesh.instance_count == 3, "막 자라는 중 %.2f" % v.net.position.y)
	for i in 40:
		_put(v, MapShot.snap("site", 14, "run"))
	check(v._grow == 1.0 and is_equal_approx(v.net.position.y, 3.0), "다 자람 %.2f" % v.net.position.y)
	v.free()


# 카메라가 비쳐 보는 칸 = 벽 맨 윗칸 한 바퀴, 같은 값이면 같은 사전
func test_wire_cells() -> void:
	var v = _view()
	var st := MapShot.snap("site", 14, "warn")
	var a: Dictionary = v.wire_cells(st)
	check(a.size() == 52 and a.has(Vector3i(0, 5, 2)) and a.has(Vector3i(13, 13, 2)) and not a.has(Vector3i(0, 5, 1)) and not a.has(Vector3i(5, 5, 2)), "안전망 칸 %d" % a.size())
	check(is_same(a, v.wire_cells(st)), "같은 벽이면 다시 안 만듦")
	check(v.wire_cells(MapShot.snap("site", 14, "run")).has(Vector3i(0, 5, 3)), "벽이 자라면 한 칸 위")
	check(v.wire_cells({"field": {"w": 14, "d": 14}}).is_empty(), "site 가 없으면 없음")
	v.free()


# 잠긴 사람 둘레만 표면이 파여 머리·어깨가 나옴. 단 위에 선 사람은 그대로, 굳거나 나가면 메워짐
func test_sunk_people() -> void:
	var v = _view()
	var st := MapShot.snap("site", 14, "run", 4)
	st.site.z = 1.6
	for i in 60:
		_put(v, st, 0.05)
	var men: Array = v.cement.material_override.get_shader_parameter("men")
	check(men.size() == int(SC.CEMENT.bodies), "셰이더 자리 수 그대로")
	var on := men.filter(func(m): return m.w > 0.5)
	var sunk: Array = st.players.filter(func(p): return float(p.z) < 1.6)
	check(on.size() == sunk.size() and on.size() == 2, "잠긴 사람 %d명 (사람 %d)" % [on.size(), sunk.size()])
	for m in on:
		check(1.6 - m.z <= float(C.PLAYER_HEIGHT) - 0.6, "둘레 표면이 발 위 %.2f → 머리가 나옴 (키 %.1f)" % [1.6 - m.z, C.PLAYER_HEIGHT])
	for p in st.players:
		p.alive = false
	for i in 80:
		_put(v, st, 0.05)
	check(v._men.is_empty(), "파인 자리가 메워짐")
	v.free()


# 메시 묶음 여섯 이하, 다른 맵으로 가면 바닥 재질·칸·하늘을 되돌림
func test_budget_and_clear() -> void:
	var v = _view()
	var fl := MeshInstance3D.new()
	fl.mesh = BoxMesh.new()
	var was := StandardMaterial3D.new()
	fl.material_override = was
	v.floor_mesh = fl
	var env := Node3D.new()
	env.name = "G3Env"
	var sky := MeshInstance3D.new()
	sky.name = "Sky"
	sky.material_override = ShaderMaterial.new()
	sky.material_override.shader = preload("res://shaders/sky.gdshader")
	sky.material_override.set_shader_parameter("base_col", PR.SKY_LOOK.base)
	env.add_child(sky)
	v.get_parent().add_child(env)
	_put(v, MapShot.snap("site", 14, "warn"))
	var n := 1 # 바닥판
	for c in v.get_children():
		n += 1 if c is GeometryInstance3D else 0
	check(n <= 6, "메시 묶음 %d" % n)
	check(fl.material_override != was and (fl.mesh as BoxMesh).size.x == 14, "철근 바닥")
	v._sky(true) # 러너에서는 아직 화면에 안 뜬 노드라 직접
	check(sky.material_override.get_shader_parameter("base_col") != PR.SKY_LOOK.base, "하늘색이 옥상과 다름")
	var ver: int = v.skip_ver
	v.clear()
	check(fl.material_override == was and v.skip.is_empty() and v.skip_ver == ver + 1 and not v.visible, "다른 맵으로: 바닥 재질·칸을 되돌림")
	check(sky.material_override.get_shader_parameter("base_col") == PR.SKY_LOOK.base and sky.material_override.get_shader_parameter("dot_col") == PR.SKY_LOOK.dot, "하늘색을 되돌림")
	env.free()
	v.free()
	fl.free()


# world.gd 가 찾는 이름 (interfaces-2.md H) 이 다 있고, 배경은 판 크기가 바뀔 때만 새로
func test_view_contract() -> void:
	var v = World.make_map_view("site")
	check(v != null, "world.gd 가 찾음")
	if v == null:
		return
	for k in ["floor_mesh", "grid_fn", "low", "skip", "skip_ver"]:
		check(k in v, "변수 %s" % k)
	for k in ["update", "on_event", "stale", "clear", "wire_cells", "is_map"]:
		check(v.has_method(k), "함수 %s" % k)
	Engine.get_main_loop().root.add_child(v)
	var st := MapShot.snap("site", 12, "calm")
	check(SV.is_map(st) and not SV.is_map(MapShot.snap("subway", 12, "calm")), "맵 고르기")
	check(v.stale(st), "처음엔 배경을 지어야 함")
	_put(v, st)
	for k in 60: # 동네는 여러 프레임에 나눠 지음
		_put(v, st)
	check(not v.stale(st), "지은 뒤엔 그대로")
	for e in [{"type": "mudWarn", "step": 1, "z": 0.6, "ms": 2000}, {"type": "mudRise", "step": 1, "z": 0.6, "ms": 1500}, {"type": "mudIn", "who": 1}, {"type": "mudOut", "who": 1}, {"type": "mudSave", "who": 1}]:
		v.on_event(e)
	for at in ["run", "calm"]: # 새 판이면 벽이 다시 낮아짐
		_put(v, MapShot.snap("site", 12, at))
	check(v.rim == 2 and v._grow == 1.0, "새 판")
	v.free()


# 재질 미리 그리기 (warm_comic) 목록에 공사장 재질이 다 들어감: 판을 만들 때 다 만들어 두므로 첫 공사장 판에서 셰이더를 새로 짓지 않음
func test_warm_list() -> void:
	var v = _view()
	var got: Array = load("res://world/warm_comic.gd").collect(v).map(func(e): return e.mat.shader if e.mat is ShaderMaterial else null)
	for k in v._mats:
		check(got.has(v._mats[k].shader), "목록에 없음: %s" % k)
	check(got.has(v.cement.material_override.shader), "목록에 없음: 시멘트")
	v.free()


# 배경: 삼각형 예산, 판 안쪽 하늘을 안 가림 (크레인 팔이 판 위로 안 지나감)
func test_town() -> void:
	for n: int in [10, 19, 20]:
		var h := n / 2.0
		var p = Town.build(h)
		check(p.tris() < 26000, "%d칸: 삼각형 %d" % [n, p.tris()])
		var over := 0
		for q in p.pos:
			if absf(q.x) < h - 2.0 and absf(q.y) < h - 2.0 and q.z > 0.0:
				over += 1
		check(over == 0, "%d칸: 판 위에 걸린 배경 점 %d" % [n, over])
	check(Town.build(7.0, true).tris() < Town.build(7.0).tris(), "그래픽 낮춤이면 가볍게")


# 이 스레드가 CPU 를 쓴 시간 (ms). 다른 일이 많은 기계에서 줄 서 있던 시간은 안 셈 (리눅스 schedstat, 없으면 벽시계)
static func _cpu_ms() -> float:
	var f := FileAccess.open("/proc/self/schedstat", FileAccess.READ)
	var v := f.get_line().get_slice(" ", 0).to_int() if f != null else 0
	return v / 1e6 if v > 0 else Time.get_ticks_usec() / 1000.0


# 처음 들어가는 프레임: 첫 update 가 25ms 아래 (동네를 한 번에 지으면 헤드리스에서 35~65ms). 바쁜 기계에서 안 흔들리게 CPU 시간으로, 여러 번 가운데 가장 빠른 값
func test_first_update_is_short() -> void:
	var best := INF
	for i in 5:
		var v = _view()
		var st := MapShot.snap("site", [14, 18][i % 2], "calm")
		var g := PackedByteArray(st.grid)
		v.grid_fn = func(): return g
		var t := _cpu_ms()
		v.update(st, 0.016)
		best = minf(best, _cpu_ms() - t)
		check(v.stale(st), "동네는 아직 짓는 중 (여러 프레임에)")
		for k in 60:
			v.update(st, 0.016)
		check(not v.stale(st) and v.town.mesh.surface_get_array_len(0) == Town.build(int(st.field.w) / 2.0).mesh().surface_get_array_len(0), "다 지으면 한 번에 지은 것과 같음")
		v.free()
	check(best < 25.0, "첫 update %.1fms" % best)
	print("    공사장 첫 update %.1fms" % best)


# 다음 판이 공사장이면 (match.next) 판 사이에 미리 지어 둠 → 들어갈 때는 지을 것이 없음
func test_built_between_rounds() -> void:
	var was: Dictionary = Store.state
	for map in ["site", "subway"]:
		var v = load("res://world/%s_view.gd" % map).new()
		Engine.get_main_loop().root.add_child(v)
		v._build()
		var st := MapShot.snap(map, 16, "calm")
		Store.state = {"match": {"next": "roof"}, "field": st.field}
		for k in 40:
			v._process(0.016)
		check(v.stale(st), "%s: 다음 판이 옥상이면 안 지음" % map)
		Store.state = {"match": {"next": map}, "field": st.field}
		for k in 60:
			v._process(0.016)
		check(not v.stale(st) if map == "site" else v._city_steps.jobs.is_empty() and v._city_steps.key == v.city_key(16, 16, v.low), "%s: 미리 다 지음" % map)
		v.free()
	Store.state = was


# 예고 (점선이 빨갛게 깜빡임) 가 서버가 mudWarn 을 내는 때와 같음 (godot/server ConfigMaps.cs)
func test_warn_time_matches_server() -> void:
	var cs := FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../server/src/Tetrafall.Core/ConfigMaps.cs"))
	if cs == "":
		return
	var m := RegEx.create_from_string("\\bSITE_WARN_MS = ([0-9.]+)").search(cs)
	check(m != null and is_equal_approx(float(m.get_string(1)), float(SC.MARK.warn_ms)), "서버 %s ≠ 화면 %s" % [m.get_string(1) if m != null else "없음", SC.MARK.warn_ms])
