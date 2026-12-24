# W4 화면 노드를 실제로 만들어 값을 읽는 테스트: 점수 띠 다시 그리기 (JS scoreKey) · 화면별 핵심 크기·여백·글자 크기 (JS index.html 과 대조해 고친 값)
# 러너 (_initialize) 동안엔 root 가 트리 밖이라 _ready 가 안 불림 → 직접 부르고, 끝에 지움
extends RefCounted

const C := preload("res://core/config.gd")
const U := preload("res://ui/ui_calc.gd")
const S := preload("res://ui/ui_style.gd")
const P := preload("res://ui/paper_config.gd")
const PaperBox := preload("res://ui/paper_box.gd")
const VIEWS := [Vector2(960, 540), Vector2(1280, 720), Vector2(1920, 1080)] # UI 좌표 크기 (1920 은 UI 배율 100% 로 고정한 큰 창)

const Prefs := preload("res://ui/ui_prefs.gd")
const Keys := preload("res://core/keys.gd")

var errors: Array = []


func check(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


func _make(path: String) -> Node:
	var n: Node = load(path).new()
	n._ready()
	return n


func _player(id: int, slot: int, wins: int) -> Dictionary:
	return {"id": id, "slot": slot, "name": "P%d" % (slot + 1), "nick": "", "wins": wins, "score": 0, "color": slot, "alive": true}


# hud.score_band: 같은 스냅샷이면 점수 띠 노드를 그대로 둠 (JS updateScore scoreKey), 승수가 바뀌면 다시 만듦 — 예전엔 스냅샷마다 (30Hz) 다 지우고 새로
func test_score_band_rebuilds_only_on_change() -> void:
	var keep := [Store.my_id, Store.room]
	Store.my_id = 1
	Store.room = {"code": "ABCD"}
	var hud = _make("res://ui/hud.gd")
	var st := {"phase": "over", "mode": "survival", "teamMode": false, "players": [_player(1, 0, 0), _player(2, 1, 0), _player(3, 2, 0)], "match": {"goal": 5}, "round": {"n": 0}}
	var vp := Vector2(1280, 720)
	hud.score_band(st, vp, true)
	var first: Array = hud.score_bar.get_children()
	check(first.size() > 0 and hud.score_panel.visible, "판 사이 점수 칸이 보임 (%d칸)" % first.size())
	hud.score_band(st.duplicate(true), vp, true) # 다음 스냅샷 (내용 같음)
	var second: Array = hud.score_bar.get_children()
	check(second == first and first.all(func(c): return is_instance_valid(c)), "같은 스냅샷 두 번이면 노드 그대로")
	var st2: Dictionary = st.duplicate(true)
	st2.players[1].wins = 1
	hud.score_band(st2, vp, true)
	check(not first.any(func(c): return is_instance_valid(c)), "승수가 바뀌면 다시 만듦")
	var third: Array = hud.score_bar.get_children()
	hud.score_panel.visible = false # ui.gd 가 메뉴 화면에서 숨김 → 다시 대기실이면 내용이 같아도 보여야 함
	hud.score_band(st2, vp, true)
	check(hud.score_panel.visible and hud.score_bar.get_children() != third, "밖에서 숨겼으면 다시 그림")
	# 매치 목표가 바뀌면 (사람이 나가 5승 → 3승) 다시
	var k: Dictionary = st2.duplicate(true)
	k.merge({"phase": "playing", "match": {"goal": 5}}, true)
	hud.score_band(k, vp, false)
	var kc: Array = hud.score_bar.get_children()
	hud.score_band(k.duplicate(true), vp, false)
	check(hud.score_bar.get_children() == kc, "같으면 그대로")
	k.match.goal = 3
	hud.score_band(k, vp, false)
	check(hud.score_bar.get_children() != kc, "목표 승수가 바뀌면 다시")
	hud.free()
	Store.my_id = keep[0]
	Store.room = keep[1]


func _sb(c: Control, st := "normal") -> StyleBox:
	return c.get_theme_stylebox(st)


# 버튼 글이 종이 모양 (모서리가 어긋난 네모) 안에 다 들어오는지
func _button_text_in(b: Button) -> bool:
	var sb = _sb(b)
	var font := b.get_theme_font("font")
	var z := font.get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, _fs(b))
	var h := font.get_ascent(_fs(b)) * 0.8 # 한글 글자 높이 (위아래 빈 곳 빼고)
	var poly: PackedVector2Array = sb.outline(Rect2(Vector2.ZERO, b.size)) if sb is PaperBox else PackedVector2Array([Vector2.ZERO, Vector2(b.size.x, 0), b.size, Vector2(0, b.size.y)])
	var mid := b.size * 0.5
	for s in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		if not Geometry2D.is_point_in_polygon(mid + s * Vector2(z.x, h) * 0.5, poly):
			return false
	return true


