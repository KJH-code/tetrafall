# 닌자·탱크 몸을 코드로 만듦 (B1): 지금 몸 자료 (chars/data/bodies.bin) 와 같은 모양의 표 {nodes, mats, refs} + 메시 목록.
# 관절마다 색 정점 메시 하나 (부품 20개 안팎, 무늬 그림 없음) → body.gd 가 노드로 만들고 shaders/batch.gd 가 한 메시로 묶음.
# 정점 법선은 먹선용 (맞닿은 면들의 바깥 방향 평균). 면 밝기는 셰이더가 화면 미분으로 냄. UV2.x = 1 이면 플레이어 색
extends RefCounted

const K := preload("res://chars/cast_config.gd")

static var _tables := {} # 캐릭터 → 표 (한 번만 만듦)


static func has(ch: String) -> bool:
	return ch in K.CHARS


static func shape(ch: String) -> Dictionary:
	return K.SHAPE[ch]


# {nodes, mats, refs, meshes}
static func table(ch: String) -> Dictionary:
	if not _tables.has(ch):
		_tables[ch] = _ninja() if ch == "ninja" else _tank()
	return _tables[ch]


# ---------- 메시 도구: 닫힌 덩어리를 하나씩 더함 (방향은 부피 부호로 맞춤) ----------
class Kit:
	var vs := PackedVector3Array()
	var ns := PackedVector3Array()
	var cs := PackedColorArray()
	var us := PackedVector2Array()
	var ix := PackedInt32Array()
	var xf := Transform3D() # 앞으로 더할 덩어리의 자리

	func at(p: Vector3, rot_deg := Vector3.ZERO, sc := Vector3.ONE) -> Kit:
		xf = Transform3D(Basis.from_euler(rot_deg * PI / 180.0, EULER_ORDER_ZYX) * Basis.from_scale(sc), p)
		return self

	func home() -> Kit:
		xf = Transform3D()
		return self

	# 점·삼각형 → 덩어리. open 이면 out 쪽을 앞면으로 (띠·눈동자: 뒷면이 없어 먹선이 안 생김)
	func solid(p: PackedVector3Array, tri: PackedInt32Array, col: String, open := Vector3.ZERO) -> void:
		var base := vs.size()
		var q := PackedVector3Array()
		for v in p:
			q.append(xf * v)
		var vol := 0.0
		for i in range(0, tri.size(), 3):
			if open == Vector3.ZERO:
				vol += q[tri[i]].dot(q[tri[i + 1]].cross(q[tri[i + 2]]))
			else:
				vol += (q[tri[i + 1]] - q[tri[i]]).cross(q[tri[i + 2]] - q[tri[i]]).dot(xf.basis * open)
		var nn := PackedVector3Array()
		nn.resize(q.size())
		for i in range(0, tri.size(), 3):
			var a := tri[i]
			var b := tri[i + 1]
			var c := tri[i + 2]
			if vol > 0.0: # 고도는 시계 방향이 앞면
				var s := b
				b = c
				c = s
			ix.append_array([base + a, base + b, base + c])
			var n := (q[c] - q[a]).cross(q[b] - q[a]).normalized() # 바깥
			nn[a] += n
			nn[b] += n
			nn[c] += n
		var pl := col == "player" or col == "dark"
		var color: Color = Color.WHITE if col == "player" else (K.PLAYER_DARK if col == "dark" else K.COL[col])
		for i in q.size():
			vs.append(q[i])
			ns.append(nn[i].normalized() if nn[i].length() > 1e-6 else Vector3(0, 0, 1))
			cs.append(color)
			us.append(Vector2(1.0 if pl else 0.0, 0.0))

	# 고리 여러 개를 이은 덩어리 (양 끝은 막음)
	func rings(rs: Array, col: String) -> void:
		var n: int = rs[0].size()
		var p := PackedVector3Array()
		var tri := PackedInt32Array()
		for r in rs:
			p.append_array(r)
		for j in rs.size() - 1:
			for i in n:
				var a := j * n + i
				var b := j * n + (i + 1) % n
				tri.append_array([a, b, a + n, b, b + n, a + n])
		for e in [0, rs.size() - 1]:
			var c := Vector3.ZERO
			for v in rs[e]:
				c += v
			var ci := p.size()
			p.append(c / n)
			for i in n:
				var a: int = e * n + i
				var b: int = e * n + (i + 1) % n
				tri.append_array([b, a, ci] if e == 0 else [a, b, ci])
		solid(p, tri, col)

	func ball(c: Vector3, r: Vector3, col: String, seg := 8, rows := 4) -> void:
		var rs := []
		for j in range(1, rows + 1):
			var a := PI * j / (rows + 1.0)
			var ring := PackedVector3Array()
			for i in seg:
				var b := TAU * (i + 0.5) / seg
				ring.append(c + Vector3(cos(b) * sin(a) * r.x, sin(b) * sin(a) * r.y, -cos(a) * r.z))
			rs.append(ring)
		var lo := PackedVector3Array()
		var hi := PackedVector3Array()
		for i in seg: # 위아래 끝은 좁은 고리로 (한 점이면 법선이 하나라 먹선이 뾰족해짐)
			var b := TAU * (i + 0.5) / seg
			lo.append(c + Vector3(cos(b) * 0.18 * r.x, sin(b) * 0.18 * r.y, -r.z))
			hi.append(c + Vector3(cos(b) * 0.18 * r.x, sin(b) * 0.18 * r.y, r.z))
		rings([lo] + rs + [hi], col)

	# 길을 따라가는 관 (팔다리·끈·손잡이). rad = 점마다 반지름 (또는 [옆, 앞뒤])
	func tube(path: Array, rad: Array, col: String, seg := 7, twist := 0.5) -> void:
		var rs := []
		var x := Vector3.ZERO
		for j in path.size():
			var d: Vector3 = (path[mini(j + 1, path.size() - 1)] - path[maxi(j - 1, 0)]).normalized()
			if j == 0:
				x = (Vector3(1, 0, 0) if absf(d.x) < 0.9 else Vector3(0, 1, 0))
			x = (x - d * x.dot(d)).normalized()
			var y := d.cross(x)
			var r = rad[j]
			var rx: float = r[1] if r is Array else r
			var ry: float = r[0] if r is Array else r
			var ring := PackedVector3Array()
			for i in seg:
				var b := TAU * (i + twist) / seg
				ring.append(path[j] + x * cos(b) * rx + y * sin(b) * ry)
			rs.append(ring)
		rings(rs, col)

	# 세로축 돌린 모양: prof = [[z, r], …] (또는 [z, rx, ry]). wave = 끝 고리의 z 를 하나 걸러 이만큼 (천 밑단)
	func lathe(prof: Array, col: String, seg := 12, twist := 0.5, wave := 0.0) -> void:
		var rs := []
		for j in prof.size():
			var q: Array = prof[j]
			var ring := PackedVector3Array()
			for i in seg:
				var b := TAU * (i + twist) / seg
				ring.append(Vector3(cos(b) * q[1], sin(b) * (q[2] if q.size() > 2 else q[1]), q[0] - (wave if j == 0 and i % 2 == 0 else 0.0)))
			rs.append(ring)
		rings(rs, col)

	func box(c: Vector3, s: Vector3, col: String, top := 1.0) -> void:
		var rs := []
		for z in [-0.5, 0.5]:
			var k: float = top if z > 0.0 else 1.0
			rs.append(PackedVector3Array([c + Vector3(-s.x * 0.5 * k, -s.y * 0.5 * k, s.z * z), c + Vector3(s.x * 0.5 * k, -s.y * 0.5 * k, s.z * z),
				c + Vector3(s.x * 0.5 * k, s.y * 0.5 * k, s.z * z), c + Vector3(-s.x * 0.5 * k, s.y * 0.5 * k, s.z * z)]))
		rings(rs, col)

	# 납작한 다각형 기둥 (밑창·글자 판·자석): pts = xy 평면, z0~z1
	func slab(pts: Array, z0: float, z1: float, col: String, top := 1.0) -> void:
		var a := PackedVector3Array()
		var b := PackedVector3Array()
		for q in pts:
			a.append(Vector3(q[0], q[1], z0))
			b.append(Vector3(q[0] * top, q[1] * top, z1))
		rings([a, b], col)

	# 면에 붙는 띠 (뒷면 없음 = 먹선 없음): 왼쪽 줄·오른쪽 줄
	func strip(l: Array, r: Array, col: String, out: Vector3) -> void:
		var p := PackedVector3Array()
		var tri := PackedInt32Array()
		for i in l.size():
			p.append(l[i])
			p.append(r[i])
		for i in l.size() - 1:
			var a := i * 2
			tri.append_array([a, a + 1, a + 2, a + 1, a + 3, a + 2])
		solid(p, tri, col, out)

	# 팔다리 바깥 줄무늬: a→b 관 (반지름 r0→r1) 의 dir 쪽 면에 너비 w
	func side(a: Vector3, b: Vector3, r0: float, r1: float, dir: Vector3, w: float, col: String) -> void:
		var ax := (b - a).normalized()
		var o := (dir - ax * dir.dot(ax)).normalized()
		var s := ax.cross(o) * w * 0.5
		var e := 0.006
		strip([a + o * (r0 + e) - s, b + o * (r1 + e) - s], [a + o * (r0 + e) + s, b + o * (r1 + e) + s], col, o)

	# 구 앞쪽 조각 (눈동자·복면 틈): 가운데 c, 반지름 r, 앞 (+x) 둘레로 가로 ±aw·세로 ±ah 도 타원
	func cap(c: Vector3, r: Vector3, aw: float, ah: float, col: String, seg := 10, rows := 2, tilt := 0.0) -> void:
		var p := PackedVector3Array([c + Vector3(r.x, 0, 0)])
		var tri := PackedInt32Array()
		for j in range(1, rows + 1):
			for i in seg:
				var b := TAU * i / seg
				var y := deg_to_rad(cos(b) * aw * j / rows)
				var z := deg_to_rad(sin(b) * ah * j / rows)
				var v := Vector3(cos(y) * cos(z), sin(y) * cos(z), sin(z))
				p.append(c + Vector3(v.x * r.x, v.y * r.y, v.z * r.z + tilt * (v.x - 1.0)))
		for i in seg:
			tri.append_array([0, 1 + i, 1 + (i + 1) % seg])
			for j in range(1, rows):
				var a := 1 + (j - 1) * seg + i
				var b := 1 + (j - 1) * seg + (i + 1) % seg
				tri.append_array([a, a + seg, b, b, a + seg, b + seg])
		solid(p, tri, col, Vector3(1, 0, 0))

	func mesh() -> ArrayMesh:
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = vs
		a[Mesh.ARRAY_NORMAL] = ns
		a[Mesh.ARRAY_COLOR] = cs
		a[Mesh.ARRAY_TEX_UV2] = us
		a[Mesh.ARRAY_INDEX] = ix
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		return m


