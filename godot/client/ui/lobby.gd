# 대기실 (판 사이): 화면 오른쪽 한 쪽. 위에서부터 방 코드 도장 + 도구 버튼 → 캐릭터 네 칸 (두 줄, 고른 칸이 넓고 높음, 칸 사이가 사선)
# → 이름·색 → 봇·난이도·팀전 (방장) → 상황 해설 칸 + 시작. 모드·맵·체크 상자는 없음 (2026-12-23 재혁: 생존 매치 하나로).
# 자리는 1280×720 기준 (paper_config LOBBY_*) × P.fit(화면), 컨테이너 없이 직접 놓음 (layout) → 스크롤 없음. 방 메시지는 Store.send_room
extends Control

const Gate := preload("res://core/entry_gate.gd")
const C := preload("res://core/config.gd")
const S := preload("res://ui/ui_style.gd")
const P := preload("res://ui/paper_config.gd")
const Kit := preload("res://ui/paper_kit.gd")
const Keys := preload("res://core/keys.gd")
const M := preload("res://ui/match_config.gd")
const Portrait := preload("res://ui/portrait.gd")
const Coords := preload("res://core/coords.gd")
const Prefs := preload("res://ui/ui_prefs.gd")
const R := preload("res://core/report.gd")
const Hats := preload("res://chars/hats.gd")
const Ink := preload("res://ui/comic_ink.gd")

signal open_settings

const BOT_LEVEL_KO := {"easy": "쉬움", "normal": "보통", "hard": "어려움"}
const COPIED_MS := 1400.0
const COPY_NOTE := Rect2(0, 72, 540, 58) # '링크 복사' 바로 아래 종이 (캐릭터 칸 위쪽을 잠깐 덮음): 복사한 주소를 친구가 못 여는 까닭
const COPY_NOTE_MS := 7000.0
const HELP := [["이동", ["fwd", "left", "back", "right"]], ["점프 (공중에서 한 번 더)", ["jump"]], ["대시", ["dash"]], ["때리기", ["attack"]], ["기술", ["skill"]], ["필살기", ["ult"]], ["시점 바꾸기", ["view"]], ["이모트", ["emote"]]]


# 사선으로 잘린 칸: 클릭은 보이는 모양 안에서만 (옆 칸과 네모가 겹침)
class Cell extends Button:
	var box = null # paper_box

	func _has_point(p: Vector2) -> bool:
		return Geometry2D.is_point_in_polygon(p, box.corners(Rect2(Vector2.ZERO, size))) if box != null else Rect2(Vector2.ZERO, size).has_point(p)


