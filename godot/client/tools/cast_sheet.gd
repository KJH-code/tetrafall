# 닌자·탱크 새 몸 견본 (B1): 서버 없이 몸만 세워 사진 — 기준 그림 docs/remake/look-menu.jpg·look-fight.jpg 와 나란히 볼 것
#   timeout 120 xvfb-run -a $G --path godot/client --audio-driver Dummy --rendering-driver opengl3 --resolution 1280x720 -s res://tools/cast_sheet.gd -- --out <폴더> [--what turn,silhouette,moves,fly,cards,face,walk,close]
# turn 앞·비스듬·옆·뒤 · silhouette 먹 실루엣 · moves 동작마다 준비·타격·따라감 · fly 피해 20·70·120 의 날아가기·착지·납작 · cards 카드 12장 × 1·2단 + 5장
# face 표정 6개 · walk 걷기·점프 여덟 장 · close 메뉴 그림과 같은 자리. --char ninja|tank 로 하나만
extends SceneTree

const Body := preload("res://chars/body.gd")
const G3 := preload("res://shaders/g3.gd")
const CM := preload("res://chars/cast_moves.gd")
const CK := preload("res://chars/cast_config.gd")
const Launch := preload("res://chars/launch_pose.gd")
const RED := Color("e5402f")
const BLUE := Color("3f7fe0")

var out_dir := ""
var what: Array = ["turn", "silhouette", "moves", "fly", "cards", "face"]
var chars: Array = CK.CHARS
var world := Node3D.new()
var stage := Node3D.new()
var cam := Camera3D.new()
var post
var n_saved := 0


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	for i in a.size():
		if a[i] == "--out" and i + 1 < a.size():
			out_dir = a[i + 1]
		elif a[i] == "--what" and i + 1 < a.size():
			what = Array(a[i + 1].split(",", false))
		elif a[i] == "--char" and i + 1 < a.size():
			chars = [a[i + 1]]
	if DisplayServer.get_name() == "headless" or out_dir == "" or DirAccess.make_dir_recursive_absolute(out_dir) != OK:
		print("몸 견본: 화면 (xvfb-run) 과 --out <폴더> 가 필요합니다")
		quit(2)
		return
	_run()


func _run() -> void:
	await process_frame
	root.add_child(world)
	G3.apply_theme(world, null)
	G3.set_shadows(world, true)
	world.add_child(stage)
	world.add_child(cam)
	cam.current = true
	cam.near = 0.05
	cam.far = 300.0
	var fl := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(80, 0.2, 80)
	fl.mesh = bm
	fl.position.y = -0.1
	fl.material_override = G3.toon_material(0xe8dcc6, {"outline": false})
	world.add_child(fl)
	post = load("res://world/print_post.gd").new()
	root.add_child(post)
	for w in what:
		await call("_do_" + str(w))
	print("몸 견본: %d장" % n_saved)
	quit(0)


func _clear() -> void:
	for c in stage.get_children():
		stage.remove_child(c)
		c.free()


# x·z = 고도 자리, face = 앞이 보는 각 (도, 0 = 카메라 쪽)
func _man(ch: String, x: float, z: float, face: float, col := RED) -> Node3D:
	var r := Node3D.new()
	stage.add_child(r)
	r.position = Vector3(x, 0, z)
	r.rotation_degrees = Vector3(0, -90.0 + face, 0)
	var b := Body.new()
	b.build(ch, col)
	r.add_child(b)
	return b


func _tag(text: String, x: float, y: float, z: float) -> void:
	var l := Label3D.new()
	l.text = text
	l.font = load("res://ui/fonts.gd").title() if ResourceLoader.exists("res://ui/fonts.gd") and load("res://ui/fonts.gd").has_method("title") else null
	l.font_size = 44
	l.outline_size = 14
	l.modulate = Color("fffdf5")
	l.outline_modulate = Color("0e0a1a")
	l.pixel_size = 0.0045
	l.position = Vector3(x, y, z)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	stage.add_child(l)


func _look(p: Vector3, at: Vector3, fov := 40.0) -> void:
	cam.fov = fov
	cam.look_at_from_position(p, at, Vector3.UP)


func _save(name: String) -> void:
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
	n_saved += 1


func _do_turn() -> void:
	for ch in chars:
		_clear()
		var i := 0
		for f in [0.0, 38.0, 90.0, 180.0, -140.0]:
			var b := _man(ch, -3.6 + i * 1.8, 0, f, RED if ch == "ninja" else BLUE)
			b._sync_bones()
			i += 1
		_look(Vector3(0, 1.5, 9.4), Vector3(0, 0.95, 0), 30.0)
		await _save("turn-" + ch)


func _do_close() -> void:
	_clear()
	_man("tank", -1.15, 0.0, 14.0, BLUE)
	_man("ninja", 0.95, 0.5, 12.0, RED)
	_look(Vector3(-0.1, 1.1, 5.6), Vector3(-0.1, 0.98, 0), 36.0)
	await _save("close")


