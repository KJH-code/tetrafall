# 카드 소품 (B1, docs/remake/design.md 카드 표): 카드 12장 × 1·2단이 몸에 붙는 모습. 뼈 (refs.card 자리) 아래에 조각으로 달고 한 메시로 묶음 → 몸 메시 1 + 소품 1.
# 몸 자체가 바뀌는 카드 (왕주먹·콩알탄·용수철·풍선으로 발이 뜸) 는 shape() 가 배율을 돌려주고 body.gd 가 적용. 부딪히는 상자는 그대로 (보이는 것만)
extends RefCounted

const Cast := preload("res://chars/cast.gd")
const K := preload("res://chars/cast_config.gd")

const IDS := ["fist", "bean", "spring", "weight", "fart", "duck", "pot", "echo", "magnet", "balloon", "plant", "swap"]


const MANY := 99 # 남은 횟수 위끝 (_put left)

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


# left = 남은 횟수가 이 사이일 때만 보이는 조각 [가장 적게, 가장 많게] (비면 늘 보임) — 횟수가 줄 때 새로 안 만들고 보이는 것만 바꾸게
static func _put(o: Array, at: String, kit, tag := "", p := Vector3.ZERO, left := []) -> void:
	o.append({"at": at, "kit": kit, "tag": tag, "p": p, "left": left})


# 왕주먹: 주먹 자체는 body 가 키우고, 여기선 손목에 감은 붕대 (2단은 별 반창고까지)
static func _fist(o: Array, _tank: bool, two: bool) -> void:
	var k = _kit()
	k.tube([Vector3(0, 0, 0.09), Vector3(0, 0, 0.04)], [0.1, 0.12], "white", 8, 3)
	k.tube([Vector3(0, 0, 0.045), Vector3(0, 0, -0.005)], [0.115, 0.135], "red" if two else "white", 8, 3)
	_put(o, "hand_R", k)


# 용수철 신발: 발밑 굵은 코일 + 받침
static func _spring(o: Array, tank: bool, two: bool) -> void:
	var h: float = K.CARD_SPRING[1 if two else 0]
	var r := 0.15 if tank else 0.12
	for i in 2:
		var k = _kit()
		var path := []
		var rad := []
		var n := (3 if two else 2) * 6 # 한 바퀴 여섯 마디 — 감긴 사이가 벌어져 보이게 굵기는 틈의 반
		for j in n + 1:
			var a := TAU * j / 6.0
			path.append(Vector3(cos(a) * r, sin(a) * r, -0.03 - (h - 0.08) * j / n))
			rad.append(0.026)
		k.tube(path, rad, "orange" if two else "yellow", 4, 3)
		k.tube([Vector3(0, 0, -h), Vector3(0, 0, -h + 0.045)], [r * 1.3, r * 1.25], "red", 8, 3)
		_put(o, "foot_L" if i else "foot_R", k, "spring%d" % i)


