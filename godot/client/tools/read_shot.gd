# 판 화면이 읽히는지 보는 견본 (V1): 같은 장면 (4명·8명) 을 네 방향 × 실제 3인칭 카메라 (world/cam_rig.gd) 로 찍어 한 장 (read.png) 으로 붙이고, 사람 둘레·도시 점을 숫자로 잼
#   xvfb-run -a -s "-screen 0 1920x1080x24" godot --path godot/client --audio-driver Dummy --rendering-driver opengl3 --resolution 1280x720 -s res://tools/read_shot.gd -- --out <폴더> [--what read,colors,perf] [--n 4,8] [--no-check]
# --what (쉼표로 여럿, 기본 read,colors):
#   read    네 방향 사진 (read-4-back.png …) + 한 장 read.png + 숫자 read.json. 방향 = back 해를 등짐 · sun 해를 마주 봄 · left·right 해가 왼쪽·오른쪽
#   colors  역광에서 8색 사람을 가까이 (colors.png) + 색마다 가장 어두운 큰 면의 색 차이
#   perf    4명 장면 역광의 프레임 간격·CPU 중앙값
# 숫자가 기준 (core/print_config.gd READ) 에 못 미치면 종료 코드 1 (--no-check 면 알리기만). 어느 화소가 누구인지는 같은 자리를 단색으로 한 번 더 그려서 앎
extends "res://tools/roof_shot.gd"

const PR := preload("res://core/print_config.gd")

const DIRS := {"back": 90.0, "sun": -90.0, "left": 180.0, "right": 0.0} # 보는 쪽 (도, 게임 좌표). 해는 −y·−x 쪽
const PANEL := Vector2i(960, 540) # 붙인 사진 한 칸
const TILE := 12 # 점 대비를 재는 네모 한 변 (화소)
const FIELD := {4: 14, 8: 19}
# 나 (1) 를 가운데 두고 [앞으로, 오른쪽으로, 캐릭터, 몸 방향 (보는 쪽에서 돌린 각)]
const CAST := [[0.0, 0.0, "ninja", 0.0], [1.5, 0.0, "tank", PI], [3.4, 1.9, "ninja", 2.4], [4.2, -2.0, "tank", -2.2], [2.6, 3.6, "tank", 2.8], [5.6, 0.6, "ninja", 3.0], [6.6, -3.4, "ninja", -2.6], [2.4, -3.8, "tank", -1.8]]

var counts: Array = [4, 8]
var strict := true
var rows: Array = [] # {n, dir, edge, hue, city, thing, cover, tall}
var _mats := {}


func _init() -> void:
	what = ["read", "colors"]


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	strict = not a.has("--no-check")
	if a.has("--n"):
		counts = Array(a[a.find("--n") + 1].split(",")).map(func(s): return int(s))
	super()


# ---- 장면
static func men_at(n: int, c: Vector2, yaw: float) -> Array: # [x, y, 캐릭터, 몸 방향]
	var f := Vector2.from_angle(yaw)
	var r := Vector2(f.y, -f.x)
	var out := []
	for i in n:
		var q: Array = CAST[i]
		var at: Vector2 = c + f * q[0] + r * q[1]
		out.append([at.x, at.y, q[2], yaw + q[3]])
	return out


func _scene(n: int, yaw: float) -> void:
	var w: int = FIELD[n]
	var c := Vector2(w, w) / 2.0 - Vector2.from_angle(yaw) * (1.6 if n == 4 else 3.0)
	var men := []
	var pts := men_at(n, c, yaw)
	for i in n:
		men.append(_man(i + 1, pts[i][2], pts[i][0], pts[i][1], pts[i][3], {"damage": 20.0 * i}))
	var f := Vector2.from_angle(yaw)
	var r := Vector2(f.y, -f.x)
	var cell := func(a: float, b: float, z: int) -> Array:
		var p := c + f * a + r * b
		return [clampi(floori(p.x), 1, w - 2), clampi(floori(p.y), 1, w - 2), z]
	var far := 5.4 if n == 4 else 8.4
	var stack := {"L": [cell.call(far, -3.0, 0), cell.call(far, -4.0, 0), cell.call(far, -4.0, 1)], "S": [cell.call(far, 3.2, 0), cell.call(far, 4.2, 0), cell.call(far, 4.2, 1)], "J": [cell.call(far - 1.0, 4.2, 0)]}
	var t: Array = cell.call(3.2, 0.4, 4)
	var pieces := [_piece(1, "T", [t, [t[0] + 1, t[1], 4], [t[0] - 1, t[1], 4], [t[0], t[1] - 1, 4]], 0, 1200.0)]
	var inp: Node = root.get_node("PlayerInput")
	inp.yaw = yaw
	inp.pitch = 0.0
	await _roof(w, fake_roof(w, {RV.rail_index(w / 2 + 2, w - 1, w, w): "2", RV.rail_index(w - 1, 3, w, w): "2"}), men, pieces, stack, 24)
	world.rig.third_reset()
	await _go(10)


