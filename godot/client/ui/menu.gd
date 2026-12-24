# 메뉴 (방 밖, 첫 화면): 왼쪽 위 색 글자 로고, 그 아래 비스듬히 밀린 버튼 5개 (방 만들기만 크고 노랑), 오른쪽 위 회차 표, 오른쪽 아래 내 이름.
# '방 만들기' 는 누르면 바로 방 (클릭 1번). '코드로 들어가기'·'공개 방' 은 버튼 옆 말풍선으로 펼침 (한 번에 하나). 뒤 그림은 title/title.gd.
# 자리는 1280×720 기준 (paper_config MENU_*) × P.fit(화면). 컨테이너 없이 직접 놓음 → 트리 밖 테스트도 자리를 봄
extends Control

const C := preload("res://core/config.gd")
const S := preload("res://ui/ui_style.gd")
const P := preload("res://ui/paper_config.gd")
const Kit := preload("res://ui/paper_kit.gd")
const Prefs := preload("res://ui/ui_prefs.gd")
const Opts := preload("res://core/opts.gd")
const Lobby := preload("res://ui/lobby.gd")

const OFFLINE_TEXT := "서버에 연결되지 않았습니다. 다시 연결하는 중입니다." # 연결 없이 눌렀을 때 (보내도 아무 일도 안 일어남)
const DOWN_TEXT := "서버에 연결할 수 없습니다" # 3초 안에 못 붙음 (Net.down)
const DOWN_SELF := "서버가 꺼져 있습니다. start-lan을 먼저 켜세요." # 이 PC 서버인데 옆에 서버 프로그램이 없음 (소스에서 돌릴 때)
const HERE_TEXT := "내 PC 서버를 켜는 중…"
const BTNS := [["create", "방 만들기", "go"], ["code", "코드로 들어가기", "big"], ["list", "공개 방", "big"], ["practice", "연습", "big"], ["settings", "설정", "big"]]

signal open_settings

var nick: LineEdit
var nick_box: PanelContainer
var msg: Label
var msg_box: PanelContainer
var here_btn: Button # '내 PC에서 열기' (서버가 꺼져 있을 때만)
var down_msg := false # 지금 글이 접속 글인가 (붙으면 저절로 지움 — 다른 글은 안 건드림)
var room_code: LineEdit
var join_btn: Button
var list_box: VBoxContainer
var scroll: ScrollContainer
var count_label: Label
var bigs := {} # 이름 → Button
var panes := {} # "code"·"list" → 말풍선
var logo: Control
const TAG_WIDER := 44.0 # 맵 셋 이름이 들어가게 딱지를 왼쪽으로 넓힘 (기준 화면 px)
var tag: PanelContainer
var tag_a: Label
var tag_b: Label
var list_key := ""
var k := 1.0 # 배치 배율


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	logo = Kit.Logo.new()
	add_child(logo)
	for b in BTNS:
		var id: String = b[0]
		var btn := S.button(b[1], press.bind(id), b[2], P.MENU_BTNS[id][4])
		bigs[id] = btn
		add_child(btn)

	tag = _panel("pane", 31, P.BIG, 8, 6)
	var tv := VBoxContainer.new()
	tv.alignment = BoxContainer.ALIGNMENT_CENTER
	tv.add_theme_constant_override("separation", 0)
	tag_a = S.title("제 2 화", P.FS_L)
	tag_b = S.title("2~8명 · 옥상·지하철·공사장", P.FS_S, P.RED)
	for l in [tag_a, tag_b]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tv.add_child(l)
	tag.add_child(tv)
	add_child(tag)

	nick_box = _panel("pane", 8, P.MID, 14, 6)
	var nr := HBoxContainer.new()
	nr.add_theme_constant_override("separation", 10)
	nr.add_child(S.title("이름", P.FS_S))
	nick = S.line_edit("머리 위에 표시", P.FS_M, int(C.NAME_MAX_LEN))
	nick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nick.text = str(Prefs.get_value("name", ""))
	nick.text_changed.connect(func(t): Prefs.set_value("name", t.strip_edges()))
	nr.add_child(nick)
	nick_box.add_child(nr)
	add_child(nick_box)

	msg_box = _panel("danger", 6, P.SMALL, 12, 6)
	var mr := HBoxContainer.new()
	mr.add_theme_constant_override("separation", 20)
	msg = S.note("", P.FS_BODY, P.PAPER)
	mr.add_child(msg)
	here_btn = S.button("내 PC에서 열기", _open_here, "ghost", P.FS_S)
	here_btn.visible = false
	mr.add_child(here_btn)
	msg_box.add_child(mr)
	msg_box.visible = false
	add_child(msg_box)

	# 코드로 들어가기
	var kline := HBoxContainer.new()
	kline.add_theme_constant_override("separation", 14)
	room_code = S.line_edit("ABCD", P.FS_XL, int(C.ROOM_CODE_LEN))
	room_code.alignment = HORIZONTAL_ALIGNMENT_CENTER
	room_code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	room_code.text_changed.connect(func(t):
		var up: String = str(t).to_upper()
		if up != t:
			var at := room_code.caret_column
			room_code.text = up
			room_code.caret_column = at)
	room_code.text_submitted.connect(func(_t): _online_do(func(): _join(room_code.text)))
	kline.add_child(room_code)
	join_btn = S.button("들어가기", func(): _online_do(func(): _join(room_code.text)), "ghost", P.FS_L)
	kline.add_child(join_btn)
	_bubble("code", kline, 17)

	# 공개 방
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 8)
	count_label = S.title("", P.FS_M)
	lv.add_child(count_label)
	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_box = VBoxContainer.new()
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_box.add_theme_constant_override("separation", 10)
	scroll.add_child(list_box)
	S.style_scroll(scroll)
	lv.add_child(scroll)
	_bubble("list", lv, 23)

	resized.connect(func(): layout(size))
	Store.rooms_changed.connect(func(_l): _render_list())
	Store.join_error.connect(func(r): _msg(str(r)))
	Store.left_room.connect(func(r): _msg(str(r)))
	Net.outdated.connect(func(t): _msg(t))
	_render_list()
	layout(get_viewport_rect().size if is_inside_tree() else P.BASE)


