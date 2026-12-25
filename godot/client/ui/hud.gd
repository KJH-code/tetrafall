# 판 HUD (기준 그림 docs/remake/look-fight.jpg): 아래 사람 칸 (얼굴 + 큰 % + 카드 딱지), 위 점수 칸, 오른쪽 아래 F·R, 오른쪽 위 킬 말칸, 조준점 둘레 대시 쿨,
# 관전·유령 투하 안내, 카운트다운. 화면 가운데 60% 에는 글을 안 둠 (카운트다운 숫자 빼고). 수치 match_config.gd, 배치 계산 ui_calc.gd plate_layout
extends Control
const HProf := preload("res://core/prof.gd")

const C := preload("res://core/config.gd")
const S := preload("res://ui/ui_style.gd")
const P := preload("res://ui/paper_config.gd")
const M := preload("res://ui/match_config.gd")
const Box := preload("res://ui/paper_box.gd")
const Cards := preload("res://ui/cards_ui.gd")
const Portrait := preload("res://ui/portrait.gd")
const Hats := preload("res://chars/hats.gd")
const U := preload("res://ui/ui_calc.gd")
const Coords := preload("res://core/coords.gd")
const Prefs := preload("res://ui/ui_prefs.gd")
const Keys := preload("res://core/keys.gd")
const HudExtra := preload("res://ui/hud_extra.gd") # 아래 판이 없을 때 (연습) 내 % 자리 (STACK.corner_x·corner_bottom)
const SpecCam := preload("res://world/spec_cam.gd") # c11: 관전 안내 띠 접기 (SPEC.hint_ms·hint_full)

const TEAM_KO := {"red": "빨강", "blue": "파랑"}
const TEAM_COL := {"red": P.RED, "blue": P.BLUE}
const CAUSE_KO := {"crush": "납작", "fall": "추락", "lava": "용암에 풍덩", "hp": "기절", "train": "전철에 쾅", "mud": "시멘트에 꽁꽁"}

var kill_events := false # 서버가 'kill' 을 보내면 킬 말칸은 그것으로
var killed := {} # 나를 죽인 것 {by, byName, cause, weapon}

var score_bar: HBoxContainer
var score_key := "" # 점수 칸 내용 열쇠 — 같으면 다시 안 만듦
var score_panel: PanelContainer # 위 점수 칸. ui.gd 가 화면 뿌리로 옮김
var cards_row: Control # 아래 사람 칸 줄
var cards := {} # id → {panel: Plate, col}
var cards_over: Array[Over] = [] # 사람 칸 위 먹 테·글
var cards_key := ""
var feed: VBoxContainer
var feed_round = null # 지금 킬 말칸이 어느 판 것인지
var feed_drop := 0.0 # 렉 알림이 떠 있으면 그만큼 아래로 (ui.gd)
var skills: Control # F·R 칸 두 장의 받침
var slab_f: Slab
var slab_r: Slab
var damage_label: Shout # 아래 판이 없을 때 (연습) 내 %
var spec_box: PanelContainer
var spec_label: Label
var big: Shout
var rule: Control # 카운트다운 동안 이기는 법 한 줄 (처음 보는 맵이면 그림 한 칸도)
var rule_key: Array = [] # [맵 id, 판 번호, 처음 보나]
var big_until := -1.0
var ring: Control
var ghost_ring: Control # 유령 투하 조준 원: 쿨이면 회색이 시계 방향으로 차오름, 안 되는 걸 누르면 흔들림
var ghost_hint: Label # 처음 죽었을 때 한 번만 (GHOST_HINT_MS)
var ghost_hint_until := -1.0 # -1 = 아직 안 보여 줌
var spec_hint_at := 0.0 # c11: 관전 안내의 조작 줄을 마지막으로 펼친 시각 (Net.now_ms)
var spec_hint_key = null # 지난 프레임의 [대상 있음, 대상 id, 전체 보기, 거리, 전체 보기 거리] (관전이 아니면 null)
var ghost_fill := 1.0
var ghost_ready := true
var rig = null # G1 카메라 (world/cam_rig.gd — 관전 전체 보기·하늘 시점·안 되는 투하 시각)


