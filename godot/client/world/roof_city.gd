# 옥상 맵의 도시 배경 (W1): 건물·크레인·목욕탕 굴뚝·전깃줄·빨랫줄·이웃 옥상·거리를 메시 하나로 (그리기 = 면 1 + 먹선 1).
# 모양 묶음 Parts 는 옥상 모습 (roof_view.gd)·메뉴 무대 (roof_stage.gd) 도 씀. 게임 좌표 (z 위) 로 만들고 mesh() 가 고도 좌표로.
# 수치·색 WC.CITY. 난수 씨앗이 정해져 있어 늘 같은 도시
extends RefCounted

const Co := preload("res://core/coords.gd")
const WC := preload("res://world/world_config.gd")

const TO_GODOT := Transform3D(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0), Vector3.ZERO) # Co.gpos 와 같은 돌림


# ---- 큰 만들기를 여러 프레임에 나눠 하기: 할 일을 순서대로 쌓고 프레임마다 정한 시간만큼 (적어도 하나). 순서가 같으니 한 번에 지은 것과 같은 메시
class Steps:
	var key := "" # 무엇을 짓는 중인지 (맵 뷰가 판 크기·화질로 정함)
	var jobs: Array = []

	func start(k: String, list: Array) -> void:
		key = k
		jobs = list

	# ms 만큼 하고, 남은 일이 없으면 참
	func run(ms: float) -> bool:
		var t0 := Time.get_ticks_usec()
		while not jobs.is_empty():
			(jobs.pop_front() as Callable).call()
			if Time.get_ticks_usec() - t0 >= ms * 1000.0:
				break
		return jobs.is_empty()


# 다음 판이 이 맵이면 그 판 크기 (칸), 아니면 0: 판과 판 사이에 미리 지어 두려고 봄
static func next_size(st: Dictionary, map: String) -> Vector2i:
	if not (st.get("match") is Dictionary and str(st.match.get("next", "")) == map and st.get("field") is Dictionary):
		return Vector2i.ZERO
	return Vector2i(int(st.field.get("w", 0)), int(st.field.get("d", 0)))


# 자동 로드 (Store·View). 견본 도구가 맵 뷰 파일을 먼저 읽으니 이름을 바로 안 씀. 없으면 null
static func auto(name: String) -> Node:
	return (Engine.get_main_loop() as SceneTree).root.get_node_or_null(name)


# 지금 '그래픽 낮춤' 인가 (설정이 없는 견본 도구면 was 그대로)
static func low_now(was: bool) -> bool:
	var view := auto("View")
	return bool(view.settings.get("lowGfx", false)) if view != null else was