# 한 줄 글 칸 (Label·LineEdit) 이 자기 폭 안에 들어오는지
func _line_in(c: Control, text: String) -> bool:
	var sb := _sb(c)
	return c.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, _fs(c)).x <= c.size.x - sb.get_margin(SIDE_LEFT) - sb.get_margin(SIDE_RIGHT)


func _rect(c: Control) -> Rect2:
	return Rect2(c.position, c.size)


# 겹치면 안 되는 칸들이 서로 안 겹침 (그림자·먹 테 두께만큼은 봐줌)
func _apart(list: Array, what: String) -> void:
	for i in list.size():
		for j in range(i + 1, list.size()):
			check(not _rect(list[i]).grow(-1.0).intersects(_rect(list[j]).grow(-1.0)), "%s: %d·%d 칸이 겹침 %s %s" % [what, i, j, str(_rect(list[i])), str(_rect(list[j]))])


func _fs(c: Control, nm := "font_size") -> int:
	return c.get_theme_font_size(nm)


# 안 여백 [왼, 위, 오른, 아래]
func _m(s: StyleBox) -> Array:
	return [int(s.content_margin_left), int(s.content_margin_top), int(s.content_margin_right), int(s.content_margin_bottom)]


# 메뉴: 세 크기에서 버튼·로고·이름 칸이 화면 안, 서로 안 겹치고 글이 종이 밖으로 안 나감. 방 만들기가 가장 크고 (한 번에 눈에 들어옴) 자리가 어긋남 (가운데 정렬 카드 나열 아님)
func test_menu_paper_fits() -> void:
	var m = _make("res://ui/menu.gd")
	for view in VIEWS:
		m.layout(view)
		var screen := Rect2(Vector2.ZERO, view)
		var list: Array = m.bigs.values() + [m.nick_box, m.tag]
		for c in list:
			check(screen.encloses(_rect(c)), "%s 화면 안: %s %s" % [str(view), c.name, str(_rect(c))])
		_apart(list, "메뉴 %s" % str(view))
		for id in m.bigs:
			check(_button_text_in(m.bigs[id]), "%s 버튼 '%s' 글이 종이 안" % [str(view), m.bigs[id].text])
		var logo := Rect2(m.logo.position, m.logo.custom_minimum_size) # (트리 밖이라 size 는 옛 최소 크기에 걸림)
		check(screen.encloses(logo) and logo.end.y <= m.bigs.create.position.y + 2.0, "%s 로고 자리: %s → 버튼 %s" % [str(view), str(logo), str(m.bigs.create.position)])
		for id in m.panes: # 말풍선: 버튼 오른쪽, 화면 안
			check(m.panes[id].position.x > m.bigs[id].position.x + m.bigs[id].size.x and screen.encloses(_rect(m.panes[id])), "%s 말풍선 %s: %s" % [str(view), id, str(_rect(m.panes[id]))])
	var areas: Array = m.bigs.values().map(func(b): return b.size.x * b.size.y)
	check(areas[0] == areas.max() and areas.count(areas[0]) == 1, "방 만들기가 혼자 가장 큼 %s" % str(areas))
	check(m.bigs.values().map(func(b): return b.position.x).max() > m.bigs.values().map(func(b): return b.position.x).min(), "버튼 왼쪽 끝이 어긋남")
	check(m.bigs.keys() == ["create", "code", "list", "practice", "settings"], "메뉴 버튼 %s" % str(m.bigs.keys()))
	m.free()


# 켜자마자 눌림: 타이틀·처음 묻기 없이 메뉴가 바로 보이고, 방 만들기는 클릭 한 번 (펼치는 단계 없음), 코드·공개 방만 말풍선
func test_menu_one_click_create() -> void:
	var m = _make("res://ui/menu.gd")
	check(m.visible and m.panes.values().all(func(p): return not p.visible), "처음엔 말풍선이 다 접힘")
	m.press("create")
	check(m.panes.values().all(func(p): return not p.visible) and m.msg.text == m.OFFLINE_TEXT, "방 만들기는 바로 (여기선 연결 없음 글): '%s'" % m.msg.text)
	m.press("code")
	check(m.panes.code.visible and not m.panes.list.visible, "코드 말풍선")
	m.press("list")
	check(m.panes.list.visible and not m.panes.code.visible, "하나만 펼침")
	m.press("list")
	check(not m.panes.list.visible, "다시 누르면 접힘")
	m.free()
	var ui_src := FileAccess.get_file_as_string("res://ui/ui.gd") + FileAccess.get_file_as_string("res://main.gd") + FileAccess.get_file_as_string("res://title/title.gd")
	check(not ui_src.contains("title_on") and not ui_src.contains("title_scene.gd\")"), "켤 때 타이틀이 없음")


