# 화면 공용 부품 (메뉴·대기실·창): 만화 말칸 — 흰 종이 + 굵은 먹 테 + 단단한 그림자, 조금 비뚤게 (2026-12-23 재혁, docs/remake/design.md 8절).
# 새 판은 S.paper(종류, seed), 도장은 S.stamp. 색·수치는 paper_config.gd, 그리기는 paper_box.gd·paper_kit.gd.
# pane()·hud_box()·glow_label()·g() 와 INK~GOOD 색은 아직 옛 모습인 판 중 HUD·결과 판 (ui/hud*.gd·results.gd·report_ui.gd — U2 가 바꿈) 만 씀:
# 그쪽이 StyleBoxFlat 으로 받고 밝은 글자를 올려서, 비치지 않는 먹판으로 둠
extends RefCounted

const C := preload("res://core/config.gd")
const Coords := preload("res://core/coords.gd")
const P := preload("res://ui/paper_config.gd")
const Box := preload("res://ui/paper_box.gd")
const Kit := preload("res://ui/paper_kit.gd")
const FONT := preload("res://assets/fonts/ui_font.tres")
# 본문 글꼴 (설명·표 숫자·안내 등): Noto Sans KR Regular 부분 집합 (tools/subset-body-font.mjs) + 대체 Black Han Sans·DejaVu 기호. 제목·버튼·이름·큰 숫자는 FONT
const BODY := preload("res://assets/fonts/body_font.tres")
const BODY_PATH := "res://assets/fonts/body_font.tres"
const FONT_PATH := "res://assets/fonts/ui_font.tres"

# 판 중 HUD·결과 판 색 (어두운 칸 위 밝은 글)
const INK := Color("060913")
const PANEL := Color("151d38")
const PANEL2 := Color("0a0f22")
const TEXT := Color("f4f6ff")
const DIM := Color("9fabcd")
const ACCENT := Color("ffd23a")
const ACCENT_D := Color("8a5c00")
const HOT := Color("ff4426")
const GOOD := Color("36d07a")
const SKEW := 0.18 # 평행사변형 기울기 (판 중 HUD 칸들) — StyleBoxFlat 기울기 = 높이 × 이 값

# 강조색을 쓴 것 기억 (restyle 이 그 자리에서 다시 칠함). [WeakRef, 종류, 인자]
const Opts_ := preload("res://core/opts.gd")
static var _reg: Array = []
# (W16) 구운 판 (ui/baked_panel.gd) 이 다시 굽는 때: 다시 칠한 횟수 · 등장 애니가 도는 동안 (ms 시각까지)
static var style_gen := 0
static var anim_until := 0


static func animating() -> bool:
	return Time.get_ticks_msec() < anim_until


static func _anim(sec: float) -> void:
	anim_until = maxi(anim_until, Time.get_ticks_msec() + int(sec * 1000.0) + 40)


# W53: 정리 한계를 살아 있는 수의 두 배 (최소 REG_MIN) 로 — 예전엔 4000 고정이라 방 입장마다 사라진 컨트롤의 WeakRef 가 ~17개씩 190번 입장 동안 쌓였음 (살아 있는 건 714 그대로, 객체 수만 +17/입장).
# 4000 으로 되돌리기 = --no-reg-prune
const REG_MIN := 1024
static var _reg_limit := REG_MIN
static var _reg_old = null # --no-reg-prune (처음 한 번만 읽음)


static func _keep(o: Object, kind: String, arg = null) -> void:
	_reg.append([weakref(o), kind, arg])
	if _reg_old == null:
		_reg_old = Opts_.args().has("--no-reg-prune")
	if _reg.size() > (4000 if _reg_old else _reg_limit): # 다시 만든 목록 (방 목록·색 칸 등) 이 쌓이면 사라진 것만 버림
		_reg = _reg.filter(func(r): return r[0].get_ref() != null)
		_reg_limit = maxi(REG_MIN, _reg.size() * 2)