# ---- 모양 묶음: 꼭짓점 색 삼각형. 법선 = 조각 가운데에서 바깥 (먹선 껍질이 모서리에서 안 벌어지게 — 면 그늘은 셰이더가 화면 미분으로)
class Parts:
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var col := PackedColorArray()
	var idx := PackedInt32Array()
	var flats := [] # idx 안에서 벽에 붙은 납작한 네모 (plate) 구간 [시작, 끝) — 먹선 껍질이 어차피 안 보이는 면 (mesh 의 cut)

	# 볼록한 면 (바깥 = n). 고도 앞면 = 시계 방향
	func face(pts: Array, n: Vector3, k: Color, nrms: Array = []) -> void:
		var i0 := pos.size()
		for i in pts.size():
			pos.append(pts[i])
			nrm.append(nrms[i] if not nrms.is_empty() else n)
			col.append(k)
		var ccw: bool = (pts[1] - pts[0]).cross(pts[2] - pts[0]).dot(n) > 0.0
		for i in range(1, pts.size() - 1):
			if ccw:
				idx.append_array([i0, i0 + i + 1, i0 + i])
			else:
				idx.append_array([i0, i0 + i, i0 + i + 1])

	# 상자: 가운데·크기, rot 이 있으면 돌림. skip = 안 그릴 면 ("-z" 등)
	func box(c: Vector3, s: Vector3, k: Color, rot := Basis(), skip: Array = [], top = null) -> void:
		for a in 3:
			for sg in [-1.0, 1.0]:
				if skip.has(("-" if sg < 0 else "+") + "xyz"[a]):
					continue
				var pts := []
				var ns := []
				for q in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
					var v := Vector3.ZERO
					v[a] = sg
					v[(a + 1) % 3] = q.x
					v[(a + 2) % 3] = q.y
					pts.append(c + rot * (v * s * 0.5))
					ns.append(rot * v.normalized())
				var n := Vector3.ZERO
				n[a] = sg
				face(pts, rot * n, top if top != null and a == 2 and sg > 0 else k, ns)

	# 두 점 사이 기둥 (반지름 r0 → r1)
	func tube(a: Vector3, b: Vector3, r0: float, r1: float, seg: int, k: Color, caps := true, cap_col = null) -> void:
		var d := (b - a).normalized()
		var u := d.cross(Vector3(0.13, 0.2, 1.0) if absf(d.z) < 0.95 else Vector3(1, 0.1, 0)).normalized()
		var v := d.cross(u)
		var ring := []
		for i in seg:
			var t := TAU * (i + 0.5) / seg
			ring.append(u * cos(t) + v * sin(t))
		for i in seg:
			var p: Vector3 = ring[i]
			var q: Vector3 = ring[(i + 1) % seg]
			var pts := [a + p * r0, a + q * r0, b + q * r1, b + p * r1]
			var ns := [(p - d).normalized(), (q - d).normalized(), (q + d).normalized(), (p + d).normalized()]
			if r1 <= 0.0:
				pts.pop_back()
				ns.pop_back()
			face(pts, (p + q).normalized(), k, ns)
		if caps:
			for e in [[a, r0, -d], [b, r1, d]]:
				if e[1] > 0.0:
					var pts := []
					var ns := []
					for p in ring:
						pts.append(e[0] + p * e[1])
						ns.append((p + e[2]).normalized())
					face(pts, e[2], cap_col if cap_col != null else k, ns)

	# 벽에 붙은 네모 (창·금·줄): 가운데 c, 벽 안쪽 방향 u·v (절반 크기 벡터), 바깥 n
	func plate(c: Vector3, u: Vector3, v: Vector3, n: Vector3, k: Color) -> void:
		var i0 := idx.size()
		face([c - u - v, c + u - v, c + u + v, c - u + v], n, k)
		flats.append([i0, idx.size()])

	func add(o: Parts, xf: Transform3D) -> void:
		var i0 := pos.size()
		var j0 := idx.size()
		for f in o.flats:
			flats.append([j0 + f[0], j0 + f[1]])
		pos.append_array(xf * o.pos)
		nrm.append_array(Transform3D(xf.basis.orthonormalized(), Vector3.ZERO) * o.nrm)
		col.append_array(o.col)
		for i in o.idx:
			idx.append(i0 + i)

	func tris() -> int:
		return idx.size() / 3

	# only: "" 전부 · "body" 납작한 네모 빼고 · "flat" 그것만. 창 수천 개에 안 보이는 먹선을 또 그리지 않게 도시·난간이 둘로 나눠 씀 (Z1)
	func mesh(only := "", m := ArrayMesh.new()) -> ArrayMesh:
		if pos.is_empty():
			return m
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = TO_GODOT * pos
		arr[Mesh.ARRAY_NORMAL] = TO_GODOT * nrm
		arr[Mesh.ARRAY_COLOR] = col
		arr[Mesh.ARRAY_INDEX] = idx if only == "" else _cut(only == "flat")
		if arr[Mesh.ARRAY_INDEX].is_empty():
			return m
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		return m


	func _cut(want_flat: bool) -> PackedInt32Array:
		var out := PackedInt32Array()
		var at := 0
		for f in flats:
			out.append_array(idx.slice(f[0], f[1]) if want_flat else idx.slice(at, f[0]))
			at = f[1]
		if not want_flat:
			out.append_array(idx.slice(at))
		return out


# 건물 하나 더 (메뉴·대기실 무대가 사람 뒤를 받칠 때): c2 = 가운데, 앞 (−y) 벽에만 창
static func tower(p: Parts, c2: Vector2, w: float, top: float, t: float, seed_i: int) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = seed_i
	var base := -float(WC.ROOF.depth)
	var k := tone(t)
	_tower(p, Vector3(c2.x, c2.y, (top + base) / 2.0), Vector3(w, w, top - base), k, k.lightened(0.12))
	windows(p, r, Vector3(c2.x, c2.y - w / 2.0, base), Vector3(1, 0, 0), Vector3(0, -1, 0), w, top - base, k.lerp(Co.color(WC.CITY.window), 0.8 - t * 0.5), float(WC.CITY.win_fill))


static func tone(t: float) -> Color: # 0 = 가까운 보라 ~ 1 = 먼 주황빛
	var a: Array = WC.CITY.tones
	var f := clampf(t, 0.0, 1.0) * (a.size() - 1)
	var i := mini(int(f), a.size() - 2)
	return Co.color(a[i]).lerp(Co.color(a[i + 1]), f - i)


