# 3인칭 카메라 (N1, world/cam_math.gd TP · cam_rig.gd third_person), 구경 카메라 (C2, world/spec_cam.gd), 매치 판 끝 카메라 (world/victory.gd), 시점 설정 옮기기 (core/view.gd)
extends RefCounted

const C := preload("res://core/config.gd")
const Cam := preload("res://world/cam_math.gd")
const CamRig := preload("res://world/cam_rig.gd")
const Sim := preload("res://core/sim_move.gd")
const Vic := preload("res://world/victory.gd")
const RoofView := preload("res://world/roof_view.gd")
const ViewScript := preload("res://core/view.gd")

const N := 14
const H := 16
const DT := 1.0 / 60.0

var errors: Array = []


func check(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


static func root() -> Node:
	return (Engine.get_main_loop() as SceneTree).root


# 옥상 비슷한 판: 난간 두 칸 (가운데 두 칸 구멍), 계단실 2×2×2 + 디딤돌, 실외기, 쌓인 블록 (높이 1~4)
static func _roof() -> Dictionary:
	var f := Sim.Field.new()
	f.w = N
	f.d = N
	f.h = H
	f.grid.resize(N * N * H)
	var props: Array = [] # 그 옆에서 볼 칸들
	var rails := ""
	var ring: Array = []
	for i in N - 1:
		ring.append(Vector2i(i, 0))
	for i in N - 1:
		ring.append(Vector2i(N - 1, i))
	for i in N - 1:
		ring.append(Vector2i(N - 1 - i, N - 1))
	for i in N - 1:
		ring.append(Vector2i(0, N - 1 - i))
	for c in ring:
		var gap: bool = (c.x in [N / 2 - 1, N / 2]) or (c.y in [N / 2 - 1, N / 2])
		rails += "0" if gap else ("2" if (c.x + c.y) % 5 == 0 else "1")
		if not gap:
			_fill(f, c.x, c.y, 2)
			props.append(c)
	for c in [[3, 3, 2], [4, 3, 2], [3, 4, 2], [4, 4, 2], [5, 3, 1], [9, 4, 1], [10, 4, 1], [9, 9, 4], [10, 9, 3], [9, 10, 2], [4, 9, 1], [4, 10, 2], [5, 10, 3], [11, 7, 1], [7, 11, 2]]:
		_fill(f, c[0], c[1], c[2])
		props.append(Vector2i(c[0], c[1]))
	return {"f": f, "rails": rails, "props": props}


static func _fill(f: Sim.Field, x: int, y: int, h: int) -> void:
	for z in h:
		f.grid[(z * f.d + y) * f.w + x] = 1


static func _roof_view() -> Node3D:
	var v = RoofView.new()
	v._ready() # 장면 트리 밖이라 손으로 (안 하면 자식이 안 붙어 새어 나감)
	return v


# 난간·계단실·쌓인 블록 바로 옆 200자리: 걸으며 도는 동안 카메라가 단단한 칸 안에 안 들어가고 한 프레임에 0.6칸 넘게 안 튐
func test_cam_third_beside_walls() -> void:
	var m := _roof()
	var f: Sim.Field = m.f
	var solid := func(x: float, y: float, z: float) -> bool: return f.solid(floori(x), floori(y), floori(z))
	var wires := Cam.wire_cells(m.rails, N, N)
	check(wires.size() == m.rails.length() - m.rails.count("0") and wires.has(Vector3i(0, 0, 1)) and wires.has(Vector3i(0, 1, 1)) and not wires.has(Vector3i(N / 2, 0, 1)), "철망 칸 %d" % wires.size())
	for c in wires:
		check(f.solid(c.x, c.y, 0) and f.solid(c.x, c.y, 1), "철망 자리 %s" % c)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var rig = CamRig.new()
	rig.map_view = _roof_view() # 철망 칸은 맵 뷰가 줌
	var st := {"field": {"w": N, "d": N}, "roof": {"rails": m.rails}}
	var spots := 0
	var inside := 0
	var worst := 0.0
	var over := 0
	var frames := 0
	var near := 0
	while spots < 200:
		var c: Vector2i = m.props[rng.randi() % m.props.size()]
		var side: Vector2i = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)][rng.randi() % 4]
		var at := c + side
		if at.x < 0 or at.y < 0 or at.x >= N or at.y >= N or f.solid(at.x, at.y, 0):
			continue
		spots += 1
		var b := Sim.Body.new()
		b.x = at.x + 0.5 - side.x * 0.19 # 벽에 붙어 섬
		b.y = at.y + 0.5 - side.y * 0.19
		var yaw := rng.randf() * TAU
		var turn := rng.randf_range(-2.2, 2.2)
		var pitch := rng.randf_range(-0.6, 0.35)
		var go := {"fwd": rng.randi_range(-1, 1), "strafe": rng.randi_range(-1, 1), "jump": rng.randf() < 0.2, "yaw": yaw, "acts": []}
		rig.third_reset()
		var last = null
		for i in 50:
			yaw += turn * DT
			go.yaw = yaw
			Sim.step(b, go, DT * 1000.0, f)
			if b.z < -0.5:
				break # 구멍으로 떨어짐
			var look := {}
			rig.third_person(DT, b.pos(), yaw, pitch, Cam.blocker(solid, {}, rig.wires(st)), look)
			var e := Vector3(rig.eye.x, rig.eye.y, rig.eye.z)
			frames += 1
			near += 1 if rig.tp_dist < float(Cam.TP.dist) - 0.3 else 0
			if f.solid(floori(e.x), floori(e.y), floori(e.z)) and not wires.has(Vector3i(floori(e.x), floori(e.y), floori(e.z))):
				inside += 1
			if last != null:
				var d: float = e.distance_to(last)
				worst = maxf(worst, d)
				over += 1 if d > 0.6 else 0
			last = e
	print("   [카메라] 200자리 %d프레임: 칸 속 %d · 가장 큰 한 프레임 %.2f칸 · 0.6 넘음 %d · 당겨진 프레임 %d%%" % [frames, inside, worst, over, near * 100 / frames])
	check(inside == 0, "칸 속에 들어간 프레임 %d" % inside)
	check(over == 0, "0.6칸 넘게 튄 프레임 %d (최대 %.2f)" % [over, worst])
	rig.map_view.free()
	rig.cam.free()
	rig.free()


