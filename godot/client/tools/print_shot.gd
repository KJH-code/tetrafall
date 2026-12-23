# 인쇄 만화 화풍 견본 (P1): 서버 없이 가짜 스냅샷을 판 (world/world.tscn) 에 넣고 사진을 찍음 — 기준 그림 docs/remake/look-fight.jpg 와 나란히 볼 것
#   xvfb-run -a -s "-screen 0 1920x1080x24" godot --path godot/client --audio-driver Dummy --rendering-driver opengl3 --resolution 1280x720 -s res://tools/print_shot.gd -- --out <폴더> [--what fight,dots,land,far,count,perf] [--low]
# --what (쉼표로 여럿, 기본 fight,land,far,count):
#   fight  fight2·fight8 을 1280×720·1920×1080 으로 (fight2-720.png …) + 그리기·삼각형 수 한 줄씩
#   dots   카메라를 0.5도씩 돌리며 0.15칸씩 옮긴 연속 8장 (dots-0.png …, dots-cam.json = 장마다 카메라)
#   land   착지 2000·1000·300ms 전 + 내 머리 위 위험 (land-2000.png … land-danger.png)
#   far    22칸 떨어진 몸과 블록 (far22.png)
#   count  쌓인·떨어지는 블록 10칸과 150칸의 그리기 수
#   perf   fight8 프레임 간격 중앙값 (ms) + 프레임마다 쓴 CPU 시간 (리눅스만 — 다른 프로그램이 바빠도 덜 흔들림)
# 끝 줄 '화풍 사진: …', 스크립트 오류가 있으면 종료 코드 1
extends SceneTree

const C := preload("res://core/config.gd")
const Co := preload("res://core/coords.gd")
const Cells := preload("res://world/cells.gd")

const MAP := "roof"
const WARM := 45 # 장면을 바꾼 뒤 찍기 전 프레임 (판이 여러 프레임에 나눠 지어짐)
const HOLD := 4
const SIZES := [Vector2i(1280, 720), Vector2i(1920, 1080)]
const TURN := 0.5 # 연속 사진 한 장에 도는 각 (도)
const MOVE := 0.15 # 연속 사진 한 장에 가는 거리 (칸)
const SHAPE_V := {"I": 10, "O": 11, "T": 12, "S": 13, "Z": 14, "J": 15, "L": 16}
const PERF_FRAMES := 40


class ErrorLog extends Logger:
	var lines: Array = []
	var lock := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _n: bool, error_type: int, _b: Array) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		lock.lock()
		lines.append("%s (%s:%d %s)" % [rationale if rationale != "" else code, file, line, function])
		lock.unlock()

	func _log_message(_m: String, _e: bool) -> void:
		pass


var out_dir := ""
var what: Array = ["fight", "land", "far", "count"]
var low := false
var dot_yaw := 90.0 # 연속 사진 첫 장의 카메라 방향 (도, 판 줄과 나란함)
var errors := ErrorLog.new()
var store: Node
var view: Node
var world: Node3D
var cam := Camera3D.new()
var ver := 5000
var time := 0.0
var saved := 0


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	for i in a.size():
		if a[i] == "--out" and i + 1 < a.size():
			out_dir = a[i + 1]
		elif a[i] == "--what" and i + 1 < a.size():
			what = Array(a[i + 1].split(",", false))
		elif a[i] == "--low":
			low = true
		elif a[i] == "--dot-yaw":
			dot_yaw = float(a[i + 1])
	if DisplayServer.get_name() == "headless" or out_dir == "" or DirAccess.make_dir_recursive_absolute(out_dir) != OK:
		print("화풍 사진: 화면 (xvfb-run) 과 --out <폴더> 가 필요합니다")
		quit(2)
		return
	OS.add_logger(errors)
	_run()


