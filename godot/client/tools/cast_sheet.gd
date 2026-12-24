# 네 캐릭터 새 몸 견본 (B1): 서버 없이 몸만 세워 사진 — 기준 그림 docs/remake/look-menu.jpg·look-fight.jpg 와 나란히 볼 것
#   timeout 120 xvfb-run -a $G --path godot/client --audio-driver Dummy --rendering-driver opengl3 --resolution 1280x720 -s res://tools/cast_sheet.gd -- --out <폴더> [--what turn,silhouette,moves,fly,cards,face,walk,close]
# turn 앞·비스듬·옆·뒤 · silhouette 먹 실루엣 · moves 동작마다 준비·타격·따라감 · fly 피해 20·70·120 의 날아가기·착지·납작 · cards 카드 12장 × 1·2단 + 5장 + 열두 장 한꺼번에
# face 표정 6개 · walk 걷기·점프 여덟 장 · close 메뉴 그림과 같은 자리 · lineup 네 명 한 줄 (앞·옆·뒤) · duo 건축가·갈고리 크게 · sil60 키 60px 먹 실루엣 · tris 삼각형 수. --char 로 하나만
extends SceneTree

const Body := preload("res://chars/body.gd")
const G3 := preload("res://shaders/g3.gd")
const CM := preload("res://chars/cast_moves.gd")
const CK := preload("res://chars/cast_config.gd")
const Launch := preload("res://chars/launch_pose.gd")
const RED := Color("e5402f")
const BLUE := Color("3f7fe0")
const TINT := {"ninja": RED, "tank": BLUE, "builder": Color("3fae5a"), "hook": Color("d6336c")}
# 줄 세울 때의 자세 (밑 자세 위에 덮음): 건축가는 왕망치를 어깨에, 갈고리는 뚫어뻥을 번쩍 — 기준 그림 look-menu 와 같은 몸짓
const SHOW := {
	"builder": {"pel": [0.02, 0, -0.02], "pr": [0, -4, 0], "ch": [0, -8, 8], "hd": [0, 4, 0], "hR": [0.16, -0.46, -0.1], "hL": [0.1, 0.42, -0.26], "eL": [-0.8, 1, 0.1], "fR": [-0.02, -0.21, 0], "fL": [0.05, 0.21, 0], "tR": [0, -28, 0], "tL": [0, 26, 0]},
	"hook": {"pel": [0, 0, -0.03], "pr": [0, 2, -8], "ch": [-4, 4, -14], "hd": [6, 0, 6], "hR": [0.16, -0.42, 0.02], "hL": [0.16, 0.3, -0.28], "eL": [-0.6, 1, 0], "fR": [-0.1, -0.15, 0], "fL": [0.14, 0.13, 0], "tR": [0, -34, 0], "tL": [0, 12, 0]},
}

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
			_man(ch, -3.6 + i * 1.8, 0, f, TINT[ch])
			i += 1
		_look(Vector3(0, 1.5, 9.4), Vector3(0, 0.95, 0), 30.0)
		await _save("turn-" + ch)


func _do_close() -> void:
	_clear()
	_man("tank", -1.15, 0.0, 14.0, BLUE)
	_man("ninja", 0.95, 0.5, 12.0, RED)
	_look(Vector3(-0.1, 1.1, 5.6), Vector3(-0.1, 0.98, 0), 36.0)
	await _save("close")


# 줄 세울 자세로 세운 몸
func _show(ch: String, x: float, z: float, face: float) -> Node3D:
	var b := _man(ch, x, z, face, TINT[ch])
	var q := CM.base(ch).duplicate()
	CM.mix(q, CM.compile(SHOW.get(ch, {})), 1.0)
	b.cast_pose(q, "idle")
	return b


# 네 명 한 줄: 앞 (look-menu 와 같은 거리)·옆·뒤
func _do_lineup() -> void:
	for v in [["front", 14.0], ["side", 90.0], ["back", 194.0]]:
		_clear()
		for i in CK.CHARS.size():
			_show(CK.CHARS[i], [-0.7, -2.72, 1.3, 3.2][i], 0.0, v[1])
		_look(Vector3(0, 1.25, 7.6), Vector3(0, 1.08, 0), 34.0)
		await _save("lineup-" + v[0])


func _do_duo() -> void:
	for ch in ["builder", "hook"]:
		_clear()
		var i := 0
		for f in [12.0, 90.0, 192.0]:
			_show(ch, -2.05 + i * 2.05, 0.0, f)
			i += 1
		_look(Vector3(0, 1.2, 6.8), Vector3(0, 1.08, 0), 32.0)
		await _save("duo-" + ch)