# 비치는 칸 = 지금 맵 뷰가 주는 칸 (난간 철망·스크린도어·거푸집) + 두 칸 넘는 건축가 벽의 맨 윗칸. 뷰가 없는 맵이면 벽 윗칸만
class SeeThrough extends Node3D:
	func wire_cells(_st: Dictionary) -> Dictionary:
		return {Vector3i(0, 5, 2): true}


func test_see_through_cells() -> void:
	var bb := func(x: int, z: int, kind: String, group: int) -> Dictionary: return {"x": x, "y": 4, "z": z, "kind": kind, "group": group}
	var blocks := [bb.call(3, 1, "wall", 7), bb.call(3, 2, "wall", 7), bb.call(4, 1, "wall", 7), bb.call(4, 2, "wall", 7), bb.call(6, 0, "wall", 8), bb.call(8, 0, "pad", 9), bb.call(8, 1, "pad", 9)]
	var tops := Cam.wall_tops(blocks)
	check(tops == {Vector3i(3, 4, 2): true, Vector3i(4, 4, 2): true}, "벽 윗칸만 (한 칸 벽·기둥은 아님): %s" % tops)
	check(Cam.wall_tops([]).is_empty(), "벽 없음")
	var rig = CamRig.new()
	var st := {"field": {"w": N, "d": N}, "bblocks": blocks}
	check(rig.wires(st).size() == 2, "뷰가 없는 맵: 벽 윗칸만")
	rig.map_view = SeeThrough.new()
	check(rig.wires(st).size() == 3 and rig.wires(st).has(Vector3i(0, 5, 2)), "맵 뷰가 준 칸 + 벽 윗칸")
	check(rig.wires({"field": st.field, "bblocks": []}).size() == 1 and rig.wires({}).size() == 1, "벽이 없으면 맵 뷰 것만")
	check(rig.map_view.wire_cells({}).size() == 1, "맵 뷰의 사전은 안 건드림")
	var hit := Cam.blocker(func(_x, _y, _z): return true, {}, rig.wires(st))
	check(not hit.call(3.5, 4.5, 2.5) and hit.call(3.5, 4.5, 1.5) and not hit.call(0.5, 5.5, 2.5), "비치는 칸은 카메라를 안 막음, 벽 아랫칸은 막음")
	rig.map_view.free()
	rig.cam.free()
	rig.free()