func _run() -> void:
	await process_frame
	store = root.get_node("Store")
	view = root.get_node("View")
	var set := {"shadows": true, "outline": true, "third": true, "reducedMotion": false, "perf": false, "lowGfx": low, "gfx": "low" if low else "high"}
	for k in set:
		view.settings[k] = set[k]
	world = load("res://world/world.tscn").instantiate()
	root.add_child(world)
	root.add_child(cam)
	cam.near = 0.05
	cam.far = 900.0
	for w in what:
		await call("_do_" + str(w))
	for e in errors.lines:
		print("화풍 사진 오류 %s" % e)
	print("화풍 사진: %d장, 오류 %d줄" % [saved, errors.lines.size()])
	quit(1 if not errors.lines.is_empty() else 0)


# ---- 장면
func _man(id: int, ch: String, x: float, y: float, yaw: float, o := {}) -> Dictionary:
	var p := {"id": id, "slot": id - 1, "away": false, "color": id - 1, "name": "P%d" % id, "nick": "", "spectator": false, "team": null, "isBot": false,
		"x": x, "y": y, "z": 0.0, "yaw": yaw, "pitch": 0.0, "alive": true, "stunned": false, "hasControl": false, "dummy": false, "emote": -1, "emoteLeft": 0,
		"held": null, "damage": 0.0, "wins": 0, "controlling": false, "cause": null, "master": false, "zombie": false, "char": ch, "skillCd": 0, "ult": 0,
		"ultMax": 100, "iframeLeft": 0, "combo": 0, "marks": [], "respawnIn": null}
	p.merge(o, true)
	return p


func _piece(id: int, shape: String, cells: Array, land_z: int, eta: float) -> Dictionary:
	var sh := []
	for c in cells:
		if not sh.has([c[0], c[1]]):
			sh.append([c[0], c[1]])
	return {"id": id, "shape": shape, "cells": cells, "phase": "falling", "controller": null, "thrown": false, "ghostBy": null, "sky": false,
		"landZ": land_z, "fits": true, "shadow": sh, "shadowVisible": true, "eta": eta, "timeLeft": 0}


# stack: {모양: [[x, y, z], …]}
func _show(n: int, players: Array, pieces: Array, stack: Dictionary, frames := WARM) -> void:
	var h := int(C.GRID_H)
	var g := PackedByteArray()
	g.resize(n * n * h)
	for s in stack:
		for c in stack[s]:
			g[(int(c[2]) * n + int(c[1])) * n + int(c[0])] = int(SHAPE_V.get(s, Cells.TERRAIN))
	ver += 1
	time += 1000.0
	store.my_id = 1 if not players.is_empty() else null
	store._on_state({"phase": "playing", "mode": "survival", "time": time, "recvAt": float(Time.get_ticks_msec()), "gridVersion": ver, "grid": Array(g),
		"field": {"w": n, "d": n, "h": h}, "map": {"id": MAP, "choice": MAP}, "players": players, "pieces": pieces, "items": [], "events": [],
		"lava": {"active": false, "z": C.LAVA_START_Z}, "round": {"n": 1, "winnerId": null}})
	for i in frames:
		cam.make_current() # 판 카메라 (cam_rig) 대신
		await process_frame


func _aim(from: Vector3, to: Vector3, fov: float) -> void: # 게임 좌표
	cam.fov = fov
	cam.look_at_from_position(Co.gpos(from), Co.gpos(to), Vector3.UP)


func _shot(name: String, frames := HOLD) -> Image:
	for i in frames:
		cam.make_current()
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(out_dir.path_join(name))
	saved += 1
	return img