# ---------- 노드 표 ----------
class Rig:
	var nodes: Array = []
	var meshes: Array = []
	var refs := {}

	func add(parent: int, p: Vector3, kit: Kit = null, hidden := false) -> int:
		var e := {"p": [p.x, p.y, p.z], "q": [0.0, 0.0, 0.0, 1.0], "s": [1.0, 1.0, 1.0], "parent": parent}
		if kit != null:
			e.geo = meshes.size()
			e.mat = 0
			meshes.append(kit.mesh())
		if hidden:
			e.hidden = true
		nodes.append(e)
		return nodes.size() - 1

	func ref(i: int) -> Dictionary:
		return {"node": i}


# 두 캐릭터 같은 뼈대: 관절 노드 + 관절마다 메시 한 장 (늘어나는 팔은 메시만 늘림). kits = {torso, hips, head, upper[2], fore[2], hand[2], thigh[2], shin[2], foot[2]}
static func _rig(ch: String, kits: Dictionary) -> Rig:
	var d: Dictionary = K.SHAPE[ch]
	var r := Rig.new()
	var R := r.refs
	var root := r.add(-1, Vector3.ZERO)
	var rig := r.add(root, Vector3(0, 0, 0.8))
	var parts := r.add(rig, Vector3(0, 0, -0.8))
	var sc := r.add(parts, Vector3.ZERO)
	r.nodes[sc].s = [d.scale, d.scale, d.scale]
	var hips := r.add(sc, Vector3(0, 0, d.foot + d.shin + d.thigh))
	r.add(hips, Vector3.ZERO, kits.hips)
	var waist := r.add(hips, Vector3(0, 0, d.waistUp))
	var torso := r.add(waist, Vector3.ZERO, kits.torso)
	var neck := r.add(waist, Vector3(0, 0, d.torso))
	var headm := r.add(neck, Vector3.ZERO, kits.head)
	R.rig = r.ref(rig)
	R.parts = r.ref(parts)
	R.hips = r.ref(hips)
	R.waist = r.ref(waist)
	R.torso = r.ref(torso)
	R.neck = r.ref(neck)
	R.headm = r.ref(headm)
	for k in ["shoulders", "elbows", "hands", "thighs", "knees", "feet", "upm", "form", "thm", "shm", "handm", "footm", "eyes", "pupils", "lids", "shut", "brows"]:
		R[k] = []
	for i in 2:
		var s := 1.0 if i else -1.0
		var sh := r.add(waist, Vector3(0, s * d.shoulderY, d.shoulderZ))
		R.upm.append(r.ref(r.add(sh, Vector3.ZERO, kits.upper[i])))
		var el := r.add(sh, Vector3(0, 0, -d.upper))
		R["form"].append(r.ref(r.add(el, Vector3.ZERO, kits.fore[i])))
		var ha := r.add(el, Vector3(0, 0, -d.lower))
		R.handm.append(r.ref(r.add(ha, Vector3.ZERO, kits.hand[i])))
		R.shoulders.append(r.ref(sh))
		R.elbows.append(r.ref(el))
		R.hands.append(r.ref(ha))
	for i in 2:
		var s := 1.0 if i else -1.0
		var th := r.add(hips, Vector3(0, s * d.hipY, 0))
		R.thm.append(r.ref(r.add(th, Vector3.ZERO, kits.thigh[i])))
		var kn := r.add(th, Vector3(0, 0, -d.thigh))
		R.shm.append(r.ref(r.add(kn, Vector3.ZERO, kits.shin[i])))
		var ft := r.add(kn, Vector3(0, 0, -d.shin))
		R.footm.append(r.ref(r.add(ft, Vector3.ZERO, kits.foot[i])))
		R.thighs.append(r.ref(th))
		R.knees.append(r.ref(kn))
		R.feet.append(r.ref(ft))
	_eyes(r, ch, neck)
	return r


