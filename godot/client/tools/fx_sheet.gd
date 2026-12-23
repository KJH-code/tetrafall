# 타격·KO·카드 효과 견본 (F1): 서버 없이 옥상 판에 가짜 스냅샷·이벤트를 정해진 시각에 넣고, 정해진 시각에 찍음 (찍을 때마다 같은 때 — 가상 시계 + 고정 프레임).
#   xvfb-run -a godot --path godot/client --audio-driver Dummy --rendering-driver opengl3 --resolution 1280x720 --fixed-fps 60 -s res://tools/fx_sheet.gd -- --out <폴더> [--what launch,crit] [--low] [--reduced]
# --what (쉼표로 여럿, 기본 jab,launch,crit,rail,fall,crush):
#   jab 잔타 · launch 날리기 연속 (0·50·150·250·400ms + 착지) · crit 치명 · rail 난간 파괴 · fall 낙사 (비명 글자 → 별 반짝) · crush 깔림
#   fight8 8명 난투 · quiet 아무도 안 때리는 판 · cards 카드·옥상 이벤트 (방귀·쿵·오리·냄비·바꿔치기·볼링·붕괴)
# 파일: <장면>-<ms>.png. 끝 줄 '화풍 사진: …', 스크립트 오류가 있으면 종료 코드 1
extends "res://tools/roof_shot.gd"

const FRAME := 1000.0 / 60.0
const N := 12
const PRE := 500.0 # 이벤트 전에 자세가 자리 잡는 시간 (ms)
const G := 18.0 # 견본 포물선 중력

var clock := {"ms": 0.0}
var warm := false
var reduced := false


func _init() -> void:
	what = ["jab", "launch", "crit", "rail", "fall", "crush"]
	reduced = OS.get_cmdline_user_args().has("--reduced")


func _start() -> void:
	warm = true
	clock.ms = Time.get_ticks_msec() + 1000.0 # 느린 기계에서도 시각이 뒤로 가지 않게
	var net = load("res://core/net.gd")
	net.virt = clock.ms
	view.settings["reducedMotion"] = reduced
	load("res://chars/ext_motion.gd").clock = func(): return clock.ms / 1000.0
	load("res://fx/effects.gd").time_src = func(): return clock.ms
	load("res://world/body_fx.gd").clock = func(): return clock.ms
	_fx().rig = null # 그림이 견본 카메라를 보게


func _finalize() -> void: # 스크립트가 내려가기 전에 가짜 시계를 떼어 둠 (안 떼면 끝날 때 죽음)
	load("res://core/net.gd").virt = null
	load("res://chars/ext_motion.gd").clock = Callable()
	load("res://fx/effects.gd").time_src = null
	load("res://world/body_fx.gd").clock = Callable()


func _fx() -> Node:
	return root.get_tree().get_first_node_in_group("fx")


func _tick() -> void:
	clock.ms += FRAME
	load("res://core/net.gd").virt = clock.ms
	cam.make_current()
	await process_frame


func _feed(players: Array, roof: Dictionary, stack: Dictionary, events: Array) -> void:
	var h := int(C.GRID_H)
	var g := PackedByteArray()
	g.resize(N * N * h)
	for i in RV.cells_of(roof, Vector3i(N, N, h)):
		g[i] = Cells.TERRAIN
	for s in stack:
		for c in stack[s]:
			g[(int(c[2]) * N + int(c[1])) * N + int(c[0])] = int(SHAPE_V.get(s, Cells.TERRAIN))
	ver += 1
	store.my_id = 1
	store._on_state({"phase": "playing", "mode": "survival", "comic": true, "time": clock.ms, "recvAt": clock.ms, "gridVersion": ver, "grid": Array(g), "roof": roof,
		"field": {"w": N, "d": N, "h": h}, "map": {"id": map_id, "choice": map_id}, "players": players, "pieces": [], "items": [], "events": events,
		"lava": {"active": false, "z": C.LAVA_START_Z}, "round": {"n": 1, "winnerId": null}})