func _do_colors() -> void:
	_clear()
	var C := preload("res://core/config.gd")
	for i in 8:
		_man("ninja" if i % 2 == 0 else "tank", -4.4 + i * 1.25, 0, 20.0, Color.hex((int(C.PLAYER_PALETTE[i]) << 8) | 0xff))
	_look(Vector3(0, 1.8, 11.0), Vector3(0, 0.95, 0), 30.0)
	await _save("colors")


func _do_silhouette() -> void:
	_clear()
	var i := 0
	for ch in chars:
		for f in [20.0, 90.0, 180.0]:
			_man(ch, -4.2 + i * 1.7, 0, f).silhouette(true)
			i += 1
	_look(Vector3(0, 1.5, 9.4), Vector3(0, 0.95, 0), 32.0)
	await _save("silhouette")


# 줄 세우기: 줄마다 아래로 내려 겹치지 않게 (바닥 없음). 칸 = {ch, q, face?, expr?, air?, tag?, deg?}
func _grid(name: String, rows: Array, dx := 1.9, dy := 2.55, deg := 70.0) -> void:
	_clear()
	var cols := 0
	for r in rows.size():
		cols = maxi(cols, rows[r].size())
	for r in rows.size():
		for c in rows[r].size():
			var e = rows[r][c]
			if e == null:
				continue
			var b := _man(e.ch, (c - (cols - 1) / 2.0) * dx, 0, e.get("deg", deg), RED if e.ch == "ninja" else BLUE)
			b.get_parent().position.y = -r * dy + (0.25 if e.get("air", false) else 0.0)
			b.cground = not e.get("air", false)
			if e.has("setup"):
				e.setup.call(b)
			b.cast_pose(e.q, e.get("expr", "glare"))
			b.scale = b._cast_scale()
			if e.has("tag"):
				_tag(e.tag, (c - (cols - 1) / 2.0) * dx, -r * dy + 2.25, 0.3)
	var h := rows.size() * dy + 0.2
	var w := cols * dx + 0.6
	var fov := 16.0
	var dist: float = maxf(h, w * 9.0 / 16.0) * 0.5 / tan(deg_to_rad(fov / 2.0))
	var cy := -(rows.size() - 1) * dy * 0.5 + 1.05
	_floor(false)
	_look(Vector3(0, cy + dist * 0.06, dist), Vector3(0, cy, 0), fov)
	await _save(name)
	_floor(true)


func _floor(on: bool) -> void:
	for n in world.get_children():
		if n is MeshInstance3D:
			n.visible = on


func _do_moves() -> void:
	for ch in chars:
		var names: Array = CM.MOVES[ch].keys().filter(func(n): return not CM.MOVES[ch][n].has("mir"))
		for page in ceili(names.size() / 6.0):
			var rows := []
			for i in range(page * 6, mini(names.size(), page * 6 + 6)):
				var nm: String = names[i]
				var m := CM.move(ch, nm)
				var air: bool = nm.begins_with("공중") or nm.begins_with("내려 차") or nm.begins_with("방패 내려") or nm == "ninjaWallKick"
				var row := []
				for k in 3:
					var q := CM.base(ch).duplicate()
					if nm == "tankCharge":
						CM.walk(ch, q, 0.1 + k * 0.3, 7.0, Vector2(1, 0))
					if k == 0 and m.W == null:
						row.append(null)
						continue
					CM.mix(q, [m.W, m.S, m.F][k], 1.0, not m.run)
					row.append({"ch": ch, "q": q, "air": air, "tag": nm} if k == 1 else {"ch": ch, "q": q, "air": air})
				if (i - page * 6) % 2 == 0:
					rows.append(row)
				else:
					rows[-1] = rows[-1] + row
			await _grid("moves-%s-%d" % [ch, page], rows, 2.05)
		var pr := []
		for r in 2:
			var ks: Array = CM.POSES[ch][["taunt", "victory"][r]].keys
			var row := []
			for k in ks.size():
				var q := CM.base(ch).duplicate()
				for j in k + 1:
					CM.mix(q, CM.compile(ks[j][1]), 1.0)
				row.append({"ch": ch, "q": q, "expr": ["glare", "win"][r], "deg": 24.0})
			pr.append(row)
		await _grid("poses-" + ch, pr, 1.9, 2.8)


