# R2: 대기실·설정 창이 매치와 만나는 곳 — 매치 중 입장한 사람의 이름, 우승 표지 뒤 먼저 온 대기실, 판 중 내보내기
extends RefCounted

const Lobby := preload("res://ui/lobby.gd")
const Hosts := preload("res://ui/host_players.gd")
const Settings := preload("res://ui/settings.gd")
const Prefs := preload("res://ui/ui_prefs.gd")
const P := preload("res://ui/paper_config.gd")

var errors: Array = []


func check(ok: bool, what: String) -> void:
	if not ok:
		errors.append(what)


func _st(phase := "lobby", stage := "none", left = null) -> Dictionary:
	return {"phase": phase, "hostId": 1, "canStart": true, "teamMode": true, "botLevel": "normal", "comic": true, "round": {"n": 3}, "match": {"n": 3, "stage": stage, "left": left, "goal": 5, "offers": []}, "players": [
		{"id": 1, "slot": 0, "color": 0, "char": "ninja", "name": "P1", "nick": "재혁", "team": "red"}, {"id": 2, "slot": 1, "color": 1, "char": "tank", "name": "P2", "nick": "", "team": "blue"},
		{"id": 3, "slot": 2, "color": 2, "char": "tank", "name": "봇 두부", "nick": "", "isBot": true, "team": "red"}]}


func _put(st: Dictionary, me := 1) -> void:
	Store.my_id = me
	Store.state = st
	Store._players_by_id = {}
	for p in st.players:
		Store._players_by_id[p.id] = p
	Store.room = {"code": "ABCD"}


# 칸에 맞춰 나눈 줄을 한 줄로
func _flat(t: String) -> String:
	return t.replace("\n", " ")


func _clean() -> void:
	Store.my_id = null
	Store.state = {}
	Store._players_by_id = {}
	Store.room = {}


# 매치 중에 들어오면 서버에 이름이 아직 없음 (nick "") → 이름 칸이 기억해 둔 이름을 지우면 다음 방에서도 이름이 사라짐
func test_name_box_keeps_my_name_while_server_has_none() -> void:
	var was = Prefs.get_value("name", "")
	Prefs.set_value("name", "범준")
	var st := _st("playing", "play")
	_put(st, 2)
	var l = Lobby.new()
	l._ready()
	l.refresh(st)
	check(l.name_edit.text == "범준", "이름 칸 '%s'" % l.name_edit.text)
	l._submit_name()
	check(Prefs.get_value("name", "") == "범준", "기억한 이름 '%s'" % Prefs.get_value("name", ""))
	st.players[1].nick = "딴이름"
	l.refresh(st)
	check(l.name_edit.text == "딴이름", "서버가 아는 이름이 있으면 그것")
	l.free()
	Prefs.set_value("name", was)
	_clean()


