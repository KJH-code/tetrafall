# 연습 방 화면 (G6, main.js updatePractice·setPracticeOpen 자리): 연습 키 (기본 Tab) 로 왼쪽 작은 창 — 토글 (F 쿨 없음·R 가득·블록 없음·안 죽음)·내 피해·캐릭터·허수아비 (추가·피해 %·삭제)·연습 나가기.
# 오른쪽엔 허수아비 콤보 기록 (진행 중 노랑, 끝나면 흰 글씨로 잠깐). 튜토리얼 방엔 없음. 창이 열리면 마우스가 풀림. main.gd 가 붙임
extends CanvasLayer
const Opts := preload("res://core/opts.gd")

const C := preload("res://core/config.gd")
const S := preload("res://ui/ui_style.gd")
const P := preload("res://ui/paper_config.gd")
const M := preload("res://ui/match_config.gd")
const Keys := preload("res://core/keys.gd")
const Prefs := preload("res://ui/ui_prefs.gd")
const U := preload("res://ui/ui_calc.gd")

const TOGGLES := [["noCooldown", "기술 대기시간 없음"], ["fullUlt", "필살기 게이지 항상 가득"], ["noBlocks", "떨어지는 블록 없음"], ["noDeath", "죽지 않음"]]

const WIN_W := 300.0
const Cards := preload("res://ui/comic_ink.gd")
const Table := preload("res://core/cards.gd")
const CARD_COLS := 3
const CARD_CELL := Vector2(104, 92) # 카드 표 한 칸
const SHEET_HEAD := 34.0 # 표 제목 줄
const LV_MAX := 2 # 서버 CARD_LV_MAX
const SHEET_TOP := U.RESULTS_TOP + 10.0 # 오른쪽 위 핑 칸 아래 (종이가 조금 기울어 있어 띄움)
const SHEET_TIGHT := 0.9 # F·R 칸 위에 다 들게 여기까지는 더 줄임 (배)
const WIN_AT := Vector2(14, 70)
const EDGE := 12.0 # 화면 아래 끝에서

var win := PanelContainer.new()
var checks := {}
var my_dmg := SpinBox.new()
var char_sel := OptionButton.new()
var map_sel := OptionButton.new()
var map_row: Control
var add_btn: Button
var close_btn: Button
var dummies_box := VBoxContainer.new()
var dummy_key := ""
var hint: Label
var combo := VBoxContainer.new()
var sheet: Control # 카드 12장 표: 누르면 없음 → 1단 → 2단 → 없음
var card_lv := {} # 카드 id → 지금 단 (스냅샷)
var card_hover := -1
var send := func(msg: Dictionary): Store.send_room(msg) # 테스트가 가로챔
var open := false
var done := {} # 허수아비 id -> 끝난 콤보 {hits, damage, dist, height, until}
var syncing := false


