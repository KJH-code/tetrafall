# 만화 화면이 같이 쓰는 그리기 함수 (노드 없음): 외침 글자 · 칭찬 도장 · 카드 딱지 · 집중선 · '이거!' 도장 · 손가락, 이름·색·조사 도움 함수.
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


static func card_name(id: String) -> String:
	return str(Table.CARDS.get(id, {}).get("name", id))


# 단 lv (1·2) 의 설명 한 줄 (서버 표)
static func card_desc(id: String, lv: int) -> String:
	var d: Array = Table.CARDS.get(id, {}).get("desc", [""])
	return str(d[clampi(lv - 1, 0, d.size() - 1)])


static func color_of(p: Dictionary) -> Color:
	return Coords.color(C.PLAYER_PALETTE[int(p.get("color", p.get("slot", 0))) % C.PLAYER_PALETTE.size()])


static func name_of(p: Dictionary) -> String:
	return str(p.get("nick", "")) if str(p.get("nick", "")) != "" else str(p.get("name", "?"))


# 이름 뒤 조사: 받침이 있으면 a, 없으면 b (한글이 아니면 b)
static func josa(word: String, a: String, b: String) -> String:
	if word == "":
		return b
	var o := word.unicode_at(word.length() - 1)
	return a if o >= 0xAC00 and o <= 0xD7A3 and (o - 0xAC00) % 28 != 0 else b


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
static func shout(ci: CanvasItem, text: String, at: Vector2, fs: float, col: Color, tilt := 0.0, white := true) -> void:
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