# 링크 복사: 친구가 못 여는 주소 (https 아님) 를 복사했으면 종이로 까닭과 할 일을 말하고, https 면 조용히. 종이는 쪽 안에서 줄이 안 넘치고 저절로·눌러서 닫힘
func test_copy_link_says_when_friends_cannot_open_it() -> void:
	check(Lobby.link_warning("https://a-b.trycloudflare.com/?room=ABCD") == "", "https 는 그대로")
	var here := Lobby.link_warning("http://127.0.0.1:3000/?room=ABCD")
	check(here.contains("이 PC에서만") and here.contains("start-online"), "이 PC 주소: '%s'" % here)
	check(Lobby.link_warning("http://localhost:3000/?room=ABCD") == here, "localhost 도 이 PC")
	var lan := Lobby.link_warning("http://192.168.0.5:3000/?room=ABCD")
	check(lan.contains("브라우저에서 안 열리는") and lan.contains("start-online"), "집 안 주소: '%s'" % lan)
	var url: String = Net.url
	Net.url = "ws://127.0.0.1:3000"
	var st := _st()
	_put(st)
	var l = Lobby.new()
	l._ready()
	l.refresh(st)
	check(not l.copy_note.visible, "누르기 전에는 없음")
	for view in [Vector2(1280, 720), Vector2(960, 540), Vector2(640, 360)]:
		l.layout(view)
		l._copy_link()
		check(l.copy_btn.text == "복사됨!" and l.copy_note.visible and _flat(l.copy_label.text) == here, "%s: '%s'" % [view, l.copy_label.text])
		var r := Rect2(l.skill_btn.position + l.copy_note.position, l.copy_note.size.max(l.copy_note.get_combined_minimum_size()))
		check(r.position.y >= l.copy_btn.position.y + l.copy_btn.size.y and r.end.x <= l.size.x + 1.0 and r.size.y <= l.size.y * 0.2, "%s: 버튼 아래, 쪽 안 %s" % [view, r])
	l.refresh(st)
	check(l.copy_note.visible, "스냅샷이 와도 남음")
	l.copied_at -= int(Lobby.COPY_NOTE_MS) + 1
	l.refresh(st)
	check(not l.copy_note.visible, "저절로 닫힘")
	l._copy_link()
	l._sheet(l.skill_card)
	check(not l.copy_note.visible, "다른 종이를 펴면 닫힘")
	Store.room.link = "https://a-b.trycloudflare.com/?room=ABCD"
	l._copy_link()
	check(l.copy_btn.text == "복사됨!" and not l.copy_note.visible, "https 링크면 종이 없음")
	Net.url = url
	l.free()
	_clean()


# 표지에서 먼저 대기실로 온 동안: 서버가 안 받는 것은 잠그고 남은 초, '한 번 더!' 는 그대로
func test_lobby_is_locked_while_cover_runs() -> void:
	var l = Lobby.new()
	l._ready()
	var h = Hosts.new()
	h._ready()
	var st := _st("over", "cover", 6300.0)
	_put(st)
	l.refresh(st)
	h.build(st, 1.0)
	check(_flat(l.status.text) == "7초 뒤에 바꿀 수 있습니다", "상황 글 '%s'" % l.status.text)
	check(l.card_btns.ninja.disabled and l.card_btns.tank.disabled and l.bot_minus.disabled and l.bot_plus.disabled and l.team_btn.disabled and l.public_btn.disabled, "캐릭터·봇·팀전·공개 잠금")
	check(l.level_btns.values().all(func(b): return b.disabled) and l.swatch_btns.all(func(b): return b.disabled), "난이도·색 잠금")
	check(l.start_btn.visible and not l.start_btn.disabled and l.start_btn.text == "한 번 더!", "'한 번 더!' 는 됨")
	var offs: Array = h.grid.get_children().filter(func(c): return c is Button).map(func(b): return [b.text, b.disabled])
	check(h.shuffle.disabled and offs == [["빨강", true], ["관전으로", true], ["파랑", true], ["관전으로", true], ["내보내기", false], ["빨강", true], ["내보내기", true]], "표: %s" % str(offs))
	st = _st()
	_put(st)
	l.refresh(st)
	h.build(st, 1.0)
	check(_flat(l.status.text) == "3명 · 시작 가능" and not l.card_btns.ninja.disabled and not l.card_btns.tank.disabled and not l.bot_minus.disabled and not l.team_btn.disabled and not l.swatch_btns[5].disabled, "대기실로 돌아오면 풀림")
	check(not l.card_btns.builder.disabled and not l.card_btns.hook.disabled and not h.shuffle.disabled, "네 캐릭터 다 풀림")
	l.free()
	h.free()
	_clean()