func _ready() -> void:
	layer = 15
	add_to_group("ui_blocker") # ui.gd 가 blocking() 을 보고 게임 키·마우스 잡기를 막음
	add_to_group("status_avoid") # ui.gd 가 avoid_rects() 를 보고 판 중 상태 글 받침을 비킴
	win.add_theme_stylebox_override("panel", S.paper("pane", 71, P.MID).pad(16, 12))
	win.position = WIN_AT
	win.custom_minimum_size = Vector2(WIN_W, 0)
	add_child(win)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	win.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.add_child(S.title("연습", P.FS_L))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	head.add_child(S.button("나가기", func():
		set_open(false)
		Store.leave(), "leave", P.FS_S))
	close_btn = S.button("닫기", func(): set_open(false), "ghost", P.FS_S)
	head.add_child(close_btn)
	v.add_child(head)
	for t in TOGGLES:
		var key: String = t[0]
		var c := S.toggle(func(on): if not syncing: Store.send_room({"type": "practiceSet", "key": key, "value": on}))
		checks[key] = c
		var row := _row(t[1], c)
		c.size_flags_horizontal = Control.SIZE_SHRINK_END
		row.get_child(0).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_child(row)
	my_dmg.max_value = C.PRACTICE_DAMAGE_MAX
	my_dmg.step = 10
	my_dmg.suffix = "%"
	my_dmg.value_changed.connect(func(x): if not syncing: Store.send_room({"type": "practiceSet", "key": "myDamage", "value": roundi(x)}))
	S.style_spin(my_dmg)
	v.add_child(_row("내 피해", my_dmg))
	for c in P.PLAYABLE:
		char_sel.add_item(str(C.CHAR_NAMES[c]))
		char_sel.set_item_metadata(char_sel.item_count - 1, c)
	char_sel.item_selected.connect(func(i):
		var ch: String = char_sel.get_item_metadata(i)
		Prefs.set_value("char", ch)
		Store.send_room({"type": "setChar", "char": ch}))
	S.style_option(char_sel, P.FS_S)
	v.add_child(_row("캐릭터", char_sel))
	for id in M.MAPS: # 맵은 연습에서만 고름 (매치는 섞기)
		map_sel.add_item(str(M.MAPS[id].name))
		map_sel.set_item_metadata(map_sel.item_count - 1, id)
	map_sel.item_selected.connect(func(i): send.call({"type": "setMap", "map": map_sel.get_item_metadata(i)}))
	S.style_option(map_sel, P.FS_S)
	map_row = _row("맵", map_sel)
	v.add_child(map_row)
	add_btn = S.button("추가", func(): Store.send_room({"type": "dummyAdd"}), "ghost", P.FS_S)
	v.add_child(_row("허수아비", add_btn))
	v.add_child(dummies_box)
	win.visible = false
	_make_sheet()
	hint = S.title("", P.FS_S)
	hint.add_theme_stylebox_override("normal", S.paper("note", 73, P.SMALL).pad(10, 3))
	hint.position = WIN_AT
	add_child(hint)
	combo.custom_minimum_size.x = 284 # JS #pcombo: right 16, top 32%, 줄 사이 4
	combo.alignment = BoxContainer.ALIGNMENT_BEGIN
	combo.add_theme_constant_override("separation", 4)
	add_child(combo)
	PlayerInput.ui_action.connect(func(id, pressed): if id == "practice" and pressed: set_open(not open))
	Store.game_event.connect(func(e):
		if e.get("type") == "dummyCombo" and e.get("done", false):
			var d: Dictionary = e.duplicate()
			d.until = Time.get_ticks_msec() + C.PRACTICE_COMBO_SHOW_MS
			done[int(e.id)] = d)


# 카드 표: 스티커 판처럼 비뚤게 붙은 12칸 (직접 그림)
func _make_sheet() -> void:
	sheet = Control.new()
	var rows := ceili(Table.CARDS.size() / float(CARD_COLS))
	sheet.custom_minimum_size = Vector2(CARD_CELL.x * CARD_COLS, CARD_CELL.y * rows + SHEET_HEAD)
	var box := PanelContainer.new()
	box.name = "CardSheet"
	box.add_theme_stylebox_override("panel", S.paper("note", 79, P.MID).pad(12, 9))
	box.rotation = 0.012 # 자리는 _process (오른쪽 — 가운데의 내 몸에 붙는 게 보이게)
	box.visible = false
	box.add_child(sheet)
	add_child(box)
	sheet.draw.connect(_draw_sheet)
	sheet.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseMotion:
			var i := card_at(e.position)
			if i != card_hover:
				card_hover = i
				sheet.queue_redraw()
		elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			press_card(card_at(e.position)))
	sheet.mouse_exited.connect(func():
		card_hover = -1
		sheet.queue_redraw())
	var pt = Cards.Portrait.inst
	if pt != null:
		pt.drawn.connect(func(_k): if box.visible: sheet.queue_redraw())


func card_at(at: Vector2) -> int:
	var c := Vector2i(floori(at.x / CARD_CELL.x), floori((at.y - SHEET_HEAD) / CARD_CELL.y))
	var i := c.y * CARD_COLS + c.x
	return i if c.x >= 0 and c.x < CARD_COLS and at.y >= SHEET_HEAD and i >= 0 and i < Table.CARDS.size() else -1


