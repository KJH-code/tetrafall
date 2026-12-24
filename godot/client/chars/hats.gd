# 꾸미기 모자 (K1, docs/remake/design-2.md '꾸미기'): 매치를 끝까지 하면 하나씩 받는 동네 물건 모자 10개 + 종이왕관.
# 모자는 몸 표 (chars/cast.gd table) 에 조각 두셋으로 더해 몸 메시에 같이 구움 → 그리기 수 그대로. 왕관은 판 중에 옮겨 다녀 따로 메시 하나 (먹선 껍질까지 한 메시).
# 몸 모양 이름 = 캐릭터[+모자] ("tank+cone") — 몸·초상·대기실 큰 몸이 이 이름 하나로 만들고 바뀐 것을 앎. 서버 목록과 같음 (server Looks.cs, LookTests)
# 모자 좌표: 원점 = 머리에 얹히는 자리 (SEAT), 앞 +x · 왼쪽 +y · 위 +z
extends RefCounted

const Cast := preload("res://chars/cast.gd")
const PR := preload("res://core/print_config.gd")

# award = 그 상에서 1등이면 먼저 주는 모자 (ui/awards_calc.gd MATCH_AWARDS 열쇠), how = 도장판의 받는 법 (없으면 차례대로 주는 것 — ORDER)
const HATS := {
	"rail": {"name": "철망 왕관", "how": "난간 제일 많이 부수기 (2개 이상)", "award": "rail"},
	"bowl": {"name": "볼링핀 모자", "how": "날아가다 제일 많이 들이받기 (2번 이상)", "award": "bowl"},
	"fart": {"name": "뿡뿡 방석", "how": "방귀 제일 많이 뀌기 (3번 이상)", "award": "fart"},
	"stomp": {"name": "스프링 모자", "how": "스프링 착지 제일 많이 하기 (3번 이상)", "award": "stomp"},
	"squash": {"name": "납작한 중절모", "how": "제일 많이 깔리기", "award": "squash"},
	"selfie": {"name": "바나나 껍질", "how": "혼자 제일 많이 떨어지기", "award": "selfie"},
	"flown": {"name": "종이비행기", "how": "제일 많이 날아가기", "award": "flown"},
	"throw": {"name": "풍선 다발", "how": "상대를 제일 많이 떨어뜨리기 (3번 이상)", "award": "throw"},
	"cone": {"name": "안전 고깔", "how": ""},
	"gimbap": {"name": "김밥 머리띠", "how": ""},
}
# 승리 자세: 표지와 판 끝에서만. "" = 캐릭터 고유 (늘 있음)
const POSES := {
	"": {"name": "늘 하던 대로", "how": ""},
	"shake": {"name": "절레절레", "how": ""},
	"dance": {"name": "개다리춤", "how": ""},
	"kiss": {"name": "트로피 뽀뽀", "how": ""},
}
# 상에 묶인 것을 못 받는 매치에 차례로 주는 것 [종류, id] (끝까지 가면 상에 묶인 모자도 HATS 순서로 — 언젠가는 다 모임)
const ORDER := [["hat", "cone"], ["pose", "shake"], ["hat", "gimbap"], ["pose", "dance"], ["pose", "kiss"]]
const NEXT_HOW := "다음 매치를 끝까지 하기"
const LATER_HOW := "그다음 차례"

# 머리마다 얹히는 자리: z = refs.hat_at 에서 내려온 높이 · r 그 높이의 머리 반지름 · rise 얹힌 자리 위로 솟은 머리 (이만큼은 모자 속에 들어감)
const SEAT := {
	"ninja": {"z": -0.115, "r": 0.245, "rise": 0.115},
	"tank": {"z": -0.005, "r": 0.25, "rise": 0.02},
	"builder": {"z": -0.06, "r": 0.285, "rise": 0.145},
	"hook": {"z": -0.19, "r": 0.255, "rise": 0.25},
}
# 움직임 (body.gd _hat_motion): spring [빠르기 제곱, 감쇠] · sway 달릴 때 뒤로 눕는 각 · roll 걸음마다 흔들 · coil 떨어질 때 늘고 뛸 때 줄어드는 몫 (m/s 마다) · bob 걸음 출렁 · flap 떨어지는 빠르기 (m/s) 가 이만큼이면 다 뒤집힘 · puff 부푸는 몫·빠르기 · hop 맞으면 떠오르는 높이 · peel [껍질이 뒤집히는 각, 출렁이면 벌어지는 각, 바람에 떠는 각, 떠는 빠르기]
const MOVE := {"spring": [170.0, 5.5], "sway": 0.3, "roll": 0.1, "coil": 0.11, "bob": 0.35, "flap": 7.0, "puff": [0.16, 5.0], "hop": 0.12, "peel": [1.25, 0.35, 0.16, 21.0]}
const POT_LIFT := 0.24 # 냄비 카드를 쓴 사람의 왕관은 냄비 위로 (모자는 냄비 속이라 안 보임)
const LABEL_GAP := 0.12 # 이름표는 모자·왕관 꼭대기에서 이만큼 위 (m)
const STEEL := "c3cfd6" # 철망
const PLASTIC := "f4b6c6" # 방석 옅은 면
const CUSHION := "ea5f86"
const PEEL := "ffd91a"
const PEEL_IN := "fff2b8"
const PEEL_HINGE := 0.5 # 껍질이 접히는 자리 (머리 반지름의 몫)
const SPOT := "8a5a1e"
const FELT := "7a4b34"
const FELT2 := "5c3526"
const CHEEK := "f6a48c" # 엉덩이
const WEED := "1f3b2c" # 김


