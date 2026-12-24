# 만화 화면이 같이 쓰는 그리기 함수 (노드 없음): 외침 글자 · 칭찬 도장 · 카드 딱지 · 집중선 · '이걸로!' 도장 · 손가락, 이름·색 도움 함수.
# 수치는 match_config.gd, 색은 paper_config.gd
extends RefCounted

const C := preload("res://core/config.gd")
const Coords := preload("res://core/coords.gd")
const Table := preload("res://core/cards.gd")
const P := preload("res://ui/paper_config.gd")
const Box := preload("res://ui/paper_box.gd")
const Portrait := preload("res://ui/portrait.gd")
const M := preload("res://ui/match_config.gd")
const FONT := preload("res://assets/fonts/ui_font.tres")
const BODY := preload("res://assets/fonts/body_font.tres")
const PICK_WORD := "이걸로!" # 고른 카드 도장


# ---------- 한 번에 그리기 ----------
# 딱지 그림·얼굴 모음 한 장 (+ 망점 점 하나): 그림이 다르면 그리기가 나뉘어서, 쓰는 그림을 한 장에 붙여 두고 거기서 그림.
# 그림은 GPU 에 있어 읽어 와야 함 → 한 프레임에 SHEET.per_frame 장까지만 붙이고, 아직 못 붙인 것은 그동안 따로 그림
class Sheet:
	static var img: Image = null
	static var tex: ImageTexture = null
	static var at := {} # 그림 → 모음 안 자리 (px). 못 읽는 그림은 넓이 0
	static var old: Array = [] # 자리를 바꾸기 전 모음: 이미 그려 둔 칸이 아직 보고 있어서 몇 장은 살려 둠
	static var dirty := false
	static var _next := Vector2i.ZERO # 다음 칸 왼쪽 위
	static var _row := 0 # 지금 줄 높이
	static var _frame := -1
	static var _n := 0

	static func _clear(z: Vector2i) -> void:
		var pad: int = M.SHEET.pad
		img = Image.create_empty(z.x, z.y, false, Image.FORMAT_RGBA8)
		at.clear()
		_retire()
		var d := Image.create_empty(P.DOT_TEX, P.DOT_TEX, false, Image.FORMAT_RGBA8) # paper_box.gd 의 점과 같은 그림
		for y in P.DOT_TEX:
			for x in P.DOT_TEX:
				d.set_pixel(x, y, Color(1, 1, 1, clampf((P.DOT_TEX / 2.0 - 1.0 - Vector2(x + 0.5 - P.DOT_TEX / 2.0, y + 0.5 - P.DOT_TEX / 2.0).length()) / 3.0, 0.0, 1.0)))
		img.blit_rect(d, Rect2i(Vector2i.ZERO, d.get_size()), Vector2i(pad, pad))
		_next = Vector2i(P.DOT_TEX + pad * 2, 0)
		_row = P.DOT_TEX + pad * 2

	static func _retire() -> void:
		if tex != null:
			old = old.slice(-3) + [tex]
		tex = null
		dirty = true

	# 이 그림의 자리 (px). 아직 못 붙였으면 넓이 0
	static func spot(t: Texture2D) -> Rect2:
		if at.has(t):
			return at[t]
		if t == null:
			return Rect2()
		if _frame != Engine.get_process_frames():
			_frame = Engine.get_process_frames()
			_n = 0
		if _n >= int(M.SHEET.per_frame):
			return Rect2()
		_n += 1
		var im := t.get_image()
		if im == null or im.is_empty():
			at[t] = Rect2()
			return Rect2()
		ready()
		im.convert(Image.FORMAT_RGBA8)
		var z := im.get_size() + Vector2i.ONE * int(M.SHEET.pad) * 2
		if _next.x + z.x > img.get_width():
			_next = Vector2i(0, _next.y + _row)
			_row = 0
		if _next.y + z.y > img.get_height(): # 모자라면 두 배로 늘림, 다 컸으면 비우고 처음부터
			if img.get_height() * 2 <= int(M.SHEET.tall):
				var big := Image.create_empty(img.get_width(), img.get_height() * 2, false, Image.FORMAT_RGBA8)
				big.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i.ZERO)
				img = big
				_retire()
			else:
				_clear(img.get_size())
		if _next.y + z.y > img.get_height() or _next.x + z.x > img.get_width():
			return Rect2()
		var to := _next + Vector2i.ONE * int(M.SHEET.pad)
		img.blit_rect(im, Rect2i(Vector2i.ZERO, im.get_size()), to)
		dirty = true
		at[t] = Rect2(to, im.get_size())
		_next.x += z.x
		_row = maxi(_row, z.y)
		return at[t]

	static func ready() -> void:
		if img == null:
			_clear(M.SHEET.size)

	static func sync() -> void:
		ready()
		if tex == null:
			tex = ImageTexture.create_from_image(img)
		elif dirty:
			tex.update(img)
		dirty = false