# 벽 한 면의 창: c = 벽 아래 가운데, u = 벽 방향 (단위), n 바깥, w·h 벽 크기
static func windows(p: Parts, r: RandomNumberGenerator, c: Vector3, u: Vector3, n: Vector3, w: float, h: float, k: Color, fill: float) -> void:
	var W: Array = WC.CITY.win # 창 폭·높이, 칸 간격 가로·세로
	var nx := int((w - 0.8) / float(W[2]))
	var nz := int((h - 0.8) / float(W[3]))
	for ix in nx:
		for iz in nz:
			if r.randf() > fill:
				continue
			p.plate(c + u * ((ix + 0.5 - nx / 2.0) * float(W[2])) + Vector3(0, 0, h - 1.1 - iz * float(W[3])) + n * 0.06, u * (float(W[0]) * 0.5), Vector3(0, 0, float(W[1]) * 0.5), n, k)


# 가운데 = 판 가운데 (0, 0), z 0 = 옥상 바닥. half = 판 반쪽 (칸). 돌려줌: 거리 판까지 든 메시 하나
static func build(half: float, low := false) -> Parts:
	var K: Dictionary = WC.CITY
	var p := Parts.new()
	var r := RandomNumberGenerator.new()
	r.seed = int(K.seed)
	var base := -float(WC.ROOF.depth)
	_street(p, r, half, base)
	var win := Co.color(K.window)
	for kind in ["far", "mid", "near"]:
		var R: Array = K[kind]
		for i in int(R[2]):
			var a: float = TAU * (i + 0.5 + r.randf_range(-0.25, 0.25)) / int(R[2])
			var dist: float = half + float(R[0]) + r.randf() * float(R[1])
			var sx := r.randf_range(R[4][0], R[4][1])
			var sy := r.randf_range(R[4][0], R[4][1])
			var top := r.randf_range(R[3][0], R[3][1])
			# 네모난 둘레를 따라 놓음 (대각선 쪽도 판에서 같은 거리)
			var d := Vector2(cos(a), sin(a))
			var c2 := d * dist / maxf(absf(d.x), absf(d.y))
			c2 += Vector2(signf(d.x) * sx, signf(d.y) * sy) * 0.3
			if kind != "far" and _in_crane(half, c2, maxf(sx, sy) * 0.5):
				continue
			var t: float = float(R[5]) + r.randf_range(-0.1, 0.12)
			var k := tone(t)
			var roof := k.lightened(0.12)
			if kind == "near":
				roof = Co.color(K.roof_green if i % 3 != 1 else K.roof_gray)
			var c := Vector3(c2.x, c2.y, 0)
			_tower(p, Vector3(c.x, c.y, (top + base) / 2.0), Vector3(sx, sy, top - base), k, roof)
			var wk := k.lerp(win, float(K.win_k[0]) - t * float(K.win_k[1]))
			# 판 쪽을 보는 두 벽에만 창
			var fill := float(K.win_fill) * (0.6 if low else 1.0)
			if absf(c.x) > half:
				var nx := Vector3(-signf(c.x), 0, 0)
				windows(p, r, Vector3(c.x + nx.x * sx / 2.0, c.y, base), Vector3(0, 1, 0), nx, sy, top - base, wk, fill)
			if absf(c.y) > half:
				var ny := Vector3(0, -signf(c.y), 0)
				windows(p, r, Vector3(c.x, c.y + ny.y * sy / 2.0, base), Vector3(1, 0, 0), ny, sx, top - base, wk, fill)
			if kind == "near":
				_neighbor(p, r, i, c + Vector3(0, 0, top), sx, sy, k)
			elif kind == "mid" and i % 3 == 0:
				p.box(c + Vector3(sx * 0.2, 0, top + 0.9), Vector3(2.2, 2.2, 1.8), k.lightened(0.05), Basis(), ["-z"])
				p.tube(c + Vector3(-sx * 0.25, 0, top), c + Vector3(-sx * 0.25, 0, top + 3.2), 0.07, 0.05, 4, Co.color(K.wire))
	_crane(p, Vector3(half + float(K.crane_at[0]) - 6.0, half + float(K.crane_at[1]) - 6.0, base))
	_chimney(p, Vector3(-half - 17.0, half + 13.0, base))
	_wires(p, half)
	return p