# 등 뒤가 난간·벽이어도 (그 옆 200자리, 여러 각도) 카메라는 물러난 채이고, 벽에 가린 내 몸은 둥근 구멍으로 보이고, 허리는 아래 사람 칸과 카드 딱지 위
func test_cam_waist_above_plates() -> void:
	var U := load("res://ui/ui_calc.gd")
	var M := load("res://ui/match_config.gd")
	var line := 1.0
	for vp in [Vector2(1280, 720), Vector2(960, 540)]:
		for n in [2, 4, 8]:
			var L: Dictionary = U.plate_layout(n, vp)
			line = minf(line, (L.at.y - float(M.PLATE.sticker) * float(M.PLATE.sticker_up) * L.k) / vp.y)
	check(float(Cam.TP.waist[1]) < line, "허리 자리 %.3f < 딱지 위 끝 %.3f" % [Cam.TP.waist[1], line])
	var m := _roof()
	var f: Sim.Field = m.f
	var solid := func(x: float, y: float, z: float) -> bool: return f.solid(floori(x), floori(y), floori(z))
	var rig = CamRig.new()
	rig.map_view = _roof_view()
	var block := Cam.blocker(solid, {}, rig.wires({"field": {"w": N, "d": N}, "roof": {"rails": m.rails}}))
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	var spots := 0
	var drawn := 0
	var raised := 0
	var low := 0.0
	var hid := 0
	var walled := 0
	var near := 99.0
	while spots < 200:
		var c: Vector2i = m.props[rng.randi() % m.props.size()]
		var side: Vector2i = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)][rng.randi() % 4]
		var at := c + side
		if at.x < 0 or at.y < 0 or at.x >= N or at.y >= N or f.solid(at.x, at.y, 0):
			continue
		spots += 1
		var gap := rng.randf_range(-0.19, 0.9)
		var me := Vector3(at.x + 0.5 + side.x * gap, at.y + 0.5 + side.y * gap, 0.0)
		if solid.call(me.x, me.y, 0.0):
			me = Vector3(at.x + 0.5, at.y + 0.5, 0.0)
		var yaw := atan2(side.y, side.x) + rng.randf_range(-0.5, 0.5) # 벽을 등짐
		var pitch := rng.randf_range(-0.5, 0.3)
		rig.third_reset()
		var look := {}
		for i in 60:
			look = {}
			rig.third_person(DT, me, yaw, pitch, block, look)
		if rig.tp_dist < float(Cam.TP.hide): # 몸을 안 그림
			continue
		drawn += 1
		var e := Vector3(rig.eye.x, rig.eye.y, rig.eye.z)
		var y := _screen_y(e, look, me + Vector3(0, 0, float(Cam.TP.waist[0])))
		low = maxf(low, y)
		near = minf(near, rig.tp_dist)
		if rig.tp_up > 0.05:
			raised += 1
		var v := Vector3.ZERO
		for h in [0.4, 0.9, 1.4]: # 벽 뒤로 물러나도 몸은 구멍으로 보임
			v = me + Vector3(0, 0, h) - e
			hid += 1 if Cam.ray(e, v.normalized(), v.length(), Cam.unholed(block, me, e)) < v.length() - 0.05 else 0
			walled += 1 if Cam.ray(e, v.normalized(), v.length(), block) < v.length() - 0.05 else 0
	print("   [카메라] 벽을 등진 200자리: 몸이 보임 %d · 올라감 %d · 가장 낮은 허리 %.3f (칸 딱지 %.3f) · 가장 가까운 거리 %.2f · 벽에 가린 몸 %d 가운데 구멍으로도 안 보임 %d" % [drawn, raised, low, line, near, walled, hid])
	check(drawn == 200 and near >= 3.5, "본 자리 %d · 가장 가까운 거리 %.2f" % [drawn, near])
	check(low <= float(Cam.TP.waist[1]) + 0.01, "가장 낮은 허리 %.3f" % low)
	check(walled > 60 and hid == 0, "구멍으로도 안 보이는 몸 %d/%d" % [hid, walled])
	rig.map_view.free()
	rig.cam.free()
	rig.free()


# 점이 화면 위에서 몇째 비율에 있나 (0 위 · 1 아래)
static func _screen_y(e: Vector3, look: Dictionary, at: Vector3) -> float:
	var d := (Vector3(look.x, look.y, look.z) - e).normalized()
	var r := Vector3(d.y, -d.x, 0.0).normalized()
	var v := at - e
	return 9.0 if v.dot(d) < 0.05 else 0.5 - v.dot(r.cross(d)) / v.dot(d) / (2.0 * tan(deg_to_rad(C.FOV_DEFAULT * float(Cam.TP.fov_k)) / 2.0))


