# 튜토리얼 화면 (G6, client/tutorial-ui.js 자리): 캐릭터 고르기 → 튜토리얼 방 (판 중 진행 띠) → 끝 (봇 3명과 한 판 / 메뉴로).
# 단계 판정·지형은 서버 (server/tutorial.js), 띠 문구는 tutorial_calc.gd 로 지금 키 설정 이름을 넣어 만듦. 다 하면 Prefs tutorial = done
# 화면에서 여는 버튼·처음 묻기는 없앰 (2026-12-23 — 캐릭터 4명이 다 들어온 뒤 다시 만듦). View.open_panel "tutorial" 과 --auto tutorial 로만 열림. main.gd 가 붙임
extends CanvasLayer

const C := preload("res://core/config.gd")
const Keys := preload("res://core/keys.gd")
const S := preload("res://ui/ui_style.gd")
const P := preload("res://ui/paper_config.gd")
const Prefs := preload("res://ui/ui_prefs.gd")
const TC := preload("res://ui/tutorial_calc.gd")
const Portrait := preload("res://ui/portrait.gd")
const Coords := preload("res://core/coords.gd")
const Menu := preload("res://ui/menu.gd") # OFFLINE_TEXT (메뉴와 같은 글)

var modal := PanelContainer.new()
var panes := {} # pick·done -> VBoxContainer
var pane_name := ""
var chars_box := HBoxContainer.new()
var char_btns := {}
var intro: Label
var done_title: Label
var done_sum: Label
var band := HBoxContainer.new()
var band_top := CenterContainer.new() # 진행 띠 자리 (위 가운데) — 띠는 이 안에서 가운데 놓임
var prog: Label
var txt := RichTextLabel.new() # 단계 문구 (JS .txt: 19px, 키 글자 노랑, max-width 640 에서 줄바꿈 — 예전엔 글 조각을 한 줄로 이어 960 에서 화면 밖)
var ok_lab: Label
var note: Label # 창 아래 알림 (연결 없이 눌렀을 때 — 메뉴 msg 자리)
var chosen: String = C.CHAR_DEFAULT
var shown_key := ""
var done_shown := false
var quick_pending := false # '봇 3명과 한 판': 새 방이 열리면 봇을 넣고 바로 시작
var quick_fill := false # 새 방에 들어왔고 첫 스냅샷을 기다리는 중 (_quick_fill)
var send_room: Callable = func(m: Dictionary): Store.send_room(m) # 테스트가 바꿔 끼움


func _ready() -> void:
	layer = 20
	add_to_group("ui_blocker") # ui.gd 가 blocking() 을 봄
	add_to_group("status_avoid") # ui.gd 가 avoid_rects() 를 보고 판 중 상태 글 받침을 띠 아래로 비킴
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	modal.add_theme_stylebox_override("panel", S.paper("pane", 61, P.BIG).pad(24, 18))
	modal.custom_minimum_size = Vector2(560, 0)
	center.add_child(modal)
	var stack := VBoxContainer.new()
	modal.add_child(stack)
	# 캐릭터 고르기
	var pick := _pane("pick", stack, "캐릭터 고르기")
	chars_box.add_theme_constant_override("separation", 6)
	pick.add_child(chars_box)
	for ch in C.FIGURE_CHARS:
		var b := S.button(str(C.CHAR_NAMES[ch]), choose.bind(ch), "ghost", P.FS_S)
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(62, 96)
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.expand_icon = true
		chars_box.add_child(b)
		char_btns[ch] = b
	intro = _text("")
	pick.add_child(intro)
	pick.add_child(_btns([["뒤로", close, "ghost"], ["시작", start, "go"]]))
	# 끝
	var done := _pane("done", stack, "튜토리얼 끝!")
	done_title = done.get_child(0)
	done_sum = _text("", P.FS_M, P.INK, true)
	done.add_child(done_sum)
	done.add_child(_btns([["메뉴로", _to_menu, "ghost"], ["봇 3명과 한 판", _quick_match, "go"]]))
	note = _text("", P.FS_BODY, P.RED)
	stack.add_child(note)
	modal.visible = false
	# 진행 띠 (위 가운데)
	var top := band_top
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top.position.y = 58
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top)
	band.add_theme_constant_override("separation", -6) # 말칸끼리 조금 겹침
	top.add_child(band)
	prog = _chip("", "go", 63)
	band.add_child(prog.get_parent())
	var tp := PanelContainer.new()
	tp.add_theme_stylebox_override("panel", S.paper("pane", 65, P.SMALL).pad(20, 8))
	txt.bbcode_enabled = true
	txt.fit_content = true
	txt.scroll_active = false
	txt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	txt.add_theme_font_size_override("normal_font_size", 19)
	txt.add_theme_color_override("default_color", P.INK)
	txt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tp.add_child(txt)
	band.add_child(tp)
	ok_lab = _chip("해냄!", "mine", 67)
	band.add_child(ok_lab.get_parent())
	var gap := Control.new()
	gap.custom_minimum_size.x = 16
	band.add_child(gap)
	var skip := S.button("", func(): Store.send_room({"type": "tutorialSkip"}), "ghost", P.FS_S)
	skip.name = "SkipStep"
	skip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	band.add_child(skip)
	band.visible = false
	chosen = str(Prefs.get_value("char", C.CHAR_DEFAULT))
	if not C.FIGURE_CHARS.has(chosen):
		chosen = C.CHAR_DEFAULT
	View.open_panel.connect(func(n): if n == "tutorial": open_pick())
	PlayerInput.ui_action.connect(func(id, pressed): if id == "tutSkip" and pressed and band.visible: Store.send_room({"type": "tutorialSkip"}))
	Store.joined.connect(_on_joined)
	Store.state_changed.connect(func(st, _prev): update(st))
	Store.game_event.connect(_on_event)


