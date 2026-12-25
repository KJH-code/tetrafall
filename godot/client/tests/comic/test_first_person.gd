# 1인칭 팔 (chars/viewmodel.gd): 맞거나 나는 동안 화면을 얼마나 덮나. 팔 조각의 삼각형을 화면 눈금에 찍어 셈 (화면 없이도 됨)
extends RefCounted

const C := preload("res://core/config.gd")
const CM := preload("res://chars/cast_moves.gd")
const Launch := preload("res://chars/launch_pose.gd")
const VM := preload("res://chars/viewmodel.gd")

const GRID := Vector2i(96, 54)
const COVER_MAX := 0.35 # 화면의 이만큼까지
const MOVE_MAX := 0.4 # 휘두르는 순간
const AIM_MAX := 0.25 # 차는 다리가 조준점 둘레를 가리는 비율

var errors: Array = []


func check(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


# 화면에 보이는 팔·다리 조각이 덮는 눈금의 비율
static func cover(vm) -> float:
	var on := mask(vm)
	return float(on.count(1)) / on.size()


# 조준점 둘레 (화면 높이의 1/18) 가 덮인 비율
static func aim(vm) -> float:
	var on := mask(vm)
	var n := 0
	for y in range(GRID.y / 2 - 3, GRID.y / 2 + 3):
		for x in range(GRID.x / 2 - 3, GRID.x / 2 + 3):
			n += on[y * GRID.x + x]
	return n / 36.0


static func mask(vm) -> PackedByteArray:
	var on := PackedByteArray()
	on.resize(GRID.x * GRID.y)
	var f := 1.0 / tan(deg_to_rad(vm.cam.fov) / 2.0)
	var half := Vector2(GRID) / 2.0
	for mi: MeshInstance3D in vm.twin.find_children("*", "MeshInstance3D", true, false):
		if mi.layers == 0 or mi.mesh == null:
			continue
		var xf := Transform3D.IDENTITY # 카메라 좌표 (트리 밖에서도 되게 손으로 올라감)
		var o: Node = mi
		while o != vm.cam and (o as Node3D).visible:
			xf = (o as Node3D).transform * xf
			o = o.get_parent()
		if o != vm.cam:
			continue
		var v := mi.mesh.get_faces()
		for i in range(0, v.size(), 3):
			var p := PackedVector2Array()
			for j in 3:
				var q := xf * v[i + j]
				if q.z > -float(vm.cam.near):
					q.z = -float(vm.cam.near) # 렌즈 뒤 꼭짓점은 렌즈 앞으로 (화면 끝까지 덮는 것으로 셈)
				p.append(Vector2(q.x * f / -q.z * GRID.y / GRID.x, -q.y * f / -q.z) * half + half)
			var lo := p[0].min(p[1]).min(p[2]).max(Vector2.ZERO)
			var hi := p[0].max(p[1]).max(p[2]).min(Vector2(GRID) - Vector2.ONE)
			for y in range(floori(lo.y), ceili(hi.y) + 1):
				for x in range(floori(lo.x), ceili(hi.x) + 1):
					var k := y * GRID.x + x
					if y < GRID.y and x < GRID.x and on[k] == 0 and Geometry2D.point_is_inside_triangle(Vector2(x + 0.5, y + 0.5), p[0], p[1], p[2]):
						on[k] = 1
	return on


# 맞는 자세들 → [[이름, 자세 칸], …]
static func hurt_poses(ch: String) -> Array:
	var out := []
	for d in [["앞", Vector2(-1, 0)], ["뒤", Vector2(1, 0)], ["왼쪽", Vector2(0, -1)], ["오른쪽", Vector2(0, 1)]]: # 때린 쪽
		var v: Vector2 = d[1]
		for heavy in [false, true]:
			var q := CM.base(ch).duplicate()
			Launch.impact(ch, q, v.x, v.y, heavy)
			out.append(["맞은 순간 %s%s" % [d[0], " 세게" if heavy else ""], q])
		for t in [0.0, 0.1, 0.25]:
			var q := CM.base(ch).duplicate()
			Launch.stagger(q, v.x, v.y, t, 1.4)
			out.append(["비틀 %s %.2f" % [d[0], t], q])
		for kind in 3:
			for t in [0.02, 0.1, 0.17, 0.25, 0.4, 0.55]:
				var q := CM.base(ch).duplicate()
				Launch.fly(ch, q, kind, t, v.x, v.y, 3.0 - t * 14.0, 1.0)
				out.append(["날기 %d %s %.2f" % [kind, d[0], t], q])
	for mode in ["butt", "face"]:
		for t in [0.02, 0.2, 0.6]:
			var q := CM.base(ch).duplicate()
			Launch.ground(ch, q, mode, t, 3.0)
			out.append(["착지 %s %.2f" % [mode, t], q])
	return out


func test_hurt_arms_stay_small() -> void:
	var root: Node = (Engine.get_main_loop() as SceneTree).root
	for ch in CM.BASE:
		var body = load("res://chars/chars.gd").make_body(ch, Color(0.9, 0.3, 0.3))
		root.add_child(body)
		var vm = VM.new()
		root.add_child(vm)
		if vm.cam == null: # 러너가 트리 준비 전에 돌림
			vm._ready()
		body.cur_act = null
		body.cq = CM.base(ch).duplicate()
		vm._sync(body)
		vm._follow(1.0)
		var worst := ["", 0.0]
		var rest := cover(vm)
		check(rest > 0.02 and rest < COVER_MAX, "%s 가만히: 팔이 보임 %.0f%%" % [ch, rest * 100.0])
		var sum := 0.0
		var list := hurt_poses(ch)
		for e in list:
			body.cq = e[1]
			body.cfly = {"t": 0.3, "mode": "fly", "kind": 0} if str(e[0]).begins_with("날기") or str(e[0]).begins_with("착지") else null
			body.cstun_t = 0.1 if body.cfly != null else 0.0 # 가볍게 맞은 것 (경직 없음) 은 3인칭 자세 그대로
			vm.hurt = 0.0
			body.ct = sum * 3.0 # 휘젓는 때를 고루
			vm._follow(0.016)
			var k := cover(vm)
			sum += k
			if k > worst[1]:
				worst = [e[0], k]
			check(k <= COVER_MAX, "%s %s: 팔이 화면의 %.0f%%" % [ch, e[0], k * 100.0])
		print("   [1인칭] %s 가만히 %.0f%% · 맞는 동안 평균 %.0f%% · 가장 큰 것 %.0f%% (%s)" % [ch, rest * 100.0, sum / list.size() * 100.0, worst[1] * 100.0, worst[0]])
		vm.free()
		body.free()


# 휘두르는 동안에도 화면을 안 덮고 (준비·타격·따라감), 때리는 순간엔 손이나 무기가 보임
func test_moves_stay_small() -> void:
	var root: Node = (Engine.get_main_loop() as SceneTree).root
	for ch in CM.BASE:
		var body = load("res://chars/chars.gd").make_body(ch, Color(0.9, 0.3, 0.3))
		root.add_child(body)
		var vm = VM.new()
		root.add_child(vm)
		if vm.cam == null:
			vm._ready()
		var worst := ["", 0.0]
		for nm in CM.MOVES[ch]:
			var m := CM.move(ch, nm)
			for ph in ["W", "S", "F"]:
				if m[ph] == null:
					continue
				var q := CM.base(ch).duplicate()
				if ph == "F":
					CM.mix(q, m.S, 1.0)
				CM.mix(q, m[ph], 1.0)
				body.cq = q
				body.cur_act = {"move": nm, "phase": "strike"}
				body.cground = not nm in ["내려 차기", "망치 내려찍기"]
				vm._sync(body)
				vm._follow(1.0)
				var k := cover(vm)
				if k > worst[1]:
					worst = [nm + " " + ph, k]
				check(k <= MOVE_MAX, "%s %s %s: 화면의 %.0f%%" % [ch, nm, ph, k * 100.0])
				if nm.ends_with("차기"): # 다리는 굵고 길어서 옆으로 비켜 참
					var a := aim(vm)
					check(a <= AIM_MAX, "%s %s %s: 다리가 조준점을 %.0f%% 가림" % [ch, nm, ph, a * 100.0])
				check(ph != "S" or k > 0.03, "%s %s 때리는 손·무기가 보임 %.0f%%" % [ch, nm, k * 100.0])
		print("   [1인칭] %s 동작 중 가장 큰 것 %.0f%% (%s)" % [ch, worst[1] * 100.0, worst[0]])
		vm.free()
		body.free()


# 타격 글자는 조준점 둘레를 비우고 (위나 옆으로) 화면 안에 남음. 멀리 있는 글자는 그대로
func test_text_leaves_aim() -> void:
	var CT := load("res://fx/comic_text.gd")
	var FXC := load("res://fx/fx_config.gd")
	var vs := Vector2(1280, 720)
	var r := vs.y * float(FXC.TEXT_FIRST.clear)
	for size in [Vector2(90, 50), Vector2(230, 150), Vector2(420, 180)]:
		for x in range(size.x / 2, vs.x - size.x / 2, 40):
			for y in range(size.y / 2, vs.y - size.y / 2, 40):
				var mid := Vector2(x, y)
				var to: Vector2 = CT.aside(mid, size, vs)
				var box := Rect2(to - size * 0.5, size)
				check(not box.intersects(Rect2(vs * 0.5 - Vector2.ONE * (r - 0.5), Vector2.ONE * (r - 0.5) * 2.0)), "%s %s 글자가 조준점을 덮음 (%s)" % [size, mid, to])
				check(Rect2(-1, -1, vs.x + 2, vs.y + 2).encloses(box), "%s %s 화면 밖 (%s)" % [size, mid, to])
	check(CT.aside(Vector2(200, 100), Vector2(230, 150), vs) == Vector2(200, 100), "안 덮으면 그대로")


# 붙들려 돌 때 눈은 작은 원만 돌고 (서버 자리의 반지름보다), 놓이면 금방 제자리. 평소엔 몸 그대로
func test_held_eye_turns_less() -> void:
	var rig = load("res://world/cam_rig.gd").new()
	var dt := 1.0 / 60.0
	check(rig.first_eye(dt, Vector3(3, 3, 0), false) == Vector3(3, 3, 0), "평소엔 몸 자리")
	var most := 0.0
	var o := Vector3(5, 5, 1)
	for i in 180:
		var a := i * dt * 9.0
		var e: Vector3 = rig.first_eye(dt, o + Vector3(cos(a), sin(a), 0) * 1.6, true)
		if i > 90:
			most = maxf(most, (e - o).length())
	check(most < 1.6 * 0.7, "도는 원 반지름 %.2f (몸 1.60)" % most)
	var back := Vector3.ZERO
	for i in 20:
		back = rig.first_eye(dt, Vector3(7, 5, 1), false)
	check(back == Vector3(7, 5, 1), "놓이면 제자리 %s" % back)
	rig.cam.free()
	rig.free()


# 1인칭: 코앞에서 맞은 몸은 테두리만 하얗고 (면은 안 덮음), 3인칭은 온몸 그대로
func test_first_person_flash() -> void:
	var B := load("res://chars/body.gd")
	var CK := load("res://chars/cast_config.gd")
	var body = load("res://chars/chars.gd").make_body("tank", Color(0.9, 0.3, 0.3))
	(Engine.get_main_loop() as SceneTree).root.add_child(body)
	for on in [true, false]:
		B.first_flash = on
		body._fx_colors({})
		var n := 0
		for dr in body.drawn:
			var m = dr.mi.material_override
			if m is ShaderMaterial and dr.has("fx_v"):
				var v = m.get_shader_parameter("flash_edge")
				n += 1 if (v if v != null else Vector2.ZERO) == (CK.HIT_WHITE_FIRST if on else Vector2.ZERO) else 0
				check((v if v != null else Vector2.ZERO) == (CK.HIT_WHITE_FIRST if on else Vector2.ZERO), "1인칭 %s: %s" % [on, v])
		check(n > 0, "번쩍이는 재질이 있음")
	B.first_flash = false
	body.free()