# 화면에서 키가 60px 인 먹 실루엣 (앞·뒤·옆, 쉬는 자세와 줄 세울 자세) + 그 그림을 4배로
func _do_sil60() -> void:
	_clear()
	_floor(false)
	var bg := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(200, 200)
	bg.mesh = qm
	bg.position = Vector3(0, 0, -20)
	bg.material_override = G3.basic_material(Color("ffd84a"))
	stage.add_child(bg)
	for i in CK.CHARS.size():
		for j in 4:
			var b: Node3D = _show(CK.CHARS[i], (i - 1.5) * 2.6, 0, [14.0, 194.0, 90.0, 194.0][j]) if j < 3 else _man(CK.CHARS[i], (i - 1.5) * 2.6, 0, 194.0)
			b.get_parent().position.y = (1.5 - j) * 2.9 - 1.0
			b.silhouette(true)
	var fov := 10.0
	_look(Vector3(0, 0, 1.9 * 720.0 / 60.0 * 0.5 / tan(deg_to_rad(fov / 2.0))), Vector3.ZERO, fov) # 키 1.9m = 60px
	await _save("sil60")
	var im := Image.load_from_file(out_dir.path_join("sil60.png"))
	var cut := im.get_region(Rect2i(440, 170, 400, 380))
	cut.resize(1200, 1140, Image.INTERPOLATE_NEAREST)
	cut.save_png(out_dir.path_join("sil60-x3.png"))
	_floor(true)


func _do_tris() -> void:
	_clear()
	for ch in chars:
		var b := _man(ch, 0, 0, 0)
		var n := 0
		for mi in b.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh != null and mi.layers != 0 and mi.visible:
				n += mi.mesh.get_faces().size() / 3
		print("삼각형 %s %d" % [ch, n])


func _do_colors() -> void:
	_clear()
	var C := preload("res://core/config.gd")
	for i in 8:
		_man(CK.CHARS[i % CK.CHARS.size()], -4.4 + i * 1.25, 0, 20.0, Color.hex((int(C.PLAYER_PALETTE[i]) << 8) | 0xff))
	_look(Vector3(0, 1.8, 11.0), Vector3(0, 0.95, 0), 30.0)
	await _save("colors")


func _do_silhouette() -> void:
	_clear()
	var i := 0
	for ch in chars:
		for f in [20.0, 90.0, 180.0]:
			_man(ch, (i - chars.size() * 1.5 + 0.5) * 1.75, 0, f).silhouette(true)
			i += 1
	_look(Vector3(0, 1.5, 4.8 * chars.size()), Vector3(0, 0.95, 0), 32.0)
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
			var b := _man(e.ch, (c - (cols - 1) / 2.0) * dx, 0, e.get("deg", deg), TINT[e.ch])
			b.get_parent().position.y = -r * dy + float(e.get("z", 0.25 if e.get("air", false) else 0.0))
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
		var names: Array = CM.MOVES[CM.own(ch)].keys().filter(func(n): return not CM.MOVES[CM.own(ch)][n].has("mir"))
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
			var ks: Array = CM.POSES[CM.own(ch)][["taunt", "victory"][r]].keys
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
			var e := {"ch": ch, "deg": 60.0, "expr": "idle", "air": k < 3 or k in [4, 5], "tag": ["오름", "정점", "떨어짐", "착지", "공중제비", "공중 대시", "천천히", "옆걸음"][k]}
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
				row.append(e)
			rows.append(row)
		await _grid("fly-" + ch, rows, 2.2, 3.0)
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
	Launch.fly("tank", q, 1, 0.215, -1.0, 0.0, 1.0, 1.0)
	t.cast_pose(q, "fly")
	_look(Vector3(-0.3, 1.2, 5.6), Vector3(0.35, 1.35, 0), 46.0)
	await _save("fight")


