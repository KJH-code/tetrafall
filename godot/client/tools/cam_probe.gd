# 카메라가 막힌 것 속에 있거나 남의 몸에 덮이는 프레임 세기 (X3): 녹화한 판 (core/replay.gd --rec) 을 가상 시계로 다시 돌리며 프레임마다 재고 표로 남김.
#   xvfb-run -a godot --audio-driver Dummy --rendering-driver opengl3 --fixed-fps 20 --path godot/client -s res://tools/cam_probe.gd -- --replay <파일.rec> --replay-fps 20 --replay-warm 0 --replay-secs 85 --set third=true --probe <표.tsv> [--look rec] [--as 3] [--base <앞 표.tsv>]
# 그리기는 끔 (삼각형에 선을 쏘아 잼). 그래도 진짜 렌더러가 있어야 함: --headless 의 가짜 렌더러는 MultiMesh 조각의 자리를 안 돌려줘 벽·난간이 빠짐
# --look rec: 화면 방향을 녹화한 사람이 보던 쪽으로 (기본은 판 시작 방향 그대로 — replay.sh 의 영상과 같음) · --overview 1: 구경 중이면 우클릭 전체 보기로 · --as: 다른 사람 (id) 눈으로 — 녹화 하나로 여러 시점
# --snap 12.25,30.4 --snap-to <폴더>: 그 시각 (표의 t) 의 화면을 사진으로 (그 앞 SNAP_WARM 프레임부터만 그려서 빠름)
# --yaw 90: 화면 방향을 이 각 (도) 으로 못박음 (정한 벽을 등지게) · --black 2: 이만큼의 프레임마다 그려서 까만 화소의 비율도 잼 (느림, 1분에 2~4분)
# 재는 것 (칸 이름):
#   in    막힌 것 속: "cell" 격자 칸·떨어지는 칸 (난간 윗칸처럼 비치는 칸은 뺌 — 그 안의 기둥은 back 이 봄) · "back" 가까운 뒷면이 화면의 BACK_MIN 넘게 (닫힌 덩어리 안 → 먹선 껍질의 까만 뒷면만 보임) · "mud" 시멘트 면 아래
#   cover 남의 몸이 화면을 덮은 비율 (0~1). 화면 RAYS 칸에 선을 쏘아 몸 조각에 맞은 칸 × 그 화소에 남는 비율 (가까운 몸 깎기 near_cut · 옅게 near_keep). raw = 옅게 하지 않았을 때
#   wall  렌즈 WALL_NEAR 칸 안에서 눈높이까지 솟은 칸이 화면을 덮은 비율 (내려다보이는 단은 뺌, 구멍이 반 넘게 지우는 칸도 뺌)
#   see   내 몸 (머리·가슴·골반) 가운데 단단한 칸에 안 가린 수 (0~3, 비치는 칸과 둥근 구멍 (Cam.HOLE) 이 뚫는 칸은 안 막음)
# 끝에 한 줄 요약. --base 면 앞 표와 같은 프레임끼리 카메라 자리 차이 (둘 다 raw < CALM 이고 막힌 것 속이 아닌 프레임 = 평소)
extends SceneTree

const Co := preload("res://core/coords.gd")
const Cam := preload("res://world/cam_math.gd")
const SpecCam := preload("res://world/spec_cam.gd")
const Batch := preload("res://shaders/batch.gd")
const GhostDepth := preload("res://chars/ghost_depth.gd")

const BACK_RAYS := Vector2i(16, 9) # 뒷면을 재는 선 수
const BACK_NEAR := 1.5 # 칸. 이 안의 메시만 봄
const BACK_MIN := 0.12 # 화면의 이만큼이 가까운 뒷면이면 속
const RAYS := Vector2i(32, 18) # 몸을 재는 선 수
const BODY_NEAR := 6.0 # 이보다 먼 몸은 안 잼 (35% 를 못 덮음)
const WIDE := 0.35 # 덮인 프레임으로 치는 비율
const CALM := 0.02 # 평소 프레임: 남의 몸이 이만큼도 안 덮음
const WALL_NEAR := 3.5 # 칸. 렌즈에서 이 안의 칸이 화면을 덮은 만큼을 잼
const WALL_LOW := 0.4 # 윗면이 렌즈보다 이만큼 넘게 아래인 칸은 앞을 안 가림
const WALL_WIDE := 0.2 # 이만큼 넘게 덮으면 셈
const BLACK := 32 # 이 값 (0~255) 아래면 까만 화소 (먹색 0e0a1a 도 셈: 칸·몸 속에 들면 화면이 껍질의 먹색으로 덮임)
const LIST_EVERY := 10 # 프레임. 메시 목록을 다시 모으는 간격
const PARTS := [1.45, 1.0, 0.6] # 내 몸에서 보는 높이 (칸)
const EPS := 1e-4
const SNAP_WARM := 4 # 프레임. 사진 앞에 미리 그리는 수 (구운 UI·그림자가 자리 잡게)