static func has(id: String) -> bool:
	return HATS.has(id)


# ---------- 받기 (순수 계산) ----------
# 차례로 주는 것 가운데 아직 없는 첫 번째 [종류, id]. 다 모았으면 []
static func next_of(hats: Array, poses: Array) -> Array:
	var list: Array = ORDER.duplicate()
	for id in HATS:
		if HATS[id].has("award"):
			list.append(["hat", id])
	for e in list:
		if not (hats if e[0] == "hat" else poses).has(e[1]):
			return e
	return []


# 매치 하나를 끝낸 선물 [종류, id]: 이번에 1등한 상 (awards, 앞이 먼저) 에 묶인 모자를 아직 안 받았으면 그것, 아니면 다음 차례. 다 모았으면 []
static func gift(awards: Array, hats: Array, poses: Array) -> Array:
	for a in awards:
		for id in HATS:
			if HATS[id].get("award", "") == a and not hats.has(id):
				return ["hat", id]
	return next_of(hats, poses)


# 도장판의 받는 법 한 줄
static func how_of(kind: String, id: String, hats: Array, poses: Array) -> String:
	var how := str((HATS if kind == "hat" else POSES)[id].how)
	return how if how != "" else NEXT_HOW if next_of(hats, poses) == [kind, id] else LATER_HOW


static func name_of(kind: String, id: String) -> String:
	return str((HATS if kind == "hat" else POSES)[id].name)


# "tank+cone" → ["tank", "cone"]
static func split(look: String) -> PackedStringArray:
	var i := look.find("+")
	return PackedStringArray([look, ""]) if i < 0 else PackedStringArray([look.left(i), look.substr(i + 1)])


# 몸 모양 이름. 모르는 모자·새 몸이 아닌 캐릭터면 캐릭터만
static func look(ch: String, hat) -> String:
	return ch + "+" + str(hat) if hat is String and HATS.has(hat) and SEAT.has(ch) else ch


# 몸 표 + 모자 조각. refs.hat = {root 노드, parts: [{node, tag, p}]} (움직임은 body.gd _hat_motion)
static func wear(base: Dictionary, ch: String, id: String) -> Dictionary:
	var t := {"nodes": base.nodes.duplicate(), "mats": base.mats, "refs": base.refs.duplicate(), "meshes": base.meshes.duplicate()}
	var S: Dictionary = SEAT[ch]
	var under: int = t.refs.get("cap", t.refs.neck).node # 안전모·신문지 모자는 맞으면 떠오르니 그 위에 얹음
	var at := Transform3D(Basis(), (t.refs.hat_at as Vector3) + Vector3(0, 0, S.z))
	if t.refs.has("cap"):
		var c: Dictionary = t.nodes[under]
		at = Transform3D(Basis(Quaternion(c.q[0], c.q[1], c.q[2], c.q[3])), Vector3(c.p[0], c.p[1], c.p[2])).affine_inverse() * at
	var root := _node(t, under, at, null)
	var parts := []
	for e in parts_of(id, S):
		parts.append({"node": _node(t, root, Transform3D(Basis(), e.p), e.kit), "tag": e.tag, "p": e.p})
	t.refs.hat = {"root": {"node": root}, "parts": parts, "id": id}
	return t


