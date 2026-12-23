# 옥상 맵 견본 (W1): 서버 없이 가짜 스냅샷 (docs/remake/interfaces.md 3절 roof 모양) 을 판에 넣고 사진을 찍음. 장면 도구는 print_shot.gd 것을 씀
#   xvfb-run -a -s "-screen 0 1920x1080x24" godot --path godot/client --audio-driver Dummy --rendering-driver opengl3 --resolution 1280x720 -s res://tools/roof_shot.gd -- --out <폴더> [--what size,close,crumble,brk,duel,stage] [--low]
# --what (쉼표로 여럿, 기본 전부):
#   size     크기 10·14·19 를 위 (roof-14-top.png) 와 눈높이 (roof-14-eye.png) 에서 + 그리기 수
#   close    멀쩡·금·구멍 난간 가까이, 구멍에서 거리 내려다보기
#   crumble  무너지기 3초 전·0.4초 전·무너지는 중·무너진 뒤
#   brk      난간이 부서지는 순간 연속 3장
#   count    사람 없는 판 전체와 도시 + 크레인만의 그리기 수 (사진 없음)
#   maps     옛 맵 id 를 차례로 켰다가 옥상으로 돌아옴 (오류 0줄 확인)
#   duel     look-fight.jpg 와 나란히 볼 판 장면
#   stage    메뉴·대기실 무대 (world/roof_stage.gd)
# 끝 줄 '화풍 사진: …', 스크립트 오류가 있으면 종료 코드 1
extends "res://tools/print_shot.gd"

const RV := preload("res://world/roof_view.gd")
const STAGE := "res://world/roof_stage.gd"
const FIRST := 200 # 첫 장면은 몸·도시를 나눠 짓는 입장 몫까지 기다림
var first := true
var map_id := MAP


func _init() -> void:
	what = ["size", "close", "crumble", "brk", "count", "maps", "duel", "stage"]


# 가짜 옥상: states = {난간 번호: "0"|"2"} 를 덮음
static func fake_roof(n: int, states := {}, edge := 0, warn = null) -> Dictionary:
	var s := ""
	var gaps := RV.start_gaps(n, n)
	for i in RV.rail_count(n, n):
		var c := RV.rail_xy(i, n, n)
		s += "0" if gaps.has(c) or edge > 0 else str(states.get(i, "1"))
	var props := [{"k": "ac", "x": n / 2 + 1, "y": 2, "w": 2, "d": 1, "h": 1}, {"k": "ac", "x": n / 2 - 3, "y": n - 3, "w": 2, "d": 1, "h": 1}]
	if n >= 14:
		props.append_array([{"k": "stair", "x": 3, "y": n - 5, "w": 2, "d": 2, "h": 2}, {"k": "step", "x": 5, "y": n - 5, "w": 1, "d": 1, "h": 1}])
	if n >= 16:
		props.append_array([{"k": "tank", "x": n - 5, "y": 3, "w": 2, "d": 2, "h": 2}, {"k": "step", "x": n - 6, "y": 4, "w": 1, "d": 1, "h": 1}])
	var keep := []
	for p in props:
		if p.x >= edge and p.y >= edge and p.x + p.w <= n - edge and p.y + p.d <= n - edge:
			keep.append(p)
	return {"edge": edge, "warn": warn, "rails": s, "props": keep}


func _roof(n: int, roof: Dictionary, players: Array, pieces: Array, stack: Dictionary, frames := WARM, events := []) -> void:
	var h := int(C.GRID_H)
	var g := PackedByteArray()
	g.resize(n * n * h)
	for i in RV.cells_of(roof, Vector3i(n, n, h)):
		g[i] = Cells.TERRAIN
	for s in stack:
		for c in stack[s]:
			if mini(mini(c[0], c[1]), mini(n - 1 - c[0], n - 1 - c[1])) >= int(roof.edge):
				g[(int(c[2]) * n + int(c[1])) * n + int(c[0])] = int(SHAPE_V.get(s, Cells.TERRAIN))
	ver += 1
	time += 1000.0
	store.my_id = 1 if not players.is_empty() else null
	store._on_state({"phase": "playing", "mode": "survival", "comic": true, "time": time, "recvAt": float(Time.get_ticks_msec()), "gridVersion": ver, "grid": Array(g), "roof": roof,
		"field": {"w": n, "d": n, "h": h}, "map": {"id": map_id, "choice": map_id}, "players": players, "pieces": pieces, "items": [], "events": events,
		"lava": {"active": false, "z": C.LAVA_START_Z}, "round": {"n": 1, "winnerId": null}})
	var wait := frames + (FIRST if first else 0)
	first = false
	for i in wait:
		cam.make_current()
		await process_frame


