# 지하철 역 배경 (W1): 타일 벽·노선 띠·역 이름판·포스터·터널·건너편 승강장·기둥·천장 구멍과 형광등을 메시 하나로 (면 둘 = 먹선 있는 상자 · 먹선 없는 벽).
# 벽과 천장은 안쪽만 보이는 한 겹 → 카메라가 역 밖으로 나가도 (관전·위에서 보기) 안을 안 가림. 게임 좌표 그대로 (칸 (0,0) 이 원점). 수치·색 world/subway_config.gd CITY
extends RefCounted

const Co := preload("res://core/coords.gd")
const City := preload("res://world/roof_city.gd")
const SC := preload("res://world/subway_config.gd")
const Train := preload("res://world/train.gd")

const UP := Vector3(0, 0, 1)


static func _c(k: String) -> Color:
	return Co.color(SC.CITY[k])


static func flat(p: City.Parts, pts: Array, n: Vector3, k: Color) -> void:
	var i0 := p.idx.size()
	p.face(pts, n, k)
	p.flats.append([i0, p.idx.size()])


static func disc(p: City.Parts, c: Vector3, u: Vector3, v: Vector3, n: Vector3, k: Color, seg := 16) -> void:
	var pts := []
	for i in seg:
		var a := TAU * i / seg
		pts.append(c + u * cos(a) + v * sin(a))
	flat(p, pts, n, k)


# 비스듬한 두 색 띠: 네모 (가운데 c, 반쪽 크기 hu·hv 를 방향 u·v 로) 안에 빗금
static func hatch(p: City.Parts, c: Vector3, u: Vector3, v: Vector3, hu: float, hv: float, n: Vector3, k: Color, step := 0.5) -> void:
	var box := PackedVector2Array([Vector2(-hu, -hv), Vector2(hu, -hv), Vector2(hu, hv), Vector2(-hu, hv)])
	var m := int((hu + hv) / step) + 1
	for i in range(-m, m + 1):
		var s := i * step
		var band := PackedVector2Array([Vector2(s - hv, -hv), Vector2(s - hv + step * 0.5, -hv), Vector2(s + hv + step * 0.5, hv), Vector2(s + hv, hv)])
		for poly in Geometry2D.intersect_polygons(box, band):
			flat(p, Array(poly).map(func(q): return c + u * q.x + v * q.y), n, k)


# 벽 한 장: 아래 가운데 c, 읽는 사람의 오른쪽 u, 바깥 (방 안쪽) n, 너비 l, 높이 z0 ~ z1
static func _wall(p: City.Parts, c: Vector3, u: Vector3, n: Vector3, x0: float, x1: float, z0: float, z1: float, k: Color, off := 0.0) -> void:
	if x1 - x0 < 0.01 or z1 - z0 < 0.01:
		return
	p.plate(c + u * (x0 + x1) / 2.0 + UP * (z0 + z1) / 2.0 + n * off, u * (x1 - x0) / 2.0, UP * (z1 - z0) / 2.0, n, k)


# 벽 구간 하나 (x0 ~ x1): 콘크리트 · 청록 띠 · 노선 띠 · 크림 타일 · 위쪽 어둠
static func _bands(p: City.Parts, r: RandomNumberGenerator, c: Vector3, u: Vector3, n: Vector3, x0: float, x1: float, z0: float, low: bool) -> void:
	var K: Dictionary = SC.CITY
	var f := float(SC.PLATFORM)
	var b := f + float(K.band)
	var s := b + float(K.stripe)
	var t := float(K.tile_top)
	_wall(p, c, u, n, x0, x1, z0, f, _c("concrete"))
	_wall(p, c, u, n, x0, x1, maxf(z0, f), b, _c("teal"))
	_wall(p, c, u, n, x0, x1, maxf(z0, b), s, _c("line"))
	_wall(p, c, u, n, x0, x1, maxf(z0, s), t, _c("tile"))
	_wall(p, c, u, n, x0, x1, t, float(K.ceil), _c("upper"))
	_wall(p, c, u, n, x0, x1, t - 0.14, t, _c("teal_dark"), 0.02)
	if z0 <= f:
		_wall(p, c, u, n, x0, x1, f, f + 0.22, _c("teal_dark"), 0.02)
	if low:
		return
	for i in int(float(K.tiles) * (x1 - x0) / 20.0): # 군데군데 다른 색 타일 (칸에 맞춰 놓음)
		var x := x0 + 0.5 + floorf(r.randf() * maxf(1.0, (x1 - x0 - 1.0) / 0.9)) * 0.9
		var z := s + 0.5 + floorf(r.randf() * (t - s - 1.0) / 0.5) * 0.5
		if z < z0 + 0.3 or x + 0.45 > x1:
			continue
		p.plate(c + u * x + UP * z + n * 0.015, u * 0.4, UP * 0.2, n, _c("tile_dark" if i % 3 else "tile_light"))