var opt := {"overview": "", "probe": "", "look": "still", "as": "", "base": "", "snap": "", "snap-to": "", "yaw": "", "black": ""}
var store: Node
var view: Node
var input: Node
var world: Node3D
var replay: Node
var rows: Array = []
var out: FileAccess
var _tris := {} # [메시 id, 표면] → Tri
var _list: Array = []
var _tick := 0
var _yaw = null
var _ui = null


class Tri: # 표면 하나의 삼각형 + 면마다 바깥 방향
	var mesh := TriangleMesh.new()
	var out_ := PackedVector3Array()
	var ok := false

	func _init(m: Mesh, s: int) -> void:
		var a := m.surface_get_arrays(s)
		if a.is_empty() or a[Mesh.ARRAY_VERTEX] == null:
			return
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var f := v
		if a[Mesh.ARRAY_INDEX] != null and not (a[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty():
			f = PackedVector3Array()
			for i in (a[Mesh.ARRAY_INDEX] as PackedInt32Array):
				f.append(v[i])
		if f.size() < 3 or f.size() % 3 != 0:
			return
		ok = mesh.create_from_faces(f)
		for i in range(0, f.size(), 3):
			out_.append((f[i + 2] - f[i]).cross(f[i + 1] - f[i])) # 고도는 시계 방향이 앞면


class Early extends Node: # 녹화한 사람이 보던 쪽으로 (카메라보다 먼저)
	var tool: Object

	func _process(_dt: float) -> void:
		tool._aim()


class Late extends Node: # 카메라를 다 놓은 뒤
	var tool: Object

	func _process(_dt: float) -> void:
		tool._measure()


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	for i in a.size() - 1:
		var k := a[i].trim_prefix("--")
		if opt.has(k):
			opt[k] = a[i + 1]
	store = root.get_node("Store")
	view = root.get_node("View")
	input = root.get_node("PlayerInput")
	root.add_child.call_deferred(load("res://main.tscn").instantiate())
	var e := Early.new()
	e.tool = self
	e.process_priority = -999998 # 재연 시계 바로 뒤
	var l := Late.new()
	l.tool = self
	l.process_priority = 999999
	root.add_child.call_deferred(e)
	root.add_child.call_deferred(l)
	if str(opt.probe) != "":
		out = FileAccess.open(str(opt.probe), FileAccess.WRITE)
		out.store_line("t\tmode\tstage\tmap\tx\ty\tz\tdist\tin\tback\tcover\traw\twho\tsee\tthin\test\twall")


func _aim() -> void:
	if str(opt["as"]) != "" and store.my_id != null and not store.player(int(opt["as"])).is_empty():
		store.my_id = int(opt["as"])
	if str(opt.overview) == "1" and world != null and world.rig != null:
		world.rig.spec.overview = true
	if str(opt.yaw) != "":
		input.set_yaw_pitch(deg_to_rad(float(opt.yaw)), 0.0)
	if str(opt.yaw) != "" or str(opt.look) != "rec":
		return
	var me: Dictionary = store.me()
	if me.is_empty():
		return
	var y := float(me.get("yaw", 0.0))
	_yaw = y if _yaw == null else lerp_angle(_yaw, y, 0.35)
	input.set_yaw_pitch(_yaw, float(me.get("pitch", 0.0)))


func _find() -> bool:
	if world == null:
		world = root.find_child("World", true, false)
	if replay == null:
		for n in root.find_children("*", "Node", true, false):
			if n.get("t_start") != null and n.get("measuring") != null:
				replay = n
	return world != null and replay != null


# 찍을 때만 그림. 이번 프레임 그림은 _process 뒤에 나오므로 다음 프레임 첫머리에 저장
var _snaps: Array = [] # 남은 시각 (작은 것부터)
var _snap_now := ""


func _snap(t: float) -> void:
	if _snap_now != "":
		root.get_texture().get_image().save_png(str(opt["snap-to"]).path_join(_snap_now + ".png"))
		_snap_now = ""
	if str(opt.snap) == "":
		return
	if _snaps.is_empty() and not has_meta("snaps"):
		set_meta("snaps", true)
		_snaps = Array(str(opt.snap).split(",")).map(func(x): return float(x))
		DirAccess.make_dir_recursive_absolute(str(opt["snap-to"]))
	var left: float = INF if _snaps.is_empty() else _snaps[0] - t
	RenderingServer.render_loop_enabled = left < SNAP_WARM / replay.fps
	if left <= 0.5 / replay.fps:
		_snap_now = "%06.2f" % t
		_snaps.pop_front()


# 앞 프레임에 그린 그림의 까만 화소. 그릴 프레임만 켬 (_black_t = 그 그림의 시각)
var _blacks: Array = [] # [비율, 시각]
var _black_t := -1.0
var _black_n := 0


func _black(t: float) -> void:
	if str(opt.black) == "" or not replay.measuring:
		return
	if _black_t >= 0.0:
		var im := root.get_texture().get_image()
		im.convert(Image.FORMAT_RGB8)
		im.resize(160, 90, Image.INTERPOLATE_NEAREST)
		var b := im.get_data()
		var n := 0
		for i in range(0, b.size(), 3):
			n += int(b[i] <= BLACK and b[i + 1] <= BLACK and b[i + 2] <= BLACK)
		_blacks.append([n * 3.0 / b.size(), _black_t])
	_black_n += 1
	var on := _black_n % int(opt.black) == 0
	_black_t = t if on else -1.0
	RenderingServer.render_loop_enabled = on


func _measure() -> void:
	if not _find():
		return
	_black((load("res://core/net.gd").virt - replay.t_start) / 1000.0)
	_snap((load("res://core/net.gd").virt - replay.t_start) / 1000.0)
	if replay.done:
		_finish()
		return
	if not replay.measuring or world.rig == null or _papered():
		return
	var rig: Node3D = world.rig
	var cam: Camera3D = rig.cam
	var e := cam.position
	var g := Vector3(e.x, -e.z, e.y) # 게임 좌표
	var st: Dictionary = store.state
	var inside := ""
	var pieces := SpecCam.cells_of(st.get("pieces", []))
	var see := 0
	var wires: Dictionary = rig.wires(st)
	var block := Cam.blocker(world.solid_at, pieces, wires)
	if block.call(g.x, g.y, g.z):
		inside = "cell"
	elif st.get("site") is Dictionary and g.z < float(st.site.get("z", -1.0)) and g.x > 0 and g.y > 0 and g.x < world.field.x and g.y < world.field.y:
		inside = "mud"
	var back := _back(cam)
	if inside == "" and back[0] > BACK_MIN:
		inside = "back:" + str(back[1])
	var c := _cover(cam)
	var mine = world.bodies.shown.get(store.my_id)
	if mine != null and view.mode != "spectate":
		for h: float in PARTS:
			var v: Vector3 = mine + Vector3(0, 0, h) - g
			if Cam.ray(g, v.normalized(), v.length(), Cam.unholed(block, rig.hole, g) if rig.get("hole") != null and rig.hole != null else block) >= v.length():
				see += 1
	var thin := []
	for id in rig.thin:
		thin.append("%s:%.2f" % [id, rig.thin[id].k])
	var spot := Vector3(rig.eye.x, rig.eye.y, rig.eye.z) # 흔들림을 뺀 카메라 자리 (앞 표와 견주는 것)
	var row := {"t": (load("res://core/net.gd").virt - replay.t_start) / 1000.0, "mode": str(view.mode), "stage": str(view.victory_stage), "map": world.map_id_of(st), "at": spot, "in": inside, "cover": c[0], "raw": c[1], "see": see, "wall": _wall(cam, g, block, rig)}
	rows.append(row)
	if out != null:
		out.store_line("%.3f\t%s\t%s\t%s\t%.4f\t%.4f\t%.4f\t%.2f\t%s\t%.2f\t%.3f\t%.3f\t%s\t%d\t%s\t%.3f\t%.3f" % [row.t, row.mode, row.stage, row.map, spot.x, spot.y, spot.z, float(rig.tp_dist) if rig.tp_dist != null else -1.0, inside if inside != "" else "-", back[0], c[0], c[1], c[2], see, ",".join(thin), rig.get("veil_sum") if rig.get("veil_sum") != null else 0.0, row.wall])


# 렌즈 가까이의 칸이 덮은 비율. 몸 둘레 원 안은 앞을 막는 칸이, 원 밖은 렌즈 코앞의 칸이 지워짐 (shaders/hole.gdshaderinc hole_cut 과 같은 뜻)
func _wall(cam: Camera3D, g: Vector3, block: Callable, rig: Node3D) -> float:
	var tall := func(x: float, y: float, z: float) -> bool: return floorf(z) + 1.0 > g.z - WALL_LOW and block.call(x, y, z)
	var solid := tall
	var open := tall
	var at := Vector2.ZERO
	var r := Vector2.ZERO
	if rig.hole != null:
		var H := Cam.HOLE
		var foot: Vector3 = rig.hole
		var mid := cam.global_transform.affine_inverse() * Co.gxyz(foot.x, foot.y, maxf(0.0, foot.z) + float(H.mid))
		if mid.z < -0.1:
			at = Vector2(mid.x, mid.y) / -mid.z
			r = Vector2(H.r[0], H.r[1]) / -mid.z * (float(H.edge) + 1.0) / 2.0
		solid = func(x: float, y: float, z: float) -> bool:
			var c := Vector3(floorf(x), floorf(y), floorf(z)) + Vector3.ONE * 0.5
			return tall.call(x, y, z) and (c.z + 0.5 <= maxf(0.0, foot.z) + float(H.over[0]) or g.distance_to(c) > (float(H.near[0]) + float(H.near[1])) / 2.0)
		open = Cam.unholed(solid, foot, g)
	var n := 0
	for d in _dirs(cam, RAYS):
		var l := cam.global_basis.inverse() * d
		var in_ := r.x > 0.0 and ((Vector2(l.x, l.y) / -l.z - at) / r).length() < 1.0
		n += int(Cam.ray(g, Vector3(d.x, -d.z, d.y), WALL_NEAR, open if in_ else solid) < WALL_NEAR)
	return float(n) / (RAYS.x * RAYS.y)


# 판 사이 쪽·표지 (ui/round_page.gd) 가 화면을 다 덮음: 뒤의 판은 안 보임
func _papered() -> bool:
	if _ui == null:
		_ui = root.find_child("Ui", true, false)
		if _ui == null:
			for n in root.find_children("*", "", true, false):
				if "round_page" in n and "cover_page" in n:
					_ui = n
	var pg = _ui.round_page.page if _ui != null and _ui.round_page != null else null
	return pg != null and pg.visible and absf(pg.position.x) < 1.0


# ---- 가까운 뒷면
func _gather() -> void:
	_list = []
	var stack: Array[Node] = [world]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n in [world.bodies, world.fx_root, world.get("vm"), world.ghost_aim, world.marks, world.light_fx] or n is Viewport or n is CanvasItem:
			continue
		if n is MeshInstance3D or n is MultiMeshInstance3D:
			_list.append(n)
		stack.append_array(n.get_children())


static func _closed(m: Material) -> bool: # 뒷면을 안 그리는 재질인가 (양면 그물·뒤집은 껍질은 뺌)
	if m is ShaderMaterial:
		var code: String = (m as ShaderMaterial).shader.code if (m as ShaderMaterial).shader != null else ""
		return not (code.contains("cull_disabled") or code.contains("cull_front") or code.contains("POSITION") or code.contains("VERTEX.y =") or code.contains("VERTEX.y +="))
	return m is BaseMaterial3D and (m as BaseMaterial3D).cull_mode == BaseMaterial3D.CULL_BACK


var _closed_of := {} # 재질 id → bool


func _is_closed(m: Material) -> bool:
	if m == null:
		return true
	var id := m.get_instance_id()
	if not _closed_of.has(id):
		_closed_of[id] = _closed(m)
	return _closed_of[id]


func _tri(m: Mesh, s: int) -> Tri:
	var k := [m.get_instance_id(), s]
	if not _tris.has(k):
		_tris[k] = Tri.new(m, s)
	return _tris[k]


func _dirs(cam: Camera3D, n: Vector2i) -> PackedVector3Array:
	var ty := tan(deg_to_rad(cam.fov) / 2.0)
	var tx := ty * 16.0 / 9.0
	var o := PackedVector3Array()
	for j in n.y:
		for i in n.x:
			o.append(cam.basis * Vector3(((i + 0.5) / n.x * 2.0 - 1.0) * tx, (1.0 - (j + 0.5) / n.y * 2.0) * ty, -1.0).normalized())
	return o


# [화면에서 가까운 뒷면이 먼저 보이는 비율, 그 메시 이름]
func _back(cam: Camera3D) -> Array:
	if _tick % LIST_EVERY == 0:
		_gather()
	_tick += 1
	var e := cam.global_position
	var near := []
	for n in _list:
		if not is_instance_valid(n) or not (n as Node3D).is_visible_in_tree():
			continue
		var gi := n as GeometryInstance3D
		var mm: MultiMesh = (n as MultiMeshInstance3D).multimesh if n is MultiMeshInstance3D else null
		var mesh: Mesh = mm.mesh if mm != null else (n as MeshInstance3D).mesh
		if mesh == null or (n is MeshInstance3D and (n as MeshInstance3D).skin != null):
			continue
		var box := mesh.get_aabb().grow(BACK_NEAR)
		var xfs := []
		if mm == null:
			xfs.append(gi.global_transform)
		else:
			var cnt := mm.instance_count if mm.visible_instance_count < 0 else mm.visible_instance_count
			for i in cnt:
				xfs.append(gi.global_transform * mm.get_instance_transform(i))
		for xf: Transform3D in xfs:
			if absf(xf.basis.determinant()) < 1e-9:
				continue
			var inv := xf.affine_inverse()
			var o := inv * e
			if not box.has_point(o):
				continue
			for s in mesh.get_surface_count():
				var mat: Material = (n as MeshInstance3D).get_active_material(s) if mm == null else gi.material_override if gi.material_override != null else mesh.surface_get_material(s)
				if not _is_closed(mat):
					continue
				var t := _tri(mesh, s)
				if t.ok:
					var nc = (mat as ShaderMaterial).get_shader_parameter("near_cut") if mat is ShaderMaterial else null
					near.append([t, inv.basis, o, signf(xf.basis.determinant()), n, nc if nc is Vector2 else Vector2.ZERO])
	if near.is_empty():
		return [0.0, ""]
	var hit := 0.0
	var names := {}
	var dirs := _dirs(cam, BACK_RAYS)
	for d in dirs:
		var from := cam.near / d.dot(-cam.basis.z) # 가까운 자름 면부터 (그 앞의 앞면은 안 그려짐)
		var best := BACK_NEAR
		var keep := 0.0
		var who = null
		for q in near:
			var l: Vector3 = q[1] * d
			var o: Vector3 = q[2] + l * from
			var h: Dictionary = q[0].mesh.intersect_ray(o, l)
			if h.is_empty():
				continue
			var at: float = from + (h.position - o as Vector3).length() / l.length()
			var cut: Vector2 = q[5]
			if cut.y > 0.0 and at <= cut.x: # 눈앞이라 안 그려지는 자리
				continue
			if at < best:
				best = at
				keep = 1.0 if cut.y <= 0.0 else clampf((at - cut.x) / (cut.y - cut.x), 0.0, 1.0)
				who = q[4] if (q[0].out_[h.face_index] as Vector3).dot(l) * q[3] > EPS * l.length() * (q[0].out_[h.face_index] as Vector3).length() else null
		if who != null:
			hit += keep
			var up := (who as Node).get_parent()
			var nm := "%s/%s" % [up.get_script().resource_path.get_file() if up.get_script() != null else str(up.name), (who as Node).name]
			names[nm] = int(names.get(nm, 0)) + 1
	var top := ""
	for k in names:
		if top == "" or names[k] > names[top]:
			top = k
	return [hit / dirs.size(), top]


# ---- 남의 몸이 덮은 비율: [남은 화소까지 친 것, 옅게 안 했을 때, 가장 많이 덮은 사람]
func _cover(cam: Camera3D) -> Array:
	var ty := tan(deg_to_rad(cam.fov) / 2.0)
	var tx := ty * 16.0 / 9.0
	var dirs := _dirs(cam, RAYS)
	var got := PackedFloat32Array()
	got.resize(dirs.size())
	var raw := PackedFloat32Array()
	raw.resize(dirs.size())
	var e := cam.global_position
	var ci := cam.global_transform.affine_inverse()
	var tops := {}
	for id in world.bodies.nodes:
		if store.my_id != null and int(id) == int(store.my_id) or (view.mode == "spectate" and view.spectate_target != null and int(id) == int(view.spectate_target)):
			continue
		var n: Dictionary = world.bodies.nodes[id]
		if not (n.root as Node3D).visible or not (n.body as Node3D).visible or (n.root as Node3D).global_position.distance_to(e) > BODY_NEAR:
			continue
		var body: Node3D = n.body
		for b in _batches(body):
			var mat := GhostDepth.inner(b.mi.material_override) as ShaderMaterial # 반투명 (무적·유령화) 이면 안쪽 재질
			if mat == null and b.mi.mesh.get_surface_count() > 0:
				mat = b.mi.mesh.surface_get_material(0) as ShaderMaterial
			var nc = mat.get_shader_parameter("near_cut") if mat != null else null
			var nk = mat.get_shader_parameter("near_keep") if mat != null else null
			for p: MeshInstance3D in b.pieces:
				if p.mesh == null or not b.shown(p) or not p.is_inside_tree():
					continue
				var xf := p.global_transform
				var det := xf.basis.determinant()
				if absf(det) < 1e-9:
					continue
				# 화면에서 이 조각이 든 네모 안의 선만
				var lo := Vector2(INF, INF)
				var hi := Vector2(-INF, -INF)
				var box := p.mesh.get_aabb()
				var ahead := false
				for i in 8:
					var c := ci * (xf * box.get_endpoint(i))
					ahead = ahead or c.z < 0.0
					var s := Vector2(c.x / tx, -c.y / ty) / maxf(-c.z, 0.05)
					lo = lo.min(s)
					hi = hi.max(s)
				if not ahead or hi.x < -1.0 or hi.y < -1.0 or lo.x > 1.0 or lo.y > 1.0:
					continue
				var i0 := clampi(floori((lo.x + 1.0) / 2.0 * RAYS.x), 0, RAYS.x - 1)
				var i1 := clampi(ceili((hi.x + 1.0) / 2.0 * RAYS.x), 0, RAYS.x - 1)
				var j0 := clampi(floori((lo.y + 1.0) / 2.0 * RAYS.y), 0, RAYS.y - 1)
				var j1 := clampi(ceili((hi.y + 1.0) / 2.0 * RAYS.y), 0, RAYS.y - 1)
				var inv := xf.affine_inverse()
				var o := inv * e
				for s in p.mesh.get_surface_count():
					var t := _tri(p.mesh, s)
					if not t.ok:
						continue
					for j in range(j0, j1 + 1):
						for i in range(i0, i1 + 1):
							var r := j * RAYS.x + i
							var l := inv.basis * dirs[r]
							var h := t.mesh.intersect_ray(o, l)
							if h.is_empty() or t.out_[h.face_index].dot(l) * det > 0.0:
								continue
							var at := (h.position - o as Vector3).length() / l.length()
							var k := 1.0
							if nc is Vector2 and nc.y > 0.0:
								k = clampf((at - nc.x) / (nc.y - nc.x), 0.0, 1.0)
							if raw[r] < k:
								raw[r] = k
								tops[id] = int(tops.get(id, 0)) + 1
							got[r] = maxf(got[r], minf(k, float(nk) if nk != null else 1.0))
	var a := 0.0
	var b := 0.0
	for i in got.size():
		a += got[i]
		b += raw[i]
	var who := "-"
	for id in tops:
		if who == "-" or tops[id] > tops[int(who)]:
			who = str(id)
	return [a / got.size(), b / raw.size(), who]


static func _batches(body: Node3D) -> Array:
	return body.find_children("*", "", true, false).filter(func(n): return n.get_script() == Batch and n.mi != null)


# ---- 요약
func _finish() -> void:
	if out == null and rows.is_empty():
		return
	var by := {}
	for r in rows:
		var k := "%s %s" % [r.map, r.mode if r.stage in ["lobby", ""] else "%s·%s" % [r.mode, r.stage]]
		var o: Array = by.get_or_add(k, [0, 0, 0, 0, 0])
		o[0] += 1
		o[1] += int(r["in"] != "")
		o[2] += int(r.cover > WIDE)
		o[3] += int(r.raw > WIDE)
		o[4] += int(r.see == 0 and r.mode == "third")
	print("[카메라] %s · 프레임 %d" % [str(OS.get_cmdline_user_args()[OS.get_cmdline_user_args().find("--replay") + 1]).get_file(), rows.size()])
	var sum := [0, 0, 0, 0, 0]
	for k in by:
		print("  %-26s 프레임 %5d · 막힌 것 속 %4d · 몸이 %d%% 넘게 %4d (그대로 두면 %4d) · 내 몸이 칸에 다 가림 %4d" % [k, by[k][0], by[k][1], int(WIDE * 100), by[k][2], by[k][3], by[k][4]])
		for i in 5:
			sum[i] += by[k][i]
	var soft := []
	for id in world.rig.get("_frame_done") if world.rig.get("_frame_done") != null else {}:
		var n := instance_from_id(id) as Node
		if n != null:
			soft.append("%s/%s" % [n.get_parent().get_script().resource_path.get_file(), n.get_class()])
	if not soft.is_empty():
		print("  눈앞에서 지우는 기둥 노드: %s" % ", ".join(soft))
	print("  합: 프레임 %d · 막힌 것 속 %d · 덮임 %d (그대로 두면 %d) · 내 몸 가림 %d" % sum)
	var walls := rows.filter(func(r): return r.mode == "third").map(func(r): return r.wall)
	walls.sort()
	if not walls.is_empty():
		print("  3인칭에서 가까운 칸이 덮은 화면: 99%% 값 %.0f%% · 가장 큼 %.0f%% · %.0f%% 넘는 프레임 %d / %d" % [walls[walls.size() * 99 / 100] * 100.0, walls[-1] * 100.0, WALL_WIDE * 100.0, walls.filter(func(v): return v > WALL_WIDE).size(), walls.size()])
	if not _blacks.is_empty():
		_blacks.sort_custom(func(a, b): return a[0] > b[0])
		print("  까만 화소: 그린 프레임 %d · 절반 넘음 %d · 가장 큰 셋 %s" % [_blacks.size(), _blacks.filter(func(b): return b[0] > 0.5).size(), ", ".join(_blacks.slice(0, 3).map(func(b): return "%.1f%% (%.2f초)" % [b[0] * 100.0, b[1]]))])
	if out != null:
		out.close()
		out = null
	if str(opt.base) != "":
		_compare(str(opt.base))
	rows = []


func _compare(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		print("  앞 표 없음: " + path)
		return
	var old := {}
	while not f.eof_reached():
		var q := f.get_line().split("\t")
		if q.size() >= 14:
			old[q[0]] = q
	var most := 0.0
	var most_t := 0.0
	var n := 0
	var far := 0
	for r in rows:
		var c = old.get("%.3f" % r.t)
		if c == null or c[8] != "-" or r["in"] != "" or float(c[11]) > CALM or r.raw > CALM:
			continue
		n += 1
		var d: float = (r.at as Vector3).distance_to(Vector3(float(c[4]), float(c[5]), float(c[6])))
		far += int(d > 0.01)
		if d > most:
			most = d
			most_t = r.t
	print("  앞 표와 견주기 (평소 프레임 %d): 자리 차이 최대 %.4f칸 (%.2f초) · 0.01칸 넘음 %d" % [n, most, most_t, far])
