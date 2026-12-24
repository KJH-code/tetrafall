# 네 캐릭터 몸을 코드로 만듦 (B1): 지금 몸 자료 (chars/data/bodies.bin) 와 같은 모양의 표 {nodes, mats, refs} + 메시 목록.
# 관절마다 색 정점 메시 하나 (부품 20개 안팎, 무늬 그림 없음) → body.gd 가 노드로 만들고 shaders/batch.gd 가 한 메시로 묶음.
# refs: 관절 · 얼굴 부품 · card (카드 소품 자리) · hat_at (모자 자리, Vector3, 머리 = neck 기준) · flaps (흔들리는 천) + 있는 몸만: shield 뚜껑 · weapon 든 무기 · cup 뚫어뻥 컵 · cap 쓴 모자 · stache 콧수염 · patch 안대 · smirk 입꼬리
# 정점 법선은 먹선용 (맞닿은 면들의 바깥 방향 평균). 면 밝기는 셰이더가 화면 미분으로 냄. UV2.x = 1 이면 플레이어 색
extends RefCounted

const K := preload("res://chars/cast_config.gd")

static var _tables := {} # 캐릭터 → 표 (한 번만 만듦)


static func has(ch: String) -> bool:
	return ch in K.CHARS


static func shape(ch: String) -> Dictionary:
	return K.SHAPE[ch]


# {nodes, mats, refs, meshes}. hat = 꾸미기 모자 id (chars/hats.gd): 같은 몸 표에 모자 조각을 더한 것
static func table(ch: String, hat := "") -> Dictionary:
	if hat != "":
		var k := ch + "+" + hat
		if not _tables.has(k):
			_tables[k] = load("res://chars/hats.gd").wear(table(ch), ch, hat)
		return _tables[k]
	if not _tables.has(ch):
		var make := {"ninja": _ninja, "tank": _tank, "builder": _builder, "hook": _hook}
		_tables[ch] = make[ch].call()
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
		var color: Color = Color.WHITE if col == "player" else (K.PLAYER_DARK if col == "dark" else K.COL[col] if K.COL.has(col) else Color(col)) # 표에 없으면 색 글자 그대로 (모자)
		for i in q.size():
			vs.append(q[i])
			ns.append(nn[i].normalized() if nn[i].length() > 1e-6 else Vector3(0, 0, 1))
			cs.append(color)
			us.append(Vector2(1.0 if pl else 0.0, 0.0))

	# 고리 여러 개를 이은 덩어리. caps = 막는 끝 (1 처음, 2 마지막 — 다른 부품 속에 묻히는 끝은 안 막아 삼각형을 아낌)
	func rings(rs: Array, col: String, caps := 3) -> void:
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
			if not (caps & (1 if e == 0 else 2)):
				continue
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
	func tube(path: Array, rad: Array, col: String, seg := 7, caps := 3, twist := 0.5) -> void:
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
		rings(rs, col, caps)

	# 세로축 돌린 모양: prof = [[z, r], …] (또는 [z, rx, ry]). wave = 끝 고리의 z 를 하나 걸러 이만큼 (천 밑단)
	func lathe(prof: Array, col: String, seg := 12, caps := 3, wave := 0.0, twist := 0.5) -> void:
		var rs := []
		for j in prof.size():
			var q: Array = prof[j]
			var ring := PackedVector3Array()
			for i in seg:
				var b := TAU * (i + twist) / seg
				ring.append(Vector3(cos(b) * q[1], sin(b) * (q[2] if q.size() > 2 else q[1]), q[0] - (wave if j == 0 and i % 2 == 0 else 0.0)))
			rs.append(ring)
		rings(rs, col, caps)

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

	# 두께 있는 천 (앞이 갈라진 치마): 바깥 줄·안쪽 줄 (줄마다 같은 수의 점, 위 → 아래) + 네 가장자리를 막음
	func sheet(out: Array, inn: Array, col: String) -> void:
		var m: int = out.size()
		var n: int = out[0].size()
		var p := PackedVector3Array()
		var tri := PackedInt32Array()
		for g in [out, inn]:
			for row in g:
				p.append_array(PackedVector3Array(row))
		var B := m * n
		var quad := func(a: int, b: int, c: int, e: int) -> void: tri.append_array([a, b, c, b, e, c])
		for j in m - 1:
			for i in n - 1:
				var a := j * n + i
				quad.call(a, a + 1, a + n, a + n + 1)
				quad.call(B + a + 1, B + a, B + a + n + 1, B + a + n)
		for i in n - 1: # 위·아래 끝
			var z := (m - 1) * n + i
			quad.call(i + 1, i, B + i + 1, B + i)
			quad.call(z, z + 1, B + z, B + z + 1)
		for j in m - 1: # 앞자락 두 끝
			var a := j * n
			var b := j * n + n - 1
			quad.call(a, a + n, B + a, B + a + n)
			quad.call(b + n, b, B + b + n, B + b)
		solid(p, tri, col)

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