# 역 이름판: 흰 판 + 노선 띠 + 이름, 양옆에 앞뒤 역
static func _sign(p: City.Parts, c: Vector3, u: Vector3, n: Vector3) -> void:
	var ink := _c("ink")
	var G: Dictionary = SC.SIGN
	p.plate(c + n * 0.03, u * 3.05, UP * 0.92, n, ink)
	p.plate(c + n * 0.045, u * 2.95, UP * 0.82, n, _c("paper"))
	p.plate(c + n * 0.06 - UP * 0.5, u * 2.95, UP * 0.2, n, _c("line"))
	disc(p, c + n * 0.075 - UP * 0.5, u * 0.27, UP * 0.27, n, ink)
	disc(p, c + n * 0.09 - UP * 0.5, u * 0.18, UP * 0.18, n, _c("paper"))
	Train.text(p, str(G.name), c + n * 0.075 + UP * 0.24, u, UP, n, 0.95, ink)
	for s: float in [-1.0, 1.0]:
		Train.text(p, str(G.prev if s < 0 else G.next), c + n * 0.075 + u * s * 2.2 + UP * 0.14, u, UP, n, 0.48, ink)
		var tip := c + n * 0.08 + u * s * 2.75 - UP * 0.5
		flat(p, [tip, tip - u * s * 0.3 + UP * 0.15, tip - u * s * 0.3 - UP * 0.15], n, _c("paper"))