func _men(n: int) -> Array:
	var c := n / 2.0
	return [_man(1, "ninja", c - 1.4, c - 0.6, 0.3, {"damage": 37.0, "name": "봇 만두"}), _man(2, "tank", c + 1.2, c + 0.3, PI + 0.2, {"damage": 124.0, "name": "봇 단무지"}), _man(3, "ninja", c - 2.4, c + 2.0, -0.6, {"damage": 12.0, "name": "봇 두부"})]


func _do_size() -> void:
	for n: int in [10, 14, 19]:
		var st := {}
		var gaps := RV.start_gaps(n, n)
		for i in RV.rail_count(n, n): # 금·부서진 칸을 앞뒤·옆에 흩음
			if i % 9 == 4:
				st[i] = "2"
			elif i % 17 == 7:
				st[i] = "0"
		var q := n / 2
		await _roof(n, fake_roof(n, st), _men(n), [_piece(1, "T", [[q, q, 6], [q + 1, q, 6], [q - 1, q, 6], [q, q - 1, 6]], 0, 1000.0)], {"L": [[2, q, 0], [2, q + 1, 0], [2, q + 2, 0], [3, q + 2, 0]], "J": [[n - 3, q, 0], [n - 3, q + 1, 0], [n - 3, q + 1, 1]]})
		_aim(Vector3(n * 0.5, -n * 0.42, n * 1.02), Vector3(n * 0.5, n * 0.46, 0), 55.0)
		await _shot("roof-%d-top.png" % n)
		print("옥상 사진 %d칸 위: %s" % [n, _info()])
		_aim(Vector3(n * 0.5 - 1.2, 1.6, 2.7), Vector3(n * 0.5 + 0.4, n * 0.8, 1.1), 65.0)
		await _shot("roof-%d-eye.png" % n)
		print("옥상 사진 %d칸 눈높이: %s" % [n, _info()])


func _do_close() -> void:
	var n := 12
	var k := RV.rail_index(3, n - 1, n, n)
	await _roof(n, fake_roof(n, {k: "2", RV.rail_index(2, n - 1, n, n): "0"}), _men(n), [], {})
	_aim(Vector3(4.6, 6.6, 2.0), Vector3(3.4, 12.0, 0.9), 62.0)
	await _shot("rail-close.png")
	_aim(Vector3(4.4, 7.2, 3.6), Vector3(6.2, 13.6, -3.0), 65.0)
	await _shot("rail-gap-down.png")
	_aim(Vector3(6.0, 2.0, 2.6), Vector3(-4.0, 10.0, 1.4), 65.0)
	await _shot("city-west.png")
	_aim(Vector3(6.0, 9.0, 2.6), Vector3(7.0, -4.0, 1.4), 65.0)
	await _shot("city-south.png")


func _do_crumble() -> void:
	var n := 14
	var st := {5: "2", 20: "2"}
	var stack := {"L": [[1, 0, 2], [2, 6, 0], [2, 7, 0], [3, 7, 0]], "S": [[11, 0, 2], [12, 6, 0], [12, 7, 0], [12, 7, 1]]}
	var look := func():
		_aim(Vector3(7.0, -5.0, 8.6), Vector3(7.0, 6.4, -0.4), 58.0)
	await _roof(n, fake_roof(n, st, 0, 3000.0), _men(n), [], stack)
	look.call()
	await _shot("crumble-0-3000ms.png")
	await _roof(n, fake_roof(n, st, 0, 400.0), _men(n), [], stack, 8)
	await _shot("crumble-1-400ms.png", 3)
	await _roof(n, fake_roof(n, {}, 1), _men(n), [], stack, 2)
	for i in 40: # 소프트웨어 렌더는 프레임이 느려서 시간으로 기다림
		if world.roof_view._fall_t > 0.42:
			break
		await _shot("tmp.png", 1)
	await _shot("crumble-2-falling.png", 1)
	await _roof(n, fake_roof(n, {}, 1), _men(n), [], stack, 60)
	await _shot("crumble-3-after.png")
	await _roof(n, fake_roof(n, {}, 3, 1800.0), _men(n), [], stack, 60)
	await _shot("crumble-4-ring3.png")
	DirAccess.remove_absolute(out_dir.path_join("tmp.png"))


func _do_brk() -> void:
	var n := 12
	var i := RV.rail_index(9, n - 1, n, n)
	await _roof(n, fake_roof(n), _men(n), [], {})
	_aim(Vector3(7.2, 6.8, 2.2), Vector3(9.2, 12.0, 0.8), 62.0)
	await _shot("break-0.png")
	await _roof(n, fake_roof(n, {i: "2"}), _men(n), [], {}, 2, [{"type": "railCrack", "x": 9, "y": n - 1}])
	await _shot("break-1-crack.png", 1)
	await _roof(n, fake_roof(n, {i: "0"}), _men(n), [], {}, 1, [{"type": "railBreak", "x": 9, "y": n - 1, "who": 2, "dx": 0.2, "dy": 1.0}])
	await _shot("break-2.png", 2)
	await _shot("break-3.png", 3)
	await _roof(n, fake_roof(n, {i: "0"}), _men(n), [], {}, 60)
	await _shot("break-4-after.png")