# who(t) = 그때 사람들 · evs = [[ms, 이벤트], …] · shots = 찍을 ms. roof 는 Callable(t) 또는 표
func _play(name: String, who: Callable, evs: Array, shots: Array, roof = null, stack := {}) -> void:
	if not warm:
		await _roof(N, fake_roof(N), who.call(-PRE), [], {})
		_start()
	var t := -PRE
	var left := evs.duplicate()
	var next: Array = shots.duplicate()
	var f := 0
	while not next.is_empty():
		var due := left.filter(func(x): return x[0] <= t + 0.01)
		if f % 2 == 0 or not due.is_empty():
			left = left.filter(func(x): return x[0] > t + 0.01)
			_feed(who.call(t), roof.call(t) if roof is Callable else (roof if roof != null else fake_roof(N)), stack, due.map(func(x): return x[1]))
		await _tick()
		if t + 0.01 >= next[0]:
			await RenderingServer.frame_post_draw
			var file := "%s-%d.png" % [name, next[0]]
			root.get_texture().get_image().save_png(out_dir.path_join(file))
			saved += 1
			print("효과 사진 %s %s 글자 %d" % [file, _fx().effects.stats(), _fx().text.alive()])
			next.pop_front()
		t += FRAME
		f += 1
	_fx().effects.clear()
	_fx().text.clear()


# 날아가는 자리: 멈칫 stop ms 뒤 포물선
static func _arc(p: Vector3, v: Vector3, t: float, stop: float) -> Vector3:
	var s := maxf(0.0, t - stop) / 1000.0
	var end := 2.0 * v.z / G
	var k := minf(s, end)
	return p + Vector3(v.x * k, v.y * k, maxf(0.0, v.z * k - G * k * k / 2.0)) + Vector3(v.x, v.y, 0) * 0.25 * (1.0 - exp(-maxf(0.0, s - end) * 4.0))


func _duo(t: float, v: Vector3, stop: float, dmg := 124.0) -> Array:
	var p := _arc(Vector3(6.4, 6.0, 0), v if t >= 0 else Vector3.ZERO, t, stop)
	return [_man(1, "ninja", 5.2, 5.9, 0.08, {"damage": 37.0, "name": "봇 0"}),
		_man(2, "tank", p.x, p.y, PI, {"z": p.z, "damage": dmg, "stunned": t >= 0 and t < 1300.0, "name": "봇 단무지"}),
		_man(3, "ninja", 3.4, 9.0, -0.6, {"damage": 12.0, "name": "봇 두부"}), _man(4, "tank", 9.2, 8.8, -2.4, {"damage": 68.0, "name": "봇 만두"})]


func _hit_evs(name: String, n: int, launch: bool, crit: bool, v := Vector3.ZERO) -> Array:
	var out := [[-70.0, {"type": "attack", "who": 1, "char": "ninja", "n": n, "air": false, "name": name, "windup": 70.0, "finish": launch}], [0.0, {"type": "swing", "who": 1, "kind": "push", "char": "ninja", "n": n}]]
	if launch:
		out.append([0.0, {"type": "launch", "who": 2, "by": 1, "power": v.length(), "dx": v.normalized().x, "dy": v.normalized().y}])
	out.append([0.0, {"type": "hit", "kind": "push", "by": 1, "target": 2, "ok": true, "crit": crit, "n": n, "air": false, "finish": launch}])
	return out


func _side() -> void: # 기준 그림 look-fight.jpg 와 같은 눈높이·거리
	_aim(Vector3(6.0, 1.7, 1.45), Vector3(6.5, 6.4, 1.35), 52.0)


func _do_jab() -> void:
	_side()
	await _play("jab", func(t): return _duo(t, Vector3(0.7, 0, 1.0), 60.0, 12.0), _hit_evs("찌르기", 1, false, false), [17, 67])


func _do_launch() -> void:
	_side()
	var v := Vector3(5.5, 0.6, 7.0)
	await _play("launch", func(t): return _duo(t, v, 150.0), _hit_evs("반대 찌르기", 2, true, false, v), [0, 50, 150, 250, 400, 1000])