# 공개 방 말풍선: 방 수만큼 길어지고 (MENU_LIST 높이까지), 줄 글은 사람·봇 (난이도)·팀전
func test_menu_room_list() -> void:
	var keep = Store.rooms_list
	var m = _make("res://ui/menu.gd")
	var room := func(i: int) -> Dictionary: return {"code": "AB%02d" % i, "name": "방%d" % i, "humans": 1.0, "bots": 2.0, "max": 8.0, "botLevel": "hard", "teamMode": i == 1}
	var hs := []
	for n in [0, 2, 30]:
		Store.rooms_list = {"rooms": range(n).map(room), "count": float(n), "max": 100.0}
		m._render_list()
		check(m.list_box.get_child_count() == n, "방 %d줄" % n)
		hs.append(m._list_h())
	check(hs[0] < hs[1] and hs[1] < hs[2] and is_equal_approx(hs[2], P.MENU_LIST.size.y), "말풍선 높이 %s" % str(hs))
	check(m.count_label.text == "지금 열린 방 30개", m.count_label.text)
	check(m.room_line(room.call(0)) == "1/8명 + 봇 2 (어려움)" and m.room_line(room.call(1)) == "1/8명 + 봇 2 (어려움) · 팀전", "방 줄 '%s'" % m.room_line(room.call(1)))
	check(m.room_line({"humans": 3.0, "bots": 0.0, "max": 8.0}) == "3/8명", "봇이 없으면 안 적음")
	m.free()
	Store.rooms_list = keep


func _lobby_state(n: int, extra := {}) -> Dictionary:
	var ps := []
	for i in n:
		var p := _player(i + 1, i, 0)
		p["char"] = "ninja"
		p["isBot"] = i > 0
		ps.append(p)
	var st := {"phase": "lobby", "mode": "survival", "hostId": 1, "canStart": n > 1, "botLevel": "normal", "players": ps, "round": {"n": 0}}
	st.merge(extra, true)
	return st


# 대기실: 세 크기에서 쪽이 화면 안 (스크롤 칸이 없고 시작 버튼이 다 보임), 칸끼리 안 겹치고 글이 종이 안. 체크 상자·고르기 목록 (모드·맵) 0
func test_lobby_paper_fits() -> void:
	var keep := [Store.my_id, Store.room, Store.state, Store._players_by_id, View.settings.get("lowGfx")]
	View.settings["lowGfx"] = true # 트리 밖 — 3D 몸 대신 초상
	var l = _make("res://ui/lobby.gd")
	Store.my_id = 1
	Store.room = {"code": "WXYZ"}
	for host in [true, false]:
		for view in VIEWS:
			var st := _lobby_state(8, {"hostId": 1 if host else 2})
			Store.state = st
			Store._players_by_id = {1: st.players[0]}
			l.layout(view)
			l.refresh(st)
			var tag := "%s %s" % [str(view), "방장" if host else "손님"]
			check(Rect2(Vector2.ZERO, view).encloses(_rect(l)), "%s 쪽이 화면 안: %s" % [tag, str(_rect(l))])
			var page := Rect2(Vector2.ZERO, l.size)
			var row: Control = l.room_row if host else l.people_box
			var list: Array = [l.code_stamp, l.name_edit, l.swatches, row, l.note_box] + l.tools[0] + l.tools[1] + ([l.start_btn] if host else [])
			for c in list + l.card_btns.values():
				check(page.grow(0.5).encloses(_rect(c)), "%s 쪽 안: %s %s" % [tag, c.get_class(), str(_rect(c))])
			_apart(list + [l.card_btns.ninja, l.card_btns.builder], tag)
			for b in l.tools[0] + l.tools[1] + [l.bot_minus, l.bot_plus, l.team_btn, l.skill_btn] + l.level_btns.values() + ([l.start_btn] if host else []):
				check(_button_text_in(b), "%s 버튼 '%s' 글이 종이 안 (%s)" % [tag, b.text, str(b.size)])
			for b in l.room_row.get_children():
				check(Rect2(Vector2.ZERO, l.room_row.size).encloses(_rect(b)), "%s 방장 줄 안: %s" % [tag, str(_rect(b))])
			for i in l.swatch_btns.size(): # 색 칸: 줄 안, 옆 칸을 안 덮음 (내 색만 조금 큼)
				var b: Control = l.swatch_btns[i]
				check(Rect2(Vector2.ZERO, l.swatches.size).grow(2.0).encloses(_rect(b)) and b.size.x <= l.swatches.size.x / 14.0 * 1.13, "%s 색 칸 %d: %s" % [tag, i, str(_rect(b))])
			check(l.start_btn.visible == host and l.room_row.visible == host and l.people_box.visible != host, "%s 방장만 시작·방장 줄" % tag)
			check(_rect(l.card_btns.ninja).encloses(_rect(l.cap_box)), "%s 고른 칸 이름표가 칸 안: %s" % [tag, str(_rect(l.cap_box))])
			for id in P.PLAYABLE:
				check(id == "ninja" or Rect2(Vector2.ZERO, l.card_btns[id].size).encloses(_rect(l.caps[id])), "%s '%s' 이름표가 칸 안" % [tag, id])
	# 같은 스냅샷이면 아무것도 다시 안 칠함 (구운 판이 초당 30번 다시 구워지던 것) — stylebox 를 새로 만들면 버튼이 다시 그려짐
	var boxes := func() -> Array: return l.find_children("*", "Button", true, false).map(func(b): return b.get_theme_stylebox("normal"))
	var was: Array = boxes.call()
	l.refresh(Store.state)
	check(boxes.call() == was, "같은 스냅샷 → stylebox 그대로")
	for cls in ["CheckBox", "CheckButton", "OptionButton", "ScrollContainer"]:
		check(l.find_children("*", cls, true, false).is_empty(), "대기실에 %s 없음" % cls)
	var texts := " ".join(l.find_children("*", "Button", true, false).map(func(b): return b.text)) + " ".join(l.find_children("*", "Label", true, false).map(func(b): return b.text))
	for w in ["모드", "맵", "하늘 계단", "체력전", "돌발", "필드 아이템", "랜덤"]:
		check(not texts.contains(w), "대기실에 '%s' 글 없음" % w)
	l.free()
	Store.my_id = keep[0]
	Store.room = keep[1]
	Store.state = keep[2]
	Store._players_by_id = keep[3]
	View.settings["lowGfx"] = keep[4]