# 네 캐릭터 같은 뼈대: 관절 노드 + 관절마다 메시 한 장 (늘어나는 팔은 메시만 늘림). kits = {torso, hips, head, upper[2], fore[2], hand[2], thigh[2], shin[2], foot[2]}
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
	for i in 2:
		var s := 1.0 if i else -1.0
		var rr: float = E.r * (E.uneven if i else E.get("right", 1.0))
		var w := Kit.new()
		if i == 0 and E.has("right"): # 안대 밑
			w.ball(Vector3.ZERO, Vector3(rr * 0.92, rr, rr), "white", 7, 2)
		else:
			w.ball(Vector3.ZERO, Vector3(rr * 0.92, rr, rr), "white", 9, 3)
		var eye := r.add(neck, Vector3(E.at[0] - (0.0 if i else E.get("back", 0.0)), s * E.at[1], E.at[2]), w)
		var p := Kit.new()
		var bare: bool = i == 1 or not E.has("right")
		p.cap(Vector3.ZERO, Vector3(rr * 0.92, rr, rr) * 1.03, rad_to_deg(asin(E.pupil)), rad_to_deg(asin(E.pupil)) * 1.12, "ink", 10 if bare else 6, 2 if bare else 1)
		p.cap(Vector3.ZERO, Vector3(rr * 0.92, rr, rr) * 1.045, 7.0, 7.0, "white", 6, 1) # 반짝 한 점
		var q := 8 + 1 # 반짝을 눈동자 왼쪽 위로 (마지막 덩어리)
		for k in range(p.vs.size() - 7, p.vs.size()):
			p.vs[k] = Basis.from_euler(Vector3(0, deg_to_rad(-q), deg_to_rad(q))) * p.vs[k]
		var pu := r.add(eye, Vector3.ZERO, p)
		# 눈꺼풀: 흰자보다 조금 큰 반구 껍질 — 위에서 덮음 (노려봄·반쯤)
		var l := Kit.new()
		var rs := []
		for j in 3:
			var a: float = [0.0, 0.72, 1.3][j]
			var ring := PackedVector3Array()
			var seg := 8 if bare else 5
			for m in seg:
				var b := TAU * (m + 0.5) / seg
				ring.append(Vector3(cos(b) * cos(a) * rr * 1.0, sin(b) * cos(a) * rr * 1.1, sin(a) * rr * 1.12))
			rs.append(ring)
		l.rings(rs, E.lid)
		var li := r.add(eye, Vector3.ZERO, l, true)
		# 감은 눈: '>' (찡그림) 와 '^' (웃음) 는 같은 꺾은선을 돌려 씀
		var c := Kit.new()
		var y := rr * 0.72
		var th: float = E.shut[1]
		c.tube([Vector3(0.02, -y, -y * 0.55), Vector3(0.045, 0, y * 0.65), Vector3(0.02, y, -y * 0.55)], [th, th * 1.3, th], E.shut[0], 5)
		var sh := r.add(neck, Vector3(E.at[0] + 0.05, s * E.at[1], E.at[2]), c, true)
		r.refs.eyes.append(r.ref(eye))
		r.refs.pupils.append(r.ref(pu))
		r.refs.lids.append(r.ref(li))
		r.refs.shut.append(r.ref(sh))


# 벌린 입 (노드 원점 = 입 가운데, 앞 +x): 어두운 구멍 + 혀
static func _mouth(w: float, h: float) -> Kit:
	var k := Kit.new()
	k.at(Vector3.ZERO)
	k.ball(Vector3.ZERO, Vector3(0.035, w, h), "mouth", 8, 2)
	k.ball(Vector3(0.022, 0, -h * 0.5), Vector3(0.03, w * 0.6, h * 0.36), "tongue", 6, 1)
	return k


# 오른손에 쥔 무기: 자루 +x, 머리 축 z. 쥔 각은 K.HOLD (밑 자세에서 오른어깨 위로 비스듬히 서게)
static func _held(r: Rig, ch: String, p: Vector3, kit: Kit) -> int:
	var n := r.add(r.refs.hands[0].node, p, kit)
	r.nodes[n].q = _quat(K.HOLD[ch])
	return n


static func _quat(deg: Vector3) -> Array:
	var q := Basis.from_euler(deg * PI / 180.0, EULER_ORDER_ZYX).get_rotation_quaternion()
	return [q.x, q.y, q.z, q.w]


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
	h.ball(Vector3(0, 0, 0.0), Vector3(0.15, 0.175, 0.12), "navy", 8, 2)
	k.hips = h
	var t := Kit.new()
	t.lathe([[-0.05, 0.135, 0.16], [0.0, 0.158, 0.188]], "navy2", 8) # 허리 시보리
	t.lathe([[-0.005, 0.15, 0.18], [0.16, 0.17, 0.215], [0.3, 0.168, 0.24], [0.38, 0.12, 0.175], [0.42, 0.07, 0.09]], "navy", 8)
	t.strip([Vector3(0.158, 0.022, 0.0), Vector3(0.164, 0.022, 0.16), Vector3(0.162, 0.022, 0.3), Vector3(0.118, 0.022, 0.38)],
		[Vector3(0.158, -0.022, 0.0), Vector3(0.164, -0.022, 0.16), Vector3(0.162, -0.022, 0.3), Vector3(0.118, -0.022, 0.38)], "white", Vector3(1, 0, 0.1)) # 지퍼
	k.torso = t
	# 머리: 복면 + 눈 틈 (살색) + 목둘레 시보리 + 매듭 + 밑단 자락
	var m := Kit.new()
	m.ball(Vector3(0, 0, hz), hr, "player", 10, 4)
	m.cap(Vector3(0, 0, hz + 0.045), hr * Vector3(1.03, 1.04, 1.0), 62.0, 20.0, "skin", 12, 2)
	var rim := []
	var rr := []
	for i in 13:
		var b := TAU * i / 12.0
		var y := deg_to_rad(cos(b) * 65.0)
		var z := deg_to_rad(sin(b) * 22.0)
		rim.append(Vector3(cos(y) * cos(z) * hr.x * 1.03, sin(y) * cos(z) * hr.y * 1.04, sin(z) * hr.z + hz + 0.045))
		rr.append(0.024)
	m.tube(rim, rr, "dark", 4)
	m.lathe([[-0.11, 0.24, 0.3], [-0.02, 0.2, 0.25], [0.07, 0.2, 0.2]], "player", 10, 1, 0.05) # 어깨에 걸린 밑단
	m.ball(Vector3(-0.33, 0, hz + 0.02), Vector3(0.085, 0.1, 0.095), "dark", 6, 2)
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
		u.tube([Vector3(0, 0, 0.055), Vector3(0, 0, 0.02), Vector3(0, 0, -d.upper), Vector3(0, 0, -d.upper - 0.03)], [0.055, 0.095, 0.08, 0.045], "navy", 7)
		u.side(Vector3(0, 0, 0.01), Vector3(0, 0, -d.upper), 0.09, 0.075, o, 0.05, "white")
		k.upper.append(u)
		var f := Kit.new()
		f.tube([Vector3(0, 0, 0.03), Vector3(0, 0, -0.01), Vector3(0, 0, -d.lower + 0.05)], [0.045, 0.078, 0.075], "navy", 7)
		f.side(Vector3(0, 0, -0.01), Vector3(0, 0, -d.lower + 0.055), 0.074, 0.07, o, 0.05, "white")
		f.tube([Vector3(0, 0, -d.lower + 0.06), Vector3(0, 0, -d.lower + 0.01)], [0.084, 0.076], "navy2", 7) # 소매 끝
		k.fore.append(f)
		var a := Kit.new() # 주먹: 손등이 위, 엄지는 안쪽
		a.ball(Vector3(0.0, 0, -0.08), Vector3(0.138, 0.128, 0.13), "skin", 8, 3)
		a.ball(Vector3(0.085, -s * 0.05, -0.05), Vector3(0.05, 0.055, 0.045), "skin", 6, 1)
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
		b.ball(Vector3(0.03, 0, z0 + 0.085), Vector3(0.13, 0.066, 0.05), "skin", 6, 1)
		b.ball(Vector3(0.175, 0, z0 + 0.075), Vector3(0.05, 0.072, 0.036), "skin", 6, 1)
		var hoop := func(x0: float, x1: float, e: float, col: String, open: bool) -> void:
			var a0 := []
			var a1 := []
			for j in 6:
				var g := PI * j / 5.0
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
		var n := r.add(neck, Vector3(-0.36, s * 0.035, hz + 0.03), f)
		r.nodes[n].flap = true
		r.refs.flaps.append({"obj": r.ref(n), "base": [-1.0, -0.62][i], "side": s, "lift": [0.95, 0.72][i], "flutter": 0.22, "yaw": s * [0.95, 0.8][i]})
	r.refs.mouth = r.ref(r.add(neck, Vector3(hr.x * 0.98, 0.0, hz - 0.155), _mouth(0.075, 0.07), true))
	r.refs.hat_at = Vector3(0, 0, hz + hr.z)
	return _finish(r, {"head": r.ref(r.add(neck, Vector3(0, 0, hz + hr.z))), "face": r.ref(r.add(neck, Vector3(hr.x, 0, hz))), "chest": r.ref(r.add(waist, Vector3(0.17, 0, 0.24))),
		"back": r.ref(r.add(waist, Vector3(-0.17, 0, 0.24))), "waist": r.ref(r.add(waist, Vector3(0, 0, 0.0))), "butt": r.ref(r.add(r.refs.hips.node, Vector3(-0.15, 0, -0.02))),
		"hand_R": r.ref(r.add(r.refs.hands[0].node, Vector3(0, 0, -0.075))), "foot_R": r.ref(r.add(r.refs.feet[0].node, Vector3(0.03, 0, -d.foot))), "foot_L": r.ref(r.add(r.refs.feet[1].node, Vector3(0.03, 0, -d.foot)))})