# 압사로 끝난 판: 블록·소품·난간에 둘러싸인 승자 200자리. 날아가는 동안에도 카메라가 칸 (떨어지는 칸·철망까지) 속에 안 들어가고, 다 와서는 승자 얼굴이 트여 있음
func test_star_camera_in_blocks() -> void:
	var keep := [Store.state, Store._players_by_id, Store.my_id, View.victory_stage, View.victory_id, View.time_scale, View.settings.duplicate()]
	View.settings.reducedMotion = false
	View.settings.lowGfx = false
	View.time_scale = 1.0
	Store.my_id = 1
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var inside := 0
	var hid := 0
	var near := 9.0
	var cover_hid := 0
	var far := 0.0
	for k in 200:
		var m := _roof()
		var f: Sim.Field = m.f
		var at := Vector2i(rng.randi_range(1, N - 2), rng.randi_range(1, N - 2))
		for z in H:
			f.grid[(z * f.d + at.y) * f.w + at.x] = 0
		var top := rng.randi_range(0, 3) # 승자가 선 높이
		_fill(f, at.x, at.y, top)
		for dx in [-1, 0, 1]:
			for dy in [-1, 0, 1]:
				if (dx != 0 or dy != 0) and rng.randf() < 0.85:
					_fill(f, at.x + dx, at.y + dy, top + rng.randi_range(1, 4))
		var cells := []
		if rng.randf() < 0.4: # 머리 위로 떨어지는 조각
			for i in 4:
				cells.append([at.x - 1 + i % 2, at.y + i / 2, top + rng.randi_range(3, 6)])
		var pieces := [{"id": 1, "cells": cells}] if not cells.is_empty() else []
		var falls := {}
		for c in cells:
			falls[Vector3i(c[0], c[1], c[2])] = true
		var solid := func(x: float, y: float, z: float) -> bool: return f.solid(floori(x), floori(y), floori(z))
		var hit := func(x: float, y: float, z: float) -> bool: return solid.call(x, y, z) or falls.has(Vector3i(floori(x), floori(y), floori(z)))
		var me := Vector3(at.x + rng.randf_range(0.31, 0.69), at.y + rng.randf_range(0.31, 0.69), top)
		var ps := [{"id": 1, "alive": k % 2 == 0, "team": null, "yaw": 0.0, "damage": 0.0}, {"id": 2, "alive": true, "team": null, "yaw": rng.randf() * TAU, "damage": 0.0}]
		var star := 1 if k % 2 == 0 else 2 # 내가 이겼거나, 져서 구경하거나
		var shown := {star: me}
		Store._players_by_id = {1: ps[0], 2: ps[1]}
		var rig = CamRig.new()
		for stage in [["playing", "play", 10], ["over", "show", 70], ["over", "cover", 70]]:
			Store.state = {"phase": stage[0], "players": ps, "pieces": pieces, "field": {"w": N, "d": N}, "roof": {"rails": m.rails}, "round": {"n": 1, "winnerIds": [star]}, "match": {"stage": stage[1], "winner": star, "winnerTeam": null}}
			for i in stage[2]:
				View.time_scale = 0.3 if stage[1] == "show" and i > 0 and i < 20 else 1.0 # 앞은 느린 화면 (서버 단계가 한 프레임 먼저 옴)
				rig.update_victory()
				rig.place(DT, shown, solid)
				if stage[0] == "over" and hit.call(rig.eye.x, rig.eye.y, rig.eye.z): # 느린 화면 동안의 내 3인칭도
					inside += 1
				if star == 2 and stage[1] == "show" and i > 0: # 내가 진 판: 느린 화면부터 끝까지 승자 곁
					far = maxf(far, (Vector3(rig.eye.x, rig.eye.y, rig.eye.z) - me).length())
			if stage[0] != "over":
				continue
			var e := Vector3(rig.eye.x, rig.eye.y, rig.eye.z)
			var face := me + Vector3(0, 0, 1.25)
			var v := e - face
			near = minf(near, v.length())
			if Cam.ray(face, v.normalized(), v.length(), hit) < v.length() - 0.05:
				if stage[1] == "show":
					hid += 1
				else:
					cover_hid += 1
		rig.cam.free()
		rig.free()
	print("   [카메라] 둘러싸인 승자 200자리: 칸 속 %d · 얼굴이 가림 %d (표지 %d) · 가장 가까운 거리 %.2f칸 · 진 사람이 볼 때 가장 먼 거리 %.2f칸" % [inside, hid, cover_hid, near, far])
	check(far <= float(load("res://world/victory.gd").MATCH.slow.dist) + 1.5, "승자에서 멀어짐 %.2f" % far)
	check(inside == 0, "칸 속에 들어간 프레임 %d" % inside)
	check(hid == 0 and cover_hid == 0, "얼굴이 가린 자리 %d · 표지 %d" % [hid, cover_hid])
	check(near >= 1.1, "가장 가까운 거리 %.2f" % near)
	Store.state = keep[0]
	Store._players_by_id = keep[1]
	Store.my_id = keep[2]
	View.victory_stage = keep[3]
	View.victory_id = keep[4]
	View.time_scale = keep[5]
	View.settings = keep[6]


# 평지에 서 있는 나를 평소 각도로 볼 때: 내 키가 화면의 22~30% (V1: 카메라를 옆·위로 옮기며 아래 값 24 → 22), 지평선은 화면 위쪽, 발은 화면 안. 시점은 마우스에 안 늦음
func test_cam_third_framing() -> void:
	var rig = CamRig.new()
	root().add_child(rig)
	var flat := func(_x: float, _y: float, z: float) -> bool: return z < 0.0
	var me := Vector3(7.5, 7.5, 0.0)
	var look := {}
	for i in 30:
		look = {}
		rig.third_person(DT, me, 0.8, 0.0, flat, look)
	var e := Vector3(rig.eye.x, rig.eye.y, rig.eye.z)
	var dir := (Vector3(look.x, look.y, look.z) - e).normalized()
	var half := tan(deg_to_rad(75.0 * float(Cam.TP.fov_k)) / 2.0)
	var pitch := asin(dir.z)
	var at := func(z: float) -> float: # 화면 높이 (0 위 · 1 아래)
		var v := me + Vector3(0, 0, z) - e
		var a := atan2(v.z, Vector2(v.x, v.y).length()) - pitch
		return 0.5 - 0.5 * tan(a) / half
	var tall: float = at.call(0.0) - at.call(C.PLAYER_HEIGHT)
	var horizon := 0.5 - 0.5 * tan(-pitch) / half
	print("   [카메라] 내 키 화면의 %.1f%% · 머리 %.2f · 발 %.2f · 지평선 %.2f" % [tall * 100.0, at.call(C.PLAYER_HEIGHT), at.call(0.0), horizon])
	check(tall >= 0.22 and tall <= 0.30, "내 키 %.3f" % tall)
	check(at.call(0.0) < 0.95 and at.call(C.PLAYER_HEIGHT) > 0.2, "몸이 화면 안")
	check(horizon > 0.2 and horizon < 0.5, "지평선 %.2f" % horizon)
	# 휙 돌려도 (초당 20라디안) 그 프레임에 자리·방향이 다 옴
	look = {}
	rig.third_person(DT, me, 0.8 + 20.0 * DT, 0.0, flat, look)
	var e2 := Vector3(rig.eye.x, rig.eye.y, rig.eye.z)
	var want := Cam.orbit_dir(0.8 + 20.0 * DT, -float(Cam.TP.tilt)) * float(Cam.TP.dist)
	var right := Vector3(sin(0.8 + 20.0 * DT), -cos(0.8 + 20.0 * DT), 0.0)
	check(e2.distance_to(me + Vector3(0, 0, float(Cam.TP.up)) + right * float(Cam.TP.side) + want) < 0.02, "휙 돌린 프레임의 자리 %s" % e2)
	check(absf(angle_difference(atan2(look.y - e2.y, look.x - e2.x), 0.8 + 20.0 * DT)) < 0.001, "휙 돌린 프레임의 방향")
	rig.queue_free()