# 외침 글자 노드 (카운트다운·시작!·내 %): 자리 = 글자 가운데
class Shout extends Control:
	var text := "":
		set(v):
			if v != text:
				text = v
				queue_redraw()
	var fs := 100.0
	var color := P.YELLOW
	var tilt := -0.05

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if text != "":
			Cards.sfx(self, text, Vector2.ZERO, fs, color, tilt)

	func pop(from: float) -> void:
		scale = Vector2.ONE * from
		create_tween().tween_property(self, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


# 아래 사람 칸 하나: 왼쪽 그 사람 색 칸에 얼굴, 오른쪽 이름과 큰 %, 위에 붙인 카드 딱지
class Plate extends Control:
	var k := 1.0
	var seed_n := 0
	var me := false
	var col := Color.RED
	var who := ""
	var pct := 0.0
	var word := "" # % 대신 쓸 글 (KO·남은 HP)
	var dead := false
	var away := false
	var watch := false # 관전 중 보는 사람
	var face: Texture2D = null
	var own: Array = [] # 카드 [[id, 단, 남은 횟수], …]
	var jolt := 0.0
	var box: StyleBox
	var key: Array = []
	var over: Array[Over] = [] # 줄 위에 얹는 먹 테·글 (여덟 칸을 한 번에)

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func setup(n: int, scale_k: float, mine: bool, c: Color, nm: String) -> Plate:
		seed_n = n
		k = scale_k
		me = mine
		col = c
		who = nm
		box = S.paper("pane", 11 + n * 5, [4.5 * k, Vector2(6, 7) * k])
		return self

	# 바뀐 것이 있을 때만 다시 그림
	func put(v: Array) -> void:
		v.append(v[6].map(func(c): return Portrait.prop_tex(str(c[0])))) # 딱지 그림은 늦게 옴 — 오면 다시 그림
		if v == key:
			return
		key = v
		if float(v[0]) > pct and not v[2]:
			var tw := create_tween() if is_inside_tree() else null
			if tw != null:
				tw.tween_method(_jolt, 1.0, 0.0, M.PLATE.jolt).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
		pct = float(v[0])
		word = str(v[1])
		dead = v[2]
		away = v[3]
		watch = v[4]
		face = v[5]
		own = v[6]
		queue_redraw()
		for o in over:
			o.queue_redraw()

	# 맞은 순간 % 만 커졌다 돌아옴 → 글만 다시 그림
	func _jolt(x: float) -> void:
		jolt = x
		for o in over:
			if not o.ink:
				o.queue_redraw()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var ci := get_canvas_item()
		box.fill = P.GREY if dead else (P.YELLOW if watch else (P.MINE if me else P.PAPER))
		var bat := Cards.Pen.new(self) # 종이·색 칸·망점·얼굴을 한 번에
		box.put(ci, r, bat)
		var cell := face_cell()
		bat.fill(cell, col.lerp(P.GREY, 0.75) if dead else col)
		Box.dot_field(ci, Rect2(0, size.y * 0.42, text_x(), size.y * 0.58), P.INK, 6.5 * k, 0.3 * k, 2.9 * k, cell, bat)
		if face != null:
			var x1: float = size.x * M.PLATE.face[1]
			var fs := size.y * float(M.PLATE.face_zoom)
			var fr := Rect2(Vector2((text_x() + x1) * 0.25 - fs * 0.5 + 2.0 * k, size.y - fs * 0.99), Vector2(fs, fs))
			bat.picture(face, fr, Color(0.5, 0.5, 0.5) if dead else Color.WHITE, cell)
		bat.done()

	# 얼굴 칸 네 꼭짓점 (왼쪽 위부터)
	func face_cell() -> PackedVector2Array:
		var q: PackedVector2Array = box.corners(Rect2(Vector2.ZERO, size))
		return PackedVector2Array([q[0], q[0].lerp(q[1], M.PLATE.face[0]), q[3].lerp(q[2], M.PLATE.face[1]), q[3]])

	func text_x() -> float:
		return size.x * float(M.PLATE.face[0])

	# 글 자리의 가운데 (%·KO)
	func mid() -> Vector2:
		var left := text_x() + 4.0 * k
		return Vector2(left + (size.x - left - 8.0 * k) * 0.5, size.y * 0.64)

	# 얼굴 위의 먹 테 + KO 네모 (줄 좌표로 bat 에 모음)
	func put_ink(ci: RID, bat: Box.Batch) -> void:
		var cell := face_cell()
		bat.line(position + cell[1], position + cell[2], P.INK, 4.0 * k)
		var to := Transform2D(0.0, position)
		Box.poly(ci, to * box.corners(Rect2(Vector2.ZERO, size)), Color(0, 0, 0, 0), P.INK, box.ink_w, bat)
		if dead:
			var kf: float = M.PLATE.ko * k
			var z := Cards.FONT.get_string_size("KO", HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(kf))
			var a := Vector2(z.x * 0.5 + 8.0 * k, kf * 0.56)
			Box.poly(ci, Transform2D(-0.1, position + mid()) * PackedVector2Array([-a, Vector2(a.x, -a.y), a, Vector2(-a.x, a.y)]), Color(0, 0, 0, 0), P.RED, 3.5 * k - P.FEATHER, bat)

	func put_name(ci: CanvasItem) -> void:
		var left := text_x() + 4.0 * k
		var w := size.x - left - 8.0 * k
		var nf := P.fs(M.PLATE.name, k)
		var nm := Cards.fit_text(Cards.FONT, "연결 끊김" if away else who, nf, w)
		ci.draw_string(Cards.FONT, position + Vector2(left, 8.0 * k + nf * 0.92), nm, HORIZONTAL_ALIGNMENT_CENTER, w, nf, P.INK_SOFT if away else P.INK)

	func put_pct(ci: CanvasItem) -> void:
		if dead:
			var kf: float = M.PLATE.ko * k
			ci.draw_set_transform(position + mid(), -0.1)
			ci.draw_string(Cards.FONT, Vector2(-Cards.FONT.get_string_size("KO", HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(kf)).x * 0.5, kf * 0.36), "KO", HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(kf), P.RED)
			return
		var t := word if word != "" else "%d%%" % int(pct)
		var w := size.x - text_x() - 12.0 * k
		var pf := roundi(M.PLATE.pct * k)
		while pf > 14 and Cards.FONT.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, pf).x > w:
			pf -= 1
		var z := Cards.FONT.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, pf)
		ci.draw_set_transform(position + mid(), jolt * -0.08, Vector2.ONE * (1.0 + jolt * float(M.PLATE.jolt_k)))
		ci.draw_string(Cards.FONT, Vector2(-z.x * 0.5, pf * 0.38), t, HORIZONTAL_ALIGNMENT_LEFT, -1, pf, M.pct_color(pct))

	func put_stickers(ci: CanvasItem, pen: Cards.Pen) -> void:
		var x0 := text_x()
		var sp: float = M.PLATE.sticker * k
		var room := size.x - x0 - sp * 0.3
		var step := minf(M.PLATE.sticker_step * k, room / maxf(1.0, own.size()))
		for i in own.size():
			var c: Array = own[i]
			Cards.sticker(ci, position + Vector2(x0 + sp * 0.55 + i * step, -sp * (float(M.PLATE.sticker_up) - 0.5) + (Box.rnd(i, seed_n) - 0.5) * 5.0 * k), sp, str(c[0]), int(c[1]), int(c[2]) if c.size() > 2 else -1, seed_n * 7 + i, pen)