func _do_crit() -> void:
	_side()
	var v := Vector3(8.0, 1.0, 9.0)
	await _play("crit", func(t): return _duo(t, v, 225.0), _hit_evs("앞차기", 3, true, true, v), [50, 300])


func _do_rail() -> void:
	_aim(Vector3(7.6, 5.6, 1.9), Vector3(9.0, 12.0, 1.2), 62.0)
	var i := RV.rail_index(9, N - 1, N, N)
	var men := func(t: float) -> Array:
		var s := t / 1000.0
		return [_man(1, "ninja", 7.0, 8.8, 0.7, {"name": "봇 0"}), _man(2, "tank", 9.0 + 0.6 * s, 10.7 + 7.0 * maxf(s, -0.35), -1.7, {"z": maxf(-6.0, 1.0 + 1.5 * s - 9.0 * s * s if s > 0 else 1.0), "stunned": true, "damage": 132.0, "name": "봇 단무지"})]
	await _play("rail", men, [[-340.0, {"type": "launch", "who": 2, "by": 1, "power": 9.0, "dx": 0.1, "dy": 1.0}], [0.0, {"type": "railBreak", "x": 9, "y": N - 1, "who": 2, "dx": 0.1, "dy": 1.0}]], [50, 200], func(t): return fake_roof(N, {i: "0"} if t >= 0 else {}))


func _do_fall() -> void:
	_aim(Vector3(6.2, 4.4, 2.2), Vector3(6.0, 13.0, 0.8), 62.0)
	var men := func(t: float) -> Array:
		return [_man(1, "ninja", 6.6, 8.6, 1.4, {"name": "봇 0"}), _man(2, "tank", 6.0, 12.6, -1.6, {"z": -1.2, "alive": t < 0, "stunned": true, "damage": 132.0, "name": "봇 단무지"})]
	await _play("fall", men, [[-300.0, {"type": "launch", "who": 2, "by": 1, "power": 9.0, "dx": 0.0, "dy": 1.0}], [0.0, {"type": "death", "who": 2, "by": 1, "cause": "fall", "x": 6.0, "y": 12.6, "z": -2.0, "out": {"x": 0, "y": 1}}]], [100, 500, 1180])


func _do_crush() -> void:
	_side()
	var men := func(t: float) -> Array:
		return [_man(1, "ninja", 5.0, 6.4, 0.1, {"name": "봇 0"}), _man(2, "tank", 6.5, 6.5, PI, {"alive": t < 0, "damage": 60.0, "name": "봇 단무지"})]
	await _play("crush", men, [[0.0, {"type": "land", "cells": [[6, 6, 0], [7, 6, 0], [6, 7, 0], [7, 7, 0]], "id": 1}], [0.0, {"type": "death", "who": 2, "by": 1, "cause": "crush", "x": 6.5, "y": 6.5, "z": 0.0}]], [50, 200])


func _crowd(t: float) -> Array:
	var out := []
	var at := [[4.0, 4.6, 0.3], [5.4, 4.9, 3.4], [8.6, 4.6, 2.6], [7.2, 5.1, -0.3], [2.6, 7.2, 0.2], [4.0, 7.5, 3.3], [9.4, 7.6, 3.0], [8.0, 7.9, -0.1]]
	for i in 8:
		var a: Array = at[i]
		out.append(_man(i + 1, "tank" if i % 2 else "ninja", a[0], a[1], a[2], {"damage": 20.0 * i, "stunned": t >= 0 and i in [1, 3, 5], "name": "봇 %d" % i}))
	return out