# 부활·순간 베기처럼 멀리 옮겨지면 카메라도 바로 (옛 자리에서 끌려오지 않음)
func test_cam_third_cut() -> void:
	var rig = CamRig.new()
	var flat := func(_x: float, _y: float, z: float) -> bool: return z < 0.0
	rig.third_person(DT, Vector3(2, 2, 0), 0.0, 0.0, flat, {})
	rig.third_person(DT, Vector3(11, 11, 0), 0.0, 0.0, flat, {})
	check(Vector3(rig.tp_at).distance_to(Vector3(11, 11, 0)) < 0.001, "바로 따라옴 %s" % rig.tp_at)
	check(absf(rig.eye.x - (11 - cos(float(Cam.TP.tilt)) * float(Cam.TP.dist))) < 0.02, "카메라도 바로 %.2f" % rig.eye.x)
	rig.cam.free()
	rig.free()

# ---- C2 구경 카메라: 대상 뒤가 벽·모퉁이·쌓인 블록이면 머리 속까지 당기지 않고 돌아감 (world/spec_cam.gd SWING·step) ----
const SpecCam := preload("res://world/spec_cam.gd")
const HEAD_MIN := 1.6 # 대상 머리에서 이보다 가까우면 화면이 머리 하나로 덮임


# 나 (id 1) 는 죽었고 id 2 를 구경함. body: Callable(rig, shown) 을 부르고 전역 상태를 되돌림
func _watch(pieces: Array, body: Callable) -> void:
	var keep := [Store.state, Store._players_by_id, Store.my_id, View.spectate_target, PlayerInput.yaw, PlayerInput.pitch, View.victory_stage, View.victory_id]
	var ps := [{"id": 1, "slot": 0, "alive": false, "yaw": 0.0}, {"id": 2, "slot": 1, "alive": true, "yaw": 0.0}]
	Store.my_id = 1
	Store._players_by_id = {1: ps[0], 2: ps[1]}
	Store.state = {"phase": "playing", "round": {"n": 1}, "field": {"w": N, "d": N}, "players": ps, "pieces": pieces}
	View.spectate_target = 2
	View.victory_stage = "play"
	View.victory_id = null
	PlayerInput.yaw = 0.0
	PlayerInput.pitch = 0.0
	var rig = CamRig.new()
	body.call(rig)
	rig.cam.free()
	rig.free()
	Store.state = keep[0]
	Store._players_by_id = keep[1]
	Store.my_id = keep[2]
	View.spectate_target = keep[3]
	PlayerInput.yaw = keep[4]
	PlayerInput.pitch = keep[5]
	View.victory_stage = keep[6]
	View.victory_id = keep[7]


static func _eye(rig) -> Vector3:
	return Vector3(rig.eye.x, rig.eye.y, rig.eye.z)


static func _head(s: Vector3) -> Vector3:
	return s + Vector3(0, 0, float(SpecCam.SPEC.look_up))


static func _sees(eye: Vector3, at: Vector3, solid: Callable) -> bool:
	var v := eye - at
	return Cam.ray(at, v.normalized(), v.length(), solid) >= v.length()


# 가려졌으면 1: 무릎·가슴·머리 가운데 둘 넘게 안 보임
static func _hidden(eye: Vector3, s: Vector3, solid: Callable) -> int:
	var n := 0
	for z in [0.4, 0.9, float(SpecCam.SPEC.look_up)]:
		n += 0 if _sees(eye, s + Vector3(0, 0, z), solid) else 1
	return 1 if n >= 2 else 0


static func _empty() -> Sim.Field:
	var f := Sim.Field.new()
	f.w = N
	f.d = N
	f.h = H
	f.grid.resize(N * N * H)
	return f


