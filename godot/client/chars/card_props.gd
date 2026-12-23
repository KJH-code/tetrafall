# 카드 소품 (B1, docs/remake/design.md 카드 표): 카드 12장 × 1·2단이 몸에 붙는 모습. 뼈 (refs.card 자리) 아래에 조각으로 달고 한 메시로 묶음 → 몸 메시 1 + 소품 1.
# 몸 자체가 바뀌는 카드 (왕주먹·콩알탄·용수철·풍선으로 발이 뜸) 는 shape() 가 배율을 돌려주고 body.gd 가 적용. 부딪히는 상자는 그대로 (보이는 것만)
extends RefCounted

const Cast := preload("res://chars/cast.gd")
const K := preload("res://chars/cast_config.gd")

const IDS := ["fist", "bean", "spring", "weight", "fart", "duck", "pot", "echo", "magnet", "balloon", "plant", "swap"]


# 카드 목록 → {id: [단, 남은 횟수]} (모르는 카드는 버림)
static func levels(cards: Array) -> Dictionary:
	var out := {}
	for c in cards:
		if c is Array and c.size() >= 2 and str(c[0]) in IDS and int(c[1]) > 0:
			out[str(c[0])] = [clampi(int(c[1]), 1, 2), int(c[2]) if c.size() > 2 else -1]
	return out


# 몸이 바뀌는 배율: fist 오른주먹 · shield 뚜껑 · body 몸 · head 머리 (몸 배율을 벗긴 값) · lift 발밑이 들리는 높이 (몸 단위)
static func shape(lv: Dictionary) -> Dictionary:
	var o := {"fist": 1.0, "shield": 1.0, "body": 1.0, "head": 1.0, "lift": 0.0}
	if lv.has("fist"):
		o.fist = K.CARD_FIST[lv.fist[0] - 1]
		o.shield = K.CARD_SHIELD
	if lv.has("bean"):
		o.body = K.CARD_BEAN[lv.bean[0] - 1]
		o.head = K.CARD_BEAN_HEAD / o.body
	if lv.has("spring"):
		o.lift = K.CARD_SPRING[lv.spring[0] - 1]
	return o


# 한 자리 (뼈) 에 붙는 조각들을 만듦. 돌려줌: [{at, kit, tag, p?}] — at = refs.card 자리 이름, tag = 움직이는 조각 이름 (body.gd 가 흔듦)
static func parts(ch: String, lv: Dictionary, who := Color.RED) -> Array:
	var o := []
	var tank := ch == "tank"
	for id in IDS: # 늘 같은 순서로
		if lv.has(id):
			var two: bool = lv[id][0] == 2
			var left: int = lv[id][1]
			match id:
				"fist": _fist(o, tank, two)
				"spring": _spring(o, tank, two)
				"weight": _weight(o, tank, two)
				"fart": _fart(o, tank, two)
				"duck": _duck(o, tank, two, left)
				"pot": _pot(o, tank, two, left)
				"echo": _echo(o, tank, two)
				"magnet": _magnet(o, tank, two)
				"balloon": _pump(o, tank, two)
				"plant": _plant(o, tank, two)
				"swap": _swap(o, tank, two)
	return o


static func _kit():
	return Cast.Kit.new()


static func _put(o: Array, at: String, kit, tag := "", p := Vector3.ZERO) -> void:
	o.append({"at": at, "kit": kit, "tag": tag, "p": p})


# 왕주먹: 주먹 자체는 body 가 키우고, 여기선 손목에 감은 붕대 (2단은 별 반창고까지)
static func _fist(o: Array, _tank: bool, two: bool) -> void:
	var k = _kit()
	k.tube([Vector3(0, 0, 0.09), Vector3(0, 0, 0.04)], [0.1, 0.12], "white", 8, 3)
	k.tube([Vector3(0, 0, 0.045), Vector3(0, 0, -0.005)], [0.115, 0.135], "red" if two else "white", 8, 3)
	_put(o, "hand_R", k)


