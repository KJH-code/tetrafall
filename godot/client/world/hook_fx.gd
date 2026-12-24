# 갈고리 (render.js hookThrowRope·hookRope·hookCancel·updateRopes·blockGrab·blockSlam·updateGrabs):
# F 밧줄: 던짐 (던진 쪽으로 늘어지며 뻗음) → 걸림 (팽팽, 퉁 떨림) → 감김 (느슨해지며 손으로), 빗나가거나 끊기면 바로 감김
# R 덩어리: 뽑기 예고 (제자리 덜덜) → 끌려와 머리 위에서 모양 그대로 빙빙 → 앞으로 내려찍어 박힘 (필드 밖이면 떨어져 사라짐)
# 만화 판 (둘째 조각 F1): 분홍 줄넘기 + 뚫어뻥 컵. 땅 F 머리 위로 (hookOver) · 공중 F 매달리기 (hookZip) · R 빙글빙글 (hookSwing) — 줄이 붙은 자리·둘레 줄·바닥 화살표·글자. 뽑은 물건은 world/slab_view.gd
# 밧줄은 손 (G2 몸 hands[1]) 에서. 밧줄 모양은 매 프레임 튜브를 새로 (밧줄은 몇 개뿐)
extends Node3D

const C := preload("res://core/config.gd")
const Co := preload("res://core/coords.gd")
const WC := preload("res://world/world_config.gd")
const Cells := preload("res://world/cells.gd")
const Tex := preload("res://world/chunk_tex.gd")
const CrateLook := preload("res://world/crate_look.gd")
const FXC := preload("res://fx/fx_config.gd")
const City := preload("res://world/roof_city.gd")
const Marks := preload("res://world/marks.gd")
const SlabView := preload("res://world/slab_view.gd")
const PR := preload("res://core/print_config.gd")
const Toon := preload("res://shaders/g3.gd")

var effects = null # G5 fx/effects.gd
var marks = null # world/marks.gd
var bodies = null # world/bodies.gd
var make_mat = null # Callable(Color) -> Material (G3 툰)
var piece_colors: Dictionary = C.SHAPE_COLORS
var my_view_on := func() -> bool: return false # 내 1인칭 (덩어리를 높이·반투명)
var ropes := [] # {who, target, block, miss, t0, fly_ms, land_at, caught, land_from, tip, chain}
var grabs := {} # who -> {node, mats, from, t0, ms, size, slam, chain, pulled}
var spins := [] # 갈고리 스핀 평타: 갈고리 끝이 그리는 흰 원호 {who, arc, mat, head, t0, start, last, sweep} (render.js spinArc)
var spin_pend := {} # who -> 준비 중인 평타가 갈고리 스핀 (attack 의 windup 있음 → swing 에 원호)
var slides := {} # id -> {from, to, t0, ms} 끌려오는 몸 (World.shown_pos 가 읽음)
var _rope_mat: Material
var _head_mat: Material
var turns := {} # 갈고리 id → {t0, ms, target, line, arrow} 도는 중
var zips := {} # 갈고리 id → {until, line}
var fx_node = null # fx/fx.gd (비면 묶음 fx 에서 찾음 — 테스트가 직접 넣음)
var _pink: Material # 줄넘기 줄
var _cup_mesh: ArrayMesh
var _stick_mesh: ArrayMesh # 빙글빙글: 얼굴에 붙은 뚫어뻥 (자루까지)
var _arrow_mesh: ArrayMesh
var _arcs_mesh: ArrayMesh
var _spin_mesh: ArrayMesh
var warm_nodes: Array = [] # 재질 미리 그리기 (world/warm_comic.gd) 가 훑을 숨은 노드


func _ready() -> void:
	Store.game_event.connect(on_event)
	var R: Dictionary = FXC.ROPE
	_pink = Toon.toon_material(Co.color(R.color), {"ink": PR.INK_PX.stack})
	_cup_mesh = cup_parts().mesh()
	_cup_mesh.surface_set_material(0, Toon.toon_material(Color.WHITE, {"vertex_color": true, "ink": PR.INK_PX.stack}))
	_stick_mesh = cup_parts(R.whirl.stick).mesh()
	_stick_mesh.surface_set_material(0, _cup_mesh.surface_get_material(0))
	_arrow_mesh = arrow_mesh()
	_arcs_mesh = arcs_mesh()
	_spin_mesh = arcs_mesh(R.spin)
	var c := make_chain(true)
	_line(c.mesh, [Vector3.ZERO, Vector3(0, 1, 0), Vector3(0, 2, 0)], R.r)
	warm_nodes = [c.mesh, c.head, _arrow()]
	for n in warm_nodes:
		n.visible = false


static func is_comic() -> bool:
	return bool(Store.state.get("comic", false))


# 이 사람의 뚫어뻥이 줄 끝에 나가 있는가 (그동안 손에는 줄만 쥠 — 하나가 둘로 보이지 않게)
func cup_out(id: int) -> bool:
	return turns.has(id) or ropes.any(func(r): return r.who != null and int(r.who) == id)


func _step_cups() -> void:
	if bodies == null:
		return
	for id in bodies.nodes:
		var b = bodies.nodes[id].body
		if b != null and "cweapon" in b and b.char_id == "hook":
			b.cweapon = 0.001 if cup_out(int(id)) else 1.0


# 줄 끝의 컵 (게임 좌표, z = 날아가는 쪽, 원점 = 컵 입구): 빨간 고무 컵 + 줄을 묶은 꼭지 (long 만큼 더 긴 자루)
static func cup_parts(long := 0.0) -> City.Parts:
	var R: Dictionary = FXC.ROPE
	var p := City.Parts.new()
	var cup := Co.color(R.cup)
	var cup2 := Co.color(R.cup2)
	p.tube(Vector3(0, 0, -0.07), Vector3.ZERO, 0.2, 0.22, 10, cup2)
	p.tube(Vector3(0, 0, -0.2), Vector3(0, 0, -0.07), 0.13, 0.19, 10, cup)
	p.tube(Vector3(0, 0, -0.27), Vector3(0, 0, -0.2), 0.06, 0.13, 10, cup)
	p.tube(Vector3(0, 0, -0.38 - long), Vector3(0, 0, -0.25), 0.05, 0.06, 6, Co.color(R.stick))
	return p