# ---------- 탱크: 양동이 투구 · 쓰레기통 몸 · 뚜껑 방패 · 노란 장화 ----------
static func _tank() -> Dictionary:
	var d: Dictionary = K.SHAPE.tank
	var bucket := "player" if K.BUCKET_PLAYER_COLOR else "red"
	var k := {}
	var h := Kit.new()
	h.ball(Vector3(0, 0, 0.01), Vector3(0.27, 0.33, 0.13), "pants", 8, 1)
	k.hips = h
	var t := Kit.new() # 쓰레기통: 위가 넓은 통 + 두른 띠 둘 + 두꺼운 테
	t.lathe([[-0.02, 0.375], [0.7, 0.475]], "tin", 12, 1)
	for z in [0.17, 0.43]:
		var r0: float = 0.385 + 0.09 * z / 0.7
		t.lathe([[z - 0.034, r0 + 0.006], [z, r0 + 0.038], [z + 0.034, r0 + 0.01]], "tin2", 12, 0)
	t.lathe([[-0.035, 0.4], [0.03, 0.41]], "tin2", 12, 0)
	t.lathe([[0.57, 0.485], [0.64, 0.555], [0.775, 0.38]], "dark", 12, 2) # 목도리
	t.at(Vector3(0.36, -0.3, 0.7), Vector3(0, 0, -40))
	t.ball(Vector3(0.03, 0, 0), Vector3(0.1, 0.1, 0.09), "dark", 6, 1) # 매듭
	k.torso = t
	# 머리: 맨얼굴 아래쪽 + 거꾸로 쓴 양동이 (테가 두껍고 비스듬) + 눈 구멍 + 손잡이
	var m := Kit.new()
	m.ball(Vector3(0, 0, d.headZ), Vector3(d.headR[0], d.headR[1], d.headR[2]), "skin", 9, 2)
	m.at(Vector3(0, 0, 0.215), Vector3(0, 0, 0))
	m.lathe([[0.0, 0.375], [0.44, 0.285], [0.46, 0.25]], bucket, 11, 0)
	m.lathe([[-0.035, 0.395], [0.005, 0.43], [0.045, 0.385]], "dark", 11, 1)
	m.lathe([[0.43, 0.24], [0.49, 0.235]], "dark", 11, 2)
	m.cap(Vector3(0, 0, 0.2), Vector3(0.372, 0.36, 0.33), 50.0, 17.0, "ink", 12, 2, -0.12)
	for s in [-1.0, 1.0]:
		m.tube([Vector3(0.0, s * 0.35, 0.05), Vector3(0.0, s * 0.425, 0.05)], [0.045, 0.04], "tin2", 6, 2)
	var arc := []
	var ar := []
	for i in 7: # 손잡이: 턱 밑으로 늘어짐, 한쪽으로 처지게
		var b := PI * i / 6.0
		arc.append(Vector3(sin(b) * 0.37, -cos(b) * 0.41, 0.05 - sin(b) * 0.3 - 0.03 * cos(b) * sin(b)))
		ar.append(0.021)
	m.tube(arc, ar, "tin", 4, 0)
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
		u.tube([Vector3(0, -s * 0.03, 0.09), Vector3(0, 0, 0.03), Vector3(0, 0, -0.1)], [0.1, 0.15, 0.142], "white", 7) # 런닝 소매
		u.tube([Vector3(0, 0, 0.0), Vector3(0, 0, -d.upper), Vector3(0, 0, -d.upper - 0.05)], [0.118, 0.1, 0.055], "skin", 7, 2)
		k.upper.append(u)
		var f := Kit.new()
		f.tube([Vector3(0, 0, 0.04), Vector3(0, 0, -0.08), Vector3(0, 0, -d.lower - 0.02)], [0.07, 0.115, 0.088], "skin", 7, 1)
		k.fore.append(f)
		var a := Kit.new()
		a.ball(Vector3(0.0, 0, -0.1), Vector3(0.165, 0.155, 0.155), "skin", 8, 3)
		a.ball(Vector3(0.115, -s * 0.07, -0.065), Vector3(0.062, 0.07, 0.056), "skin", 6, 1)
		k.hand.append(a)
		var th := Kit.new()
		th.tube([Vector3(0, 0, 0.03), Vector3(0, 0, -d.thigh), Vector3(0, 0, -d.thigh - 0.04)], [0.15, 0.135, 0.08], "pants", 8)
		k.thigh.append(th)
		var n := Kit.new()
		n.tube([Vector3(0, 0, 0.055), Vector3(0, 0, 0.0)], [0.175, 0.17], "boot2", 8, 1) # 장화 목 테
		n.tube([Vector3(0, 0, 0.02), Vector3(0, 0, -d.shin), Vector3(0, 0, -d.shin - 0.05)], [0.152, 0.138, 0.12], "boot", 8, 0)
		k.shin.append(n)
		var b := Kit.new()
		var z0: float = -d.foot
		b.slab([[-0.14, -0.09], [-0.04, -0.12], [0.14, -0.15], [0.26, -0.13], [0.315, -0.04], [0.315, 0.05], [0.25, 0.135], [0.12, 0.15], [-0.05, 0.12], [-0.15, 0.08]], z0, z0 + 0.05, "boot2", 1.02)
		b.ball(Vector3(0.13, 0, z0 + 0.1), Vector3(0.18, 0.142, 0.1), "boot", 8, 3)
		b.ball(Vector3(-0.02, 0, z0 + 0.12), Vector3(0.14, 0.128, 0.11), "boot", 7, 2)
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
	l.lathe([[-0.035, 0.45], [0.02, 0.485], [0.05, 0.44]], "tin2", 13, 1)
	l.lathe([[0.04, 0.45], [0.075, 0.33], [0.15, 0.24]], "tin", 13, 2)
	l.ball(Vector3(0, 0, 0.19), Vector3(0.09, 0.09, 0.07), "player", 7, 2)
	r.refs.shield = r.ref(r.add(r.refs.hands[1].node, Vector3(0, 0, -0.1), l))
	r.refs.mouth = r.ref(r.add(neck, Vector3(0.245, 0, 0.115), _mouth(0.075, 0.05), true))
	r.refs.hat_at = Vector3(0, 0, 0.7)
	return _finish(r, {"head": r.ref(r.add(neck, Vector3(0, 0, 0.7))), "face": r.ref(r.add(neck, Vector3(0.37, 0, 0.41))), "chest": r.ref(r.add(waist, Vector3(0.45, 0, 0.36))),
		"back": r.ref(r.add(waist, Vector3(-0.47, 0, 0.4))), "waist": r.ref(r.add(waist, Vector3(0, 0, 0.14))), "butt": r.ref(r.add(r.refs.hips.node, Vector3(-0.38, 0, 0.06))),
		"hand_R": r.ref(r.add(r.refs.hands[0].node, Vector3(0, 0, -0.1))), "foot_R": r.ref(r.add(r.refs.feet[0].node, Vector3(0.05, 0, -d.foot))), "foot_L": r.ref(r.add(r.refs.feet[1].node, Vector3(0.05, 0, -d.foot)))})


