# 둥근 구멍 (Y2, shaders/hole.gdshaderinc · world/cam_math.gd HOLE) 과 후반에 다가가기 (SHRINK): 전역 값, 뚫는 칸·안 뚫는 칸, 뚫리는 재질의 먹선, 남은 땅
extends RefCounted

const C := preload("res://core/config.gd")
const Cam := preload("res://world/cam_math.gd")
const CamRig := preload("res://world/cam_rig.gd")
const G3 := preload("res://shaders/g3.gd")
const PR := preload("res://core/print_config.gd")

const DT := 1.0 / 60.0

var errors: Array = []


func check(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


func test_hole_globals_match_project() -> void:
	var want := Cam.hole_globals()
	want["g3_hole"] = Vector4.ZERO
	for k in want:
		var have = ProjectSettings.get_setting("shader_globals/%s" % k, {}).get("value")
		check(typeof(have) == typeof(want[k]) and have.is_equal_approx(want[k]), "%s = %s (cam_math.gd HOLE 은 %s)" % [k, have, want[k]])
	# 렌즈 코앞을 지우는 거리는 카메라가 가장 다가왔을 때도 내 몸 앞까지만 — 몸 뒤의 칸이 비치면 안 됨
	for d in [float(Cam.TP.dist) * float(Cam.SHRINK.mine), float(C.SPECTATE_DIST) * float(Cam.SHRINK.watch), float(Cam.TP.near_ok)]:
		check(float(Cam.HOLE.near[1]) < d, "렌즈 코앞 %.1f칸 < 카메라 거리 %.2f" % [Cam.HOLE.near[1], d])


# 내 등 뒤 벽·머리 위 블록은 뚫고, 발밑·딛고 선 칸·내 앞의 벽·옆 벽은 그대로
func test_hole_cells() -> void:
	for yaw in [0.0, PI / 2, PI, -PI / 2]:
		var foot := Vector3(5.5, 5.5, 2.0)
		var back := Vector3i(roundi(-cos(yaw)), roundi(-sin(yaw)), 0)
		var side := Vector3i(roundi(sin(yaw)), roundi(-cos(yaw)), 0)
		var eye := foot + Vector3(0, 0, 1.6) + Cam.orbit_dir(yaw, Cam.orbit_pitch(0.0)) * float(Cam.TP.dist)
		var at := Vector3i(5, 5, 2)
		for z in 3:
			check(Cam.hole_front(at + back + Vector3i(0, 0, z), foot, eye) > 0.9, "등 뒤 %d층" % z)
			check(Cam.hole_front(at + back * 2 + side + Vector3i(0, 0, z), foot, eye) > 0.9, "등 뒤 비스듬히 %d층" % z)
			check(Cam.hole_front(at - back + Vector3i(0, 0, z), foot, eye) < 0.5 or z == 2, "내 앞 %d층" % z)
		for c in [at - Vector3i(0, 0, 1), at + back - Vector3i(0, 0, 1), at + side, at - back]:
			check(Cam.hole_front(c, foot, eye) == 0.0, "안 뚫는 칸 %s" % [c - at])
		check(Cam.hole_front(at + Vector3i(0, 0, 4), foot, eye) > 0.9, "머리 위 블록")
	var fall := Cam.hole_front(Vector3i(5, 5, -1), Vector3(5.5, 5.5, -4.0), Vector3(1, 5.5, 3))
	check(fall == 0.0, "떨어지는 동안에도 판 바닥은 안 뚫음")


# 블록·맵 재질의 먹선은 면과 같이 빠지는 사본, 사람 먹선은 그대로. 같은 굵기면 하나를 나눠 씀
func test_hole_inks() -> void:
	if not G3.outline_on:
		return
	var a := G3.print_piece_material({"ink": PR.INK_PX.stack})
	var b := G3.print_piece_material({"ink": PR.INK_PX.stack})
	var map := G3.toon_material(Color.WHITE, {"dot_world": true, "ink": PR.INK_PX.stack})
	var man := G3.toon_material(Color.WHITE, {"ink": PR.INK_PX.stack})
	check(a.next_pass == b.next_pass and int(a.next_pass.get_shader_parameter("hole")) == 1, "블록 먹선은 칸마다")
	check(int(map.next_pass.get_shader_parameter("hole")) == 2 and map.get_shader_parameter("holed") == true, "맵 먹선은 화소마다")
	check(man.next_pass == G3.shared_ink(PR.INK_PX.stack) and man.next_pass.get_shader_parameter("hole") == null and man.get_shader_parameter("holed") == false, "사람·물건은 안 뚫림")
	check(G3.OUTLINE.code.contains("hole_entry(v_hp"), "맵 먹선은 뚫린 앞면의 자리로 봄 (까만 속이 안 남게)")
	check(a.next_pass.shader == G3.OUTLINE and map.next_pass.shader == G3.OUTLINE, "셰이더는 하나 그대로")
	G3.set_holed(man)
	check(man.get_shader_parameter("holed") == true and man.next_pass == map.next_pass, "나중에 켜도 같은 먹선")


# 구멍은 3인칭·구경 몸에만 열리고 (금방), 없으면 닫힘
func test_hole_opens_and_closes() -> void:
	var rig = CamRig.new()
	rig.hole_to(DT, Vector3(3, 4, 1))
	check(rig.hole_k > 0.0 and rig.hole_k < 1.0, "서서히 %.2f" % rig.hole_k)
	for i in 20:
		rig.hole_to(DT, Vector3(3, 4, 1))
	check(rig.hole_k == 1.0 and rig._hole_was.is_equal_approx(Vector4(3, 1.0 + float(Cam.HOLE.mid), -4, 1)), "다 열림 %s" % rig._hole_was)
	for i in 20:
		rig.hole_to(DT, null)
	check(rig.hole == null and rig._hole_was == Vector4.ZERO, "닫힘")
	rig.cam.free()
	rig.free()


class Quiet extends "res://world/world.gd": # 메뉴·대기실에서 숨어 있는 판 노드
	func _asleep(_hide: bool, _dt: float) -> bool:
		return true

	func _no_sched() -> bool:
		return true


# 구멍은 셰이더 전역 값이라 안 닫으면 메뉴 무대의 상자·난간이 뚫려 보임: 방을 나가거나 판이 끝나 대기실로 가면 0
func test_hole_closes_outside_a_round() -> void:
	var keep := Store.state
	var w = Quiet.new()
	w.rig = CamRig.new()
	for st in [{}, {"phase": "lobby", "field": {"w": 14, "d": 14}}]:
		w.rig.hole_to(1.0, Vector3(3, 4, 1))
		Store.state = {"phase": "playing", "field": {"w": 14, "d": 14}}
		w._process(DT)
		check(w.rig._hole_was.w == 1.0, "판 중에는 그대로")
		Store.state = st
		w._process(DT)
		check(w.rig._hole_was == Vector4.ZERO and w.rig.hole_k == 0.0, "%s: 구멍 값 0 (%s)" % ["대기실" if st.has("phase") else "방 밖", w.rig._hole_was])
	Store.state = keep
	w.rig.cam.free()
	for p in w.get_property_list():
		var n = w.get(p.name) if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE else null
		if n is Node and is_instance_valid(n) and n.get_parent() == null and n != w:
			n.free()
	w.free()


# 마지막 KO 느린 장면: 카메라가 승자를 잡으면 구멍도 승자 자리에 바로 열리고, 클로즈업으로 넘어가면 닫힘
func test_hole_follows_the_winner_in_slow_motion() -> void:
	var keep := [Store.state, Store._players_by_id, Store.my_id, View.victory_stage, View.victory_id, View.time_scale, View.settings.duplicate(), View.spectate_target]
	View.settings.third = true
	View.settings.reducedMotion = false
	View.settings.lowGfx = false
	var ps := [{"id": 1, "alive": false, "team": null, "yaw": 0.0, "damage": 0.0}, {"id": 2, "alive": true, "team": null, "yaw": 1.2, "damage": 0.0}]
	var shown := {1: Vector3(3.5, 3.5, 0), 2: Vector3(9.5, 8.5, 0)}
	Store.my_id = 1
	Store._players_by_id = {1: ps[0], 2: ps[1]}
	View.spectate_target = null
	var rig = CamRig.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(rig)
	var none := func(_x: float, _y: float, z: float) -> bool: return z < 0.0
	Store.state = {"phase": "over", "players": ps, "pieces": [], "field": {"w": 14, "d": 14}, "round": {"winnerIds": [2]}, "match": {"stage": "show", "winner": null, "winnerTeam": null}}
	View.victory_id = 2
	View.victory_stage = "slow"
	View.time_scale = 0.25
	rig.place(DT * 0.25, shown, none)
	var s: Vector3 = shown[2]
	check(rig._slow_at != null and rig._hole_was.is_equal_approx(Vector4(s.x, s.z + float(Cam.HOLE.mid), -s.y, 1.0)), "승자 자리에 바로 %s" % rig._hole_was)
	View.time_scale = 1.0
	View.victory_stage = "closeup"
	for i in 20:
		rig.place(DT, shown, none)
	check(rig._hole_was == Vector4.ZERO, "클로즈업에서는 닫힘 %s" % rig._hole_was)
	if rig.cam.get_parent() == null:
		rig.cam.free()
	rig.free()
	Store.state = keep[0]
	Store._players_by_id = keep[1]
	Store.my_id = keep[2]
	View.victory_stage = keep[3]
	View.victory_id = keep[4]
	View.time_scale = keep[5]
	View.settings = keep[6]
	View.spectate_target = keep[7]


# 남은 땅이 8칸 아래로 줄면 천천히 다가가고, 새 판이면 바로 처음 거리. 전체 보기는 남은 땅 크기로
func test_shrink() -> void:
	var none := func(_x: float, _y: float, _z: float) -> bool: return false
	check(Cam.land_side({}, 16, 16, none) == 16.0 and Cam.land_side({"roof": {"edge": 5}}, 16, 16, none) == 6.0, "무너진 줄을 뺀 폭")
	var hill := func(x: float, y: float, z: float) -> bool: return z < 1.0 or (z < 3.0 and x > 5.0 and x < 11.0 and y > 5.0 and y < 11.0) or x < 1.0
	check(Cam.land_side({"site": {"z": -1.0}, "roof": {"edge": 0}}, 16, 16, hill) == 16.0, "시멘트 전")
	check(is_equal_approx(Cam.land_side({"site": {"z": 1.6}, "roof": {"edge": 0}}, 16, 16, hill), 6.0), "시멘트 위로 나온 꼭대기만 (바깥 벽은 뺌)")
	check(Cam.shrink_of(16.0) == 0.0 and Cam.shrink_of(8.0) == 0.0 and Cam.shrink_of(4.0) == 1.0, "8칸부터")
	var rig = CamRig.new()
	var st := {"roof": {"edge": 0}}
	rig.near_to(DT, st, 16, 16, none)
	check(rig.near_k == 0.0 and absf(rig.over_k - Cam.overview_scale(16, 10)) < 1e-6, "처음은 예전 거리 (%.2f)" % rig.over_k)
	st = {"roof": {"edge": 6}}
	var last := 0.0
	for i in 600:
		rig.near_to(DT, st, 16, 16, none)
		check(rig.near_k >= last and rig.near_k - last < 0.02, "천천히")
		last = rig.near_k
	check(last > 0.95 and rig.over_k < 0.65, "다 다가감 %.2f · 전체 보기 %.2f" % [last, rig.over_k])
	rig.near_to(DT, {"roof": {"edge": 0}}, 16, 16, none)
	check(rig.near_k == 0.0 and rig.over_k > 1.5, "새 판이면 바로 처음 거리")
	rig.cam.free()
	rig.free()