# 벽 앞·모퉁이·좁은 틈·우물에 선 대상: 처음부터 머리와 가슴이 보이고 가깝지 않음. 벽이 사라지면 제자리로 천천히 돌아오고, 마우스를 돌린 만큼은 늦지 않게 돎
func test_spec_cam_beside_walls() -> void:
	var spots := {
		"벽 앞": [[-1, -1, 3], [-1, 0, 3], [-1, 1, 3], [-1, -2, 3], [-1, 2, 3]],
		"모퉁이": [[-1, -1, 3], [-1, 0, 3], [-1, 1, 3], [0, 1, 3], [1, 1, 3]],
		"쌓인 블록 사이": [[-1, 0, 4], [-2, 0, 4], [0, 1, 2], [0, -1, 3], [1, 0, 2], [-1, 1, 4], [-1, -1, 2]],
		"우물": [[-1, 0, 6], [1, 0, 6], [0, 1, 6], [0, -1, 6], [-1, 1, 6], [-1, -1, 6], [1, 1, 6], [1, -1, 6]],
	}
	for name in spots:
		var f := _empty()
		for c in spots[name]:
			_fill(f, 7 + c[0], 7 + c[1], c[2])
		var s := Vector3(7.31, 7.5, 0) # 뒤 (−x) 칸에 붙어 섬
		var walls := func(x: float, y: float, z: float) -> bool: return f.solid(floori(x), floori(y), floori(z))
		_watch([], func(rig) -> void:
			rig.place(DT, {2: s}, walls)
			var e := _eye(rig)
			var d := e.distance_to(_head(s))
			check(d >= float(SpecCam.SWING.min) - 1e-6 and d > HEAD_MIN, "%s: 머리까지 %.2f칸" % [name, d])
			check(_sees(e, _head(s), walls) and _sees(e, s + Vector3(0, 0, 0.9), walls), "%s: 머리·가슴이 보임 %s" % [name, e])
			check(rig.spec_cam.off.length() > 0.1, "%s: 돌아감 %s" % [name, rig.spec_cam.off])
			if name == "우물": # 벽이 없어지면 제자리로
				f.grid.fill(0)
				var last := e
				var most := 0.0
				for i in 240:
					rig.place(DT, {2: s}, walls)
					most = maxf(most, _eye(rig).distance_to(last))
					last = _eye(rig)
				var home := _head(s) + Cam.orbit_dir(0.0, SpecCam.orbit_pitch(0.0)) * C.SPECTATE_DIST
				check(last.distance_to(home) < 0.05, "벽이 없어지면 제자리 %s (기대 %s)" % [last, home])
				check(most < 0.3, "돌아올 때 한 프레임에 %.2f칸" % most)
				PlayerInput.yaw = 0.5
				rig.place(DT, {2: s}, walls)
				check(_eye(rig).distance_to(_head(s) + Cam.orbit_dir(0.5, SpecCam.orbit_pitch(0.0)) * C.SPECTATE_DIST) < 0.05, "마우스는 늦지 않음"))


# 난간·계단실·쌓인 블록이 있는 판을 걸어 다니는 대상 200자리 (떨어지는 칸도 섞음): 머리에서 1.6칸 안으로 안 들어가고, 칸 속에 안 들어가고, 한 프레임에 튀지 않고, 거의 늘 보임.
# 처음부터 다 막힌 자리 (떨어지는 칸이 바로 머리 위 등) 도 그대로
func test_spec_cam_walking_among_blocks() -> void:
	var m := _roof()
	var f: Sim.Field = m.f
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	var cells := {}
	var solid := func(x: float, y: float, z: float) -> bool: return f.solid(floori(x), floori(y), floori(z))
	var all := func(x: float, y: float, z: float) -> bool: return solid.call(x, y, z) or cells.has(Vector3i(floori(x), floori(y), floori(z)))
	var got := {"n": 0, "near": 99.0, "inside": 0, "jump": 0.0, "hid": 0, "swung": 0, "old_near": 0, "old_hid": 0, "old_jump": 0.0}
	var spots := 0
	while spots < 200:
		var c: Vector2i = m.props[rng.randi() % m.props.size()] + [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)][rng.randi() % 4]
		if c.x < 0 or c.y < 0 or c.x >= N or c.y >= N or f.solid(c.x, c.y, 0):
			continue
		spots += 1
		var b := Sim.Body.new()
		b.x = c.x + 0.5
		b.y = c.y + 0.5
		var go := {"fwd": 1, "strafe": rng.randi_range(-1, 1), "jump": rng.randf() < 0.3, "yaw": rng.randf() * TAU, "acts": []}
		var fall := Vector2i(c.x + rng.randi_range(-2, 2), c.y + rng.randi_range(-2, 2))
		var pc := {"id": 1, "cells": []}
		var old_d := [null, null] # 당기기만 하던 옛 식의 [거리, 지난 자리]
		_watch([pc], func(rig) -> void:
			PlayerInput.yaw = rng.randf() * TAU
			PlayerInput.pitch = rng.randf_range(-0.6, 0.5)
			var turn := rng.randf_range(-1.0, 1.0) if spots % 2 == 0 else 0.0
			var last = null
			for i in 60:
				go.yaw += 0.02
				PlayerInput.yaw += turn * DT
				Sim.step(b, go, DT * 1000.0, f)
				if b.z < -0.5:
					break # 구멍으로 떨어짐
				pc.cells = []
				cells.clear()
				var z := 9 - i / 6 # 초당 10칸으로 내려오는 네모 조각
				for q in 4:
					var v := Vector3i(fall.x + q % 2, fall.y + q / 2, z)
					if v.z >= 0 and not f.solid(v.x, v.y, v.z):
						pc.cells.append([v.x, v.y, v.z])
						cells[v] = true
				var s: Vector3 = b.pos()
				rig.place(DT, {2: s}, solid)
				var e := _eye(rig)
				got.n += 1
				got.near = minf(got.near, e.distance_to(_head(s)))
				got.inside += 1 if all.call(e.x, e.y, e.z) else 0
				got.hid += _hidden(e, s, all)
				got.swung += 1 if rig.spec_cam.off.length() > 0.1 else 0
				if last != null:
					got.jump = maxf(got.jump, (e - s).distance_to(last))
				last = e - s
				var orbit := SpecCam.orbit_pitch(PlayerInput.pitch)
				var h := {"x": _head(s).x, "y": _head(s).y, "z": _head(s).z}
				old_d[0] = Cam.follow_dist(old_d[0], Cam.orbit_eye(h, PlayerInput.yaw, orbit, C.SPECTATE_DIST, all, 0.1, C.SPECTATE_CAM_MARGIN).dist, DT, float(SpecCam.SPEC.ease))
				var o := _head(s) + Cam.orbit_dir(PlayerInput.yaw, orbit) * float(old_d[0])
				got.old_near += 1 if o.distance_to(_head(s)) < HEAD_MIN else 0
				got.old_hid += _hidden(o, s, all)
				if old_d[1] != null:
					got.old_jump = maxf(got.old_jump, (o - s).distance_to(old_d[1]))
				old_d[1] = o - s)
	print("   [카메라] 구경: 걷는 대상 200자리 %d프레임 · 돌아간 %d%% · 머리까지 가장 가까움 %.2f칸 (옛 식 1.6칸 안 %d프레임) · 칸 속 %d · 한 프레임 튐 최대 %.2f칸 (옛 %.2f) · 가려짐 %.1f%% (옛 %.1f%%)"
		% [got.n, got.swung * 100 / got.n, got.near, got.old_near, got.inside, got.jump, got.old_jump, 100.0 * got.hid / got.n, 100.0 * got.old_hid / got.n])
	check(got.n > 5000 and got.swung > got.n / 10, "막힌 자리를 실제로 지남")
	check(got.near >= float(SpecCam.SWING.min) - 1e-6 and got.near > HEAD_MIN, "머리까지 %.2f칸" % got.near)
	check(got.inside == 0, "칸 속에 들어간 프레임 %d" % got.inside)
	check(got.jump < got.old_jump and got.jump < 2.0, "한 프레임에 %.2f칸 튐 (옛 식 %.2f)" % [got.jump, got.old_jump])
	check(got.hid <= got.old_hid, "가려진 프레임 %d (옛 식 %d)" % [got.hid, got.old_hid])


