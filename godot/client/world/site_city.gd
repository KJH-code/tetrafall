# 공사장 맵의 배경 (W2): 짓다 만 뼈대 건물·타워크레인·구름·흙바닥·펌프카를 메시 하나로 (그리기 = 면 1 + 먹선 1). 우리 층 아래 뼈대도 여기.
# 모양 묶음은 옥상과 같은 roof_city.gd Parts (게임 좌표, z 위). 수치·색 world/site_config.gd CITY. 난수 씨앗이 정해져 있어 늘 같은 동네
extends RefCounted

const Co := preload("res://core/coords.gd")
const City := preload("res://world/roof_city.gd")
const SC := preload("res://world/site_config.gd")
const UP := Vector3(0, 0, 1)


static func tone(t: float) -> Color: # 0 = 가까운 회보라 ~ 1 = 먼 하늘빛
	var a: Array = SC.CITY.tones
	var f := clampf(t, 0.0, 1.0) * (a.size() - 1)
	var i := mini(int(f), a.size() - 2)
	return Co.color(a[i]).lerp(Co.color(a[i + 1]), f - i)


# 가운데 = 판 가운데 (0, 0), z 0 = 판 바닥. half = 판 반쪽 (칸)
static func build(half: float, low := false) -> City.Parts:
	var p := City.Parts.new()
	for f: Callable in steps(p, half, low):
		f.call()
	return p


# 나눠 짓기 (City.Steps): 차례로 다 부르면 p 가 동네. 난수를 이어 쓰니 순서를 바꾸지 않음
static func steps(p: City.Parts, half: float, low := false) -> Array:
	var K: Dictionary = SC.CITY
	var r := RandomNumberGenerator.new()
	r.seed = int(K.seed)
	var base := -float(K.depth)
	var out := [func(): _ground(p, r, half, base), func(): _own_frame(p, r, half, base)]
	for kind in ["far", "mid", "near"]:
		for i in int(K[kind][2]):
			out.append(func(): _block(p, r, half, base, kind, i, low))
	for q in K.cranes:
		out.append(func(): crane(p, crane_at(half, q), base, float(q[2]), deg_to_rad(q[3]), float(q[4]), Co.color(K.crane_col[int(q[5])]), float(q[6])))
	for q in K.clouds:
		out.append(func(): _cloud(p, r, deg_to_rad(q[0]), float(q[1]), float(q[2]), float(q[3])))
	out.append(func(): _pump(p, half, base))
	return out


# 줄 (far·mid·near) 의 i 번째 건물
static func _block(p: City.Parts, r: RandomNumberGenerator, half: float, base: float, kind: String, i: int, low: bool) -> void:
	var R: Array = SC.CITY[kind]
	var a: float = TAU * (i + 0.5 + r.randf_range(-0.22, 0.22)) / int(R[2])
	var dist: float = half + float(R[0]) + r.randf() * float(R[1])
	var sx := r.randf_range(R[4][0], R[4][1])
	var sy := r.randf_range(R[4][0], R[4][1])
	var top := r.randf_range(R[3][0], R[3][1])
	var d := Vector2(cos(a), sin(a))
	var c := d * dist / maxf(absf(d.x), absf(d.y)) + Vector2(signf(d.x) * sx, signf(d.y) * sy) * 0.3
	if kind != "far" and _near_crane(half, c, maxf(sx, sy) * 0.5):
		return
	var k := tone(float(R[5]) + r.randf_range(-0.06, 0.1))
	if kind != "far":
		frame(p, r, Vector3(c.x, c.y, base), sx, sy, top, k, low or kind == "mid")
		return
	# 먼 줄은 하늘빛 덩어리 (다 지은 건물)
	p.box(Vector3(c.x, c.y, (top + base) / 2.0), Vector3(sx, sy, top - base), k, Basis(), ["-z"], k.lightened(0.2))
	var on_x := absf(c.x) > absf(c.y)
	var o := Vector3(-signf(c.x) * (sx / 2.0 + 0.03), 0, 0) if on_x else Vector3(0, -signf(c.y) * (sy / 2.0 + 0.03), 0)
	var z := top - 2.2
	while z > -4.0: # 층 줄
		p.plate(Vector3(c.x, c.y, z) + o, (Vector3(0, sy, 0) if on_x else Vector3(sx, 0, 0)) * 0.42, UP * 0.32, o.normalized(), k.darkened(0.13))
		z -= 2.6