# 기억한 테를 지금 강조색으로 다시 칠함
static func restyle() -> void:
	style_gen += 1
	var live: Array = []
	for r in _reg:
		var o = r[0].get_ref()
		if o == null:
			continue
		live.append(r)
		if r[1] == "border":
			o.border_color = alpha(g(), r[2])
	_reg = live


static func theme_id() -> String:
	var t = View.get("ui_theme")
	return str(t) if t != null and C.TITLE_THEMES.has(str(t)) else "crystal"


# 강조색 (예전 테마 빛 색 자리 — 네온을 없애 맵 테마와 무관하게 원색 둘)
static func g() -> Color:
	return P.YELLOW


static func g2() -> Color:
	return P.ORANGE


static func alpha(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, a)


static func theme_border(s: StyleBoxFlat, a := 1.0) -> StyleBoxFlat:
	s.border_color = alpha(g(), a)
	_keep(s, "border", a)
	return s


# ---------- 말칸 ----------

# 종이 판. kind: "pane"·"mine"·"go"·"danger"·"off"·"stamp" (+ "on"·"dup"·"note"·"flat" — paper_config KINDS). seed 가 같으면 비뚤어진 모양도 같음.
# scale = [테, 그림자] (P.BIG·MID·SMALL)
static func paper(kind := "pane", seed := 0, scale: Array = P.MID) -> StyleBox:
	var k: Array = P.KINDS.get(kind, P.KINDS.pane)
	var b := Box.new()
	b.kind = kind
	b.fill = k[0]
	b.ink = k[1]
	b.ink_w = scale[0]
	b.shadow = scale[1] if k[3] else Vector2.ZERO
	b.seed_n = seed
	b.pad(16, 12)
	return b


static func stamp(text: String, color := P.RED) -> Control:
	var s := Kit.Stamp.new()
	s.color = color
	s.text = text
	return s


# 옛 결과 판·보고 판 (밝은 글자를 올리는 곳) 바탕: 비치지 않는 먹판 + 종이색 테
static func pane(strip := true) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = P.INK
	s.border_color = P.PAPER
	s.set_border_width_all(4)
	s.set_content_margin_all(16)
	s.content_margin_left = 22 if strip else 16
	return s


# 판 중 HUD 칸 (밝은 글자): 먹판, accent_left 면 왼쪽 노랑 띠
static func hud_box(accent_left := false) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = P.INK
	if accent_left:
		s.border_width_left = 4
		s.border_color = P.YELLOW
	s.content_margin_left = 12
	s.content_margin_right = 12
	s.content_margin_top = 3
	s.content_margin_bottom = 3
	return s


# ---------- 버튼 ----------

# 글자 크기 → 말칸 굵기
static func scale_of(size: int) -> Array:
	return P.BIG if size >= P.FS_XL * 0.7 else (P.MID if size >= P.FS_M else P.SMALL)


# kind = "ghost" (흰 종이) | "go" (노랑, 주 버튼) | "big" (메뉴) | "on" (고른 칸, 먹) | "leave" (흰 종이 + 빨강 글) | "armed" (빨강) | "dup" (겹친 키). state = normal·hover·pressed·disabled
static func button_box(kind: String, state: String, _keep_it := true, seed := 0, scale: Array = P.SMALL) -> StyleBox:
	var pk: String = P.BUTTONS.get(kind, "pane")
	var b: StyleBox = paper("off" if state == "disabled" else pk, seed, scale)
	if state == "hover":
		b.fill = P.HOVER.get(pk, b.fill)
	b.pressed = state == "pressed"
	return b.pad(14, 5)


static func button_color(kind: String) -> Color:
	return P.RED if kind == "leave" else (P.KINDS[P.BUTTONS.get(kind, "pane")][2] as Color)