# 던질 쪽 바닥 화살표 (게임 좌표 +x 쪽, 노랑 + 먹 테)
static func arrow_mesh() -> ArrayMesh:
	var A: Array = FXC.ROPE.arrow
	var up := Vector3(0, 0, 1)
	var p := City.Parts.new()
	for q in [[0.07, 0.0, Co.color(FXC.COL.ink)], [0.0, 0.015, Co.color(FXC.ROPE.arrow_col)]]:
		var g: float = q[0] # 먹 테 두께
		var z: float = q[1]
		var w: float = float(A[2]) * 0.4
		var neck: float = float(A[1]) - 0.75
		p.face([Vector3(A[0] - g, -w - g, z), Vector3(neck, -w - g, z), Vector3(neck, w + g, z), Vector3(A[0] - g, w + g, z)], up, q[2])
		p.face([Vector3(neck - g, -float(A[2]) - g * 1.6, z), Vector3(float(A[1]) + g * 1.6, 0, z), Vector3(neck - g, float(A[2]) + g * 1.6, z)], up, q[2])
	var m := p.mesh()
	m.surface_set_material(0, _flat())
	return m


# 도는 것 뒤에 끌리는 초승달 줄 (게임 좌표, 원점 = 갈고리 발밑, 도는 것이 +x 에 있고 뒤 = 시계 방향). 비스듬히 세운 띠라 위에서도 옆에서도 보임
static func arcs_mesh(list: Array = FXC.ROPE.arcs) -> ArrayMesh:
	var p := City.Parts.new()
	var seg := 18
	for q in list: # [반지름, 높이, 폭, 처음 각, 끝 각]
		var lean := Vector2(0.7, 0.7)
		for k in seg:
			var pts := []
			var edge := []
			for u in [float(k) / seg, float(k + 1) / seg]:
				var a := -lerpf(float(q[3]), float(q[4]), u)
				var w: float = float(q[2]) * pow(1.0 - u, 0.8) * 0.5 + 0.004
				var out := Vector3(cos(a), sin(a), 0)
				var mid: Vector3 = out * float(q[0]) + Vector3(0, 0, float(q[1]))
				var side := out * lean.x + Vector3(0, 0, lean.y)
				pts.append([mid - side * w, mid + side * w])
				edge.append([mid - side * (w + 0.035) , mid + side * (w + 0.035)])
			var n := Vector3(0, 0, 1)
			p.face([edge[0][0], edge[0][1], edge[1][1], edge[1][0]], n, Co.color(FXC.COL.ink))
			for sg in [-1.0, 1.0]: # 종이색 면을 먹 테 앞뒤로 살짝 띄움
				var nrm: Vector3 = (pts[0][1] - pts[0][0]).cross(pts[1][0] - pts[0][0]).normalized() * 0.008 * sg
				p.face([pts[0][0] + nrm, pts[0][1] + nrm, pts[1][1] + nrm, pts[1][0] + nrm], n, Co.color(FXC.COL.paper))
	var m := p.mesh()
	m.surface_set_material(0, _flat())
	return m


static func _flat() -> StandardMaterial3D:
	var mat := Marks.flat_mat(0xffffff, 1.0)
	mat.vertex_color_use_as_albedo = true
	return mat


func _arrow(mesh: Mesh = null) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh if mesh != null else _arrow_mesh
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(n)
	return n


func _fx():
	if fx_node != null:
		return fx_node
	return get_tree().get_first_node_in_group("fx") if is_inside_tree() else null


static func now_ms() -> float: # 재연·견본의 가상 시계도 따름
	return Net.now_ms()


func _mat(c: Color) -> Material:
	if make_mat != null:
		return make_mat.call(c)
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	return m


func on_event(e: Dictionary) -> void:
	match str(e.get("type", "")):
		"hookThrow":
			throw_rope(e.get("who"), float(e.get("yaw", 0)), float(e.get("ms", C.HOOK_FLY_MS)))
		"hook":
			hook_rope(e)
			_stuck(e)
		"hookOver": # 머리 위로 넘김: 줄이 넘어가는 동안 붙어 있음
			for r in ropes:
				if r.who == e.get("who") and r.caught:
					r.hold = FXC.ROPE.over_ms
			_over(e)
		"hookZip":
			_zip(e)
		"hookSwing":
			_turn(e)
		"hookSwingEnd":
			_turn_end(e)
		"reload": # 맞히면 컵이 부풂 → 다음 마무리 타가 '뻥!' (대포수 재장전은 ammo 가 있음)
			if is_comic() and not e.has("ammo"):
				_swell(e)
		"interrupt":
			if str(e.get("kind", "")) == "skill":
				hook_cancel(e.get("who"))
		"attack": # render.js attackStart: 준비가 있는 갈고리 스핀만 swing 순간 원호
			if e.get("who") != null:
				spin_pend[int(e.who)] = str(e.get("name", "")) == "갈고리 스핀" and float(e.get("windup", 0)) > 0
		"swing":
			if e.get("who") != null and spin_pend.get(int(e.who), false):
				spin_pend.erase(int(e.who))
				spin_arc(e.who)
		"blockGrab":
			block_grab(e)
		"blockSlam":
			block_slam(e)
		"blink": # 닌자 순간 베기: 몸이 from → to 로 미끄러짐 (render.js blinkSlide)
			var f = e.get("from")
			var t = e.get("to")
			if f != null and t != null and e.get("who") != null:
				var fz: float = float(f.z) if f.get("z") != null else float(t.z)
				slides[int(e.who)] = {"from": Vector3(f.x, f.y, fz), "to": Vector3(t.x, t.y, t.z), "t0": Time.get_ticks_msec() * 1.0, "ms": C.BLINK_SLIDE_MS}


# 내 1인칭인가 (줄·초승달이 눈앞을 덮지 않게)
func _my_eyes(who) -> bool:
	return who != null and Store.my_id != null and int(who) == int(Store.my_id) and my_view_on.call()