# 모양을 모으는 붓: 채움·먹 테·고리·망점·딱지 그림을 부른 차례대로 그리기 한 번에. 자리·기울기는 at, 넘친 것은 clip 네모에서 잘라 냄.
# 글은 글꼴 그림이 따로라 say 로 적어 두면 done 이 모양을 다 그린 뒤 크기별로 모아 그림 (글이 늘 모양 위)
class Pen extends Box.Batch:
	const WHITE_AT := Vector2(0.5, 0.5) * P.DOT_TEX # 점 그림 가운데 = 흰색 (한 색 모양이 쓰는 자리, 모음 여백은 _init 에서 더함)
	var to: CanvasItem
	var at := Transform2D.IDENTITY
	var clip := Rect2()
	var _dot := Rect2()
	var _white := Vector2.ZERO
	var _words := {} # "층|글꼴|크기|외곽선" → [[at, 자리, 글, 색], …]

	func _init(ci: CanvasItem) -> void:
		to = ci
		_dot = Rect2(Vector2.ONE * float(M.SHEET.pad), Vector2.ONE * P.DOT_TEX)
		_white = _dot.position + WHITE_AT

	func add(p: PackedVector2Array, c: PackedColorArray, tri: PackedInt32Array) -> void:
		var u := PackedVector2Array()
		u.resize(p.size())
		u.fill(_white)
		_put(at * p, c, u, tri)

	# 옮긴 뒤 모음. uvs 는 모음 그림의 px (flush 가 0~1 로)
	func _put(q: PackedVector2Array, c: PackedColorArray, u: PackedVector2Array, tri: PackedInt32Array) -> void:
		if clip.has_area():
			var out := false
			for v in q:
				if not clip.has_point(v):
					out = true
					break
			if out:
				for i in range(0, tri.size(), 3):
					_cut([[q[tri[i]], c[tri[i]], u[tri[i]]], [q[tri[i + 1]], c[tri[i + 1]], u[tri[i + 1]]], [q[tri[i + 2]], c[tri[i + 2]], u[tri[i + 2]]]])
				return
		var b := pts.size()
		pts.append_array(q)
		cols.append_array(c)
		uvs.append_array(u)
		for i in tri:
			idx.append(b + i)

	# 세모 하나를 clip 네 변으로 자름 (색·그림 자리도 같이)
	func _cut(poly: Array) -> void:
		for e in 4:
			var ax := e % 2
			var lim: float = clip.position[ax] if e < 2 else clip.end[ax]
			var next := []
			for i in poly.size():
				var a: Array = poly[i]
				var z: Array = poly[(i + 1) % poly.size()]
				var da: float = (a[0][ax] - lim) * (1.0 if e < 2 else -1.0)
				var dz: float = (z[0][ax] - lim) * (1.0 if e < 2 else -1.0)
				if da >= 0.0:
					next.append(a)
				if da >= 0.0 != (dz >= 0.0):
					var f := da / (da - dz)
					next.append([a[0].lerp(z[0], f), a[1].lerp(z[1], f), a[2].lerp(z[2], f)])
			poly = next
			if poly.size() < 3:
				return
		var b := pts.size()
		for v in poly:
			pts.append(v[0])
			cols.append(v[1])
			uvs.append(v[2])
		for i in range(1, poly.size() - 1):
			idx.append_array([b, b + i, b + i + 1])

	func dot(p: Vector2, rad: float, c: Color) -> void:
		var o := at * p
		var x := at.x * rad
		var y := at.y * rad
		var q := PackedVector2Array([o - x - y, o + x - y, o + x + y, o - x + y])
		var u := PackedVector2Array([_dot.position, Vector2(_dot.end.x, _dot.position.y), _dot.end, Vector2(_dot.position.x, _dot.end.y)])
		if clip.has_area() and not clip.grow(-rad * 1.5).has_point(o):
			_put(q, PackedColorArray([c, c, c, c]), u, PackedInt32Array([0, 1, 2, 0, 2, 3]))
			return
		var b := pts.size()
		pts.append_array(q)
		uvs.append_array(u)
		cols.append_array([c, c, c, c])
		idx.append_array([b, b + 1, b + 2, b, b + 2, b + 3])

	# 아주 뾰족해서 띠로 못 만드는 테는 토막 선으로
	func outline(q: PackedVector2Array, c: Color, w: float) -> bool:
		if not super(q, c, w):
			stroke(q, c, w, true)
		return true

	# 토막마다 선 하나 + 꼭짓점마다 점 (끝과 꺾인 곳이 둥긂). 비치는 색이면 겹친 데가 진해지지 않게 점은 뺌
	func stroke(q: PackedVector2Array, c: Color, w: float, closed: bool) -> void:
		var n := q.size()
		for i in (n if closed else n - 1):
			if q[i] != q[(i + 1) % n]:
				line(q[i], q[(i + 1) % n], c, w)
		if c.a >= 1.0:
			for v in q:
				dot(v, (w + P.FEATHER) * 0.5 * P.DOT_TEX / (P.DOT_TEX - 5.0), c) # 점 그림은 가장자리 5px 이 흐림

	func box(r: Rect2, c: Color) -> void:
		add(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]), PackedColorArray([c, c, c, c]), PackedInt32Array([0, 1, 2, 0, 2, 3]))

	func frame(r: Rect2, c: Color, w: float) -> void:
		outline(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]), c, maxf(w - P.FEATHER, 0.5))

	# 이어진 선 (꺾이는 곳이 벌어지지 않게 띠 하나로)
	func path(q: PackedVector2Array, c: Color, w: float) -> void:
		var out := PackedVector2Array()
		var cs := PackedColorArray()
		var tri := PackedInt32Array()
		var clear := Color(c, 0.0)
		for i in q.size():
			var m := (q[mini(i + 1, q.size() - 1)] - q[maxi(i - 1, 0)]).normalized().orthogonal()
			for o in [-w * 0.5 - P.FEATHER, -w * 0.5, w * 0.5, w * 0.5 + P.FEATHER]:
				out.append(q[i] + m * o)
			cs.append_array([clear, c, c, clear])
			if i > 0:
				var a := i * 4 - 4
				for j in 3:
					tri.append_array([a + j, a + j + 1, a + j + 5, a + j, a + j + 5, a + j + 4])
		add(out, cs, tri)

	func disc(o: Vector2, r: float, c: Color) -> void:
		var n := 48
		var q := PackedVector2Array()
		var tri := PackedInt32Array()
		var cs := PackedColorArray()
		cs.resize(n)
		cs.fill(c)
		for i in n:
			q.append(o + Vector2.from_angle(TAU * i / n) * r)
			if i > 1:
				tri.append_array([0, i - 1, i])
		add(q, cs, tri)

	func ring(o: Vector2, r: float, c: Color, w: float) -> void:
		var q := PackedVector2Array()
		for i in 48:
			q.append(o + Vector2.from_angle(TAU * i / 48.0) * r)
		outline(q, c, w)

	# 끊긴 동그라미의 한 토막
	func arc(o: Vector2, r: float, a0: float, a1: float, c: Color, w: float) -> void:
		var q := PackedVector2Array()
		var tri := PackedInt32Array()
		var cs := PackedColorArray()
		for i in 4:
			var d := Vector2.from_angle(lerpf(a0, a1, i / 3.0))
			q.append_array([o + d * (r - w * 0.5), o + d * (r + w * 0.5)])
			cs.append_array([c, c])
			if i > 0:
				tri.append_array([i * 2 - 2, i * 2 - 1, i * 2 + 1, i * 2 - 2, i * 2 + 1, i * 2])
		add(q, cs, tri)

	# 그림 t 를 네모 r 에 펴서 모양 q (비면 네모 그대로) 안만. 모음에 아직 없으면 여기까지 낸 뒤 따로 그림
	func picture(t: Texture2D, r: Rect2, c := Color.WHITE, q := PackedVector2Array()) -> void:
		if q.is_empty():
			q = PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
		var u := PackedVector2Array()
		for v in q:
			u.append((v - r.position) / r.size)
		var s := Sheet.spot(t)
		if not s.has_area():
			if not Sheet.at.has(t) and to.is_inside_tree() and not to.get_tree().process_frame.is_connected(to.queue_redraw): # 이번 프레임 몫이 다 참 → 다음 프레임에 붙여 다시 그림
				to.get_tree().process_frame.connect(to.queue_redraw, CONNECT_ONE_SHOT)
			flush(to.get_canvas_item())
			to.draw_set_transform_matrix(at)
			to.draw_colored_polygon(q, c, u, t)
			to.draw_set_transform_matrix(Transform2D.IDENTITY)
			return
		var cs := PackedColorArray()
		cs.resize(q.size())
		cs.fill(c)
		_put(at * q, cs, Transform2D(0.0, s.size, 0.0, s.position) * u, Geometry2D.triangulate_polygon(q))

	# 글 (왼쪽 아래 o). layer 가 작은 것부터, 같은 층은 크기·외곽선이 같은 것끼리 모아 그림
	func say(font: Font, text: String, o: Vector2, fs: int, c: Color, ink := 0, layer := 0) -> void:
		var k := [layer, font, fs, ink]
		if not _words.has(k):
			_words[k] = []
		_words[k].append([at, o, text, c])

	func done() -> void:
		flush(to.get_canvas_item())
		var ks := _words.keys()
		ks.sort_custom(func(a, b): return a[0] < b[0] or a[0] == b[0] and (a[2] < b[2] or a[2] == b[2] and a[3] > b[3]))
		for k in ks:
			for w in _words[k]:
				to.draw_set_transform_matrix(w[0])
				if k[3] > 0:
					to.draw_string_outline(k[1], w[1], w[2], HORIZONTAL_ALIGNMENT_LEFT, -1, k[2], k[3], w[3])
				else:
					to.draw_string(k[1], w[1], w[2], HORIZONTAL_ALIGNMENT_LEFT, -1, k[2], w[3])
		_words.clear()
		to.draw_set_transform_matrix(Transform2D.IDENTITY)

	func flush(ci: RID) -> void:
		if idx.is_empty():
			return
		Sheet.sync()
		uvs = Transform2D(0.0, Vector2.ONE / Vector2(Sheet.img.get_size()), 0.0, Vector2.ZERO) * uvs
		RenderingServer.canvas_item_add_triangle_array(ci, idx, pts, cols, uvs, PackedInt32Array(), PackedFloat32Array(), Sheet.tex.get_rid())
		pts.clear()
		uvs.clear()
		cols.clear()
		idx.clear()