# 그리기 수: 사람 없는 판 전체 (가장 큰 판, 금·구멍·무너지기 예고까지) → 도시·크레인 메시만 남긴 것과 다 끈 것의 차이
func _do_count() -> void:
	for n: int in [10, 19]:
		var q := n / 2
		await _roof(n, fake_roof(n, {4: "2", 7: "0"}, 0, 2000.0), [], [_piece(1, "T", [[q, q, 6], [q + 1, q, 6], [q - 1, q, 6], [q, q - 1, 6]], 0, 1000.0)], {"L": [[2, q, 0], [2, q + 1, 0], [2, q + 2, 0], [3, q + 2, 0]], "J": [[n - 3, q, 0], [n - 3, q + 1, 0], [n - 3, q + 1, 1]]})
		_aim(Vector3(n * 0.5, -n * 0.42, n * 1.02), Vector3(n * 0.5, n * 0.46, 0), 55.0)
		await _frames(6)
		print("그리기 수 %d칸, 사람 없음: %s" % [n, _info()])
		_aim(Vector3(n * 0.5 - 1.2, 1.6, 2.7), Vector3(n * 0.5 + 0.4, n * 0.8, 1.1), 65.0)
		await _frames(6)
		print("그리기 수 %d칸 눈높이, 사람 없음: %s" % [n, _info()])
		var v = world.roof_view
		v.city.visible = false
		v.body.visible = false
		await _frames(4)
		print("그리기 수 %d칸 눈높이, 도시·크레인·우리 건물 끔: %s" % [n, _info()])
		v.city.visible = true
		v.body.visible = true


func _do_maps() -> void:
	var C2: GDScript = load("res://core/config.gd")
	for id: String in Array(C2.WORLD_MAP_THEME.keys()) + [MAP]:
		map_id = id
		await _roof(12, fake_roof(12) if id == MAP else {"edge": 0, "warn": null, "rails": "", "props": []}, _men(12), [], {"L": [[2, 6, 0], [2, 7, 0], [2, 8, 0], [3, 8, 0]]}, 90)
		_aim(Vector3(5.0, -1.5, 3.4), Vector3(6.4, 9.0, 0.6), 65.0)
		await _shot("map-%s.png" % id)
		print("맵 %s: 옥상 %s · %s" % [id, world.roof_view.visible, _info()])


func _frames(k: int) -> void:
	for i in k:
		cam.make_current()
		await process_frame


func _do_duel() -> void:
	var n := 12
	var rf := fake_roof(n, {RV.rail_index(2, n - 1, n, n): "2"})
	rf.props = [{"k": "ac", "x": 1, "y": 4, "w": 1, "d": 2, "h": 1}, {"k": "stair", "x": 9, "y": 8, "w": 2, "d": 2, "h": 2}]
	await _roof(n, rf, [_man(1, "ninja", 5.2, 5.6, 0.2, {"damage": 37.0, "name": "봇 만두"}), _man(2, "tank", 7.2, 6.2, PI - 0.3, {"damage": 124.0, "name": "봇 단무지"}), _man(3, "ninja", 3.4, 8.6, -0.8, {"z": 1.0, "damage": 12.0, "name": "봇 두부"})],
		[_piece(1, "T", [[8, 8, 4], [9, 8, 4], [7, 8, 4], [8, 7, 4]], 0, 1200.0)],
		{"L": [[2, 8, 0], [3, 8, 0], [4, 8, 0], [4, 8, 1]], "J": [[8, 9, 0], [7, 9, 0]]}, 140)
	_aim(Vector3(5.6, 1.15, 1.3), Vector3(6.3, 6.0, 1.7), 52.0)
	await _shot("duel.png")
	print("옥상 사진 판: %s" % _info())


func _do_stage() -> void:
	if not ResourceLoader.exists(STAGE):
		return
	world.visible = false
	world.post.visible = false # main.gd 가 하는 일 (숨긴 판의 화면 층도 끔)
	for scr in ["menu", "lobby"]:
		for cnt in ([0] if scr == "menu" else [1, 4, 8]):
			var s: Node3D = load(STAGE).new()
			root.add_child(s)
			s.setup({"screen": scr, "low": low})
			var list := []
			for i in cnt:
				list.append({"id": i + 1, "char": ["ninja", "tank"][i % 2], "color": Co.color(C.PLAYER_PALETTE[i])})
			if scr == "lobby":
				s.set_people(list)
			s.cam.make_current()
			for i in 90:
				s.step(1.0 / 60.0)
				await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(out_dir.path_join("stage-%s%s.png" % [scr, "" if cnt == 0 else "-%d" % cnt]))
			saved += 1
			print("옥상 사진 무대 %s %d명: %s" % [scr, cnt, _info()])
			s.queue_free()
			await process_frame
	world.visible = true
	world.post.visible = not low