# 건물 상자 (도시는 점 없는 2단 색이라 벽마다 색을 안 바꿈 — 재질 flat_two, WC.CITY.flat)
static func _tower(p: Parts, c: Vector3, s: Vector3, k: Color, roof: Color) -> void:
	p.box(c, s, k, Basis(), ["-z"], roof)


static func _in_crane(half: float, c: Vector2, r: float) -> bool:
	var K: Dictionary = WC.CITY
	return c.distance_to(Vector2(half + float(K.crane_at[0]) - 6.0, half + float(K.crane_at[1]) - 6.0)) < r + 1.5


# 거리: 큰 판 + 판을 두른 찻길 네 줄 + 횡단보도·가운데 줄 + 자동차
static func _street(p: Parts, r: RandomNumberGenerator, half: float, z: float) -> void:
	var K: Dictionary = WC.CITY
	var up := Vector3(0, 0, 1)
	var s := float(K.size)
	p.plate(Vector3(0, 0, z), Vector3(s, 0, 0), Vector3(0, s, 0), up, Co.color(K.street))
	var road := Co.color(K.road)
	var mark := Co.color(K.mark)
	var at := half + 4.4 # 찻길 가운데 (판 끝에서)
	var w := 2.6 # 찻길 반폭
	for q in 4:
		var rot := Basis(Vector3(0, 0, 1), q * PI / 2.0)
		var c := rot * Vector3(0, at, z + 0.03)
		var u := rot * Vector3(1, 0, 0)
		var v := rot * Vector3(0, 1, 0)
		p.plate(c, u * (half + 40.0), v * w, up, road)
		for i in range(-9, 10):
			if absf(i * 3.2) < half + 1.5:
				p.plate(c + u * (i * 3.2) + up * 0.03, u * 0.85, v * 0.09, up, mark)
		for i in 7: # 횡단보도 (모퉁이 앞)
			p.plate(c + u * (half + 0.6) + v * ((i - 3) * 0.72) + up * 0.03, u * 1.0, v * 0.2, up, mark)
		for i in 3:
			var x := r.randf_range(-half - 3.0, half + 1.0)
			_car(p, c + u * x + v * (1.25 if i % 2 else -1.25) + up * 0.05, rot, Co.color(K.car[(q * 3 + i) % K.car.size()]))


static func _car(p: Parts, c: Vector3, rot: Basis, k: Color) -> void:
	p.box(c + Vector3(0, 0, 0.45), Vector3(2.3, 1.1, 0.6), k, rot, ["-z"])
	p.box(c + rot * Vector3(-0.1, 0, 0) + Vector3(0, 0, 0.95), Vector3(1.2, 0.95, 0.45), Co.color(WC.CITY.wire).lightened(0.25), rot, ["-z"], k)


# 이웃 옥상: 난간 + 물탱크·빨랫줄·실외기 중 하나
static func _neighbor(p: Parts, r: RandomNumberGenerator, i: int, c: Vector3, sx: float, sy: float, k: Color) -> void:
	var K: Dictionary = WC.CITY
	var pk := k.lightened(0.16)
	for s in [-1.0, 1.0]:
		p.box(c + Vector3(s * (sx / 2.0 - 0.12), 0, 0.3), Vector3(0.24, sy, 0.6), pk, Basis(), ["-z"])
		p.box(c + Vector3(0, s * (sy / 2.0 - 0.12), 0.3), Vector3(sx, 0.24, 0.6), pk, Basis(), ["-z"])
	match i % 3:
		0: # 물탱크
			var t := c + Vector3(sx * 0.18, sy * 0.15, 0)
			for q in [Vector3(-0.6, -0.6, 0), Vector3(0.6, -0.6, 0), Vector3(0, 0.7, 0)]:
				p.tube(t + q, t + q + Vector3(0, 0, 1.0), 0.09, 0.09, 4, Co.color(WC.ROOF_PROP.frame))
			p.tube(t + Vector3(0, 0, 1.0), t + Vector3(0, 0, 2.7), 1.05, 1.05, 10, Co.color(WC.ROOF_PROP.tank))
			p.tube(t + Vector3(0, 0, 2.7), t + Vector3(0, 0, 3.3), 1.2, 0.0, 10, Co.color(WC.ROOF_PROP.tank_dark))
		1: # 빨랫줄
			clothes(p, c + Vector3(-sx * 0.36, -sy * 0.1, 0), c + Vector3(sx * 0.36, sy * 0.05, 0), 1.9, i)
		2: # 옥탑방 + 실외기
			p.box(c + Vector3(-sx * 0.18, sy * 0.12, 1.1), Vector3(2.8, 2.4, 2.2), pk.lightened(0.08), Basis(), ["-z"], Co.color(K.roof_gray))
			p.plate(c + Vector3(-sx * 0.18 + 0.5, sy * 0.12 - 1.26, 0.85), Vector3(0.4, 0, 0), Vector3(0, 0, 0.8), Vector3(0, -1, 0), Co.color(WC.ROOF_PROP.door))
			p.box(c + Vector3(sx * 0.25, -sy * 0.1, 0.5), Vector3(1.2, 0.7, 0.9), Co.color(WC.ROOF_PROP.ac), Basis(), ["-z"])