static func _node(t: Dictionary, parent: int, at: Transform3D, kit) -> int:
	var q := at.basis.get_rotation_quaternion()
	var e := {"p": [at.origin.x, at.origin.y, at.origin.z], "q": [q.x, q.y, q.z, q.w], "s": [1.0, 1.0, 1.0], "parent": parent}
	if kit != null:
		e.geo = t.meshes.size()
		e.mat = 0
		t.meshes.append(kit.mesh())
	t.nodes.append(e)
	return t.nodes.size() - 1


# 모자 하나의 조각 [{kit, tag, p}]: tag 는 움직임 — "" 붙박이 · sway 몸보다 늦게 기욺 · coil 늘고 줆 · top 용수철 끝 · flap 떨어지면 뒤집힘 · puff 부풀었다 꺼짐
static func parts_of(id: String, S: Dictionary) -> Array:
	var o := []
	match id:
		"rail": _rail(o, S)
		"bowl": _bowl(o, S)
		"fart": _fart(o, S)
		"stomp": _stomp(o, S)
		"squash": _squash(o, S)
		"selfie": _selfie(o, S)
		"flown": _flown(o, S)
		"throw": _throw(o, S)
		"cone": _cone(o, S)
		"gimbap": _gimbap(o, S)
	return o


static func _put(o: Array, kit, tag := "", p := Vector3.ZERO) -> void:
	o.append({"kit": kit, "tag": tag, "p": p})


static func _kit():
	return Cast.Kit.new()


# 머리에 딱 붙는 빵모자: 위에 얹는 물건이 머리에서 뜨지 않게
static func _beanie(k, S: Dictionary, col: String, rim: String) -> void:
	k.lathe([[-0.05, S.r + 0.045], [S.rise * 0.5 + 0.02, S.r + 0.025], [S.rise + 0.045, S.r * 0.55]], col, 10, 2)
	k.lathe([[-0.06, S.r + 0.03], [-0.03, S.r + 0.075], [0.015, S.r + 0.03]], rim, 10, 0)


# 납작한 판 (종이): 점들을 d 만큼 두껍게
static func _plate(k, pts: Array, d: Vector3, col: String) -> void:
	var a := PackedVector3Array()
	var b := PackedVector3Array()
	for q in pts:
		a.append(q - d * 0.5)
		b.append(q + d * 0.5)
	k.rings([a, b], col)


# 점 그림 글자를 면에 띠로 (먹선 없음): at 왼쪽 위 · u 오른쪽 한 칸 · v 아래 한 칸 · out 면이 보는 쪽
static func _pix(k, rows: Array, at: Vector3, u: Vector3, v: Vector3, col: String, out: Vector3) -> void:
	for r in rows.size():
		var line: String = rows[r]
		var run := -1
		for j in line.length() + 1:
			var on := j < line.length() and line[j] == "#"
			if on and run < 0:
				run = j
			elif not on and run >= 0:
				var a: Vector3 = at + v * r + u * run
				var b: Vector3 = at + v * r + u * j
				k.strip([a, b], [a + v, b + v], col, out)
				run = -1


# 철망 왕관: 뜯어낸 옥상 난간을 둥글게 말아 씀. 기둥 끝은 뾰족, 한쪽은 휘어 벌어지고 앞에 '위험' 딱지
static func _rail(o: Array, S: Dictionary) -> void:
	var k = _kit()
	var r0: float = S.r + 0.055
	var r1: float = r0 * 1.42
	var h := 0.36
	var n := 7
	var at := func(i: float, u: float) -> Vector3:
		var a: float = TAU * (i + 0.5) / n + PI
		var bent := 1.0 + (0.3 * u if absf(fposmod(i, n) - 5.0) < 0.6 else 0.0) # 한 기둥은 바깥으로 휨
		var r: float = lerpf(r0, r1, u) * bent
		return Vector3(cos(a) * r, sin(a) * r, -0.03 + h * u)
	for e in [[0.0, 0.034], [0.86, 0.026]]:
		var path := []
		var rad := []
		for i in n + 1:
			path.append(at.call(float(i), e[0]))
			rad.append(e[1])
		k.tube(path, rad, STEEL if e[0] > 0.0 else "tin2", 4, 0)
	for i in n:
		var a: Vector3 = at.call(float(i), 0.0)
		var b: Vector3 = at.call(float(i), 0.92)
		var c: Vector3 = at.call(float(i), 1.36 if i % 2 == 0 else 1.2)
		k.tube([a, b, c], [0.032, 0.03, 0.006], "yellow" if i % 2 == 0 else "ink", 5, 3)
		for q in [[0.02, 0.84], [0.84, 0.02]]: # 마름모 철망
			var p0: Vector3 = at.call(float(i), q[0])
			var p1: Vector3 = at.call(float(i) + 1.0, q[1])
			k.tube([p0, p0.lerp(p1, 0.5) * Vector3(1.05, 1.05, 1.0), p1], [0.014, 0.014, 0.014], STEEL, 3, 0)
	k.at(Vector3(r0 + 0.115, 0.02, 0.1), Vector3(9, -16, 0)) # 앞 딱지 (비스듬히 달랑)
	k.box(Vector3.ZERO, Vector3(0.03, 0.27, 0.19), "ink")
	k.box(Vector3(0.012, 0, 0), Vector3(0.03, 0.235, 0.155), "yellow")
	for z in [[0.055, -0.012, 0.022, 0.015], [-0.03, -0.056, 0.014, 0.014]]: # 느낌표
		k.strip([Vector3(0.03, -z[2], z[0]), Vector3(0.03, z[2], z[0])], [Vector3(0.03, -z[3], z[1]), Vector3(0.03, z[3], z[1])], "ink", Vector3(1, 0, 0))
	_put(o, k)