# 작은 창에서도 상황 글이 제 칸 안: 가장 긴 글 (혼자 있는 방장·표지 뒤·손님) 도 안 잘리고, 낱말이 가운데서 안 갈라짐
func test_status_note_stays_in_its_cell() -> void:
	var alone := _st()
	alone.canStart = false
	for vp in [Vector2(960, 540), Vector2(1280, 720)]:
		var l = Lobby.new()
		l._ready()
		l.layout(vp)
		for it in [[_st("over", "cover", 9000.0), 1, "9초 뒤에 바꿀 수 있습니다"], [alone, 1, "상대가 없어 시작할 수 없습니다"], [_st(), 2, "방장이 시작하기를 기다리는 중"], [_st("playing", "play"), 2, "라운드 진행 중"]]:
			_put(it[0], it[1])
			l.refresh(it[0])
			check(_flat(l.status.text) == it[2], "%s '%s'" % [vp, l.status.text])
			var inner: Vector2 = P.at(P.LOBBY_NOTE, l.k).size - l.note_box.get_theme_stylebox("panel").get_minimum_size()
			if it[1] == 2: # 손님은 시작 버튼 자리까지 씀
				inner.x += (P.LOBBY_W - P.LOBBY_NOTE.size.x) * l.k
			var font: Font = l.status.get_theme_font("font")
			var fs: int = l.status.get_theme_font_size("font_size")
			var rows: PackedStringArray = l.status.text.split("\n")
			check(fs >= P.FS_MIN and Array(rows).all(func(t): return font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x <= inner.x), "%s '%s' (글자 %d) 가 칸 폭 %d 를 넘음" % [vp, l.status.text, fs, inner.x])
			check(rows.size() * font.get_height(fs) + (rows.size() - 1) * l.status.get_theme_constant("line_spacing") <= inner.y, "%s '%s' 가 칸 높이 %d 를 넘음" % [vp, l.status.text, inner.y])
		check(l.status.clip_text and l.status.size_flags_vertical & Control.SIZE_FILL != 0, "글이 칸을 못 늘리고, 칸 높이를 다 씀 (아니면 줄이 안 보임)")
		l.free()
	_clean()


# 기술 설명 (네 캐릭터 — 수치는 건축가·갈고리): 글 속 수치가 서버 수치와 같고, 종이 칸 안에 다 들어감 (스크롤 없이)
func test_skill_sheet_matches_the_rules() -> void:
	var M := preload("res://ui/match_config.gd")
	var cs := FileAccess.get_file_as_string("res://../server/src/Tetrafall.Core/ConfigCrew.cs") + FileAccess.get_file_as_string("res://../server/src/Tetrafall.Core/Config.g.cs")
	var num := func(id: String) -> float:
		var r := RegEx.create_from_string("\\b%s\\s*=\\s*(-?[\\d.]+)" % id).search(cs)
		return float(r.get_string(1)) if r != null else -999.0
	var want := {"builder": [["가로 %d칸" % num.call("BUILDER_WALL_WIDTH"), "높이 %d칸" % num.call("CREW_WALL_H")], ["%d칸 기둥" % num.call("BUILDER_PAD_HEIGHT")], ["상자 한 칸", "다시 치면"], ["%s초" % String.num(num.call("FAC_MS") / 1000.0, 1)]],
		"hook": [["%d칸" % num.call("HOOK_RANGE")], [], ["한 바퀴 반"]]}
	check(num.call("SWING_TURNS") == 1.5, "한 바퀴 반 = %s" % num.call("SWING_TURNS"))
	var keep: Dictionary = PlayerInput.binds
	PlayerInput.binds = Keys.default_binds()
	for vp in [Vector2(960, 540), Vector2(1280, 720)]:
		var l = Lobby.new()
		l._ready()
		l.layout(vp)
		for ch in want:
			var rows: Array = Lobby.skills_of(ch)
			check(rows.map(func(r): return r[0]) == (["skill", "skill", "attack", "ult"] if ch == "builder" else ["skill", "skill", "ult"]), "%s 줄마다 키" % ch)
			var bb := _flat(l.skill_bb(ch, l.k))
			var head: Font = load("res://ui/ui_style.gd").FONT
			var h: float = head.get_height(P.fs(P.FS_XL, l.k))
			var w: float = P.LOBBY_SKILL.size.x * l.k - l.skill_card.get_theme_stylebox("panel").get_minimum_size().x
			for i in rows.size():
				for t in want[ch][i]:
					check(rows[i][3].contains(t), "%s '%s': '%s' 가 없음 — %s" % [ch, rows[i][2], t, rows[i][3]])
				check(bb.contains(rows[i][2]) and bb.contains(rows[i][3]), "종이에 %s" % rows[i][2])
				h += l.skill_text.get_theme_font("normal_font").get_height(P.fs(P.LOBBY_SKILL_GAP, l.k)) + maxf(head.get_height(P.fs(P.FS_L, l.k)), l.skill_text.get_theme_font("normal_font").get_height(l.skill_text.get_theme_font_size("normal_font_size")))
				var fs: int = l.skill_text.get_theme_font_size("normal_font_size")
				var body: Font = l.skill_text.get_theme_font("normal_font")
				var lines := preload("res://ui/comic_ink.gd").wrap(body, rows[i][3], fs, w)
				check(l.skill_bb(ch, l.k).contains("\n".join(lines)) and lines.all(func(t): return body.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x <= w), "%s '%s': 낱말 사이에서만 줄바꿈 %s" % [ch, rows[i][2], lines])
				h += lines.size() * body.get_height(fs)
			check(h <= P.LOBBY_SKILL.size.y * l.k - l.skill_card.get_theme_stylebox("panel").get_minimum_size().y, "%s %s: 설명 %d 이 종이 %d 를 넘음" % [vp, ch, h, P.LOBBY_SKILL.size.y * l.k])
		var all := " ".join(l.find_children("*", "", true, false).filter(func(n): return n is Label or n is Button).map(func(n): return n.text))
		check(not all.contains("준비 중"), "'준비 중' 없음")
		l.free()
	PlayerInput.binds = keep