func _panel(kind: String, seed: int, scale: Array, h: float, v: float) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", S.paper(kind, seed, scale).pad(h, v))
	return pc


# 버튼 옆 말풍선 (꼬리가 버튼을 가리킴)
func _bubble(id: String, body: Control, seed: int) -> void:
	var pc := _panel("pane", seed, P.BIG, 18, 14)
	pc.add_child(body)
	pc.visible = false
	add_child(pc)
	panes[id] = pc


# 화면 크기에 맞춰 놓기 (기준 자리 × 배율, 오른쪽 것은 오른쪽 끝에서). 테스트도 부름
func layout(view: Vector2) -> void:
	k = P.fit(view)
	logo.fs = P.LOGO_FS * k
	logo.position = P.MENU_LOGO * k
	var shift := Vector2(maxf(view.x - P.BASE.x * k, 0.0), maxf(view.y - P.BASE.y * k, 0.0)) # 기준보다 넓은·긴 화면에서 남는 자리
	var dy := shift.y * 0.4
	for id in bigs:
		var m: Array = P.MENU_BTNS[id]
		var b: Button = bigs[id]
		b.add_theme_font_size_override("font_size", P.fs(m[4], k))
		b.position = Vector2(m[0] * k, m[1] * k + dy)
		b.size = Vector2(m[2], m[3]) * k
	tag_a.add_theme_font_size_override("font_size", P.fs(P.FS_L, k))
	tag_b.add_theme_font_size_override("font_size", mini(P.fs(P.FS_S, k), P.FS_S - 1))
	for it in [[tag, P.MENU_TAG.grow_side(SIDE_LEFT, TAG_WIDER), Vector2(shift.x, 0)], [nick_box, P.MENU_NICK, shift]]:
		var r := P.at(it[1], k)
		it[0].position = r.position + it[2]
		it[0].size = r.size
	tag.position.x -= maxf(0.0, tag.size.x - P.at(P.MENU_TAG, k).size.x - TAG_WIDER * k) # 작은 창에선 글자가 칸만큼 안 줄어듦: 넘치는 만큼 왼쪽으로
	nick.add_theme_font_size_override("font_size", P.fs(P.FS_M, k))
	msg_box.position = Vector2(P.MENU_MSG.x * k, P.MENU_MSG.y * k + shift.y)
	room_code.add_theme_font_size_override("font_size", P.fs(P.FS_XL, k))
	join_btn.add_theme_font_size_override("font_size", P.fs(P.FS_L, k))
	for it in [["code", P.MENU_CODE], ["list", P.MENU_LIST]]:
		var r := P.at(it[1], k)
		var pc: PanelContainer = panes[it[0]]
		pc.position = r.position + Vector2(0, dy)
		pc.size = r.size if it[0] == "code" else Vector2(r.size.x, _list_h())
		var sb = pc.get_theme_stylebox("panel")
		sb.tail = P.TAIL[0]
		sb.tail_at = bigs[it[0]].position.y + bigs[it[0]].size.y * 0.5 - pc.position.y


# 공개 방 말풍선 높이: 방 수만큼 (MENU_LIST 높이까지, 넘치면 안에서 스크롤)
func _list_h() -> float:
	var n := list_box.get_child_count()
	return minf(P.MENU_LIST_HEAD + n * P.MENU_ROW_H, P.MENU_LIST.size.y * k)