# 볼링핀 모자: 빵모자 위에 큰 핀. 핀이 곧 맞을 것을 아는 얼굴
static func _bowl(o: Array, S: Dictionary) -> void:
	var b = _kit()
	_beanie(b, S, "red", "yellow")
	_put(o, b)
	var k = _kit()
	var prof := []
	for q in [[0.0, 0.12], [0.035, 0.16], [0.17, 0.215], [0.3, 0.185], [0.43, 0.1], [0.49, 0.085], [0.57, 0.12], [0.64, 0.115], [0.69, 0.06]]:
		prof.append([q[0] * 1.06, q[1]])
	k.lathe(prof, "white", 10)
	for z in [[0.452, 0.484], [0.51, 0.542]]:
		k.lathe([[z[0], 0.108], [z[1], 0.108]], "red", 10, 0)
	for s in [-1.0, 1.0]:
		k.ball(Vector3(0.18, s * 0.075, 0.26 + 0.012 * s), Vector3(0.05, 0.062, 0.075 + 0.008 * s), "white", 8, 2)
		k.ball(Vector3(0.222, s * 0.068, 0.248), Vector3(0.02, 0.026, 0.03), "ink", 6, 1)
	k.ball(Vector3(0.21, 0.0, 0.13), Vector3(0.022, 0.05, 0.042), "ink", 8, 1) # 헉
	_put(o, k, "sway", Vector3(0, 0, S.rise + 0.02))


# 뿡뿡 방석: 머리에 철퍼덕 걸친 분홍 고무 방석. 앞으로 숙여 '뿡' 이 보이고 뒤로 주둥이
static func _fart(o: Array, S: Dictionary) -> void:
	var k = _kit()
	var R: float = S.r + 0.2
	var top: float = S.rise + 0.075
	k.at(Vector3(-0.02, 0, 0.02), Vector3(0, 15, 0))
	k.lathe([[-0.075, R * 0.72], [-0.06, R * 0.93], [0.0, R], [top * 0.62, R * 0.86], [top, R * 0.5], [top + 0.015, R * 0.2]], CUSHION, 14)
	k.lathe([[-0.02, R + 0.005], [0.0, R + 0.035], [0.02, R + 0.005]], "red", 14, 0) # 테두리 솔기
	_put(o, k)
	var g = _kit() # 앞면 글: 방석 앞 비탈에
	var slope := Vector3(R * 0.36, 0, -top * 0.38).normalized()
	g.at(Vector3(-0.02, 0, 0.02), Vector3(0, 15, 0))
	var c := Vector3(R * 0.68, 0, top * 0.84)
	var out := Vector3(-slope.z, 0, slope.x)
	const PUNG := ["#..#.#..#", "####.####", "#..#.#..#", "####.####", ".........", "#########", "....#....", "...###...", "..#...#..", "...###..."]
	_pix(g, PUNG, c - Vector3(0, 0.153, 0) - slope * 0.14 + out * 0.03, Vector3(0, 0.034, 0), slope * 0.026, "white", out)
	_put(o, g)
	var n = _kit() # 주둥이: 비스듬히 뒤로 뻗어 끝이 나팔 (앞에서도 뒤에서도 보임)
	n.at(Vector3.ZERO, Vector3(0, 0, 58))
	n.tube([Vector3(0.1, 0, -0.02), Vector3(-0.09, 0.015, 0.03), Vector3(-0.21, 0.03, 0.11)], [0.12, 0.07, 0.06], CUSHION, 7, 0)
	n.tube([Vector3(-0.2, 0.029, 0.1), Vector3(-0.32, 0.035, 0.205)], [0.066, 0.15], PLASTIC, 9, 1)
	n.tube([Vector3(-0.31, 0.034, 0.197), Vector3(-0.312, 0.0345, 0.199)], [0.092, 0.088], "ink", 9, 2)
	_put(o, n, "puff", Vector3(-R * 0.5, R * 0.78, 0.1))