# 빨랫줄: 두 장대 사이 늘어진 줄 + 셔츠·수건·바지. 색은 채도 낮은 것만
static func clothes(p: Parts, a: Vector3, b: Vector3, h: float, seed_i: int, cols: Array = WC.CITY.cloth, k := 1.0) -> void:
	var wire := Co.color(WC.CITY.wire)
	var pole := Co.color(WC.ROOF_PROP.frame)
	for e in [a, b]:
		p.tube(e, e + Vector3(0, 0, h + 0.15), 0.05 * k, 0.05 * k, 5, pole)
	var d := b - a
	var u := d.normalized()
	var n := u.cross(Vector3(0, 0, 1)).normalized()
	var ps := []
	for i in 9:
		var t := i / 8.0
		ps.append(a + d * t + Vector3(0, 0, h - 0.28 * h * 0.35 * sin(PI * t)))
	for i in 8:
		p.tube(ps[i], ps[i + 1], 0.014 * k, 0.014 * k, 3, wire, false)
	var count := int(d.length() / (0.95 * k))
	for i in count:
		var t := (i + 0.6) / (count + 0.2)
		var c: Vector3 = a + d * t + Vector3(0, 0, h - 0.28 * h * 0.35 * sin(PI * t))
		var kc := Co.color(cols[(i + seed_i) % cols.size()])
		var kind := (i * 2 + seed_i) % 3
		var pts: Array
		if kind == 0: # 셔츠
			pts = [Vector2(-0.2, 0), Vector2(0.2, 0), Vector2(0.44, -0.16), Vector2(0.36, -0.34), Vector2(0.22, -0.26), Vector2(0.24, -0.74), Vector2(-0.24, -0.74), Vector2(-0.22, -0.26), Vector2(-0.36, -0.34), Vector2(-0.44, -0.16)]
		elif kind == 1: # 수건
			pts = [Vector2(-0.28, 0), Vector2(0.28, 0), Vector2(0.27, -0.95), Vector2(-0.29, -0.9)]
		else: # 바지
			pts = [Vector2(-0.22, 0), Vector2(0.22, 0), Vector2(0.28, -0.9), Vector2(0.06, -0.9), Vector2(0.0, -0.34), Vector2(-0.06, -0.9), Vector2(-0.28, -0.88)]
		_cloth(p, c, u, n, pts, kc, k)


# 납작한 천 한 장: 앞뒤 면 + 얇은 두께 (먹선이 감싸게)
static func _cloth(p: Parts, c: Vector3, u: Vector3, n: Vector3, pts: Array, k: Color, scale: float) -> void:
	var flat := PackedVector2Array(pts)
	var tri := Geometry2D.triangulate_polygon(flat)
	var mid := Vector2.ZERO
	for q in pts:
		mid += q / pts.size()
	for sg in [-1.0, 1.0]:
		for i in range(0, tri.size(), 3):
			var f := []
			var ns := []
			for j in 3:
				var q: Vector2 = flat[tri[i + j]]
				f.append(c + (u * q.x + Vector3(0, 0, q.y)) * scale + n * sg * 0.02)
				ns.append((u * (q.x - mid.x) + Vector3(0, 0, q.y - mid.y) + n * sg * 0.05).normalized())
			p.face(f, n * sg, k, ns)