# 고르기: 네 칸 모두 누르면 그 id 로 setChar. 모르는 캐릭터 (예전 판의 바드) 는 안 보내고, 기억하고 있어도 닌자로 들어감. 고른 칸이 넓고 높음
func test_lobby_four_chars() -> void:
	var keep = Prefs._load().duplicate()
	var l = _make("res://ui/lobby.gd")
	var sent: Array = []
	l.send_room = func(m: Dictionary): sent.append(m)
	check(l.card_btns.keys() == ["ninja", "tank", "builder", "hook"], "칸 넷 %s" % str(l.card_btns.keys()))
	for id in ["builder", "hook", "ninja", "tank"]:
		check(not l.card_btns[id].disabled, "%s 누를 수 있음" % id)
		l.card_btns[id].pressed.emit()
	check(sent == ["builder", "hook", "ninja", "tank"].map(func(id): return {"type": "setChar", "char": id}), "누른 것이 그대로 감: %s" % str(sent))
	sent.clear()
	l._choose("bard")
	check(sent.is_empty(), "모르는 캐릭터 → 안 보냄: %s" % str(sent))
	Prefs._load()["char"] = "bard" # (파일에는 안 씀)
	Prefs._load().erase("name")
	Prefs._load().erase("color")
	l._on_joined()
	check(sent == [{"type": "setChar", "char": "ninja"}], "못 고르는 캐릭터 기억 → 닌자: %s" % str(sent))
	sent.clear()
	Prefs._load()["char"] = "hook"
	l._on_joined()
	check(sent == [{"type": "setChar", "char": "hook"}], "갈고리 기억: %s" % str(sent))
	for i in 4:
		var id: String = P.PLAYABLE[i]
		l.picked = id
		l._place_cells()
		var z: Vector2 = l.card_btns[id].size
		for j in 4:
			var o: Vector2 = l.card_btns[P.PLAYABLE[j]].size
			check(i == j or z.x * z.y > o.x * o.y * 1.3, "고른 %s 칸이 %s 칸보다 넓음" % [id, P.PLAYABLE[j]])
			check(l.caps[P.PLAYABLE[j]].visible == (i != j), "안 고른 칸만 작은 이름표")
		check(_rect(l.card_btns[id]).encloses(_rect(l.cap_box)) and _rect(l.card_btns[id]).encloses(_rect(l.skill_btn)), "%s: 이름·기술 설명이 고른 칸 안" % id)
	l.picked = "ninja"
	l._place_cells()
	# 두 칸이 겹치는 사선 틈: 클릭은 보이는 모양 안에서만
	var a: Button = l.card_btns.ninja
	var b: Button = l.card_btns.tank
	var gap_x: float = (b.position.x + a.position.x + a.size.x) * 0.5
	for y in [10.0, a.size.y - 10.0]:
		check(int(a._has_point(Vector2(gap_x, y) - a.position)) + int(b._has_point(Vector2(gap_x, y) - b.position)) <= 1, "사선 틈에서 둘이 같이 안 눌림 (y %d)" % int(y))
	l.free()
	Prefs._data = keep