# 용수철 신발: 발밑 굵은 코일 + 받침
static func _spring(o: Array, tank: bool, two: bool) -> void:
	var h: float = K.CARD_SPRING[1 if two else 0]
	var r := 0.13 if tank else 0.1
	for i in 2:
		var k = _kit()
		var path := []
		var rad := []
		var turns := 3 if two else 2
		var n := turns * 7
		for j in n + 1:
			var a := TAU * j / 7.0
			path.append(Vector3(cos(a) * r, sin(a) * r, -0.025 - (h - 0.06) * j / n))
			rad.append(0.028)
		k.tube(path, rad, "orange" if two else "sky", 4, 3)
		k.tube([Vector3(0, 0, -h), Vector3(0, 0, -h + 0.04)], [r * 1.35, r * 1.3], "iron", 9, 3)
		_put(o, "foot_L" if i else "foot_R", k, "spring%d" % i)


# 쇠추 방귀… 가 아니라 쇠추: 엉덩이에 '10톤' 추가 덜렁
static func _weight(o: Array, tank: bool, two: bool) -> void:
	var k = _kit()
	var s := 1.3 if two else 1.0
	k.tube([Vector3(0.02, 0, 0.02), Vector3(-0.06, 0, -0.1)], [0.02, 0.02], "tin2", 5, 3) # 사슬 (한 가닥)
	k.at(Vector3(-0.1, 0, -0.12))
	k.tube([Vector3(-0.0, -0.05 * s, -0.02), Vector3(0, -0.045 * s, 0.03), Vector3(0, 0.045 * s, 0.03), Vector3(0, 0.05 * s, -0.02)], [0.02, 0.02, 0.02, 0.02], "tin2", 5, 3)
	var w := 0.2 * s
	k.rings([PackedVector3Array([Vector3(-0.1 * s, -w, -0.27 * s), Vector3(0.1 * s, -w, -0.27 * s), Vector3(0.1 * s, w, -0.27 * s), Vector3(-0.1 * s, w, -0.27 * s)]),
		PackedVector3Array([Vector3(-0.065 * s, -w * 0.6, -0.02), Vector3(0.065 * s, -w * 0.6, -0.02), Vector3(0.065 * s, w * 0.6, -0.02), Vector3(-0.065 * s, w * 0.6, -0.02)])], "iron")
	_glyphs(k, "10톤", -0.083 * s, -0.165 * s, 0.1 * s, "white")
	_put(o, "butt", k, "weight", Vector3(-0.03 if tank else 0.0, 0, 0.0))


# 글자 '10톤' 을 네모 띠로 (뒤 −x 를 봄): 먹선 없는 면
static func _glyphs(k, text: String, x: float, z: float, h: float, col: String) -> void:
	const PIX := {"1": [".#.", "##.", ".#.", ".#.", "###"], "0": ["###", "#.#", "#.#", "#.#", "###"], "톤": ["###", "##.", "###", "#####", "#.."]}
	var u := h / 5.0
	var y := 0.0
	var wid := {"1": 3, "0": 3, "톤": 5}
	var total := 0.0
	for c in text:
		total += (float(wid[c]) + 1.0) * u
	y = total * 0.5
	for c in text:
		for r in 5:
			var run := -1
			var line: String = PIX[c][r]
			for j in line.length() + 1:
				var on := j < line.length() and line[j] == "#"
				if on and run < 0:
					run = j
				if not on and run >= 0: # 가로로 이은 한 줄
					var y0 := y - run * u
					var y1 := y - j * u
					var z0 := z + h * 0.5 - r * u
					var lean := 0.14 * (z0 - z) # 추 옆면 기울기
					k.strip([Vector3(x + lean - 0.004, y0, z0), Vector3(x + lean - 0.004, y1, z0)], [Vector3(x + lean - 0.03 * u - 0.004, y0, z0 - u), Vector3(x + lean - 0.03 * u - 0.004, y1, z0 - u)], col, Vector3(-1, 0, 0))
					run = -1
		y -= (float(wid[c]) + 1.0) * u