func press_card(i: int) -> void:
	if i < 0:
		return
	var id := str(Table.CARDS.keys()[i])
	send.call({"type": "practiceCard", "id": id, "lv": (int(card_lv.get(id, 0)) + 1) % (LV_MAX + 1)})


# i 번째 칸의 물건 그림 가운데
func cell_center(i: int) -> Vector2:
	return Vector2(i % CARD_COLS + 0.5, floori(i / float(CARD_COLS)) + 0.42) * CARD_CELL + Vector2(0, SHEET_HEAD)


func _draw_sheet() -> void:
	sheet.draw_string(Cards.FONT, Vector2(4, 21), "카드 붙여 보기", HORIZONTAL_ALIGNMENT_LEFT, -1, P.FS_M, P.INK)
	var ids := Table.CARDS.keys()
	for i in ids.size():
		var id := str(ids[i])
		var lv := int(card_lv.get(id, 0))
		var c := cell_center(i)
		var px := 62.0 if i == card_hover else 54.0
		if lv == 0:
			sheet.draw_set_transform(c, (Cards.Box.rnd(i, 3) - 0.5) * 0.34)
			var r := Rect2(-px * 0.5, -px * 0.5, px, px)
			sheet.draw_rect(r, P.GREY.lerp(P.PAPER, 0.5))
			var t := Cards.Portrait.prop_tex(id)
			if t != null:
				sheet.draw_texture_rect(t, r, false, Color(0.72, 0.7, 0.68))
			sheet.draw_rect(r, P.INK_SOFT, false, 2.0, true)
			sheet.draw_set_transform(Vector2.ZERO)
		else:
			Cards.sticker(sheet, c, px, id, lv, -1, i)
			if lv == 2:
				Cards.shout(sheet, "2단", c + Vector2(px * 0.42, -px * 0.4), 18.0, P.RED, 0.12)
		var nm := Cards.card_name(id)
		var w := Cards.FONT.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, P.FS_BODY).x
		sheet.draw_string(Cards.FONT, Vector2(c.x - w * 0.5, c.y + 45.0), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, P.FS_BODY, P.INK if lv > 0 or i == card_hover else P.INK_SOFT)


func _row(label: String, c: Control) -> HBoxContainer:
	var h := HBoxContainer.new()
	var l := S.title(label, P.FS_S)
	l.custom_minimum_size.x = 80
	h.add_child(l)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(c)
	return h


# 연습 방 판 중 (튜토리얼 방 빼고)
func playing() -> bool:
	var st := Store.state
	return bool(Store.room.get("practice", false) or st.get("practice") != null) and st.get("tutorial") == null and str(st.get("phase", "")) in ["playing", "countdown"]


func set_open(on: bool) -> void:
	var was := open
	open = on and playing()
	win.visible = open
	(sheet.get_parent() as Control).visible = open and bool(Store.state.get("comic", true))
	if open:
		PlayerInput.lock_mouse(false) # 마우스로 고르게
	elif was and playing():
		PlayerInput.lock_mouse(true) # 닫으면 바로 다시 조작


func blocking() -> bool:
	return open


# 창이 열려 있으면 PlayerInput 이 게임 키를 안 받음 → 닫는 키 (단추에 적힌 그 키) 는 여기서
func _input(e: InputEvent) -> void:
	if not open or not (e is InputEventKey) or not e.pressed or e.echo or not is_inside_tree() or get_viewport().gui_get_focus_owner() is LineEdit:
		return
	if Keys.norm_code(Keys.event_code(e)) == str(PlayerInput.binds.get("practice", "Tab")):
		get_viewport().set_input_as_handled()
		set_open(false)