# 방을 만들어도 옵션을 따로 안 보냄 (예전: 돌발 이벤트 켬·기억한 필드 아이템): 메뉴는 welcome 을 기다리지 않고, 대기실은 이름·색·캐릭터만
func test_create_room_sends_no_options() -> void:
	var keep = Prefs._load().duplicate()
	Prefs._load().merge({"roundEvents": true, "fieldItems": true, "name": "가", "color": 3, "char": "ninja"}, true)
	var m = _make("res://ui/menu.gd")
	m._create()
	check(Store.joined.get_connections().filter(func(c): return (c.callable as Callable).get_object() == m).is_empty(), "메뉴가 방 만든 뒤를 기다리는 연결 없음")
	m.free()
	var l = _make("res://ui/lobby.gd")
	var sent: Array = []
	l.send_room = func(x: Dictionary): sent.append(x)
	l._on_joined()
	check(sent.map(func(x): return x.type) == ["setName", "setColor", "setChar"], "들어온 뒤 보내는 것: %s" % str(sent))
	l.free()
	for f in ["menu", "lobby", "ui", "ui_calc"]:
		var src := FileAccess.get_file_as_string("res://ui/%s.gd" % f)
		for w in ["roundEvents\"", "fieldItems\"", "skyStairs\"", "\"setMode", "\"setMap", "\"hpMode\", \"on"]:
			check(not src.contains(w), "%s.gd 에 %s 없음" % [f, w])
	Prefs._data = keep


# 플레이어 관리: 사람마다 색·이름·관전·내보내기, 체크 상자 없음 (팀전은 대기실 줄), 여덟 명 + 팀전이어도 대기실 쪽과 안 겹치고 화면 안
func test_host_players_paper() -> void:
	var keep = Store.my_id
	Store.my_id = 1
	var h = _make("res://ui/host_players.gd")
	h.build(_lobby_state(4), 1.0)
	check(h.grid.columns == 4 and h.grid.get_child_count() == 16 and not h.shuffle.visible, "4명 × 4칸 (%d)" % h.grid.get_child_count())
	check(h.title.text == "모인 사람 4/8", h.title.text)
	check(h.find_children("*", "CheckBox", true, false).is_empty(), "체크 상자 없음")
	var kicks: Array = h.grid.find_children("*", "Button", true, false).filter(func(b): return b.text == "내보내기")
	check(kicks.size() == 3, "나 빼고 셋만 내보내기 (%d)" % kicks.size())
	h.build(_lobby_state(8, {"teamMode": true}), 1.0)
	check(h.shuffle.visible and h.grid.columns == 5, "팀전이면 팀 칸·팀 섞기")
	var l = _make("res://ui/lobby.gd")
	for view in VIEWS:
		var k: float = P.fit(view)
		h.build(_lobby_state(8, {"teamMode": true}), k)
		l.layout(view)
		var r := Rect2(h.position, h.get_combined_minimum_size())
		check(r.end.x < l.position.x and r.end.y < view.y - U.NET_RIGHT, "%s 여덟 명 판 %s 가 대기실 쪽 (x %d) 왼쪽" % [str(view), str(r), int(l.position.x)])
	l.free()
	h.free()
	Store.my_id = keep


# 결과 판 (JS #results): padding 16 22 18 28 · 초상 128 · 승리 글 34, 작은 창 11 16 12 22 · 96 · 30
func test_results_sizes() -> void:
	var r = _make("res://ui/results.gd")
	r.apply_small(true)
	check(_m(r.pane_box) == [22, 11, 16, 12] and r.star.custom_minimum_size == Vector2(96, 96) and _fs(r.head) == 30, "작은 창 결과 %s" % str(_m(r.pane_box)))
	r.apply_small(false)
	check(_m(r.pane_box) == [28, 16, 22, 18] and r.star.custom_minimum_size == Vector2(128, 128) and _fs(r.head) == 34, "1280 결과 %s" % str(_m(r.pane_box)))
	check(_fs(r.title) == 20 and r.star_box.border_width_bottom == 6, "제목 20 · 초상 아래 6px 승자 색")
	r.free()


# 설정 창: 종이 한 장, 체크 상자·고르기 목록 0, 켬/끔 버튼이 값대로, 960×540 안
func test_settings_paper() -> void:
	var s = _make("res://ui/settings.gd")
	check(_sb(s.box, "panel") is PaperBox, "종이 판")
	for cls in ["CheckBox", "CheckButton", "OptionButton"]:
		check(s.find_children("*", cls, true, false).is_empty(), "설정에 %s 없음" % cls)
	check(s.checks.keys() == ["shadows", "outline", "adaptRes", "reducedMotion"], "켬/끔 넷 %s" % str(s.checks.keys()))
	var keep = View.settings.get("shadows")
	for on in [true, false]:
		View.settings["shadows"] = on
		S.set_toggle(s.checks.shadows, on)
		check(s.checks.shadows.text == ("켬" if on else "끔"), "그림자 %s → %s" % [str(on), s.checks.shadows.text])
	View.settings["shadows"] = keep
	check(s.box.get_combined_minimum_size().x <= 960.0 and s.box.get_combined_minimum_size().y <= 540.0, "960×540 안: %s" % str(s.box.get_combined_minimum_size()))
	s.free()