var send_room: Callable = func(m: Dictionary): Store.send_room(m) # 방 메시지 보내는 길 (테스트가 바꿔 끼워 무엇을 보내는지 봄)
var code_stamp: Control
var copy_btn: Button
var copy_note: PanelContainer
var copy_label: Label
var public_btn: Button
var tools: Array = [] # 도구 버튼 (줄마다 [버튼 …])
var card_btns := {} # char id → Cell
var arts := {} # char id → 초상 TextureRect
var caps := {} # char id → 이름 Label (안 고른 칸)
var strip_h := 0.0 # 고른 칸 맨 아래 띠 높이 (_place_cells)
var stage_3d: Control # 고른 칸 안 도는 3D 몸 (char_stage.gd). 그래픽 낮춤이면 초상
var cap_box: PanelContainer # 고른 캐릭터 이름 + 기술 이름
var cap_name: Label
var cap_skill: Label
var skill_btn: Button
var look_btn: Button # '꾸미기' (기술 설명 아래)
var look_page: Control # 꾸미기 종이 (look_page.gd) — 대기실보다 넓어 따로 된 층
var look_layer: CanvasLayer
var look_phase := "" # 종이를 연 때의 단계
var skill_card: PanelContainer
var skill_text: RichTextLabel
var help_card: PanelContainer
var help_grid: GridContainer
var name_edit: LineEdit
var swatches: Control
var swatch_btns: Array = []
var team_note: Label
var room_row: Control # 봇·난이도·팀전 (방장)
var bot_minus: Button
var bot_plus: Button
var bot_count: Label
var room_labels: Array = []
var level_btns := {}
var team_btn: Button
var people_box: PanelContainer # 방장이 아닌 사람: 온 사람 이름
var people: Label
var note_box: PanelContainer
var status: Label
var status_key := ""
var start_btn: Button
var k := 1.0
var view_was := Vector2.ZERO
var picked := "" # 고른 (화면에 크게 보이는) 캐릭터
var my_col := Color.WHITE
var cells_key := []
var colors_key := ""
var copied_at := -100000.0
var locked := false # 서버가 아직 우승 표지라 못 바꾸는 동안 (cover_left)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visibility_changed.connect(func():
		if visible:
			if is_inside_tree():
				layout(get_viewport_rect().size)
			if not S.reduced():
				S.slide_in(self, 30.0)
		else:
			_sheet(null))
	code_stamp = S.stamp("----")
	add_child(code_stamp)
	copy_btn = _tool("링크 복사", _copy_link)
	public_btn = _tool("공개로", func(): send_room.call({"type": "setPublic", "on": not Store.room.get("public", false)}))
	tools = [[copy_btn, public_btn], [_tool("설정", func(): open_settings.emit()), _tool("조작법", func(): _sheet(null if help_card.visible else help_card)), _tool("나가기", func(): Store.leave(), "leave")]]

	for id in P.PLAYABLE:
		_cell(id)
	stage_3d = load("res://ui/char_stage.gd").new()
	stage_3d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stage_3d)
	cap_box = _panel("pane", 14, P.MID, 12, 4)
	cap_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 0)
	cap_name = S.title("", P.FS_XL)
	cap_skill = S.note("")
	cv.add_child(cap_name)
	cv.add_child(cap_skill)
	cap_box.add_child(cv)
	add_child(cap_box)
	skill_btn = S.button("기술 설명", func(): _sheet(null if skill_card.visible else skill_card), "ghost", P.FS_S)
	add_child(skill_btn)
	look_btn = S.button("꾸미기", _open_look, "ghost", P.FS_S)
	skill_btn.add_child(look_btn) # 도는 3D 몸 위에 그려지는 산 칸은 ui.gd 가 정해 둔 셋뿐이라 그 자식으로

	# 이름·색
	name_edit = S.line_edit("이름", P.FS_M, int(C.NAME_MAX_LEN))
	name_edit.text_submitted.connect(func(_t): _submit_name())
	name_edit.focus_exited.connect(_submit_name)
	add_child(name_edit)
	swatches = Control.new()
	swatches.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(swatches)
	for i in C.PLAYER_PALETTE.size():
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(func():
			Prefs.set_value("color", i)
			send_room.call({"type": "setColor", "color": i}))
		swatches.add_child(b)
		swatch_btns.append(b)
	team_note = S.title("팀전은 팀 색 고정", P.FS_S)
	team_note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(team_note)

	# 봇·난이도·팀전
	room_row = Panel.new()
	room_row.add_theme_stylebox_override("panel", S.paper("pane", 33, P.SMALL))
	room_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(room_row)
	bot_minus = S.button("−", func(): send_room.call({"type": "removeBot"}), "ghost", P.FS_M)
	bot_plus = S.button("+", func(): send_room.call({"type": "addBot"}), "ghost", P.FS_M)
	bot_count = S.title("0", P.FS_L)
	for id in BOT_LEVEL_KO:
		level_btns[id] = S.button(BOT_LEVEL_KO[id], func(): send_room.call({"type": "botLevel", "level": id}), "ghost", P.FS_S)
	team_btn = S.toggle(func(on): send_room.call({"type": "teamMode", "on": on}))
	room_labels = [S.title("봇", P.FS_S), S.title("팀전", P.FS_S)]
	for c in [room_labels[0], bot_minus, bot_count, bot_plus] + level_btns.values() + [room_labels[1], team_btn]:
		room_row.add_child(c)
	for l in room_labels + [bot_count]:
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	people = S.title("", P.FS_S)
	people.clip_text = true
	people.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	people_box = _panel("pane", 35, P.SMALL, 14, 4) # (글 칸은 넘치면 자르는데, 그러면 자기 테까지 잘려서 종이를 따로)
	people_box.add_child(people)
	add_child(people_box)

	note_box = _panel("note", 21, P.SMALL, 12, 6)
	status = S.title("", P.FS_M)
	status.clip_text = true # 줄은 _say_status 가 칸에 맞춰 나눔
	status.size_flags_vertical = Control.SIZE_FILL
	status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	note_box.add_child(status)
	add_child(note_box)
	start_btn = S.button("시작!", func(): send_room.call({"type": "start"}), "go", P.FS_XL)
	add_child(start_btn)

	# 덮는 종이: 기술 설명 · 조작법
	skill_card = _panel("pane", 41, P.BIG, 20, 10)
	skill_text = RichTextLabel.new()
	skill_text.bbcode_enabled = true
	skill_text.add_theme_color_override("default_color", P.INK)
	S.body(skill_text)
	skill_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	skill_card.add_child(skill_text)
	help_card = _panel("pane", 43, P.BIG, 20, 14)
	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 8)
	hv.add_child(S.title("조작법", P.FS_L))
	help_grid = GridContainer.new()
	help_grid.columns = 2
	help_grid.add_theme_constant_override("h_separation", 24)
	help_grid.add_theme_constant_override("v_separation", 4)
	help_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hv.add_child(help_grid)
	var rep := S.button("성능 보고 복사", func(): R.request_copy(), "ghost", P.FS_S) # F4 도 같음
	rep.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	hv.add_child(rep)
	help_card.add_child(hv)
	for c in [skill_card, help_card]:
		c.visible = false
		c.z_index = 2 # 내 색 칸 (z 1) 도 덮음
		c.gui_input.connect(func(e): # 종이를 누르면 닫힘
			if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
				_sheet(null))
		add_child(c)
	copy_note = _panel("note", 23, P.SMALL, 14, 6)
	copy_label = S.title("", P.FS_S)
	copy_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	copy_note.add_child(copy_label)
	copy_note.visible = false
	copy_note.gui_input.connect(func(e): # 누르면 닫힘
		if e is InputEventMouseButton and e.pressed:
			copy_note.visible = false)
	skill_btn.add_child(copy_note) # 도는 3D 몸 위로 (꾸미기 단추와 같은 까닭)
	look_layer = CanvasLayer.new()
	look_page = load("res://ui/look_page.gd").new()
	look_page.visible = false
	look_page.changed.connect(func(m): send_room.call(m))
	look_layer.add_child(look_page)
	add_child(look_layer)
	picked = P.CHAR_FALLBACK
	layout(P.BASE)
	Store.joined.connect(func(_r, _re): _on_joined())