# 앞선 자리 (pen.at) 를 잠깐 바꿔 그림
static func _pen(ci: CanvasItem, pen: Pen) -> Pen:
	return pen if pen != null else Pen.new(ci)



static func card_name(id: String) -> String:
	return str(Table.CARDS.get(id, {}).get("name", id))


# 단 lv (1·2) 의 설명 한 줄 (서버 표)
static func card_desc(id: String, lv: int) -> String:
	var d: Array = Table.CARDS.get(id, {}).get("desc", [""])
	return str(d[clampi(lv - 1, 0, d.size() - 1)])


# 그 사람 색 (팀전이면 팀 색 — 판의 몸·아래 칸과 같게)
static func color_of(p: Dictionary) -> Color:
	if Store.state.get("teamMode", false) and M.TEAM.has(str(p.get("team", ""))):
		return M.TEAM[str(p.team)].col
	return Coords.color(C.PLAYER_PALETTE[int(p.get("color", p.get("slot", 0))) % C.PLAYER_PALETTE.size()])


static func name_of(p: Dictionary) -> String:
	return str(p.get("nick", "")) if str(p.get("nick", "")) != "" else str(p.get("name", "?"))


# 폭 w 안에 들어가게 뒤를 잘라 …
static func fit_text(font: Font, text: String, fs: int, w: float) -> String:
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x <= w:
		return text
	var t := text
	while t.length() > 1 and font.get_string_size(t + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w:
		t = t.left(-1)
	return t + "…"


# 낱말째로 줄 나누기 (한글이 낱말 가운데에서 끊기지 않게)
static func wrap(font: Font, text: String, fs: int, w: float) -> Array:
	var out := [""]
	for word in text.split(" ", false):
		var t := (str(out[-1]) + " " + word).strip_edges()
		if out[-1] != "" and font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w:
			out.append(word)
		else:
			out[-1] = t
	return out


# 외침 글자 하나: 그림자 → 먹 외곽 → 흰 외곽 → 색 (로고와 같은 말투). at = 글자 가운데
static func shout(ci: CanvasItem, text: String, at: Vector2, fs: float, col: Color, tilt := 0.0, white := true, pen: Pen = null) -> void:
	if pen != null: # 모으는 중이면 모양을 다 낸 뒤 그려지게 적어 둠 (테 → 속 차례는 say 가 지킴)
		var m := maxi(8, roundi(fs))
		var was := pen.at
		pen.at = Transform2D(tilt, at)
		var p := Vector2(-FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, m).x * 0.5, fs * 0.36)
		pen.say(FONT, text, p, m, P.INK, roundi(fs * 0.24), -1)
		pen.say(FONT, text, p, m, col, 0, -1)
		pen.at = was
		return
	var n := maxi(8, roundi(fs))
	var z := FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, n)
	var o := Vector2(-z.x * 0.5, fs * 0.36)
	ci.draw_set_transform(at + Vector2(0.055, 0.06) * fs, tilt)
	ci.draw_string_outline(FONT, o, text, HORIZONTAL_ALIGNMENT_LEFT, -1, n, roundi(fs * 0.19), P.INK)
	ci.draw_set_transform(at, tilt)
	ci.draw_string_outline(FONT, o, text, HORIZONTAL_ALIGNMENT_LEFT, -1, n, roundi(fs * 0.19), P.INK)
	if white:
		ci.draw_string_outline(FONT, o, text, HORIZONTAL_ALIGNMENT_LEFT, -1, n, roundi(fs * 0.07), Color.WHITE)
	ci.draw_string(FONT, o, text, HORIZONTAL_ALIGNMENT_LEFT, -1, n, col)
	ci.draw_set_transform(Vector2.ZERO)