# 사람 칸 줄 위에 한 번에 얹는 것: ink = 먹 테·KO 네모·딱지, 아니면 글. 칸마다 따로 그리면 그림이 번갈아 바뀌어 칸 하나가 그리기 다섯 번이었음 (8명 40 → 20번 안)
class Over extends Control:
	var ink := false

	func _init(is_ink: bool) -> void:
		ink = is_ink
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var row := get_parent().get_children().filter(func(c): return c is Plate) # 얹은 것 자신은 internal 이라 안 들어옴
		if ink:
			var pen := Cards.Pen.new(self)
			for p in row:
				p.put_ink(get_canvas_item(), pen)
			for p in row:
				p.put_stickers(self, pen)
			pen.done()
			return
		for p in row:
			p.put_name(self)
		for p in row:
			p.put_pct(self)
		draw_set_transform(Vector2.ZERO)


# F·R 칸: 준비되면 노란 종이, 아니면 흰 종이에 빨간 망점이 아래부터 차오름
class Slab extends Control:
	var k := 1.0
	var letter := "F"
	var fill := 0.0
	var full := false
	var dim := false # 준비됐지만 지금 쓸 대상이 없음
	var why := "" # 못 쓴 까닭 (잠깐)
	var tilt := 0.0
	var box: StyleBox

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func setup(n: int) -> Slab:
		tilt = M.SLAB.tilt[n]
		box = S.paper("pane", 131 + n * 3, P.MID)
		return self

	# 눌렀지만 안 나감: 좌우로 한 번 움찔
	func flinch() -> void:
		if not is_inside_tree():
			return
		pivot_offset = size * 0.5
		rotation = 0.22
		create_tween().tween_property(self, "rotation", 0.0, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	func put(f: float, on: bool, ch: String, why_: String, off := false) -> void:
		f = clampf(f, 0.0, 1.0)
		if absf(f - fill) < 0.004 and on == full and ch == letter and why_ == why and off == dim:
			return
		if on and not full and is_inside_tree():
			pivot_offset = size * 0.5
			scale = Vector2.ONE * 1.28
			create_tween().tween_property(self, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		fill = f
		full = on
		letter = ch
		why = why_
		dim = off
		queue_redraw()

	func _draw() -> void:
		if size.x < 8.0:
			return
		var r := Rect2(size * -0.5, size)
		var ci := get_canvas_item()
		draw_set_transform(size * 0.5, tilt)
		box.ink_w = P.MID[0] * k
		box.shadow = P.SMALL[1] * k
		box.fill = P.YELLOW if full and not dim else (P.GREY if dim else P.PAPER)
		box.draw(ci, r)
		if not full and fill > 0.0:
			var q: PackedVector2Array = box.corners(r)
			var inner := Geometry2D.offset_polygon(q, -box.ink_w * 0.5)
			var h := size.y * fill
			if not inner.is_empty():
				Box.dot_field(ci, Rect2(r.position + Vector2(0, size.y - h), Vector2(size.x, h)), P.RED, 7.5 * k, 1.2 * k, 5.2 * k, inner[0])
			Box.poly(ci, q, Color(0, 0, 0, 0), P.INK, box.ink_w)
		var fs := roundi(M.SLAB.fs * k)
		while fs > 12 and Cards.FONT.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > size.x * 0.8:
			fs -= 1
		var z := Cards.FONT.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		if not full:
			draw_string_outline(Cards.FONT, Vector2(-z.x * 0.5, fs * 0.36), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, roundi(9 * k), P.PAPER)
		draw_string(Cards.FONT, Vector2(-z.x * 0.5, fs * 0.36), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, P.INK_SOFT if dim else P.INK)
		if why != "":
			var ws := P.fs(M.SLAB.why, k)
			var wz := Cards.FONT.get_string_size(why, HORIZONTAL_ALIGNMENT_LEFT, -1, ws)
			var wr := Rect2(size.x * 0.5 - wz.x - 16.0 * k, -size.y * 0.5 - ws * 2.0, wz.x + 16.0 * k, ws * 1.5)
			draw_rect(wr, P.RED)
			draw_rect(wr, P.INK, false, 3.0 * k)
			draw_string(Cards.FONT, wr.position + Vector2(8.0 * k, ws * 1.08), why, HORIZONTAL_ALIGNMENT_LEFT, -1, ws, P.PAPER)
		draw_set_transform(Vector2.ZERO)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	score_bar = HBoxContainer.new()
	score_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	score_panel = PanelContainer.new()
	score_panel.add_theme_stylebox_override("panel", S.paper("pane", 23, [4.0, Vector2(4, 5)]).pad(20, 3))
	score_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	score_panel.add_child(score_bar)
	score_panel.name = "ScorePanel"
	add_child(score_panel)

	feed = VBoxContainer.new()
	feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	feed.add_theme_constant_override("separation", int(M.FEED.gap))
	add_child(feed)

	ring = Control.new()
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ring.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ring.draw.connect(_draw_ring)
	add_child(ring)

	cards_row = Control.new()
	cards_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(cards_row)
	for ink in [true, false]:
		cards_over.append(Over.new(ink))
		cards_row.add_child(cards_over[-1], false, Node.INTERNAL_MODE_BACK) # 늘 칸들 위

	skills = Control.new()
	skills.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slab_f = Slab.new().setup(0)
	slab_r = Slab.new().setup(1)
	skills.add_child(slab_f)
	skills.add_child(slab_r)
	add_child(skills)
	damage_label = Shout.new()
	add_child(damage_label)

	spec_label = S.title("", P.FS_S)
	spec_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	spec_box = PanelContainer.new()
	spec_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spec_box.add_theme_stylebox_override("panel", S.paper("note", 27, P.SMALL).pad(16, 6))
	spec_box.add_child(spec_label)
	spec_box.visible = false
	add_child(spec_box)
	ghost_ring = Control.new()
	ghost_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ghost_ring.size = Vector2(30, 30)
	ghost_ring.draw.connect(_draw_ghost)
	add_child(ghost_ring)
	ghost_hint = S.title("클릭: 블록 떨어뜨리기", P.FS_S)
	ghost_hint.add_theme_stylebox_override("normal", S.paper("pane", 29, P.SMALL).pad(12, 4))
	ghost_hint.visible = false
	add_child(ghost_hint)

	rule = Control.new()
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.visible = false
	rule.draw.connect(_draw_rule)
	add_child(rule)
	big = Shout.new()
	big.visible = false
	add_child(big)

	Store.game_event.connect(_on_event)
	Store.state_changed.connect(_on_state)


func _player_color(p: Dictionary) -> Color:
	return Cards.color_of(p)


func _name(p: Dictionary) -> String:
	return Cards.name_of(p)


func _on_state(st: Dictionary, prev: Dictionary) -> void:
	if not kill_events and st.get("events", []).any(func(e): return e.get("type") == "kill"):
		kill_events = true # 같은 묶음의 'death' 보다 먼저 알아야 두 줄이 안 뜸
	if prev.get("phase") == "countdown" and st.get("phase") == "playing":
		_say("시작!", P.YELLOW, M.COUNT.go_fs, M.COUNT.go_s)


func _on_event(e: Dictionary) -> void:
	match str(e.get("type", "")):
		"kill":
			if e.get("cause") == "disconnect":
				return
			_feed({"who": e.victim, "by": e.killer, "byName": e.get("killerName"), "cause": e.cause, "weapon": e.get("weapon")})
		"death":
			if e.who == Store.my_id:
				killed = {"by": e.get("by"), "byName": e.get("byName"), "cause": e.cause, "weapon": e.get("weapon")}
			# c8: 같은 묶음에 'kill' 이 있으면 그쪽이 킬 말칸을 맡음 (가벼운 스냅샷이면 _on_state 가 안 불려 kill_events 를 여기서 켬 — 예전엔 같은 줄이 두 번)
			if not kill_events and not U.death_feeds(Store.state.get("events", [])):
				kill_events = true
			if e.get("cause") != "disconnect" and not kill_events:
				_feed(e)


# 킬 말칸 한 줄의 글 조각 (순수 계산): [[글, 이름인가], …]. 죽인 사람 ▸ 죽은 사람 + 한 낱말
static func feed_words(victim: String, killer: String, cause: String) -> Array:
	if killer != "":
		return [[killer, true], ["▸", false], [victim, true], ["%s!" % CAUSE_KO.get(cause, "기절"), false]]
	return [[victim, true], [{"crush": "블록에 납작!", "fall": "혼자 추락!"}.get(cause, "%s!" % CAUSE_KO.get(cause, "기절")), false]]


const FEED_SWATCH_INK := 2 # 색 칸 먹 테 (px)


# 이름 앞 색 칸: 먹 테를 둘러 하얀 사람도 종이 위에서 보임
static func swatch(col: Color) -> Panel:
	var sw := Panel.new()
	var b := StyleBoxFlat.new()
	b.bg_color = col
	b.border_color = P.INK
	b.set_border_width_all(FEED_SWATCH_INK)
	sw.add_theme_stylebox_override("panel", b)
	sw.custom_minimum_size = Vector2.ONE * (float(M.FEED.swatch) + 2.0 * FEED_SWATCH_INK)
	sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return sw


func _feed(e: Dictionary) -> void:
	var victim := Store.player(e.who)
	var by = e.get("by")
	var killer := Store.player(by) if by != null and by != e.who else {}
	var kn := "" if by == null or by == e.who else (_name(killer) if not killer.is_empty() else str(e.get("byName", "?")))
	var mine: bool = (by == Store.my_id and by != null) or e.who == Store.my_id
	var row := PanelContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_stylebox_override("panel", S.paper("mine" if mine else "pane", 60 + feed.get_child_count() * 3, P.SMALL).pad(12, 4))
	row.size_flags_horizontal = Control.SIZE_SHRINK_END
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 5)
	row.add_child(h)
	for w in feed_words(_name(victim), kn, str(e.get("cause", ""))):
		if w[1]:
			var who := victim if h.get_child_count() > 0 or kn == "" else killer
			h.add_child(swatch(_player_color(who) if not who.is_empty() else P.GREY))
			h.add_child(S.title(str(w[0]), int(M.FEED.fs)))
		elif w[0] == "▸":
			h.add_child(S.title("▸", int(M.FEED.fs), P.INK_SOFT))
		else:
			h.add_child(S.title(str(w[0]), P.FS_BODY, P.RED))
	feed.add_child(row)
	while feed.get_child_count() > int(M.FEED.max):
		feed.get_child(0).free()
	if not is_inside_tree():
		return
	var tw := row.create_tween()
	tw.tween_interval(C.KILLFEED_MS / 1000.0)
	tw.tween_callback(row.queue_free) # 흐려지지 않고 떼어짐


func _say(text: String, col: Color, fs: float, secs: float) -> void:
	big.fs = fs * P.fit(_vp())
	big.color = col
	big.text = text
	big.queue_redraw()
	big.visible = true
	big_until = Time.get_ticks_msec() + secs * 1000.0
	if is_inside_tree():
		big.pop(M.COUNT.pop)


func _vp() -> Vector2:
	return get_viewport_rect().size if is_inside_tree() else P.BASE


# 매 프레임 (ui.gd 가 판 화면일 때 부름)
func refresh(st: Dictionary) -> void:
	var vp := _vp()
	var me := Store.me()
	if st.phase == "countdown":
		if feed_round != st.round.get("n"): # 새 판: 지난 판 킬 말칸은 떼고 시작
			feed_round = st.round.get("n")
			for c in feed.get_children():
				c.queue_free()
		var n := str(maxi(1, int(ceil(float(st.round.countdownLeft) / 1000.0))))
		if big.text != n or not big.visible:
			_say(n, Color.WHITE, M.COUNT.fs, 1.2)
	elif big.visible and Time.get_ticks_msec() > big_until:
		big.visible = false
		big.text = ""
	big.position = Vector2(vp.x * 0.5, vp.y * M.COUNT.y)
	_rule(st, vp)
	HProf.begin() # 성능 구간 (W12, --prof 만)
	_cards(st, vp)
	HProf.lap("HUD ·아래 판")
	score_band(st, vp, false)
	HProf.lap("HUD ·점수판")
	_skills(me, vp)
	HProf.lap("HUD ·스킬")
	_spectate(st, me, vp)
	feed.position = Vector2(vp.x - feed.size.x - float(M.FEED.right), float(M.FEED.top) + float(M.FEED.in) + feed_drop)
	HProf.lap("HUD ·킬·관전")
	# 조준점: 그리는 값이 바뀔 때만 다시 그림 (W16)
	var rk := [not me.is_empty() and me.get("alive", false) and Store.phase() == "playing" and PlayerInput.locked, dash_frac(me), vp]
	if rk != _ring_key:
		_ring_key = rk
		ring.queue_redraw()


# 카운트다운 동안 이기는 법 한 줄. 이 컴퓨터에서 처음 보는 맵이면 (ui.json seenMaps) 그림 한 칸도 — 시간은 안 늘림
func _rule(st: Dictionary, vp: Vector2) -> void:
	var id := str(st.get("map", {}).get("id", "")) if st.get("map") is Dictionary else ""
	var on: bool = st.phase == "countdown" and st.get("comic", false) and M.MAPS.has(id)
	if not on:
		rule.visible = false
		rule_key = []
		return
	if rule_key.is_empty() or rule_key[0] != id or rule_key[1] != st.round.get("n"):
		var was = Prefs.get_value("seenMaps", [])
		var seen: Array = was if was is Array else []
		rule_key = [id, st.round.get("n"), not seen.has(id)]
		if not seen.has(id):
			Prefs.set_value("seenMaps", seen + [id])
		rule.queue_redraw()
		if is_inside_tree() and not S.reduced(): # '탁' 붙음
			rule.scale = Vector2.ONE * float(M.RULE.from)
			create_tween().tween_property(rule, "scale", Vector2.ONE, M.RULE.in_s).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	var at := Vector2(vp.x * 0.5, vp.y * M.RULE.y)
	if rule_key[2]:
		at.y = vp.y * M.RULE.pic_y + M.RULE.pic.y * P.fit(vp)
	if rule.position != at:
		rule.position = at
		rule.queue_redraw()
	rule.visible = true


# 한 줄 종이의 글자 크기·이름 칸 폭·전체 폭. beside (그림과 같이 나옴) = 종이가 F 칸 높이까지 내려옴 → 오른쪽 끝이 그 칸에 안 닿게 글자를 줄임
static func rule_line(id: String, vp: Vector2, beside: bool) -> Dictionary:
	var R: Dictionary = M.RULE
	var m: Dictionary = M.MAPS[id]
	var k := P.fit(vp)
	var pads: float = R.pad * k * 2.0
	var room := INF
	if beside:
		room = (U.slab_pos(vp, Vector2(M.SLAB.w * 2.0 + M.SLAB.gap, M.SLAB.h) * k).x - R.gap * k) * 2.0 - vp.x # 종이는 화면 가운데
	var fs := P.fs(R.fs, k)
	while true:
		var tag: float = Cards.FONT.get_string_size(m.name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + pads
		var w: float = tag + Cards.FONT.get_string_size(m.rule, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + pads
		if w <= room or fs <= P.FS_MIN:
			return {"fs": fs, "tag": tag, "w": w}
		fs -= 1
	return {}


func _draw_rule() -> void:
	if rule_key.is_empty():
		return
	var R: Dictionary = M.RULE
	var m: Dictionary = M.MAPS[rule_key[0]]
	var k := P.fit(_vp())
	var pen := Cards.Pen.new(rule)
	if rule_key[2]: # 그림 한 칸: 종이 → 그림 → 먹 테
		var z: Vector2 = R.pic * k
		var r := Rect2(-z.x * 0.5, float(R.hang) * k - z.y, z.x, z.y)
		S.paper("pane", 37, P.BIG).put(RID(), r, pen)
		var inner := r.grow(-float(R.margin) * k)
		pen.clip = inner
		Cards.map_pic(pen, rule_key[0], inner)
		pen.clip = Rect2()
		pen.frame(inner, P.INK, P.MID[0] * k + P.FEATHER)
	var pad: float = R.pad * k
	var L := rule_line(rule_key[0], _vp(), rule_key[2])
	var fs: int = L.fs
	var tag: float = L.tag
	var w: float = L.w
	var h: float = R.h * k
	pen.at = Transform2D(float(R.tilt), Vector2(0, (float(R.hang) + 4.0) * k if rule_key[2] else 0.0))
	Cards.tag_strip(pen, Rect2(-w * 0.5, -h * 0.5, w, h), tag, m.col, 39)
	pen.say(Cards.FONT, m.name, Vector2(-w * 0.5 + pad, fs * 0.36), fs, P.PAPER)
	pen.say(Cards.FONT, m.rule, Vector2(-w * 0.5 + tag + pad, fs * 0.36), fs, P.INK)
	pen.done()


# 대시 쿨 진행 (0 막 씀 → 1 다 참): 총량은 스냅샷 dashMax (방귀 대시면 짧음), 없으면 설정값
static func dash_frac(me: Dictionary) -> float:
	var total := float(me.get("dashMax", C.DASH_COOLDOWN_MS))
	return clampf(1.0 - float(me.get("dashCd", 0.0)) / maxf(1.0, total), 0.0, 1.0)


# 위 점수 칸 (매치 동안만): 둘이면 '2 : 1' (양옆 그 사람 색), 팀전도 같은 모양, 셋 이상이면 목표 승수 + 이긴 적 있는 사람마다 이름과 도장
func score_band(st: Dictionary, vp: Vector2, _between: bool) -> void:
	var ps: Array = st.players.filter(func(p): return not p.get("spectator", false) and not p.get("dummy", false))
	ps.sort_custom(func(a, b): return a.slot < b.slot)
	var team: bool = st.get("teamMode", false)
	var show: bool = ps.size() >= 2 and str(st.get("phase", "")) != "lobby" and not bool(Store.room.get("practice", false))
	var tw: Dictionary = st.get("teamWins", {"red": 0, "blue": 0})
	var mt = st.get("match")
	var goal := int(mt.get("goal", 0)) if mt is Dictionary else 0
	var key := str([show, vp, goal, team, tw.get("red"), tw.get("blue"), Store.my_id, ps.map(func(p): return [p.id, p.get("wins"), _name(p), p.get("color")])])
	if key == score_key and score_panel.visible == show:
		return
	score_key = key
	for c in score_bar.get_children():
		c.free()
	score_panel.visible = show
	if not show:
		return
	var k := P.fit(vp)
	score_bar.add_theme_constant_override("separation", roundi(14 * k))
	if team or ps.size() == 2:
		var a := [TEAM_COL.red, int(tw.get("red", 0))] if team else [_player_color(ps[0]), int(ps[0].get("wins", 0))]
		var b := [TEAM_COL.blue, int(tw.get("blue", 0))] if team else [_player_color(ps[1]), int(ps[1].get("wins", 0))]
		var fs := P.fs(M.SCORE.fs, k)
		for n in [_swatch(a[0], k), S.title(str(a[1]), fs), S.title(":", fs), S.title(str(b[1]), fs), _swatch(b[0], k)]:
			score_bar.add_child(n)
	else:
		for r in U.win_rows(ps, Store.my_id, int(M.SCORE.max)):
			var p := Store.player(r.id)
			if p.is_empty():
				p = ps.filter(func(x): return x.id == r.id)[0]
			var one := HBoxContainer.new()
			one.add_theme_constant_override("separation", roundi(6 * k))
			for n in [_swatch(_player_color(p), k * 0.8), S.title(_name(p), P.fs(M.SCORE.name, k), P.INK), _stamps(int(r.wins), k)]:
				one.add_child(n)
			score_bar.add_child(one)
		if goal > 0:
			score_bar.add_child(S.title("%d승 하면 우승" % goal, P.fs(M.SCORE.name, k), P.INK_SOFT if score_bar.get_child_count() > 0 else P.INK))
	score_panel.reset_size()
	score_panel.position = Vector2((vp.x - score_panel.size.x) / 2.0, M.SCORE.top * k)


func _swatch(c: Color, k: float) -> Control:
	var n := Control.new()
	var px: float = M.SCORE.swatch * k
	n.custom_minimum_size = Vector2(px, px)
	n.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	n.draw.connect(func():
		n.draw_rect(Rect2(0, 0, px, px), c)
		n.draw_rect(Rect2(0, 0, px, px), P.INK, false, 3.0 * k))
	return n


# 도장 n 개가 조금씩 겹친 줄
func _stamps(n: int, k: float) -> Control:
	var c := Control.new()
	var px: float = M.SCORE.stamp * k
	c.custom_minimum_size = Vector2(px * (1.0 + 0.82 * (n - 1)), px)
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.draw.connect(func():
		var pen := Cards.Pen.new(c)
		for i in n:
			Cards.win_stamp(c, Vector2(px * (0.5 + 0.82 * i), px * 0.5), px, true, i, 1.0, P.RED, pen)
		pen.done())
	return c


func _live(st: Dictionary) -> Array:
	return st.players.filter(func(p): return not p.get("spectator", false) and not p.get("dummy", false))


func _plates_key(live: Array, vp: Vector2) -> String:
	return JSON.stringify([vp, live.map(func(p): return [p.id, p.get("char"), p.get("hat"), p.get("color"), p.get("team"), _name(p)])])


# 아래 사람 칸
func _cards(st: Dictionary, vp: Vector2) -> void:
	var live := _live(st)
	# 판 중 + 판 끝 마지막 KO 슬로모션까지 (승자 클로즈업부터는 숨김)
	var slow: bool = str(st.phase) == "over" and str(View.victory_stage) == "slow"
	var on: bool = live.size() >= 2 and not Store.room.get("practice", false) and (str(st.phase) in ["countdown", "playing"] or slow)
	cards_row.visible = on
	if not on:
		return
	var key := _plates_key(live, vp)
	if key != cards_key:
		cards_key = key
		_pre_key = ""
		_clear_plates()
		var L := U.plate_layout(live.size(), vp)
		for i in live.size():
			cards[live[i].id] = _make_card(live[i], L, i)
		_place_row(L)
	var r = _rig()
	for p in live:
		var c: Dictionary = cards.get(p.id, {})
		if c.is_empty():
			continue
		if c.face == null:
			c.face = Portrait.tex(Hats.look(str(p.get("char", "")), p.get("hat")), c.col, int(M.PLATE.face_px))
		var dead: bool = not p.alive and not p.get("master", false)
		var hv = U.hp_view(p, st)
		var watch: bool = r != null and r.spectating() and not bool(r.spec.get("overview", false)) and View.spectate_target != null and int(View.spectate_target) == int(p.id)
		(c.panel as Plate).put([floorf(float(p.get("damage", 0))), str(int(hv.hp)) if hv != null else "", dead, bool(p.get("away", false)), watch, c.face, p.get("cards", []) if p.get("cards") is Array else []])


func _clear_plates() -> void:
	for c in cards_row.get_children():
		c.free()
	cards.clear()


func _place_row(L: Dictionary) -> void:
	cards_row.position = L.at
	cards_row.size = Vector2(L.total, L.h)


# W42: 대기실에서 아래 칸을 숨은 채 한 장씩 미리 만들어 둠 (판 시작 한 프레임에 몰리지 않게). 부를 때마다 한 장, 다 만들면 참
var _pre_key := ""
var _pre_i := 0
var _pre_L: Dictionary = {}


func prebuild_cards(st: Dictionary, vp: Vector2) -> bool:
	var live := _live(st)
	if live.size() < 2 or Store.room.get("practice", false):
		return true
	var key := _plates_key(live, vp)
	if key == cards_key:
		return true
	if _pre_key != key:
		_clear_plates()
		cards_key = ""
		_pre_key = key
		_pre_i = 0
		_pre_L = U.plate_layout(live.size(), vp)
	cards[live[_pre_i].id] = _make_card(live[_pre_i], _pre_L, _pre_i)
	_pre_i += 1
	if _pre_i >= live.size():
		cards_key = key
		_pre_key = ""
		_place_row(_pre_L)
		return true
	return false


func _make_card(p: Dictionary, L: Dictionary, i: int) -> Dictionary:
	var c := _player_color(p)
	var n := Plate.new().setup(i, L.k, p.id == Store.my_id, c, _name(p))
	n.size = Vector2(L.w, L.h)
	n.position = Vector2(i * (float(L.w) + float(L.gap)), 0.0)
	n.over = cards_over
	cards_row.add_child(n)
	for o in cards_over:
		o.queue_redraw()
	return {"panel": n, "col": c, "face": null}


# 대기실에서 아래 칸 얼굴을 미리 그려 둠 (판 시작 직후 한참 빈칸이던 것)
func warm_faces(st: Dictionary) -> void:
	for id in M.CARD: # 카드 물건 딱지도 (고르기 쪽이 뜰 때 몰아 그리지 않게)
		Portrait.prop_tex(id)
	for p in _live(st):
		if p.get("char") != null:
			Portrait.tex(Hats.look(str(p.char), p.get("hat")), _player_color(p), int(M.PLATE.face_px))


func _skills(me: Dictionary, vp: Vector2) -> void:
	var playing: bool = Store.phase() in ["countdown", "playing"] and not me.is_empty() and me.get("alive", false) and not me.get("master", false)
	skills.visible = playing and me.get("char") != null
	damage_label.visible = playing and not cards_row.visible
	var k := P.fit(vp)
	if skills.visible:
		var ch := str(me.char)
		var z := Vector2(M.SLAB.w, M.SLAB.h) * k
		for s in [slab_f, slab_r]:
			s.size = z
			s.k = k
		slab_r.position = Vector2(z.x + M.SLAB.gap * k, -5.0 * k)
		skills.size = Vector2(z.x * 2.0 + M.SLAB.gap * k, z.y)
		skills.position = U.slab_pos(vp, skills.size)
		var cd := float(me.get("skillCd", 0))
		slab_f.put(1.0 - cd / float(C.SKILL_CD_MS.get(ch, 1.0)), cd <= 0, Keys.key_label(str(PlayerInput.binds.get("skill", "KeyF"))), slab_f.get_meta("why", ""))
		var ult := float(me.get("ult", 0)) / float(me.get("ultMax", C.ULT_MAX))
		slab_r.put(ult, ult >= 1.0, Keys.key_label(str(PlayerInput.binds.get("ult", "KeyR"))), slab_r.get_meta("why", ""), typeof(me.get("ultTarget")) == TYPE_BOOL and not bool(me.ultTarget))
	if damage_label.visible:
		damage_label.fs = 64.0 * k
		damage_label.color = M.pct_color(float(me.get("damage", 0))).lerp(P.PAPER, 0.0 if float(me.get("damage", 0)) > 40.0 else 1.0)
		damage_label.text = "%d%%" % int(me.get("damage", 0))
		damage_label.position = Vector2(float(HudExtra.STACK.corner_x) + 76.0 * k, vp.y - float(HudExtra.STACK.corner_bottom) - 44.0 * k)


# 조준점 + 둘레 대시 쿨 (먹 테 안에 노랑이 차오름, 다 차면 사라짐)
var _ring_key := []


func _draw_ring() -> void:
	var me := Store.me()
	if me.is_empty() or not me.get("alive", false) or Store.phase() != "playing" or not PlayerInput.locked:
		return
	var c := ring.get_viewport_rect().size / 2.0
	ring.draw_circle(c, M.RING.dot_ink, P.INK)
	ring.draw_circle(c, M.RING.dot, P.PAPER)
	var f := dash_frac(me)
	if f < 1.0:
		ring.draw_arc(c, M.RING.r, 0, TAU, 40, P.INK, M.RING.ink, true)
		ring.draw_arc(c, M.RING.r, 0, TAU, 40, P.PAPER, M.RING.w, true)
		ring.draw_arc(c, M.RING.r, -PI / 2, -PI / 2 + TAU * f, 40, P.ORANGE, M.RING.w, true)


func _rig():
	if rig == null or not is_instance_valid(rig):
		if not is_inside_tree():
			return null # (트리 밖: 테스트)
		var w := get_tree().root.find_child("World", true, false)
		rig = w.get("rig") if w != null else null
	return rig


# 아래 사람 칸 (과 그 위 카드 딱지) 바로 위 y — 안내 말칸이 앉는 자리
func above_cards(vp: Vector2) -> float:
	var k := P.fit(vp)
	return (cards_row.position.y if cards_row.visible else vp.y - 14.0 * k) - M.NOTE_UP * k


# 유령 투하 쿨 전체 (ms): 만화 판은 짧음
static func ghost_cd_ms(st: Dictionary) -> float:
	return M.GHOST_CD_MS if st.get("comic", false) == true else float(C.GHOST_DROP_CD_MS)


func _spectate(st: Dictionary, me: Dictionary, vp: Vector2) -> void:
	var on: bool = not me.is_empty() and not me.get("alive", true) and st.phase == "playing"
	spec_box.visible = on
	var r = _rig()
	# 유령 투하 되는 판 (스냅샷 ghostCd: 없음·null = 못 함, 0 = 됨, ms = 쿨)
	var ghost_on: bool = on and me.get("ghostCd") != null
	var aim_on: bool = ghost_on and (r == null or float(r.get("sky_blend")) == 0.0)
	ghost_ring.visible = aim_on
	if not aim_on:
		ghost_hint.visible = false
	else:
		var cd := float(me.ghostCd)
		ghost_ready = cd == 0.0
		ghost_fill = 1.0 if ghost_ready else 1.0 - minf(1.0, cd / ghost_cd_ms(st))
		var at: Vector2 = vp / 2.0 if PlayerInput.locked else get_viewport().get_mouse_position()
		var now := float(Time.get_ticks_msec())
		var refuse: float = float(r.get("ghost_refuse_at")) if r != null else -1e9
		var shake := sin(now / 20.0) * 4.0 if now - refuse < 250.0 else 0.0
		ghost_ring.position = at - ghost_ring.size / 2.0 + Vector2(shake, 0)
		ghost_ring.queue_redraw()
		if ghost_hint_until < 0.0:
			ghost_hint_until = now + C.GHOST_HINT_MS
		ghost_hint.visible = now < ghost_hint_until
		ghost_hint.position = Vector2((vp.x - ghost_hint.size.x) / 2.0, vp.y * 0.38)
	if not on:
		spec_hint_key = null
		return
	# 죽은 까닭 한마디 + 누구 때문인지
	var head: String = "%s!" % CAUSE_KO.get(str(me.get("cause", "")), "기절")
	if killed.get("by") != null and killed.by != Store.my_id:
		var kp := Store.player(killed.by)
		head = "%s 때문에 %s" % [_name(kp) if not kp.is_empty() else str(killed.get("byName", "?")), head]
	if me.get("spectator", false):
		head = "관전 중"
	elif me.get("cause") == null or str(me.get("cause", "")) == "":
		head = "관전 중 · 다음 라운드부터 참가"
	var t = View.spectate_target
	var target := Store.player(t) if t != null else {}
	var overview: bool = r != null and bool(r.spec.get("overview", false))
	var jump := Keys.key_label(str(PlayerInput.binds.get("jump", "Space")))
	var next := ("%s: 다음 사람 · 클릭: 블록 떨어뜨리기" % jump) if ghost_on else ("클릭/%s: 다음 사람" % jump) # JS 문구
	var alive_txt := ""
	if not cards_row.visible: # 살아 있는 사람·피해 % 는 아래 판이 보여 줌 → 판이 없을 때만 글로
		var names := []
		for x in (r.alive_others() if r != null else []):
			names.append("%s%s %d%%" % ["▶ " if not overview and t != null and int(x.id) == int(t) else "", _name(x), int(x.get("damage", 0))])
		alive_txt = "   ".join(names)
	# c11: 조작 줄은 관전 시작·조작 (대상 바뀜·전체 보기 토글·휠 거리 — 프레임 사이 값 비교) 뒤 SpecCam.SPEC.hint_ms 동안만. 지나면 한 줄로 접음 (대상 발밑이 보이게)
	var key := [t != null, int(t) if t != null else 0, overview, float(r.spec.dist) if r != null else 0.0, float(r.spec.overview_dist) if r != null else 0.0] # 봇 id 는 음수라 '대상 없음' 을 따로 적음
	var now_ms := Net.now_ms()
	if key != spec_hint_key:
		spec_hint_key = key
		spec_hint_at = now_ms
	spec_label.text = spec_text(head, "%s 보는 중" % _name(target) if not target.is_empty() and not overview else "전체 보기", "%s · 우클릭: %s" % [next, "따라가기" if overview else "전체 보기"], alive_txt, SpecCam.hint_full(now_ms, spec_hint_at))
	spec_box.reset_size()
	spec_box.position = Vector2((vp.x - spec_box.size.x) / 2.0, above_cards(vp) - spec_box.size.y)


# 관전 안내 띠 글 (순수 계산). full: 첫 줄 사망 원인, 둘째 줄 보는 대상 · 조작 안내 (예전 그대로). 접으면 (full 거짓) 조작 안내를 빼고 한 줄로. 셋째 줄 '남은 사람' 은 그대로
static func spec_text(head: String, who: String, keys: String, alive_txt: String, full: bool) -> String:
	var alive := "\n남은 사람: %s" % alive_txt if alive_txt != "" else ""
	return "%s\n%s · %s%s" % [head, who, keys, alive] if full else "%s · %s%s" % [head, who, alive]


# 조준 원: 종이 동그라미 + 빨간 점, 쿨이면 회색에 종이색이 시계 방향으로 차오름 
func _draw_ghost() -> void:
	var c := ghost_ring.size / 2.0
	if ghost_ready:
		ghost_ring.draw_circle(c, 14.0, P.PAPER)
	else:
		ghost_ring.draw_circle(c, 14.0, P.INK_SOFT)
		var pts := PackedVector2Array([c])
		for i in 33:
			var a := -PI / 2.0 + TAU * ghost_fill * float(i) / 32.0
			pts.append(c + Vector2(cos(a), sin(a)) * 14.0)
		if ghost_fill > 0.0:
			ghost_ring.draw_colored_polygon(pts, P.PAPER)
	ghost_ring.draw_arc(c, 14.0, 0.0, TAU, 40, P.INK, 3.5, true)
	ghost_ring.draw_circle(c, 3.0, P.RED if ghost_ready else P.INK)