func _panel(kind: String, seed: int, scale: Array, h: float, v: float) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", S.paper(kind, seed, scale).pad(h, v))
	return pc


func _tool(text: String, cb: Callable, kind := "ghost") -> Button:
	var b := S.button(text, cb, kind, P.FS_S)
	add_child(b)
	return b


func _cell(id: String) -> void:
	var b := Cell.new()
	b.box = S.paper("pane", hash(id) % 97, P.MID)
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		b.add_theme_stylebox_override(st, b.box)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func(): _choose(id))
	add_child(b)
	card_btns[id] = b
	var t := TextureRect.new()
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(t)
	arts[id] = t
	var l := S.title(C.CHAR_NAMES[id], P.FS_L)
	l.add_theme_stylebox_override("normal", S.paper("pane", 17, P.SMALL).pad(12, 2)) # 이름표 종이 (망점 위에 글을 바로 안 얹음)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(l)
	caps[id] = l


# ---------- 놓기 ----------

# 화면 크기에 맞춰 쪽 자리·칸 자리 (오른쪽 끝, 세로 가운데). 테스트도 부름
func layout(view: Vector2) -> void:
	view_was = view
	k = P.fit(view)
	size = Vector2(P.LOBBY_W, P.LOBBY_H) * k
	position = Vector2(view.x - size.x - P.LOBBY_RIGHT * k, maxf((view.y - size.y) * 0.5, 0.0)).round()
	var r := P.at(P.LOBBY_CODE, k)
	code_stamp.fs = P.fs(P.FS_XL, k)
	code_stamp.position = r.position
	r = P.at(P.LOBBY_TOOLS, k)
	var gap := 8.0 * k
	var bh := (r.size.y - gap) * 0.5
	for y in tools.size():
		var row: Array = tools[y]
		var w: float = (r.size.x - gap * (row.size() - 1)) / row.size()
		for x in row.size():
			var b: Button = row[x]
			b.add_theme_font_size_override("font_size", P.fs(P.FS_S, k))
			S.pad(b, 4, 2)
			b.position = r.position + Vector2(x * (w + gap), y * (bh + gap))
			b.size = Vector2(w, bh)
	_place_cells()
	# 이름·색
	r = P.at(P.LOBBY_ME, k)
	name_edit.add_theme_font_size_override("font_size", P.fs(P.FS_M, k))
	for st in ["normal", "focus", "read_only"]:
		name_edit.get_theme_stylebox(st).pad(10 * k, 2 * k)
	name_edit.position = r.position
	name_edit.size = Vector2(176 * k, r.size.y)
	swatches.position = r.position + Vector2(192 * k, 0)
	swatches.size = Vector2(r.size.x - 192 * k, r.size.y)
	team_note.position = swatches.position
	team_note.size = swatches.size
	team_note.add_theme_font_size_override("font_size", P.fs(P.FS_S, k))
	colors_key = ""
	# 방장 줄
	r = P.at(P.LOBBY_ROOM, k)
	room_row.position = r.position
	room_row.size = r.size
	people_box.position = r.position
	people_box.size = r.size
	people.add_theme_font_size_override("font_size", P.fs(P.FS_S, k))
	var x := P.LOBBY_ROOM_PAD.x
	var ry := P.LOBBY_ROOM_PAD.y
	for it in [[room_labels[0], 26, P.FS_S], [bot_minus, 36, P.FS_M], [bot_count, 28, P.FS_L], [bot_plus, 36, P.FS_M], [null, 14, 0], [level_btns.easy, 60, P.FS_S], [level_btns.normal, 60, P.FS_S], [level_btns.hard, 72, P.FS_S], [null, 14, 0], [room_labels[1], 40, P.FS_S], [team_btn, 50, P.FS_S]]:
		if it[0] != null:
			var c: Control = it[0]
			c.add_theme_font_size_override("font_size", P.fs(it[2], k))
			S.pad(c, 3, 2)
			c.position = Vector2(x, ry) * k
			c.size = Vector2(it[1] * k, r.size.y - ry * 2.0 * k)
		x += it[1] + (8.0 if it[0] != null else 0.0)
	r = P.at(P.LOBBY_NOTE, k)
	note_box.position = r.position
	note_box.size = r.size
	status_key = ""
	r = P.at(P.LOBBY_START, k)
	start_btn.position = r.position
	start_btn.size = r.size
	start_btn.add_theme_font_size_override("font_size", P.fs(P.FS_XL * 1.2, k))
	# 덮는 종이
	for it in [[skill_card, P.LOBBY_SKILL], [help_card, P.LOBBY_CELLS]]:
		r = P.at(it[1], k)
		it[0].position = r.position
		it[0].size = r.size
	(skill_card.get_theme_stylebox("panel") as Object).call("pad", 20 * k, 10 * k) # 작은 창에서도 글 폭의 몫이 같게
	skill_text.add_theme_font_size_override("normal_font_size", P.fs(P.FS_S + 2, k)) # skill_bb 와 같은 크기
	look_page.layout(position, k)
	_fit_copy_note()