func _do_fight8() -> void:
	_aim(Vector3(6.0, -0.6, 4.6), Vector3(6.0, 6.4, 0.6), 58.0)
	var evs := []
	for q in [[1, 2, true, 0.0], [3, 4, false, 0.0], [5, 6, true, 20.0], [7, 8, false, 30.0]]:
		if q[2]:
			evs.append([q[3], {"type": "launch", "who": q[1], "by": q[0], "power": 7.0, "dx": 1.0, "dy": 0.1}])
		evs.append([q[3], {"type": "hit", "kind": "push", "by": q[0], "target": q[1], "ok": true, "finish": q[2]}])
	await _play("fight8", _crowd, evs, [50, 120])


func _do_quiet() -> void: # 앞 장면의 먼지가 안 섞이게 따로 찍는 게 좋음 (--what quiet)
	_aim(Vector3(6.0, -0.6, 4.6), Vector3(6.0, 6.4, 0.6), 58.0)
	await _play("quiet", func(_t): return _crowd(-1.0), [], [0])
	var add := additive(root)
	print("효과 사진 조용한 판: 보이는 가산 재질 %d개 %s" % [add.size(), add])
	if not add.is_empty():
		push_error("아무도 안 때리는데 가산 재질이 보임")


# 보이는 노드의 재질 중 빛을 더하는 (가산) 것: 노드 이름 목록
static func additive(top: Node) -> Array:
	var out := []
	var stack: Array[Node] = [top]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if (n is Node3D or n is CanvasItem or n is CanvasLayer) and not n.visible:
			continue
		stack.append_array(n.get_children())
		var mats := []
		if n is MultiMeshInstance3D and n.multimesh != null and n.multimesh.visible_instance_count == 0:
			continue # 켜져 있어도 그릴 것이 없음
		if n is CanvasItem:
			mats.append((n as CanvasItem).material)
		elif n is GeometryInstance3D:
			mats.append_array([n.material_override, n.material_overlay])
			var mesh: Mesh = n.mesh if n is MeshInstance3D else (n.multimesh.mesh if n is MultiMeshInstance3D and n.multimesh != null else null)
			for i in (mesh.get_surface_count() if mesh != null else 0):
				mats.append(mesh.surface_get_material(i))
				if n is MeshInstance3D:
					mats.append(n.get_surface_override_material(i))
		for m in mats:
			while m != null:
				if (m is BaseMaterial3D and m.blend_mode == BaseMaterial3D.BLEND_MODE_ADD) or (m is CanvasItemMaterial and m.blend_mode == CanvasItemMaterial.BLEND_MODE_ADD) or (m is ShaderMaterial and m.shader != null and m.shader.code.contains("blend_add")):
					out.append(str(n.name))
				m = m.next_pass if m is Material else null
	return out


func _do_cards() -> void:
	_side()
	var men := func(_t): return [_man(1, "ninja", 5.2, 6.0, 0.08, {"name": "봇 0"}), _man(2, "tank", 6.9, 6.2, PI, {"name": "봇 단무지"})]
	var list := {"fart": [{"type": "fart", "who": 1, "x": 4.6, "y": 6.0, "z": 0.0, "r": 1.4}], "stomp": [{"type": "stomp", "who": 1, "x": 5.2, "y": 6.0, "z": 0.0, "r": 2.0}],
		"duck": [{"type": "cardUse", "who": 1, "card": "duck", "x": 5.2, "y": 6.0, "z": 0.2}], "pot": [{"type": "cardUse", "who": 1, "card": "pot", "x": 5.2, "y": 6.0, "z": 0.0}],
		"swap": [{"type": "cardUse", "who": 1, "card": "swap", "with": 2, "x": 5.2, "y": 6.0, "z": 0.0}], "bowl": [{"type": "bowl", "who": 1, "target": 2, "by": 1}],
		"echo": [{"type": "echo", "who": 1, "x": 5.2, "y": 6.0, "z": 0.0, "yaw": 0.1, "n": 1, "air": false}], "crumble": [{"type": "crumble", "ring": 0}]}
	for k in list:
		if k == "crumble":
			_aim(Vector3(6.0, -4.0, 6.5), Vector3(6.0, 5.4, -0.4), 58.0)
		await _play("card-" + k, men, list[k].map(func(e): return [0.0, e]), [120])