func _do_cards() -> void:
	var ids: Array = load("res://chars/card_props.gd").IDS
	for ch in chars:
		var rows := []
		for r in 3:
			var row := []
			for i in 4:
				for lv in 2:
					var id: String = ids[r * 4 + i]
					var e := {"ch": ch, "q": CM.base(ch).duplicate(), "expr": "idle", "deg": -42.0 if id in ["weight", "fart", "plant"] else 28.0, "setup": func(b): b.set_cards([[id, lv + 1, lv + 1 if id in ["duck", "pot"] else -1]])}
					if id in ["weight", "fart", "plant"]:
						e.deg = 128.0
					if lv == 0:
						e.tag = id
					row.append(e)
			rows.append(row)
		await _grid("cards-" + ch, rows, 1.75, 2.75)
		var five := [[["fist", 2, -1], ["duck", 1, 1], ["pot", 1, 1], ["plant", 1, -1], ["spring", 1, -1]], [["bean", 1, -1], ["magnet", 1, -1], ["swap", 1, 1], ["fart", 1, -1], ["weight", 1, -1]]]
		rows = []
		for k in 2:
			var row := []
			for d in [20.0, 80.0, 150.0]:
				row.append({"ch": ch, "q": CM.base(ch).duplicate(), "expr": "idle", "deg": d, "setup": func(b): b.set_cards(five[k])})
			var q := CM.base(ch).duplicate()
			CM.mix(q, CM.move(ch, "주먹" if ch == "tank" else "찌르기").S, 1.0)
			row.append({"ch": ch, "q": q, "deg": 70.0, "setup": func(b): b.set_cards(five[k])})
			row.append({"ch": ch, "q": CM.base(ch).duplicate(), "expr": "scared", "deg": 30.0, "setup": func(b):
				b.set_cards([["pot", 2, k]] if k == 0 else [["duck", 2, 0]])
				b.set_balloons(3 - k)})
			rows.append(row)
		await _grid("cards5-" + ch, rows, 2.3, 3.2)
	var twelve := ids.map(func(id): return [id, 1, 1 if id in ["duck", "pot", "swap", "balloon"] else -1])
	var all := []
	for ch in chars: # 열두 장을 한 몸에: 앞·옆·뒤
		for d in [20.0, 90.0, 160.0]:
			all.append({"ch": ch, "q": CM.base(ch).duplicate(), "expr": "idle", "deg": d, "setup": func(b): b.set_cards(twelve)})
	await _grid("cards12", [all.slice(0, 6), all.slice(6)] if all.size() > 6 else [all], 2.0, 3.0)


# 1인칭: 쉬는 손·걷기·타격·차기 (판 위에 겹친 실제 viewmodel.gd) + 팔이 덮은 화면 비율을 찍음
func _do_fp() -> void:
	_clear()
	var VM := load("res://chars/viewmodel.gd")
	for ch in chars:
		var b := _man(ch, 0, 60, 0, TINT[ch])
		_look(Vector3(0, 1.6, 6), Vector3(0, 1.2, 0), 70.0)
		var vm = VM.new()
		root.add_child(vm)
		await process_frame
		var names: Array = ["rest"] + CM.MOVES[CM.own(ch)].keys().filter(func(n): return not CM.MOVES[CM.own(ch)][n].has("mir"))
		for nm in names:
			b.cq = CM.base(ch).duplicate()
			b.cur_act = null
			if nm != "rest":
				b.cur_act = {"move": nm, "phase": "strike"}
				CM.mix(b.cq, CM.move(ch, nm).S, 1.0)
				b.cground = nm != "내려 차기"
			for i in 12:
				vm.update(b, true, 0.05)
				await process_frame
			await RenderingServer.frame_post_draw
			var im: Image = vm.view.get_texture().get_image()
			var n := 0
			for y in range(0, im.get_height(), 4):
				for x in range(0, im.get_width(), 4):
					n += 1 if im.get_pixel(x, y).a > 0.5 else 0
			print("1인칭 %s %s 팔 %.1f%%" % [ch, nm, 100.0 * n / (ceili(im.get_height() / 4.0) * ceili(im.get_width() / 4.0))])
			if nm in ["rest", "찌르기", "앞차기", "올려 차기", "내려 차기", "주먹", "방패 올려치기", "tankCharge", "tankSlam"]:
				await _save("fp-%s-%s" % [ch, {"rest": "0rest", "찌르기": "1jab", "앞차기": "2kick", "올려 차기": "3high", "내려 차기": "4dive", "주먹": "1punch", "방패 올려치기": "2up", "tankCharge": "3charge", "tankSlam": "4slam"}[nm]])
		vm.free()
		_clear()