# 캐릭터 칸: 고른 칸이 있는 줄이 높고 그 줄에서 고른 칸이 넓음. 저마다 제 귀퉁이에 있어 골라도 자리가 안 바뀜
func _place_cells() -> void:
	for b in [skill_btn, look_btn]:
		b.add_theme_font_size_override("font_size", P.fs(P.FS_S, k))
		S.pad(b, 4, 1)
	var btn := (P.LOBBY_SKILL_BTN * k).max(skill_btn.get_combined_minimum_size()).max(look_btn.get_combined_minimum_size())
	strip_h = maxf(float(P.LOBBY_STRIP.h) * k, btn.y * 2.0 + float(P.LOBBY_STRIP.gap) * k) # 작은 창에서는 글자가 덜 줄어 띠가 더 높음
	var r := P.at(P.LOBBY_CELLS, k)
	var i := maxi(P.PLAYABLE.find(picked), 0)
	var gap := P.LOBBY_GUTTER * k
	var tall: float = (r.size.y - gap) * P.LOBBY_ROWS[0]
	var lean: float = r.size.x * P.LOBBY_PICK[1]
	var y := r.position.y
	for row in 2:
		var on: bool = i / 2 == row
		var h := tall if on else r.size.y - gap - tall
		var cut: float = P.LOBBY_PICK[0] if i % 2 == 0 else 1.0 - P.LOBBY_PICK[0]
		_pair(P.PLAYABLE.slice(row * 2, row * 2 + 2), Rect2(r.position.x, y, r.size.x, h), r.size.x * (cut if on else P.LOBBY_ROWS[1]), lean if row == 0 else -lean)
		y += h + gap
	var T: Dictionary = P.LOBBY_STRIP
	var sel: Cell = card_btns[P.PLAYABLE[i]]
	var lean_in := absf(P.LOBBY_PICK[1]) * r.size.x
	var foot := sel.position.y + sel.size.y - float(T.pad) * k
	var right := sel.position.x + sel.size.x - (float(T.pad) * k + (lean_in if i == 0 else 0.0))
	var cap_x := sel.position.x + float(T.pad) * k + (lean_in if i == 3 else 0.0)
	cap_name.text = C.CHAR_NAMES[P.PLAYABLE[i]]
	cap_name.add_theme_font_size_override("font_size", P.fs(P.FS_M, k))
	var rows := skills_of(P.PLAYABLE[i])
	cap_skill.add_theme_font_size_override("font_size", P.fs(P.FS_MIN, k))
	(cap_box.get_theme_stylebox("panel") as Object).call("pad", 12 * k, 3 * k)
	var words: Array = ["%s %s" % [_key("skill"), rows[0][2]], "%s %s" % [_key("ult"), rows[-1][2]]]
	var one: float = S.BODY.get_string_size(" · ".join(words), HORIZONTAL_ALIGNMENT_LEFT, -1, P.fs(P.FS_MIN, k)).x + 24.0 * k
	cap_skill.text = (" · " if cap_x + one <= right - btn.x - float(T.gap) * k else "\n").join(words) # 한 줄이 버튼에 닿으면 (작은 창) 두 줄로, 그만큼 띠도 높아짐
	cap_box.reset_size()
	strip_h = maxf(strip_h, cap_box.size.y)
	for j in P.PLAYABLE.size():
		var id: String = P.PLAYABLE[j]
		var b: Cell = card_btns[id]
		var cap: Label = caps[id]
		var mine := j == i
		var low := i / 2 != j / 2 # 낮은 줄: 이름표 왼쪽, 몸 오른쪽
		cap.add_theme_font_size_override("font_size", P.fs(P.FS_M if low else P.FS_L, k))
		cap.reset_size()
		cap.visible = not mine
		cap.position = Vector2((12.0 if j % 2 == 0 else 40.0 if low else 14.0) * k + (lean if j == 3 and not low else 0.0), b.size.y - cap.size.y - (12 if low else 14) * k)
		var a: TextureRect = arts[id]
		if low:
			a.position = Vector2(b.size.x * 0.36, 6 * k)
			a.size = Vector2(b.size.x * 0.56, b.size.y - 12 * k)
		else:
			var room := _body_rect(b) if mine else _side_rect(b)
			a.position = room.position
			a.size = room.size
		b.disabled = locked
		b.box.fill = my_col if mine else P.GREY if locked else P.PAPER
		b.box.ink = P.INK_SOFT if locked and not mine else P.INK
		b.box.dots = {"color": P.INK if mine else P.GREY, "from": 0.45, "step": P.DOTS[0], "r1": P.DOTS[2]}
		b.queue_redraw()
	var body := _body_rect(sel)
	stage_3d.position = sel.position + body.position
	stage_3d.size = body.size
	# 맨 아래 띠: 왼쪽 이름표, 오른쪽 버튼 두 줄 — 도는 몸은 이 위에만 서서 아무것도 안 가림. 아래 모서리가 기운 만큼 안으로
	skill_btn.size = btn
	skill_btn.position = Vector2(right - skill_btn.size.x, foot - skill_btn.size.y * 2.0 - float(T.gap) * k)
	look_btn.size = btn
	look_btn.position = Vector2(0, skill_btn.size.y + float(T.gap) * k)
	copy_note.position = P.at(COPY_NOTE, k).position - skill_btn.position # 캐릭터를 바꿔도 제자리
	cap_box.position = Vector2(cap_x, foot - cap_box.size.y)


