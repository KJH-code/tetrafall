# W1 지하철 화면: 선로·벽·섬 칸 = 스냅샷 격자, 전철 자리 = 약속 식 (docs/remake/interfaces-2.md C), 예고·무너짐·치우기. 화면 확인은 tools/map_shot.gd --map subway
extends RefCounted

const C := preload("res://core/config.gd")
const Co := preload("res://core/coords.gd")
const WC := preload("res://world/world_config.gd")
const Cells := preload("res://world/cells.gd")
const SC := preload("res://world/subway_config.gd")
const SV := preload("res://world/subway_view.gd")
const City := preload("res://world/subway_city.gd")
const Roof := preload("res://world/roof_city.gd")
const RV := preload("res://world/roof_view.gd")
const Train := preload("res://world/train.gd")
const MapShot := preload("res://tools/map_shot.gd")

const SIZES := [10, 12, 14, 16, 17, 18, 19, 20]

var errors: Array = []


func check(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


func _view():
	var v = SV.new()
	Engine.get_main_loop().root.add_child(v)
	v._ready() # 러너는 트리가 돌기 전에 테스트를 부름
	return v


func _snap(n: int, at := "calm", edge := 0, over := {}) -> Dictionary:
	var st := MapShot.snap("subway", n, at, 2, edge)
	st.sub.merge(over, true)
	return st


# 스냅샷 격자에서 맵이 놓은 칸 (값 1) 번호
static func _terrain(st: Dictionary) -> Dictionary:
	var out := {}
	for i in st.grid.size():
		if int(st.grid[i]) == Cells.TERRAIN:
			out[i] = true
	return out


static func _same(a: Dictionary, b: Dictionary) -> bool:
	return a.size() == b.size() and a.keys().all(func(k): return b.has(k))


# ---- 배치
func test_cells_match_grid() -> void:
	for n: int in SIZES:
		check(SV.lanes_of(n) == MapShot.lanes(n), "%d칸 선로 줄 %s" % [n, SV.lanes_of(n)])
		for e in 4:
			var st := _snap(n, "calm", e)
			var f := Vector3i(n, n, int(C.GRID_H))
			var mine := SV.cells_of(st.sub.lanes, f, e, st.roof.props)
			check(_same(mine, _terrain(st)), "%d칸 %d줄 무너짐: 그리는 칸 %d = 격자 칸 %d" % [n, e, mine.size(), _terrain(st).size()])
		var v = _view()
		var st := _snap(n, "run")
		v.update(st, 0.016)
		check(_same(v.skip, _terrain(st)) and v.skip_ver == 1, "%d칸: 화면이 건너뛰게 한 칸도 같음" % n)
		v.update(st, 0.016)
		check(v.skip_ver == 1, "%d칸: 그대로면 다시 안 깖" % n)
		v.free()
	var ls := SV.lanes_of(17)
	check(SV.height(ls, 17, 17, 0, 8, 5) == 1 and SV.height(ls, 17, 17, 0, 7, 5) == 0 and SV.height(ls, 17, 17, 0, 9, 5) == 0 and SV.height(ls, 17, 17, 0, 8, 0) == 3, "17칸: 가운데 한 줄은 승강장 섬, 양 끝은 벽")
	check(SV.height(ls, 17, 17, 1, 8, 0) == -1 and SV.height(ls, 17, 17, 0, -1, 5) == -1, "무너진 줄과 판 밖은 빈 곳")


# 스크린도어: 벽 칸마다 안쪽을 보는 면에만. 바깥 쪽 면은 없음 → 밖의 카메라에서 몸이 보임
func test_gates() -> void:
	for n: int in SIZES:
		var ls := SV.lanes_of(n)
		var seen := {}
		for g in SV.gates_of(ls, n, n):
			var c: Vector2i = g[0]
			seen[c] = true
			check(SV.height(ls, n, n, 0, c.x, c.y) == 3, "%d칸: 문은 벽 칸에만 %s" % [n, c])
			var o: Vector2i = c + g[1]
			check(o.x >= 0 and o.y >= 0 and o.x < n and o.y < n, "%d칸: 문은 안쪽을 봄 %s" % [n, g])
			var x: Transform3D = SV.gate_xf(g)
			var face := x.basis * Vector3(0, 0, 1) # 문 메시의 앞 (게임 −y = 고도 +z)
			check(face.is_equal_approx(Vector3(g[1].x, 0, -g[1].y)) and is_equal_approx(x.origin.y, 1.0), "%d칸: 문이 보는 쪽·높이 %s" % [n, g])
		check(seen.size() == 4 * (n - 1) - 4 * ls.size(), "%d칸: 벽 칸마다 문 (%d)" % [n, seen.size()])
	check(SV.gates_of(SV.lanes_of(14), 14, 14, 1).is_empty(), "바깥 줄이 무너지면 문도 없음")
	# 바깥에서 본 문: 문틀 말고는 막는 면이 없음 (아래 타일은 안쪽에서만 보임)
	var m := SV.gate_mesh()
	var out := 0.0
	var inn := 0.0
	for s in 2:
		var arr := m.surface_get_arrays(s)
		var p: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		for i in range(0, ix.size(), 3):
			var k := (p[ix[i + 1]] - p[ix[i]]).cross(p[ix[i + 2]] - p[ix[i]]) / 2.0 # 고도 앞면은 시계 방향 → −k 가 바깥
			out += maxf(k.z, 0.0)
			inn += maxf(-k.z, 0.0)
	check(out < 0.65 and inn > 1.3, "바깥쪽을 막는 넓이 %.2f칸 (문 한 칸 = 2), 안쪽 %.2f칸" % [out, inn])


func test_wire_cells() -> void:
	var v = _view()
	var st := _snap(14)
	var w: Dictionary = v.wire_cells(st)
	check(w.size() == 4 * 13 - 8 and w.keys().all(func(c): return c.z == 2 and int(st.grid[(c.z * 14 + c.y) * 14 + c.x]) == Cells.TERRAIN and int(st.grid[(3 * 14 + c.y) * 14 + c.x]) == 0), "벽의 맨 윗칸 %d개" % w.size())
	check(is_same(w, v.wire_cells(_snap(14, "run"))), "같은 판이면 같은 사전")
	check(v.wire_cells(_snap(14, "calm", 1)).is_empty() and v.wire_cells({}).is_empty(), "무너지면 없음")
	v.free()


# ---- 전철
func test_train_front_formula() -> void:
	for on in [0.0, 100.0, 650.0]:
		check(is_equal_approx(Train.front_y(1, on, 14, 22), -1.0 + on / 1000.0 * 22.0) and is_equal_approx(Train.front_y(-1, on, 14, 22), 15.0 - on / 1000.0 * 22.0), "앞머리 식 %d ms" % on)
	for n: int in SIZES:
		var v = _view()
		v.update(_snap(n, "run", 0, {"on": 300.0}), 0.016)
		var ls := SV.lanes_of(n)
		check(v.train.visible and v.train.multimesh.instance_count == ls.size(), "%d칸: 선로마다 하나" % n)
		for i in ls.size():
			var a: Vector3 = v.train_front(i)
			var want := -1.0 + 6.6 if i == 0 else n + 1.0 - 6.6
			check(is_equal_approx(a.y, want) and is_equal_approx(a.x, ls[i][0] + 1.0), "%d칸 %d번: 앞머리 %s" % [n, i, a])
			var x: Transform3D = Train.place(ls[i], [1, -1][i], 300.0, n, 22.0, 12.0)
			check(x.origin.is_equal_approx(Co.gpos(a)) and (x.basis * Vector3(0, 0, -1)).is_equal_approx(Vector3(0, 0, -1 if i == 0 else 1)), "%d칸 %d번: 메시 자리·방향" % [n, i])
		check(v.train_front(5) == null, "없는 선로")
		v.free()
	# 메시: 앞머리가 원점, 길이 = len, 두 칸 선로 안
	var box: AABB = Train.parts(12.0).mesh().get_aabb()
	check(absf(box.position.z) < 0.08 and absf(box.end.z - 12.0) < 0.03 and box.size.x < 2.0 and box.size.y > 2.2 and box.position.y >= 0.0, "전철 크기 %s" % box)


# 예고 → 지나감 → 굴로 사라짐. 스냅샷이 안 와도 멀리 앞지르지 않음
func test_train_clock() -> void:
	var v = _view()
	var n := 14
	var t := [0.0]
	var go := func(over: Dictionary) -> void:
		t[0] += 33.0
		var st := _snap(n, "run", 0, over)
		st.time = t[0]
		v.update(st, 0.033)
	go.call({"in": 5000.0, "on": null})
	check(v.alarm == 0.0 and not v.train.visible and v.train_front(0) == null, "평소")
	go.call({"in": 2000.0, "on": null})
	var a: float = v.alarm
	check(a > 0.1 and a < 0.4 and v.train.visible and v.train_front(0) == null, "종이 울리면 굴 끝에 작은 불빛 %.2f" % a)
	var far: float = v.train.multimesh.instance_count
	go.call({"in": 500.0, "on": null})
	check(v.alarm > a and far == 2 and v.train_front(0) != null and v.train_front(0).y < -1.0, "굴 안에서 달려옴 (%s)" % [v.train_front(0)])
	var was := -99.0
	for i in 40: # 스냅샷이 30Hz 로 옴 (조금 들쭉날쭉)
		go.call({"in": null, "on": i * 33.0 + (6.0 if i % 2 else 0.0)})
		var y: float = v.train_front(0).y
		check(y > was and (was < -50.0 or absf(y - was - 0.726) < 0.2), "고르게 나아감 (%d: %.2f → %.2f)" % [i, was, y])
		check(absf(y - Train.front_y(1, i * 33.0, n, 22.0)) < 0.35 and v.alarm == 1.0, "식에서 안 벗어남 (%d)" % i)
		was = y
	var end: float = v.clock
	go.call({"in": 9000.0, "on": null})
	check(v.clock > end and v.train.visible, "판정이 끝나도 꼬리는 굴까지")
	for i in 60:
		go.call({"in": 9000.0 - i * 33.0, "on": null})
	check(not v.train.visible and v.alarm == 0.0 and v.clock < -5000.0, "사라지고 다음 전철을 기다림")
	go.call({"in": null, "on": 300.0})
	var st: Dictionary = _snap(n, "run", 0, {"in": null, "on": 300.0})
	st.time = t[0]
	for i in 60:
		v.update(st, 0.033)
	check(v.clock < 300.0 + SV.LEAD_MS + 34.0, "스냅샷이 끊기면 %d ms 까지만 앞지름 (%.0f)" % [SV.LEAD_MS, v.clock])
	v.free()


# 카메라가 전철 속이면 안 그림
func test_train_inside() -> void:
	var x: Transform3D = Train.place([5, 6], 1, 500.0, 14, 22.0, 12.0) # 앞머리 y 10
	check(Train.inside(x, Co.gxyz(6.0, 5.0, 1.5), 12.0) and not Train.inside(x, Co.gxyz(6.0, 10.5, 1.5), 12.0) and not Train.inside(x, Co.gxyz(6.0, 5.0, 3.6), 12.0) and not Train.inside(x, Co.gxyz(4.4, 5.0, 1.5), 12.0), "속·앞·위·옆")
	var y: Transform3D = Train.place([7, 8], -1, 500.0, 14, 22.0, 12.0) # 앞머리 y 4, 꼬리 16
	check(Train.inside(y, Co.gxyz(8.0, 9.0, 1.5), 12.0) and not Train.inside(y, Co.gxyz(8.0, 3.0, 1.5), 12.0), "반대로 가는 전철")


# 예고 빗금: 흑백으로 바꿔도 승강장·평소 선로와 갈라짐
func test_hatch_reads_in_gray() -> void:
	var lum := func(k: int) -> float:
		var c := Co.color(k)
		return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
	var a: float = lum.call(SC.HATCH.a)
	var b: float = lum.call(SC.HATCH.b)
	check(b - a > 0.5, "빗금 두 색의 밝기 차 %.2f" % (b - a))
	check(lum.call(SC.STAGE.b) - lum.call(SC.STAGE.bed) > 0.4, "평소 선로는 승강장보다 훨씬 어두움")
	var v = _view()
	v.update(_snap(14, "calm"), 0.016)
	check(v._mats.bed.get_shader_parameter("hatch").x == 0.0, "평소엔 빗금 없음")
	var st := _snap(14, "warn", 0, {"in": 2400.0})
	st.time += 33.0
	v.update(st, 0.016)
	var h: Vector3 = v._mats.bed.get_shader_parameter("hatch")
	check(h.x > 0.0 and h.x < 14.0, "오는 쪽부터 덮임 %.1f칸" % h.x)
	v.free()


# ---- 무너짐·치우기
func test_crumble() -> void:
	var v = _view()
	var n := 14
	var f := MeshInstance3D.new()
	f.mesh = BoxMesh.new()
	v.floor_mesh = f
	var g := PackedByteArray()
	g.resize(n * n * int(C.GRID_H))
	g[(3 * n + 0) * n + 3] = Cells.SHAPE_BASE # 벽 위에 얹힌 블록
	v.grid_fn = func(): return g
	v.update(_snap(n), 0.016)
	check(not f.visible and v.gates.multimesh.instance_count == SV.gates_of(SV.lanes_of(n), n, n).size() and not v.ring.visible, "멀쩡")
	var box: AABB = v.stage.mesh.get_aabb()
	var st := _snap(n)
	st.roof.warn = 2000.0
	v.update(st, 0.016)
	check(v.ring.visible and v.ring.multimesh.instance_count == 4 * (n - 1) and v.stage.mesh.get_aabb().size.x == box.size.x - 2.0, "곧 무너질 줄은 떨리는 타일")
	v.update(_snap(n, "calm", 1), 0.016)
	check(v._falls.size() == 4 * (n - 1) + v.gates.multimesh.instance_count + 1 and v.fall_box.multimesh.instance_count == 1 and v.gates.visible, "타일·문·얹힌 블록이 같이 떨어짐 %d" % v._falls.size())
	for i in 100:
		v.update(_snap(n, "calm", 1), 0.03)
	check(v._falls.is_empty() and not v.ring.visible and not v.gates.visible and not v.fall_box.visible, "다 떨어지면 치움")
	v.update(_snap(n, "calm", 2), 0.016)
	check(v._falls.any(func(o): return o.has("node")), "사라진 소품도 떨어짐")
	v.update(_snap(n), 0.016)
	check(v.gates.visible and v._falls.is_empty(), "새 판이면 다시 멀쩡")
	v.clear()
	check(f.visible and (f.mesh as BoxMesh).size.x == n and v.skip.is_empty() and not v.visible, "나가면 바닥판을 돌려놓음")
	v.free()
	f.free()
	var w = _view()
	w.update(_snap(n, "calm", 3), 0.016)
	check(not w.gates.visible and not w.ring.visible and w._falls.is_empty() and w.skip.size() == _terrain(_snap(n, "calm", 3)).size(), "늦게 들어와도 지금 모습")
	w.free()


# 묶음 여섯, 삼각형 상한, 재질은 _ready 에서 다 만들어짐, 역은 판 크기가 바뀔 때만 다시 지음
func test_budget() -> void:
	var v = _view()
	var nodes: Array = v.get_children().filter(func(c): return c is GeometryInstance3D)
	check(nodes.size() == 6, "메시 묶음 %d" % nodes.size())
	for c in nodes:
		var m: Mesh = c.multimesh.mesh if c is MultiMeshInstance3D else c.mesh
		check(c.material_override != null or (m.get_surface_count() > 0 and range(m.get_surface_count()).all(func(i): return m.surface_get_material(i) != null)), "%s 재질" % c)
	check(v.stale(_snap(20)), "처음엔 지어야 함")
	v.update(_snap(20, "run"), 0.016)
	check(not v.stale(_snap(20, "warn")) and v.stale(_snap(18)), "판 크기가 바뀔 때만")
	v.low = true
	check(v.stale(_snap(20)), "화질이 바뀌면")
	var tri := func(m: Mesh) -> int:
		var k := 0
		for i in m.get_surface_count():
			k += m.surface_get_array_index_len(i) / 3
		return k
	var c: int = tri.call(v.city.mesh)
	var s: int = tri.call(v.stage.mesh)
	var g: int = tri.call(v.gates.multimesh.mesh) * v.gates.multimesh.instance_count
	var t: int = tri.call(v.train.multimesh.mesh)
	print("   [지하철] 20칸 삼각형: 역 %d · 판 %d · 스크린도어 %d · 전철 %d ×2" % [c, s, g, t])
	check(c < 9000 and s < 6000 and g < 12000 and t < 2500, "삼각형")
	check(City.build(20, 20, SV.lanes_of(20), true).tris() < c, "그래픽 낮춤이면 역이 가벼움")
	v.free()


# 바닥에 쓴 글자는 글꼴에 다 있는 것 (글자 하나라도 못 그리면 엔진이 오류를 냄 → 러너가 잡음)
func test_signs() -> void:
	for s in [SC.SIGN.name, SC.SIGN.prev, SC.SIGN.next, SC.TRAIN.sign] + SC.SIGN.posters:
		var p := Roof.Parts.new()
		Train.text(p, s, Vector3.ZERO, Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0), 1.0, Color.BLACK)
		check(p.tris() > s.length() * 4 and p.flats.size() == 1, "'%s' 삼각형 %d" % [s, p.tris()])