static func style_button(b: Button, kind := "ghost", size := 16) -> Button:
	var seed := absi(hash(b.text)) % 997
	for st in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
		var key: String = "normal" if st == "focus" else ("pressed" if st == "hover_pressed" else str(st))
		b.add_theme_stylebox_override(st, button_box(kind, key, false, seed, scale_of(size)))
	var fg := button_color(kind)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(c, fg)
	b.add_theme_color_override("font_disabled_color", P.INK_SOFT)
	b.add_theme_font_size_override("font_size", size)
	b.add_theme_constant_override("outline_size", 0)
	b.focus_mode = Control.FOCUS_NONE
	return b


# 버튼 안 여백 (가로 h · 세로 v): 모든 상태에
static func pad(b: Control, h: float, v: float) -> Control:
	for st in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
		var sb = b.get_theme_stylebox(st) if b.has_theme_stylebox_override(st) else null
		if sb is Box:
			sb.pad(h, v)
	return b


static func button(text: String, cb: Callable, kind := "ghost", size := 16) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	return style_button(b, kind, size)


# 켬/끔 버튼 (체크 상자 자리): 켜면 먹 바탕. toggled 신호로 알림, 밖에서 맞출 땐 set_toggle
static func toggle(cb: Callable, size := P.FS_S, words := ["끔", "켬"]) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.set_meta("words", words)
	b.set_meta("size", size)
	b.toggled.connect(func(on):
		_show_toggle(b)
		cb.call(on))
	_show_toggle(b)
	return b


static func _show_toggle(b: Button) -> void:
	var on := b.button_pressed
	b.text = str(b.get_meta("words")[1 if on else 0])
	if b.get_meta("kind", "") != ("on" if on else "ghost"):
		b.set_meta("kind", "on" if on else "ghost")
		style_button(b, "on" if on else "ghost", b.get_meta("size"))
		b.add_theme_stylebox_override("pressed", button_box("on", "normal", false, 3)) # 눌린 채 (켬) 로 있어도 내려앉지 않음
		b.add_theme_stylebox_override("hover_pressed", button_box("on", "hover", false, 3))


static func set_toggle(b: Button, on: bool) -> void:
	if b.button_pressed != on:
		b.set_pressed_no_signal(on)
	_show_toggle(b)


# 여럿 중 하나 (난이도·화질·탭): 고른 것만 먹 바탕. 모양이 바뀔 때만 다시 칠함
static func choose(btns: Dictionary, picked, size := P.FS_S, pad_hv := Vector2(10, 4)) -> void:
	for k in btns:
		var kind := "on" if k == picked else "ghost"
		var b: Button = btns[k]
		if b.get_meta("kind", "") != kind:
			b.set_meta("kind", kind)
			style_button(b, kind, size)
			pad(b, pad_hv.x, pad_hv.y)


# ---------- 글 ----------

# 결과 판 큰 글 (어두운 판 위): 먹 외곽선만, 빛 없음
static func glow_label(text: String, size := 20, color := Color.WHITE, glow := 6) -> Label:
	var l := label(text, size, color)
	l.add_theme_color_override("font_outline_color", P.INK)
	l.add_theme_constant_override("outline_size", glow)
	return l


# 종이 위 제목 (Black Han Sans, 먹)
static func title(text: String, size := P.FS_M, color := P.INK) -> Label:
	return label(text, size, color)


# 종이 위 본문 (Noto, 먹). 짧게 쓸 것
static func note(text: String, size := P.FS_BODY, color := P.INK) -> Label:
	return body_label(text, size, color)


# 본문 글꼴로 (JS system-ui 자리): Label·CheckBox·Button 은 font, RichTextLabel 은 normal_font
static func body(c: Control) -> Control:
	c.add_theme_font_override("normal_font" if c is RichTextLabel else "font", BODY)
	return c


static func body_label(text: String, size := 14, color := DIM) -> Label:
	var l := label(text, size, color)
	l.add_theme_font_override("font", BODY)
	return l


static func label(text: String, size := 14, color := DIM) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