# 고른 칸에서 몸이 서는 자리 (칸 안 좌표): 맨 아래 띠 위 전부
func _body_rect(sel: Cell) -> Rect2:
	var T: Dictionary = P.LOBBY_STRIP
	return Rect2(Vector2(8, 8) * k, Vector2(sel.size.x - 16.0 * k, sel.size.y - strip_h - (8.0 + float(T.pad) - float(T.tuck)) * k))


# 고른 칸 옆의 높은 칸에서 초상 자리: 고른 몸보다 작게, 이름표 위에 발을 붙임
func _side_rect(b: Cell) -> Rect2:
	var h := _body_rect(b).size.y * float(P.LOBBY_SIDE)
	return Rect2(10.0 * k, b.size.y - 44.0 * k - h, b.size.x - 20.0 * k, h)


# 나란한 두 칸: cut = 가르는 자리 (가운데 높이), lean = 위가 오른쪽으로 기운 만큼 (− 면 왼쪽)
func _pair(ids: Array, r: Rect2, cut: float, lean: float) -> void:
	var g := P.LOBBY_GUTTER * k * 0.5
	var h := absf(lean) * 0.5
	var a: Cell = card_btns[ids[0]]
	var b: Cell = card_btns[ids[1]]
	a.position = r.position
	a.size = Vector2(cut + h - g, r.size.y)
	a.box.slant_r = lean
	b.position = r.position + Vector2(cut - h + g, 0)
	b.size = Vector2(r.size.x - cut + h - g, r.size.y)
	b.box.slant_l = lean


func _key(id: String) -> String:
	return Keys.key_label(str(PlayerInput.binds.get(id, "")))


# ---------- 동작 ----------

# 덮는 종이 하나만 (null = 다 닫음)
func _sheet(which) -> void:
	copy_note.visible = false
	for c in [skill_card, help_card]:
		c.visible = c == which
	if look_page != null and which != look_page:
		look_page.close()
	if which == skill_card:
		skill_text.text = skill_bb(picked, k)
	elif which == help_card:
		_fill_help()


# 꾸미기 종이 (표지가 아직 안 끝난 동안에도 바꿀 수 있음 — 서버가 받아 줌)
func _open_look() -> void:
	_sheet(look_page)
	var a: Node = get_parent()
	while a != null and not (a is CanvasLayer):
		a = a.get_parent()
	look_layer.layer = (a as CanvasLayer).layer if a != null else 1
	Prefs.set_value("lookNew", false)
	cells_key = []
	look_phase = str(Store.state.get("phase", ""))
	look_page.open(picked, my_col)


