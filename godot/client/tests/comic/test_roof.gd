# W1 옥상 맵: 난간 글자열 칸 순서·소품 자리·무너진 뒤 타일 수 (docs/remake/interfaces.md 3절 약속) + 모습 (구멍·금·무너짐·부서짐), 메뉴·대기실 무대. 화면 확인은 tools/roof_shot.gd
extends RefCounted

const C := preload("res://core/config.gd")
const WC := preload("res://world/world_config.gd")
const City := preload("res://world/roof_city.gd")
const RV := preload("res://world/roof_view.gd")
const World := preload("res://world/world.gd")
const MapShot := preload("res://tools/map_shot.gd")
const Stage := preload("res://world/roof_stage.gd")
const Labels := preload("res://world/labels.gd")
const Cells := preload("res://world/cells.gd")

var errors: Array = []


func check(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


func _state(n: int, roof: Dictionary, map := WC.ROOF_MAP) -> Dictionary:
	return {"map": {"id": map}, "field": {"w": n, "d": n, "h": C.GRID_H}, "roof": roof}


func _rails(n: int, over := {}) -> String:
	var gaps := RV.start_gaps(n, n)
	var s := ""
	for i in RV.rail_count(n, n):
		s += "0" if gaps.has(RV.rail_xy(i, n, n)) else str(over.get(i, "1"))
	return s


# 칸 순서: (0,0) → (W−1,0) → (W−1,D−1) → (0,D−1) → (0,1), 길이 4×(W−1), 모퉁이는 한 번씩
func test_rail_order() -> void:
	for n: int in [10, 14, 19, 20]:
		check(RV.rail_count(n, n) == 4 * (n - 1), "%d칸: 길이 4×(W−1)" % n)
		var m := n - 1
		check(RV.rail_xy(0, n, n) == Vector2i(0, 0) and RV.rail_xy(m, n, n) == Vector2i(m, 0) and RV.rail_xy(2 * m, n, n) == Vector2i(m, m) and RV.rail_xy(3 * m, n, n) == Vector2i(0, m) and RV.rail_xy(4 * m - 1, n, n) == Vector2i(0, 1), "%d칸: 네 모퉁이 차례와 끝 (0,1)" % n)
		var seen := {}
		for i in 4 * m:
			var c := RV.rail_xy(i, n, n)
			seen[c] = true
			check(RV.rail_index(c.x, c.y, n, n) == i, "%d칸: rail_index 가 rail_xy 의 반대 (%d)" % [n, i])
			if i > 0:
				var p := RV.rail_xy(i - 1, n, n)
				check(absi(p.x - c.x) + absi(p.y - c.y) == 1, "%d칸: 이웃으로 이어짐 (%d)" % [n, i])
			check(RV.rail_sides(c.x, c.y, n, n).size() == (2 if i % m == 0 else 1), "%d칸: 바깥쪽 — 모퉁이 둘, 나머지 하나 (%d)" % [n, i])
		check(seen.size() == 4 * m and RV.ring_cells(n, n, 0).size() == 4 * m, "%d칸: 겹침 없이 바깥 줄 전부" % n)
	check(RV.rail_index(3, 3, 10, 10) == -1, "안쪽 칸은 난간이 아님")


# 처음 구멍: 네 변 가운데, 짝수 판 2칸·홀수 판 3칸
func test_start_gaps() -> void:
	var a := RV.start_gaps(10, 10)
	check(a.size() == 8 and a.has(Vector2i(4, 0)) and a.has(Vector2i(5, 0)) and a.has(Vector2i(9, 5)) and a.has(Vector2i(0, 4)), "10칸: 4·5 번 칸 두 칸씩 %s" % [a])
	var b := RV.start_gaps(19, 19)
	check(b.size() == 12 and b.has(Vector2i(8, 18)) and b.has(Vector2i(10, 18)) and not b.has(Vector2i(7, 18)), "19칸: 8~10 번 칸 세 칸씩")


# 난간·소품이 차지한 격자 칸 (여기서 그리니 격자 그리기는 건너뜀): 난간은 2칸 높이, 구멍은 빼고, 소품은 x·y·w·d·h 그대로
func test_cells_and_props() -> void:
	var n := 10
	var f := Vector3i(n, n, 20)
	var props := [{"k": "ac", "x": 6, "y": 2, "w": 2, "d": 1, "h": 1}, {"k": "stair", "x": 2, "y": 6, "w": 2, "d": 2, "h": 2}]
	var cells := RV.cells_of({"edge": 0, "rails": _rails(n), "props": props}, f)
	check(cells.size() == (36 - 8) * 2 + 2 + 8, "칸 수 %d" % cells.size())
	check(cells.has(0) and cells.has(n * n) and not cells.has(2 * n * n), "난간 (0,0) 은 z 0·1 만")
	check(not cells.has(4) and not cells.has(9 * n + 5), "구멍 칸은 없음")
	check(cells.has(2 * n + 6) and cells.has(2 * n + 7) and not cells.has(2 * n + 8) and not cells.has(n * n + 2 * n + 6), "실외기 2×1×1 자리")
	check(cells.has(n * n + 7 * n + 3) and not cells.has(8 * n + 2), "계단실 2×2×2 자리")
	check(RV.cells_of({"edge": 1, "rails": _rails(n), "props": []}, f).is_empty(), "첫 줄이 무너지면 난간 없음")
	for k in ["ac", "stair", "tank", "step"]:
		for sz in [Vector3(2, 1, 1), Vector3(1, 2, 1), Vector3(2, 2, 2), Vector3(1, 1, 1)]:
			var p := RV.prop_parts({"k": k, "w": sz.x, "d": sz.y, "h": sz.z})
			var lo := Vector3.ONE * 99.0
			var hi := -lo
			for v in p.pos:
				lo = lo.min(v)
				hi = hi.max(v)
			check(lo.x > -0.05 and lo.y > -0.05 and lo.z > -0.01 and hi.x < sz.x + 0.05 and hi.y < sz.y + 0.05 and hi.z < sz.z + 0.02 and hi.z > sz.z - 0.03, "%s %s: 칸 안을 채움 (%s ~ %s)" % [k, sz, lo, hi])
			check(p.tris() < 600, "%s: 삼각형 %d" % [k, p.tris()])


# 무너진 뒤 남은 타일 수와 바닥판 크기, 떨어지는 것
func test_crumble() -> void:
	check(RV.tiles_left(10, 10, 0) == 100 and RV.tiles_left(10, 10, 1) == 64 and RV.tiles_left(10, 10, 3) == 16 and RV.tiles_left(19, 19, 7) == 25, "남은 타일 (W − 2×edge)²")
	for e in 4:
		check(RV.tiles_left(14, 14, e) - RV.tiles_left(14, 14, e + 1) == RV.ring_cells(14, 14, e).size(), "%d 번째 줄 칸 수 = 사라진 타일 수" % e)
	var v = _view()
	var n := 14
	var ac := {"k": "ac", "x": 1, "y": 5, "w": 2, "d": 1, "h": 1}
	var g := PackedByteArray()
	g.resize(n * n * int(C.GRID_H))
	g[2 * n * n + 3] = Cells.SHAPE_BASE # 난간 위에 얹힌 블록
	v.grid_fn = func(): return g
	v.update(_state(n, {"edge": 0, "warn": null, "rails": _rails(n), "props": [ac]}), 0.016)
	var box: BoxMesh = v.floor_mesh.mesh
	check(box.size.x == n and v.strip.multimesh.instance_count == 8 and v.brick.multimesh.instance_count == 52 - 8, "멀쩡: 바닥 전체·난간·구멍 띠")
	check(not v.warn_tiles.visible, "예고 없음")
	v.update(_state(n, {"edge": 0, "warn": 2500.0, "rails": _rails(n), "props": [ac]}), 0.016)
	check(v.warn_tiles.visible and v.warn_tiles.multimesh.instance_count == 52 and box.size.x == n - 2, "3초 전: 바깥 줄만 빗금 타일로 떨리고 바닥판은 한 줄 안쪽")
	v.update(_state(n, {"edge": 1, "warn": null, "rails": "0".repeat(52), "props": [ac]}), 0.016)
	check(box.size.x == n - 2 and v.fall_tiles.visible and v.fall_tiles.multimesh.instance_count == 52, "무너짐: 타일 52개가 떨어짐")
	check(v.fall_brick.multimesh.instance_count == 44 and v.fall_box.multimesh.instance_count == 1, "그 줄 난간·쌓인 블록도 같이")
	check(v._bits.is_empty() and not v.brick.visible and not v.strip.visible, "줄이 통째로 떨어질 땐 벽돌이 튀지 않음")
	var o: Dictionary = v._falls[0]
	check(RV.fall_xf(o, 0.0).origin.is_equal_approx(o.xf.origin) and RV.fall_xf(o, 1.2).origin.y < -5.0, "제자리에서 시작해 거리로 떨어짐")
	v.update(_state(n, {"edge": 2, "warn": null, "rails": "0".repeat(52), "props": []}), 0.016)
	var nodes: Array = v._falls.filter(func(q): return q.has("node"))
	check(nodes.size() == 1, "사라진 소품이 같이 떨어짐")
	for i in 100:
		v.update(_state(n, {"edge": 2, "warn": null, "rails": "0".repeat(52), "props": []}), 0.05)
	check(not v.fall_tiles.visible and v._falls.is_empty() and box.size.x == n - 4, "다 떨어지면 치움")
	# 중간에 들어온 사람: 처음부터 무너진 모습, 떨어지는 것 없음
	var w = _view()
	w.update(_state(n, {"edge": 3, "warn": null, "rails": "0".repeat(52), "props": []}), 0.016)
	check((w.floor_mesh.mesh as BoxMesh).size.x == n - 6 and not w.fall_tiles.visible, "늦게 들어와도 지금 모습")
	v.free()
	w.free()


func _view():
	var v = RV.new()
	Engine.get_main_loop().root.add_child(v)
	return v


# 금·부서짐: 글자가 바뀐 칸만, 이벤트가 있으면 한 번만 튐. 새 판이면 다시 멀쩡
func test_rail_break() -> void:
	var n := 10
	var v = _view()
	var st := func(over := {}): return _state(n, {"edge": 0, "warn": null, "rails": _rails(n, over), "props": []})
	v.update(st.call(), 0.016)
	check(v.brick.multimesh.instance_count == 28 and not v.brick_crack.visible and not v.stump.visible, "멀쩡 28칸")
	check(v.frame.multimesh.instance_count == 32, "철망: 칸마다 하나, 모퉁이는 둘")
	v.on_event({"type": "railCrack", "x": 2, "y": 0})
	v.update(st.call({2: "2"}), 0.016)
	check(v.brick_crack.multimesh.instance_count == 1 and v.brick.multimesh.instance_count == 27 and v._bits.size() == int(WC.ROOF.crack_n), "금 간 칸 하나 + 부스러기")
	v.on_event({"type": "railBreak", "x": 2, "y": 0, "who": 1, "dx": 0, "dy": -1})
	var k: int = v._bits.size()
	check(k == int(WC.ROOF.crack_n) + int(WC.ROOF.bit_n), "부서지면 벽돌이 튐")
	v.update(st.call({2: "0"}), 0.016)
	check(v._bits.size() == k and v.stump.multimesh.instance_count == 1 and v.brick.multimesh.instance_count == 27, "이벤트로 튄 칸은 두 번 안 튐, 자리엔 낮은 조각")
	v.update(st.call({2: "0", 11: "0"}), 0.016)
	check(v._bits.size() == k + int(WC.ROOF.bit_n), "이벤트를 놓쳐도 글자가 0 이 되면 튐")
	for i in 60:
		v.update(st.call({2: "0", 11: "0"}), 0.05)
	check(v._bits.is_empty() and not v.bits.visible, "조각은 사라짐")
	v.update(st.call(), 0.016)
	check(v.brick.multimesh.instance_count == 28 and not v.stump.visible, "새 판: 난간이 다시 섬")
	v.free()


# 옛 맵·roof 없는 스냅샷·메뉴 (빈 상태) 에서도 멈추지 않고, 옥상이 아니면 숨고 바닥판을 돌려줌
func test_other_maps() -> void:
	var v = _view()
	v.update({}, 0.016)
	check(not v.visible, "빈 상태")
	v.update({"map": {"id": WC.ROOF_MAP}, "field": {"w": 12, "d": 12, "h": 20}}, 0.016)
	check(v.visible and not v.brick.visible and v.skip.is_empty(), "roof 가 안 실려도 바닥과 도시만")
	v.update(_state(12, {"edge": 2, "warn": 100.0, "rails": "", "props": []}), 0.016)
	var ver: int = v.skip_ver
	v.update(_state(12, {}, "meadow"), 0.016)
	check(not v.visible and (v.floor_mesh.mesh as BoxMesh).size.x == 12.0, "옛 맵: 숨고 바닥판 되돌림")
	check(v.skip.is_empty() and v.skip_ver >= ver, "건너뛸 칸 없음")
	for e in [{"type": "railBreak", "x": 1, "y": 0}, {"type": "crumble", "ring": 0}, {}]:
		v.on_event(e)
	check(v._bits.is_empty(), "옥상이 아니면 이벤트를 안 그림")
	v.free()


# 도시: 메시 하나, 판 위로 안 들어오고, 거리는 옥상보다 한참 아래
func test_city() -> void:
	for half in [5.0, 9.5]:
		var p := City.build(half)
		check(p.tris() > 1500 and p.tris() < 14000, "삼각형 %d" % p.tris())
		check(p.mesh().get_surface_count() == 1, "메시 하나")
		var inside := 0
		var low := 0.0
		for v in p.pos:
			low = minf(low, v.z)
			if maxf(absf(v.x), absf(v.y)) < half + 1.0 and v.z > -float(WC.ROOF.depth) + 2.0:
				inside += 1
		check(inside == 0, "판 (반쪽 %.1f) 둘레 안으로 들어온 꼭짓점 %d" % [half, inside])
		check(is_equal_approx(low, -float(WC.ROOF.depth)), "거리 높이 %.1f" % low)
	check(City.build(5.0).pos == City.build(5.0).pos, "늘 같은 도시")


# 무대: 사람 자리가 화면 왼쪽 절반 안, 메뉴는 네 캐릭터
func test_stage_spots() -> void:
	var S: Dictionary = WC.STAGE
	for n in range(1, 9):
		var spots := Stage.row_spots(n)
		check(spots.size() == n, "%d명 자리" % n)
		for i in n:
			var q: Dictionary = spots[i]
			var dist: float = q.y - S.cam.lobby[0].y
			var sx: float = 0.5 + q.x / (dist * tan(deg_to_rad(S.fov / 2.0)) * 16.0 / 9.0) / 2.0
			check(sx > 0.02 and sx < 0.52, "%d명 중 %d 번째: 화면 가로 %.2f" % [n, i, sx])
			var up: Vector3 = S.cam.lobby[1] - S.cam.lobby[0]
			var head: float = 0.5 - tan(atan((q.z + C.PLAYER_HEIGHT - S.cam.lobby[0].z) / dist) - atan(up.z / up.y)) / tan(deg_to_rad(S.fov / 2.0)) / 2.0
			var foot: float = 0.5 - tan(atan((q.z - S.cam.lobby[0].z) / dist) - atan(up.z / up.y)) / tan(deg_to_rad(S.fov / 2.0)) / 2.0
			check(head > 0.48 and foot < 0.99, "%d명 중 %d 번째: 명단 칸 아래 ~ 화면 안 (머리 %.2f 발 %.2f)" % [n, i, head, foot])
			for j in i:
				check(Vector2(q.x - spots[j].x, q.y - spots[j].y).length() > 0.7, "%d명: %d·%d 안 겹침" % [n, i, j])
	var chars := []
	for p in S.spots:
		chars.append(p[0])
	chars.sort()
	check(chars == ["builder", "hook", "ninja", "tank"], "메뉴: 네 캐릭터 %s" % str(chars))
	var on := 0
	for ms in range(0, 40000, 100):
		check(range(4).filter(func(i): return Stage.taunting(i, ms)).size() <= 1, "한 번에 한 명만 뽐냄 (%d ms)" % ms)
		on += int(Stage.taunting(0, ms))
	check(on > 10 and on < 200, "가끔만 뽐냄")


# 평소 화면에 고리 없음 · 사람 먹선은 큰 판 끝에서도 안 떨어짐 · 종이 이름표
func test_quiet_screen_and_labels() -> void:
	check(not WC.FOOT_RING.on, "발밑 고리 끔")
	check(not WC.LOBBY_DARK_ON, "대기실 어두운 무대 끔")
	var far := sqrt(2.0) * 20.0 + 6.0 # 가장 큰 판 대각선 + 카메라
	check(not preload("res://world/outline_far.gd").far_state(far, 90.0, false) and not preload("res://world/outline_far.gd").far_state(far, 90.0, true), "20칸 판 끝에서 끝까지 먹선이 붙어 있음")
	var m := Labels.paper_mesh(80.0, Color.RED, 3)
	var bb := m.get_aabb()
	check(bb.size.x > 80.0 + WC.LABEL_PAPER.tab and bb.size.y > 30.0 and bb.size.y < 50.0, "종이 크기 %s" % bb.size)
	var root := Node3D.new()
	var lab := Label3D.new()
	lab.text = "두부\n37%"
	lab.pixel_size = WC.LABEL_PIXEL
	lab.position.y = 2.0
	root.add_child(lab)
	var nodes := {4: {"root": root, "label": lab, "color": 0xff0000}}
	Labels.paper(nodes)
	var tag: MeshInstance3D = nodes[4].paper
	check(lab.layers == 0 and nodes[4].paper_text.text == "두부 37%" and tag.visible and tag.position == lab.position, "원래 글 자리에 종이 한 장, 한 줄")
	check(tag.material_override.render_priority < nodes[4].paper_text.render_priority and nodes[4].paper_text.render_priority == WC.LABEL_PRIORITY, "글자가 종이 위")
	lab.visible = false
	Labels.paper(nodes)
	check(not tag.visible and not nodes[4].paper_text.visible, "숨으면 같이 숨음")
	root.free()


# 메뉴·대기실에서 숨은 판은 멈춤 (노드 처리 끔·위험 화면 지움), 깨어나면 입장부터 다시. 트리 밖 (테스트) 이면 안 잠
func test_hidden_world_sleeps() -> void:
	var w = preload("res://world/world.gd").new()
	var names := ["scenery", "roof_view", "grid_view", "pieces_view", "bodies", "sky_aids", "items_view", "ghost_aim", "marks", "light_fx", "shots", "hook_fx", "body_fx"]
	for n in names:
		var dummy := Node3D.new()
		w.set(n, dummy)
		w.add_child(dummy)
	w.map_views = {"roof": w.roof_view}
	w.hazard_view = preload("res://world/hazard_view.gd").new()
	w.add_child(w.hazard_view)
	w._entered = true
	check(not w._asleep(false, 0.016) and w._entered, "보이는 동안은 그대로")
	check(w._asleep(true, 0.016) and not w._entered, "숨으면 잠")
	for n in names:
		check(w.get(n).process_mode == Node.PROCESS_MODE_DISABLED, "%s 멈춤" % n)
	w._asleep(false, 0.016)
	for n in names:
		check(w.get(n).process_mode == Node.PROCESS_MODE_INHERIT, "%s 다시 돎" % n)
	w.sun.free()
	w.fx_root.free()
	w.free()


# ---- 맵 뷰 약속 (docs/remake/interfaces-2.md H) 과 예시 스냅샷 (tools/map_shot.gd)
# 있는 맵 뷰는 모두 같은 변수·함수를 가짐 (지하철·공사장 뷰는 파일이 생기면 저절로 봄)
func test_map_view_contract() -> void:
	check(World.make_map_view("volcano") == null and World.make_map_view("") == null, "만화 판 맵만 뷰가 있음")
	for id: String in World.COMIC_MAPS:
		var v = World.make_map_view(id)
		if v == null:
			check(id != "roof", "옥상 뷰는 있음")
			print("   [맵 뷰] %s: 파일 없음" % id)
			continue
		if v.has_method("_ready"): # 장면 트리 밖이라 손으로 (안 하면 자식이 안 붙어 새어 나감)
			v._ready()
		for k in ["floor_mesh", "grid_fn", "low", "skip", "skip_ver"]:
			check(k in v, "%s 뷰 변수 %s" % [id, k])
		for k in ["update", "on_event", "stale", "clear", "wire_cells", "is_map"]:
			check(v.has_method(k), "%s 뷰 함수 %s" % [id, k])
		for m: String in World.COMIC_MAPS:
			check(v.is_map({"map": {"id": m}}) == (m == id), "%s 뷰는 %s 맵만 그림" % [id, id])
		check(not v.is_map({}), "%s 뷰: 맵 없음" % id)
		v.free()
	var r = World.make_map_view("roof")
	r._ready()
	var cells: Dictionary = r.wire_cells(_state(10, {"edge": 0, "warn": null, "rails": _rails(10), "props": []}))
	check(cells.size() == _rails(10).length() - _rails(10).count("0") and cells.keys().all(func(c): return c.z == 1), "옥상: 난간 윗칸 %d" % cells.size())
	check(is_same(cells, r.wire_cells(_state(10, {"edge": 0, "warn": null, "rails": _rails(10), "props": []}))), "난간이 그대로면 다시 안 만듦")
	check(r.wire_cells(_state(10, {"edge": 1, "warn": null, "rails": "0".repeat(36), "props": []})).is_empty() and r.wire_cells({}).is_empty(), "난간이 없으면 빔")
	r.free()


# 예시 스냅샷: 파일 = 식 (14칸), 일곱 크기에서 배치 식 (docs/remake/design-2.md) 이 맞음
func test_map_examples() -> void:
	check(MapShot.lanes(10) == [[4, 5]] and MapShot.lanes(12) == [[5, 6]] and MapShot.lanes(14) == [[5, 6], [7, 8]] and MapShot.lanes(16) == [[6, 7], [8, 9]] and MapShot.lanes(18) == [[7, 8], [9, 10]]
		and MapShot.lanes(17) == [[6, 7], [9, 10]] and MapShot.lanes(19) == [[7, 8], [10, 11]] and MapShot.lanes(20) == [[8, 9], [10, 11]], "선로 줄")
	for map: String in MapShot.MAPS:
		var file = JSON.parse_string(FileAccess.get_file_as_string(MapShot.fixture_path(map)))
		check(file is Dictionary and file.keys() == MapShot.MOMENTS, "%s 예시 셋" % map)
		check(FileAccess.get_file_as_string(MapShot.fixture_path(map)) == MapShot.fixture_text(map), "%s 예시 파일이 식과 다름 (tools/map_shot.gd --write)" % map)
		for n: int in [12, 14, 16, 17, 18, 19, 20]:
			for at: String in MapShot.MOMENTS:
				var st := MapShot.snap(map, n, at, 8)
				var where := "%s %d칸 %s" % [map, n, at]
				check(st.map == {"choice": map, "id": map, "name": MapShot.NAMES[map]} and st.grid.size() == n * n * int(C.GRID_H) and st.players.size() == 8, where)
				for p in st.players: # 발밑은 단단하고 몸 자리는 빔
					var i: int = floori(p.y) * n + floori(p.x)
					var z := int(p.z)
					check((z == 0 or st.grid[(z - 1) * n * n + i] != 0) and st.grid[z * n * n + i] == 0 and st.grid[(z + 1) * n * n + i] == 0, "%s: %s 이 칸에 묻히거나 떠 있음" % [where, p.name])
				for q in st.roof.props:
					check(MapShot.rim(n, q.x, q.y) > 0 and absf(q.x + 0.5 - n / 2.0) > 2.0, "%s: 소품 %s 가 벽 안쪽·가운데 4칸 밖" % [where, q.k])
	var s := MapShot.snap("site", 14, "run")
	var col := func(st: Dictionary, x: int, y: int) -> int:
		var h := 0
		while st.grid[(h * 14 + y) * 14 + x] != 0:
			h += 1
		return h
	check(col.call(s, 6, 6) == 3 and col.call(s, 4, 6) == 2 and col.call(s, 3, 3) == 1 and col.call(s, 2, 2) == 0 and col.call(s, 0, 6) == 4, "공사장 단 3·2·1, 오르는 중 벽 4칸")
	var t := MapShot.snap("subway", 14, "warn")
	check(col.call(t, 0, 3) == 3 and col.call(t, 3, 3) == 1 and col.call(t, 6, 0) == 0 and col.call(t, 7, 13) == 0, "지하철 벽 3 · 승강장 1 · 터널은 뚫림")
	check(col.call(MapShot.snap("subway", 14, "calm", 0, 1), 0, 3) == 0, "한 줄 무너지면 벽도 없음")


# 뷰 파일이 없는 맵 스냅샷이 와도 판이 안 멈춤 (바닥·블록·사람은 그대로), 옥상으로 돌아오면 옥상 뷰. 판 한 바퀴는 장면 트리가 돌아야 해서 따로 띄움
func test_missing_map_view_keeps_drawing() -> void:
	var out := []
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "-s", "res://tools/map_shot.gd", "--", "--check"], out, true)
	var text := "\n".join(out)
	check(code == 0 and "맵 화면 확인: 통과" in text, "종료 코드 %d\n%s" % [code, text.right(1500)])