# 쇠추: 엉덩이에 '10톤' 추가 덜렁
static func _weight(o: Array, tank: bool, two: bool) -> void:
	var k = _kit()
	var s := 1.32 if two else 1.0
	k.tube([Vector3(0.04, 0, 0.03), Vector3(-0.1, 0, -0.05)], [0.022, 0.022], "tin2", 4, 0) # 사슬 (한 가닥)
	k.at(Vector3(-0.17, 0, -0.06))
	k.tube([Vector3(0, -0.07 * s, -0.03), Vector3(0, -0.06 * s, 0.05), Vector3(0, 0.06 * s, 0.05), Vector3(0, 0.07 * s, -0.03)], [0.024, 0.024, 0.024, 0.024], "tin2", 4, 0)
	var w := 0.23 * s
	k.rings([PackedVector3Array([Vector3(-0.13 * s, -w, -0.33 * s), Vector3(0.11 * s, -w, -0.33 * s), Vector3(0.11 * s, w, -0.33 * s), Vector3(-0.13 * s, w, -0.33 * s)]),
		PackedVector3Array([Vector3(-0.075 * s, -w * 0.66, -0.02), Vector3(0.075 * s, -w * 0.66, -0.02), Vector3(0.075 * s, w * 0.66, -0.02), Vector3(-0.075 * s, w * 0.66, -0.02)])], "iron")
	_glyphs(k, "10톤", -0.104 * s, -0.185 * s, 0.17 * s, "white")
	_put(o, "butt", k, "weight", Vector3(-0.14 if tank else 0.0, 0, 0.04 if tank else 0.0))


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
	var s := 1.25 if two else 1.0
	var r := (0.23 if tank else 0.17) * s
	for i in 2:
		k.ball(Vector3(-0.08 if tank else 0.0, (1.0 if i else -1.0) * r * 0.78, 0.0), Vector3(r, r * 0.95, r), "pants" if tank else "navy", 8, 3)
	_put(o, "butt", k, "butt")
	var c = _kit()
	for i in 2 if two else 1:
		var y := ((i - 0.5) * 0.27) if two else 0.0
		c.at(Vector3(-0.17 if not tank else -0.34, y, 0.2), Vector3(0, -16, 0)) # 부탄가스통: 빨강 통 + 노란 띠 + 흰 꼭지
		c.tube([Vector3(0, 0, -0.17), Vector3(0, 0, 0.17), Vector3(0, 0, 0.22)], [0.115, 0.115, 0.06], "red", 8, 3)
		c.tube([Vector3(0, 0, -0.07), Vector3(0, 0, 0.06)], [0.121, 0.121], "yellow", 8, 0)
		c.tube([Vector3(0, 0, 0.22), Vector3(0, 0, 0.28)], [0.032, 0.032], "white", 5, 2)
	_put(o, "butt", c, "butt")


# 오리 튜브: 허리 노란 튜브 + 머리·부리. 남은 횟수만큼 빵빵 (0 이면 쭈글)
static func _duck(o: Array, tank: bool, two: bool, left: int) -> void:
	var R := 0.52 if tank else 0.3
	var r := (0.115 if two else 0.095) * (1.12 if tank else 1.0)
	for flat in [false, true] if left >= 0 else [false]: # 다 쓰면 쭈글
		var k = _kit()
		var full := 0.45 if flat else 1.0
		var path := []
		var rad := []
		for i in 13:
			var a := TAU * i / 12.0
			path.append(Vector3(cos(a) * R, sin(a) * R, -0.02 if full > 0.9 else -0.02 - 0.03 * absf(sin(a * 3.0))))
			rad.append(r * full * (1.0 if full > 0.9 else 0.8 + 0.4 * absf(sin(a * 2.5))))
		k.tube(path, rad, "yellow", 6, 0)
		var x := R + 0.03
		var up := 0.21 * full
		k.ball(Vector3(x, 0, up), Vector3(0.14, 0.135, 0.14) * (1.12 if two else 1.0), "yellow", 8, 3)
		k.slab([[x + 0.1, -0.075], [x + 0.23, -0.055], [x + 0.25, 0.0], [x + 0.23, 0.055], [x + 0.1, 0.075]], up - 0.05, up + 0.005, "orange")
		for s in [-1.0, 1.0]:
			k.ball(Vector3(x + 0.1, s * 0.08, up + 0.055), Vector3(0.028, 0.026, 0.034), "ink", 5, 1)
		k.at(Vector3(-R - 0.06, 0, 0.05), Vector3(0, 34, 0))
		k.box(Vector3.ZERO, Vector3(0.13, 0.12, 0.05), "yellow", 0.6)
		_put(o, "waist", k, "duck", Vector3.ZERO, [] if left < 0 else [0, 0] if flat else [1, MANY])
	# 남은 만큼 튜브 옆 마개
	for i in (2 if two else 1) if left >= 0 else 0:
		var k = _kit()
		var a := 0.9 + i * 0.42
		k.at(Vector3(cos(a) * R, sin(a) * R, r * 0.8))
		k.tube([Vector3.ZERO, Vector3(0, 0, 0.06)], [0.026, 0.03], "red", 5, 2)
		_put(o, "waist", k, "duck", Vector3.ZERO, [i + 1, MANY])