# 기술 줄 [[키, 언제, 이름, 설명], …]
static func skills_of(ch: String) -> Array:
	return M.SKILLS.get(ch, [["skill", "", C.SKILL_NAMES[ch], C.SKILL_DESC.get(ch, "")], ["ult", "", C.ULT_NAMES[ch], C.ULT_DESC.get(ch, "")]])


# 설명은 낱말 사이에서만 줄을 바꿈 (글 칸에 맡기면 '친 쪽으|로' 처럼 낱말 가운데서 갈라짐)
func skill_bb(ch: String, kk: float) -> String:
	var fs := P.fs(P.FS_S + 2, kk)
	var w: float = P.LOBBY_SKILL.size.x * kk - skill_card.get_theme_stylebox("panel").get_minimum_size().x
	var out := "[font=%s][font_size=%d]%s[/font_size][/font]\n" % [S.FONT_PATH, P.fs(P.FS_XL, kk), C.CHAR_NAMES[ch]]
	var gap := "[font_size=%d]\n[/font_size]" % P.fs(P.LOBBY_SKILL_GAP, kk)
	for row in skills_of(ch):
		out += gap + "[font=%s][font_size=%d][color=#%s]%s[/color]  %s[/font_size][/font]%s\n%s\n" % [S.FONT_PATH, P.fs(P.FS_L, kk), P.RED.to_html(false), _key(row[0]), row[2], "  " + row[1] if row[1] != "" else "", "\n".join(Ink.wrap(S.BODY, row[3], fs, w))]
	return out


func _fill_help() -> void:
	for c in help_grid.get_children():
		c.free()
	for h in HELP:
		var ids: Array = h[1]
		help_grid.add_child(S.title(Keys.group_label(PlayerInput.binds, ids) if ids.size() > 1 else _key(ids[0]), P.fs(P.FS_M, k), P.RED))
		help_grid.add_child(S.note(h[0], P.fs(P.FS_BODY + 1, k)))


# 종이 밖을 누르면 닫음 (그 클릭은 막지 않음)
func _input(e: InputEvent) -> void:
	if not (e is InputEventMouseButton) or not e.pressed or not is_visible_in_tree():
		return
	for c in [skill_card, help_card, look_page]:
		if c != null and c.visible and not c.get_global_rect().has_point(get_global_mouse_position()):
			_sheet.call_deferred(null)


# 들어오면: 기억한 이름·색·캐릭터를 서버에. 이제 못 고르는 캐릭터를 기억하고 있으면 닌자로
func _on_joined() -> void:
	var nm := str(Prefs.get_value("name", ""))
	if nm != "":
		send_room.call({"type": "setName", "name": nm})
	var col = Prefs.get_value("color")
	if col != null:
		send_room.call({"type": "setColor", "color": int(col)})
	send_room.call({"type": "setChar", "char": char_pref()})
	var look := Prefs.look_msg()
	if look.hat != "" or look.pose != "":
		send_room.call(look)


static func char_pref() -> String:
	var ch := str(Prefs.get_value("char", P.CHAR_FALLBACK))
	return ch if P.PLAYABLE.has(ch) else P.CHAR_FALLBACK


func _submit_name() -> void:
	var t := name_edit.text.strip_edges()
	Prefs.set_value("name", t)
	if t != str(Store.me().get("nick", "")):
		send_room.call({"type": "setName", "name": t})


# 캐릭터 고르기 (모르는 id 는 아무것도 안 보냄)
func _choose(c: String) -> void:
	if not P.PLAYABLE.has(c):
		return
	Prefs.set_value("char", c)
	send_room.call({"type": "setChar", "char": c})


func _link() -> String:
	var code := str(Store.room.get("code", ""))
	return str(Store.room.get("link", "")) if Store.room.get("link") else "%s?room=%s" % [Net.url.replace("ws://", "http://").replace("wss://", "https://").trim_suffix("/") + "/", code]


func _copy_link() -> void:
	DisplayServer.clipboard_set(_link())
	copied_at = Time.get_ticks_msec()
	copy_btn.text = "복사됨!"
	copy_label.text = link_warning(_link())
	copy_note.visible = copy_label.text != ""
	_fit_copy_note()


# 복사한 링크를 친구가 열 수 있나 (되면 빈 글). 브라우저는 https 나 자기 PC 주소에서만 게임을 켬 → 터널 (start-online) 이 없거나 아직 안 열렸으면 알려 줌
static func link_warning(link: String) -> String:
	if link.begins_with("https://"):
		return ""
	var host := link.get_slice("://", 1).get_slice("/", 0).get_slice(":", 0)
	return "%s 주소입니다. 친구를 부르려면 서버를 start-online으로 켜고, https 주소가 나온 뒤 다시 복사하세요." % ("이 PC에서만 열리는" if host in ["127.0.0.1", "localhost"] else "브라우저에서 안 열리는")