# 소리 글자 (카드 그림 속 '퍽!'): 판의 타격 글자 (fx/comic_text.gd) 와 같은 말투 — 종이 테 → 굵은 먹 테 → 먹 그림자 → 속은 한 색. 테는 글자 바깥에만. 글자마다 조금씩 기움
static func sfx(ci: CanvasItem, text: String, at: Vector2, fs: float, col: Color, tilt := 0.0) -> void:
	var W: Dictionary = M.WORD
	var n := maxi(8, roundi(fs))
	var ws := PackedFloat32Array()
	var w := 0.0
	for c in text:
		ws.append(FONT.get_string_size(c, HORIZONTAL_ALIGNMENT_LEFT, -1, n).x + float(W.gap) * fs)
		w += ws[-1]
	for pas in 4:
		var x := -w * 0.5
		for i in text.length():
			var t := tilt + (Box.rnd(i, text.length()) - 0.5) * float(W.wild)
			var c := at + Vector2(x + ws[i] * 0.5, 0).rotated(tilt)
			var o := Vector2(-ws[i] * 0.5 + float(W.gap) * fs * 0.5, fs * 0.36)
			ci.draw_set_transform(c + (Vector2(W.drop[0], W.drop[1]) * fs if pas == 2 else Vector2.ZERO), t)
			if pas < 3:
				ci.draw_string_outline(FONT, o, text[i], HORIZONTAL_ALIGNMENT_LEFT, -1, n, roundi(fs * float(W.rim if pas == 0 else W.ink)), P.PAPER if pas == 0 else P.INK)
			else:
				ci.draw_string(FONT, o, text[i], HORIZONTAL_ALIGNMENT_LEFT, -1, n, col)
			x += ws[i]
	ci.draw_set_transform(Vector2.ZERO)