# 방귀 분사: 빵빵한 엉덩이 + 부탄가스통
static func _fart(o: Array, tank: bool, two: bool) -> void:
	var k = _kit()
	var s := 1.28 if two else 1.0
	var r := (0.21 if tank else 0.15) * s
	for i in 2:
		k.ball(Vector3(-0.0 if tank else 0.03, (1.0 if i else -1.0) * r * 0.78, 0.0), Vector3(r, r * 0.95, r), "pants" if tank else "navy", 8, 3)
	_put(o, "butt", k, "butt")
	var c = _kit()
	for i in 2 if two else 1:
		var y := ((i - 0.5) * 0.2) if two else 0.0
		c.at(Vector3(-0.09 if not tank else -0.14, y, 0.17), Vector3(0, -14, 0))
		c.tube([Vector3(0, 0, -0.13), Vector3(0, 0, 0.13), Vector3(0, 0, 0.17)], [0.082, 0.082, 0.045], "red", 8, 3)
		c.tube([Vector3(0, 0, -0.045), Vector3(0, 0, 0.045)], [0.086, 0.086], "yellow", 8, 0)
		c.tube([Vector3(0, 0, 0.17), Vector3(0, 0, 0.215)], [0.022, 0.022], "white", 5, 3)
	_put(o, "butt", c, "butt")


# 오리 튜브: 허리 노란 튜브 + 머리·부리. 남은 횟수만큼 빵빵 (0 이면 쭈글)
static func _duck(o: Array, tank: bool, two: bool, left: int) -> void:
	var k = _kit()
	var full := 1.0 if left != 0 else 0.45
	var R := 0.52 if tank else 0.3
	var r := (0.115 if two else 0.095) * (1.12 if tank else 1.0)
	var path := []
	var rad := []
	for i in 13:
		var a := TAU * i / 12.0
		path.append(Vector3(cos(a) * R, sin(a) * R, -0.02 if full > 0.9 else -0.02 - 0.03 * absf(sin(a * 3.0))))
		rad.append(r * full * (1.0 if full > 0.9 else 0.8 + 0.4 * absf(sin(a * 2.5))))
	k.tube(path, rad, "yellow", 6, 0)
	var x := R + 0.03
	var up := 0.2 * full
	k.ball(Vector3(x, 0, up), Vector3(0.105, 0.1, 0.105) * (1.12 if two else 1.0), "yellow", 8, 3)
	k.slab([[x + 0.07, -0.055], [x + 0.17, -0.04], [x + 0.18, 0.0], [x + 0.17, 0.04], [x + 0.07, 0.055]], up - 0.035, up + 0.01, "orange")
	for s in [-1.0, 1.0]:
		k.ball(Vector3(x + 0.065, s * 0.06, up + 0.045), Vector3(0.022, 0.022, 0.026), "ink", 5, 1)
	k.at(Vector3(-R - 0.06, 0, 0.05), Vector3(0, 34, 0))
	k.box(Vector3.ZERO, Vector3(0.13, 0.12, 0.05), "yellow", 0.6)
	# 2단: 남은 두 번 — 튜브 옆 마개 둘
	for i in maxi(0, mini(left, 2)):
		var a := 0.9 + i * 0.42
		k.at(Vector3(cos(a) * R, sin(a) * R, r * full * 0.8))
		k.tube([Vector3.ZERO, Vector3(0, 0, 0.06)], [0.026, 0.03], "red", 5, 2)
	_put(o, "waist", k, "duck")