func _fit_copy_note() -> void:
	var r := P.at(COPY_NOTE, k)
	var fs := P.fs(P.FS_S, k)
	copy_label.add_theme_font_size_override("font_size", fs)
	copy_label.text = "\n".join(Ink.wrap(S.FONT, copy_label.text.replace("\n", " "), fs, r.size.x - copy_note.get_theme_stylebox("panel").get_minimum_size().x))
	copy_note.size = r.size


# 대기실 밖 단계의 상태 한 줄 (판 중에 들어온 사람도 이 쪽을 봄): 끝났으면 '종료', 카운트다운·진행 중은 그대로 말함
static func phase_status(phase: String) -> String:
	match phase:
		"countdown":
			return "곧 시작"
		"playing":
			return "라운드 진행 중"
	return "라운드 종료"


# 우승 표지에서 '대기실로' 를 눌러 먼저 왔는데 서버는 아직 표지인가: 남은 초 (아니면 −1). 그동안 서버가 캐릭터·색·봇·팀 바꾸기를 안 받음
static func cover_left(st: Dictionary) -> int:
	var m = st.get("match")
	if str(st.get("phase", "")) != "over" or not (m is Dictionary) or str(m.get("stage", "")) != "cover":
		return -1
	return maxi(1, ceili(float(m.get("left", 0.0) if m.get("left") != null else 0.0) / 1000.0))


# 해설 칸 글
static func status_text(st: Dictionary, host: bool) -> String:
	if cover_left(st) >= 0:
		return "%d초 뒤에 바꿀 수 있습니다" % cover_left(st)
	if str(st.get("phase", "")) != "lobby":
		return phase_status(str(st.get("phase", "")))
	if not st.get("canStart", false):
		return "상대가 없어 시작할 수 없습니다" if host else "다른 사람을 기다리는 중"
	return "%d명 · 시작 가능" % st.get("players", []).size() if host else "방장이 시작하기를 기다리는 중"


# 해설 칸 (폭 w) 에 다 들어가는 가장 큰 글자로, 낱말 사이에서만 줄을 바꿈 — 작은 창에서 긴 글 끝이 잘리지 않게
func _say_status(text: String, w: float) -> void:
	var key := str([text, w])
	if key == status_key:
		return
	status_key = key
	var room := Vector2(w, P.LOBBY_NOTE.size.y * k) - note_box.get_theme_stylebox("panel").get_minimum_size()
	var fs := P.fs(P.FS_M, k)
	var rows := Ink.wrap(S.FONT, text, fs, room.x)
	while fs > P.FS_MIN and (rows.any(func(t): return S.FONT.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > room.x) or rows.size() * (S.FONT.get_height(fs) + status.get_theme_constant("line_spacing")) > room.y):
		fs -= 1
		rows = Ink.wrap(S.FONT, text, fs, room.x)
	status.add_theme_font_size_override("font_size", fs)
	status.text = "\n".join(rows)


# 스냅샷을 보고 내용 맞춤 (ui.gd 가 부름)
func refresh(st: Dictionary) -> void:
	var me := Store.me()
	var host: bool = st.get("hostId") == Store.my_id
	var players: Array = st.get("players", [])
	if is_inside_tree() and get_viewport_rect().size != view_was:
		layout(get_viewport_rect().size)
	var code := str(Store.room.get("code", ""))
	if code_stamp.text != code: # 같은 글을 다시 넣으면 다시 그림 → 구운 판이 스냅샷마다 다시 구워짐
		code_stamp.text = code
	if copy_btn.text != "링크 복사" and Time.get_ticks_msec() - copied_at > COPIED_MS:
		copy_btn.text = "링크 복사"
	if copy_note.visible and Time.get_ticks_msec() - copied_at > COPY_NOTE_MS:
		copy_note.visible = false
	locked = cover_left(st) >= 0
	public_btn.disabled = not host or locked
	public_btn.text = "비공개로" if Store.room.get("public", false) else "공개로"
	var can: bool = host and st.get("canStart", false)
	start_btn.visible = host
	start_btn.disabled = not can
	start_btn.text = "한 번 더!" if str(st.get("phase", "")) == "over" else "시작!"
	note_box.size.x = (P.LOBBY_NOTE.size.x if host else P.LOBBY_W) * k
	_say_status(status_text(st, host), note_box.size.x)
	# 방장 줄 / 온 사람
	room_row.visible = host
	people_box.visible = not host
	people.text = " · ".join(players.map(func(p): return str(p.get("nick", "")) if str(p.get("nick", "")) != "" else str(p.get("name", "?"))))
	var bots := players.filter(func(p): return p.get("isBot", false)).size()
	bot_count.text = str(bots)
	bot_plus.disabled = players.size() >= int(C.MAX_PLAYERS) or locked
	bot_minus.disabled = bots == 0 or locked
	S.choose(level_btns, str(st.get("botLevel", "normal")), P.fs(P.FS_S, k), Vector2(3, 2))
	var team := bool(st.get("teamMode", false))
	if (team_btn.text == "켬") != team:
		S.set_toggle(team_btn, team)
		S.pad(team_btn, 3, 2)
	for b in level_btns.values() + [team_btn]:
		b.disabled = locked
	# 캐릭터
	var ch := str(me.get("char", ""))
	if not P.PLAYABLE.has(ch):
		ch = char_pref()
	my_col = Coords.color(C.PLAYER_PALETTE[int(me.get("color", me.get("slot", 0))) % C.PLAYER_PALETTE.size()])
	var ck := [ch, my_col, k, locked, PlayerInput.binds.get("skill"), PlayerInput.binds.get("ult"), Prefs.get_value("lookNew", false)]
	if ck != cells_key:
		cells_key = ck
		picked = ch
		_place_cells()
		S.style_button(look_btn, "armed" if Prefs.get_value("lookNew", false) else "ghost", P.fs(P.FS_S, k)) # 새로 받은 것이 있으면 빨강
		S.pad(look_btn, 4, 2)
		if skill_card.visible:
			skill_text.text = skill_bb(picked, k)
	_arts(ch, Hats.look(ch, Prefs.worn("hat")))
	var nk := str(me.get("nick", ""))
	if nk == "": # 서버가 이름을 아직 모름 (매치 중에 들어옴): 기억해 둔 이름을 지우지 않음
		nk = str(Prefs.get_value("name", ""))
	if not name_edit.has_focus() and name_edit.text != nk: # 같은 글을 다시 넣어도 LineEdit 는 다시 그림 (W16)
		name_edit.text = nk
	_render_colors(st, me)