# 왼쪽 위 힌트·(열려 있으면) 연습 창의 화면 사각형 — 이 층 (15) 이 상태 글 (ui.gd, 10) 위라 겹치면 상태 글이 가려짐 → ui.gd 가 받침을 그 아래·옆으로 (ui_calc status_box_pos).
# 둘 다 이 층 바로 아래 칸이고 층은 옮김·배율이 없어 position 이 곧 화면 좌표 (ui.gd 의 get_global_rect 와 같은 좌표)
func avoid_rects() -> Array:
	var out: Array = []
	for c in [hint, win, sheet.get_parent()]:
		if c.visible and c.size.y > 0.0:
			out.append(Rect2((c as Control).position, (c as Control).size * (c as Control).scale))
	return out


static func _name_of(p: Dictionary) -> String:
	var n := str(p.get("nick", ""))
	return n if n != "" else str(p.get("name", "허수아비"))


func _process(_dt: float) -> void:
	var on := playing()
	if on and not open and Opts.args().has("--practice-open") and not has_meta("auto_opened"): # 확인용
		set_meta("auto_opened", true)
		set_open(true)
	if not on and open:
		set_open(false)
	hint.visible = on and not open
	hint.text = "%s: 연습 창" % Keys.key_label(str(PlayerInput.binds.get("practice", "Tab")))
	if not on:
		for c in combo.get_children():
			c.queue_free()
		return
	var st := Store.state
	var pr: Dictionary = st.get("practice", {}) if st.get("practice") is Dictionary else {}
	var dummies: Array = pr.get("dummies", [])
	var me := Store.me()
	if open:
		syncing = true
		for k in checks:
			S.set_toggle(checks[k], bool(pr.get(k, false)))
		if not my_dmg.get_line_edit().has_focus():
			my_dmg.value = roundi(float(me.get("damage", 0)))
		_select(char_sel, me.get("char"))
		map_row.visible = bool(st.get("comic", true)) # 예전 판 맵 일곱 개는 여기 표에 없음
		_select(map_sel, st.map.get("id") if st.get("map") is Dictionary else null)
		syncing = false
		add_btn.disabled = dummies.size() >= C.PRACTICE_DUMMY_MAX
		close_btn.text = "닫기 (%s)" % Keys.key_label(str(PlayerInput.binds.get("practice", "Tab")))
		_dummy_rows(dummies)
		var own := {}
		for x in me.get("cards", []) if me.get("cards") is Array else []:
			own[str(x[0])] = int(x[1])
		if own != card_lv:
			card_lv = own
			sheet.queue_redraw()
	# 콤보 기록 (자리: 오른쪽 16, 위 32%)
	if not is_inside_tree():
		return # 트리 밖 (테스트 러너가 _process 를 직접 부름) 엔 화면 크기가 없음
	var vp := get_viewport().get_visible_rect().size
	var box := sheet.get_parent() as Control
	win.scale = Vector2.ONE * win_fit(vp, win.size.y)
	box.scale = Vector2.ONE * sheet_fit(vp, box.size.y)
	box.position = Vector2(vp.x - 20.0 - box.size.x * box.scale.x, SHEET_TOP)
	combo.position = Vector2((box.position.x if box.visible else vp.x) - 16.0 - combo.custom_minimum_size.x, vp.y * 0.32)
	var now := Time.get_ticks_msec()
	var lines := []
	for d in dummies:
		var c = d.get("combo")
		var tag := ("%s · " % _name_of(Store.player(d.id))) if dummies.size() > 1 else ""
		var dn = done.get(int(d.id))
		if c is Dictionary and c.get("active", false) and int(c.get("hits", 0)) > 0:
			lines.append([tag + _combo_text(c), true, 1.0])
		elif dn != null and now < dn.until:
			lines.append([tag + _combo_text(dn), false, minf(1.0, (dn.until - now) / 400.0)])
	while combo.get_child_count() > lines.size():
		var x := combo.get_child(combo.get_child_count() - 1)
		combo.remove_child(x)
		x.queue_free()
	while combo.get_child_count() < lines.size():
		var l := RichTextLabel.new()
		l.bbcode_enabled = true
		l.fit_content = true
		l.autowrap_mode = TextServer.AUTOWRAP_OFF
		l.scroll_active = false
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.add_theme_font_override("normal_font", S.BODY) # JS #pcombo system-ui (타 수 b 만 disp)
		l.add_theme_font_size_override("normal_font_size", P.FS_BODY)
		l.add_theme_color_override("default_color", P.INK)
		l.add_theme_stylebox_override("normal", S.paper("pane", 75, P.SMALL).pad(12, 3))
		l.size_flags_horizontal = Control.SIZE_SHRINK_END
		combo.add_child(l)
	for i in lines.size():
		var l: RichTextLabel = combo.get_child(i)
		var live: bool = lines[i][1] # 진행 중 = 빨간 타 수
		l.text = "[right]%s[/right]" % (lines[i][0] as String).replace("{b}", "[font=%s][font_size=19][color=#%s]" % [S.FONT_PATH, (P.RED if live else P.INK).to_html(false)]).replace("{/b}", "[/color][/font_size][/font]")
		l.modulate.a = lines[i][2]