func test_host_can_kick_people_during_the_match() -> void:
	check(Settings.kick_targets(_st("playing"), 1, false).map(func(p): return p.id) == [2], "사람만 (나·봇 빼고)")
	check(Settings.kick_targets(_st("over", "pick"), 1, false).size() == 1, "카드 고르는 동안에도")
	check(Settings.kick_targets(_st("lobby"), 1, false).is_empty(), "대기실은 왼쪽 위 표가 함")
	check(Settings.kick_targets(_st("playing"), 2, false).is_empty() and Settings.kick_targets(_st("playing"), 1, true).is_empty(), "방장이 아니거나 연습이면 없음")
	var s = Settings.new()
	s._ready()
	var sent := []
	s.send_room = func(m): sent.append(m)
	_put(_st("playing"))
	s._kick_list()
	check(s.kick_row.visible and s.kick_btns.keys() == [2], "한 사람 줄")
	s.kick_btns[2].pressed.emit()
	s._kick_list()
	check(sent.is_empty() and s.kick_btns[2].text == "정말?", "한 번은 되물음")
	s.kick_btns[2].pressed.emit()
	s._kick_list()
	check(sent == [{"type": "kick", "target": 2}] and s.kick_btns[2].text == "내보내기", "두 번째에 보냄 %s" % str(sent))
	_put(_st("lobby"))
	s._kick_list()
	check(not s.kick_row.visible, "대기실이면 숨김")
	s.free()
	_clean()


const Keys := preload("res://core/keys.gd")