# 양은 냄비: 머리에 뒤집어씀. 막을 때마다 찌그러지고 혹이 남
static func _pot(o: Array, tank: bool, two: bool, left: int) -> void:
	var R := 0.33 if not tank else 0.31
	var h := 0.27 if two else 0.2
	var most := 2 if two else 1
	for dent in most + 1 if left >= 0 else 1: # 막을 때마다 찌그러짐
		var k = _kit()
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
		_put(o, "head", k, "pot", Vector3.ZERO, [] if left < 0 else [most - dent, MANY if dent == 0 else most - dent])


# 메아리 주먹: 가슴에 멘 확성기 (2단은 둘)
static func _echo(o: Array, tank: bool, two: bool) -> void:
	var k = _kit()
	for i in 2 if two else 1:
		var y := ((i - 0.5) * (0.46 if tank else 0.34)) if two else 0.0
		k.at(Vector3(0.0, y, -0.02 if tank else -0.02), Vector3(0, -8, (i - 0.5) * 40.0 if two else -14.0))
		k.tube([Vector3(-0.02, 0, 0), Vector3(0.07, 0, 0), Vector3(0.24, 0, 0)], [0.07, 0.065, 0.19], "red", 9, 1) # 나팔
		k.tube([Vector3(0.225, 0, 0), Vector3(0.265, 0, 0)], [0.2, 0.2], "white", 9, 0) # 흰 테
		k.tube([Vector3(0.24, 0, 0), Vector3(0.245, 0, 0)], [0.19, 0.185], "yellow", 9, 2)
		k.ball(Vector3(0.25, 0, 0), Vector3(0.07, 0.07, 0.07), "red", 7, 1)
	_put(o, "chest", k)


# 자석 장갑: 오른손 말굽자석
static func _magnet(o: Array, _tank: bool, two: bool) -> void:
	var k = _kit()
	var s := 1.75 if two else 1.35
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
	_put(o, "hand_R", k, "", Vector3(0.03, 0, -0.03))


# 풍선 달기 (내 것): 손에 든 풍선 펌프
static func _pump(o: Array, tank: bool, two: bool) -> void:
	var k = _kit()
	k.at(Vector3(0.04, 0, 0), Vector3(-10, 0, 0))
	k.tube([Vector3(0, 0, -0.2), Vector3(0, 0, 0.12)], [0.095, 0.095], "sky", 8, 3)
	k.tube([Vector3(0, 0, 0.12), Vector3(0, 0, 0.24)], [0.026, 0.026], "tin2", 4, 0)
	k.tube([Vector3(-0.12, 0, 0.25), Vector3(0.12, 0, 0.25)], [0.036, 0.036], "red", 6, 3)
	k.tube([Vector3(0.05, 0, -0.17), Vector3(0.17, -0.03, -0.12), Vector3(0.19, -0.04, 0.02)], [0.024, 0.024, 0.02], "ink", 4, 0) # 호스 끝에 부풀다 만 풍선
	var r := 0.19 if two else 0.13
	k.ball(Vector3(0.19, -0.04, 0.02 + r), Vector3(r * 0.86, r * 0.86, r), "pink", 8, 3)
	_put(o, "waist", k, "", Vector3(0.34, -0.42, 0.02) if tank else Vector3(0.06, -0.33, -0.02))