# 포스터: 먹 테 + 바탕색 + 단순한 그림 + 글 한 줄
static func _poster(p: City.Parts, c: Vector3, u: Vector3, n: Vector3, i: int) -> void:
	var ink := _c("ink")
	var paper := _c("paper")
	var red := Co.color(0xc9594b)
	p.plate(c + n * 0.03, u * 1.0, UP * 1.3, n, ink)
	p.plate(c + n * 0.045, u * 0.92, UP * 1.22, n, [paper, Co.color(0xd9b45a), Co.color(0x7fa7b8), Co.color(0xc7a0a8)][i % 4])
	var g := c + n * 0.06 + UP * 0.25
	match i % 4:
		0: # 싸우지 마세요: 미는 사람과 밀린 사람에 빨간 금
			for q in [[-0.36, 0.12, ink], [0.34, -0.3, ink]]:
				var o := g + u * float(q[0])
				var lean := u * float(q[1])
				disc(p, o + UP * 0.42 + lean, u * 0.14, UP * 0.14, n, q[2], 10)
				flat(p, [o - u * 0.13 - UP * 0.45, o + u * 0.13 - UP * 0.45, o + u * 0.13 + UP * 0.24 + lean, o - u * 0.13 + UP * 0.24 + lean], n, q[2])
			p.plate(g - u * 0.08 + UP * 0.08 + n * 0.002, u * 0.24, UP * 0.05, n, ink)
			for k in 20: # 금지 동그라미
				var a := TAU * k / 20.0
				var b := TAU * (k + 1) / 20.0
				flat(p, [g + (u * cos(a) + UP * sin(a)) * 0.66 + n * 0.01, g + (u * cos(b) + UP * sin(b)) * 0.66 + n * 0.01, g + (u * cos(b) + UP * sin(b)) * 0.78 + n * 0.01, g + (u * cos(a) + UP * sin(a)) * 0.78 + n * 0.01], n, red)
			var d := (u + UP).normalized()
			p.plate(g + n * 0.012, d * 0.7, d.cross(n).normalized() * 0.06, n, red)
		1: # 김밥 세 토막
			for q: Array in [[-0.42, -0.2], [0.4, -0.12], [0.0, 0.34]]:
				var o := g + u * float(q[0]) + UP * float(q[1])
				disc(p, o, u * 0.38, UP * 0.38, n, ink)
				disc(p, o + n * 0.01, u * 0.31, UP * 0.31, n, paper)
				for k in 4:
					var a := TAU * k / 4.0 + 0.5
					disc(p, o + (u * cos(a) + UP * sin(a)) * 0.12 + n * 0.02, u * 0.09, UP * 0.09, n, [red, Co.color(0xe0b32e), Co.color(0x5d9a6b), Co.color(0xd98a4a)][k], 8)
		2: # 한 줄 서기: 줄지은 머리 넷
			for k in 4:
				var o := g + u * (0.55 - k * 0.37) + UP * (0.1 - k * 0.06)
				var h := 0.3 + k * 0.05
				disc(p, o + UP * h + n * 0.004 * k, u * 0.15, UP * 0.15, n, [ink, red, paper, Co.color(0xe0b32e)][k], 10)
				p.plate(o - UP * (0.62 - h) * 0.5 + n * 0.004 * k, u * 0.15, UP * (0.1 + h) * 0.9, n, [ink, red, paper, Co.color(0xe0b32e)][k])
		_: # 단무지: 노란 반달 셋
			for k in 3:
				var o := g + u * (k - 1) * 0.42 - UP * 0.1 * absf(k - 1)
				var pts := []
				for a in 9:
					pts.append(o + u * cos(PI * a / 8.0) * 0.36 + UP * (sin(PI * a / 8.0) * 0.5 - 0.15) + n * 0.004 * k)
				flat(p, pts.map(func(q): return q + (q - o).normalized() * 0.05), n, ink)
				flat(p, pts.map(func(q): return q + n * 0.002), n, Co.color(0xf0cf4a))
	var say := str(SC.SIGN.posters[i % 4])
	Train.text(p, say, c + n * 0.06 - UP * 0.88, u, UP, n, 0.4 if say.length() < 7 else 0.31, ink)


# 앞뒤 벽: 선로마다 굴 하나. at = 벽의 y, s = 안쪽을 보는 방향 (+1 이면 +y)
static func _end(p: City.Parts, r: RandomNumberGenerator, w: int, lanes: Array, at: float, s: float, low: bool) -> void:
	var K: Dictionary = SC.CITY
	var n := Vector3(0, s, 0)
	var u := UP.cross(n)
	var c := Vector3(0, at, 0)
	var x0 := -float(K.side)
	var x1 := w + float(K.side)
	var pit := float(K.pit)
	var top := float(K.bore_top)
	var pad := float(K.bore_pad)
	var from := x0
	var flip := func(a: float, b: float) -> Vector2: return Vector2(minf(a * u.x, b * u.x), maxf(a * u.x, b * u.x)) # 벽 방향 u 로 잰 구간
	for l in lanes:
		var a := float(l[0]) - pad
		var b := float(l[-1]) + 1.0 + pad
		var q: Vector2 = flip.call(from, a)
		_bands(p, r, c, u, n, q.x, q.y, pit, low)
		q = flip.call(a, b)
		_bands(p, r, c, u, n, q.x, q.y, top, true)
		_wall(p, c, u, n, q.x, q.y, pit, -0.15, _c("concrete"))
		_bore(p, a, b, at, s, float(l[0] + l[-1] + 1) / 2.0, low)
		from = b
	var e: Vector2 = flip.call(from, x1)
	_bands(p, r, c, u, n, e.x, e.y, pit, low)
	# 굴 어귀 테: 옆 기둥 + 노랑·먹 빗금 이마
	var a := float(lanes[0][0]) - pad
	var b := float(lanes[-1][-1]) + 1.0 + pad
	var fw := float(K.frame_w)
	var q: Vector2 = flip.call(a - fw, a)
	_wall(p, c, u, n, q.x, q.y, -0.6, top + fw, _c("walk_col"), 0.05)
	q = flip.call(b, b + fw)
	_wall(p, c, u, n, q.x, q.y, -0.6, top + fw, _c("walk_col"), 0.05)
	var m := c + Vector3((a + b) / 2.0, 0, top + fw / 2.0) + n * 0.05
	p.plate(m, u * (b - a) / 2.0, UP * fw / 2.0, n, _c("safe"))
	hatch(p, m + n * 0.01, u, UP, (b - a) / 2.0, fw / 2.0, n, _c("ink"), 0.8)
	_sign(p, c + Vector3((a + b) / 2.0, 0, top + 1.9), u, n)
	for sg: float in [-1.0, 1.0]: # 이름판 옆 포스터
		_poster(p, c + Vector3((a + b) / 2.0 + sg * (w * 0.5 + 0.6), 0, 5.6), u, n, 0 if sg > 0 else 1)