# 스프링 모자: 뛸 때마다 출렁이는 노란 용수철 끝에 줄무늬 팬티 입은 엉덩이
const COIL := 0.3 # 용수철 길이


static func _stomp(o: Array, S: Dictionary) -> void:
	var b = _kit()
	_beanie(b, S, "blue", "yellow")
	_put(o, b)
	var c = _kit()
	var path := []
	var rad := []
	for j in 22:
		var a := TAU * j / 6.0
		path.append(Vector3(cos(a) * 0.115, sin(a) * 0.115, COIL * j / 21.0))
		rad.append(0.029)
	c.tube(path, rad, "yellow", 5, 3)
	var base := Vector3(0, 0, S.rise + 0.045)
	_put(o, c, "coil", base)
	var t = _kit()
	t.lathe([[-0.03, 0.14], [0.03, 0.14]], "red", 8)
	for s in [-1.0, 1.0]:
		var ck := Vector3(0.0, s * 0.135, 0.19)
		t.home()
		t.ball(ck, Vector3(0.175, 0.165, 0.19), CHEEK, 10, 4)
	t.home()
	t.ball(Vector3(0, 0, 0.17), Vector3(0.122, 0.012, 0.165), "ink", 8, 3) # 가운데 골
	t.lathe([[0.27, 0.165, 0.285], [0.31, 0.19, 0.305], [0.4, 0.155, 0.235], [0.47, 0.14, 0.21]], "sky", 12, 0) # 내려간 바지 허리
	t.lathe([[0.45, 0.155, 0.225], [0.51, 0.155, 0.225]], "white", 12)
	t.lathe([[0.265, 0.17, 0.29], [0.285, 0.2, 0.318], [0.315, 0.193, 0.308]], "white", 12, 0) # 접힌 단
	for a in [42.0, -42.0]: # 넘어진 자리에 반창고
		t.at(Vector3(0.168, -0.15, 0.16), Vector3(a, 18, -8))
		t.box(Vector3.ZERO, Vector3(0.02, 0.15, 0.042), PLASTIC)
	_put(o, t, "top", base + Vector3(0, 0, COIL))


# 납작한 중절모: 블록에 깔려 아코디언이 된 모자 + 반창고
static func _squash(o: Array, S: Dictionary) -> void:
	var k = _kit()
	var r: float = S.r
	var h: float = maxf(0.2, S.rise + 0.07)
	k.at(Vector3(-0.01, 0, 0.0), Vector3(-9, 5, 0))
	k.lathe([[-0.03, r + 0.17, r + 0.2], [-0.005, r + 0.235, r + 0.27], [0.025, r + 0.17, r + 0.2]], FELT, 13)
	k.lathe([[0.0, r + 0.04], [0.035, r + 0.055], [0.075, r + 0.05]], "red", 12, 0)
	k.lathe([[0.06, r + 0.035], [h * 0.42, r + 0.12], [h * 0.55, r + 0.01], [h * 0.75, r + 0.1], [h * 0.88, r + 0.0], [h * 1.05, r + 0.06], [h * 1.1, r - 0.02], [h * 1.02, r * 0.4]], FELT, 12, 2)
	for a in [35.0, -40.0]: # 십자 반창고 (앞 왼쪽)
		k.at(Vector3(r + 0.115, 0.13, h * 0.62), Vector3(a, -8, 26))
		k.box(Vector3.ZERO, Vector3(0.025, 0.2, 0.06), PLASTIC, 1.0)
	k.at(Vector3(-0.08, -0.07, h * 1.03), Vector3(-9, 5, 30)) # 꼭대기에 박힌 블록 조각
	k.box(Vector3(0, 0, 0.06), Vector3(0.17, 0.17, 0.15), "sky", 0.94)
	_put(o, k)