# 만화 판에서 안 쓰는 키 12개: 설정 창에서 줄째로 숨고 겹침 경고에도 안 나옴. 예전 판 방이면 다 보임. 저장값은 그대로
func test_unused_keys_hidden_in_comic_rooms() -> void:
	check(Keys.CLASSIC_ONLY.size() == 12 and Keys.CLASSIC_ONLY.all(func(id): return Keys.default_binds().has(id)), "숨길 키 12개")
	var was: Dictionary = PlayerInput.binds
	PlayerInput.binds = Keys.default_binds()
	var s = Settings.new()
	s._ready()
	_put(_st())
	PlayerInput.binds["pieceUp"] = "KeyF" # 스킬과 겹치지만 안 쓰는 키
	s._show_binds()
	var shown: Array = Keys.ACTIONS.map(func(a): return a.id).filter(func(id): return s.key_btns[id].visible)
	check(shown.size() == Keys.ACTIONS.size() - 12 and not shown.has("item") and shown.has("skill") and shown.has("perf"), "보이는 키 %s" % str(shown))
	check(not s.key_heads["블록"][0].visible and s.key_heads["공격"][0].visible, "빈 묶음은 소제목도 숨김")
	check(s.dup_label.text == "" and PlayerInput.binds.pieceUp == "KeyF", "안 쓰는 키와는 안 겹침: '%s'" % s.dup_label.text)
	check(not s.key_labels.practice.text.contains("킬"), "연습 창 글 '%s'" % s.key_labels.practice.text)
	PlayerInput.binds["emote"] = "KeyF"
	s._show_binds()
	check(s.dup_label.text.contains("기술") and not s.dup_label.text.contains("블록"), "쓰는 키끼리는 알림 '%s'" % s.dup_label.text)
	var st := _st()
	st.erase("comic")
	_put(st)
	s._show_binds()
	check(Keys.ACTIONS.all(func(a): return s.key_btns[a.id].visible) and s.key_heads["블록"][0].visible and s.dup_label.text.contains("블록 앞으로"), "예전 판이면 다 보임")
	s.free()
	PlayerInput.binds = was
	_clean()


# 숨긴 F6 (모션 새↔옛) 은 만화 판에서 눌러도 아무 일 없음, 예전 판 방이면 바뀜
func test_motion_key_does_nothing_in_comic_rooms() -> void:
	var ui = preload("res://ui/ui.gd").new()
	var was = View.settings.get("motionFlags")
	Store.state = _st("playing")
	ui._on_action("motionToggle", true)
	check(View.settings.get("motionFlags") == was, "만화 판: %s" % str(View.settings.get("motionFlags")))
	Store.state.erase("comic")
	ui._on_action("motionToggle", true)
	check(View.settings.get("motionFlags") != was, "예전 판: %s" % str(View.settings.get("motionFlags")))
	View.set_setting("motionFlags", was)
	ui.free()
	_clean()


# 방장 혼자 + 손님 일곱이어도 설정 창이 작은 화면 안
func test_kick_list_fits_small_screen() -> void:
	var s = Settings.new()
	s._ready()
	var st := _st("playing")
	st.players = range(1, 9).map(func(i): return {"id": i, "slot": i - 1, "name": "P%d" % i, "nick": "가나다라마바사아"})
	_put(st)
	s._kick_list()
	check(s.kick_btns.size() == 7 and s.box.get_combined_minimum_size().y <= 540.0 and s.box.get_combined_minimum_size().x <= 960.0, "%d명 · %s" % [s.kick_btns.size(), s.box.get_combined_minimum_size()])
	s.free()
	_clean()


# 튜토리얼 끝 '봇 3명과 한 판': 새 방은 서버가 봇을 벌써 채움 → 모자란 만큼만 더하고 시작
func test_quick_match_does_not_add_extra_bots() -> void:
	var u = preload("res://ui/tutorial_ui.gd").new()
	u._ready()
	var sent := []
	u.send_room = func(m): sent.append(m.type)
	var st := _st()
	st.players += [{"id": 4, "isBot": true}, {"id": 5, "isBot": true}]
	_put(st)
	u.quick_pending = true
	u._on_joined(Store.room, false)
	check(sent.is_empty(), "첫 스냅샷 전에는 안 보냄 %s" % str(sent))
	u.update(st)
	check(sent == ["start"], "봇 3명이 있으면 시작만 %s" % str(sent))
	u.update(st)
	check(sent.size() == 1, "한 번만")
	sent.clear()
	st = _st()
	_put(st)
	u.quick_pending = true
	u._on_joined(Store.room, false)
	u.update(st)
	check(sent == ["addBot", "addBot", "start"], "모자란 만큼 %s" % str(sent))
	u.free()
	_clean()