func _pane(name: String, parent: Control, title: String) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	v.add_child(S.title(title, P.FS_XL))
	parent.add_child(v)
	panes[name] = v
	return v


func _text(t: String, size := P.FS_BODY, color := P.INK, disp := false) -> Label:
	var l := S.title(t, size, color) if disp else S.note(t, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 520
	return l


func _btns(list: Array) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_END
	h.add_theme_constant_override("separation", 10)
	for it in list:
		h.add_child(S.button(it[0], it[1], it[2], P.FS_S))
	return h


# 진행 띠 칸 (말칸 + 제목 글)
func _chip(t: String, kind: String, seed: int) -> Label:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", S.paper(kind, seed, P.SMALL).pad(16, 8))
	var l := S.title(t, P.FS_S + 2)
	p.add_child(l)
	return l


func show_pane(name: String) -> void:
	pane_name = name
	modal.visible = true
	note.text = ""
	for k in panes:
		panes[k].visible = k == name
	if name == "pick":
		choose(chosen)
		_faces()
	PlayerInput.lock_mouse(false)


func close() -> void:
	modal.visible = false
	pane_name = ""


func blocking() -> bool:
	return modal.visible


# 진행 띠 (진행 칸 ~ 넘기기 버튼) 의 화면 사각형, 안 보이면 빈 배열 — 이 층 (20) 이 상태 글 (ui.gd, 10) 위라 겹치면 상태 글이 띠 밑에 깔림
# → ui.gd 가 받침을 그 아래로 (ui_calc status_box_pos). 문구가 두 줄로 접히면 (960 폭) 띠 아래 끝이 내려와 고정 자리로는 못 피함 (사이클 6 병합 리뷰 F1).
# 띠는 band_top 바로 아래 칸이고 이 층은 옮김·배율이 없어 두 position 의 합이 곧 화면 좌표 (ui.gd 의 get_global_rect 와 같은 좌표)
func avoid_rects() -> Array:
	if not band.visible or band.size.y <= 0.0:
		return []
	return [Rect2(band_top.position + band.position, band.size)]


# 메뉴·설정 '튜토리얼': 방 안이면 나와서 바로 캐릭터 고르기
func open_pick() -> void:
	if Store.in_room():
		Store.leave()
	show_pane("pick")


# 캐릭터 카드 초상 (JS portrait 120 온몸, 내 색). 다 그려지기 전이면 다음 프레임에 다시
func _faces() -> void:
	var col := Coords.color(C.PLAYER_PALETTE[int(Prefs.get_value("color", 0)) % C.PLAYER_PALETTE.size()])
	var missing := false
	for ch in char_btns:
		var t := Portrait.tex(ch, col, 120, true)
		char_btns[ch].icon = t
		missing = missing or t == null
	if missing and modal.visible and pane_name == "pick":
		get_tree().create_timer(0.3).timeout.connect(_faces)


func choose(ch: String) -> void:
	chosen = ch if C.FIGURE_CHARS.has(ch) else C.CHAR_DEFAULT
	for k in char_btns:
		char_btns[k].button_pressed = k == chosen
	intro.text = "%s — %s" % [C.CHAR_NAMES[chosen], C.CHAR_INTRO.get(chosen, "")]


func start() -> void:
	if _offline():
		return
	Prefs.set_value("tutorial", "done")
	Prefs.set_value("char", chosen) # 대기실 고른 캐릭터로도 남음
	close()
	done_shown = false
	shown_key = ""
	Net.send({"type": "tutorial", "nick": str(Prefs.get_value("name", "")), "char": chosen})


func _to_menu() -> void:
	close()
	Store.leave()


func _quick_match() -> void:
	if _offline():
		return
	close()
	quick_pending = true
	Store.leave()
	Store.create_room("", str(Prefs.get_value("name", "")))


# 연결이 없을 때 '시작'·'봇 3명과 한 판' (설정 → 튜토리얼 길은 메뉴 문 menu.gd _online_do 를 안 지남): 보내도 버려지니
# Prefs (tutorial = done)·quick_pending 은 안 건드리고 창도 그대로, 메뉴와 같은 글을 띄우고 다시 붙어 봄. 연결이 없으면 true
func _offline() -> bool:
	if Net.is_open():
		return false
	note.text = Menu.OFFLINE_TEXT
	Net.retry()
	return true


func _on_joined(_room, rejoined: bool) -> void:
	if quick_pending and not rejoined and not Store.room.get("practice", false):
		quick_pending = false
		quick_fill = true # 새 방에 봇이 벌써 있는지는 첫 스냅샷에서 앎


# '봇 3명과 한 판': 새 방은 서버가 봇을 이미 채워 둠 → 모자란 만큼만 더하고 시작
static func bots_missing(st: Dictionary) -> int:
	return maxi(0, int(C.TUTORIAL_BOTS) - st.get("players", []).filter(func(p): return p.get("isBot", false)).size())


func _quick_fill(st: Dictionary) -> void:
	if not quick_fill or str(st.get("phase", "")) != "lobby" or Store.me().is_empty() or st.get("tutorial") != null:
		return
	quick_fill = false
	for i in bots_missing(st):
		send_room.call({"type": "addBot"})
	send_room.call({"type": "start"})


func _key_name(id: String) -> String:
	return Keys.key_label(str(PlayerInput.binds.get(id, "")))


# 스냅샷마다: 튜토리얼 방이면 띠 (단계·진행·해냄), 끝이면 끝 화면
func update(st: Dictionary) -> void:
	_quick_fill(st)
	var t = st.get("tutorial")
	if not (t is Dictionary):
		band.visible = false
		return
	if t.get("done", false):
		band.visible = false
		if not done_shown:
			done_shown = true
			var msg := TC.done_message(t.get("results"))
			done_title.text = msg.title
			done_sum.text = msg.text
			done_sum.add_theme_color_override("font_color", S.GOOD if msg.kind == "all" else S.TEXT)
			show_pane("done")
		return
	band.visible = true
	ok_lab.get_parent().visible = bool(t.get("ok", false))
	txt.modulate = Color(0.75, 0.75, 0.75) if t.get("ok", false) else Color.WHITE
	var step := TC.step_of(t.get("id"))
	var me := Store.me()
	var ch := str(me.get("char", chosen)) if not me.is_empty() else chosen
	var key := "%s|%s|%s|%s" % [t.get("i"), t.get("id"), ch, JSON.stringify(PlayerInput.binds)]
	if key == shown_key or step.is_empty():
		return
	shown_key = key
	prog.text = TC.progress_label(int(t.get("i", 0)), int(t.get("n", C.TUTORIAL_STEPS.size())))
	var bb := ""
	var plain := ""
	for part in TC.step_parts(str(step.text), ch, _key_name, func(ids): return Keys.group_label(PlayerInput.binds, ids)):
		var tx := str(part.text).replace("[", "[lb]")
		bb += ("[color=#%s] %s [/color]" % [P.RED.to_html(false), tx]) if part.key else tx
		plain += (" %s " % part.text) if part.key else str(part.text)
	txt.text = bb
	# 폭: 글 한 줄 폭, 최대 640 (JS max-width) 이고 띠 전체가 화면 − 40 안 (JS #tut-band max-width calc(100vw − 40px))
	var vw: float = get_viewport().get_visible_rect().size.x if get_viewport() != null else 1280.0
	var one: float = txt.get_theme_font("normal_font").get_string_size(plain, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x + 4.0
	var others: float = prog.get_parent().get_combined_minimum_size().x + 300.0 # 진행 칸 + 해냄 + 넘기기 자리
	txt.custom_minimum_size.x = clampf(minf(one, 640.0 - 52.0), 120.0, maxf(120.0, vw - 40.0 - others))
	(band.get_node("SkipStep") as Button).text = "이 단계 넘기기 (%s)" % _key_name("tutSkip")


func _on_event(e: Dictionary) -> void:
	var mine: bool = e.get("who") != null and Store.my_id != null and int(e.who) == Store.my_id
	if not mine:
		return
	if e.get("type") == "tutorialOk":
		View.sound_cue.emit("ui", {"key": "clear"})
	elif e.get("type") == "tutorialDone":
		View.sound_cue.emit("ui", {"key": "win"})