# 바나나 껍질: 꼭지를 위로 머리에 철퍼덕. 네 갈래가 늘어지고 떨어질 땐 위로 뒤집힘
static func _selfie(o: Array, S: Dictionary) -> void:
	var top: float = S.rise + 0.035
	var r: float = S.r
	var hinge := r * PEEL_HINGE
	for i in 4: # 껍질 넷은 저마다 정수리 옆을 축으로 뒤집힘
		var a: float = 45.0 + 90.0 * i + [6.0, -8.0, 4.0, 0.0][i]
		var L: float = [1.0, 1.12, 0.96, 1.08][i]
		var path := [Vector3(0.0, 0, 0.0), Vector3(r * 0.62, 0, 0.005), Vector3(r + 0.07, 0, -top * 0.75), Vector3(r + 0.16 * L, 0, -top - 0.13 * L), Vector3(r + 0.29 * L, 0, -top - 0.16 * L), Vector3(r + 0.37 * L, 0, -top - 0.09 * L)].map(func(q): return q - Vector3(hinge, 0, 0))
		var f = _kit()
		f.at(Vector3.ZERO, Vector3(0, 0, a))
		f.tube(path, [[0.05, 0.1], [0.042, 0.19], [0.038, 0.2], [0.034, 0.165], [0.028, 0.09], [0.016, 0.022]], PEEL, 6, 3, 0.0)
		f.at(Vector3(0, 0, -0.022), Vector3(0, 0, a)) # 안쪽 (허연 면)
		f.tube(path.slice(2, 5), [[0.03, 0.15], [0.03, 0.125], [0.02, 0.06]], PEEL_IN, 6, 3, 0.0)
		f.at(Vector3.ZERO, Vector3(0, 0, a))
		f.ball(path[5], Vector3(0.035, 0.035, 0.03), SPOT, 5, 1)
		f.ball(path[2] + Vector3(0.03, 0.06 - 0.04 * i, 0.035), Vector3(0.02, 0.035, 0.03), SPOT, 5, 1) # 갈색 점
		_put(o, f, "flap", Vector3(cos(deg_to_rad(a)) * hinge, sin(deg_to_rad(a)) * hinge, top))
	var k = _kit()
	k.tube([Vector3(0, 0, -0.03), Vector3(0.0, 0, 0.07), Vector3(-0.03, 0.01, 0.17), Vector3(-0.1, 0.03, 0.28)], [0.17, 0.1, 0.05, 0.045], PEEL, 7, 0)
	k.tube([Vector3(-0.09, 0.028, 0.265), Vector3(-0.115, 0.035, 0.3)], [0.055, 0.052], SPOT, 7)
	_put(o, k, "", Vector3(0, 0, top))


# 종이비행기: 0점 시험지로 접은 큰 종이비행기가 뒤에서 날아와 정수리에 박힘
static func _flown(o: Array, S: Dictionary) -> void:
	var k = _kit()
	k.at(Vector3(0.1, 0, S.rise - 0.05), Vector3(0, 40, 0)) # 코가 정수리에 박혀 꼬리가 뒤로 번쩍
	var th := Vector3(0, 0, 0.022)
	var tail := Vector3(-0.92, 0.0, 0.0)
	_plate(k, [Vector3.ZERO, tail, Vector3(-0.88, 0.0, -0.2)], Vector3(0, 0.03, 0), "white") # 아래로 접힌 몸통
	for s in [-1.0, 1.0]:
		var ins := Vector3(-0.92, s * 0.03, 0.01)
		var tip := Vector3(-0.96, s * 0.5, 0.14)
		_plate(k, [Vector3.ZERO, ins, tip], th, "white")
		var up: Vector3 = (ins.cross(tip) * -s).normalized()
		for q in [1.0, -1.0]: # 위아래 면: 공책 줄 + 빨간 0점
			for j in 3:
				var u: float = 0.3 + 0.12 * j if j < 2 else 0.94
				var w := Vector3(-0.014, 0, 0)
				k.strip([ins * u + up * 0.015 * q, tip * u + up * 0.015 * q], [ins * u + up * 0.015 * q + w, tip * u + up * 0.015 * q + w], "sky", up * q)
		var v := (tip - ins).normalized() # 날개 폭 방향 (몸통 → 끝)
		const ZERO := [".###.", "#...#", "#...#", "#...#", "#...#", ".###.", ".....", "#####", ".....", "#####"] # 빵점 + 밑줄 두 번
		var face := 1.0 if s < 0.0 else -1.0 # 앞에서 보이는 윗면 · 뒤에서 보이는 아랫면
		_pix(k, ZERO, ins * 0.6 + (tip - ins) * 0.46 + up * 0.02 * face + Vector3(-0.16, 0, 0), -v * 0.036, Vector3(0.032, 0, 0), "red", up * face)
	_put(o, k, "sway")