# 눈·눈꺼풀·감은 눈·입 (chars/face.gd 가 표정마다 자리·크기·보이기를 바꿈). 눈 노드 원점 = 흰자 가운데
static func _eyes(r: Rig, ch: String, neck: int) -> void:
	var E: Dictionary = K.EYE[ch]
	var lid := "player" if ch == "ninja" or K.BUCKET_PLAYER_COLOR else "red"
	for i in 2:
		var s := 1.0 if i else -1.0
		var rr: float = E.r * (E.uneven if i else 1.0)
		var w := Kit.new()
		w.ball(Vector3.ZERO, Vector3(rr * 0.92, rr, rr), "white", 10, 5)
		var eye := r.add(neck, Vector3(E.at[0], s * E.at[1], E.at[2]), w)
		var p := Kit.new()
		p.cap(Vector3.ZERO, Vector3(rr * 0.92, rr, rr) * 1.03, rad_to_deg(asin(E.pupil)), rad_to_deg(asin(E.pupil)) * 1.12, "ink", 10, 2)
		p.cap(Vector3.ZERO, Vector3(rr * 0.92, rr, rr) * 1.045, 7.0, 7.0, "white", 6, 1) # 반짝 한 점
		var q := 8 + 1 # 반짝을 눈동자 왼쪽 위로 (마지막 덩어리)
		for k in range(p.vs.size() - 7, p.vs.size()):
			p.vs[k] = Basis.from_euler(Vector3(0, deg_to_rad(-q), deg_to_rad(q))) * p.vs[k]
		var pu := r.add(eye, Vector3.ZERO, p)
		# 눈꺼풀: 흰자보다 조금 큰 반구 껍질 — 위에서 덮음 (노려봄·반쯤)
		var l := Kit.new()
		var rs := []
		for j in 4:
			var a := PI * 0.5 * j / 3.0
			var ring := PackedVector3Array()
			for m in 10:
				var b := TAU * (m + 0.5) / 10.0
				ring.append(Vector3(cos(b) * cos(a) * rr * 1.0, sin(b) * cos(a) * rr * 1.1, sin(a) * rr * 1.12))
			rs.append(ring)
		l.rings(rs, lid)
		var li := r.add(eye, Vector3.ZERO, l, true)
		# 감은 눈: '>' (찡그림) 와 '^' (웃음) 는 같은 꺾은선을 돌려 씀
		var c := Kit.new()
		var y := rr * 0.72
		var th := 0.012 if ch == "ninja" else 0.022 # 검은 눈구멍 위에선 흰 줄
		c.tube([Vector3(0.02, -y, -y * 0.55), Vector3(0.045, 0, y * 0.65), Vector3(0.02, y, -y * 0.55)], [th, th * 1.3, th], "ink" if ch == "ninja" else "white", 5)
		var sh := r.add(neck, Vector3(E.at[0] + 0.05, s * E.at[1], E.at[2]), c, true)
		r.refs.eyes.append(r.ref(eye))
		r.refs.pupils.append(r.ref(pu))
		r.refs.lids.append(r.ref(li))
		r.refs.shut.append(r.ref(sh))


