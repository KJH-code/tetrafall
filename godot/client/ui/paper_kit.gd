# 만화 부품: 글자마다 색·기울기가 다른 로고, 도장, 켬/끔 버튼, 해설 칸. 색·수치는 paper_config.gd, 말칸은 paper_box.gd
extends RefCounted

const P := preload("res://ui/paper_config.gd")
const Box := preload("res://ui/paper_box.gd")
const FONT := preload("res://assets/fonts/ui_font.tres")


# 로고 (기준 그림 mock/ui.gd): 그림자 → 먹 외곽선 → 흰 외곽선 → 색. 크기는 글자 px (fs) 로
class Logo extends Control:
	var fs := P.LOGO_FS:
		set(v):
			fs = v
			custom_minimum_size = extent(v)
			size = custom_minimum_size
			queue_redraw()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = extent(fs)

	static func _w(ch: String, f: float) -> float:
		return FONT.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(f)).x

	static func extent(f: float) -> Vector2:
		var x := 0.0
		for ch in P.LOGO:
			x += _w(ch, f) + f * P.LOGO_GAP
		return Vector2(x + f * 0.12, f * 1.25)

	func _draw() -> void:
		var k := fs / P.LOGO_FS
		var n := roundi(fs)
		for pass_i in 2: # 그림자를 먼저 다 깔아 앞 글자 위로 안 올라오게
			var x := fs * 0.06
			for i in P.LOGO.length():
				var ch := P.LOGO[i]
				var w := _w(ch, fs)
				var c := Vector2(x + w * 0.5, fs * 0.6 + P.LOGO_DY[i] * k)
				var o := Vector2(-w * 0.5, fs * 0.36)
				if pass_i == 0:
					draw_set_transform(c + P.LOGO_SHADOW * k, P.LOGO_TILT[i])
					draw_string_outline(FONT, o, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, n, roundi(P.LOGO_INK * k), P.INK)
				else:
					draw_set_transform(c, P.LOGO_TILT[i])
					draw_string_outline(FONT, o, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, n, roundi(P.LOGO_INK * k), P.INK)
					draw_string_outline(FONT, o, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, n, roundi(P.LOGO_WHITE * k), Color.WHITE)
					draw_string(FONT, o, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, n, P.LOGO_COLORS[i])
				x += w + fs * P.LOGO_GAP
		draw_set_transform(Vector2.ZERO)


# 도장: 겹테 + 글, 기울고 잉크가 군데군데 덜 묻음 (바탕색 점 — 놓인 종이 색 back)
class Stamp extends Control:
	var text := "":
		set(v):
			text = v
			_fit()
	var color := P.RED:
		set(v):
			color = v
			queue_redraw()
	var fs := P.FS_L:
		set(v):
			fs = v
			_fit()
	var tilt := P.STAMP_TILT
	var back := P.PAPER

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _fit() -> void:
		var z := FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		custom_minimum_size = Vector2(z.x, fs * 1.15) + (P.STAMP_PAD + Vector2.ONE * P.STAMP_W * 2.0) * 2.0 * clampf(fs / float(P.FS_XL), 0.5, 2.0)
		size = custom_minimum_size
		queue_redraw()

	func _draw() -> void:
		var m := custom_minimum_size
		draw_set_transform(size * 0.5, tilt)
		var k := clampf(fs / float(P.FS_L), 0.6, 1.6)
		var r := Rect2(-m * 0.5, m).grow(-P.STAMP_W * k)
		draw_rect(r, back)
		draw_rect(r, color, false, P.STAMP_W * k, true)
		draw_rect(r.grow(-P.STAMP_W * 1.6 * k), color, false, maxf(1.0, P.STAMP_W * 0.35 * k), true)
		var z := FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		draw_string(FONT, Vector2(-z.x * 0.5, fs * 0.36), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)
		for i in P.STAMP_SPECKS: # 잉크가 덜 묻은 자리는 테두리에만 (글자는 또렷하게)
			var u := Box.rnd(i, 1)
			var edge := (Box.rnd(i, 2) - 0.5) * P.STAMP_W * 2.0 * k
			var top := 1.0 if i % 4 < 2 else -1.0
			var at := Vector2(lerpf(r.position.x, r.end.x, u), r.size.y * 0.5 * top + edge) if i % 2 == 0 else Vector2(r.size.x * 0.5 * top + edge, lerpf(r.position.y, r.end.y, u))
			draw_circle(at, lerpf(0.5, 1.7, Box.rnd(i, 3)) * k, back)
		draw_set_transform(Vector2.ZERO)


# 하늘 그림 (화면 가득): roof_stage.gd 가 없을 때 메뉴·대기실 뒤
static func sky() -> ColorRect:
	var r := ColorRect.new()
	var m := ShaderMaterial.new()
	m.shader = load("res://ui/paper_sky.gdshader")
	for kv in [["base", P.SKY_BASE], ["dotc", P.SKY_DOT], ["city", P.SKY_CITY], ["city2", P.SKY_CITY2], ["win", P.SKY_WIN], ["floor_c", P.SKY_FLOOR], ["line_c", P.SKY_LINE], ["ink", P.INK]]:
		m.set_shader_parameter(kv[0], kv[1])
	r.material = m
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.resized.connect(func(): m.set_shader_parameter("px", r.size))
	return r


# 창 뒤 화면 덮기: 비치는 판 대신 먹 망점 (작은 무늬를 이어 붙임 — 그리기 한 번)
static func tone() -> TextureRect:
	if _tone_tex == null:
		var n := P.TONE_PX
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		for y in n:
			for x in n:
				var d := INF
				for c in [Vector2.ZERO, Vector2(n, 0), Vector2(0, n), Vector2(n, n), Vector2(n, n) * 0.5]:
					d = minf(d, Vector2(x + 0.5, y + 0.5).distance_to(c))
				img.set_pixel(x, y, Color(P.INK, clampf(P.TONE_R - d + 0.5, 0.0, 1.0)))
		_tone_tex = ImageTexture.create_from_image(img)
	var t := TextureRect.new()
	t.texture = _tone_tex
	t.stretch_mode = TextureRect.STRETCH_TILE
	t.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	t.mouse_filter = Control.MOUSE_FILTER_STOP
	return t


static var _tone_tex: ImageTexture = null