# 손 자리 (게임 좌표): 내 1인칭이면 화면 오른쪽 아래, 몸이 보이면 오른손, 아니면 화면 위치 + 1
func hand(id) -> Variant:
	if bodies == null or id == null:
		return null
	if is_comic() and _my_eyes(id) and is_inside_tree() and get_viewport().get_camera_3d() != null:
		return Co.game(get_viewport().get_camera_3d().global_transform * (FXC.ROPE.eye_hand as Vector3))
	var n: Dictionary = bodies.nodes.get(int(id), {})
	if not n.is_empty() and n.root.visible and n.body.visible and is_comic() and n.body.get("cn") is Dictionary and n.body.cn.get("cup") is Node3D:
		return Co.game((n.body.cn.cup as Node3D).global_position) # 만화 판: 손에 쥔 뚫어뻥 컵에서
	if not n.is_empty() and n.root.visible and n.body.visible and n.body.get("hands") is Array and n.body.hands.size() > 1 and n.body.hands[1] != null:
		var ext = n.body.get("ext")
		var rp = ext.rope_point() if ext != null and ext.has_method("rope_point") else null
		return Co.game(n.body.global_transform * (rp as Vector3) if rp != null else n.body.hands[1].global_position)
	var s = bodies.shown.get(int(id))
	return Vector3(s.x, s.y, s.z + 1) if s != null else null


# ---------- 밧줄 ----------
func make_chain(pink := is_comic()) -> Dictionary:
	if pink:
		var line := MeshInstance3D.new()
		line.mesh = ImmediateMesh.new()
		line.material_override = _pink
		var cup := MeshInstance3D.new()
		cup.mesh = _cup_mesh
		for m in [line, cup]:
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(m)
		return {"mesh": line, "head": cup, "pink": true}
	if _rope_mat == null:
		_rope_mat = _mat(Co.color(C.ROPE_COLOR))
		_head_mat = _mat(Co.color(0xa3adb8))
	var mesh := MeshInstance3D.new()
	mesh.mesh = ImmediateMesh.new()
	mesh.material_override = _rope_mat
	var head := MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = 0.065
	t.outer_radius = 0.115
	t.rings = 8
	t.ring_segments = 4
	head.mesh = t
	head.material_override = _head_mat
	for m in [mesh, head]: # 가는 줄 그림자는 안 보이는데 먹선 껍질까지 두 벌씩 그림자 패스에 들어갔음
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh)
	add_child(head)
	return {"mesh": mesh, "head": head}


func _eyes(c: Dictionary, who) -> void:
	if _my_eyes(who):
		c["mine"] = true
	else:
		c.erase("mine")


func drop_chain(c: Dictionary) -> void:
	c.mesh.queue_free()
	c.head.queue_free()


# a → b 밧줄 (게임 좌표). sag: 가운데가 아래로 처지는 정도, wave: 옆으로 출렁이는 폭 (시간에 따라)
func set_chain(c: Dictionary, a: Vector3, b: Vector3, t: float, sag := 0.0, wave := 0.0) -> void:
	var len := a.distance_to(b)
	if not is_finite(len):
		return
	var dir := (b - a).normalized()
	var side := Vector3(-dir.y, dir.x, 0)
	if side.length_squared() < 1e-6:
		side = Vector3(1, 0, 0)
	side = side.normalized()
	var pts := []
	var n := 16
	for i in n + 1:
		var u := float(i) / n
		var bow := 4 * u * (1 - u)
		var p := a.lerp(b, u)
		p.z -= sag * bow
		p += side * (wave * sin(PI * u) * sin(t / 45.0 + u * 6))
		pts.append(Co.gpos(p))
	_line(c.mesh, pts, FXC.ROPE.r if c.get("pink", false) else C.ROPE_RADIUS)
	if c.has("mine"): # 내 1인칭: 손에 다 감긴 컵은 화면 팔 (viewmodel) 이 들고 있음
		c.mesh.visible = len > float(FXC.ROPE.eye_near)
		c.head.visible = c.mesh.visible
	c.head.position = Co.gpos(b)
	if c.get("pink", false): # 컵 입구가 나아가는 쪽 (메시는 고도 +y 가 앞)
		var f := Co.gpos(dir).normalized()
		c.head.quaternion = Quaternion(Vector3.UP, f) if f.dot(Vector3.UP) > -0.999 else Quaternion(Vector3.RIGHT, PI)
	else:
		c.head.rotation = Vector3(0, t / 60.0, PI / 2)