# 튜토리얼 띠: 진행 (노랑)·문구 (종이)·해냄 (연노랑) 말칸
func test_tutorial_band_paper() -> void:
	var t = _make("res://ui/tutorial_ui.gd")
	for c in [t.prog, t.txt, t.ok_lab]:
		check(_sb(c.get_parent(), "panel") is PaperBox, "띠 칸 = 말칸")
	check(_sb(t.prog.get_parent(), "panel").fill == P.YELLOW and _sb(t.txt.get_parent(), "panel").fill == P.PAPER, "진행 = 노랑, 문구 = 종이")
	check(t.panes.keys() == ["pick", "done"], "처음 묻기 없음 %s" % str(t.panes.keys()))
	t.free()


# 연습 창: 종이 판, 캐릭터는 고를 수 있는 것만, 맵 고르기·체크 상자 없음
func test_practice_paper() -> void:
	var p = _make("res://ui/practice.gd")
	check(p.win.position == Vector2(14, 70) and _sb(p.win, "panel") is PaperBox and _sb(p.hint) is PaperBox and p.hint.position == Vector2(14, 70), "연습 창·Tab 안내 자리")
	check(p.char_sel.item_count == P.PLAYABLE.size(), "캐릭터 %d개" % p.char_sel.item_count)
	check(p.find_children("*", "CheckBox", true, false).is_empty() and p.win.find_children("*", "OptionButton", true, false).size() == 2 and p.map_sel.item_count == 3, "고르기 칸은 캐릭터와 맵")
	p.free()


# 접속 표시: 핑 (종이)·알림 (빨강) 작은 말칸
func test_net_paper() -> void:
	var u = load("res://ui/ui.gd").new()
	var nb: VBoxContainer = u.make_net()
	check(_sb(u.ping) is PaperBox and _sb(u.net_warn).fill == P.RED and _fs(u.ping) == P.FS_MIN and _fs(u.net_warn) == P.FS_S, "핑·알림 칸")
	nb.free()
	u.free()


# 새로 만드는 판에 비치는 바탕·글자 빛·기울인 StyleBoxFlat 이 없음 (먹 테 종이만). 아직 옛 모양인 파일은 U2 가 바꾸고 이 목록에서 뺌
const OLD_LOOK := ["kills_hud.gd", "report_ui.gd", "perf.gd", "emote_wheel.gd", "big_btn.gd", "text_glow.gd"]


func test_no_glow_glass_skew() -> void:
	var seen := 0
	var rgba := RegEx.create_from_string("Color8?\\([^()]*,[^()]*,[^()]*, ?(0?\\.[0-9]*[1-9][0-9]*|[2-9]|[1-9][0-9])\\)") # Color(r, g, b, 0.x) · Color8(…, 2~99). 완전 투명 (바탕 없음) 은 괜찮음
	for dir in ["res://ui/", "res://title/title.gd"]:
		for f in (DirAccess.get_files_at(dir) if dir.ends_with("/") else [""]):
			if (dir + f).get_extension() != "gd" or f in OLD_LOOK:
				continue
			seen += 1
			var n := 0
			for line in FileAccess.get_file_as_string(dir + f).split("\n"):
				n += 1
				var code: String = line.get_slice("#", 0)
				for w in [".skew", "tex_glow", "glow_layer", "text_glow.gd", "big_btn.gd", "radial_", "shadow_outline_size", "BLEND_MODE_ADD", "corner_radius"]:
					check(not code.contains(w), "%s:%d 에 %s" % [f, n, w])
				check(rgba.search(code) == null, "%s:%d 비치는 색: %s" % [f, n, code.strip_edges()])
	check(seen >= 15, "ui 스크립트 %d개" % seen)


# 말칸: 같은 씨앗이면 같은 모양 (다시 그려도 안 흔들림), 씨앗이 다르면 다름, 꼭짓점은 칸에서 JITTER 안쪽까지만
func test_paper_box_shape() -> void:
	var r := Rect2(0, 0, 200, 60)
	var a = S.paper("pane", 3)
	check(a.corners(r) == S.paper("pane", 3).corners(r) and a.corners(r) != S.paper("pane", 4).corners(r), "씨앗으로 정해지는 어긋남")
	for seed in 20:
		for q in S.paper("pane", seed).corners(r):
			check(minf(absf(q.x), absf(q.x - 200.0)) <= P.JITTER + 0.01 and minf(absf(q.y), absf(q.y - 60.0)) <= P.JITTER + 0.01, "어긋남 ≤ JITTER: %s" % str(q))
	for kind in P.KINDS:
		check(S.paper(kind).fill.a == (0.0 if kind == "stamp" else 1.0), "%s 바탕은 안 비침 (도장은 테두리만)" % kind)