# 판의 진짜 카메라로 프레임을 보냄 (print_shot 의 _shot·_show 는 자기 카메라를 켬)
func _go(k: int) -> void:
	var inp: Node = root.get_node("PlayerInput")
	var y: float = inp.yaw
	for i in k:
		world.rig.cam.make_current()
		inp.yaw = y
		inp.pitch = 0.0
		_no_labels()
		await process_frame


# 이름표는 이 사진에서 안 봄 (둘레 화소를 덮음). bodies 가 매 프레임 다시 켜서 visible 대신 그리는 층을 비움
func _no_labels() -> void:
	for id in world.bodies.nodes:
		for c in world.bodies.nodes[id].root.get_children():
			if c != world.bodies.nodes[id].body:
				_unlayer(c)


func _unlayer(n) -> void:
	if n is VisualInstance3D:
		n.layers = 0
	if n is Node:
		for c in n.get_children():
			_unlayer(c)


func _snap() -> Image:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	return img


# ---- 단색 그림: 화소가 무엇인지. 사람 = (255, 번호 × 20, 0) · 도시 = 파랑 · 판 안 물건 = 초록 · 바닥 = 짙은 초록 · 철망 = 흰색 (뺌) · 그 밖 = 하늘
func _mat(k: Color) -> Material:
	if not _mats.has(k):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.albedo_color = k
		_mats[k] = m
	return _mats[k]


func _paint(n: Node, k: Color, keep: Array) -> void:
	if n is GeometryInstance3D:
		keep.append([n, n.material_override])
		n.material_override = _mat(k)
	for c in n.get_children():
		_paint(c, k, keep)


func _mask(hide_me := false) -> Image:
	var keep := []
	var rv = world.roof_view
	_paint(rv, Color8(0, 255, 0), keep)
	_paint(world.grid_view, Color8(0, 255, 0), keep)
	_paint(world.pieces_view, Color8(0, 255, 0), keep)
	for m in [rv.city, rv.body]:
		m.material_override = _mat(Color8(0, 0, 255))
	world.grid_view.floor_mesh.material_override = _mat(Color8(0, 128, 0))
	rv.wire.material_override = _mat(Color.WHITE)
	for id in world.bodies.nodes:
		_paint(world.bodies.nodes[id].body, Color8(255, int(id) * 20, 0), keep)
	var sky: Node3D = world.get_node("G3Env/Sky")
	var post_on: bool = world.post.visible
	var aa := root.msaa_3d
	var me: Node3D = world.bodies.nodes[1].root
	sky.visible = false
	world.post.visible = false
	world.set_process(false) # 자리·카메라가 그대로 멈춤
	root.msaa_3d = Viewport.MSAA_DISABLED
	if hide_me:
		me.visible = false
	await process_frame
	await process_frame
	var img: Image = await _snap()
	me.visible = true
	root.msaa_3d = aa
	world.set_process(true)
	world.post.visible = post_on
	sky.visible = true
	for e in keep:
		e[0].material_override = e[1]
	return img


# 단색 화소 → 0 하늘·그 밖, 1~8 사람, 20 도시, 21 물건, 22 바닥, 23 뺌
static func kind(r: int, g: int, b: int) -> int:
	if r > 240 and b < 15:
		var id := roundi(g / 20.0)
		return id if id >= 1 and id <= 8 and absi(g - id * 20) < 8 else 0
	if r < 15 and g < 15 and b > 240:
		return 20
	if r < 15 and b < 15:
		return 21 if g > 240 else 22 if absi(g - 128) < 12 else 0
	return 23 if r > 240 and g > 240 and b > 240 else 0


static func kinds(mask: Image) -> PackedByteArray:
	var d := mask.get_data()
	var out := PackedByteArray()
	out.resize(mask.get_width() * mask.get_height())
	for i in out.size():
		var j := i * 3
		if d[j] > 0 or d[j + 1] > 0 or d[j + 2] > 0:
			out[i] = kind(d[j], d[j + 1], d[j + 2])
	return out


# ---- 재기 (순수 계산: 화소 배열만 봄 — tests/comic/test_read.gd 가 가짜 그림으로 확인)
static func lum(d: PackedByteArray, i: int) -> float:
	return (0.2126 * d[i * 3] + 0.7152 * d[i * 3 + 1] + 0.0722 * d[i * 3 + 2]) / 255.0