# 칭찬 도장 하나 ('승'): 겹테 동그라미, 조금씩 다르게 기움. on 거짓 = 빈 자리 (점선 동그라미). pen 을 주면 거기에 모으기만
static func win_stamp(ci: CanvasItem, at: Vector2, px: float, on: bool, i := 0, grow := 1.0, col := P.RED, pen: Pen = null) -> void:
	var r := px * 0.5
	var n := _pen(ci, pen)
	var was := n.at
	if not on:
		for a in 12:
			n.arc(at, r * 0.86, TAU * a / 12.0, TAU * (a + 0.55) / 12.0, P.INK_SOFT, maxf(1.5, px * 0.045))
	else:
		n.at = was * Transform2D((Box.rnd(i, 5) - 0.5) * 0.7, Vector2.ONE * grow, 0.0, at)
		n.disc(Vector2.ZERO, r, P.PAPER)
		n.ring(Vector2.ZERO, r * 0.93, col, px * 0.09)
		n.ring(Vector2.ZERO, r * 0.76, col, maxf(1.0, px * 0.03))
		var fs := maxi(9, roundi(px * 0.56))
		n.say(FONT, "승", Vector2(-FONT.get_string_size("승", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x * 0.5, fs * 0.36), fs, col)
		n.at = was
	if pen == null:
		n.done()


# 물건 딱지 한 장: 비뚤게 붙인 종이 + 그 카드 물건 그림. 2단 = 노란 종이, 다 쓴 카드 (left 0) = 회색에 가위표. pen 을 주면 거기에 모으기만 (여러 장이 그리기 한 번)
static func sticker(ci: CanvasItem, at: Vector2, px: float, id: String, lv: int, left := -1, seed_n := 0, pen: Pen = null) -> void:
	var n := _pen(ci, pen)
	var was := n.at
	n.at = was * Transform2D((Box.rnd(seed_n, 3) - 0.5) * 0.34, at)
	var r := Rect2(-px * 0.5, -px * 0.5, px, px)
	n.box(Rect2(r.position + Vector2.ONE * px * 0.07, r.size), P.INK)
	n.box(r, P.GREY if left == 0 else (P.YELLOW if lv >= 2 else P.PAPER))
	var t := Portrait.prop_tex(id)
	if t != null:
		n.picture(t, r.grow(px * 0.02), Color(0.62, 0.62, 0.62) if left == 0 else Color.WHITE)
	else: # 그림이 아직 (또는 화면 없이) 면 이름 첫 글자
		var fs := maxi(9, roundi(px * 0.6))
		n.say(FONT, card_name(id).left(1), Vector2(-fs * 0.45, fs * 0.36), fs, P.INK)
	n.frame(r, P.INK, maxf(2.0, px * 0.075))
	if left == 0:
		n.line(r.position + r.size * 0.16, r.end - r.size * 0.16, P.RED, px * 0.12)
		n.line(Vector2(r.end.x, r.position.y) + Vector2(-1, 1) * r.size * 0.16, Vector2(r.position.x, r.end.y) + Vector2(1, -1) * r.size * 0.16, P.RED, px * 0.12)
	n.at = was
	if pen == null:
		n.done()


# 집중선: 가운데 c 에서 바깥으로 벌어지는 쐐기 n 개. clip = 이 모양 안만 (쪽이 밀려 들어올 때 밖으로 안 삐져나오게)
static func rays(ci: CanvasItem, c: Vector2, r0: float, r1: float, n: int, col: Color, w := 0.045, seed_n := 0, clip := PackedVector2Array(), pen: Pen = null) -> void:
	var p := _pen(ci, pen)
	for i in n:
		var a := TAU * (i + 0.6 * Box.rnd(seed_n + i, 1)) / n
		var h := w * (0.5 + Box.rnd(seed_n + i, 2))
		var from := r0 * (0.8 + 0.5 * Box.rnd(seed_n + i, 4))
		var tri := PackedVector2Array([c + Vector2.from_angle(a) * from, c + Vector2.from_angle(a - h) * r1, c + Vector2.from_angle(a + h) * r1])
		for q in ([tri] if clip.is_empty() else Geometry2D.intersect_polygons(tri, clip)):
			p.fill(q, col)
	if pen == null:
		p.done()


# 맵 그림 (match_config.gd MAP_PIC) 을 네모 r 에 꽉 차게. 밖으로 넘친 것은 pen.clip 이 자름
static func map_pic(pen: Pen, id: String, r: Rect2) -> void:
	var was := pen.at
	var s := maxf(r.size.x / M.PIC_SIZE.x, r.size.y / M.PIC_SIZE.y)
	pen.at = was * Transform2D(0.0, Vector2(s, s), 0.0, r.get_center() - M.PIC_SIZE * s * 0.5)
	for shape in str(M.MAP_PIC.get(id, "")).split("|", false):
		var w := shape.split(" ")
		if w[0] == "t":
			var fs := float(w[4]) * s
			shout(pen.to, w[1], pen.at * Vector2(float(w[2]), float(w[3])) + Vector2(FONT.get_string_size(w[1], HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(fs)).x * 0.5, -fs * 0.36), fs, Color(w[6]), float(w[5]), false, pen)
			continue
		var ink := w[2].split(":")
		var q := PackedVector2Array()
		for i in range(3, w.size() - 1, 2):
			q.append(Vector2(float(w[i]), float(w[i + 1])))
		if w[0] == "o":
			if w[1] != "-":
				pen.disc(q[0], float(w[5]), Color(w[1]))
			if w[2] != "-":
				pen.ring(q[0], float(w[5]), Color(ink[0]), float(ink[1]))
			continue
		if M.PIC_DOTS.has(w[1]):
			var D: Array = M.PIC_DOTS[w[1]]
			var b := Rect2(q[0], Vector2.ZERO)
			for v in q:
				b = b.expand(v)
			Box.dot_field(RID(), b, D[2], D[0], D[1], D[1], q, pen)
		elif w[1] != "-":
			pen.fill(q, Color(w[1]))
		if w[2] != "-":
			pen.stroke(q, Color(ink[0]), float(ink[1]), w[0] == "z")
	pen.at = was


# 이름 칸이 붙은 종이 띠 (맵 이름 | 한 줄): 왼쪽 폭 tag 는 색 칸. 글은 부르는 쪽이
static func tag_strip(pen: Pen, r: Rect2, tag: float, col: Color, seed_n: int) -> void:
	var box: StyleBox = load("res://ui/ui_style.gd").paper("pane", seed_n, P.MID)
	box.put(RID(), r, pen)
	var q: PackedVector2Array = box.corners(r)
	var f := tag / r.size.x
	var a := q[0].lerp(q[1], f)
	var b := q[3].lerp(q[2], f)
	pen.fill(PackedVector2Array([q[0], a, b, q[3]]), col)
	pen.line(a, b, P.INK, P.MID[0] - P.FEATHER)
	Box.poly(RID(), box.outline(r), Color(0, 0, 0, 0), P.INK, box.ink_w, pen)


# 낱말 도장: 겹테 네모 (방 코드 도장과 같은 말투 — 동그라미는 두 글자가 넘으면 글이 테 밖으로 나감). at = 가운데
static func word_stamp(pen: Pen, text: String, at: Vector2, fs: int, grow := 1.0, tilt := -0.22) -> void:
	var was := pen.at
	pen.at = was * Transform2D(tilt, Vector2.ONE * grow, 0.0, at)
	var r := word_box(text, fs)
	var w := fs * float(M.WORD_STAMP.ink)
	pen.box(r, P.PAPER)
	pen.frame(r.grow(-w * 0.8), P.RED, w)
	pen.frame(r.grow(-w * 2.3), P.RED, maxf(1.0, w * 0.35))
	pen.say(FONT, text, Vector2(-FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x * 0.5, fs * 0.36), fs, P.RED, 0, 1)
	pen.at = was


static func word_box(text: String, fs: int) -> Rect2:
	var z := Vector2(FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x, fs) + (M.WORD_STAMP.pad as Vector2) * fs * 2.0
	return Rect2(z * -0.5, z)


# '이걸로!' 도장 (고른 카드 위). px = 도장이 덮는 크기
static func pick_stamp(ci: CanvasItem, at: Vector2, px: float, grow: float, pen: Pen = null) -> void:
	var n := _pen(ci, pen)
	word_stamp(n, PICK_WORD, at, maxi(1, roundi(px * float(M.WORD_STAMP.pick))), grow, -0.24) # (칸이 아직 폭 0 인 첫 프레임)
	if pen == null:
		n.done()


# 손 그림: 검지를 위로 편 주먹 + 엄지 + 소매. at = 손가락 끝
static func draw_hand(ci: CanvasItem, at: Vector2, px: float, sleeve: Color, pen: Pen = null) -> void:
	var n := _pen(ci, pen)
	var was := n.at
	n.at = was * Transform2D(-0.32, Vector2.ONE * px / 100.0, 0.0, at)
	var ink := 6.0
	Box.poly(RID(), PackedVector2Array([Vector2(-22, 92), Vector2(34, 92), Vector2(40, 132), Vector2(-28, 132)]), sleeve, P.INK, ink, n)
	Box.poly(RID(), PackedVector2Array([
		Vector2(-10, 8), Vector2(-4, 0), Vector2(6, 0), Vector2(12, 8), Vector2(13, 44), Vector2(24, 40), Vector2(33, 47), Vector2(43, 47), Vector2(49, 58),
		Vector2(47, 78), Vector2(36, 98), Vector2(-20, 98), Vector2(-34, 74), Vector2(-42, 56), Vector2(-34, 48), Vector2(-24, 54), Vector2(-12, 66)]), P.SKIN, P.INK, ink, n)
	for x in [[Vector2(14, 46), Vector2(15, 64)], [Vector2(31, 50), Vector2(31, 66)]]:
		n.line(x[0], x[1], P.INK, 4.0)
	n.at = was
	if pen == null:
		n.done()