# 매치 판 끝 단계 (서버 match.stage → View.victory_stage) 와 표지에 설 사람
func test_match_stage() -> void:
	check(Vic.match_stage("show", true) == "slow", "show + 슬로모션 = slow")
	check(Vic.match_stage("show", false) == "closeup", "show = closeup")
	check(Vic.match_stage("show", true, "closeup", 50.0) == "slow", "첫 프레임 뒤에 온 슬로모션은 받음")
	check(Vic.match_stage("show", true, "closeup", 900.0) == "closeup", "클로즈업이 자리 잡으면 안 돌아감")
	check(Vic.match_stage("pick", false) == "pick" and Vic.match_stage("reveal", false) == "pick", "pick·reveal = pick")
	check(Vic.match_stage("cover", false) == "cover", "cover")
	check(Vic.match_stage("play", false) == "lobby" and Vic.match_stage("", true) == "lobby", "그 밖 = lobby")
	var ps := [{"id": 1, "alive": false, "team": "red"}, {"id": 2, "alive": true, "team": "red"}, {"id": 3, "alive": true, "team": "blue"}]
	check(Vic.champion({"players": ps, "match": {"winner": 3, "winnerTeam": null}}) == 3, "우승자")
	check(Vic.champion({"players": ps, "match": {"winner": null, "winnerTeam": "red"}}) == 2, "이긴 팀의 산 사람")
	check(Vic.champion({"players": ps, "match": {"winner": null, "winnerTeam": null}}) == null and Vic.champion({"players": ps}) == null, "없으면 null")