# 유령 투하 원: 클라가 나누는 쿨이 서버 값과 같음 (만화 판 3.5초)
func test_ghost_ring_uses_comic_cooldown() -> void:
	var Hud := preload("res://ui/hud.gd")
	var cs := FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../server/src/Tetrafall.Core/ConfigComic.cs"))
	var re := RegEx.create_from_string("COMIC_GHOST_CD_MS = (\\d+)")
	check(Hud.ghost_cd_ms({"comic": true}) == float(re.search(cs).get_string(1)), "만화 판 %s" % Hud.ghost_cd_ms({"comic": true}))
	check(Hud.ghost_cd_ms({}) == float(preload("res://core/config.gd").GHOST_DROP_CD_MS), "예전 판")


# 고른 칸: 이름표·버튼이 도는 몸 자리·서로·옆 칸 이름표와 안 겹치고, 고른 몸 자리가 옆 칸 초상보다 큼
func test_picked_body_is_clear() -> void:
	var keep: Dictionary = PlayerInput.binds
	PlayerInput.binds = Keys.default_binds()
	for vp in [Vector2(960, 540), Vector2(1280, 720), Vector2(1920, 1080)]:
		var l = Lobby.new()
		l._ready()
		for ch in P.PLAYABLE:
			l.picked = ch
			l.layout(vp)
			var at := "%s %s" % [vp, ch]
			var stand := Rect2(l.stage_3d.position, l.stage_3d.size)
			stand.size.y -= float(P.LOBBY_STRIP.tuck) * l.k # 몸 자리의 맨 아래 빈 띠
			var cap := Rect2(l.cap_box.position, l.cap_box.size)
			var b1 := Rect2(l.skill_btn.position, l.skill_btn.size)
			var b2 := Rect2(l.skill_btn.position + l.look_btn.position, l.look_btn.size)
			var cell := Rect2(l.card_btns[ch].position, l.card_btns[ch].size)
			for it in [["이름표", cap], ["기술 설명", b1], ["꾸미기", b2]]:
				check(not it[1].intersects(stand), "%s: %s %s 가 몸 자리 %s 를 덮음" % [at, it[0], it[1], stand])
				check(cell.encloses(it[1]), "%s: %s 가 칸 %s 밖 %s" % [at, it[0], cell, it[1]])
			check(not cap.intersects(b1) and not cap.intersects(b2) and not b1.intersects(b2), "%s: 이름표·버튼끼리" % at)
			for line in l.cap_skill.text.split("\n"): # 트리 밖에서는 글자 칸 폭이 안 바뀌니 글꼴로 잼
				var w: float = l.cap_skill.get_theme_font("font").get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, l.cap_skill.get_theme_font_size("font_size")).x
				check(cap.position.x + w + 24.0 * l.k <= b1.position.x, "%s: 기술 이름 '%s' 끝이 버튼에 닿음" % [at, line])
			for id in P.PLAYABLE:
				if id == ch:
					continue
				var c: Label = l.caps[id]
				var r := Rect2(l.card_btns[id].position + c.position, c.size)
				check(not r.intersects(b1) and not r.intersects(b2) and not r.intersects(cap), "%s: 옆 칸 %s 이름표" % [at, id])
				check(l.arts[id].size.y < stand.size.y * 0.85, "%s: %s 초상 %.0f < 고른 몸 %.0f" % [at, id, l.arts[id].size.y, stand.size.y])
		l.free()
	PlayerInput.binds = keep