# 고른 칸 = 도는 3D 몸 (그래픽 낮춤이면 초상), 나머지 = 초상
func _arts(ch: String, look: String) -> void:
	var low := bool(View.settings.get("lowGfx", false))
	stage_3d.visible = not low
	var wait := false # W42: 큰 몸 만들기 (~10ms) 차례가 아님 → 다음 갱신에
	if not low:
		if not stage_3d.call("pending", look, my_col):
			stage_3d.call("show_char", look, my_col)
		elif (Gate.entered or Gate.no_split("portrait")) and Gate.ok("ui.stage"): # W45: 방 입장 첫 바퀴가 끝난 뒤에
			var tg := Gate.t()
			stage_3d.call("show_char", look, my_col)
			Gate.done("ui.stage", tg)
		else:
			wait = true
	var live: bool = not low and (wait or stage_3d.call("active"))
	for id in arts:
		var a: TextureRect = arts[id]
		a.visible = not (live and id == ch)
		if a.visible:
			var t: Texture2D = Portrait.tex(look if id == ch else id, my_col, P.CHAR_ART_PX, true)
			if a.texture != t:
				a.texture = t


# 색 칸: 내 색은 크게, 남이 쓰는 색은 바랜 채 못 누름. 팀전은 팀 색이라 숨김
func _render_colors(st: Dictionary, me: Dictionary) -> void:
	var used := {}
	for p in st.get("players", []):
		if p.get("id") != Store.my_id and p.get("color") != null:
			used[int(p.color)] = true
	var team := bool(st.get("teamMode", false))
	var key := "%s|%s|%s|%s|%s" % [str(used.keys()), str(me.get("color")), team, k, locked]
	if key == colors_key:
		return
	colors_key = key
	swatches.visible = not team
	team_note.visible = team
	var n := swatch_btns.size()
	var step := swatches.size.x / n
	for i in n:
		var b: Button = swatch_btns[i]
		var mine: bool = me.get("color") != null and int(me.color) == i
		var w := step * (1.12 if mine else 0.7)
		b.size = Vector2(w, w * 1.15)
		b.position = Vector2(step * (i + 0.5) - w * 0.5, (swatches.size.y - b.size.y) * 0.5)
		var off: bool = used.has(i) or locked and not mine
		b.disabled = off or locked
		b.z_index = 1 if mine else 0
		var c := Coords.color(C.PLAYER_PALETTE[i])
		for sn in ["normal", "hover", "pressed", "disabled"]:
			var sb = S.paper("flat", i, [3.0 if mine else 2.0, Vector2.ZERO]).pad(0, 0) # 여백이 있으면 버튼 최소 폭이 칸보다 커져 옆 색을 덮음
			sb.fill = c.lerp(P.GREY, 0.78) if off else c
			sb.ink = P.INK_SOFT if off else P.INK
			b.add_theme_stylebox_override(sn, sb)


func _process(_d: float) -> void:
	if look_page.visible and str(Store.state.get("phase", "")) != look_phase: # 방장이 시작함: 전환 띠보다 먼저 치움
		_sheet(null)
	if visible and is_inside_tree() and get_viewport_rect().size != view_was:
		layout(get_viewport_rect().size)