# 사람마다 둘레를 가로·세로로 훑음: edge = 윤곽 띠 (바깥 0~6px) 에서 가장 튀는 화소와 그 바깥 배경 (8~14px) 의 밝기 차, hue = 몸 안쪽 (3~12px) 평균색과 배경 평균색의 거리 (0~1.7). 배경이 도시인 둘레만 (all 이면 전부)
static func people(img: Image, k: PackedByteArray, step := 3) -> Dictionary:
	var w := img.get_width()
	var h := img.get_height()
	var d := img.get_data()
	var sum := {} # 번호 → [edge 합, hue 합, 수, 도시 앞 edge 합, 도시 앞 수]
	for axis in 2:
		var lines := h if axis == 0 else w
		var length := w if axis == 0 else h
		var stride := 1 if axis == 0 else w
		for l in range(0, lines, step):
			var base := l * w if axis == 0 else l
			for t in range(16, length - 16):
				var id := k[base + t * stride]
				if id < 1 or id > 8:
					continue
				for s: int in [-1, 1]:
					if k[base + (t + s) * stride] == id:
						continue
					var bgk := k[base + (t + s * 11) * stride]
					if (bgk >= 1 and bgk <= 8) or bgk == 23 or k[base + (t - s * 8) * stride] != id:
						continue
					var bg := 0.0
					var bc := Vector3.ZERO
					for q in range(8, 15):
						var i: int = base + (t + s * q) * stride
						bg += lum(d, i) / 7.0
						bc += Vector3(d[i * 3], d[i * 3 + 1], d[i * 3 + 2]) / 7.0 / 255.0
					var e := 0.0
					for q in range(1, 7):
						e = maxf(e, absf(lum(d, base + (t + s * q) * stride) - bg))
					var ic := Vector3.ZERO
					for q in range(3, 13):
						var i: int = base + (t - s * q) * stride
						ic += Vector3(d[i * 3], d[i * 3 + 1], d[i * 3 + 2]) / 10.0 / 255.0
					var S: Array = sum.get_or_add(id, [0.0, 0.0, 0, 0.0, 0])
					S[0] += e
					S[1] += ic.distance_to(bc)
					S[2] += 1
					if bgk == 20:
						S[3] += e
						S[4] += 1
	var out := {}
	for id in sum:
		var S: Array = sum[id]
		if S[2] >= 40:
			out[id] = {"edge": S[0] / S[2], "hue": S[1] / S[2], "n": S[2], "city": S[3] / S[4] if S[4] >= 20 else -1.0, "city_n": S[4]}
	return out


# 점 대비: 한 종류로만 찬 TILE × TILE 네모마다 밝기의 흩어짐 (표준편차) → 가운데값과 위 1/4 값, 평균 밝기
static func dots(img: Image, k: PackedByteArray, want: int) -> Dictionary:
	var w := img.get_width()
	var h := img.get_height()
	var d := img.get_data()
	var sd: Array = []
	var ml := 0.0
	for y in range(0, h - TILE, TILE):
		for x in range(0, w - TILE, TILE):
			if k[y * w + x] != want or k[(y + TILE) * w + x + TILE] != want or k[(y + TILE / 2) * w + x + TILE / 2] != want:
				continue
			var s := 0.0
			var s2 := 0.0
			var ok := true
			for j in range(0, TILE):
				for i in range(0, TILE, 2):
					var p := (y + j) * w + x + i + (j & 1)
					if k[p] != want:
						ok = false
						break
					var v := lum(d, p)
					s += v
					s2 += v * v
				if not ok:
					break
			if ok:
				var n := TILE * TILE / 2.0
				sd.append(sqrt(maxf(0.0, s2 / n - s * s / n / n)))
				ml += s / n
	if sd.is_empty():
		return {"mid": 0.0, "top": 0.0, "lum": 0.0, "n": 0}
	sd.sort()
	return {"mid": sd[sd.size() / 2], "top": sd[sd.size() * 3 / 4], "lum": ml / sd.size(), "n": sd.size()}


# 기준에 못 미친 것 (없으면 빈 목록)
static func short_of(r: Dictionary) -> Array:
	var R: Dictionary = PR.READ
	var out := []
	if r.edge < float(R.min_edge):
		out.append("사람 둘레와 배경의 명암 차 %.2f < %.2f" % [r.edge, R.min_edge])
	if r.hue < float(R.min_hue):
		out.append("몸 색과 배경의 색 차 %.2f < %.2f" % [r.hue, R.min_hue])
	if r.city.mid > r.thing.mid * float(R.max_city):
		out.append("도시 점 대비 %.3f > 물건 %.3f × %.2f" % [r.city.mid, r.thing.mid, R.max_city])
	if r.cover > 0.5:
		out.append("앞 사람을 %d%% 가림" % (r.cover * 100))
	if r.tall < float(R.tall[0]) or r.tall > float(R.tall[1]):
		out.append("내 키 화면의 %.1f%% (기준 %d~%d%%)" % [r.tall * 100, roundi(R.tall[0] * 100), roundi(R.tall[1] * 100)])
	return out