func press(id: String) -> void:
	match id:
		"create":
			open(null)
			_online_do(_create)
		"practice":
			open(null)
			_online_do(_practice)
		"settings":
			open_settings.emit()
		_:
			open(null if panes[id].visible else id)


# 말풍선 하나만 (null 이면 다 접음). 코드면 바로 칠 수 있게 커서
func open(which) -> void:
	for id in panes:
		panes[id].visible = id == which
		bigs[id].add_theme_stylebox_override("normal", S.button_box("big", "hover" if id == which else "normal", false, absi(hash(bigs[id].text)) % 997, P.BIG))
	if which == "code" and is_inside_tree():
		room_code.grab_focus()


func _msg(t: String, about_down := false, here := false) -> void:
	msg.text = t
	down_msg = about_down
	here_btn.visible = here
	msg_box.visible = t != ""
	msg_box.reset_size()


func _nick() -> String:
	return nick.text.strip_edges()


func _process(_d: float) -> void:
	if is_visible_in_tree():
		_show_down(Net.down(), Net.is_open())


# 서버에 못 붙은 지 3초: 글 + '내 PC에서 열기'. 붙으면 지움
func _show_down(is_down: bool, open_now: bool) -> void:
	if is_down:
		var here: bool = not Opts.web() and (Net.url != Net.local_url() or Net.server_file() != "")
		var t := DOWN_TEXT if here or Opts.web() else DOWN_SELF
		if msg.text != t or here_btn.visible != here:
			_msg(t, true, here)
	elif open_now and (down_msg or msg.text == OFFLINE_TEXT):
		_msg("")


func _open_here() -> void:
	Net.open_here()
	_msg(HERE_TEXT, true)


# 버튼·Enter 가 지나는 문: 서버에 붙어 있을 때만 action. 아니면 (끊김·다시 붙는 중·포기) 글로 알리고 다시 붙어 봄
func _online_do(action: Callable) -> void:
	if Net.is_open():
		action.call()
		return
	if Net.stopped != "": # 약속 번호가 달라 멈춘 서버
		_msg(Net.stopped)
		return
	_msg(OFFLINE_TEXT)
	Net.retry()


# 방 이름은 서버가 '내 이름의 방' 으로. 방 옵션은 따로 안 보냄 (2026-12-23: 돌발 이벤트·필드 아이템 자동 켬 없앰)
func _create() -> void:
	_msg("")
	Store.create_room("", _nick())


func _join(code: String) -> void:
	_msg("")
	Store.join(code)


func _practice() -> void:
	_msg("")
	Net.send({"type": "practice", "nick": _nick()})


# 공개 방 한 줄: 방 이름 / 사람 + 봇 · 난이도 · 팀전
static func room_line(r: Dictionary) -> String:
	var out := "%d/%d명" % [int(r.get("humans", 0)), int(r.get("max", C.MAX_PLAYERS))]
	if float(r.get("bots", 0)) > 0:
		out += " + 봇 %d (%s)" % [int(r.bots), Lobby.BOT_LEVEL_KO.get(str(r.get("botLevel", "")), "보통")]
	return out + (" · 팀전" if r.get("teamMode", false) else "")


func _render_list() -> void:
	var L: Dictionary = Store.rooms_list
	var rooms: Array = L.get("rooms", [])
	var full: bool = float(L.get("count", 0)) >= float(L.get("max", 1)) and not L.is_empty()
	bigs.create.disabled = full
	count_label.text = "지금 열린 방 %d개" % rooms.size() if not rooms.is_empty() else "열린 방이 없습니다"
	var key := JSON.stringify(rooms)
	if key == list_key:
		return
	list_key = key
	for c in list_box.get_children():
		c.free()
	for i in rooms.size():
		var r: Dictionary = rooms[i]
		var row_box := _panel("mine" if i % 2 == 0 else "pane", i + 3, P.SMALL, 12, 5)
		var row := HBoxContainer.new()
		row_box.add_child(row)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 0)
		var nm := S.title(str(r.get("name", "")), P.FS_M)
		nm.clip_text = true
		info.add_child(nm)
		info.add_child(S.note(room_line(r)))
		row.add_child(info)
		var is_full: bool = float(r.get("humans", 0)) + float(r.get("bots", 0)) >= float(r.get("max", C.MAX_PLAYERS))
		var code_s := str(r.get("code", ""))
		var b := S.button("꽉 참" if is_full else "들어가기", func(): _online_do(func(): _join(code_s)), "ghost", P.FS_S)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.disabled = is_full
		row.add_child(b)
		list_box.add_child(row_box)
	layout(Vector2(P.BASE if size == Vector2.ZERO else size))