# 점들 (고도 좌표) 을 잇는 둥근 줄
static func _line(node: MeshInstance3D, pts: Array, r: float) -> void:
	var im: ImmediateMesh = node.mesh
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := []
	for i in pts.size():
		var fwd: Vector3 = (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var up := Vector3.UP if absf(fwd.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
		var s1 := fwd.cross(up).normalized()
		var s2 := fwd.cross(s1).normalized()
		var ring := []
		for k in 6:
			var ang := TAU * k / 6
			ring.append([pts[i] + (s1 * cos(ang) + s2 * sin(ang)) * r, s1 * cos(ang) + s2 * sin(ang)])
		rings.append(ring)
	for i in rings.size() - 1:
		for k in 6:
			var q := [rings[i][k], rings[i][(k + 1) % 6], rings[i + 1][k], rings[i + 1][(k + 1) % 6]]
			for j in [0, 2, 1, 1, 2, 3]:
				im.surface_set_normal(q[j][1])
				im.surface_add_vertex(q[j][0])
	im.surface_end()


# W35 사슬 팽팽함 빛: a → b 사슬을 따라 빛 알갱이 (effects.glow 풀 — 낮음이면 풀이 없어 안 그림). 같은 사슬은 every ms 마다 한 번
func tension_light(c: Dictionary, a: Vector3, b: Vector3, now: float, k := 1.0) -> void:
	if effects == null or c.get("pink", false) or now < float(c.get("tn_next", 0.0)): # 만화 판은 빛 없음
		return
	var T: Dictionary = FXC.HOOK_TENSION
	c.tn_next = now + float(T.every)
	for i in int(T.dots):
		var u := randf_range(0.08, 0.92)
		var at := a.lerp(b, u)
		effects.glow(at, int(T.color), float(T.size) * k, float(T.ms), float(T.a), effects.ROUND, {"grow": 0.6, "hot": 1.0})
	effects.glow(b, int(T.hot), float(T.end_size) * k, float(T.ms), 0.7, effects.STAR, {"grow": 1.3, "hot": 1.0}) # 걸린 끝 번쩍


func throw_rope(who, yaw: float, ms: float) -> void:
	var s = bodies.shown.get(int(who)) if bodies != null and who != null else null
	if s == null:
		return
	drop_rope(who)
	var miss := Vector3(s.x + cos(yaw) * C.HOOK_RANGE, s.y + sin(yaw) * C.HOOK_RANGE, s.z + C.HOOK_RAY_HEIGHT)
	ropes.append({"who": who, "target": null, "block": null, "miss": miss, "t0": now_ms(), "fly_ms": ms, "land_at": 0.0, "caught": false, "land_from": null, "tip": null, "chain": make_chain()})


func _flying(who):
	for r in ropes:
		if r.who == who and r.land_at == 0.0:
			return r
	return null


func hook_rope(e: Dictionary) -> void:
	var now := now_ms()
	var who = e.get("who")
	var r = _flying(who)
	if r == null:
		throw_rope(who, float(e.get("yaw", 0)), C.HOOK_FLY_MS)
		r = _flying(who)
		if r == null:
			return
	var target = e.get("target")
	var b = e.get("block")
	r.block = Vector3(b[0] + 0.5, b[1] + 0.5, b[2] + 0.5) if b != null else null
	r.target = target
	r.caught = b != null or target != null
	r.land_at = maxf(now, r.t0 + 1)
	r.land_from = r.tip
	if target != null and bodies != null and bodies.shown.has(int(target)) and not is_comic():
		# 끌려오는 쪽: 닿은 지금부터 질질 끌려옴 (서버 위치로)
		slides[int(target)] = {"from": bodies.shown[int(target)], "to": null, "t0": Time.get_ticks_msec() * 1.0, "ms": C.HOOK_PULL_SLIDE_MS}


# ---------- 만화 판: 붙음 · 머리 위로 · 매달리기 · 빙글빙글 ----------
func _at(id, dz := 0.0):
	var s = bodies.shown.get(int(id)) if bodies != null and id != null else null
	if s != null:
		return Vector3(s.x, s.y, s.z + dz)
	var p := Store.player(id) if id != null else {}
	return Vector3(p.x, p.y, p.z + dz) if not p.is_empty() else null


# 뽁! 하고 붙음
func _stuck(e: Dictionary) -> void:
	var fx = _fx()
	if not is_comic() or fx == null:
		return
	var at = _at(e.get("target"), 1.5)
	if at == null and e.get("block") != null:
		at = Vector3(e.block[0] + 0.5, e.block[1] + 0.5, e.block[2] + 0.8)
	if at == null: # 빗나감
		return
	fx.effects.star(at, 0.75, 120.0)
	fx.word("stick", at + Vector3(0, 0, 0.6), "small", fx._mine(e) or fx._mine(e, "target"), {"ms": 420.0})


func _swell(e: Dictionary, wait := true) -> void:
	var fx = _fx()
	if fx != null and wait:
		fx._later(FXC.ROPE.swell_wait, _swell.bind(e, false))
		return
	var at = hand(e.get("who"))
	if fx == null or at == null:
		return
	fx.effects.star(at, 0.7, 130.0, FXC.COL.yellow)
	fx.effects.lines(at, Vector3.ZERO, FXC.count(5, fx.effects.lv), 0.4, 150.0, 1.0, 0.45)
	fx.word("swell", at + Vector3(0, 0, 0.8), "small", fx._mine(e), {"ms": 480.0})


# 넘어가는 몸 뒤로 둥근 줄 몇 가닥
func _over(e: Dictionary) -> void:
	var fx = _fx()
	var a = _at(e.get("who"), 1.4)
	var b = _at(e.get("target"), 1.0)
	if fx == null or a == null or b == null:
		return
	var n := FXC.count(6, fx.effects.lv)
	for i in n:
		var u := (i + 0.5) / n
		var p: Vector3 = b.lerp(a, u) + Vector3(0, 0, sin(u * PI * 0.5) * 1.6)
		var v: Vector3 = (a - b).normalized() * cos(u * PI * 0.5) + Vector3(0, 0, sin(PI * (0.5 - u * 0.5)))
		fx.effects.stamp("wedge", p, 0.8, 200.0, FXC.COL.paper, {"mode": fx.effects.ALONG, "vel": -v * 1.2, "wide": 0.13, "delay": i * 24.0, "fade": 0.4})


func _zip(e: Dictionary) -> void:
	var fx = _fx()
	var who = e.get("who")
	var a = _at(who, 0.9)
	var to = e.get("to")
	if a == null or not to is Array:
		return
	var ms := float(e.get("ms", 300))
	drop_rope(who)
	var goal := Vector3(to[0], to[1], to[2])
	ropes.append({"who": who, "target": null, "block": goal, "miss": goal, "t0": now_ms() - C.HOOK_FLY_MS, "fly_ms": C.HOOK_FLY_MS, "land_at": now_ms(), "caught": true, "land_from": null, "tip": null, "chain": make_chain(), "hold": ms})
	zips[int(who)] = {"until": now_ms() + ms, "line": 0.0}
	if fx != null:
		fx.word("zip", a + Vector3(0, 0, 1.1), "small", fx._mine(e), {"ms": 520.0, "vel": (goal - a).normalized() * 5.0})


func _turn(e: Dictionary) -> void:
	var who = e.get("who")
	if who == null:
		return
	drop_rope(who)
	_turn_drop(int(who))
	turns[int(who)] = {"t0": now_ms(), "ms": float(e.get("ms", FXC.ROPE.swing_ms)), "target": e.get("target"), "line": 0.0, "arrow": _arrow(), "arcs": _arrow(_arcs_mesh), "chain": make_chain()}
	turns[int(who)].chain.head.mesh = _stick_mesh
	var fx = _fx()
	var a = _at(who, 2.6)
	if fx != null and a != null:
		fx.effects.puffs(a - Vector3(0, 0, 2.5), FXC.count(4, fx.effects.lv), 0.55, 420.0, 3.0)
		fx.word("spin", a, "small", fx._mine(e) or fx._mine(e, "target"), {"ms": 760.0})


func _turn_drop(who: int) -> void:
	if turns.has(who):
		turns[who].arrow.queue_free()
		turns[who].arcs.queue_free()
		drop_chain(turns[who].chain)
		turns.erase(who)


# 놓음: 던졌으면 던진 쪽으로 줄, 놓쳤으면 먼지 ('날아가라!' 는 맞음 이벤트가 냄 — fx/fx.gd)
func _turn_end(e: Dictionary) -> void:
	var who = e.get("who")
	if who == null:
		return
	_turn_drop(int(who))
	var fx = _fx()
	var p := Store.player(who)
	if fx == null or p.is_empty():
		return
	var at := Vector3(p.x, p.y, p.z + 1.0)
	if e.get("ok", false):
		var d := Vector3(cos(float(p.yaw)), sin(float(p.yaw)), 0)
		if _my_eyes(who): # 눈앞을 안 덮게 더 앞에서
			at += d * float(FXC.ROPE.eye_ahead)
		fx.effects.star(at + d * 0.9, 1.2, 140.0)
		fx.effects.lines(at + d * 0.8, d, FXC.count(10, fx.effects.lv), 1.3, 200.0, 0.45, 0.4)
	fx.effects.puffs(at - Vector3(0, 0, 0.9), FXC.count(4, fx.effects.lv), 0.55, 400.0, 2.6)


# 도는 것이 있는 자리: 사람이면 그 몸, 물건이면 스냅샷 각
func swung_at(who: int, target):
	if target != null:
		return _at(target, 0.9)
	var p := Store.player(who)
	var s = p.get("swing") if not p.is_empty() else null
	var c = _at(who)
	if not s is Dictionary or c == null:
		return null
	return SlabView.swing_at(c, float(s.a), 0.0) + Vector3(0, 0, 0.6)


# 붙들린 얼굴 (게임 좌표): 입 자리. 몸이 아직 없으면 스냅샷 자리
func face_at(id):
	var n: Dictionary = bodies.nodes.get(int(id), {}) if bodies != null and id != null else {}
	if not n.is_empty() and n.root.visible and n.body.visible and n.body.get("cn") is Dictionary and n.body.cn.get("mouth") is Node3D:
		return Co.game((n.body.cn.mouth as Node3D).global_position)
	return _at(id, 0.9)


# 빙글빙글 줄: 주먹 h → 얼굴에 붙은 뚫어뻥 자루 끝. 도는 쪽 뒤로 휘고 (끌려감) 아래로 처지며, 주먹 밑으로 남은 줄이 달랑임
func _turn_rope(c: Dictionary, h: Vector3, face: Vector3, now: float, u: float, mine := false) -> void:
	var W: Dictionary = FXC.ROPE.whirl
	c.head.visible = not mine # 내 얼굴에 붙은 컵은 눈앞을 다 가림: 줄만 내 턱 밑으로
	var dir := (face - h).normalized()
	face -= dir * float(W.gap)
	var stick := face - dir * (0.36 + float(W.stick)) * float(W.cup)
	var back := Vector3(dir.y, -dir.x, 0) # 반시계로 도니 뒤 = 시계 쪽
	var len := h.distance_to(stick)
	var pts := []
	for i in int(W.tail_n): # 주먹 밑 남은 줄
		var v := 1.0 - float(i) / int(W.tail_n)
		pts.append(Co.gpos(h + Vector3(0, 0, -float(W.tail) * v) - dir * float(W.tail) * 0.7 * v * v + back * 0.1 * v * sin(now / 50.0)))
	var n := 18
	for i in n + 1:
		var k := float(i) / n
		var bow := 4.0 * k * (1.0 - k)
		var p := h.lerp(stick, k) + back * bow * len * float(W.bow) * minf(1.0, u * 4.0)
		p.z -= bow * len * float(W.sag)
		p += (back * 0.6 + Vector3(0, 0, 0.8)) * sin(PI * k) * sin(k * 9.0 - now / 38.0) * float(W.wave)
		pts.append(Co.gpos(p))
	_line(c.mesh, pts, float(W.r))
	var f := Co.gpos(dir).normalized()
	c.head.transform = Transform3D(Basis(Quaternion(Vector3.UP, f) if f.dot(Vector3.UP) > -0.999 else Quaternion(Vector3.RIGHT, PI)).scaled(Vector3.ONE * float(W.cup)), Co.gpos(face))


func _step_turns(now: float) -> void:
	var T: Array = FXC.ROPE.trail
	for who in turns.keys():
		var q: Dictionary = turns[who]
		var h = hand(who)
		var c = _at(who, 0.0)
		var b = swung_at(who, q.target)
		if h == null or c == null or now - float(q.t0) > float(q.ms) + 400.0 or Store.phase() != "playing":
			_turn_drop(who)
			continue
		if b == null:
			q.chain.mesh.visible = false
			q.chain.head.visible = false
			q.arcs.visible = false
			continue
		q.chain.mesh.visible = true
		var out: Vector3 = (b - c) * Vector3(1, 1, 0)
		var u := clampf((now - float(q.t0)) / float(q.ms), 0.0, 1.0)
		var me := _my_eyes(q.target)
		_turn_rope(q.chain, h, face_at(q.target) if q.target != null else b - out.normalized() * 0.25, now, u, me)
		q.arcs.visible = u > 0.12 and not _my_eyes(who) and not me
		q.arcs.transform = SlabView.to_godot(Transform3D(Basis(Vector3(0, 0, 1), atan2(out.y, out.x)).scaled_local(Vector3.ONE * lerpf(0.85, 1.0, u)), c))
		var p := Store.player(who)
		if not p.is_empty(): # 놓으면 날아갈 쪽
			q.arrow.transform = SlabView.to_godot(Transform3D(Basis(Vector3(0, 0, 1), float(p.yaw)), Vector3(c.x, c.y, c.z + 0.06)))
		if effects != null and now >= float(q.line): # 발밑 먼지
			q.line = now + float(T[0]) * 2.5
			effects.puffs(Vector3(b.x, b.y, c.z + 0.1), 1, 0.45, 340.0, 1.4, 0.4)
	for who in zips.keys():
		var z: Dictionary = zips[who]
		if now > float(z.until):
			zips.erase(who)
			continue
		if effects != null and now >= float(z.line):
			z.line = now + float(T[0])
			var a = _at(who, 0.9)
			if a != null and z.has("at") and a.distance_to(z.at) > 0.05:
				var d: Vector3 = (a - z.at).normalized()
				effects.stamp("wedge", a - d * 0.9 + Vector3(randf_range(-0.3, 0.3), randf_range(-0.3, 0.3), randf_range(-0.4, 0.4)), T[1], T[2], FXC.COL.paper, {"mode": effects.ALONG, "vel": -d * 1.5, "wide": 0.13, "fade": 0.4})
			if a != null:
				z.at = a


func hook_cancel(who) -> void:
	var r = _flying(who)
	if r != null:
		r.land_at = now_ms()
		r.caught = false
		r.land_from = r.tip


func drop_rope(who) -> void:
	for i in range(ropes.size() - 1, -1, -1):
		if ropes[i].who == who:
			drop_chain(ropes[i].chain)
			ropes.remove_at(i)


# ---------- R 덩어리 ----------
var theme_id = null # 맵 테마 (테트리미노 칸 모습). world.gd 가 테마를 깔 때 넣음
var g3 = null # G3 (shaders/g3.gd), 없으면 색 상자
var low := false


# W35 덩어리 재질 (render.js blockGrab): 건축가 블록 = 판자 상자, 테트리미노 칸 = 맵 테마 칸 모양·재질, 지형 = 돌 (그림 world/chunk_tex.gd), 설치 블록 = 나무 상자 (c11-fix F6 — 예전 모래 그림).
# 하늘 블록 (sky) 은 밝고 반투명 (SKY_PIECE_OPACITY). g3 가 없으면 예전처럼 색 상자
func chunk_look(e: Dictionary, col: Color) -> Dictionary:
	var v := int(e.get("v", 0))
	var builder: bool = e.get("builder", false)
	var sky: bool = e.get("sky", false)
	var opacity: float = float(C.SKY_PIECE_OPACITY) if sky else 1.0
	if g3 == null or not g3.has_method("toon_material"):
		var bm := BoxMesh.new()
		bm.size = Vector3.ONE * 0.98
		return {"mesh": bm, "mat": _mat(col)}
	if v > Cells.THROWN and not builder and g3.has_method("piece_mesh"):
		var base: ArrayMesh = g3.piece_mesh(theme_id, low)
		var arr: Array = base.surface_get_arrays(0)
		var n: int = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		var cols := PackedColorArray()
		cols.resize(n)
		cols.fill(col) # 칸 색은 인스턴스 COLOR 자리 = 꼭짓점 색 (한 덩어리 한 색)
		arr[Mesh.ARRAY_COLOR] = cols
		var cm := ArrayMesh.new()
		cm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		return {"mesh": cm, "mat": g3.piece_material(theme_id, low, {"transparent": sky, "opacity": opacity})}
	if v == Cells.THROWN and not builder and not sky: # c11-fix F6: 설치 블록 칸 = 쌓였을 때·떨어질 때와 같은 나무 상자 (world/crate_look.gd — 예전엔 모래 그림 상자). 하늘 덩어리 (반투명) 는 예전 그대로
		return {"mesh": CrateLook.mesh(), "mat": CrateLook.material(true)}
	var bm2 := BoxMesh.new()
	bm2.size = Vector3.ONE * 0.98
	var tex: Texture2D = Tex.stone()
	if builder or v == Cells.BUILD:
		tex = Tex.wood()
	elif v == Cells.THROWN:
		tex = Tex.sand()
	var mat: ShaderMaterial = g3.toon_material(col, {"map": tex, "opacity": opacity})
	return {"mesh": bm2, "mat": mat}

func block_grab(e: Dictionary) -> void:
	var now := now_ms()
	var cells: Array = e.cells if e.get("cells") != null and not e.cells.is_empty() else [e.from]
	var v := int(e.get("v", 0))
	var col := Color.WHITE if e.get("builder", false) else Co.color(Cells.cell_color(v, piece_colors))
	if e.get("sky", false):
		col = col.lerp(Color.WHITE, C.SKY_PIECE_WHITEN)
	var center := Vector3.ZERO
	for c in cells:
		center += Vector3(c[0] + 0.5, c[1] + 0.5, c[2] + 0.5)
	center /= cells.size()
	var g := Node3D.new()
	var look := chunk_look(e, col)
	var size := 0.0
	for c in cells:
		var m := MeshInstance3D.new()
		m.mesh = look.mesh
		m.material_override = look.mat
		var off := Vector3(c[0] + 0.5, c[1] + 0.5, c[2] + 0.5) - center
		m.position = Co.gpos(off)
		g.add_child(m)
		size = maxf(size, off.length())
	g.position = Co.gpos(center)
	add_child(g)
	end_grab(e.get("who"))
	grabs[e.get("who")] = {"node": g, "from": center, "t0": now, "ms": float(e.get("ms", 300)), "size": size, "slam": null, "chain": make_chain(), "pulled": false, "rot": 0.0}
	# 잡히는 순간: 덩어리 칸이 번쩍 + 옆 블록 들썩
	if marks != null:
		var cs := []
		for c in cells:
			cs.append([floori(c[0]), floori(c[1]), floori(c[2])])
		marks.block_pulse(cs, 0xffffff, float(e.get("ms", 300)), 0.0, 0.6)
		marks.block_pulse(marks.neighbors(cs), 0xffffff, C.BLOCK_PULSE_MS, C.BLOCK_JOLT, 0.35)


func block_slam(e: Dictionary) -> void:
	var who = e.get("who")
	var g = grabs.get(who)
	var s = bodies.shown.get(int(who)) if bodies != null and who != null else null
	if g == null or s == null:
		return
	var cells: Array = e.cells if e.get("cells") != null and not e.cells.is_empty() else ([e.cell] if e.get("cell") != null else [])
	var to: Vector3
	var dir = e.get("dir") if e.get("dir") != null else {"x": 1, "y": 0}
	if not cells.is_empty():
		to = Vector3.ZERO
		for c in cells:
			to += Vector3(c[0] + 0.5, c[1] + 0.5, c[2] + 0.5)
		to /= cells.size()
		# 박힌 모양이 뽑은 모양과 다르면 (필드 밖 칸을 버림) 큐브를 박힌 칸에 맞춤
		var kids: Array = g.node.get_children()
		if kids.size() != cells.size():
			for k in range(kids.size() - 1, cells.size() - 1, -1):
				kids[k].queue_free()
			for k in mini(cells.size(), kids.size()):
				kids[k].position = Co.gpos(Vector3(cells[k][0] + 0.5, cells[k][1] + 0.5, cells[k][2] + 0.5) - to)
	else:
		var len := float(e.get("len", 0))
		to = Vector3(s.x + dir.x * (len + 1.5), s.y + dir.y * (len + 1.5), s.z - 3)
	g.slam = {"t0": now_ms(), "from": Co.game(g.node.position), "rot": fmod(g.rot, TAU), "to": to, "cells": cells, "dir": dir, "line": s, "done": false, "fall_at": 0.0}


func end_grab(who) -> void:
	var g = grabs.get(who)
	if g == null:
		return
	g.node.queue_free()
	drop_chain(g.chain)
	grabs.erase(who)


func _burst(p: Vector3, dir, color: int, n: int, speed: float, size: float, life: float) -> void:
	if effects != null:
		effects.burst(p, dir, color, n, speed, size, life)


# ---------- 매 프레임 ----------
# ---------- 갈고리 스핀 원호 (render.js spinArc·updateSpinArcs) ----------
func spin_arc(who) -> void:
	if is_comic(): # 공중 평타 (둘레 한 바퀴): 뚫어뻥이 지나간 초승달, 끝에 가늘어지며 사라짐
		spins.append({"who": who, "arc": _arrow(_spin_mesh), "comic": true, "t0": now_ms()})
		return
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(Co.color(WC.SPIN_ARC_COLOR), 0.85)
	mat.render_priority = 6
	var arc := MeshInstance3D.new()
	arc.mesh = ImmediateMesh.new()
	arc.material_override = mat
	arc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(arc)
	var c := make_chain() # 갈고리 머리만 씀 (밧줄 메시는 비워 둠)
	spins.append({"who": who, "arc": arc, "mat": mat, "chain": c, "t0": now_ms(), "start": null, "last": null, "sweep": 0.0})


func _step_spins(now: float) -> void:
	for i in range(spins.size() - 1, -1, -1):
		var sp: Dictionary = spins[i]
		var u: float = (now - sp.t0) / C.SPIN_ARC_MS
		if sp.get("comic", false):
			var c = _at(sp.who)
			if u >= 1.0 or c == null:
				sp.arc.queue_free()
				spins.remove_at(i)
				continue
			var p := Store.player(sp.who)
			var a: float = float(p.get("yaw", 0.0)) + (1.0 - pow(1.0 - u, 2.0)) * TAU * float(FXC.ROPE.spin_turns)
			sp.arc.visible = not _my_eyes(sp.who)
			sp.arc.transform = SlabView.to_godot(Transform3D(Basis(Vector3(0, 0, 1), a).scaled_local(Vector3(1, 1, 1.0 - u * u)), c))
			continue
		var s = bodies.shown.get(int(sp.who)) if bodies != null else null
		var h = hand(sp.who)
		if u >= 1.0 or s == null or h == null:
			sp.arc.queue_free()
			drop_chain(sp.chain)
			spins.remove_at(i)
			continue
		# 손이 가리키는 방향으로 팔 길이보다 멀리 = 갈고리 끝. 처음 각에서 지금 각까지 원호
		var R: float = C.PUSH_RANGE * 0.9
		var z: float = s.z + 1.0
		var ang := atan2(h.y - s.y, h.x - s.x)
		if sp.start == null:
			sp.start = ang
		var sweep: float = ang - float(sp.start)
		if sp.last != null and sweep < sp.sweep - PI:
			sweep += TAU # 한 바퀴 넘어가면 이어서
		if sp.last != null and sweep > sp.sweep + PI:
			sweep -= TAU
		sp.last = ang
		sp.sweep = sweep
		var a0: float = minf(sp.start, sp.start + sweep)
		var ln: float = clampf(absf(sweep), 0.05, TAU)
		var im: ImmediateMesh = sp.arc.mesh
		im.clear_surfaces()
		im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		var seg := 40
		for k in seg + 1:
			var a := a0 + ln * k / float(seg)
			im.surface_add_vertex(Co.gxyz(s.x + cos(a) * (R - 0.06), s.y + sin(a) * (R - 0.06), z))
			im.surface_add_vertex(Co.gxyz(s.x + cos(a) * (R + 0.06), s.y + sin(a) * (R + 0.06), z))
		im.surface_end()
		sp.mat.albedo_color.a = 0.85 * (1.0 - u)
		var head: Node3D = sp.chain.head
		head.position = Co.gxyz(s.x + cos(ang) * R, s.y + sin(ang) * R, z)
		head.rotation = Vector3(0, Co.rot_y(ang), 0)


func step() -> void:
	var now := now_ms()
	_step_cups()
	_step_spins(now)
	_step_turns(now)
	for id in slides.keys():
		if Time.get_ticks_msec() - slides[id].t0 >= slides[id].ms: # world.gd shown_pos 가 엔진 시계로 읽음
			slides.erase(id)
	for i in range(ropes.size() - 1, -1, -1):
		var r: Dictionary = ropes[i]
		var age: float = now - r.t0
		var a = hand(r.who)
		if a == null or (r.land_at == 0.0 and age > r.fly_ms + 1000):
			drop_chain(r.chain)
			ropes.remove_at(i)
			continue
		var ts = bodies.shown.get(int(r.target)) if r.target != null else null
		var len0: float = a.distance_to(r.miss)
		var end: Vector3
		var sag: float
		var wave: float
		if r.land_at == 0.0:
			var u := minf(1.0, age / r.fly_ms) # 날아감: 던진 방향으로 늘어지고 살짝 휜 채로
			end = a.lerp(r.miss, maxf(0.02, u))
			sag = len0 * u * C.ROPE_SAG
			wave = C.ROPE_WOBBLE * 0.6 * (1 - u)
		else:
			var since: float = now - r.land_at
			var hold: float = float(r.get("hold", C.HOOK_HOLD_MS)) if r.caught else 0.0
			var goal: Vector3 = Vector3(ts.x, ts.y, ts.z + 1) if ts != null else (r.block if r.block != null else (r.land_from if r.land_from != null else r.miss))
			if since > hold + C.HOOK_FLY_MS:
				drop_chain(r.chain)
				ropes.remove_at(i)
				continue
			var len: float = a.distance_to(goal)
			if since < hold: # 걸림: 팽팽하게 (걸린 순간 짧게 퉁 떨림)
				end = goal
				sag = 0.0
				wave = C.ROPE_WOBBLE * 0.4 * exp(-since / 60.0)
				tension_light(r.chain, a, end, now)
			else: # 감김: 느슨해지며 손으로 돌아옴
				var v: float = (since - hold) / C.HOOK_FLY_MS
				end = a.lerp(goal, maxf(0.02, 1 - v))
				sag = len * C.ROPE_SAG * 0.8 * (1 - v)
				wave = C.ROPE_WOBBLE * (1 - v * 0.5)
		r.tip = end
		_eyes(r.chain, r.who)
		set_chain(r.chain, a, end, now, sag, wave)
	for who in grabs.keys():
		var g: Dictionary = grabs[who]
		var s = bodies.shown.get(int(who)) if bodies != null else null
		var h = hand(who)
		if s == null or h == null or now - g.t0 > 3000:
			end_grab(who)
			continue
		var mine: bool = Store.my_id != null and int(who) == Store.my_id and my_view_on.call() # 내 1인칭: 덩어리가 화면을 덮지 않게 높이
		var over := Vector3(s.x, s.y, s.z + C.PLAYER_HEIGHT + 0.9 + g.size * 0.5 + (C.HOOK_GRAB_FP_RAISE if mine else 0.0))
		var swing_r: float = C.HOOK_GRAB_SWING_R + g.size
		var pos: Vector3
		if g.slam == null:
			var t: float = now - g.t0
			var shake_ms: float = g.ms * C.HOOK_GRAB_SHAKE_PART
			if t < shake_ms: # 예고: 제자리에서 덜덜 (점점 세게)
				var k := t / shake_ms * C.HOOK_GRAB_SHAKE
				pos = g.from + Vector3((randf() - 0.5) * k, (randf() - 0.5) * k, randf() * k * 0.5)
			else:
				if not g.pulled: # 뽑힘: 빈 자리에서 돌 조각·흙
					g.pulled = true
					_burst(g.from, null, 0x8a7a68, 14 + 4 * g.node.get_child_count(), 4, 0.12, 0.55)
					_burst(g.from, {"x": 0, "y": 0}, 0x6a5e52, 8, 5, 0.18, 0.6)
				var u := minf(1.0, (t - shake_ms) / maxf(1.0, g.ms - shake_ms)) # 끌려옴 → 머리 위에서 빙빙 (눕힌 채 z 축으로만)
				var ang := now / 90.0
				var circle := over + Vector3(cos(ang) * swing_r, sin(ang) * swing_r, 0)
				pos = g.from.lerp(circle, u * u * (3 - 2 * u))
				g.rot = ang * 0.5 * u
		else:
			var sl: Dictionary = g.slam # 내려찍음: 위로 솟았다 앞으로 떨어지는 호, 박힐 때 도는 각 0
			var u := minf(1.0, (now - sl.t0) / C.HOOK_SLAM_FLY_MS)
			pos = sl.from.lerp(sl.to, u)
			pos.z += sin(PI * u) * 1.2
			g.rot = sl.rot * (1 - u)
			if u >= 1 and not sl.done:
				sl.done = true
				if not sl.cells.is_empty(): # 박힘: 칸마다 흙먼지 + 쾅 + 내려찍은 줄을 따라 먼지
					var cs := []
					for c in sl.cells:
						cs.append([floori(c[0]), floori(c[1]), floori(c[2])])
					for c in cs:
						_burst(Vector3(c[0] + 0.5, c[1] + 0.5, c[2] + 0.5), null, 0x8a7a68, ceili(26.0 / cs.size()) + 4, 6, 0.13, 0.7)
					if effects != null:
						effects.ring(Vector3(sl.to.x, sl.to.y, sl.to.z - 0.45), 0xc0a880, 3.5 + g.size, 0.35, true)
						if effects.has_method("quake"): # W18 땅 충격 (빛 고리·흙먼지·돌 조각)
							effects.quake(Vector3(sl.to.x, sl.to.y, sl.to.z - 0.45), 1.2 + g.size * 0.3)
					for k in range(1, int(C.HOOK_SLAM_LEN) + 1):
						_burst(Vector3(sl.line.x + sl.dir.x * k, sl.line.y + sl.dir.y * k, sl.line.z + 0.1), null, 0x9a8a78, 4, 2.5, 0.1, 0.5)
					if marks != null:
						marks.block_pulse(cs, 0xffffff, C.BLOCK_PULSE_MS, -C.BLOCK_JOLT, 0.85)
						marks.block_pulse(marks.neighbors(cs), 0xffffff, C.BLOCK_PULSE_MS, C.BLOCK_JOLT * 1.5, 0.4)
					View.sound_cue.emit("blast", {"x": sl.to.x, "y": sl.to.y, "z": sl.to.z, "big": true, "wood": false})
					end_grab(who)
					continue
				sl.fall_at = now
			if sl.fall_at > 0: # 필드 밖: 계속 떨어지며 사라짐
				pos.z -= (now - sl.fall_at) / 60.0
				if now - sl.fall_at > 500:
					end_grab(who)
					continue
		g.node.position = Co.gpos(pos)
		g.node.rotation = Vector3(0, Co.rot_y(g.rot), 0)
		for m in g.node.get_children():
			if m is MeshInstance3D:
				m.transparency = 1.0 - C.HOOK_GRAB_FP_OPACITY if mine else 0.0
		var taut: bool = g.slam != null or now - g.t0 < g.ms * C.HOOK_GRAB_SHAKE_PART # 덜덜·내려찍기는 팽팽, 돌릴 땐 살짝 출렁
		set_chain(g.chain, h, pos, now, 0.0, 0.0 if taut else C.ROPE_WOBBLE * 0.4)
		if taut:
			tension_light(g.chain, h, pos, now, 1.0 + (0.5 if g.slam != null else 0.0))
