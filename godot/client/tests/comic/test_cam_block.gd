# 카메라가 가려지는 것 (X3): 화면을 덮는 남의 몸 옅게 (cam_math.gd VEIL · cam_rig.gd spec_thin), 난간·그물·유리문의 틀 눈앞에서 지우기 (FRAME), 블록에 끼인 승자, 재연 시계
extends RefCounted

const C := preload("res://core/config.gd")
const Co := preload("res://core/coords.gd")
const Cam := preload("res://world/cam_math.gd")
const CamRig := preload("res://world/cam_rig.gd")
const BodyScript := preload("res://chars/body.gd")
const G3 := preload("res://shaders/g3.gd")
const G3K := preload("res://shaders/g3_config.gd")

const DT := 1.0 / 60.0

var errors: Array = []


func check(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


static func root() -> Node:
	return (Engine.get_main_loop() as SceneTree).root


class FakeBody:
	extends RefCounted
	var k := 1.0

	func set_see_thru(v: float) -> void:
		k = v


class FakeBodies:
	extends RefCounted
	var nodes := {}


class FakePlanks:
	extends Node3D
	var flying: Array = []
	var drawn := 0

	func update(_st: Dictionary) -> void:
		drawn += 1


class FakeMap:
	extends Node3D
	var cells := {}

	func wire_cells(_st: Dictionary) -> Dictionary:
		return cells


func _keep() -> Array:
	return [Store.state, Store._players_by_id, Store.my_id, View.spectate_target, PlayerInput.yaw, PlayerInput.pitch, View.mode, View.victory_stage, View.victory_id, View.time_scale, View.settings.duplicate(), Net.virt]


func _restore(k: Array, rig) -> void:
	if rig != null:
		var cam: Camera3D = rig.cam
		rig.free()
		if is_instance_valid(cam):
			cam.free()
	Store.state = k[0]
	Store._players_by_id = k[1]
	Store.my_id = k[2]
	View.spectate_target = k[3]
	PlayerInput.yaw = k[4]
	PlayerInput.pitch = k[5]
	View.mode = k[6]
	View.victory_stage = k[7]
	View.victory_id = k[8]
	View.time_scale = k[9]
	View.settings = k[10]
	Net.virt = k[11]


# 나 (1) 는 (5.5, 5.5), 남들은 others id → 자리
func _scene(others: Dictionary) -> Dictionary:
	var by := {1: {"id": 1, "slot": 0, "alive": true, "team": null, "yaw": 0.0, "damage": 0.0}}
	var shown := {1: Vector3(5.5, 5.5, 0)}
	for id in others:
		by[id] = {"id": id, "slot": id - 1, "alive": true, "team": null, "yaw": 0.0, "damage": 0.0}
		shown[id] = others[id]
	Store.my_id = 1
	Store._players_by_id = by
	Store.state = {"phase": "playing", "round": {"n": 1}, "field": {"w": 12, "d": 12}, "players": by.values(), "pieces": []}
	View.settings.third = true
	View.victory_stage = "lobby"
	View.victory_id = null
	View.time_scale = 1.0
	PlayerInput.yaw = 0.0
	PlayerInput.pitch = 0.0
	return shown


static func _air(_x: float, _y: float, z: float) -> bool:
	return z < 0.0


# 덮는 비율: 렌즈 앞이면 크고, 멀거나 옆·뒤면 작거나 없음. 넘긴 만큼만 옅게, 가까울수록 더, 다 지우지는 않음. 부드럽게 들고 남
func test_veil_math() -> void:
	var V: Dictionary = Cam.VEIL
	var tan_ := Vector2(tan(deg_to_rad(35.0)) * 16.0 / 9.0, tan(deg_to_rad(35.0)))
	var ci := Transform3D(Basis(), Vector3(0, 1.0, 0)).affine_inverse() # 눈높이 1, −z 를 봄
	var at := func(x: float, z: float) -> float: return Cam.veil_cover(ci, tan_, Cam.veil_balls(Vector3(x, 0, z)))
	check(at.call(0, -1.0) > 0.3 and at.call(0, -1.0) > at.call(0, -2.0) and at.call(0, -2.0) > at.call(0, -4.0) and at.call(0, -4.5) < 0.08, "가까울수록 넓게 (%.2f · %.2f · %.2f)" % [at.call(0, -1.0), at.call(0, -2.0), at.call(0, -4.0)])
	check(at.call(0, 1.5) == 0.0 and at.call(6.0, -2.0) == 0.0, "뒤·화면 밖은 0")
	check(at.call(0, 0) <= 1.0, "화면을 넘지 않음")
	check(Cam.veil_want({3: [float(V.most) - 0.01, 0.8]}).is_empty(), "조금 덮으면 그대로")
	var one: float = Cam.veil_want({3: [0.5, 2.5]})[3]
	var near: float = Cam.veil_want({3: [0.5, 0.8]})[3]
	check(absf(one - float(V.most) / 0.5) < 1e-6 and near < one and near >= float(V.min), "넘긴 만큼 · 가까우면 더 (%.2f · %.2f)" % [one, near])
	check(is_equal_approx(Cam.veil_want({3: [1.0, 0.3]})[3], maxf(float(V.min), float(V.most) * float(V.near_k))), "다 덮어도 남김")
	var two := Cam.veil_want({3: [0.2, 2.5], 4: [0.2, 2.5], 5: [0.02, 4.0]})
	check(two.has(3) and two.has(4) and not two.has(5), "여럿이 같이 덮어도 옅게, 작은 몸은 그대로")
	var just: float = Cam.veil_want({3: [float(V.most) * 1.01, 0.8]})[3]
	check(just > 0.95, "문턱을 막 넘을 때 뚝 안 바뀜 (%.3f)" % just)
	var st := {}
	var last := 1.0
	var n := 0
	while last > 0.3 and n < 60:
		st = Cam.veil_step(st, {3: 0.3}, DT)
		check(st[3] < last and last - st[3] <= DT / float(V.in_s) + 1e-6, "한 걸음씩")
		last = st[3]
		n += 1
	check(n >= 3 and n * DT <= float(V.in_s), "옅어지는 데 %d프레임" % n)
	n = 0
	while not st.is_empty() and n < 60:
		st = Cam.veil_step(st, {}, DT)
		n += 1
	check(n * DT > 0.2 and n * DT <= float(V.out_s) + DT, "되돌아오는 데 %d프레임" % n)


# 내 3인칭: 렌즈 앞에 선 남의 몸만 옅어지고 카메라 자리는 그대로. 비켜나면 되돌아오고, 1인칭·하늘 시점이면 바로 되돌림
func test_third_person_veil() -> void:
	var keep := _keep()
	var shown := _scene({2: Vector3(1.7, 4.8, 2.0), 3: Vector3(9.0, 5.5, 0), 4: Vector3(0.0, 9.0, 0)})
	var fb := FakeBodies.new()
	for id in [1, 2, 3, 4]:
		fb.nodes[id] = {"body": FakeBody.new()}
	var rig = CamRig.new()
	root().add_child(rig)
	for i in 30: # 몸 묶음 없이: 카메라 자리
		rig.place(DT, {1: shown[1]}, _air)
	var free_eye: Dictionary = rig.eye.duplicate()
	rig.bodies = fb
	rig.place(DT, shown, _air)
	check(fb.nodes[2].body.k < 1.0 and fb.nodes[2].body.k > 0.7, "한 프레임에 조금 (%.2f)" % fb.nodes[2].body.k)
	for i in 20:
		rig.place(DT, shown, _air)
	check(fb.nodes[2].body.k < 0.6 and fb.nodes[2].body.k >= float(Cam.VEIL.min), "렌즈 앞 몸: 옅게 (%.2f, 눈 %s, 덮음 %.2f)" % [fb.nodes[2].body.k, rig.eye, rig.veil_sum])
	check(fb.nodes[1].body.k == 1.0 and fb.nodes[3].body.k == 1.0 and fb.nodes[4].body.k == 1.0, "나·앞에 있는 사람·카메라 뒤 사람은 그대로")
	check(Vector3(rig.eye.x, rig.eye.y, rig.eye.z).distance_to(Vector3(free_eye.x, free_eye.y, free_eye.z)) < 1e-6, "카메라 자리는 그대로")
	shown[2] = Vector3(9, 9, 0)
	for i in 60:
		rig.place(DT, shown, _air)
	check(fb.nodes[2].body.k == 1.0 and rig.thin.is_empty(), "비켜나면 되돌아옴")
	shown[2] = Vector3(1.7, 4.8, 2.0)
	for i in 20:
		rig.place(DT, shown, _air)
	rig.force = "first"
	rig.place(DT, shown, _air)
	check(fb.nodes[2].body.k == 1.0 and rig._thin_bodies.is_empty(), "1인칭: 바로 되돌림")
	_restore(keep, rig)


# 새 네 몸의 재질: 눈앞 화소가 빠지고 먹선도 같은 값
func test_cast_near_cut() -> void:
	var m: ShaderMaterial = BodyScript.cast_material(Color.RED)
	check(m.get_shader_parameter("near_cut") == G3K.NEAR_CUT, "몸 재질 near_cut %s" % [m.get_shader_parameter("near_cut")])


# 나중에 붙은 카드 소품: 면과 먹선이 몸과 같은 값으로 옅어지고 되돌아옴 (먹선만 까맣게 남았음). 소품을 갈아도 외곽선 목록이 안 늘어남
func test_card_props_thin_with_body() -> void:
	var shared := G3.far_outline(G3.toon_material(Color.WHITE, {"ink": load("res://core/print_config.gd").INK_PX.person}).next_pass) if G3.outline_on else null
	var rim_was: Material = shared.next_pass if shared != null else null
	if shared != null:
		shared.next_pass = G3.ink_material(5.0) # 몸 먹선에 종이색 테가 붙은 판
	var b = BodyScript.new()
	b.build("builder", Color.ORANGE)
	b.set_outline_far(false) # 몸 외곽선을 모음
	var n0: int = b._ol.size()
	for cards in [[["plant", 1, -1]], [["pot", 1, -1]], [["plant", 2, -1], ["pot", 1, -1]]]:
		b.set_cards(cards)
		var mat: ShaderMaterial = b.cparts[0].node.material_override
		b.set_see_thru(0.3)
		check(mat.get_shader_parameter("near_keep") == 0.3 and mat.get_shader_parameter("near_cut") == G3K.NEAR_CUT, "소품 면 %s" % [cards])
		if G3.outline_on:
			var o := mat.next_pass as ShaderMaterial
			check(o != null and o.next_pass == null, "소품 먹선은 한 겹 (그리기 수 그대로) %s" % [cards])
			check(o != null and o.get_shader_parameter("near_keep") == 0.3 and o.get_shader_parameter("near_cut") == G3K.NEAR_CUT, "소품 먹선 %s" % [cards])
		b.set_see_thru(1.0)
		check(mat.get_shader_parameter("near_keep") == null, "되돌림")
		if G3.outline_on:
			check(mat.next_pass.next_pass == null and mat.next_pass != shared, "되돌린 뒤에도 한 겹")
	check(b._ol.size() <= n0 + 1, "외곽선 목록 %d → %d" % [n0, b._ol.size()])
	b.free()
	if shared != null:
		shared.next_pass = rim_was


# 틀: 비치는 칸 안의 메시만 눈앞에서 지워지는 재질 사본을 받고, 같은 재질을 쓰는 다른 메시는 그대로. 노드·표면 수는 그대로
func test_wire_frames_soften() -> void:
	var cells := {}
	for i in 6:
		cells[Vector3i(i, 0, 2)] = true
	var post := func(x: float, z0: float, z1: float) -> PackedVector3Array:
		var out := PackedVector3Array()
		for z in [z0, z1]:
			for d in [[-0.04, -0.04], [0.04, -0.04], [0.04, 0.04], [-0.04, 0.04]]:
				out.append(Vector3(x + d[0], 0.04 + d[1], z))
		return out
	check(Cam.in_wires(post.call(2.5, 2.0, 3.0), cells) and Cam.in_wires(post.call(0.0, 1.0, 3.05), cells), "기둥 (아랫벽부터 선 것·칸 밖으로 조금 나온 것도)")
	check(not Cam.in_wires(post.call(2.5, 0.0, 1.0), cells) and not Cam.in_wires(post.call(2.5, 1.0, 1.9), cells) and not Cam.in_wires(post.call(9.0, 2.0, 3.0), cells) and not Cam.in_wires(PackedVector3Array(), cells), "아랫벽·딴 곳은 아님")
	var keep := _keep()
	var shown := _scene({})
	var m := G3.toon_material(Color.WHITE, {"vertex_color": true, "ink": 2.0})
	var map := FakeMap.new()
	map.cells = cells
	root().add_child(map)
	var made := []
	for z in [2.5, 0.5]: # 틀, 그 밑의 벽
		var b := BoxMesh.new()
		b.size = Vector3(5.0, 0.9, 0.08)
		b.material = m
		var n := MeshInstance3D.new()
		n.mesh = b
		n.position = Co.gxyz(3.0, 0.5, z)
		map.add_child(n)
		made.append(n)
	var rig = CamRig.new()
	root().add_child(rig)
	rig.map_view = map
	rig.place(DT, shown, _air)
	var got: ShaderMaterial = made[0].get_active_material(0)
	check(got != m and got.get_shader_parameter("near_cut") == Cam.FRAME.cut, "틀 재질 사본")
	check(made[1].get_active_material(0) == m and m.get_shader_parameter("near_cut") == null, "벽은 그대로")
	if got.next_pass != null:
		check(got.next_pass != m.next_pass and got.next_pass.get_shader_parameter("near_cut") == Cam.FRAME.cut, "먹선도 같이")
	rig.place(DT, shown, _air)
	check(made[0].get_active_material(0) == got and map.get_child_count() == 2, "한 번만")
	map.free()
	_restore(keep, rig)


# 끼인 몸·낮은 천장: 이긴 뒤 블록이 떨어져 갇혔거나 천장에 머리를 박아도 3인칭 카메라가 칸 속에 안 들어감. 느린 화면에서도 (까만 화면이 됐음)
func test_buried_player() -> void:
	var keep := _keep()
	View.settings.reducedMotion = false
	View.settings.lowGfx = false
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	var inside := 0
	var frames := 0
	var small := 0
	for k in 160:
		var shown := _scene({})
		var at := Vector2i(rng.randi_range(2, 9), rng.randi_range(2, 9))
		var kind := k % 4 # 0 머리까지 묻힘 · 1 머리만 묻힘 · 2 낮은 천장 (뛰어서 머리를 박음) · 3 사방이 막힌 우물 + 뚜껑
		var full := {}
		for z in range([0, 1, 2, 2][kind], [3, 3, 4, 4][kind]):
			full[Vector3i(at.x, at.y, z)] = true
		for dx in [-1, 0, 1]:
			for dy in [-1, 0, 1]:
				if (dx != 0 or dy != 0) and (kind == 3 or rng.randf() < 0.6):
					for z in rng.randi_range(2, 4):
						full[Vector3i(at.x + dx, at.y + dy, z)] = true
		var solid := func(x: float, y: float, z: float) -> bool: return z < 0.0 or full.has(Vector3i(floori(x), floori(y), floori(z)))
		shown[1] = Vector3(at.x + rng.randf_range(0.31, 0.69), at.y + rng.randf_range(0.31, 0.69), 0.38 if kind == 2 else 0.0)
		PlayerInput.yaw = rng.randf() * TAU
		PlayerInput.pitch = rng.randf_range(-0.9, 0.4)
		var rig = CamRig.new()
		for stage in [["playing", "play", 20], ["over", "show", 40]]:
			Store.state.merge({"phase": stage[0], "round": {"n": 1, "winnerIds": [1]}, "match": {"stage": stage[1], "winner": 1, "winnerTeam": null}}, true)
			for i in stage[2]:
				View.time_scale = 0.3 if stage[1] == "show" else 1.0
				rig.update_victory()
				rig.place(DT, shown, solid)
				frames += 1
				if solid.call(rig.eye.x, rig.eye.y, rig.eye.z):
					inside += 1
		if Vector3(rig.eye.x, rig.eye.y, rig.eye.z).distance_to(shown[1] + Vector3(0, 0, 1.0)) < float(Cam.STAR.min) - 0.3: # 느린 화면 끝: 벽에 코를 박고 있지 않음
			small += 1
		rig.cam.free()
		rig.free()
	print("   [카메라] 끼인 사람 160자리 %d프레임: 칸 속 %d · 느린 화면에서 코앞 %d" % [frames, inside, small])
	check(inside == 0, "칸 속 %d프레임" % inside)
	check(small == 0, "느린 화면 끝에 코앞 %d자리" % small)
	_restore(keep, null)


# 천장이 없으면 피벗은 예전 그대로 (평소 카메라 자리가 안 바뀜), 낮으면 그 아래
func test_pivot_height() -> void:
	var T: Dictionary = Cam.TP
	check(Cam.pivot_up(Vector3(5, 5, 0), _air) == float(T.up), "트인 데 = 예전 높이")
	var roof := func(_x: float, _y: float, z: float) -> bool: return z < 0.0 or (z >= 2.0 and z < 3.0)
	var h := Cam.pivot_up(Vector3(5, 5, 0.45), roof)
	check(absf(h + 0.45 - (2.0 - float(T.head_gap))) < 1e-4 and h > float(T.chest), "낮은 천장 아래 %.2f" % h)
	var bury := func(_x: float, _y: float, z: float) -> bool: return z < 3.0
	check(Cam.pivot_up(Vector3(5, 5, 0), bury) >= 3.0, "묻혔으면 그 위 %.2f" % Cam.pivot_up(Vector3(5, 5, 0), bury))


# 렌즈는 어느 칸 면에서나 lens 만큼 떨어짐 (가까운 자름 면 모서리가 칸 속에 들면 화면 한쪽이 까맘). 이미 떨어져 있으면 그대로
func test_lens_off_walls() -> void:
	var r: float = Cam.TP.lens
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var moved := 0
	for k in 400:
		var full := {}
		for x in range(-1, 2):
			for y in range(-1, 2):
				for z in range(-1, 2):
					if (x != 0 or y != 0 or z != 0) and rng.randf() < 0.35:
						full[Vector3i(x, y, z)] = true
		var solid := func(x: float, y: float, z: float) -> bool: return full.has(Vector3i(floori(x), floori(y), floori(z)))
		var at := Vector3(rng.randf_range(0.001, 0.999), rng.randf_range(0.001, 0.999), rng.randf_range(0.001, 0.999))
		var e := Cam.off_walls(at, solid)
		check(e.distance_to(at) <= r * 1.8 and Vector3i(e.floor()) == Vector3i.ZERO, "같은 칸 안에서 조금만 (%s → %s)" % [at, e])
		for a in 3:
			var d := Vector3.ZERO
			d[a] = r - 0.002
			for g in [e + d, e - d]:
				check(not solid.call(g.x, g.y, g.z), "면에서 떨어짐 %s" % [e])
		var near := false
		for a in 3:
			near = near or at[a] < r or at[a] > 1.0 - r
		if not near:
			check(e == at, "떨어져 있으면 그대로")
		moved += int(e != at)
		var push := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * 0.3
		var s := Cam.shaken(e, e + push, solid)
		check(not solid.call(s.x, s.y, s.z) and s.distance_to(e) < push.length() + r * 1.8, "흔들려도 칸 속에 안 듦 (%s → %s)" % [e, s])
		check(Cam.shaken(e, e, solid) == e, "안 흔들리면 그대로")
	check(moved > 50, "옮긴 것 %d" % moved)


# 카메라가 막 들어간 전철·날아가는 물건·판자는 그 프레임부터 안 그림 (지난 프레임의 카메라로 가리면 한 프레임 까맘)
func test_lens_clears_things_same_frame() -> void:
	var keep := _keep()
	var World = load("res://world/world.gd")
	var w = World.new()
	var sub = World.make_map_view("subway")
	sub._ready()
	var slabs = World.SlabView.new()
	slabs._ready()
	w.rig = CamRig.new()
	w.map_view = sub
	w.slab_view = slabs
	w.bblocks = FakePlanks.new()
	sub._train_len = 12.0
	sub._speed = 20.0
	sub.lanes = [[3, 4], [7, 8]]
	sub.dirs = [1, 1]
	sub.field = Vector3i(12, 12, 12)
	sub.clock = 500.0 # 앞머리 y 9
	sub.RV._put(sub.train, sub.lanes.map(func(l): return World.Train.place(l, 1, 500.0, 12.0, 20.0, 12.0)))
	var box := MeshInstance3D.new()
	box.mesh = BoxMesh.new()
	box.position = Co.gxyz(4, 20, 1)
	slabs.things[7] = {"k": "prop", "node": box}
	var house := MeshInstance3D.new()
	house.mesh = box.mesh
	house.position = Co.gxyz(4, 40, 1)
	slabs.houses[3] = {"node": house}
	w.bblocks.flying = [{"kind": "plank", "xf": Transform3D(Basis(), Vector3(4, 30, 0)), "owner": 1}, {"kind": "plank", "xf": Transform3D(Basis(), Vector3(5, 30, 0)), "owner": 1}]
	w.rig.cam.position = Co.gxyz(4, 10, 6) # 다 밖
	w._clear_lens()
	check(sub.train.multimesh.instance_count == 2 and box.visible and w.bblocks.flying.size() == 2 and w.bblocks.drawn == 0, "밖이면 그대로")
	w.rig.cam.position = Co.gxyz(4, 5, 1.5)
	w._clear_lens()
	check(sub.train.visible and sub.train.multimesh.instance_count == 1, "지나는 전철만 안 그림 (%d)" % sub.train.multimesh.instance_count)
	w.rig.cam.position = Co.gxyz(4, 20.1, 1.2)
	w._clear_lens()
	check(not box.visible and house.visible, "날아가는 물건 속")
	w.rig.cam.position = Co.gxyz(4, 40, 1)
	w._clear_lens()
	check(not house.visible, "집 앞면 속")
	w.rig.cam.position = Co.gxyz(3.9, 30.1, 0.5)
	w._clear_lens()
	check(w.bblocks.flying.size() == 1 and w.bblocks.drawn == 1, "판자 칸 속: 그 칸만 빼고 다시 놓음 (%d)" % w.bblocks.flying.size())
	box.free()
	house.free()
	slabs.houses.clear()
	sub.free()
	slabs.free()
	w.rig.cam.free()
	w.rig.free()
	w.bblocks.free()
	for n in [w.sun, w.fx_root, w.bolt_fx, w.hand_aim]:
		n.free()
	w.free()
	_restore(keep, null)


# 지하철: 판 밖으로 날아가는 동안에도 카메라가 역의 벽 안에. 다른 맵·방 밖은 그대로
func test_station_walls() -> void:
	var keep := _keep()
	var K: Dictionary = load("res://world/subway_config.gd").CITY
	var shown := _scene({})
	for sub in [true, false]:
		if sub:
			Store.state["sub"] = {}
		else:
			Store.state.erase("sub")
		var rig = CamRig.new()
		PlayerInput.yaw = PI / 2.0 # +y 를 봄 → 카메라는 −y 쪽
		var low := 0.0
		for i in 100:
			shown[1] = Vector3(5.5, 1.0 - i * 0.1, 3.0) # 판 밖 9칸 (벽 너머) 까지
			rig.place(DT, shown, _air)
			low = minf(low, rig.eye.y)
		if sub:
			check(low > -float(K.end) and low < -float(K.end) + 1.0, "벽 바로 안 %.2f" % low)
		else:
			check(low < -float(K.end) - 1.0, "벽이 없는 맵 %.2f" % low)
		rig.cam.free()
		rig.free()
	_restore(keep, null)


# 판 끝 단계 시각은 재연 가상 시계를 따름
func test_victory_uses_replay_clock() -> void:
	var keep := _keep()
	var rig = CamRig.new()
	_scene({2: Vector3(3, 3, 0)})
	Net.virt = 50000.0
	rig.update_victory()
	Store.state.merge({"phase": "over", "round": {"n": 1, "winnerIds": [1]}}, true)
	Net.virt = 50100.0
	rig.update_victory()
	check(rig.over_at == 50100.0, "끝난 시각 %s" % [rig.over_at])
	Store.state["match"] = {"stage": "show", "winner": 1, "winnerTeam": null}
	Net.virt = 50200.0
	View.time_scale = 0.3
	rig.update_victory()
	check(rig._stage_at == 50200.0 and View.victory_stage == "slow", "단계 시각 %s · %s" % [rig._stage_at, View.victory_stage])
	_restore(keep, rig)


# 구경하던 사람이 마지막 KO 로 지면 카메라가 판 전체 보기 자리로 뛰었다가 오던 것 (역 벽 속을 지남) → 보던 자리에서 날아감
func test_closeup_flies_from_last_shot() -> void:
	var keep := _keep()
	View.settings.reducedMotion = false
	View.settings.lowGfx = false
	var shown := _scene({2: Vector3(4, 4, 0), 3: Vector3(8, 8, 0)})
	Store._players_by_id[1].alive = false
	shown.erase(1)
	View.spectate_target = 2
	var rig = CamRig.new()
	root().add_child(rig)
	for i in 30:
		rig.place(DT, shown, _air)
	var was := Vector3(rig.eye.x, rig.eye.y, rig.eye.z)
	Store._players_by_id[2].alive = false
	shown.erase(2)
	View.spectate_target = null
	View.victory_stage = "closeup"
	View.victory_id = 3
	rig.place(DT, shown, _air)
	var now := Vector3(rig.eye.x, rig.eye.y, rig.eye.z)
	check(now.distance_to(was) < 1.0, "한 프레임에 %.2f칸" % now.distance_to(was))
	_restore(keep, rig)