# 풍선 다발 머리띠: 크기가 저마다인 풍선 여섯이 머리를 잡아당김
static func _throw(o: Array, S: Dictionary) -> void:
	var b = _kit()
	b.lathe([[-0.045, S.r + 0.05], [0.0, S.r + 0.065], [0.05, S.r + 0.035]], "red", 11, 0)
	var arch := []
	var ar := []
	for i in 7: # 정수리로 넘어가는 띠
		var a := PI * i / 6.0
		arch.append(Vector3(0, cos(a) * (S.r + 0.05), sin(a) * (S.rise + 0.05)))
		ar.append([0.045, 0.028])
	b.tube(arch, ar, "red", 4, 0)
	_put(o, b)
	var k = _kit()
	const B := [[-0.02, 0.22, 0.42, 0.165, "yellow"], [0.1, -0.2, 0.46, 0.175, "red"], [-0.2, -0.04, 0.5, 0.16, "green"], [0.16, 0.06, 0.66, 0.16, "sky"], [-0.1, 0.17, 0.74, 0.17, "pink"], [-0.06, -0.17, 0.8, 0.155, "orange"]]
	for e in B:
		var c := Vector3(e[0], e[1], e[2])
		var r: float = e[3]
		k.tube([Vector3.ZERO, c - Vector3(0, 0, r)], [0.011, 0.011], "ink", 3, 0)
		k.ball(c, Vector3(r, r, r * 1.16), e[4], 8, 3)
		k.tube([c - Vector3(0, 0, r * 1.16 + 0.035), c - Vector3(0, 0, r * 1.05)], [0.036, 0.012], e[4], 5, 1)
		k.ball(c + Vector3(r * 0.62, r * 0.35, r * 0.62), Vector3(0.028, 0.03, 0.045), "white", 5, 1)
	_put(o, k, "sway", Vector3(0, 0, S.rise + 0.05))


# 안전 고깔: 공사장에서 주워 쓴 주황 콘. 끝이 꺾이고 한 번 밟힌 자국
static func _cone(o: Array, S: Dictionary) -> void:
	var k = _kit()
	var w: float = S.r + 0.115
	k.at(Vector3(0, 0, 0), Vector3(-6, -7, 8))
	var c: float = w * 0.62
	k.slab([[-w, -c], [-c, -w], [c, -w], [w, -c], [w, c], [c, w], [-c, w], [-w, c]], -0.05, 0.015, "c9601a")
	var r0: float = S.r + 0.02
	var ax := [Vector3(0, 0, 0.0), Vector3(0, 0, 0.2), Vector3(0.005, 0, 0.36), Vector3(-0.01, 0.01, 0.52), Vector3(-0.075, 0.03, 0.66), Vector3(-0.16, 0.05, 0.71)]
	var rr := [r0, r0 * 0.76, r0 * 0.57, r0 * 0.38, 0.062, 0.044]
	k.tube(ax, rr, "orange", 11, 2)
	for e in [[0.13, 0.25], [0.35, 0.45]]:
		var g := func(z: float) -> float: return lerpf(r0, r0 * 0.38, z / 0.52) + 0.014
		k.lathe([[e[0], g.call(e[0])], [e[1], g.call(e[1])]], "white", 11, 0)
	_put(o, k)


# 김밥 머리띠: 생쥐 귀 자리에 큰 김밥 두 알
static func _gimbap(o: Array, S: Dictionary) -> void:
	var b = _kit()
	var arch := []
	var ar := []
	for i in 9:
		var a := lerpf(-0.18, PI + 0.18, i / 8.0)
		arch.append(Vector3(0, cos(a) * (S.r + 0.045), sin(a) * (S.rise + 0.05) + 0.005))
		ar.append([0.05, 0.03])
	b.tube(arch, ar, "pink", 5, 3)
	_put(o, b)
	for s in [-1.0, 1.0]:
		var k = _kit()
		k.at(Vector3(0, s * 0.03, 0.17), Vector3(0, 90, 0))
		k.lathe([[-0.07, 0.205], [-0.05, 0.225], [0.05, 0.225], [0.07, 0.205]], WEED, 12, 0)
		for f in [-1.0, 1.0]: # 앞뒤 단면: 밥 + 속 다섯
			k.at(Vector3(f * 0.062, s * 0.03, 0.17), Vector3(0, 90.0 * f, 0))
			k.lathe([[0.0, 0.2], [0.03, 0.175]], "fffaf0", 10, 2)
			for q in [[0.0, 0.0, 0.062, "yellow"], [0.092, 0.05, 0.05, "orange"], [-0.05, 0.1, 0.05, "leaf"], [-0.1, -0.03, 0.05, "pink"], [0.045, -0.1, 0.052, "wood"]]:
				k.box(Vector3(q[0] * f, q[1], 0.028), Vector3(q[2] * 1.7, q[2] * 1.5, 0.03), q[3], 0.9)
		_put(o, k, "sway", Vector3(0.0, s * (S.r * 0.72 + 0.03), S.rise * 0.72 + 0.05))