# 양은 냄비: 머리에 뒤집어씀. 막을 때마다 찌그러지고 혹이 남
static func _pot(o: Array, tank: bool, two: bool, left: int) -> void:
	var k = _kit()
	var R := 0.33 if not tank else 0.31
	var h := 0.27 if two else 0.2
	var dent := clampi((2 if two else 1) - left, 0, 2) if left >= 0 else 0
	k.at(Vector3(-0.02, 0.0, (-0.115 if not tank else -0.02)), Vector3(7 - dent * 9, -6, 0))
	var rs := []
	for j in 4:
		var z: float = [0.0, 0.035, h * 0.86, h][j]
		var rr: float = [R * 1.07, R, R * 0.93, R * 0.8][j]
		var ring := PackedVector3Array()
		for i in 10:
			var a := TAU * (i + 0.5) / 10.0
			var q := rr
			if j > 1 and dent > 0 and i in [1, 2]:
				q *= 1.0 - 0.3 * dent
			if j > 1 and dent > 1 and i in [6, 7]:
				q *= 0.62
			ring.append(Vector3(cos(a) * q, sin(a) * q, z - (0.05 * dent if j == 3 and i in [1, 2, 3] else 0.0)))
		rs.append(ring)
	k.rings(rs, "brass")
	for s in [-1.0, 1.0]: # 양쪽 손잡이
		k.tube([Vector3(-0.07, s * R * 0.98, 0.09), Vector3(-0.045, s * (R + 0.085), 0.1), Vector3(0.045, s * (R + 0.085), 0.1), Vector3(0.07, s * R * 0.98, 0.09)], [0.022, 0.022, 0.022, 0.022], "iron", 4, 0)
	if two:
		k.tube([Vector3(0, 0, h - 0.01), Vector3(0, 0, h + 0.03)], [0.05, 0.05], "iron", 6, 2)
	for i in dent: # 혹
		k.ball(Vector3(0.05 - i * 0.12, 0.12 - i * 0.2, h + 0.03), Vector3(0.075, 0.075, 0.085), "pink", 7, 2)
	_put(o, "head", k, "pot")


# 메아리 주먹: 가슴에 멘 확성기 (2단은 둘)
static func _echo(o: Array, tank: bool, two: bool) -> void:
	var k = _kit()
	for i in 2 if two else 1:
		var y := ((i - 0.5) * (0.4 if tank else 0.24)) if two else 0.0
		k.at(Vector3(0.02, y, -0.02 if tank else -0.05), Vector3(0, 0, (i - 0.5) * 34.0 if two else -12.0))
		k.tube([Vector3(-0.02, 0, 0), Vector3(0.06, 0, 0), Vector3(0.19, 0, 0), Vector3(0.21, 0, 0)], [0.06, 0.055, 0.15, 0.15], "red", 9, 1)
		k.tube([Vector3(0.209, 0, 0), Vector3(0.212, 0, 0)], [0.125, 0.12], "ink", 9, 2)
		k.ball(Vector3(0.2, 0, 0), Vector3(0.05, 0.05, 0.05), "white", 6, 1)
	_put(o, "chest", k)


# 자석 장갑: 오른손 말굽자석
static func _magnet(o: Array, _tank: bool, two: bool) -> void:
	var k = _kit()
	var s := 1.35 if two else 1.0
	var a := []
	var ra := []
	for i in 7: # 말굽: 열린 쪽이 주먹 앞 (아래팔 방향 −z)
		var b := PI * i / 6.0
		a.append(Vector3(0.0, cos(b) * 0.13 * s, -0.1 * s + sin(b) * 0.13 * s))
		ra.append(0.05 * s)
	k.tube(a, ra, "red", 6, 3)
	for y in [-1.0, 1.0]:
		k.tube([Vector3(0, y * 0.13 * s, -0.09 * s), Vector3(0, y * 0.13 * s, -0.26 * s)], [0.05 * s, 0.05 * s], "red", 6, 2)
		k.tube([Vector3(0, y * 0.13 * s, -0.24 * s), Vector3(0, y * 0.13 * s, -0.33 * s)], [0.055 * s, 0.055 * s], "white", 6, 3)
	_put(o, "hand_R", k, "", Vector3(0.02, 0, -0.05))