static func crane_at(half: float, q: Array) -> Vector2: # 판 끝에서 잰 자리 → 판 가운데 기준
	return Vector2(q[0] + signf(q[0]) * half, q[1] + signf(q[1]) * half)


static func _near_crane(half: float, c: Vector2, r: float) -> bool:
	for q in SC.CITY.cranes:
		if c.distance_to(crane_at(half, q)) < r + 2.0:
			return true
	return false


# 짓다 만 건물: 층판 + 기둥만 있고 벽이 없어 하늘이 비침. 꼭대기엔 철근이 삐죽, 몇 층은 주황 안전망. c = 땅 가운데
static func frame(p: City.Parts, r: RandomNumberGenerator, c: Vector3, sx: float, sy: float, top: float, k: Color, simple := false) -> void:
	var K: Dictionary = SC.CITY
	var fh := float(K.floor_h)
	var n := maxi(2, int(round((top - c.z) / fh)))
	fh = (top - c.z) / n
	var sl := float(K.slab)
	var cw := float(K.col)
	var kd := k.darkened(0.16)
	var hx := sx / 2.0 - cw * 0.8
	var hy := sy / 2.0 - cw * 0.8
	var cols := [Vector2(-hx, -hy), Vector2(hx, -hy), Vector2(-hx, hy), Vector2(hx, hy)]
	if not simple:
		cols.append_array([Vector2(0, -hy), Vector2(0, hy), Vector2(-hx, 0), Vector2(hx, 0)])
	var from := maxi(0, n - (3 if simple else 4)) # 아래층은 통째 (거리 쪽은 안 보임)
	if from > 0:
		p.box(c + UP * from * fh * 0.5, Vector3(sx - 0.8, sy - 0.8, from * fh), kd, Basis(), ["-z"])
	for i in range(from, n):
		var z := c.z + i * fh
		p.box(Vector3(c.x, c.y, z + fh - sl / 2.0), Vector3(sx, sy, sl), k, Basis(), [], k.lightened(0.16))
		for q in cols:
			p.box(Vector3(c.x + q.x, c.y + q.y, z + (fh - sl) / 2.0), Vector3(cw, cw, fh - sl), kd, Basis(), ["-z", "+z"])
		if r.randf() < float(K.net_p): # 한 면을 두른 안전망
			var s := 1.0 if r.randf() < 0.5 else -1.0
			var on_x := absf(c.x) > absf(c.y)
			var out := Vector3(-signf(c.x), 0, 0) if on_x else Vector3(0, -signf(c.y), 0)
			var half := (sx if on_x else sy) / 2.0 + 0.05
			var along := Vector3(0, 1, 0) if on_x else Vector3(1, 0, 0)
			var w := (sy if on_x else sx) * 0.5
			p.plate(Vector3(c.x, c.y, z + (fh - sl) / 2.0) + out * half + along * w * 0.5 * s, along * w * 0.48, UP * (fh - sl) * 0.42, out, Co.color(K.net).lerp(k, 0.25))
	# 승강기 자리 (한 층 더 높은 통)
	p.box(Vector3(c.x + sx * 0.12, c.y + sy * 0.1, (c.z + from * fh + top + fh * 0.7) / 2.0), Vector3(sx * 0.3, sy * 0.3, top + fh * 0.7 - c.z - from * fh), kd.darkened(0.08), Basis(), ["-z"], k)
	for q in cols: # 다음 층 기둥 밑동과 철근
		p.box(Vector3(c.x + q.x, c.y + q.y, top + 0.3), Vector3(cw, cw, 0.6), kd, Basis(), ["-z"])
		for j in (1 if simple else 2):
			var o := Vector3((j - 0.5) * 0.26, (0.5 - j) * 0.16, 0)
			var a := Vector3(c.x + q.x, c.y + q.y, top + 0.6) + o
			p.tube(a, a + Vector3(o.x * 0.5, o.y * 0.5, float(K.rebar) * (0.75 + 0.25 * j)), 0.045, 0.045, 3, Co.color(K.rust), false)