func _info() -> String:
	var V := Viewport.RENDER_INFO_TYPE_VISIBLE
	var S := Viewport.RENDER_INFO_TYPE_SHADOW
	return "그리기 %d + 그림자 %d · 삼각형 %d + %d" % [root.get_render_info(V, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME), root.get_render_info(S, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
		root.get_render_info(V, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME), root.get_render_info(S, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)]


# 기준 그림 (docs/remake/mock/mock.gd _fight) 과 같은 배치: 원점 = 게임 (6, 5)
func _fight2(frames := WARM) -> void:
	await _show(12, [_man(1, "ninja", 5.2, 4.6, 0.2, {"damage": 37.0}), _man(2, "tank", 7.3, 5.2, PI - 0.3, {"damage": 124.0})],
		[_piece(1, "T", [[8, 8, 4], [9, 8, 4], [7, 8, 4], [8, 7, 4]], 0, 1200.0)],
		{"L": [[2, 8, 0], [3, 8, 0], [4, 8, 0], [4, 8, 1]], "J": [[10, 8, 0], [10, 8, 1], [11, 8, 0], [10, 8, 2]], "S": [[1, 6, 0], [1, 5, 0], [1, 6, 1]], "I": [[11, 7, 0], [11, 6, 0], [11, 5, 0], [11, 4, 0]]}, frames)
	_aim(Vector3(5.4, -0.4, 1.3), Vector3(6.5, 5.0, 1.75), 50.0)


func _fight8(frames := WARM) -> void:
	var men := []
	for i in 8:
		var a := i * TAU / 8.0 + 0.4
		men.append(_man(i + 1, ["ninja", "tank"][i % 2], 9.5 + cos(a) * (2.6 + (i % 3) * 1.3), 8.0 + sin(a) * (2.6 + (i % 3) * 1.3), a + PI, {"damage": i * 20.0}))
	var stack := {}
	var ks: Array = SHAPE_V.keys()
	for i in 26:
		var k: String = ks[i % 7]
		var x := (i * 7) % 18
		var y := (i * 5 + i / 7) % 18
		if Vector2(x - 9.5, y - 8.0).length() < 6.5:
			continue
		stack.get_or_add(k, []).append_array([[x, y, 0], [mini(x + 1, 18), y, 0], [x, y, 1]])
	await _show(19, men, [_piece(1, "T", [[8, 8, 6], [9, 8, 6], [7, 8, 6], [8, 7, 6]], 0, 1000.0), _piece(2, "I", [[13, 6, 9], [13, 7, 9], [13, 8, 9], [13, 9, 9]], 0, 2000.0),
		_piece(3, "Z", [[4, 11, 3], [5, 11, 3], [5, 10, 3], [6, 10, 3]], 0, 350.0)], stack, frames)
	_aim(Vector3(9.5, -2.2, 4.6), Vector3(9.5, 8.0, 0.6), 65.0)


func _do_fight() -> void:
	for f in ["fight2", "fight8"]:
		await call("_" + f)
		for s in SIZES:
			root.size = s
			var img: Image = await _shot("%s-%d.png" % [f, s.y], HOLD * 2)
			print("화풍 사진 %s %d×%d: %s" % [f, img.get_width(), img.get_height(), _info()])
		root.size = SIZES[0]


# 바닥 점: 해를 바닥 아래로 돌려 바닥이 다 그늘 (칸 줄·체크 끔 — 점만 보이게) 에서 3인칭 높이 카메라를 조금씩. 재기는 test_print.gd (계산)
func _do_dots() -> void:
	await _show(14, [], [], {})
	var sun: Node3D = world.get_node("G3Env/Sun")
	var sun_b := sun.basis
	sun.basis = Basis.looking_at(Vector3.UP, Vector3.FORWARD) # 해를 바닥 아래로 — 바닥 전체가 가장 어두운 망점
	var fm: ShaderMaterial = world.grid_view.floor_mesh.material_override
	var line = fm.get_shader_parameter("f_line")
	var fb = fm.get_shader_parameter("f_b")
	fm.set_shader_parameter("f_line", Color(line, 0.0))
	fm.set_shader_parameter("f_b", fm.get_shader_parameter("f_a"))
	var post := world.get_node_or_null("PrintPost")
	if post:
		post.set_on(false)
	var rows := []
	var at := Vector3(6.6, 1.2, 2.5)
	for i in 8:
		var yaw := deg_to_rad(dot_yaw + TURN * i)
		var d := Vector3(cos(yaw), sin(yaw), 0.0)
		var from := at + (d * 0.6 + Vector3(d.y, -d.x, 0.0) * 0.8) * MOVE * i # 앞과 옆으로 같이
		_aim(from, from + d * 6.0 - Vector3(0, 0, 2.2), 65.0)
		await _shot("dots-%d.png" % i)
		var x := cam.global_transform
		rows.append({"origin": [x.origin.x, x.origin.y, x.origin.z], "basis": [[x.basis.x.x, x.basis.x.y, x.basis.x.z], [x.basis.y.x, x.basis.y.y, x.basis.y.z], [x.basis.z.x, x.basis.z.y, x.basis.z.z]], "fov": cam.fov})
	FileAccess.open(out_dir.path_join("dots-cam.json"), FileAccess.WRITE).store_string(JSON.stringify(rows))
	sun.basis = sun_b
	fm.set_shader_parameter("f_line", line)
	fm.set_shader_parameter("f_b", fb)
	if post:
		post.set_on(not low)


func _do_land() -> void:
	for eta in [2000, 1000, 300]:
		await _show(12, [_man(1, "ninja", 3.4, 4.0, 0.3)], [_piece(1, "T", [[6, 6, 5], [7, 6, 5], [5, 6, 5], [6, 5, 5]], 0, float(eta))], {"L": [[2, 8, 0], [3, 8, 0], [4, 8, 0], [4, 8, 1]]})
		_aim(Vector3(6.0, -0.2, 3.4), Vector3(6.2, 5.8, 0.6), 60.0)
		await _shot("land-%d.png" % eta)
	await _show(12, [_man(1, "ninja", 6.4, 5.6, 1.2, {"danger": 900.0})], [_piece(1, "T", [[6, 6, 5], [7, 6, 5], [5, 6, 5], [6, 5, 5]], 0, 900.0)], {"L": [[2, 8, 0], [3, 8, 0], [4, 8, 0], [4, 8, 1]]})
	_aim(Vector3(6.0, -0.2, 3.0), Vector3(6.2, 5.8, 1.0), 60.0)
	await _shot("land-danger.png")


func _do_far() -> void:
	await _show(19, [_man(1, "ninja", 8.4, 18.0, -PI / 2.0), _man(2, "tank", 10.6, 18.0, -PI / 2.0), _man(3, "ninja", 8.4, 4.0, -PI / 2.0)], [], {"L": [[6, 18, 0], [6, 18, 1]], "J": [[12, 18, 0], [12, 18, 1]]})
	_aim(Vector3(9.5, -4.0, 2.2), Vector3(9.5, 18.0, 1.0), 65.0)
	var img: Image = await _shot("far22.png")
	var c := img.get_region(Rect2i(img.get_width() / 2 - 160, img.get_height() / 2 - 70, 320, 140))
	c.resize(1280, 560, Image.INTERPOLATE_NEAREST)
	c.save_png(out_dir.path_join("far22-zoom.png"))


func _do_count() -> void:
	for n in [10, 150]:
		var st := []
		for i in n:
			st.append([(i * 7) % 18, (i / 18) * 2 + 1, 0])
		await _show(19, [], [_piece(1, "T", [[8, 8, 6], [9, 8, 6], [7, 8, 6], [8, 7, 6]], 0, 1000.0)], {"L": st.slice(0, n / 2), "J": st.slice(n / 2)})
		_aim(Vector3(9.5, -4.0, 9.0), Vector3(9.5, 9.0, 0.0), 65.0)
		await _shot("count-%d.png" % n)
		print("화풍 사진 블록 %d칸: %s" % [n, _info()])


# 이 프로세스가 지금까지 쓴 CPU 시간 (1/100초, 모르면 0)
func _cpu() -> int:
	var f := FileAccess.open("/proc/self/stat", FileAccess.READ)
	if f == null:
		return 0
	var v := f.get_line().get_slice(") ", 1).split(" ")
	return int(v[11]) + int(v[12])


func _do_perf() -> void:
	await _fight8(WARM * 2)
	var t: Array = []
	var cpu := _cpu()
	var last := Time.get_ticks_usec()
	for i in PERF_FRAMES:
		cam.make_current()
		await process_frame
		var now := Time.get_ticks_usec()
		t.append((now - last) / 1000.0)
		last = now
	cpu = _cpu() - cpu
	t.sort()
	print("화풍 사진 프레임 중앙값 %.1f ms · CPU %.1f ms (%s)" % [t[t.size() / 2], cpu * 10.0 / PERF_FRAMES, _info()])