# 풍선 달기 (내 것): 손에 든 풍선 펌프
static func _pump(o: Array, tank: bool, two: bool) -> void:
	var k = _kit()
	k.at(Vector3(0.02, -0.16 if not tank else -0.12, 0.05), Vector3(12, 0, 0))
	k.tube([Vector3(0, 0, -0.16), Vector3(0, 0, 0.1)], [0.07, 0.07], "sky", 8, 3)
	k.tube([Vector3(0, 0, 0.1), Vector3(0, 0, 0.22)], [0.02, 0.02], "tin2", 5, 0)
	k.tube([Vector3(0, -0.09, 0.22), Vector3(0, 0.09, 0.22)], [0.03, 0.03], "red", 6, 3)
	if two:
		k.at(Vector3(0.02, -0.16, -0.2))
		k.ball(Vector3(0, 0, -0.06), Vector3(0.1, 0.1, 0.13), "pink", 8, 3)
	_put(o, "back" if tank else "waist", k, "", Vector3(0.0, -0.24 if tank else -0.12, -0.2 if tank else 0.0))


# 화분 지게: 등에 화분 + 새싹 (2단은 큰 잎·꽃)
static func _plant(o: Array, tank: bool, two: bool) -> void:
	var k = _kit()
	var x := -0.2 if tank else -0.17
	var z := 0.02 if tank else -0.1
	k.at(Vector3(x, 0, z))
	k.lathe([[-0.13, 0.11], [0.06, 0.165]], "clay", 9)
	k.lathe([[0.05, 0.19], [0.11, 0.19]], "clay", 9)
	k.tube([Vector3(0, 0, 0.09), Vector3(-0.01, 0.01, 0.25), Vector3(0.0, -0.01, 0.38 if not two else 0.52)], [0.025, 0.022, 0.018], "leaf", 5, 0)
	_put(o, "back", k)
	var l = _kit()
	var top := z + (0.36 if not two else 0.5)
	for i in 4 if two else 2:
		var a := PI * 0.5 + i * (PI if not two else PI * 0.5) + 0.3
		var h := top - (0.0 if i < 2 else 0.17)
		var d := Vector3(cos(a), sin(a), 0)
		var sd := Vector3(-sin(a), cos(a), 0)
		var L := 0.24 if not two else 0.27
		var c := Vector3(x, 0, h)
		l.rings([PackedVector3Array([c + sd * 0.012 + Vector3(0, 0, 0.012), c - sd * 0.012 + Vector3(0, 0, 0.012), c - Vector3(0, 0, 0.012)]),
			PackedVector3Array([c + d * L * 0.5 + sd * 0.085 + Vector3(0, 0, 0.09), c + d * L * 0.5 - sd * 0.085 + Vector3(0, 0, 0.09), c + d * L * 0.5 + Vector3(0, 0, 0.045)]),
			PackedVector3Array([c + d * L + sd * 0.012 + Vector3(0, 0, 0.05), c + d * L - sd * 0.012 + Vector3(0, 0, 0.05), c + d * L + Vector3(0, 0, 0.03)])], "leaf")
	if two:
		l.ball(Vector3(x, 0, top + 0.07), Vector3(0.075, 0.075, 0.07), "yellow", 7, 2)
		for i in 5:
			var a := TAU * i / 5.0
			l.ball(Vector3(x + cos(a) * 0.1, sin(a) * 0.1, top + 0.06), Vector3(0.055, 0.055, 0.03), "pink", 5, 1)
	_put(o, "back", l, "leaf")