# 칭찬 도장 하나 ('승'): 겹테 동그라미, 조금씩 다르게 기움. on 거짓 = 빈 자리 (점선 동그라미)
static func win_stamp(ci: CanvasItem, at: Vector2, px: float, on: bool, i := 0, grow := 1.0, col := P.RED) -> void:
	var r := px * 0.5
	if not on:
		for a in 12:
			ci.draw_arc(at, r * 0.86, TAU * a / 12.0, TAU * (a + 0.55) / 12.0, 4, P.INK_SOFT, maxf(1.5, px * 0.045))
		return
	ci.draw_set_transform(at, (Box.rnd(i, 5) - 0.5) * 0.7, Vector2.ONE * grow)
	ci.draw_circle(Vector2.ZERO, r, P.PAPER)
	ci.draw_arc(Vector2.ZERO, r * 0.93, 0, TAU, 32, col, px * 0.09, true)
	ci.draw_arc(Vector2.ZERO, r * 0.76, 0, TAU, 28, col, maxf(1.0, px * 0.03), true)
	var fs := maxi(9, roundi(px * 0.56))
	var z := FONT.get_string_size("승", HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	ci.draw_string(FONT, Vector2(-z.x * 0.5, fs * 0.36), "승", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
	ci.draw_set_transform(Vector2.ZERO)


# 물건 딱지 한 장: 비뚤게 붙인 종이 + 그 카드 물건 그림. 2단 = 노란 종이, 다 쓴 카드 (left 0) = 회색에 가위표
static func sticker(ci: CanvasItem, at: Vector2, px: float, id: String, lv: int, left := -1, seed_n := 0) -> void:
	var tilt := (Box.rnd(seed_n, 3) - 0.5) * 0.34
	var r := Rect2(-px * 0.5, -px * 0.5, px, px)
	var ink := maxf(2.0, px * 0.075)
	ci.draw_set_transform(at, tilt)
	ci.draw_rect(Rect2(r.position + Vector2.ONE * px * 0.07, r.size), P.INK)
	ci.draw_rect(r, P.GREY if left == 0 else (P.YELLOW if lv >= 2 else P.PAPER))
	var t := Portrait.prop_tex(id)
	if t != null:
		ci.draw_texture_rect(t, r.grow(px * 0.02), false, Color(0.62, 0.62, 0.62) if left == 0 else Color.WHITE)
	else: # 그림이 아직 (또는 화면 없이) 면 이름 첫 글자
		var fs := maxi(9, roundi(px * 0.6))
		ci.draw_string(FONT, Vector2(-fs * 0.45, fs * 0.36), card_name(id).left(1), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, P.INK)
	ci.draw_rect(r, P.INK, false, ink, true)
	if left == 0:
		ci.draw_line(r.position + r.size * 0.16, r.end - r.size * 0.16, P.RED, px * 0.12, true)
		ci.draw_line(Vector2(r.end.x, r.position.y) + Vector2(-1, 1) * r.size * 0.16, Vector2(r.position.x, r.end.y) + Vector2(1, -1) * r.size * 0.16, P.RED, px * 0.12, true)
	ci.draw_set_transform(Vector2.ZERO)


# 집중선: 가운데 c 에서 바깥으로 벌어지는 쐐기 n 개. clip = 이 모양 안만 (쪽이 밀려 들어올 때 밖으로 안 삐져나오게)
static func rays(ci: CanvasItem, c: Vector2, r0: float, r1: float, n: int, col: Color, w := 0.045, seed_n := 0, clip := PackedVector2Array()) -> void:
	for i in n:
		var a := TAU * (i + 0.6 * Box.rnd(seed_n + i, 1)) / n
		var h := w * (0.5 + Box.rnd(seed_n + i, 2))
		var from := r0 * (0.8 + 0.5 * Box.rnd(seed_n + i, 4))
		var tri := PackedVector2Array([c + Vector2.from_angle(a) * from, c + Vector2.from_angle(a - h) * r1, c + Vector2.from_angle(a + h) * r1])
		for q in ([tri] if clip.is_empty() else Geometry2D.intersect_polygons(tri, clip)):
			ci.draw_colored_polygon(q, col)


# '이거!' 도장 (고른 카드 위): 두꺼운 겹테 동그라미
static func pick_stamp(ci: CanvasItem, at: Vector2, px: float, grow: float) -> void:
	ci.draw_set_transform(at, -0.24, Vector2.ONE * grow)
	ci.draw_circle(Vector2.ZERO, px * 0.5, P.PAPER)
	ci.draw_arc(Vector2.ZERO, px * 0.46, 0, TAU, 48, P.RED, px * 0.075, true)
	ci.draw_arc(Vector2.ZERO, px * 0.375, 0, TAU, 40, P.RED, px * 0.022, true)
	var fs := roundi(px * 0.33)
	var z := FONT.get_string_size("이거!", HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	ci.draw_string(FONT, Vector2(-z.x * 0.5, fs * 0.36), "이거!", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, P.RED)
	ci.draw_set_transform(Vector2.ZERO)


# 손 그림: 검지를 위로 편 주먹 + 엄지 + 소매. at = 손가락 끝
static func draw_hand(ci: CanvasItem, at: Vector2, px: float, sleeve: Color) -> void:
	ci.draw_set_transform(at, -0.32, Vector2.ONE * px / 100.0)
	var ink := 6.0
	var cuff := PackedVector2Array([Vector2(-22, 92), Vector2(34, 92), Vector2(40, 132), Vector2(-28, 132)])
	Box.poly(ci.get_canvas_item(), cuff, sleeve, P.INK, ink)
	var hand := PackedVector2Array([
		Vector2(-10, 8), Vector2(-4, 0), Vector2(6, 0), Vector2(12, 8), Vector2(13, 44), Vector2(24, 40), Vector2(33, 47), Vector2(43, 47), Vector2(49, 58),
		Vector2(47, 78), Vector2(36, 98), Vector2(-20, 98), Vector2(-34, 74), Vector2(-42, 56), Vector2(-34, 48), Vector2(-24, 54), Vector2(-12, 66)])
	Box.poly(ci.get_canvas_item(), hand, P.SKIN, P.INK, ink)
	for x in [[Vector2(14, 46), Vector2(15, 64)], [Vector2(31, 50), Vector2(31, 66)]]:
		ci.draw_line(x[0], x[1], P.INK, 4.0, true)
	ci.draw_set_transform(Vector2.ZERO)