# 예고 띠 (승강장 끝 윗면 + 선로 옆벽): 승강장 안쪽에서도 보임. 선로마다 두 쪽·전체 길이, 평소엔 길이 0, 깜빡임, 전철이 들어오면·끝나면 사라짐, 그리기는 그대로 한 벌
func test_warn_band_along_platforms() -> void:
	for n in SIZES:
		var v = _view()
		var st := _snap(n, "calm")
		v.update(st, 0.016)
		var ls: Array = st.sub.lanes
		var got := {}
		var draws := 0
		for mi in v.find_children("*", "MeshInstance3D", true, false):
			for s in mi.mesh.get_surface_count() if mi.mesh is ArrayMesh else 0:
				if mi.mesh.surface_get_material(s) != v._mats.bed and mi.get_surface_override_material(s) != v._mats.bed and mi.material_override != v._mats.bed:
					continue
				draws += 1
				var a: Array = mi.mesh.surface_get_arrays(s)
				for i in a[Mesh.ARRAY_VERTEX].size():
					if a[Mesh.ARRAY_TEX_UV2][i].x < 0.5:
						continue
					var p: Vector3 = a[Mesh.ARRAY_VERTEX][i]
					for j in ls.size():
						for x in [float(ls[j][0]), float(ls[j][-1]) + 1.0]:
							if absf(p.x - x) < 0.05: # 그 선로의 그 쪽 끝: 가장 앞·뒤, 가장 위·아래
								var g: Array = got.get([j, x], [INF, -INF, INF, -INF])
								got[[j, x]] = [minf(g[0], -p.z), maxf(g[1], -p.z), minf(g[2], p.y), maxf(g[3], p.y)]
		check(draws == 1, "%d칸: 선로 바닥 면 한 벌 (%d)" % [n, draws])
		var want := 0 # 선로가 승강장과 맞닿은 쪽 (나란히 붙은 두 선로 사이는 빼고)
		for l in ls:
			want += int(not SV.on_lane(ls, int(l[0]) - 1)) + int(not SV.on_lane(ls, int(l[-1]) + 1))
		check(got.size() == want and want >= 2, "%d칸: 승강장 쪽 끝 %d곳 (%d)" % [n, want, got.size()])
		for k in got:
			check(got[k][1] - got[k][0] >= n - 2.5 and got[k][2] < 0.1 and got[k][3] > 0.95, "%d칸 %s: 전체 길이 · 옆벽 밑에서 윗면까지 %s" % [n, str(k), str(got[k])])
		v.free()
	var keep = View.settings.get("reducedMotion", false)
	for calm in [false, true]:
		View.settings.reducedMotion = calm
		var v = _view()
		var seen := {}
		var flips := 0
		var was = null
		for i in 75: # 예고 2.5초
			var st := _snap(14, "warn", 0, {"in": 2500.0 - i * 33.3, "on": null})
			st.time = 1000.0 + i * 33.3
			v.update(st, 0.0333)
			var c = v._mats.bed.get_shader_parameter("band_a")
			seen[c] = true
			flips += int(was != null and c != was)
			was = c
		check(seen.has(Co.color(SC.HATCH.a)), "빨간 빗금")
		if calm:
			check(seen.size() == 1, "움직임 줄이기: 켜진 채")
		else:
			check(seen.size() == 2 and flips >= 6 and flips <= 2.5 * 3.0 * 2.0, "깜빡임 %d번 바뀜 (1초에 세 번 아래)" % flips)
		check(v._mats.bed.get_shader_parameter("hatch").x >= 14.0, "예고가 끝날 무렵엔 전체 길이")
		var st := _snap(14, "calm", 0, {"in": 9000.0, "on": null})
		st.time = 9000.0
		v.update(st, 0.0333)
		check(v._mats.bed.get_shader_parameter("hatch").x == 0.0, "평소엔 안 보임")
		v.free()
	View.settings.reducedMotion = keep