# 타워크레인: c 자리, base 땅, top 팔 높이, a 팔 방향, ln 팔 길이. 팔 끝 쪽 갈고리에 철골 묶음
static func crane(p: City.Parts, c: Vector2, base: float, top: float, a: float, ln: float, k: Color, s := 1.0) -> void:
	var ink := Co.color(SC.CITY.wire)
	var o := Vector3(c.x, c.y, 0)
	var rot := Basis(UP, a)
	var u := rot * Vector3(1, 0, 0)
	var v := rot * Vector3(0, 1, 0)
	var w := 0.55 * s # 기둥 반폭
	var m := 0.075 * s # 살 반폭
	# 기둥: 네 모서리 대 + 가로 테 + 앞뒤 지그재그 (속이 비쳐 보임)
	for q in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		p.box(o + (u * q.x + v * q.y) * w + UP * (top + base) / 2.0, Vector3(m * 2.4, m * 2.4, top - base), k, rot, ["-z", "+z"])
	var step := w * 3.0
	var from := maxf(base, -5.0) # 아래는 안 보임
	for i in int((top - from) / step):
		var z0 := from + i * step
		for f in [[u, v], [v, -u], [-u, -v], [-v, u]]:
			var sd := 1.0 if i % 2 else -1.0
			var x0: Vector3 = o + f[1] * w + f[0] * w * sd + UP * z0
			var x1: Vector3 = o + f[1] * w - f[0] * w * sd + UP * (z0 + step)
			_bar(p, x0, x1, m, k.darkened(0.12))
	var t := o + UP * top
	p.box(t + UP * 0.25, Vector3(w * 2.6, w * 2.6, 0.5), k.darkened(0.2), rot)
	p.box(t + v * w * 1.7 + UP * -0.7, Vector3(1.3, 1.1, 1.5) * s, Co.color(SC.CITY.cloud), rot, [], k) # 운전석
	p.plate(t + v * w * 1.7 + u * (0.65 * s + 0.01) + UP * -0.5, v * 0.42 * s, UP * 0.42 * s, u, ink)
	# 팔: 아래 두 대 + 위 한 대 + 살
	var h := 1.15 * s
	var hw := 0.5 * s
	var z := UP * 0.7
	var back := -ln * 0.36
	for q in [-1.0, 1.0]:
		_bar(p, t + z + v * hw * q + u * back, t + z + v * hw * q + u * ln, m * 1.1, k, 4)
	_bar(p, t + z + UP * h, t + z + UP * h * 0.7 + u * ln * 0.97, m * 1.1, k)
	var n := int(ln / (h * 1.5))
	for i in n:
		var x0 := ln * i / n
		var x1 := ln * (i + 0.5) / n
		var hh := lerpf(h, h * 0.7, float(i) / n)
		for q in [-1.0, 1.0]:
			_bar(p, t + z + u * x0 + v * hw * q, t + z + u * x1 + UP * hh, m * 0.7, k.darkened(0.12))
			_bar(p, t + z + u * x1 + UP * hh, t + z + u * ln * (i + 1.0) / n + v * hw * q, m * 0.7, k.darkened(0.12))
	p.box(t + z + u * back * 0.86 + UP * -0.55, Vector3(2.2, 1.5, 2.0) * s, tone(0.1), rot) # 무게추
	var peak := t + UP * 3.9 * s
	for q in [-1.0, 1.0]:
		_bar(p, t + u * w * q, peak, m * 1.2, k, 4)
	p.tube(peak, t + z + u * ln * 0.62 + UP * h * 0.8, 0.05, 0.05, 3, ink, false)
	p.tube(peak, t + z + u * back * 0.9, 0.05, 0.05, 3, ink, false)
	# 갈고리와 매달린 철골 묶음
	var hk := t + z + u * ln * 0.74
	var dn := 5.5 * s
	p.tube(hk, hk - UP * dn, 0.05, 0.05, 3, ink, false)
	for q in [-1.0, 1.0]:
		p.tube(hk - UP * dn, hk - UP * (dn + 1.3) + v * 1.5 * q, 0.04, 0.04, 3, ink, false)
	for q in [[0.0, 0.0], [0.42, 0.0], [0.21, 0.36]]:
		p.box(hk - UP * (dn + 1.55 - q[1]) + u * (q[0] - 0.21), Vector3(0.34, 4.4, 0.3), Co.color(SC.CITY.rust) if q[1] > 0.0 else Co.color(SC.CITY.rust).darkened(0.15), rot)


# 각진 살 하나 (끝은 안 막음). seg 3 = 가는 살, 4 = 굵은 대
static func _bar(p: City.Parts, a: Vector3, b: Vector3, r: float, k: Color, seg := 3) -> void:
	p.tube(a, b, r * 1.35, r * 1.35, seg, k, false)