# ---------- 종이왕관 (지난 매치 우승자): 몸에 굽지 않고 따로 메시 하나. 먹선은 뒤집힌 껍질을 같은 메시에 넣어 그리기 한 번 ----------
const CROWN_INK := 0.017 # 껍질 두께 (몸 단위)
static var _crowns := {}


static func crown_z(ch: String) -> float:
	return (Cast.table(ch).refs.hat_at as Vector3).z + float(SEAT[ch].z)


static func crown_material() -> ShaderMaterial:
	return load("res://shaders/g3.gd").toon_material(Color.WHITE, {"vertex_color": true, "outline": false})


static func crown_mesh(ch: String) -> ArrayMesh:
	if not _crowns.has(ch):
		var k = _kit()
		var r: float = SEAT[ch].r + 0.05
		var n := 16
		var rows := [[], [], [], []] # 바깥 아래·위, 안 위·아래
		for i in n:
			var a := TAU * i / n
			var h := 0.36 if i % 4 == 0 else 0.13 if i % 4 == 2 else 0.235
			if i == 4:
				h = 0.27 # 하나는 접힘
			for j in 4:
				var up: bool = j == 1 or j == 2
				var q: float = (r + (0.075 if up else 0.0)) - (0.028 if j > 1 else 0.0)
				rows[j].append(Vector3(cos(a) * q, sin(a) * q, h if up else -0.05))
		k.at(Vector3(0, 0, 0.02), Vector3(-7, -5, 0))
		k.rings([PackedVector3Array(rows[0]), PackedVector3Array(rows[1]), PackedVector3Array(rows[2]), PackedVector3Array(rows[3]), PackedVector3Array(rows[0])], "yellow", 0)
		for i in 4: # 크레용 보석
			var a := TAU * (i * 4) / n
			var d := Vector3(cos(a), sin(a), 0)
			k.ball(d * (r + 0.045) + Vector3(0, 0, 0.14), Vector3(0.022 + 0.035 * absf(d.y), 0.022 + 0.035 * absf(d.x), 0.058), ["red", "sky", "green", "pink"][i], 6, 1)
		_hull(k)
		_crowns[ch] = k.mesh()
	return _crowns[ch]


# 뒤집힌 껍질: 정점을 법선 쪽으로 밀고 면을 뒤집어 먹색으로
static func _hull(k) -> void:
	var n: int = k.vs.size()
	for i in n:
		k.vs.append(k.vs[i] + k.ns[i] * CROWN_INK)
		k.ns.append(-k.ns[i])
		k.cs.append(PR.INK)
		k.us.append(Vector2.ZERO)
	var m: int = k.ix.size()
	for i in range(0, m, 3):
		k.ix.append_array([k.ix[i] + n, k.ix[i + 2] + n, k.ix[i + 1] + n])


# 우승 트로피 (승리 자세 kiss): 손잡이를 쥔 손이 원점, 위 +z
static var _cup: ArrayMesh = null


static func cup_mesh() -> ArrayMesh:
	if _cup == null:
		var t := Cast.Kit.new()
		t.lathe([[-0.09, 0.1], [-0.06, 0.045], [0.07, 0.036], [0.1, 0.075], [0.17, 0.15], [0.33, 0.175], [0.36, 0.185], [0.36, 0.15], [0.24, 0.1]], "yellow", 10, 1) # 잔 (속이 파임)
		t.lathe([[-0.17, 0.125], [-0.09, 0.115]], "ink", 8)
		for s in [-1.0, 1.0]: # 귀 손잡이
			t.tube([Vector3(0, s * 0.165, 0.32), Vector3(0, s * 0.27, 0.3), Vector3(0, s * 0.255, 0.19), Vector3(0, s * 0.13, 0.15)], [0.022, 0.022, 0.022, 0.022], "yellow", 5, 1)
		_cup = t.mesh()
	return _cup