# 벌린 입 (노드 원점 = 입 가운데, 앞 +x): 어두운 구멍 + 혀
static func _mouth(w: float, h: float) -> Kit:
	var k := Kit.new()
	k.at(Vector3.ZERO)
	k.ball(Vector3.ZERO, Vector3(0.035, w, h), "mouth", 10, 3)
	k.ball(Vector3(0.022, 0, -h * 0.5), Vector3(0.03, w * 0.6, h * 0.36), "tongue", 8, 2)
	return k


static func _finish(r: Rig, card: Dictionary) -> Dictionary:
	r.refs.card = card
	return {"nodes": r.nodes, "mats": [{"kind": "toon", "color": 0xffffff, "outline": true, "skin": false, "cast": true}], "refs": r.refs, "meshes": r.meshes}


# ---------- 닌자: 티셔츠 복면 (목둘레 = 눈 틈, 소매를 뒤에서 묶음) · 츄리닝 · 삼선 슬리퍼 ----------
static func _ninja() -> Dictionary:
	var d: Dictionary = K.SHAPE.ninja
	var hz: float = d.headZ
	var hr := Vector3(d.headR[0], d.headR[1], d.headR[2])
	var k := {}
	var h := Kit.new()
	h.ball(Vector3(0, 0, 0.0), Vector3(0.15, 0.175, 0.12), "navy", 8, 3)
	k.hips = h
	var t := Kit.new()
	t.lathe([[-0.05, 0.135, 0.16], [0.0, 0.158, 0.188]], "navy2", 8) # 허리 시보리
	t.lathe([[-0.005, 0.15, 0.18], [0.16, 0.17, 0.215], [0.3, 0.168, 0.24], [0.38, 0.12, 0.175], [0.42, 0.07, 0.09]], "navy", 8)
	t.strip([Vector3(0.158, 0.022, 0.0), Vector3(0.164, 0.022, 0.16), Vector3(0.162, 0.022, 0.3), Vector3(0.118, 0.022, 0.38)],
		[Vector3(0.158, -0.022, 0.0), Vector3(0.164, -0.022, 0.16), Vector3(0.162, -0.022, 0.3), Vector3(0.118, -0.022, 0.38)], "white", Vector3(1, 0, 0.1)) # 지퍼
	k.torso = t
	# 머리: 복면 + 눈 틈 (살색) + 목둘레 시보리 + 매듭 + 밑단 자락
	var m := Kit.new()
	m.ball(Vector3(0, 0, hz), hr, "player", 10, 5)
	m.cap(Vector3(0, 0, hz + 0.045), hr * Vector3(1.03, 1.04, 1.0), 62.0, 20.0, "skin", 14, 3)
	var rim := []
	var rr := []
	for i in 15:
		var b := TAU * i / 14.0
		var y := deg_to_rad(cos(b) * 65.0)
		var z := deg_to_rad(sin(b) * 22.0)
		rim.append(Vector3(cos(y) * cos(z) * hr.x * 1.03, sin(y) * cos(z) * hr.y * 1.04, sin(z) * hr.z + hz + 0.045))
		rr.append(0.024)
	m.tube(rim, rr, "dark", 5)
	m.lathe([[-0.11, 0.24, 0.3], [-0.02, 0.2, 0.25], [0.07, 0.2, 0.2]], "player", 10, 0.5, 0.05) # 어깨에 걸린 밑단
	m.ball(Vector3(-0.33, 0, hz + 0.02), Vector3(0.085, 0.1, 0.095), "dark", 7, 3)
	m.at(Vector3(-0.27, 0.0, hz - 0.155), Vector3(0, -28, 0))
	m.box(Vector3.ZERO, Vector3(0.03, 0.12, 0.085), "white") # 목 뒤 상표
	k.head = m
	k.upper = []
	k.fore = []
	k.hand = []
	k.thigh = []
	k.shin = []
	k.foot = []
	for i in 2:
		var s := 1.0 if i else -1.0
		var o := Vector3(0, s, 0)
		var u := Kit.new()
		u.tube([Vector3(0, 0, 0.055), Vector3(0, 0, 0.02), Vector3(0, 0, -d.upper), Vector3(0, 0, -d.upper - 0.03)], [0.055, 0.095, 0.08, 0.045], "navy", 8)
		u.side(Vector3(0, 0, 0.01), Vector3(0, 0, -d.upper), 0.09, 0.075, o, 0.05, "white")
		k.upper.append(u)
		var f := Kit.new()
		f.tube([Vector3(0, 0, 0.03), Vector3(0, 0, -0.01), Vector3(0, 0, -d.lower + 0.05)], [0.045, 0.078, 0.075], "navy", 8)
		f.side(Vector3(0, 0, -0.01), Vector3(0, 0, -d.lower + 0.055), 0.074, 0.07, o, 0.05, "white")
		f.tube([Vector3(0, 0, -d.lower + 0.06), Vector3(0, 0, -d.lower + 0.01)], [0.084, 0.076], "navy2", 8) # 소매 끝
		k.fore.append(f)
		var a := Kit.new() # 주먹: 손등이 위, 엄지는 안쪽
		a.ball(Vector3(0.0, 0, -0.08), Vector3(0.138, 0.128, 0.13), "skin", 8, 4)
		a.ball(Vector3(0.085, -s * 0.05, -0.05), Vector3(0.05, 0.055, 0.045), "skin", 6, 2)
		k.hand.append(a)
		var th := Kit.new()
		th.tube([Vector3(0, 0, 0.06), Vector3(0, 0, 0.01), Vector3(0, 0, -d.thigh), Vector3(0, 0, -d.thigh - 0.035)], [0.08, 0.125, 0.1, 0.055], "navy", 8)
		th.side(Vector3(0, 0, 0.0), Vector3(0, 0, -d.thigh), 0.12, 0.094, o, 0.055, "white")
		k.thigh.append(th)
		var n := Kit.new()
		if i == 0:
			n.tube([Vector3(0, 0, 0.04), Vector3(0, 0, 0.0), Vector3(0, 0, -d.shin + 0.03)], [0.055, 0.098, 0.088], "navy", 8)
			n.side(Vector3(0, 0, 0.0), Vector3(0, 0, -d.shin + 0.035), 0.092, 0.083, o, 0.055, "white")
			n.tube([Vector3(0, 0, -d.shin + 0.04), Vector3(0, 0, -d.shin - 0.01)], [0.098, 0.09], "navy2", 8)
			n.tube([Vector3(0, 0, -d.shin), Vector3(0, 0, -d.shin - 0.045)], [0.05, 0.05], "skin", 6)
		else: # 왼쪽 바짓단은 걷어 올림 (일부러 어긋나게)
			n.tube([Vector3(0, 0, 0.04), Vector3(0, 0, 0.0), Vector3(0, 0, -0.07)], [0.055, 0.098, 0.1], "navy", 8)
			n.tube([Vector3(0, 0, -0.055), Vector3(0, 0, -0.085), Vector3(0, 0, -0.115)], [0.1, 0.122, 0.105], "navy2", 8)
			n.tube([Vector3(0, 0, -0.1), Vector3(-0.01, 0, -0.16), Vector3(0, 0, -d.shin - 0.045)], [0.072, 0.076, 0.052], "skin", 7)
		k.shin.append(n)
		# 슬리퍼: 두꺼운 밑창 + 발 + 띠 (흰 줄 셋). 발목 노드 기준 바닥 z = −foot
		var b := Kit.new()
		var z0: float = -d.foot
		b.slab([[-0.12, -0.062], [-0.06, -0.08], [0.1, -0.095], [0.2, -0.085], [0.245, -0.03], [0.235, 0.045], [0.17, 0.09], [0.02, 0.085], [-0.09, 0.072], [-0.135, 0.02]], z0, z0 + 0.05, "slip", 1.04)
		b.ball(Vector3(0.03, 0, z0 + 0.085), Vector3(0.13, 0.066, 0.05), "skin", 8, 3)
		b.ball(Vector3(0.175, 0, z0 + 0.075), Vector3(0.05, 0.072, 0.036), "skin", 8, 2)
		var hoop := func(x0: float, x1: float, e: float, col: String, open: bool) -> void:
			var a0 := []
			var a1 := []
			for j in 7:
				var g := PI * j / 6.0
				var yz := Vector3(0, -cos(g) * (0.1 + e), z0 + 0.045 + sin(g) * (0.098 + e))
				a0.append(yz + Vector3(x0, 0, 0))
				a1.append(yz * Vector3(1, 0.96, 1) + Vector3(x1, 0, -0.012))
			if open:
				b.strip(a0, a1, col, Vector3(0, 0, 1))
			else:
				b.rings([PackedVector3Array(a0), PackedVector3Array(a1)], col)
		hoop.call(-0.015, 0.145, 0.0, "slip", false)
		for q in 3:
			hoop.call(0.008 + q * 0.046, 0.033 + q * 0.046, 0.007, "white", true)
		k.foot.append(b)
	var r := _rig("ninja", k)
	var neck: int = r.refs.neck.node
	var waist: int = r.refs.waist.node
	# 묶은 소매 두 가닥 (흔들림: refs.flaps, 뿌리 = 매듭)
	r.refs.flaps = []
	for i in 2:
		var s := 1.0 if i else -1.0
		var f := Kit.new()
		var L := 1.0 if i else 0.84
		f.tube([Vector3(0.03, 0, 0), Vector3(-0.1, s * 0.03, 0.05) * L, Vector3(-0.25, s * 0.07, 0.05) * L, Vector3(-0.42, s * 0.09, -0.04) * L], [0.04, 0.062, 0.088, 0.11], "player", 7)
		f.tube([Vector3(-0.4, s * 0.088, -0.03) * L, Vector3(-0.455, s * 0.094, -0.062) * L], [0.12, 0.122], "dark", 7) # 소매 끝단
		f.tube([Vector3(-0.45, s * 0.094, -0.06) * L, Vector3(-0.46, s * 0.095, -0.066) * L], [0.082, 0.08], "ink", 7) # 소매 구멍
		var n := r.add(neck, Vector3(-0.36, s * 0.035, hz + 0.03), f)
		r.nodes[n].flap = true
		r.refs.flaps.append({"obj": r.ref(n), "base": [-0.72, 0.2][i], "side": s, "lift": [0.8, 0.3][i], "flutter": 0.22, "yaw": s * [0.95, 0.8][i]})
	r.refs.mouth = r.ref(r.add(neck, Vector3(hr.x * 0.98, 0.0, hz - 0.155), _mouth(0.075, 0.07), true))
	return _finish(r, {"head": r.ref(r.add(neck, Vector3(0, 0, hz + hr.z))), "face": r.ref(r.add(neck, Vector3(hr.x, 0, hz))), "chest": r.ref(r.add(waist, Vector3(0.17, 0, 0.24))),
		"back": r.ref(r.add(waist, Vector3(-0.17, 0, 0.24))), "waist": r.ref(r.add(waist, Vector3(0, 0, 0.0))), "butt": r.ref(r.add(r.refs.hips.node, Vector3(-0.15, 0, -0.02))),
		"hand_R": r.ref(r.add(r.refs.hands[0].node, Vector3(0, 0, -0.075))), "foot_R": r.ref(r.add(r.refs.feet[0].node, Vector3(0.03, 0, -d.foot))), "foot_L": r.ref(r.add(r.refs.feet[1].node, Vector3(0.03, 0, -d.foot)))})