# 매치 한 판 끝: 클로즈업 → 판 전체 → 표지. 단계가 바뀔 때 카메라가 한 번에 안 튀고, 다음 판이 시작되면 내 3인칭으로
func test_match_camera() -> void:
	var keep := [Store.state, Store._players_by_id, Store.my_id, View.victory_stage, View.victory_id, View.time_scale, View.settings.duplicate()]
	View.settings.reducedMotion = false
	View.settings.lowGfx = false
	View.settings.third = true
	View.time_scale = 1.0
	View.victory_stage = "lobby"
	var ps := [{"id": 1, "alive": true, "team": null, "yaw": 0.0, "damage": 0.0}, {"id": 2, "alive": true, "team": null, "yaw": 1.2, "damage": 0.0}]
	var shown := {1: Vector3(3.5, 3.5, 0), 2: Vector3(9.5, 8.5, 0)}
	Store.my_id = 1
	Store._players_by_id = {1: ps[0], 2: ps[1]}
	var rig = CamRig.new()
	root().add_child(rig)
	var none := func(_x: float, _y: float, z: float) -> bool: return z < 0.0
	var put := func(phase: String, stage: String) -> void:
		Store.state = {"phase": phase, "players": ps, "pieces": [], "field": {"w": 14, "d": 14}, "round": {"winnerIds": [2]}, "match": {"stage": stage, "winner": 2, "winnerTeam": null}}
	var last = null
	var worst := 0.0
	var spots := {}
	for step in [["playing", "play"], ["over", "show"], ["over", "pick"], ["over", "reveal"], ["over", "cover"]]:
		put.call(step[0], step[1])
		for i in 90:
			rig.update_victory()
			rig.place(DT, shown, none)
			var e := Vector3(rig.eye.x, rig.eye.y, rig.eye.z)
			if last != null:
				worst = maxf(worst, e.distance_to(last))
			last = e
		spots[step[1]] = [last, str(View.victory_stage), View.victory_id, rig._last_shot[1]]
	check(spots.show[1] == "closeup" and spots.show[2] == 2, "show = 승자 클로즈업 %s" % [spots.show])
	check(spots.pick[1] == "pick" and spots.reveal[1] == "pick" and spots.cover[1] == "cover" and spots.cover[2] == 2, "단계 %s" % [spots])
	check(spots.pick[0].distance_to(Vector3(7, 7, 0)) > 9.0 and spots.pick[3].distance_to(Vector3(7, 7, float(Vic.MATCH.pick.look_z))) < 0.01, "카드 고르기 = 판 전체 %s" % [spots.pick])
	check(spots.pick[0].distance_to(spots.reveal[0]) > 0.5, "천천히 돎")
	check(absf(spots.cover[0].distance_to(shown[2] + Vector3(0, 0, float(Vic.MATCH.cover.up))) - float(Vic.MATCH.cover.dist)) < 0.01, "표지 = 우승자 앞 %s" % [spots.cover])
	check(worst < 1.2, "장면이 바뀔 때 한 프레임 %.2f칸" % worst)
	check(not rig.hide_me(), "판 끝엔 내 몸을 안 숨김")
	put.call("countdown", "none")
	rig.update_victory()
	rig.place(DT, shown, none)
	check(View.victory_stage == "lobby" and Vector3(rig.eye.x, rig.eye.y, rig.eye.z).distance_to(shown[1]) < 6.0, "다음 판 = 내 3인칭 %s" % [rig.eye])
	# 우승자가 판에 없으면 (떨어진 뒤) 판 전체, 움직임 줄이기면 바로 그 자리
	View.settings.reducedMotion = true
	put.call("over", "cover")
	rig.update_victory()
	rig.place(DT, {1: shown[1]}, none)
	check(rig._vic_shot == "pick" and Vector3(rig.eye.x, rig.eye.y, rig.eye.z).distance_to(Vic.pick_shot(DT, 14, 14).eye) < 0.01, "우승자가 없으면 판 전체, 바로 %s" % [rig.eye])
	# 매치가 없는 방 (예전 규칙) 은 예전 순서
	Store.state = {"phase": "playing", "players": ps, "pieces": [], "field": {"w": 14, "d": 14}, "round": {"winnerIds": [2]}}
	rig.update_victory()
	Store.state = Store.state.duplicate()
	Store.state.phase = "over"
	rig.update_victory()
	check(View.victory_stage == "closeup" and rig.vic_plan != null, "예전 규칙 판 끝 %s" % View.victory_stage)
	rig.queue_free()
	Store.state = keep[0]
	Store._players_by_id = keep[1]
	Store.my_id = keep[2]
	View.victory_stage = keep[3]
	View.victory_id = keep[4]
	View.time_scale = keep[5]
	View.settings = keep[6]


# 예전 설정 파일의 third=false 는 처음 한 번 3인칭으로 바뀌고, 그 뒤 고른 값은 남음
func test_third_setting_moves_once() -> void:
	check(ViewScript.migrate_third({"third": false}) and ViewScript.migrate_third({}) and ViewScript.migrate_third({"third": false, "settings_version": "x"}), "예전 파일 = 3인칭")
	check(not ViewScript.migrate_third({"third": false, "settings_version": 2.0}) and ViewScript.migrate_third({"third": true, "settings_version": 2.0}), "새 파일 = 고른 값")
	check(ViewScript.migrate_outline({"outline": false}) and not ViewScript.migrate_outline({"outline": false, "settings_version": 2.0}), "먹선: 예전 웹 기본값 (끔) 은 한 번 켜고, 새 파일에서 끈 것은 그대로")
	var path := "user://test_settings_n1.json"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"third": false, "sens": 1.7}))
	f.close()
	var a = ViewScript.new()
	check(a.settings.third, "새 설치 = 3인칭")
	a.load_settings(path)
	check(a.settings.third and a.settings.sens == 1.7, "처음 켤 때 3인칭, 다른 값은 그대로")
	a.settings.third = false # 설정 창에서 1인칭을 고름
	a.save_settings(path)
	var b = ViewScript.new()
	b.load_settings(path)
	check(not b.settings.third and b.settings.sens == 1.7, "그 뒤엔 고른 값 유지")
	# 설정 창을 안 열고 껐다 켜도 두 번 안 옮김
	f = FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"third": false}))
	f.close()
	b.load_settings(path)
	check(int(JSON.parse_string(FileAccess.get_file_as_string(path)).get("settings_version", 0)) == ViewScript.SETTINGS_VERSION, "옮긴 것을 바로 적음")
	DirAccess.remove_absolute(path)
	a.free()
	b.free()