# 화면 전환: 덮는 순간엔 칸들이 화면을 다 덮고 (모서리·가운데 다), 처음·끝엔 화면 밖
func test_wipe_panels_cover() -> void:
	var W = load("res://ui/wipe.gd")
	for kind in P.WIPE:
		var plan: Dictionary = U.wipe_plan(kind)
		var n: int = P.WIPE[kind][0]
		check((P.WIPE[kind][1] as Array).size() == n, "%s 칸 수 = 색 수" % kind)
		for vp in VIEWS:
			var hold: float = plan.ms * U.C.UI_WIPE[kind].hold
			for i in n:
				check(W.shift(i, plan.coverMs, plan.coverMs, plan.ms, hold) == 0.0, "덮는 순간 제자리")
				check(absf(W.shift(i, 0.0, plan.coverMs, plan.ms, hold)) == 1.0 and is_equal_approx(absf(W.shift(i, plan.ms, plan.coverMs, plan.ms, hold)), 1.0), "처음·끝은 화면 밖")
			for x in 40:
				for y in [0.0, 0.5, 1.0]:
					var q := Vector2(vp.x * x / 39.0, vp.y * y)
					var hit := range(n).any(func(i): return Geometry2D.is_point_in_polygon(q, W.panel(i, n, vp, 0.0)) or range(n).any(func(j): return _near_poly(q, W.panel(j, n, vp, 0.0), P.WIPE_GUTTER)))
					check(hit, "%s %s 안 덮인 곳 %s" % [kind, str(vp), str(q)])


# 점이 다각형에서 d 안쪽 (칸 사이 흰 틈 — 그 동안 종이 바탕이 덮음)
func _near_poly(p: Vector2, poly: PackedVector2Array, d: float) -> bool:
	for i in poly.size():
		if Geometry2D.get_closest_point_to_segment(p, poly[i], poly[(i + 1) % poly.size()]).distance_to(p) <= d:
			return true
	return false


# 본문 글꼴 부분 집합 (tools/subset-body-font.mjs) 에 스크립트 글의 글자가 다 있음 — 게임 문구를 바꾸고 도구를 안 돌리면 여기서 걸림
# (Noto Sans KR 에 없는 기호는 대체 글꼴 Black Han Sans·DejaVu 로 — NOT_IN_NOTO)
const NOT_IN_NOTO := "▸↺↻" # Noto Sans KR 에 없음 → DejaVu 기호 조각 (ui_font 검사 test_core 가 있는지 봄)


func test_body_font_subset_has_script_chars() -> void:
	var noto: FontFile = load("res://assets/fonts/noto-sans-kr-body.woff2")
	var body: Font = S.BODY
	check(noto != null and body is FontVariation and (body as FontVariation).base_font == noto, "본문 글꼴 = Noto 부분 집합 + 대체")
	var re := RegEx.create_from_string("\"([^\"\\n]*)\"")
	var missing := {}
	var dirs := ["res://"]
	var n := 0
	while not dirs.is_empty():
		var d: String = dirs.pop_back()
		for sub in DirAccess.get_directories_at(d):
			if not sub.begins_with(".") and not sub in ["tests", "build", "addons"]:
				dirs.append(d.path_join(sub))
		for f in DirAccess.get_files_at(d):
			if not f.ends_with(".gd"):
				continue
			n += 1
			for m in re.search_all(FileAccess.get_file_as_string(d.path_join(f))):
				for ch in m.get_string(1):
					var o := ch.unicode_at(0)
					if o > 32 and not noto.has_char(o) and not NOT_IN_NOTO.contains(ch):
						missing[ch] = d.path_join(f)
	check(n > 30, "스크립트 %d개" % n)
	check(missing.is_empty(), "본문 글꼴에 없는 글자 (node godot/client/tools/subset-body-font.mjs 다시): %s" % [missing])
	var bytes := FileAccess.get_file_as_bytes("res://assets/fonts/noto-sans-kr-body.woff2").size()
	check(bytes < 512 * 1024, "본문 글꼴 %dKB (목표 0.5MB 이하)" % (bytes / 1024))


# 글꼴: 제목·버튼·이름은 Black Han Sans, 긴 설명·표 글만 본문 고딕
func test_body_font_where() -> void:
	var bf := func(c: Control, nm := "font") -> bool: return c.get_theme_font(nm) == S.BODY
	var l = _make("res://ui/lobby.gd")
	check(bf.call(l.skill_text, "normal_font") and bf.call(l.cap_skill), "대기실: 기술 설명 = 본문")
	check(not bf.call(l.bot_plus) and not bf.call(l.status) and not bf.call(l.cap_name) and not bf.call(l.start_btn), "대기실: 버튼·상태·이름 = 제목 글꼴")
	l.free()
	var s = _make("res://ui/settings.gd")
	check(bf.call(s.dup_label) and bf.call(s.gfx_help) and not bf.call(s.key_btns.values()[0]) and not bf.call(s.checks.shadows), "설정: 안내 = 본문, 키 칸·켬/끔 = 제목 글꼴")
	s.free()