# 굴 안: 벽·천장·바닥 + 안으로 모이는 갈빗대 + 레일, 끝은 먹빛
static func _bore(p: City.Parts, a: float, b: float, at: float, s: float, mid: float, low: bool) -> void:
	var K: Dictionary = SC.CITY
	var t := float(K.bore_top)
	var ln := float(K.tunnel)
	var k := _c("bore")
	var rib := _c("rib")
	var y := at - s * ln / 2.0
	var hv := Vector3(0, ln / 2.0, 0)
	var ch := 0.7 # 위 모서리 깎기
	p.plate(Vector3(a, y, (t - ch) / 2.0), hv, UP * (t - ch) / 2.0, Vector3(1, 0, 0), k)
	p.plate(Vector3(b, y, (t - ch) / 2.0), hv, UP * (t - ch) / 2.0, Vector3(-1, 0, 0), k)
	p.plate(Vector3((a + b) / 2.0, y, t), hv, Vector3((b - a) / 2.0 - ch, 0, 0), Vector3(0, 0, -1), k.darkened(0.1))
	p.plate(Vector3((a + b) / 2.0, y, -0.1), hv, Vector3((b - a) / 2.0, 0, 0), UP, k.darkened(0.25))
	for sg: float in [-1.0, 1.0]:
		var x := a + ch / 2.0 if sg < 0 else b - ch / 2.0
		p.plate(Vector3(x, y, t - ch / 2.0), hv, Vector3(sg * ch / 2.0, 0, -ch / 2.0), Vector3(-sg, 0, -1).normalized(), k)
		# 굴 어귀의 깎인 모서리를 벽으로 메움
		var xc := a if sg < 0 else b
		flat(p, [Vector3(xc, at, t - ch), Vector3(xc, at, t), Vector3(xc - sg * ch, at, t)], Vector3(0, s, 0), _c("concrete"))
	var i := 0
	var d := 1.2
	while d < ln:
		var yy := at - s * d
		var hw := Vector3(0, float(K.rib_w) / 2.0, 0)
		var o := 0.02
		p.plate(Vector3(a + o, yy, (t - ch) / 2.0), hw, UP * (t - ch) / 2.0, Vector3(1, 0, 0), rib)
		p.plate(Vector3(b - o, yy, (t - ch) / 2.0), hw, UP * (t - ch) / 2.0, Vector3(-1, 0, 0), rib)
		p.plate(Vector3((a + b) / 2.0, yy, t - o), hw, Vector3((b - a) / 2.0 - ch, 0, 0), Vector3(0, 0, -1), rib)
		for sg: float in [-1.0, 1.0]:
			var x := a + ch / 2.0 if sg < 0 else b - ch / 2.0
			p.plate(Vector3(x - sg * o, yy, t - ch / 2.0 - o), hw, Vector3(sg * ch / 2.0, 0, -ch / 2.0), Vector3(-sg, 0, -1).normalized(), rib)
		d += float(K.rib_step) * (2.0 if low else 1.0)
		i += 1
	p.plate(Vector3((a + b) / 2.0, at - s * (ln - 0.02), t / 2.0), Vector3((b - a) / 2.0, 0, 0), UP * t / 2.0, Vector3(0, s, 0), _c("bore_end"))
	for sg: float in [-1.0, 1.0]:
		p.plate(Vector3(mid + sg * float(SC.STAGE.rail_at), y, -0.08), hv, Vector3(0.05, 0, 0), UP, Co.color(SC.STAGE.rail))