# 바꿔치기 가면: 얼굴에 낙서 종이 (색은 나를 때린 사람 — 재질 색으로 body.gd 가 바꿈). 'dark/player' 정점이 가면 색
static func _swap(o: Array, tank: bool, two: bool) -> void:
	var k = _kit()
	var w := 0.25 if not tank else 0.235
	var h := 0.21 if not tank else 0.2
	k.at(Vector3(0.115 if not tank else 0.09, 0, 0.02), Vector3(0, 0, 4))
	var f := []
	var b := []
	for q in [[-1.0, -0.9], [-0.15, -1.06], [0.95, -0.94], [1.04, 0.1], [0.94, 0.96], [0.0, 1.03], [-1.02, 0.92], [-0.96, 0.0]]:
		f.append(Vector3(0.03 - 0.06 * absf(q[0]), q[0] * w, q[1] * h))
		b.append(Vector3(0.0 - 0.06 * absf(q[0]), q[0] * w, q[1] * h))
	k.rings([PackedVector3Array(b), PackedVector3Array(f)], "player")
	# 크레용 낙서 눈·입 (비뚤게)
	for s in [-1.0, 1.0]:
		var c := Vector3(0.036, s * w * 0.42, h * (0.24 + 0.08 * s))
		var ring := []
		var out := []
		for j in 8:
			var a := TAU * j / 7.0
			var r := w * 0.27 * (1.0 + 0.12 * sin(a * 2.0 + s))
			ring.append(c + Vector3(0, cos(a) * r * 0.72, sin(a) * r * 0.72))
			out.append(c + Vector3(-0.002, cos(a) * r, sin(a) * r))
		k.strip(ring, out, "ink", Vector3(1, 0, 0))
		k.strip([c + Vector3(0, -0.02, 0.02), c + Vector3(0, 0.02, 0.02)], [c + Vector3(0, -0.02, -0.02), c + Vector3(0, 0.02, -0.02)], "ink", Vector3(1, 0, 0))
	var up := []
	var dn := []
	for j in 7:
		var u := j / 6.0
		var z := -h * 0.42 + (0.03 if j % 2 == 0 else -0.03)
		up.append(Vector3(0.036, lerpf(-w * 0.6, w * 0.6, u), z + 0.014))
		dn.append(Vector3(0.036, lerpf(-w * 0.6, w * 0.6, u), z - 0.014))
	k.strip(up, dn, "ink", Vector3(1, 0, 0))
	if two: # 2단: 머리에 종이 왕관까지
		var top := []
		var bot := []
		for j in 9:
			var a := lerpf(-1.15, 1.15, j / 8.0)
			bot.append(Vector3(-0.24 + cos(a) * 0.27, sin(a) * 0.27, h * 1.0))
			top.append(Vector3(-0.24 + cos(a) * 0.28, sin(a) * 0.28, h * (1.75 if j % 2 == 0 else 1.3)))
		var bot2 := []
		var top2 := []
		for q in bot:
			bot2.append(q + Vector3(-0.025, 0, 0))
		for q in top:
			top2.append(q + Vector3(-0.025, 0, 0))
		for j in 8:
			k.rings([PackedVector3Array([bot[j], bot[j + 1], bot2[j + 1], bot2[j]]), PackedVector3Array([top[j], top[j + 1], top2[j + 1], top2[j]])], "yellow", 2)
	_put(o, "face", k, "mask")


# 맞은 사람 허리에 달린 풍선 1~3 (스냅샷 bal): 자리 = 허리 뒤 위로 둥둥. 조각마다 따로 흔들림
static func balloons(n: int) -> Array:
	var o := []
	const COL := ["red", "yellow", "green"]
	const P := [Vector3(-0.05, 0.42, 0.95), Vector3(-0.2, -0.36, 1.12), Vector3(-0.36, 0.06, 1.34)]
	for i in mini(n, 3):
		var k = _kit()
		var c: Vector3 = P[i]
		k.tube([Vector3(-0.1, 0.0, 0.0), c * 0.5 + Vector3(-0.08, 0, -0.05), c - Vector3(0, 0, 0.24)], [0.008, 0.008, 0.008], "ink", 3, 0)
		k.ball(c, Vector3(0.19, 0.19, 0.225), COL[i], 9, 4)
		k.tube([c - Vector3(0, 0, 0.27), c - Vector3(0, 0, 0.21)], [0.04, 0.012], COL[i], 5, 1)
		k.ball(c + Vector3(0.1, 0.07, 0.11), Vector3(0.03, 0.03, 0.045), "white", 5, 1)
		_put(o, "waist", k, "bal%d" % i)
	return o