# 화분 지게: 등에 화분 + 새싹 (2단은 큰 잎·꽃)
static func _plant(o: Array, tank: bool, two: bool) -> void:
	var k = _kit()
	var x := -0.24 if tank else -0.2
	var z := 0.0 if tank else -0.12
	k.at(Vector3(x, 0, z), Vector3(0, -12, 0))
	k.lathe([[-0.16, 0.13], [0.06, 0.19]], "clay", 9, 1)
	k.lathe([[0.05, 0.225], [0.12, 0.225]], "clay", 9)
	_put(o, "back", k)
	var l = _kit()
	var h := 0.62 if two else 0.46
	var tip := Vector3(x - 0.3, 0, z + h) # 줄기가 뒤로 휘어 머리·복면 소매 뒤로 나옴
	l.tube([Vector3(x, 0, z + 0.1), Vector3(x - 0.1, 0.01, z + h * 0.55), tip], [0.034, 0.03, 0.024], "leaf", 5, 0)
	for i in 5 if two else 3:
		var a: float = [PI * 0.5, -PI * 0.5, PI, PI * 0.62, -PI * 0.62][i]
		var d := Vector3(cos(a), sin(a), 0)
		var sd := Vector3(-sin(a), cos(a), 0)
		var L := 0.3 if i < 3 else 0.26
		var c := tip if i < 3 else tip.lerp(Vector3(x, 0, z), 0.42)
		l.rings([PackedVector3Array([c + sd * 0.02 + Vector3(0, 0, 0.015), c - sd * 0.02 + Vector3(0, 0, 0.015), c - Vector3(0, 0, 0.015)]),
			PackedVector3Array([c + d * L * 0.5 + sd * 0.115 + Vector3(0, 0, 0.13), c + d * L * 0.5 - sd * 0.115 + Vector3(0, 0, 0.13), c + d * L * 0.5 + Vector3(0, 0, 0.07)]),
			PackedVector3Array([c + d * L + sd * 0.015 + Vector3(0, 0, 0.06), c + d * L - sd * 0.015 + Vector3(0, 0, 0.06), c + d * L + Vector3(0, 0, 0.04)])], "leaf")
	if two:
		l.ball(tip + Vector3(0, 0, 0.1), Vector3(0.085, 0.085, 0.08), "yellow", 7, 2)
		for i in 5:
			var a := TAU * i / 5.0
			l.ball(tip + Vector3(cos(a) * 0.12, sin(a) * 0.12, 0.09), Vector3(0.07, 0.07, 0.035), "pink", 5, 1)
	_put(o, "back", l, "leaf")