# 노란 타워 크레인: 옥상보다 한참 높고 팔은 서쪽 (−x), 갈고리에 블록 하나
static func _crane(p: Parts, c: Vector3) -> void:
	var k := Co.color(WC.CITY.crane)
	var ink := Co.color(WC.CITY.wire)
	var H := 15.5 - c.z # 팔 높이 (거리부터)
	p.box(c + Vector3(0, 0, H / 2.0), Vector3(1.0, 1.0, H), k, Basis(), ["-z"])
	for i in int(H / 1.7): # 기둥의 비스듬한 살
		var z := c.z + 1.0 + i * 1.7
		for f in [[Vector3(0, -0.53, 0), Vector3(1, 0, 0), Vector3(0, -1, 0)], [Vector3(-0.53, 0, 0), Vector3(0, 1, 0), Vector3(-1, 0, 0)]]:
			var s := 1.0 if i % 2 else -1.0
			var u: Vector3 = (f[1] * 0.42 * s + Vector3(0, 0, 0.72))
			var w: Vector3 = u.cross(f[2]).normalized() * 0.07
			p.plate(Vector3(c.x, c.y, z) + f[0], u, w, f[2], ink)
	var t := c + Vector3(0, 0, H)
	p.box(t + Vector3(-7.5, 0, 0.3), Vector3(21.0, 0.7, 0.6), k)
	for i in 14:
		var s := 1.0 if i % 2 else -1.0
		var u := Vector3(0.68, 0, 0.24 * s)
		p.plate(t + Vector3(-17.0 + i * 1.36, -0.37, 0.3), u, u.cross(Vector3(0, -1, 0)).normalized() * 0.05, Vector3(0, -1, 0), ink)
	p.box(t + Vector3(2.6, 0, -0.5), Vector3(1.6, 1.2, 1.4), Co.color(WC.ROOF_PROP.frame))
	p.box(t + Vector3(-0.9, -0.5, -0.4), Vector3(1.0, 1.1, 1.3), k.darkened(0.2))
	var top := t + Vector3(0, 0, 3.4)
	p.tube(t, top, 0.42, 0.12, 4, k)
	p.tube(top, t + Vector3(-13.0, 0, 0.6), 0.05, 0.05, 3, ink, false)
	p.tube(top, t + Vector3(2.9, 0, 0.6), 0.05, 0.05, 3, ink, false)
	var h := t + Vector3(-10.0, 0, 0)
	p.tube(h, h + Vector3(0, 0, -4.2), 0.045, 0.045, 3, ink, false)
	var piece := Color("b8545a") # 매달린 Z 블록 (채도 낮춤)
	for q in [[0, 0], [1, 0], [0, 1], [-1, 1]]:
		p.box(h + Vector3(q[0] * 1.25 - 0.1, 0, -6.2 + q[1] * 1.25), Vector3(1.22, 1.22, 1.22), piece)


# 목욕탕 굴뚝: 두 색 띠
static func _chimney(p: Parts, c: Vector3) -> void:
	var a := Co.color(WC.CITY.chimney[0])
	var b := Co.color(WC.CITY.chimney[1])
	var top := 12.0
	var h := top - c.z
	var n := 7
	for i in n:
		var z0 := c.z + h * i / n
		var z1 := c.z + h * (i + 1) / n
		p.tube(Vector3(c.x, c.y, z0), Vector3(c.x, c.y, z1), 1.5 - 0.5 * i / n, 1.5 - 0.5 * (i + 1) / n, 9, b if i % 2 == 0 else a, i == n - 1, Co.color(WC.CITY.wire))


# 전깃줄: 이웃 옥상의 장대 사이를 지나는 늘어진 먹 줄
static func _wires(p: Parts, half: float) -> void:
	var ink := Co.color(WC.CITY.wire)
	var r := float(WC.CITY.wire_r)
	var e := half + 12.0
	var poles := [Vector3(-e - 8.0, e, 0), Vector3(e + 2.0, e + 3.0, 0), Vector3(e + 1.0, -e, 0), Vector3(-e, -e - 2.0, 0)]
	for q in poles:
		p.tube(Vector3(q.x, q.y, -9.0), Vector3(q.x, q.y, 5.2), 0.2, 0.14, 6, Co.color(WC.ROOF_PROP.frame))
		p.box(Vector3(q.x, q.y, 4.5), Vector3(2.4, 0.14, 0.14), Co.color(WC.ROOF_PROP.frame), Basis(Vector3(0, 0, 1), atan2(q.y, q.x)))
	for i in poles.size():
		var a: Vector3 = poles[i]
		var b: Vector3 = poles[(i + 1) % poles.size()]
		for j in 3:
			var o := Vector3(j - 1.0, 0, 4.7 - 0.5 * (j % 2))
			var last := a + o
			for s in range(1, 13):
				var t := s / 12.0
				var q := a.lerp(b, t) + o - Vector3(0, 0, (1.7 + j * 0.35) * sin(PI * t))
				p.tube(last, q, r, r, 3, ink, false)
				last = q