# 만화 구름: 판 쪽을 보는 납작한 종이 한 장 (밑은 평평, 위는 봉우리)
static func _cloud(p: City.Parts, r: RandomNumberGenerator, a: float, dist: float, z: float, w: float) -> void:
	var c := Vector3(cos(a) * dist, sin(a) * dist, z)
	var n := Vector3(-cos(a), -sin(a), 0)
	var u := UP.cross(n).normalized()
	var pts := [Vector2(w * 0.5, 0.0)]
	var lobes := [0.17, 0.3, 0.36, 0.25, 0.15]
	var x := 0.5
	for i in lobes.size():
		var x1: float = 0.5 - (i + 1.0) / lobes.size()
		var mid := (x + x1) / 2.0
		var rad := (x - x1) / 2.0 * 1.12
		var hh: float = lobes[i] * r.randf_range(0.85, 1.1)
		for j in 6:
			var t := PI * (j + 0.5) / 6.0
			pts.append(Vector2(mid + cos(t) * rad, hh * (0.45 + 0.55 * sin(t))) * w)
		x = x1
	pts.append(Vector2(-w * 0.5, 0.0))
	var flat := PackedVector2Array(pts)
	var tri := Geometry2D.triangulate_polygon(flat)
	for sg: float in [-1.0, 1.0]: # 앞뒤 두 장 (멀어서 사이를 넓게 — 먹선 껍질이 앞 장과 안 겹치게)
		for i in range(0, tri.size(), 3):
			var f := []
			var ns := []
			for j in 3:
				var q := flat[tri[i + j]]
				f.append(c + u * q.x + UP * q.y + n * sg * 0.25)
				ns.append((u * q.x + UP * (q.y - w * 0.12) + n * sg * 0.1).normalized())
			p.face(f, n * sg, Co.color(SC.CITY.cloud), ns)


# 흙바닥: 바퀴 자국 난 길 + 흙더미 + 레미콘·컨테이너 (난간 밖을 내려다볼 때)
static func _ground(p: City.Parts, r: RandomNumberGenerator, half: float, z: float) -> void:
	var K: Dictionary = SC.CITY
	var s := float(K.size)
	var dk := Co.color(K.dirt_dark)
	p.plate(Vector3(0, 0, z), Vector3(s, 0, 0), Vector3(0, s, 0), UP, Co.color(K.dirt))
	for q in 4:
		var rot := Basis(UP, q * PI / 2.0)
		var at := half + 5.0
		for e in [-0.8, 0.8]:
			p.plate(rot * Vector3(0, at + e, z + 0.03), rot * Vector3(half + 34.0, 0, 0), rot * Vector3(0, 0.3, 0), UP, dk)
		for i in 2: # 흙더미
			var c := rot * Vector3(r.randf_range(-half, half), at + 3.4 + r.randf() * 1.5, z)
			var w := r.randf_range(1.6, 2.8)
			p.tube(c, c + UP * w * 0.75, w, w * 0.12, 7, dk if i else Co.color(K.dirt).lightened(0.08), true)
		if q % 2 == 0:
			_mixer(p, rot * Vector3(-half * 0.45, at, z), rot)
	for i in 3: # 현장 사무소 (컨테이너)
		p.box(Vector3(-half - 7.5, -half * 0.4 + i * 3.0, z + 1.3), Vector3(5.5, 2.6, 2.6), Co.color([0x5b94a0, 0xf2f0e6, 0xf28a1e][i]), Basis(), ["-z"])


# 레미콘 트럭
static func _mixer(p: City.Parts, c: Vector3, rot: Basis) -> void:
	var o := Co.color(SC.CITY.crane_col[1])
	var ink := Co.color(SC.CITY.wire)
	var white := Co.color(SC.CITY.cloud)
	p.box(c + rot * Vector3(0, 0, 0.6), Vector3(5.2, 1.5, 0.35), ink.lightened(0.2), rot, ["-z"])
	p.box(c + rot * Vector3(2.0, 0, 1.45), Vector3(1.3, 1.6, 1.5), o, rot, ["-z"], o.lightened(0.15))
	p.plate(c + rot * Vector3(2.66, 0, 1.7), rot * Vector3(0, 0.65, 0), UP * 0.35, rot * Vector3(1, 0, 0), ink)
	var a := c + rot * Vector3(1.1, 0, 1.55)
	var b := c + rot * Vector3(-2.3, 0, 2.35)
	for i in 3:
		p.tube(a.lerp(b, i / 3.0), a.lerp(b, (i + 1) / 3.0), [0.65, 1.05, 1.0][i], [1.05, 1.0, 0.5][i], 8, o if i == 1 else white, i != 1)
	for x in [-1.7, -0.6, 2.0]:
		for y in [-0.75, 0.75]:
			p.tube(c + rot * Vector3(x, y - 0.12, 0.45), c + rot * Vector3(x, y + 0.12, 0.45), 0.45, 0.45, 8, ink)