# 초상 (ui/portrait.gd) 과 대기실 큰 캐릭터 칸 (ui/char_stage.gd) 에서 새 몸이 안 잘리는지
func _do_ui() -> void:
	_clear()
	_floor(false)
	var layer := CanvasLayer.new()
	layer.layer = 50
	root.add_child(layer)
	var bg := ColorRect.new()
	bg.color = Color("ffd447")
	bg.size = Vector2(1280, 720)
	layer.add_child(bg)
	var P := load("res://ui/portrait.gd")
	if root.find_children("*", "", true, false).filter(func(n): return n.get_script() == P).is_empty():
		root.add_child(P.new())
	var i := 0
	for ch in chars:
		for full in [false, true]:
			var t: Texture2D = null
			for k in 60:
				t = P.tex(ch, TINT[ch], 220, full)
				if t != null:
					break
				await process_frame
			var r := TextureRect.new()
			r.texture = t
			r.position = Vector2(10 + (i % 2) * 170, 10 + (i / 2) * 176)
			r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			r.size = Vector2(165, 165)
			layer.add_child(r)
			print("초상 %s %s %s" % [ch, "전신" if full else "얼굴", t.get_size() if t != null else "없음"])
			i += 1
	var x := 360
	for ch in chars:
		var s = load("res://ui/char_stage.gd").new()
		s.position = Vector2(x, 60 if chars.size() < 3 else 140)
		s.size = Vector2(340, 560) if chars.size() < 3 else Vector2(225, 400)
		layer.add_child(s)
		s.show_char(ch, TINT[ch])
		x += 370 if chars.size() < 3 else 229
	for k in 40:
		await process_frame
	await _save("ui")
	layer.free()
	_floor(true)


# 실제 길 (이벤트 → body.pose) 로 돈 움직임을 3프레임 (0.05초) 마다 한 칸씩: 걷기 시작 → 멈춤 · 콤보 · 점프 · 날아갔다 일어남
func _do_motion() -> void:
	var C := preload("res://core/config.gd")
	var EM := preload("res://chars/ext_motion.gd")
	for ch in chars:
		var now := [20.0]
		EM.clock = func(): return now[0]
		var rows := []
		for r in 4:
			var b := Body.new()
			b.build(ch, RED)
			var p := {"id": 7, "alive": true, "x": 0.0, "y": 0.0, "z": 0.0, "yaw": 0.0}
			var set_: Array = C.BASIC_ATTACKS[ch].chain
			var hits := {} # 프레임 → 이벤트
			if r == 1:
				var f := 4
				for n in mini(3, set_.size()):
					hits[f] = {"type": "attack", "who": 7, "char": ch, "n": n + 1, "air": false, "name": set_[n].name, "windup": set_[n].windup}
					f += int(round(float(set_[n].windup) * 0.06))
					hits[f] = {"type": "swing", "who": 7}
					f += int(round(float(set_[n].rec) * 0.06)) - 2
			var row := []
			var step: int = [3, 3, 3, 6][r]
			for f in 14 * step + 20:
				now[0] += 1.0 / 60.0
				var k := f - 20 # 앞 20프레임은 자세 굳히기
				if k >= 0:
					match r:
						0: p.x += 4.5 / 60.0 if k < 30 else 0.0
						2:
							p.z = maxf(0.0, 5.6 * k / 60.0 - 9.0 * pow(k / 60.0, 2.0))
							p.x += 3.0 / 60.0 if k < 36 else 0.0
							if k == 14:
								b.on_event({"type": "airJump", "who": 7})
						3:
							if k == 2:
								p.stunned = true
								b.on_event({"type": "launch", "who": 7, "by": 9, "power": 9.0, "dx": -1.0, "dy": 0.0, "damage": 70.0})
							if k > 11:
								var t := (k - 11) / 60.0
								p.z = maxf(0.0, 4.2 * t - 8.0 * t * t)
								p.x -= 6.0 / 60.0 if p.z > 0.0 else 0.0
							if k == 56:
								p.stunned = false
					if hits.has(k):
						b.on_event(hits[k])
				b.pose(p, now[0] * 1000.0)
				if k >= 0 and k % step == 0:
					row.append({"ch": ch, "q": b.cq.duplicate(), "expr": b.cface_now, "deg": 72.0, "air": not b.cground, "z": p.z})
			rows.append(row)
			b.free()
		EM.clock = Callable()
		await _grid("motion-" + ch, rows, 1.45, 2.9)


# 메아리 주먹: 이벤트 하나로 먹 그림자가 그 자리에 나와 같은 주먹을 치는지 (타격 순간)
func _do_echo() -> void:
	_clear()
	var i := 0
	for ch in chars:
		var b := _man(ch, -2.2 + i * 3.6, 0, 74.0, TINT[ch])
		b.pid = 7
		b.posed = true
		b.on_event({"type": "echo", "who": 7, "x": -1.3 + i * 3.6, "y": 0.5, "z": 0.0, "yaw": deg_to_rad(-16.0), "n": 1, "air": false})
		i += 1
	_look(Vector3(0.4, 1.6, 9.0), Vector3(0.4, 1.0, 0), 32.0)
	await create_timer(0.1).timeout
	await _save("echo")
	await create_timer(0.5).timeout
	await _save("echo-after")