static var _spaced := {}
static func spaced(px: int, body := false) -> FontVariation:
	var k := "%d%s" % [px, "b" if body else ""]
	if not _spaced.has(k):
		var f := FontVariation.new()
		f.base_font = BODY if body else FONT
		f.spacing_glyph = px
		_spaced[k] = f
	return _spaced[k]


# 글자 칸: 종이 + 먹 테 (그림자 없음), 커서가 들어가면 내 것 노랑. 포커스면 게임 키를 막는 건 ui.gd 가 한 곳에서 (PlayerInput.ui_blocking)
static func line_edit(placeholder: String, size := 16, max_len := 0) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	if max_len > 0:
		e.max_length = max_len
	e.add_theme_font_size_override("font_size", size)
	for c in ["font_color", "caret_color", "font_selected_color"]:
		e.add_theme_color_override(c, P.INK)
	e.add_theme_color_override("selection_color", P.ORANGE)
	e.add_theme_color_override("font_placeholder_color", P.INK_SOFT)
	var seed := absi(hash(placeholder)) % 997
	for st in [["normal", "flat"], ["focus", "note"], ["read_only", "off"]]:
		e.add_theme_stylebox_override(st[0], paper(st[1], seed, P.SMALL).pad(10, 5))
	return e


# 슬라이더: 먹 줄 + 지난 칸 주황, 손잡이 = 먹 테 두른 노랑 네모
static func style_slider(sl: HSlider) -> void:
	for it in [["slider", P.PAPER], ["grabber_area", P.ORANGE], ["grabber_area_highlight", P.ORANGE]]:
		var s := StyleBoxFlat.new()
		s.bg_color = it[1]
		s.border_color = P.INK
		s.set_border_width_all(2)
		s.content_margin_top = 5
		s.content_margin_bottom = 5
		sl.add_theme_stylebox_override(it[0], s)
	for it in [["grabber", P.YELLOW], ["grabber_highlight", P.MINE], ["grabber_disabled", P.GREY]]:
		sl.add_theme_icon_override(it[0], _knob(it[1]))


static func _knob(c: Color) -> ImageTexture:
	var img := Image.create(14, 24, false, Image.FORMAT_RGBA8)
	img.fill(P.INK)
	img.fill_rect(Rect2i(3, 3, 8, 18), c)
	return ImageTexture.create_from_image(img)


# 체크 상자 (연습 창): 먹 테 종이 네모, 켜면 먹으로 채운 속
const CHECK_PX := 18


static func _check_icon(on: bool, ink := P.INK) -> ImageTexture:
	var img := Image.create(CHECK_PX, CHECK_PX, false, Image.FORMAT_RGBA8)
	img.fill(ink)
	img.fill_rect(Rect2i(3, 3, CHECK_PX - 6, CHECK_PX - 6), P.PAPER)
	if on:
		img.fill_rect(Rect2i(5, 5, CHECK_PX - 10, CHECK_PX - 10), P.RED)
	return ImageTexture.create_from_image(img)


static func style_check(c: CheckBox, size := 13) -> CheckBox:
	c.add_theme_icon_override("unchecked", _check_icon(false))
	c.add_theme_icon_override("checked", _check_icon(true))
	c.add_theme_icon_override("unchecked_disabled", _check_icon(false, P.INK_SOFT))
	c.add_theme_icon_override("checked_disabled", _check_icon(true, P.INK_SOFT))
	c.add_theme_font_size_override("font_size", size)
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		c.add_theme_color_override(k, P.INK)
	c.add_theme_constant_override("h_separation", 8)
	var sb := StyleBoxEmpty.new()
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	for st in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
		c.add_theme_stylebox_override(st, sb)
	c.focus_mode = Control.FOCUS_NONE
	return c