# 바꿔치기 가면: 얼굴에 낙서 종이 + 나를 때린 사람 색으로 칠한 얼굴 ('player' 정점 = 소품 재질의 skin_tint, body.gd card_mask 가 바꿈). 쓰는 동안 자기 눈은 숨김
static func _swap(o: Array, tank: bool, two: bool) -> void:
	var k = _kit()
	var w := 0.32 if not tank else 0.31
	var h := 0.27 if not tank else 0.24
	k.at(Vector3(0.12 if not tank else 0.09, 0, 0.0), Vector3(0, 0, 5))
	var pt := [[-1.0, -0.9], [-0.15, -1.06], [0.95, -0.94], [1.04, 0.1], [0.94, 0.96], [0.0, 1.03], [-1.02, 0.92], [-0.96, 0.0]]
	var bend := func(y: float, z: float, x: float) -> Vector3: return Vector3(x - 0.09 * absf(y), y * w, z * h) # 얼굴을 따라 살짝 휨
	var f := []
	var b := []
	for q in pt:
		f.append(bend.call(q[0], q[1], 0.035))
		b.append(bend.call(q[0], q[1], 0.0))
	k.rings([PackedVector3Array(b), PackedVector3Array(f)], "white")
	# 색칠한 얼굴 (때린 사람 색): 종이 안쪽 둥근 판을 띠 하나로
	var up := []
	var dn := []
	for j in 9:
		var y := lerpf(-0.82, 0.82, j / 8.0)
		var q := sqrt(maxf(0.05, 1.0 - pow(y / 0.88, 4.0))) * 0.8
		up.append(bend.call(y, q, 0.04))
		dn.append(bend.call(y, -q, 0.04))
	k.strip(up, dn, "player", Vector3(1, 0, 0))
	# 크레용 눈 (흰 동그라미 + 눈동자, 짝짝이) · 이빨 입
	for s in [-1.0, 1.0]:
		var c := Vector3(0.046, s * w * 0.4, h * (0.22 + 0.08 * s))
		var r: float = w * (0.34 + 0.05 * s)
		for e in [[1.0, "ink", 0.0, 0.0], [0.8, "white", 0.004, 0.0], [0.34, "ink", 0.008, -0.2]]:
			var a := []
			var d := []
			for j in 5:
				var g := PI * j / 4.0
				a.append(c + Vector3(e[2] - 0.05 * absf(cos(g)) * r, -cos(g) * r * e[0] + e[3] * r, sin(g) * r * e[0] + e[3] * r * 0.4))
				d.append(c + Vector3(e[2] - 0.05 * absf(cos(g)) * r, -cos(g) * r * e[0] + e[3] * r, -sin(g) * r * e[0] + e[3] * r * 0.4))
			k.strip(a, d, e[1], Vector3(1, 0, 0))
	var mu := []
	var md := []
	for j in 7:
		var u := j / 6.0
		var z := -0.46 + (0.09 if j % 2 == 0 else -0.09)
		mu.append(bend.call(lerpf(-0.5, 0.5, u), z + 0.07, 0.047))
		md.append(bend.call(lerpf(-0.5, 0.5, u), z - 0.07, 0.047))
	k.strip(mu, md, "ink", Vector3(1, 0, 0))
	if two: # 2단: 종이 왕관까지
		var x := -0.12
		for j in 8:
			var a0 := lerpf(-1.25, 1.25, j / 8.0)
			var a1 := lerpf(-1.25, 1.25, (j + 1) / 8.0)
			var q0 := Vector3(x + cos(a0) * 0.14, sin(a0) * w * 0.86, h * 0.92)
			var q1 := Vector3(x + cos(a1) * 0.14, sin(a1) * w * 0.86, h * 0.92)
			var t0 := q0 + Vector3(0.01, 0, h * (0.85 if j % 2 == 0 else 0.4))
			var t1 := q1 + Vector3(0.01, 0, h * (0.4 if j % 2 == 0 else 0.85))
			var bk := Vector3(-0.03, 0, 0)
			k.rings([PackedVector3Array([q0, q1, q1 + bk, q0 + bk]), PackedVector3Array([t0, t1, t1 + bk, t0 + bk])], "yellow", 2)
	_put(o, "face", k, "mask")


# 맞은 사람 허리에 달린 풍선 1~3 (스냅샷 bal): 둘은 양옆, 하나는 뒤통수 위로 둥둥 (얼굴·몸통을 안 가리게, 이름표는 늘 맨 위에 그려짐). 조각마다 따로 흔들리고 몸이 엎어져도 위로 뜸 (body.gd _card_motion)
static func balloons(n: int) -> Array:
	var o := []
	const COL := ["red", "yellow", "green"]
	const P := [Vector3(-0.06, 0.5, 0.92), Vector3(-0.1, -0.5, 1.06), Vector3(-0.34, 0.1, 1.38)]
	for i in mini(n, 3):
		var k = _kit()
		var c: Vector3 = P[i]
		k.tube([Vector3(-0.1, 0.0, 0.0), c * 0.5 + Vector3(-0.08, 0, -0.05), c - Vector3(0, 0, 0.24)], [0.008, 0.008, 0.008], "ink", 3, 0)
		k.ball(c, Vector3(0.19, 0.19, 0.225), COL[i], 9, 4)
		k.tube([c - Vector3(0, 0, 0.27), c - Vector3(0, 0, 0.21)], [0.04, 0.012], COL[i], 5, 1)
		k.ball(c + Vector3(0.1, 0.07, 0.11), Vector3(0.03, 0.03, 0.045), "white", 5, 1)
		_put(o, "waist", k, "bal%d" % i)
	return o