static func count(k: PackedByteArray, id: int) -> int:
	return k.count(id)


func _do_read() -> void:
	var panels := []
	for n: int in counts:
		for dir: String in DIRS:
			await _scene(n, deg_to_rad(DIRS[dir]))
			var img: Image = await _snap()
			img.save_png(out_dir.path_join("read-%d-%s.png" % [n, dir]))
			saved += 1
			panels.append(img)
			var mask: Image = await _mask()
			var k := kinds(mask)
			var alone := kinds(await _mask(true))
			var ps := people(img, k)
			var worst := {"edge": 9.0, "hue": 9.0, "city": 9.0}
			for id: int in ps:
				worst.edge = minf(worst.edge, ps[id].edge)
				worst.hue = minf(worst.hue, ps[id].hue)
				if ps[id].city >= 0.0:
					worst.city = minf(worst.city, ps[id].city)
			var city := dots(img, k, 20)
			var thing := dots(img, k, 21)
			var top := -1
			var low_y := 0
			for i in k.size():
				if k[i] == 1:
					top = i / img.get_width() if top < 0 else top
					low_y = i / img.get_width()
			var row := {"n": n, "dir": dir, "edge": worst.edge, "edge_city": worst.city, "hue": worst.hue, "city": city, "thing": thing,
				"cover": 1.0 - float(count(k, 2)) / maxf(1.0, count(alone, 2)), "tall": float(low_y - top) / img.get_height(), "people": ps.size()}
			rows.append(row)
			print("판 사진 %d명 %-5s 둘레 차 %.2f (도시 앞 %.2f) · 몸색 차 %.2f · 도시 점 %.3f/%.3f 명암 %.2f · 물건 점 %.3f/%.3f 명암 %.2f · 앞 사람 가림 %d%% · 내 키 %.1f%%" % [n, dir, row.edge, row.edge_city, row.hue,
				city.mid, city.top, city.lum, thing.mid, thing.top, thing.lum, row.cover * 100, row.tall * 100])
			for e in short_of(row):
				print("   못 미침: %s" % e)
				if strict:
					errors.lines.append("%d명 %s: %s" % [n, dir, e])
	var sheet := Image.create(PANEL.x * 4, PANEL.y * counts.size(), false, Image.FORMAT_RGB8)
	for i in panels.size():
		var p: Image = panels[i].duplicate()
		p.resize(PANEL.x, PANEL.y, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(p, Rect2i(Vector2i.ZERO, PANEL), Vector2i(i % 4 * PANEL.x, i / 4 * PANEL.y))
	sheet.save_png(out_dir.path_join("read.png"))
	saved += 1
	FileAccess.open(out_dir.path_join("read.json"), FileAccess.WRITE).store_string(JSON.stringify(rows, " "))


# 역광에서 등을 보이는 8색 (4색씩 두 줄, 닌자·탱크 번갈아)
func _do_colors() -> void:
	var w := 14
	var men := []
	for i in 8:
		men.append(_man(i + 1, ["ninja", "tank"][(i + i / 4) % 2], 9.4 - (i % 4) * 1.35 + (i / 4) * 0.6, 7.4 - (i / 4) * 1.5, PI / 2.0 + 0.35 * (i % 3 - 1), {"z": 0.0}))
	store.my_id = null
	await _roof(w, fake_roof(w), men, [], {}, 40)
	_aim(Vector3(7.4, 11.6, 2.3), Vector3(7.4, 6.0, 0.9), 42.0)
	for i in 10:
		cam.make_current()
		_no_labels()
		await process_frame
	var img: Image = await _snap()
	img.save_png(out_dir.path_join("colors.png"))
	saved += 1


func _do_perf() -> void:
	await _scene(4, deg_to_rad(DIRS.sun))
	var t: Array = []
	var cpu := _cpu()
	var last := Time.get_ticks_usec()
	for i in PERF_FRAMES:
		await _go(1)
		var now := Time.get_ticks_usec()
		t.append((now - last) / 1000.0)
		last = now
	cpu = _cpu() - cpu
	t.sort()
	print("판 사진 프레임 중앙값 %.1f ms · CPU %.1f ms (%s)" % [t[t.size() / 2], cpu * 10.0 / PERF_FRAMES, _info()])
