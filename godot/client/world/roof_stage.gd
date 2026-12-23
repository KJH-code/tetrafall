# 메뉴·대기실 뒤 3D 무대 (W1): 옥상 (roof_view.gd 를 그대로 씀) + 도시 + 블록 더미 앞에 선 사람들. title/title.gd 가 만들고 매 프레임 step 을 부름 (docs/remake/interfaces.md 6절).
# 메뉴 = 닌자·탱크 고정 + 뒤에 건축가·갈고리 먹 실루엣. 대기실 = 온 사람들 (화면 왼쪽 절반 — 오른쪽은 말칸). 기준 그림 docs/remake/look-menu.jpg, 자리·수치 WC.STAGE
extends Node3D

const C := preload("res://core/config.gd")
const Co := preload("res://core/coords.gd")
const WC := preload("res://world/world_config.gd")
const PR := preload("res://core/print_config.gd")
const City := preload("res://world/roof_city.gd")
const RoofView := preload("res://world/roof_view.gd")
const CHARS := "res://chars/chars.gd"
const ID0 := -9000 # 몸 번호 (Store 의 사람 번호와 안 겹치게)

var cam := Camera3D.new()
var screen := "menu"
var low := false
var roof := RoofView.new()
var people := {} # 자리 번호 → {want: {id, char, color}, body, key, spot: {x, y, z, yaw}, shade}
var G3 = null
var Chars = null
var t := 0.0
var still := false # 움직임 줄이기
var bench: MeshInstance3D = null


func setup(opts: Dictionary) -> void:
	screen = str(opts.get("screen", "menu"))
	low = bool(opts.get("low", false))
	G3 = load("res://shaders/g3.gd")
	Chars = load(CHARS)
	var view = get_node_or_null("/root/View")
	still = view != null and bool(view.settings.get("reducedMotion", false))
	var S: Dictionary = WC.STAGE
	G3.apply_theme(self, null, low)
	G3.set_field(self, S.w, S.d)
	G3.set_shadows(self, not low and (view == null or view.settings.get("shadows", true) != false))
	roof.low = low
	add_child(roof)
	roof.update({"map": {"id": WC.ROOF_MAP}, "field": {"w": S.w, "d": S.d, "h": C.GRID_H}, "roof": {"edge": 0, "warn": null, "rails": rails(S.w, S.d), "props": props()}}, 0.0)
	_blocks()
	var ex := City.Parts.new()
	City.clothes(ex, at(S.cloth[0]), at(S.cloth[1]), S.cloth[2], 1, WC.CITY.cloth, 1.1)
	_mesh(ex)
	var tw := City.Parts.new()
	for i in S.towers.size():
		var q: Array = S.towers[i]
		City.tower(tw, Vector2(q[0] + S.w / 2.0, q[1]), q[2], q[3], q[4], 20 + i)
	var tm := _mesh(tw)
	tm.material_override = roof.city.material_override
	tm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if screen == "lobby":
		var B: Dictionary = S.row
		var b := City.Parts.new() # 뒷줄이 올라서는 낮은 단
		b.box(at(Vector3(B.x + B.back_dx, B.back_y + 0.1, B.back_z / 2.0)), Vector3(B.gap * B.n + 0.3, 1.1, B.back_z), Co.color(S.bench), Basis(), ["-z"])
		bench = _mesh(b)
		bench.visible = false
	add_child(cam)
	cam.fov = S.fov
	cam.near = WC.CAM_CLIP[0]
	cam.far = WC.CAM_CLIP[1]
	_cam()
	var post := preload("res://world/print_post.gd").new()
	post.set_on(post.wanted(low))
	add_child(post)
	if screen == "menu":
		for i in S.spots.size():
			var p: Array = S.spots[i]
			_want(i, {"id": ID0 - i, "char": p[0], "color": Co.color(p[4])}, {"x": p[1], "y": p[2], "z": 0.0, "yaw": p[3]}, false)
		for i in S.shade.size():
			var p: Array = S.shade[i]
			_want(10 + i, {"id": ID0 - 10 - i, "char": p[0], "color": PR.INK}, {"x": p[1], "y": p[2], "z": p[3], "yaw": p[4]}, true)


# 판 가운데 줄 기준 자리 → 게임 좌표
static func at(v: Vector3) -> Vector3:
	return Vector3(v.x + float(WC.STAGE.w) / 2.0, v.y, v.z)


# 뒤쪽 난간만 (앞은 카메라 자리라 비움): "-" = 아무것도 안 그림
static func rails(w: int, d: int) -> String:
	var gaps := {}
	for c in RoofView.start_gaps(w, d):
		gaps[c] = true
	var s := ""
	for i in RoofView.rail_count(w, d):
		var c := RoofView.rail_xy(i, w, d)
		s += "0" if gaps.has(c) and c.y == d - 1 else ("1" if c.y > d / 2 else "-")
	return s


static func props() -> Array:
	var out := []
	for p in WC.STAGE.props:
		var q: Dictionary = p.duplicate()
		q.x = p.x + int(WC.STAGE.w) / 2
		out.append(q)
	return out