func _do_walk() -> void:
	for ch in chars:
		var run := []
		for k in 8:
			var q := CM.base(ch).duplicate()
			CM.walk(ch, q, k / 8.0, 4.5, Vector2(1, 0))
			run.append({"ch": ch, "q": q, "deg": 80.0, "expr": "idle"})
		var mix := []
		for k in 8:
			var q := CM.base(ch).duplicate()
			var e := {"ch": ch, "deg": 60.0, "expr": "idle", "air": k < 3 or k in [4, 5], "tag": ["오름", "꼭대기", "떨어짐", "착지", "공중제비", "공중 대시", "천천히", "옆걸음"][k]}
			match k:
				0, 1, 2: CM.air(ch, q, [6.0, 0.0, -7.0][k], 0.1)
				3: CM.mix(q, CM.wide(ch, "land", CM.LAND), CM.LAND_K[ch])
				4: CM.mix(q, CM.wide(ch, "tuck", CM.TUCK), 1.0)
				5: CM.mix(q, CM.wide(ch, "dash", CM.AIR_DASH), 1.0)
				6: CM.walk(ch, q, 0.12, 1.2, Vector2(1, 0))
				7: CM.walk(ch, q, 0.12, 4.0, Vector2(0, 1))
			e.q = q
			mix.append(e)
		await _grid("walk-" + ch, [run, mix], 1.75)


func _do_face() -> void:
	var rows := []
	for ch in chars:
		var row := []
		for e in ["idle", "glare", "hit", "fly", "scared", "win"]:
			var q := CM.base(ch).duplicate()
			q[14] -= 0.2 # 얼굴이 보이게 손을 내림
			q[17] -= 0.3
			row.append({"ch": ch, "q": q, "expr": e, "deg": 8.0})
		rows.append(row)
	await _grid("face", rows, 1.45, 2.2)


func _do_fly() -> void:
	for ch in chars:
		var rows := []
		for k in 3:
			var row := []
			for j in 3:
				var q := CM.base(ch).duplicate()
				Launch.fly(ch, q, k, 0.12 + j * 0.11, -1.0, 0.0, [3.0, 0.0, -4.0][j], 1.0)
				row.append({"ch": ch, "q": q, "air": true, "expr": "fly", "deg": 68.0})
			row[1].tag = ["20%", "70%", "120%"][k]
			for j in 2:
				var q := CM.base(ch).duplicate()
				var m: String = ["butt", "face"][j] if k < 2 else "flat"
				var e := {"ch": ch, "q": q, "expr": "hit" if k < 2 else "fly", "deg": [[60.0, 60.0], [10.0, 10.0], [25.0, 80.0]][k][j], "setup": func(b): b.cfly = {"mode": "butt"}}
				if k < 2:
					Launch.ground(ch, q, m, 0.3, 2.0)
				else:
					Launch.flat(ch, q)
					e.air = true
					e.setup = func(b): b.cflat = 0.05
				e.tag = {"butt": "엉덩방아", "face": "얼굴", "flat": "납작"}[m]
				row.append(e)
			rows.append(row)
		await _grid("fly-" + ch, rows, 2.2, 2.6)
	# 기준 그림 (look-fight) 과 같은 자리
	_clear()
	var n := _man("ninja", -1.05, 0.4, 72.0, RED)
	var q := CM.base("ninja").duplicate()
	CM.mix(q, CM.move("ninja", "찌르기").S, 1.0)
	n.cast_pose(q, "glare")
	var t := _man("tank", 1.25, -0.1, -100.0, BLUE)
	q = CM.base("tank").duplicate()
	t.get_parent().position.y = 0.75
	t.cground = false
	Launch.fly("tank", q, 1, 0.1, -1.0, 0.0, 1.0, 1.0)
	t.cast_pose(q, "fly")
	_look(Vector3(-0.3, 1.2, 5.6), Vector3(0.35, 1.35, 0), 46.0)
	await _save("fight")


func _do_cards() -> void:
	var ids := ["fist", "bean", "spring", "weight", "fart", "duck", "pot", "echo", "magnet", "balloon", "plant", "swap"]
	for ch in chars:
		_clear()
		for i in 12:
			for lv in 2:
				var b := _man(ch, -8.0 + (i % 6) * 3.0 + lv * 1.35, (i / 6) * 4.0, 26.0, RED if ch == "ninja" else BLUE)
				b.set_cards([[ids[i], lv + 1, -1]])
				b.cast_pose(b.cq)
			_tag(ids[i], -7.3 + (i % 6) * 3.0, 2.75, (i / 6) * 4.0)
		_look(Vector3(0.2, 5.4, 17.5), Vector3(0.2, 0.7, 2.0), 42.0)
		await _save("cards-" + ch)
		_clear()
		for i in 4:
			var b := _man(ch, -3.0 + i * 2.0, 0, [20.0, 90.0, 180.0, -40.0][i], RED if ch == "ninja" else BLUE)
			b.set_cards([[["fist", 2, -1], ["duck", 1, 1], ["pot", 1, 2], ["plant", 1, -1], ["spring", 1, -1]], [["bean", 1, -1], ["magnet", 1, -1], ["swap", 1, 1], ["fart", 1, -1], ["weight", 1, -1]]][i % 2])
			b.cast_pose(b.cq)
		_look(Vector3(0, 1.7, 9.4), Vector3(0, 1.1, 0), 34.0)
		await _save("cards5-" + ch)