# 카드·모자가 붙는 자리 (네 캐릭터 같은 이름). at = {head, face, chest, back, waist, butt, hand, foot}, 손·발은 두 쪽 같은 자리
static func _spots(r: Rig, at: Dictionary) -> Dictionary:
	var neck: int = r.refs.neck.node
	var waist: int = r.refs.waist.node
	var o := {}
	for k in ["head", "face"]:
		o[k] = r.ref(r.add(neck, at[k]))
	for k in ["chest", "back", "waist"]:
		o[k] = r.ref(r.add(waist, at[k]))
	o.butt = r.ref(r.add(r.refs.hips.node, at.butt))
	o.hand_R = r.ref(r.add(r.refs.hands[0].node, at.hand))
	o.foot_R = r.ref(r.add(r.refs.feet[0].node, at.foot))
	o.foot_L = r.ref(r.add(r.refs.feet[1].node, at.foot))
	return o


# ---------- 건축가: 안전모 · 콧수염 · 형광 조끼 · 목장갑 · 왕망치 ----------
static func _builder() -> Dictionary:
	var d: Dictionary = K.SHAPE.builder
	var hz: float = d.headZ
	var hr := Vector3(d.headR[0], d.headR[1], d.headR[2])
	var k := {}
	var h := Kit.new()
	h.ball(Vector3(0, 0, 0.0), Vector3(0.205, 0.24, 0.13), "jeans", 8, 1)
	k.hips = h
	var t := Kit.new() # 배가 나온 역삼각형 조끼 + 반사 띠 둘 + 러닝셔츠 깃
	t.lathe([[-0.05, 0.205, 0.235], [0.1, 0.25, 0.275], [0.3, 0.232, 0.36], [0.41, 0.175, 0.33], [0.49, 0.1, 0.17]], "vest", 10)
	t.lathe([[0.02, 0.222, 0.248], [0.055, 0.262, 0.286], [0.09, 0.238, 0.264]], "glow", 10, 0)
	t.lathe([[0.235, 0.226, 0.322], [0.27, 0.254, 0.364], [0.305, 0.222, 0.348]], "glow", 10, 0)
	t.lathe([[0.45, 0.145, 0.2], [0.53, 0.115, 0.135]], "vestin", 8)
	t.strip([Vector3(0.158, 0.105, 0.475), Vector3(0.2, 0.065, 0.4), Vector3(0.246, 0.0, 0.31)], [Vector3(0.158, -0.105, 0.475), Vector3(0.2, -0.065, 0.4), Vector3(0.246, -0.001, 0.31)], "vestin", Vector3(1, 0, 0.3)) # 앞섶 사이 러닝
	t.at(Vector3(-0.232, 0, 0.265), Vector3(0, 7, 0)) # 등판 번호 칸
	t.box(Vector3(0, 0, 0), Vector3(0.05, 0.4, 0.31), "white", 1.0)
	t.box(Vector3(-0.012, 0, 0), Vector3(0.05, 0.345, 0.255), "player", 1.0)
	t.strip([Vector3(-0.04, 0.09, 0.085), Vector3(-0.04, -0.085, 0.085)], [Vector3(-0.04, 0.09, 0.04), Vector3(-0.04, -0.085, 0.04)], "white", Vector3(-1, 0, 0)) # 7
	t.strip([Vector3(-0.04, -0.03, 0.042), Vector3(-0.04, 0.045, -0.09)], [Vector3(-0.04, -0.085, 0.042), Vector3(-0.04, -0.01, -0.09)], "white", Vector3(-1, 0, 0))
	k.torso = t
	var m := Kit.new() # 머리: 넓고 납작한 얼굴 + 귀 + 주먹코 + 처진 눈썹 + 귀에 꽂은 연필
	m.ball(Vector3(0, 0, hz), hr, "skin", 10, 3)
	m.tube([Vector3(0, 0, -0.05), Vector3(0, 0, 0.08)], [0.1, 0.11], "skin", 7, 0)
	for s in [-1.0, 1.0]:
		m.ball(Vector3(-0.02, s * (hr.y + 0.01), hz - 0.03), Vector3(0.06, 0.05, 0.085), "skin", 4, 1)
	m.ball(Vector3(hr.x + 0.05, 0, hz - 0.045), Vector3(0.095, 0.092, 0.078), "skin", 7, 1)
	m.tube([Vector3(-0.2, 0.37, hz + 0.02), Vector3(0.17, 0.405, hz + 0.1)], [0.024, 0.02], "red", 4)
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
		u.tube([Vector3(0, -s * 0.03, 0.075), Vector3(0, 0, 0.02), Vector3(0, 0, -d.upper - 0.03)], [0.07, 0.122, 0.085], "skin", 7)
		k.upper.append(u)
		var f := Kit.new()
		f.tube([Vector3(0, 0, 0.04), Vector3(0, 0, -0.035), Vector3(0, 0, -d.lower + 0.03)], [0.07, 0.1, 0.08], "skin", 7, 1)
		f.tube([Vector3(0, 0, -d.lower + 0.075), Vector3(0, 0, -d.lower + 0.0)], [0.112, 0.098], "vestin", 8) # 목장갑 목
		k.fore.append(f)
		var a := Kit.new()
		a.ball(Vector3(0.0, 0, -0.09), Vector3(0.15, 0.142, 0.142), "white", 8, 2)
		a.ball(Vector3(0.1, -s * 0.06, -0.06), Vector3(0.06, 0.064, 0.052), "white", 5, 1)
		k.hand.append(a)
		var th := Kit.new()
		th.tube([Vector3(0, 0, 0.05), Vector3(0, 0, 0.0), Vector3(0, 0, -d.thigh), Vector3(0, 0, -d.thigh - 0.025)], [0.06, 0.142, 0.128, 0.03], "jeans", 8, 0)
		k.thigh.append(th)
		var n := Kit.new()
		if i == 0: # 오른 바지는 장화 속에
			n.tube([Vector3(0, 0, 0.02), Vector3(0, 0, -0.03)], [0.04, 0.125], "jeans", 8, 0)
			n.tube([Vector3(0, 0, -0.015), Vector3(0, 0, -0.06)], [0.152, 0.15], "work2", 8)
			n.tube([Vector3(0, 0, -0.05), Vector3(0, 0, -d.shin), Vector3(0, 0, -d.shin - 0.05)], [0.135, 0.126, 0.045], "work", 8, 0)
		else: # 왼 바지는 장화 밖으로 (일부러 어긋나게)
			n.tube([Vector3(0, 0, 0.045), Vector3(0, 0, -0.01), Vector3(0, 0, -0.1)], [0.09, 0.13, 0.142], "jeans", 8, 1)
			n.tube([Vector3(0, 0, -0.085), Vector3(0, 0, -0.135)], [0.16, 0.155], "robe2", 8)
			n.tube([Vector3(0, 0, -0.12), Vector3(0, 0, -d.shin), Vector3(0, 0, -d.shin - 0.05)], [0.13, 0.126, 0.045], "work", 8, 0)
		k.shin.append(n)
		var b := Kit.new()
		var z0: float = -d.foot
		b.slab([[-0.14, -0.085], [0.12, -0.135], [0.24, -0.115], [0.29, -0.03], [0.285, 0.055], [0.215, 0.125], [0.1, 0.135], [-0.14, 0.08]], z0, z0 + 0.05, "work2", 1.02)
		b.ball(Vector3(0.12, 0, z0 + 0.095), Vector3(0.166, 0.13, 0.1), "work", 8, 2)
		b.ball(Vector3(-0.02, 0, z0 + 0.115), Vector3(0.135, 0.12, 0.11), "work", 6, 1)
		k.foot.append(b)
	var r := _rig("builder", k)
	var neck: int = r.refs.neck.node
	# 안전모 (뒤로 5도): 넓은 통 + 플레이어 색 옆 띠 + 능선 + 앞챙. 따로 노드라 맞으면 떠오를 수 있음
	var c := Kit.new()
	c.lathe([[0.0, 0.365, 0.4], [0.115, 0.352, 0.386], [0.215, 0.27, 0.296], [0.285, 0.11, 0.12]], "hard", 10, 2)
	c.lathe([[0.0, 0.36, 0.395], [0.02, 0.392, 0.43], [0.115, 0.378, 0.414], [0.125, 0.34, 0.374]], "player", 10, 0)
	var ridge := []
	var rad := []
	for i in 5:
		var b := lerpf(-1.3, 1.3, i / 4.0)
		ridge.append(Vector3(sin(b) * 0.33, 0, cos(b) * 0.32 - 0.005))
		rad.append([0.075, 0.045])
	c.tube(ridge, rad, "hard2", 4, 0)
	c.at(Vector3(0.02, 0, 0.005), Vector3(0, 9, 0))
	c.slab([[0.08, -0.4], [0.4, -0.31], [0.55, -0.1], [0.55, 0.1], [0.4, 0.31], [0.08, 0.4]], -0.022, 0.026, "hard", 0.98)
	c.home()
	c.lathe([[-0.03, 0.4, 0.44], [0.016, 0.4, 0.44]], "hard2", 10)
	var cn := r.add(neck, Vector3(-0.02, 0, hz + 0.17), c)
	r.nodes[cn].q = _quat(Vector3(0, -5, 0))
	r.refs.cap = r.ref(cn)
	# 콧수염: 가운데가 처진 굵은 덩어리 (노드 원점 = 인중, 옆 축으로 돌리면 곤두섬)
	var w := Kit.new()
	w.tube([Vector3(-0.06, -0.262, -0.03), Vector3(0.01, -0.15, 0.004), Vector3(0.045, 0.0, -0.034), Vector3(0.01, 0.15, 0.0), Vector3(-0.06, 0.272, -0.05)],
		[[0.014, 0.014], [0.066, 0.054], [0.082, 0.066], [0.068, 0.054], [0.014, 0.014]], "stache", 6)
	r.refs.stache = r.ref(r.add(neck, Vector3(hr.x + 0.0, 0, hz - 0.115), w))
	# 왕망치 (오른손): 자루 + 통나무만 한 머리 + 노란 테 둘
	var g := Kit.new()
	g.tube([Vector3(-0.19, 0, 0), Vector3(0.55, 0, 0)], [0.036, 0.042], "wood", 5, 1)
	g.tube([Vector3(-0.215, 0, 0), Vector3(-0.165, 0, 0)], [0.054, 0.054], "yellow", 5)
	var at := 0.6
	g.tube([Vector3(at, 0, -0.33), Vector3(at, 0, -0.29), Vector3(at, 0, 0.29), Vector3(at, 0, 0.33)], [0.175, 0.212, 0.212, 0.175], "red", 8)
	for z in [-0.2, 0.2]:
		g.tube([Vector3(at, 0, z - 0.034), Vector3(at, 0, z), Vector3(at, 0, z + 0.034)], [0.2, 0.232, 0.2], "yellow", 8, 0)
	r.refs.weapon = r.ref(_held(r, "builder", Vector3(0.0, 0, -0.09), g))
	r.refs.flaps = []
	r.refs.mouth = r.ref(r.add(neck, Vector3(hr.x * 0.9, 0.0, hz - 0.2), _mouth(0.085, 0.06), true))
	r.refs.hat_at = Vector3(-0.03, 0, hz + 0.445)
	return _finish(r, _spots(r, {"head": Vector3(-0.03, 0, hz + 0.445), "face": Vector3(hr.x + 0.1, 0, hz - 0.03), "chest": Vector3(0.24, 0, 0.27), "back": Vector3(-0.25, 0, 0.26), "waist": Vector3(0, 0, -0.01),
		"butt": Vector3(-0.17, 0, -0.01), "hand": Vector3(0, 0, -0.09), "foot": Vector3(0.04, 0, -d.foot)}))