# 우리 층 아래: 판을 받치는 뼈대 (층판 + 기둥 + 비계 발판)
static func _own_frame(p: City.Parts, r: RandomNumberGenerator, half: float, base: float) -> void:
	var K: Dictionary = SC.CITY
	var k := tone(0.12)
	var kd := k.darkened(0.16)
	var fh := float(K.floor_h)
	var w := half - 0.25
	var top := -0.6
	p.box(Vector3(0, 0, top - 0.25), Vector3(w * 2.0, w * 2.0, 0.5), k, Basis(), ["+z"])
	for i in range(1, 5):
		var z := top - i * fh
		if z < base + 1.0:
			break
		p.box(Vector3(0, 0, z), Vector3(w * 2.0, w * 2.0, 0.42), k, Basis(), [], k.lightened(0.12))
	for i in 4:
		for j in 4:
			if i % 3 == 0 or j % 3 == 0:
				p.box(Vector3((i / 1.5 - 1.0) * (w - 0.5), (j / 1.5 - 1.0) * (w - 0.5), (top + base) / 2.0), Vector3(0.6, 0.6, top - base), kd, Basis(), ["-z", "+z"])
	for q in 4: # 비계: 세로 관 + 발판 두 줄 + 안전망 한 장
		var rot := Basis(UP, q * PI / 2.0)
		var y := half + 0.55
		for i in 5:
			var x := (i / 2.0 - 1.0) * (half - 0.3)
			var a := rot * Vector3(x, y, base)
			p.tube(a, rot * Vector3(x, y, 0.35), 0.06, 0.06, 4, Co.color(SC.NET.pipe), false)
		for i in 3:
			p.box(rot * Vector3(0, half + 0.3, -1.2 - i * fh), Vector3(half * 2.0, 0.6, 0.1), Co.color(SC.WALL.ply_b), rot)
		p.plate(rot * Vector3((0.5 if q % 2 else -0.5) * half, y + 0.05, -1.2 - fh * 0.55), rot * Vector3(half * 0.45, 0, 0), UP * fh * 0.42, rot * Vector3(0, 1, 0), Co.color(K.net))


# 펌프카: 판 밖 땅에서 팔이 꺾여 올라와 벽 모퉁이 너머로 호스를 드리움 — 시멘트가 어디서 오는지 (오르는 동안 호스 밑으로 시멘트 기둥, shaders/cement.gdshader part 5)
static func hose_at(half: float) -> Vector3: # 호스 끝 (판 가운데 기준)
	return Vector3(half - 1.45, half - 1.45, float(SC.POUR.z))


static func _pump(p: City.Parts, half: float, base: float) -> void:
	var k := Co.color(SC.CITY.crane_col[1])
	var ink := Co.color(SC.CITY.wire)
	var h := hose_at(half)
	var c := Vector3(half + 3.6, half + 4.6, base)
	_mixer(p, c + Vector3(1.0, 0.6, 0), Basis(UP, 0.8))
	var js := [c + UP * 2.0, Vector3(half + 3.4, half + 3.9, -2.0), Vector3(half + 2.2, half + 2.9, h.z + 2.6), Vector3(h.x + 0.5, h.y + 0.6, h.z + 3.0), h + UP * 1.9]
	for i in js.size() - 1:
		p.tube(js[i], js[i + 1], 0.3 - i * 0.045, 0.26 - i * 0.045, 5, k)
		p.tube(js[i] + (js[i + 1] - js[i]).normalized() * 0.3 + UP * 0.32, js[i + 1] + UP * 0.32, 0.09, 0.09, 4, Co.color(SC.CITY.cloud), false)
	for i in range(1, js.size() - 1):
		p.tube(js[i] - Vector3(0.2, -0.2, 0), js[i] + Vector3(0.2, -0.2, 0), 0.3, 0.3, 7, ink)
	p.tube(h + UP * 1.9, h, 0.17, 0.2, 7, ink.lightened(0.12)) # 고무 호스