# ---------- 탱크: 양동이 투구 · 쓰레기통 몸 · 뚜껑 방패 · 노란 장화 ----------
static func _tank() -> Dictionary:
	var d: Dictionary = K.SHAPE.tank
	var bucket := "player" if K.BUCKET_PLAYER_COLOR else "red"
	var k := {}
	var h := Kit.new()
	h.ball(Vector3(0, 0, 0.01), Vector3(0.27, 0.33, 0.13), "pants", 9, 2)
	k.hips = h
	var t := Kit.new() # 쓰레기통: 위가 넓은 통 + 두른 띠 둘 + 두꺼운 테
	t.lathe([[-0.02, 0.355], [0.0, 0.385], [0.7, 0.475], [0.73, 0.42]], "tin", 12)
	for z in [0.17, 0.43]:
		var r0: float = 0.385 + 0.09 * z / 0.7
		t.lathe([[z - 0.03, r0 + 0.012], [z - 0.012, r0 + 0.034], [z + 0.012, r0 + 0.034], [z + 0.03, r0 + 0.012]], "tin2", 12)
	t.lathe([[-0.035, 0.4], [0.03, 0.41]], "tin2", 12)
	t.lathe([[0.57, 0.485], [0.63, 0.555], [0.72, 0.525], [0.775, 0.38]], "dark", 12) # 목도리
	t.at(Vector3(0.36, -0.3, 0.7), Vector3(0, 0, -40))
	t.ball(Vector3(0.03, 0, 0), Vector3(0.1, 0.1, 0.09), "dark", 7, 3) # 매듭
	k.torso = t
	# 머리: 맨얼굴 아래쪽 + 거꾸로 쓴 양동이 (테가 두껍고 비스듬) + 눈 구멍 + 손잡이
	var m := Kit.new()
	m.ball(Vector3(0, 0, d.headZ), Vector3(d.headR[0], d.headR[1], d.headR[2]), "skin", 10, 4)
	m.at(Vector3(0, 0, 0.215), Vector3(0, 0, 0))
	m.lathe([[0.0, 0.375], [0.44, 0.285], [0.46, 0.25]], bucket, 11)
	m.lathe([[-0.035, 0.395], [-0.02, 0.425], [0.03, 0.425], [0.045, 0.385]], "dark", 11)
	m.lathe([[0.43, 0.24], [0.49, 0.235]], "dark", 11)
	m.cap(Vector3(0, 0, 0.2), Vector3(0.372, 0.36, 0.33), 50.0, 17.0, "ink", 14, 3, -0.12)
	for s in [-1.0, 1.0]:
		m.ball(Vector3(0.0, s * 0.385, 0.05), Vector3(0.04, 0.045, 0.04), "tin2", 6, 2)
	var arc := []
	var ar := []
	for i in 9: # 손잡이: 턱 밑으로 늘어짐, 한쪽으로 처지게
		var b := PI * i / 8.0
		arc.append(Vector3(sin(b) * 0.37, -cos(b) * 0.41, 0.05 - sin(b) * 0.3 - 0.03 * cos(b) * sin(b)))
		ar.append(0.021)
	m.tube(arc, ar, "tin", 5)
	k.head = m
	k.upper = []
	k.fore = []
	k.hand = []
	k.thigh = []
	k.shin = []
	k.foot = []
	for i in 2:
		var s := 1.0 if i else -1.0
		var u := Kit.new()
		u.tube([Vector3(0, -s * 0.03, 0.09), Vector3(0, 0, 0.03), Vector3(0, 0, -0.1)], [0.1, 0.15, 0.142], "white", 8) # 런닝 소매
		u.tube([Vector3(0, 0, 0.0), Vector3(0, 0, -d.upper), Vector3(0, 0, -d.upper - 0.05)], [0.118, 0.1, 0.055], "skin", 8)
		k.upper.append(u)
		var f := Kit.new()
		f.tube([Vector3(0, 0, 0.05), Vector3(0, 0, 0.0), Vector3(0, 0, -0.09), Vector3(0, 0, -d.lower - 0.02)], [0.055, 0.1, 0.115, 0.088], "skin", 8)
		k.fore.append(f)
		var a := Kit.new()
		a.ball(Vector3(0.0, 0, -0.1), Vector3(0.165, 0.155, 0.155), "skin", 9, 4)
		a.ball(Vector3(0.115, -s * 0.07, -0.065), Vector3(0.062, 0.07, 0.056), "skin", 6, 2)
		k.hand.append(a)
		var th := Kit.new()
		th.tube([Vector3(0, 0, 0.05), Vector3(0, 0, 0.0), Vector3(0, 0, -d.thigh), Vector3(0, 0, -d.thigh - 0.04)], [0.12, 0.155, 0.135, 0.08], "pants", 8)
		k.thigh.append(th)
		var n := Kit.new()
		n.tube([Vector3(0, 0, 0.055), Vector3(0, 0, 0.0)], [0.175, 0.17], "boot2", 9) # 장화 목 테
		n.tube([Vector3(0, 0, 0.02), Vector3(0, 0, -d.shin), Vector3(0, 0, -d.shin - 0.05)], [0.152, 0.138, 0.12], "boot", 9)
		k.shin.append(n)
		var b := Kit.new()
		var z0: float = -d.foot
		b.slab([[-0.14, -0.09], [-0.04, -0.12], [0.14, -0.15], [0.26, -0.13], [0.315, -0.04], [0.315, 0.05], [0.25, 0.135], [0.12, 0.15], [-0.05, 0.12], [-0.15, 0.08]], z0, z0 + 0.05, "boot2", 1.02)
		b.ball(Vector3(0.13, 0, z0 + 0.1), Vector3(0.18, 0.142, 0.1), "boot", 9, 3)
		b.ball(Vector3(-0.02, 0, z0 + 0.12), Vector3(0.14, 0.128, 0.11), "boot", 9, 3)
		k.foot.append(b)
	var r := _rig("tank", k)
	var neck: int = r.refs.neck.node
	var waist: int = r.refs.waist.node
	# 등 망토 (수건) 와 목도리 꼬리 — 흔들림
	r.refs.flaps = []
	var c := Kit.new()
	var rs := []
	for j in 5:
		var z := -0.17 * j
		var w := 0.3 + 0.045 * j
		var ring := PackedVector3Array()
		for q in 5:
			var y := lerpf(-w, w, q / 4.0)
			ring.append(Vector3(-0.03 - 0.035 * j - 0.06 * (1.0 - pow(y / w, 2.0)), y, z - (0.07 if j == 4 and q % 2 == 0 else 0.0)))
		for q in range(4, -1, -1):
			var y := lerpf(-w, w, q / 4.0)
			ring.append(Vector3(0.015 - 0.035 * j - 0.06 * (1.0 - pow(y / w, 2.0)), y, z - (0.07 if j == 4 and q % 2 == 0 else 0.0)))
		rs.append(ring)
	c.rings(rs, "dark")
	var cn := r.add(waist, Vector3(-0.46, 0, 0.72), c)
	r.refs.flaps.append({"obj": r.ref(cn), "base": 0.06, "side": 0.0, "lift": 0.95, "flutter": 0.1, "yaw": 0.0})
	# 뚜껑 방패 (왼손): 바깥이 +x, 가운데 = 손
	var l := Kit.new()
	l.at(Vector3(0.02, 0, 0), Vector3(0, 90, 0))
	l.lathe([[-0.035, 0.44], [-0.02, 0.48], [0.03, 0.48], [0.05, 0.44]], "tin2", 14)
	l.lathe([[-0.02, 0.4], [0.04, 0.45], [0.075, 0.33], [0.13, 0.27], [0.16, 0.12]], "tin", 14)
	l.lathe([[0.14, 0.05], [0.2, 0.05]], "tin2", 7)
	l.ball(Vector3(0, 0, 0.235), Vector3(0.085, 0.085, 0.06), "player", 8, 3)
	r.refs.shield = r.ref(r.add(r.refs.hands[1].node, Vector3(0, 0, -0.1), l))
	r.refs.mouth = r.ref(r.add(neck, Vector3(0.245, 0, 0.115), _mouth(0.075, 0.05), true))
	return _finish(r, {"head": r.ref(r.add(neck, Vector3(0, 0, 0.7))), "face": r.ref(r.add(neck, Vector3(0.37, 0, 0.41))), "chest": r.ref(r.add(waist, Vector3(0.45, 0, 0.36))),
		"back": r.ref(r.add(waist, Vector3(-0.47, 0, 0.4))), "waist": r.ref(r.add(waist, Vector3(0, 0, 0.14))), "butt": r.ref(r.add(r.refs.hips.node, Vector3(-0.38, 0, 0.06))),
		"hand_R": r.ref(r.add(r.refs.hands[0].node, Vector3(0, 0, -0.1))), "foot_R": r.ref(r.add(r.refs.feet[0].node, Vector3(0.05, 0, -d.foot))), "foot_L": r.ref(r.add(r.refs.feet[1].node, Vector3(0.05, 0, -d.foot)))})