# 옆벽 + 건너편 승강장. s = 벽이 보는 쪽 (+1 이면 왼쪽 벽)
static func _side(p: City.Parts, r: RandomNumberGenerator, w: int, d: int, s: float, low: bool) -> void:
	var K: Dictionary = SC.CITY
	var n := Vector3(s, 0, 0)
	var u := UP.cross(n)
	var x := -float(K.side) if s > 0 else w + float(K.side)
	var e := float(K.end)
	var y0 := -e
	var y1 := d + e
	var c := Vector3(x, 0, 0)
	var a := minf(y0 * u.y, y1 * u.y)
	var b := maxf(y0 * u.y, y1 * u.y)
	_bands(p, r, c, u, n, a, b, float(K.pit), low)
	var wk := float(K.walk)
	var f := float(SC.PLATFORM)
	var mid := (y0 + y1) / 2.0
	var ln := y1 - y0
	p.box(Vector3(x + s * wk / 2.0, mid, f - 0.7), Vector3(wk, ln, 1.4), _c("concrete"), Basis(), ["-z", "-y", "+y"], _c("walk_col"))
	p.plate(Vector3(x + s * (wk - 0.45), mid, f + 0.01), Vector3(0.16, 0, 0), Vector3(0, ln / 2.0, 0), UP, _c("safe"))
	var ps := float(K.pillar)
	var step := float(K.pillar_step)
	var m := maxi(2, int(ln / step / 2.0) * 2) # 짝수 → 가운데가 비어 이름판이 안 가림
	for i in m:
		var y := mid + (i - (m - 1) / 2.0) * step
		var px := x + s * (wk - 1.1)
		p.box(Vector3(px, y, (f + float(K.ceil)) / 2.0), Vector3(ps, ps, float(K.ceil) - f), _c("teal"), Basis(), ["-z", "+z"])
		p.plate(Vector3(px + s * (ps / 2.0 + 0.01), y, f + 0.5), Vector3(0, ps / 2.0, 0), UP * 0.5, n, _c("teal_dark"))
		p.plate(Vector3(px + s * (ps / 2.0 + 0.01), y, f + 2.6), Vector3(0, ps / 2.0, 0), UP * 0.34, n, _c("paper"))
	_sign(p, Vector3(x + s * (wk - 0.5), mid, 6.0), u, n) # 기둥 앞에 매단 이름판
	for i in ([] if low else [-2, -1, 1, 2]): # 포스터는 기둥과 기둥 사이
		var y: float = mid + i * step
		if absf(y - mid) < ln / 2.0 - 1.2:
			_poster(p, Vector3(x, y, 5.2), u, n, i + 4 + (0 if s > 0 else 1))
	if not low: # 건너편 의자와 자판기 (판 안 것과 같은 모양, 빛바랜 색)
		for q: float in [-1.0, 1.0]:
			p.box(Vector3(x + s * 0.6, mid + q * step, f + 0.25), Vector3(0.6, 2.2, 0.5), _c("line"), Basis(), ["-z"])
		p.box(Vector3(x + s * 0.55, mid + step * 0.5, f + 0.95), Vector3(0.7, 0.9, 1.9), _c("upper"), Basis(), ["-z"])
		p.plate(Vector3(x + s * 0.91, mid + step * 0.5, f + 1.15), Vector3(0, 0.36, 0), UP * 0.55, n, _c("paper"))