# 덮는 종이 (기술 설명·조작법): 버튼으로 열고, 종이를 누르면 닫힘, 한 번에 하나, 대기실이 숨으면 닫힘
func test_lobby_sheets() -> void:
	var l = _make("res://ui/lobby.gd")
	check(l.stage_3d.mouse_filter == Control.MOUSE_FILTER_IGNORE and l.cap_box.mouse_filter == Control.MOUSE_FILTER_IGNORE, "3D 몸·이름표가 칸 클릭을 안 삼킴")
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	l.skill_btn.pressed.emit()
	var said: String = l.skill_text.text.replace("\n", " ") # (낱말 사이 줄바꿈)
	check(l.skill_card.visible and l.skills_of("ninja").all(func(r): return said.contains(r[2]) and said.contains(r[3])), "기술 설명 종이")
	l.skill_card.gui_input.emit(press)
	check(not l.skill_card.visible, "종이를 누르면 닫힘")
	var keep_binds: Dictionary = PlayerInput.binds
	PlayerInput.binds = Keys.default_binds() # (러너는 키 설정을 안 읽음)
	l._sheet(l.help_card)
	check(l.help_card.visible and l.help_grid.get_child_count() == l.HELP.size() * 2, "조작법 종이 %d칸" % l.help_grid.get_child_count())
	l._sheet(l.skill_card)
	check(l.skill_card.visible and not l.help_card.visible, "한 번에 하나")
	PlayerInput.binds = keep_binds
	l.visible = false
	check(not l.skill_card.visible, "대기실이 숨으면 닫힘")
	l.free()


# W35 결과 판 ↔ 메뉴 겹침 (재발 점검): 결과 → 방 나감 → 메뉴에서 결과·대기실·HUD 가 같이 보이면 안 됨. 슬래시가 덮는 순간에도 마지막 목표 화면만
func test_results_never_overlaps_menu() -> void:
	var keep := [Store.my_id, Store.room, Store.state, View.victory_stage]
	var ui = load("res://ui/ui.gd").new() # _ready (트리 밖이라 안 불림) 대신 판 노드를 직접 끼움 — 화면 고르기·보이기만 시험
	ui.menu = Control.new()
	ui.lobby = PanelContainer.new()
	ui.host_players = PanelContainer.new()
	ui.results = PanelContainer.new()
	ui.hud = _make("res://ui/hud.gd")
	ui.hud_extra = Control.new()
	ui.wipe = load("res://ui/wipe.gd").new()
	ui.wipe.covered.connect(func(): ui._show(ui.target))
	Store.my_id = 1
	Store.room = {"code": "ABCD"}
	Store.state = {"phase": "over", "mode": "survival", "players": [_player(1, 0, 1), _player(2, 1, 0)], "round": {"n": 1, "winnerId": 1}}
	View.victory_stage = "results"
	check(ui._screen_now() == "results", "판 끝 + 결과 단계 = 결과 화면")
	ui._show("results")
	check(ui.results.visible and not ui.menu.visible and not ui.lobby.visible and not ui.hud.visible, "결과 화면은 결과 판만")
	# 방을 나감 (Store 가 방을 비움) → 메뉴
	Store.my_id = null
	Store.room = {}
	Store.state = {}
	check(ui._screen_now() == "menu", "방 밖이면 메뉴")
	ui.target = "menu" # 슬래시가 도는 동안 목표가 바뀐 뒤 덮는 순간
	ui.wipe.covered.emit()
	check(ui.shown == "menu" and ui.menu.visible and not ui.results.visible and not ui.lobby.visible and not ui.hud.visible, "덮는 순간 메뉴만 (결과 판 안 남음)")
	# 연속 판: 결과 → 대기실 → 판 → 결과
	Store.my_id = 1
	Store.room = {"code": "ABCD"}
	for step in [["over", "results", "results"], ["lobby", "lobby", "lobby"], ["playing", "lobby", "game"], ["over", "results", "results"], ["over", "lobby", "lobby"]]:
		Store.state = {"phase": step[0], "mode": "survival", "players": [_player(1, 0, 0), _player(2, 1, 0)], "round": {"n": 2}}
		View.victory_stage = step[1]
		var want: String = step[2]
		check(ui._screen_now() == want, "%s·%s → %s (%s)" % [step[0], step[1], want, ui._screen_now()])
		ui._show(want)
		var vis := [ui.menu.visible, ui.lobby.visible, ui.results.visible, ui.hud.visible].filter(func(v): return v).size()
		check(vis == 1, "%s 화면은 판 하나만 보임 (%d)" % [want, vis])
	for n in [ui.menu, ui.lobby, ui.host_players, ui.results, ui.hud, ui.hud_extra, ui.wipe]:
		n.free()
	ui.free()
	Store.my_id = keep[0]
	Store.room = keep[1]
	Store.state = keep[2]
	View.victory_stage = keep[3]


# W35: 결과 판 승자 글 — 좁은 칸에서도 '승리' 가 두 줄로 쪼개지지 않게 (WORD JOINER), 보이는 글은 그대로
func test_results_head_keeps_word_together() -> void:
	const R := preload("res://ui/results.gd")
	var t: String = R.win_text("P4(봇)")
	check(t.contains("승\u2060리"), "승 리 사이 단어 이음표")
	check(t.replace("\u2060", "") == "P4(봇) 승리", "보이는 글은 'P4(봇) 승리' 그대로")