# ---------- 갈고리: 신문지 해적모자 · 안대 · 목욕 가운 · 뚫어뻥 + 줄넘기 ----------
static func _hook() -> Dictionary:
	var d: Dictionary = K.SHAPE.hook
	var hz: float = d.headZ
	var hr := Vector3(d.headR[0], d.headR[1], d.headR[2])
	var k := {}
	var h := Kit.new()
	h.ball(Vector3(0, 0, 0.0), Vector3(0.14, 0.165, 0.11), "robe", 5, 1)
	k.hips = h
	var t := Kit.new() # 가운: 가는 허리 + 굵은 크림색 깃 (왼깃이 오른깃을 덮음) + 허리끈
	t.lathe([[-0.05, 0.155, 0.185], [0.08, 0.15, 0.18], [0.29, 0.162, 0.235], [0.41, 0.085, 0.13]], "robe", 8)
	t.strip([Vector3(0.115, 0.1, 0.385), Vector3(0.156, 0.075, 0.3), Vector3(0.168, 0.0, 0.14)], [Vector3(0.115, -0.1, 0.385), Vector3(0.156, -0.075, 0.3), Vector3(0.168, -0.004, 0.14)], "skin", Vector3(1, 0, 0.3))
	for s in [-1.0, 1.0]:
		var e := 0.018 if s > 0.0 else 0.0
		t.tube([Vector3(-0.12, 0, 0.39), Vector3(0.0, s * 0.145, 0.4), Vector3(0.145 + e, s * 0.1, 0.28), Vector3(0.17 + e, -s * 0.03, 0.05)], [0.045, 0.06, 0.054, 0.034], "robe2", 4)
	t.lathe([[-0.025, 0.14, 0.17], [0.0, 0.198, 0.232], [0.055, 0.198, 0.23], [0.08, 0.138, 0.168]], "player", 8, 0)
	t.ball(Vector3(0.165, 0.12, 0.02), Vector3(0.075, 0.08, 0.07), "player", 6, 1) # 매듭
	var path := [] # 줄넘기 줄: 허리에 비스듬히 한 바퀴
	var rad := []
	for i in 11:
		var a := TAU * i / 10.0
		var end := i % 10 == 0 # 두 끝은 깃 밑에 묻음
		path.append(Vector3(cos(a) * (0.175 if end else 0.205), sin(a) * 0.24, 0.105 + 0.03 * sin(a) + 0.015 * cos(a)))
		rad.append(0.01 if end else 0.024)
	t.tube(path, rad, "rope", 4, 0)
	k.torso = t
	var m := Kit.new() # 머리: 길쭉한 얼굴 + 뾰족코 + 귀 + 안대 끈 + 뒤통수 머리털
	m.ball(Vector3(0, 0, hz), hr, "skin", 9, 3)
	m.tube([Vector3(0, 0, -0.05), Vector3(0, 0, 0.08)], [0.08, 0.095], "skin", 6, 0)
	m.tube([Vector3(0.21, 0, hz + 0.02), Vector3(0.33, -0.005, hz - 0.005), Vector3(0.425, -0.012, hz - 0.045)], [0.06, 0.056, 0.024], "skin", 5, 2)
	m.ball(Vector3(-0.02, hr.y + 0.005, hz - 0.01), Vector3(0.05, 0.04, 0.066), "skin", 5, 1)
	m.ball(Vector3(-0.02, -hr.y - 0.005, hz - 0.01), Vector3(0.05, 0.04, 0.066), "skin", 5, 1)
	var strap := []
	var sr := []
	for i in 10:
		var b := TAU * i / 9.0 - 0.4 # 두 끝은 안대 밑
		var z := 0.07 + 0.065 * sin(b)
		var q := sqrt(1.0 - z * z / (hr.z * hr.z)) + 0.04
		strap.append(Vector3(cos(b) * hr.x * q, sin(b) * hr.y * q, hz + z))
		sr.append([0.026, 0.012])
	m.tube(strap, sr, "stache", 4, 0)
	m.tube([Vector3(-0.08, 0, hz + 0.1), Vector3(-0.235, 0, hz + 0.02), Vector3(-0.33, 0.03, hz - 0.13), Vector3(-0.4, 0.07, hz - 0.2)], [[0.17, 0.08], [0.2, 0.075], [0.11, 0.05], [0.01, 0.01]], "stache", 6, 2) # 모자 밑으로 뻗친 뒷머리 한 덩어리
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
		u.tube([Vector3(0, 0, 0.055), Vector3(0, 0, 0.015), Vector3(0, 0, -d.upper - 0.03)], [0.055, 0.1, 0.088], "robe", 7)
		k.upper.append(u)
		var f := Kit.new()
		if i == 0: # 오른소매는 나팔처럼 퍼짐
			f.tube([Vector3(0, 0, 0.04), Vector3(0, 0, -0.02), Vector3(0, 0, -d.lower + 0.055)], [0.06, 0.094, 0.122], "robe", 8, 1)
			f.tube([Vector3(0, 0, -d.lower + 0.075), Vector3(0, 0, -d.lower + 0.03)], [0.138, 0.14], "robe2", 8)
			f.tube([Vector3(0, 0, -d.lower + 0.06), Vector3(0, 0, -d.lower - 0.01)], [0.06, 0.056], "skin", 6, 0)
		else: # 왼소매는 걷어 올림 (일부러 어긋나게)
			f.tube([Vector3(0, 0, 0.035), Vector3(0, 0, -0.035)], [0.112, 0.122], "robe2", 8)
			f.tube([Vector3(0, 0, -0.02), Vector3(0, 0, -d.lower - 0.01)], [0.072, 0.056], "skin", 7, 0)
		k.fore.append(f)
		var a := Kit.new()
		a.ball(Vector3(0.0, 0, -0.075), Vector3(0.13, 0.12, 0.124), "skin", 8, 2)
		a.ball(Vector3(0.08, -s * 0.05, -0.045), Vector3(0.052, 0.055, 0.046), "skin", 5, 1)
		k.hand.append(a)
		var th := Kit.new()
		th.tube([Vector3(0, 0, 0.03), Vector3(0, 0, -d.thigh - 0.025)], [0.09, 0.074], "skin", 7)
		k.thigh.append(th)
		var n := Kit.new()
		n.tube([Vector3(0, 0, 0.035), Vector3(0, 0, -0.02), Vector3(-0.012, 0, -0.1), Vector3(0, 0, -d.shin - 0.03)], [0.05, 0.074, 0.074, 0.02], "skin", 7, 1)
		for j in 3: # 다리털 세 가닥
			var z := -0.05 - j * 0.055
			n.strip([Vector3(0.012 + (j % 2) * 0.03, s * 0.078, z), Vector3(-0.012 + (j % 2) * 0.03, s * 0.08, z - 0.04)], [Vector3(-0.006 + (j % 2) * 0.03, s * 0.079, z), Vector3(-0.022 + (j % 2) * 0.03, s * 0.08, z - 0.034)], "stache", Vector3(0, s, 0))
		k.shin.append(n)
		var b := Kit.new() # 욕실 슬리퍼: 앞이 막힌 두꺼운 고무
		var z0: float = -d.foot
		b.slab([[-0.13, -0.062], [0.08, -0.1], [0.2, -0.088], [0.25, -0.03], [0.25, 0.035], [0.2, 0.09], [0.07, 0.098], [-0.13, 0.055]], z0, z0 + 0.048, "rope", 1.04)
		b.ball(Vector3(-0.02, 0, z0 + 0.075), Vector3(0.1, 0.064, 0.058), "skin", 5, 1)
		b.ball(Vector3(0.125, 0, z0 + 0.07), Vector3(0.128, 0.102, 0.08), "rope", 7, 2)
		k.foot.append(b)
	var r := _rig("hook", k)
	var neck: int = r.refs.neck.node
	var waist: int = r.refs.waist.node
	r.refs.flaps = []
	# 가운 자락: 앞이 갈라진 치마 (뿌리 = 골반, 뛰면 조금 뒤로)
	var sk := Kit.new()
	var out := []
	var inn := []
	for j in 3:
		var u: Array = [[0.03, 0.16, 0.19], [-0.15, 0.255, 0.285], [-0.315, 0.32, 0.385]][j]
		var ro := []
		var ri := []
		for i in 9:
			var a := deg_to_rad(lerpf(13.0, 347.0, i / 8.0))
			var z: float = u[0] - (0.045 if j == 2 and i % 2 == 1 else 0.0)
			ro.append(Vector3(cos(a) * u[1], sin(a) * u[2], z))
			ri.append(Vector3(cos(a) * (u[1] - 0.03), sin(a) * (u[2] - 0.03), z + 0.004))
		out.append(ro)
		inn.append(ri)
	sk.sheet(out, inn, "robe")
	for s in [0, 8]: # 앞자락 안감
		sk.tube([out[0][s] + Vector3(0.012, 0, 0), out[1][s] + Vector3(0.006, 0, 0), out[2][s] + Vector3(0.0, 0, 0.0)], [0.034, 0.036, 0.034], "robe2", 4)
	var sn := r.add(r.refs.hips.node, Vector3.ZERO, sk)
	r.refs.flaps.append({"obj": r.ref(sn), "base": 0.0, "side": 0.0, "lift": 0.2, "flutter": 0.04, "yaw": 0.0})
	# 허리끈 두 가닥 (매듭에서 늘어짐)
	for i in 2:
		var L := 0.36 if i else 0.27
		var y := 0.03 if i else -0.02
		var f := Kit.new()
		f.tube([Vector3(0, 0, 0.0), Vector3(0.05, y, -L * 0.45), Vector3(0.075, y * 1.8, -L + 0.05)], [[0.038, 0.024], [0.055, 0.024], [0.064, 0.026]], "player", 4, 1)
		f.tube([Vector3(0.073, y * 1.75, -L + 0.06), Vector3(0.082, y * 1.9, -L)], [[0.074, 0.034], [0.076, 0.034]], "dark", 4)
		var n := r.add(waist, Vector3(0.2, 0.12 + y, 0.01), f)
		r.refs.flaps.append({"obj": r.ref(n), "base": -0.12 + 0.1 * i, "side": 0.0, "lift": 0.55, "flutter": 0.2, "yaw": [-0.5, -0.75][i]})
	# 신문지 모자: 접은 배 (양 끝이 뾰족, 비스듬히 씀) + 플레이어 색 접은 띠 + 세모 꼭대기에 먹 글줄
	var c := Kit.new()
	var hull := func(u: float, v: float, z: float, up: float) -> PackedVector3Array:
		var o := PackedVector3Array()
		for i in 10:
			var b := TAU * i / 10.0
			o.append(Vector3(cos(b) * u, signf(sin(b)) * pow(absf(sin(b)), 1.35) * v, z + up * pow(absf(cos(b)), 3.0)))
		return o
	c.rings([hull.call(0.35, 0.27, -0.02, 0.0), hull.call(0.47, 0.325, 0.085, 0.075), hull.call(0.45, 0.29, 0.1, 0.075)], "player")
	var tri := func(z: float) -> PackedVector3Array:
		var f: float = (z - 0.05) / 0.37
		var u := lerpf(0.35, 0.05, f)
		var v := lerpf(0.22, 0.035, f)
		return PackedVector3Array([Vector3(u, 0, z), Vector3(u * 0.62, v, z), Vector3(-u * 0.62, v, z), Vector3(-u, 0, z), Vector3(-u * 0.62, -v, z), Vector3(u * 0.62, -v, z)])
	c.rings([tri.call(0.05), tri.call(0.42)], "news")
	for s in [-1.0, 1.0]: # 앞뒤 면에 큰 제목 한 줄 + 글줄 둘
		for l in [[0.15, 0.205, 0.55, -0.52], [0.238, 0.262, 0.5, -0.3], [0.292, 0.316, 0.3, -0.5]]:
			var row := func(z: float, e: float) -> Vector3:
				var f: float = (z - 0.05) / 0.37
				return Vector3(lerpf(0.35, 0.05, f) * e, s * (lerpf(0.22, 0.035, f) + 0.005), z)
			c.strip([row.call(l[1], l[2]), row.call(l[1], l[3])], [row.call(l[0], l[2]), row.call(l[0], l[3])], "stache", Vector3(0, s, 0.5))
	var cn := r.add(neck, Vector3(-0.015, 0, hz + 0.175), c)
	r.nodes[cn].q = _quat(Vector3(4, -7, 62))
	r.refs.cap = r.ref(cn)
	# 안대 (오른눈): 목 축으로 돌리면 왼눈으로 넘어감. 가운데 허연 해골 대신 단추 하나
	var pa := Kit.new()
	pa.at(Vector3(0.262, -0.108, hz + 0.043), Vector3(0, 6, -22))
	pa.ball(Vector3.ZERO, Vector3(0.062, 0.112, 0.116), "stache", 7, 2)
	r.refs.patch = r.ref(r.add(neck, Vector3.ZERO, pa))
	# 한쪽 입꼬리만 올린 웃음
	var sm := Kit.new()
	sm.tube([Vector3(0.236, -0.075, -0.012), Vector3(0.246, 0.045, -0.012), Vector3(0.205, 0.128, 0.05)], [0.01, 0.018, 0.01], "stache", 4)
	r.refs.smirk = r.ref(r.add(neck, Vector3(0, 0, hz - 0.13), sm))
	# 뚫어뻥 (오른손) + 부풀 수 있는 컵
	var g := Kit.new()
	g.tube([Vector3(-0.2, 0, 0), Vector3(0.42, 0, 0)], [0.036, 0.036], "stick", 5, 1)
	g.tube([Vector3(-0.17, 0, 0), Vector3(-0.2, 0.02, -0.09), Vector3(-0.15, 0.03, -0.2), Vector3(-0.24, 0.02, -0.29)], [0.022, 0.022, 0.022, 0.022], "rope", 4, 2) # 자루 끝에 묶은 줄넘기
	var wp := _held(r, "hook", Vector3(0.0, 0, -0.075), g)
	r.refs.weapon = r.ref(wp)
	var cu := Kit.new()
	cu.at(Vector3.ZERO, Vector3(0, 90, 0))
	cu.lathe([[-0.03, 0.06], [0.03, 0.08], [0.075, 0.18], [0.215, 0.25], [0.24, 0.23]], "cup", 8)
	cu.lathe([[0.225, 0.195], [0.245, 0.185]], "cup2", 8, 2)
	r.refs.cup = r.ref(r.add(wp, Vector3(0.42, 0, 0), cu))
	r.refs.mouth = r.ref(r.add(neck, Vector3(hr.x * 0.93, 0.0, hz - 0.145), _mouth(0.07, 0.068), true))
	r.refs.hat_at = Vector3(-0.03, 0, hz + 0.53)
	return _finish(r, _spots(r, {"head": Vector3(-0.03, 0, hz + 0.56), "face": Vector3(hr.x + 0.02, 0, hz + 0.02), "chest": Vector3(0.17, 0, 0.24), "back": Vector3(-0.16, 0, 0.24), "waist": Vector3(0, 0, 0.0),
		"butt": Vector3(-0.16, 0, -0.04), "hand": Vector3(0, 0, -0.075), "foot": Vector3(0.03, 0, -d.foot)}))