# 카드 표 배율: 핑 칸 아래부터 F·R 칸 위까지 들게, 너무 작아지면 화면 아래 끝까지만. h = 표 높이
static func sheet_fit(vp: Vector2, h: float) -> float:
	var s := minf(1.0, P.fit(vp))
	var slab := U.slab_pos(vp, Vector2(M.SLAB.w * 2.0 + M.SLAB.gap, M.SLAB.h) * P.fit(vp)).y
	return minf(clampf((slab - EDGE - SHEET_TOP) / maxf(h, 1.0), s * SHEET_TIGHT, s), (vp.y - EDGE - SHEET_TOP) / maxf(h, 1.0))


# 왼쪽 창 배율: 허수아비를 다 세우면 낮은 화면에서 아래가 넘침 → 넘칠 때만 줄임
static func win_fit(vp: Vector2, h: float) -> float:
	return minf(1.0, (vp.y - EDGE - WIN_AT.y) / maxf(h, 1.0))


static func _combo_text(x: Dictionary) -> String:
	var h := float(x.get("height", 0))
	return "{b}%d타{/b} %d%% · %.1f칸%s" % [int(x.get("hits", 0)), roundi(float(x.get("damage", 0))), float(x.get("dist", 0)), (" · 높이 %.1f" % h) if h >= C.PRACTICE_SHOW_HEIGHT else ""]


func _select(o: OptionButton, id) -> void:
	if id == null or o.has_focus():
		return
	for i in o.item_count:
		if o.get_item_metadata(i) == id and o.selected != i:
			o.select(i)


# 허수아비 줄: 이름 · 피해 % · 삭제 (허수아비가 바뀔 때만 다시 만듦)
func _dummy_rows(dummies: Array) -> void:
	var key := ",".join(dummies.map(func(d): return str(d.id)))
	if key != dummy_key:
		dummy_key = key
		for c in dummies_box.get_children():
			c.queue_free()
		for d in dummies:
			var row := HBoxContainer.new()
			row.set_meta("id", int(d.id))
			var n := S.note(_name_of(Store.player(d.id)))
			n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(n)
			var pct := SpinBox.new()
			pct.max_value = C.PRACTICE_DAMAGE_MAX
			pct.step = 10
			pct.suffix = "%"
			pct.value_changed.connect(func(x): if not syncing: Store.send_room({"type": "dummySet", "id": d.id, "damage": roundi(x)}))
			S.style_spin(pct)
			row.add_child(pct)
			row.add_child(S.button("삭제", func(): Store.send_room({"type": "dummyRemove", "id": d.id}), "ghost", P.FS_S))
			dummies_box.add_child(row)
	syncing = true
	for row in dummies_box.get_children():
		if row.is_queued_for_deletion():
			continue
		var pct: SpinBox = row.get_child(1)
		for d in dummies:
			if int(d.id) == int(row.get_meta("id")) and not pct.get_line_edit().has_focus():
				var p := Store.player(d.id)
				pct.value = roundi(float(d.get("damageSet", p.get("damage", 0)) if d.get("damageSet") != null else p.get("damage", 0)))
	syncing = false