# 고르기 목록·숫자 칸 (연습 창)
static func style_option(o: OptionButton, size := P.FS_BODY) -> OptionButton:
	o.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	style_button(o, "ghost", size)
	pad(o, 10, 3)
	o.add_theme_color_override("font_color", P.INK)
	var pop := o.get_popup()
	pop.add_theme_stylebox_override("panel", paper("flat", 5, P.SMALL).pad(8, 8))
	var hv := StyleBoxFlat.new()
	hv.bg_color = P.YELLOW
	pop.add_theme_stylebox_override("hover", hv)
	for k in ["font_color", "font_hover_color"]:
		pop.add_theme_color_override(k, P.INK)
	pop.add_theme_font_size_override("font_size", size)
	return o


# 스크롤 막대: 바탕 없이 먹 막대만
static func style_scroll(s: ScrollContainer) -> void:
	var bar := s.get_v_scroll_bar()
	bar.add_theme_stylebox_override("scroll", StyleBoxEmpty.new())
	for st in [["grabber", P.INK], ["grabber_highlight", P.RED], ["grabber_pressed", P.RED]]:
		var b := StyleBoxFlat.new()
		b.bg_color = st[1]
		b.content_margin_left = P.SCROLL_W * 0.5
		b.content_margin_right = P.SCROLL_W * 0.5
		bar.add_theme_stylebox_override(st[0], b)
	bar.custom_minimum_size.x = P.SCROLL_W


# 숫자 칸 (연습 창 피해 %)
static func style_spin(s: SpinBox) -> SpinBox:
	var e := s.get_line_edit()
	for st in [["normal", "flat"], ["focus", "note"], ["read_only", "off"]]:
		e.add_theme_stylebox_override(st[0], paper(st[1], 7, P.SMALL).pad(8, 3))
	for c in ["font_color", "caret_color", "font_selected_color"]:
		e.add_theme_color_override(c, P.INK)
	for c in ["up_icon_modulate", "up_hover_icon_modulate", "up_pressed_icon_modulate", "down_icon_modulate", "down_hover_icon_modulate", "down_pressed_icon_modulate"]:
		s.add_theme_color_override(c, P.INK)
	return s


# ---------- 움직임 ----------

# 움직임 줄이기·그래픽 낮춤 (등장 애니 끔)
static func reduced() -> bool:
	return bool(View.settings.get("reducedMotion", false)) or bool(View.settings.get("lowGfx", false))


# 옆에서 미끄러져 들어옴 (JS dock-in .22s 30px · slide-left .18s -30px): 위치는 컨테이너·_place 가 정해서 투명도 + 잠깐 옆으로 비킴 (그리기 변환)
static func slide_in(c: CanvasItem, dx: float) -> void:
	_anim(0.22)
	c.modulate.a = 0.0
	var tw := c.create_tween()
	tw.tween_property(c, "modulate:a", 1.0, 0.22).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)


# 등장 애니: 나타남 (JS open-down .22s ease-out — 위치는 컨테이너가 정해 투명도만)
static func pop_down(c: CanvasItem) -> void:
	_anim(0.22)
	c.modulate.a = 0.0
	var tw := c.create_tween()
	tw.tween_property(c, "modulate:a", 1.0, 0.22).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)


# 매 프레임 쓰는 글자 색·크기 (W12 성능): 같은 값이면 안 씀 — add_theme_*_override 는 같은 값이어도 '테마 바뀜' 알림 →
# 글자 모양 다시 잡기·최소 크기·다시 배치 (판 중 아래 판 8명 × 5번 + 큰 글자·내 % 가 프레임마다). ui/hud.gd·hud_extra.gd 가 씀, 테스트 tests/test_perf.gd
static func ov_color(c: Control, name: StringName, v: Color) -> void:
	if not c.has_theme_color_override(name) or c.get_theme_color(name) != v:
		c.add_theme_color_override(name, v)


static func ov_font_size(c: Control, name: StringName, v: int) -> void:
	if not c.has_theme_font_size_override(name) or c.get_theme_font_size(name) != v:
		c.add_theme_font_size_override(name, v)