# 천장: 판 위는 뚫린 구멍 (블록이 이리로 떨어짐), 둘레는 보와 형광등 줄. 다 아래만 보임
static func _ceiling(p: City.Parts, w: int, d: int, low: bool) -> void:
	var K: Dictionary = SC.CITY
	var z := float(K.ceil)
	var sd := float(K.side)
	var e := float(K.end)
	var down := Vector3(0, 0, -1)
	var g := float(K.hole[0]) # 구멍은 판보다 이만큼 넓게
	var rh := float(K.hole[1]) / 2.0
	var slab := func(x0: float, x1: float, y0: float, y1: float, zz: float, k: Color): p.plate(Vector3((x0 + x1) / 2.0, (y0 + y1) / 2.0, zz), Vector3((x1 - x0) / 2.0, 0, 0), Vector3(0, (y1 - y0) / 2.0, 0), down, k)
	var k := _c("ceil_col")
	slab.call(-sd, -g, -e, d + e, z, k)
	slab.call(w + g, w + sd, -e, d + e, z, k)
	slab.call(-g, w + g, -e, -g, z, k)
	slab.call(-g, w + g, d + g, d + e, z, k)
	for s: float in [-1.0, 1.0]: # 부서진 구멍 테 (안쪽으로 두께가 보임)
		var x := -g if s < 0 else w + g
		p.plate(Vector3(x, d / 2.0, z + rh), Vector3(0, d / 2.0 + g, 0), UP * rh, Vector3(-s, 0, 0), _c("concrete"))
		var y := -g if s < 0 else d + g
		p.plate(Vector3(w / 2.0, y, z + rh), Vector3(w / 2.0 + g, 0, 0), UP * rh, Vector3(0, -s, 0), _c("concrete"))
	var yy := -e + 1.0
	while yy < d + e:
		for q in [[-sd, -g], [w + g, w + sd]]:
			slab.call(q[0], q[1], yy, yy + 0.6, z - 0.05, _c("beam"))
		yy += 2.3 * (2.0 if low else 1.0)
	var lz := float(K.light)
	var ll := float(K.light_len)
	var step := ll + float(K.light_gap)
	var n := int((d + 2.0 * e) / step)
	for x: float in [-2.6, w + 2.6]:
		for i in n:
			var y := d / 2.0 + (i - (n - 1) / 2.0) * step
			slab.call(x - 0.3, x + 0.3, y - ll / 2.0 - 0.14, y + ll / 2.0 + 0.14, lz + 0.02, _c("ink"))
			slab.call(x - 0.17, x + 0.17, y - ll / 2.0, y + ll / 2.0, lz, _c("lamp"))
			for q: float in [-0.7, 0.7]: # 매단 줄
				p.tube(Vector3(x, y + q, lz + 0.05), Vector3(x, y + q, z), 0.03, 0.03, 3, _c("ink"), false)


static func build(w: int, d: int, lanes: Array, low := false) -> City.Parts:
	var p := City.Parts.new()
	for f: Callable in steps(p, w, d, lanes, low):
		f.call()
	return p


# 나눠 짓기 (City.Steps): 차례로 다 부르면 p 가 역. 난수를 이어 쓰니 순서를 바꾸지 않음
static func steps(p: City.Parts, w: int, d: int, lanes: Array, low := false) -> Array:
	var K: Dictionary = SC.CITY
	var r := RandomNumberGenerator.new()
	r.seed = int(K.seed)
	var mid := Vector3(w / 2.0, d / 2.0, 0)
	var dk := float(K.dark)
	for a in 3: # 바깥 어둠 (노란 하늘을 가림)
		for s: float in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[a] = -s
			var u := Vector3.ZERO
			u[(a + 1) % 3] = dk
			var v := Vector3.ZERO
			v[(a + 2) % 3] = dk
			p.plate(mid - n * dk, u, v, n, _c("sky"))
	p.plate(mid + UP * float(K.pit), Vector3(w / 2.0 + float(K.side), 0, 0), Vector3(0, d / 2.0 + float(K.end), 0), UP, _c("pit_col"))
	return [func(): _end(p, r, w, lanes, -float(K.end), 1.0, low), func(): _end(p, r, w, lanes, d + float(K.end), -1.0, low),
		func(): _side(p, r, w, d, 1.0, low), func(): _side(p, r, w, d, -1.0, low), func(): _ceiling(p, w, d, low)]