# 대기실 자리: 앞줄 n 명까지, 넘으면 뒷줄 (낮은 단 위, 앞줄 사이로 보이게)
static func row_spots(count: int) -> Array:
	var B: Dictionary = WC.STAGE.row
	var out := []
	var front := mini(count, int(B.n))
	for i in count:
		var back: bool = i >= front
		var n := count - front if back else front
		var k := i - front if back else i
		var o := k - (n - 1) / 2.0
		out.append({"x": B.x + o * float(B.gap) + (float(B.back_dx) if back else 0.0), "y": B.back_y if back else B.y + 0.12 * absf(o), "z": B.back_z if back else 0.0, "yaw": -o * float(B.yaw)})
	return out


# list: [{id, char, color (Color)}]. 메뉴는 닌자·탱크 고정이라 안 씀
func set_people(list: Array) -> void:
	if screen != "lobby":
		return
	var spots := row_spots(list.size())
	for i in list.size():
		_want(i, list[i], spots[i], false)
	for i in people.keys():
		if i >= list.size():
			if people[i].body != null:
				people[i].body.queue_free()
			people.erase(i)
	if bench != null:
		bench.visible = list.size() > int(WC.STAGE.row.n)


func _want(i: int, w: Dictionary, spot: Dictionary, shade: bool) -> void:
	var q: Dictionary = people.get(i, {"body": null, "key": "", "since": t, "root": null})
	q.want = w
	q.spot = spot
	q.shade = shade
	people[i] = q


func step(dt: float) -> void:
	t += dt
	var built := false
	var now := Time.get_ticks_msec() * 1.0
	for i in people:
		var q: Dictionary = people[i]
		var key := "%s|%s" % [q.want.char, q.want.color]
		if q.key != key and not built: # 한 프레임에 몸 하나 (8명이 한꺼번에 들어와도 안 끊기게)
			built = true
			if q.body != null:
				q.body.queue_free()
			q.body = Chars.make_body(str(q.want.char), q.want.color)
			q.key = key
			q.since = t
			q.inked = false
			add_child(q.body)
		if q.body == null:
			continue
		var g := at(Vector3(q.spot.x, q.spot.y, q.spot.z))
		var yaw: float = -PI / 2.0 + float(q.spot.yaw)
		q.body.position = Co.gpos(g)
		q.body.rotation.y = Co.rot_y(yaw)
		if q.shade and q.inked and still:
			continue
		q.body.pose({"id": ID0 - i, "alive": true, "x": g.x, "y": g.y, "z": g.z, "yaw": yaw, "emote": C.EMOTE_CHAR if taunting(i, (t - q.since) * 1000.0) and not q.shade else -1.0}, now)
		if q.shade and (not q.inked or not q.body.has_method("silhouette")):
			q.inked = true
			_ink(q.body)
	_cam()


# 차례로 한 번씩 뽐냄 (i 번째 사람, 선 뒤 ms)
static func taunting(i: int, ms: float) -> bool:
	var T: Array = WC.STAGE.taunt_ms
	var period: float = float(T[0]) + float(T[1]) * 2.0
	var u := fposmod(ms - float(T[0]) * 0.3 - i * float(T[1]), period)
	return ms > float(T[0]) * 0.3 + i * float(T[1]) and u < float(C.EMOTE_MS)


# 먹 실루엣: B1 몸이면 body.silhouette, 아니면 재질을 먹색 하나로
func _ink(body: Node3D) -> void:
	if body.has_method("silhouette"):
		body.silhouette(true)
		return
	var m = G3.basic_material(PR.INK)
	for n in body.find_children("*", "GeometryInstance3D", true, false):
		(n as GeometryInstance3D).material_override = m


func _cam() -> void:
	var S: Dictionary = WC.STAGE
	var a := at(S.cam[0])
	if not still:
		a += Vector3(sin(t * TAU / float(S.sway[2])) * float(S.sway[0]), 0, sin(t * TAU / float(S.sway[2]) * 1.7) * float(S.sway[1]))
	cam.look_at_from_position(Co.gpos(a), Co.gpos(at(S.cam[1])), Vector3.UP)


func _mesh(p: City.Parts) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = p.mesh()
	n.material_override = roof.prop_mesh.material_override
	add_child(n)
	return n


# 블록 더미
func _blocks() -> void:
	var B: Dictionary = WC.STAGE.blocks[screen]
	var cells := []
	for k in B:
		for c in B[k]:
			var kc := Co.color(PR.PIECE[k])
			kc.s *= float(WC.STAGE.sat)
			cells.append([at(Vector3(c[0] + 0.5, c[1] + 0.5, c[2] + 0.5)), kc])
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = G3.print_piece_mesh()
	mm.instance_count = cells.size()
	for i in cells.size():
		mm.set_instance_transform(i, Transform3D(Basis(), Co.gpos(cells[i][0])))
		mm.set_instance_color(i, cells[i][1])
	var n := MultiMeshInstance3D.new()
	n.multimesh = mm
	n.material_override = G3.print_piece_material({"ink": PR.INK_PX.stack})
	add_child(n)
