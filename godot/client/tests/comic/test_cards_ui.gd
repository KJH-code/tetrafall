# 카드 고르기 쪽 (U2, ui/round_page.gd · cards_ui.gd): 키·마우스가 같은 cardPick 을 한 번만, 남은 시간 = 서버 값, 서버가 대신 고르면 그 카드, 카드 12장 표
extends RefCounted

const U := preload("res://ui/ui_calc.gd")
const M := preload("res://ui/match_config.gd")
const Table := preload("res://core/cards.gd")
const Ink := preload("res://ui/comic_ink.gd")
const Page := preload("res://ui/round_page.gd")

var errors: Array = []


func check(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


func _st(stage := "pick", pick = null, left := 9000.0) -> Dictionary:
	var ps := []
	for i in 3:
		ps.append({"id": i + 1, "slot": i, "color": i, "char": "ninja", "name": "P%d" % (i + 1), "wins": 0, "cards": [], "alive": true})
	return {"phase": "over", "teamMode": false, "players": ps, "round": {"winnerIds": [3], "winnerId": 3},
		"match": {"n": 2, "stage": stage, "left": left, "goal": 5, "winner": null, "winnerTeam": null, "offers": [
			{"id": 1, "cards": ["fist", "duck", "pot"], "lv": [1, 1, 2], "hover": -1, "pick": pick}, {"id": 2, "cards": ["bean", "spring", "swap"], "lv": [1, 1, 1], "hover": 1, "pick": null}]}}


# [page, 보낸 메시지들] — 나는 1번 (진 사람)
func _page(st: Dictionary, me := 1) -> Array:
	Store.my_id = me
	Store.state = st
	var p = Page.new()
	p._ready() # 러너는 나무가 안 돌아 직접 부름
	var sent := []
	p.send = func(msg): if msg.type == "cardPick": sent.append(msg)
	p.refresh(st)
	return [p, sent]


func _done(p) -> void:
	p._clear()
	p.free()
	Store.my_id = null
	Store.state = {}


func _key(code: int) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.pressed = true
	return e


func test_key_and_mouse_send_once() -> void:
	for how in ["key", "mouse"]:
		var o := _page(_st())
		var p = o[0]
		check(p.faces.size() == 3 and p.blocking(), "카드 3장, 게임 입력 막음")
		if how == "key":
			p._input(_key(KEY_2))
			p._input(_key(KEY_3))
		else:
			var e := InputEventMouseButton.new()
			e.button_index = MOUSE_BUTTON_LEFT
			e.pressed = true
			p.faces[1]._gui_input(e)
			p.faces[2]._gui_input(e)
			p._input(_key(KEY_1))
		check(o[1] == [{"type": "cardPick", "i": 1}], "%s: 한 번만 %s" % [how, o[1]])
		check(p.shown_pick == 1, "%s: 도장은 2번 카드" % how)
		_done(p)


func test_pick_keys() -> void:
	check([KEY_1, KEY_2, KEY_3, KEY_KP_3, KEY_4, KEY_W].map(func(k): return U.pick_key(_key(k))) == [0, 1, 2, 2, -1, -1], "1·2·3 과 숫자판")


# 스냅샷이 30Hz 로 와도 (조금 늦게 와도) 보이는 시간이 서버 값과 0.1초 안
func test_left_follows_server() -> void:
	check(absf(U.left_now(9000.0, 1000.0, 1050.0) - 8950.0) < 1e-6 and U.left_now(40.0, 0.0, 100.0) == 0.0, "흐른 만큼, 0 아래로 안 감")
	var o := _page(_st("pick", null, 9000.0))
	check(absf(o[0].left() - 9000.0) < 100.0, "받자마자 %s" % o[0].left())
	o[0].refresh(_st("pick", null, 5033.0))
	check(absf(o[0].left() - 5033.0) < 100.0, "새 값으로 %s" % o[0].left())
	_done(o[0])


# 시간이 다 돼 서버가 고르면 그 카드에 도장. 내가 누른 것과 달라도 서버 것으로
func test_server_pick_wins() -> void:
	var o := _page(_st())
	o[0].refresh(_st("reveal", 2))
	check(o[0].shown_pick == 2 and o[1].is_empty(), "안 골랐으면 서버가 고른 3번")
	_done(o[0])
	o = _page(_st())
	o[0].choose(0)
	o[0].refresh(_st("reveal", 1))
	check(o[0].shown_pick == 1 and o[0].faces[1].stamp >= 0.0 and o[0].faces[1].crumple == 0.0, "내 것과 다르면 서버 것으로 바뀜")
	_done(o[0])


func test_winner_watches() -> void:
	var o := _page(_st(), 3)
	check(o[0].faces.is_empty() and o[0].cells.size() == 2, "이긴 사람은 구경 칸 2개")
	o[0]._input(_key(KEY_1))
	check(o[1].is_empty(), "이긴 사람은 못 고름")
	check(o[0].cells[1].hover == 1, "남의 손가락 자리")
	_done(o[0])


# 승자 도장판: 마지막 KO 슬로모션 동안엔 안 뜨고, 도장이 승자를 보여 주는 시간 (판 끝 2.6초 − 슬로 1.2초) 의 앞쪽에 찍힘
func test_win_panel_waits_for_slowmo() -> void:
	var was := [View.victory_stage, View.time_scale]
	var o := _page(_st("show"))
	var p = o[0]
	View.victory_stage = "closeup"
	View.time_scale = 0.25
	p.refresh(_st("show"))
	check(not p.win.visible, "슬로모션 동안은 안 뜸")
	View.time_scale = 1.0
	p.refresh(_st("show"))
	check(p.win.visible and p.win_t == 0.0, "끝나면 뜸")
	check(M.WIN.stamp_at + M.WIN.stamp_ms <= 700.0, "도장은 0.7초 안에")
	OS.delay_msec(60)
	p._process(0.01) # 느린 PC: 엔진이 프레임 dt 를 50ms 로 자름 (project.godot max_physics_steps_per_frame) → 실제 흐른 시간으로 셈
	check(p.win_t >= 55.0, "느린 프레임에도 도장 시각은 실제 시간 (%.0f)" % p.win_t)
	View.victory_stage = "pick"
	p.refresh(_st("pick"))
	check(not p.win.visible, "고르기 쪽이 덮으면 치움")
	View.victory_stage = was[0]
	View.time_scale = was[1]
	_done(p)


func test_leaves_on_countdown() -> void:
	var o := _page(_st())
	var st := _st("play")
	st.phase = "countdown"
	o[0].refresh(st)
	check(not o[0].blocking() and o[0].page.mouse_filter == Control.MOUSE_FILTER_IGNORE, "다음 카운트다운이면 막던 것을 풂")
	_done(o[0])


# 카드 12장 모두 그림 정보·물건 조각·이름·두 줄 이하 설명
func test_twelve_cards_have_art() -> void:
	var Props = load("res://chars/card_props.gd")
	check(Table.CARDS.size() == 12, "12장")
	for id in Table.CARDS:
		check(M.CARD.has(id) and M.CARD[id].has("act"), "%s 그림 설정" % id)
		check(id in ["fist", "bean"] or not Props.parts("ninja", {id: [1, -1]}).is_empty(), "%s 물건 조각" % id)
		for lv in [1, 2]:
			var lines := Ink.wrap(Ink.BODY, Ink.card_desc(id, lv), Ink.P.fs(M.FACE.desc_fs, 1.0), M.FACE.w - 40.0)
			check(Ink.card_desc(id, lv) != "" and lines.size() <= 2, "%s %d단 설명 %s" % [id, lv, lines])


func test_watch_cells_inside() -> void:
	var area := Rect2(20, 100, 1240, 600)
	for n in range(1, 8):
		var r := U.watch_cells(n, area, 14.0)
		check(r.size() == n, "%d명 칸 %d" % [n, r.size()])
		for i in r.size():
			check(area.grow(0.5).encloses(r[i]), "%d명 %d번 칸이 안에" % [n, i])
			for j in i:
				check(not r[i].intersects(r[j]), "%d명 %d·%d 안 겹침" % [n, i, j])


func test_between_and_cover_screens() -> void:
	check(U.screen_of(true, "over", true, false, "pick") == "between" and U.screen_of(true, "over", true, false, "reveal") == "between", "고르기·공개")
	check(U.screen_of(true, "over", true, false, "cover") == "cover" and U.screen_of(true, "over", false, false, "show") == "game", "표지·보여주기")
	check(U.screen_of(true, "countdown", false, false, "play") == "game", "다음 판")
	for a in [["game", "between"], ["between", "game"], ["between", "cover"], ["game", "cover"]]:
		check(U.wipe_kind(a[0], a[1]) == null, "%s 는 전환 띠 없음" % [a])


# 연습 창 카드 표: 누를 때마다 없음 → 1단 → 2단 → 없음 (단은 스냅샷 값에서), 칸 밖은 아무 일 없음
func test_practice_sheet_cycles() -> void:
	var pr = load("res://ui/practice.gd").new()
	var sent := []
	pr.send = func(msg): sent.append(msg)
	var ids := Table.CARDS.keys()
	for i in ids.size():
		var c: Vector2 = pr.cell_center(i)
		check(pr.card_at(c) == i, "%s 칸 가운데 %s → %d" % [ids[i], c, pr.card_at(c)])
	check(pr.card_at(Vector2(20, 10)) == -1 and pr.card_at(Vector2(-4, 60)) == -1 and pr.card_at(pr.cell_center(11) + Vector2(0, 200)) == -1, "제목·바깥은 칸이 아님")
	for lv in [0, 1, 2]:
		pr.card_lv = {"fart": lv}
		pr.press_card(ids.find("fart"))
	check(sent == [1, 2, 0].map(func(l): return {"type": "practiceCard", "id": "fart", "lv": l}), "없음→1단→2단→없음 %s" % [sent])
	pr.press_card(-1)
	check(sent.size() == 3, "칸 밖은 안 보냄")
	for c in [pr.win, pr.my_dmg, pr.char_sel, pr.map_sel, pr.dummies_box, pr.combo]: # 화면을 안 만들어 (_ready 안 부름) 부모가 없는 칸
		c.free()
	pr.free()


# 판 승자 단계 (show) 의 도장판에 실릴 것
func _win_info(st: Dictionary) -> Dictionary:
	View.victory_stage = "closeup"
	View.time_scale = 1.0
	var o := _page(st, 1)
	var info: Dictionary = o[0].win.get_meta("info", {})
	_done(o[0])
	View.victory_stage = "lobby"
	return info


# 팀전: 서버는 winnerIds 를 비우고 winnerTeam 만 실음 → 이긴 팀 이름·색·승 도장, 진 팀은 '졌다!'. 둘 다 없을 때만 비김
func test_team_win_is_not_a_draw() -> void:
	var st := _st("show")
	st.teamMode = true
	st.round = {"winnerIds": [], "winnerId": null, "winnerTeam": "blue"}
	st.teamWins = {"red": 0, "blue": 2}
	var info := _win_info(st)
	check(info.draw == false and info.name == "파랑 팀" and info.n == 2 and info.col == preload("res://ui/paper_config.gd").BLUE, "이긴 팀 도장판: %s" % info)
	st = _st("pick")
	st.teamMode = true
	st.round = {"winnerIds": [], "winnerId": null, "winnerTeam": "blue"}
	var o := _page(st)
	check(o[0].title == "카드 1장을 고르세요", "진 팀의 제목: %s" % o[0].title)
	_done(o[0])
	st = _st("show")
	st.teamMode = true
	st.round = {"winnerIds": [], "winnerId": null, "winnerTeam": null}
	check(_win_info(st).draw == true, "아무도 못 이기면 비김")
	st = _st("pick")
	st.round = {"winnerIds": [], "winnerId": null}
	o = _page(st)
	check(o[0].title == "모두 카드 1장씩 고르세요", "비긴 판의 제목: %s" % o[0].title)
	_done(o[0])


# 팀전 2:2 의 한 판: 진 팀은 둘 다 고르고 (서로의 딱지가 보임) 이긴 팀은 둘을 구경, 사람 색은 어디서나 팀 색, 고르면 개인전과 같은 메시지
func test_team_round_goes_like_solo() -> void:
	var P := preload("res://ui/paper_config.gd")
	var st := _st("pick")
	st.teamMode = true
	st.players = [[1, "red"], [2, "red"], [3, "blue"], [4, "blue"]].map(func(x): return {"id": x[0], "slot": x[0] - 1, "color": x[0] - 1, "char": "hook", "name": "P%d" % x[0], "wins": 0, "cards": [], "alive": x[0] > 2, "team": x[1]})
	st.round = {"winnerIds": [], "winnerId": null, "winnerTeam": "blue"}
	st.teamWins = {"red": 0, "blue": 1}
	st.match.next = "site"
	for me in [1, 2]:
		var o := _page(st, me)
		check(o[0].faces.size() == 3 and o[0].cells.is_empty() and o[0].title == "카드 1장을 고르세요" and o[0].next == "site", "진 팀 %d번: 카드 세 장" % me)
		o[0].choose(1)
		check(o[1] == [{"type": "cardPick", "i": 1}], "고르기 %s" % str(o[1]))
		_done(o[0])
	for me in [3, 4]:
		var o := _page(st, me)
		check(o[0].faces.is_empty() and o[0].cells.map(func(c): return int(c.id)) == [1, 2], "이긴 팀 %d번은 진 둘을 구경" % me)
		check(Ink.color_of(st.players[0]) == P.RED and Ink.color_of(st.players[3]) == P.BLUE, "사람 색 = 팀 색")
		_done(o[0])
	Store.state = _st()
	check(Ink.color_of(Store.state.players[0]) != P.RED, "개인전은 제 색")
	Store.state = {}


# '다음 맵' 말칸: 섞는 방 (서버가 match.next 를 실음) 에서 세 맵 모두, 맵을 정한 방·모르는 맵이면 안 나옴
func test_next_map_note() -> void:
	for id in ["roof", "subway", "site"]:
		var st := _st()
		st.match.next = id
		var o := _page(st)
		check(o[0].next == id and M.MAPS[id].name != "", "다음 판 %s" % id)
		o[0].refresh(_st("none"))
		check(o[0].next == id, "넘어가는 동안은 그대로")
		_done(o[0])
	for n in [null, "", "lava"]:
		var st := _st()
		if n != "":
			st.match.next = n
		var o := _page(st)
		check(o[0].next == "", "%s 이면 말칸 없음" % str(n))
		_done(o[0])
	for vp in [Vector2(960, 540), Vector2(1280, 720)]: # 가장 긴 제목 + 가장 긴 맵 이름이 심지 앞에서 끝남
		var k: float = U.P.fit(vp)
		var fs: int = U.P.fs(M.NEXT.fs, k)
		var right: float = (44.0 + M.NEXT.x + M.NEXT.pad * 2.5) * k + Ink.FONT.get_string_size("모두 카드 1장씩 고르세요", HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(M.PAGE.title * k)).x + Ink.FONT.get_string_size("다음 판:지하철", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		check(right < vp.x - (66.0 + 27.0 + M.PAGE.fuse.x) * k, "%s 말칸 오른쪽 끝 %d" % [vp, right])


# 연습 창의 맵 고르기: 세 맵, 고르면 setMap (섞기는 없음), 지금 맵을 보여 줌
func test_practice_map_choice() -> void:
	var pr = load("res://ui/practice.gd").new()
	pr._ready()
	var sent := []
	pr.send = func(msg): sent.append(msg)
	var ids := range(pr.map_sel.item_count).map(func(i): return pr.map_sel.get_item_metadata(i))
	check(ids == ["roof", "subway", "site"] and range(3).map(func(i): return pr.map_sel.get_item_text(i)) == ["옥상", "지하철", "공사장"], "맵 셋 %s" % str(ids))
	for i in 3:
		pr.map_sel.item_selected.emit(i)
	check(sent == ids.map(func(id): return {"type": "setMap", "map": id}), "보낸 것 %s" % str(sent))
	pr._select(pr.map_sel, "site")
	check(pr.map_sel.selected == 2 and sent.size() == 3, "지금 맵을 보여 주기만 (안 보냄)")
	pr.free()


# 모아 그리기 (comic_ink.gd Pen): 넘친 모양은 네모에서 잘리고 세모 표가 맞음, 뾰족한 별도 한 벌, 글은 모양과 따로 적힘
func test_pen_collects_shapes() -> void:
	var n := Control.new()
	var pen := Ink.Pen.new(n)
	pen.clip = Rect2(0, 0, 100, 60)
	Ink.sticker(n, Vector2(96, 30), 40.0, "fist", 2, 0, 1, pen)
	Ink.draw_hand(n, Vector2(50, 40), 78.0, Color.RED, pen)
	Ink.rays(n, Vector2(50, 30), 5.0, 300.0, 12, Color.WHITE, 0.05, 3, PackedVector2Array(), pen)
	Ink.pick_stamp(n, Vector2(0, 0), 60.0, 1.0, pen)
	pen.dot(Vector2(100, 60), 8.0, Color.RED)
	check(not pen.pts.is_empty() and pen.pts.size() == pen.uvs.size() and pen.pts.size() == pen.cols.size() and pen.idx.size() % 3 == 0 and Array(pen.idx).max() < pen.pts.size(), "한 벌이 맞음")
	check(Array(pen.pts).all(func(p): return Rect2(-0.01, -0.01, 100.02, 60.02).has_point(p)), "네모 밖으로 안 나감")
	check(pen.at == Transform2D.IDENTITY, "자리를 되돌려 놓음")
	pen.clip = Rect2()
	var was := pen.pts.size()
	var star := PackedVector2Array()
	for i in 14:
		star.append(Vector2.from_angle(TAU * i / 14.0) * (30.0 if i % 2 == 0 else 6.0))
	check(pen.outline(star, Color.BLACK, 3.0) and pen.pts.size() > was, "아주 뾰족한 별도 같은 벌에")
	n.free()


# 이긴 사람이 바로 나가도 이름·색·승수가 남음
func test_winner_who_left_keeps_name() -> void:
	View.victory_stage = "slow"
	var st := _st("show")
	st.players[2].name = "범준"
	st.players[2].wins = 3
	var o := _page(st)
	var p = o[0]
	View.victory_stage = "closeup"
	View.time_scale = 1.0
	var st2 := _st("show")
	st2.players.remove_at(2)
	Store.state = st2
	p.refresh(st2)
	var info: Dictionary = p.win.get_meta("info", {})
	check(info.get("name") == "범준" and info.get("n") == 3, "나간 승자: %s" % info)
	_done(p)
	check(_win_info(st2).name == "누군가", "본 적 없는 승자도 '?' 는 아님")
	View.victory_stage = "lobby"


# 고르는 중에 다른 진 사람이 나가도 내 쪽은 그대로 (카드가 다시 날아들지 않음, 누른 표시도 남음)
func test_other_loser_leaving_keeps_my_page() -> void:
	var o := _page(_st())
	var p = o[0]
	p.choose(1)
	var was: Array = p.faces.duplicate()
	var st := _st()
	st.players.remove_at(1)
	st["match"].offers.remove_at(1)
	Store.state = st
	p.refresh(st)
	check(p.faces == was and p.sent == 1 and p.shown_pick == 1, "그대로 (보낸 것 %d, 도장 %d)" % [p.sent, p.shown_pick])
	_done(p)
	o = _page(_st(), 3) # 구경 쪽은 다시 지음
	p = o[0]
	check(p.cells.size() == 2, "구경 칸 둘")
	Store.state = st
	p.refresh(st)
	check(p.cells.size() == 1, "나간 사람 칸은 사라짐")
	_done(p)


# 아래 이름 딱지: 이름이 길어 넘치면 다음 줄로
func test_name_tags_stay_on_screen() -> void:
	var fs := 17
	for vp in [Vector2(1280, 720), Vector2(960, 540), Vector2(1024, 768)]:
		var k: float = preload("res://ui/paper_config.gd").fit(vp)
		var f := preload("res://ui/paper_config.gd").fs(fs, k)
		var w := Ink.FONT.get_string_size("가나다라마바사아 고민 중", HORIZONTAL_ALIGNMENT_LEFT, -1, f).x + 36.0 * k
		var spots: Array = Page.tag_spots([w, w, w, w, w, w], vp.x, 34.0 * k, 14.0 * k)
		check(spots.all(func(s): return s.x + w <= vp.x - 34.0 * k + 0.5), "%s 안에 듦 %s" % [vp, spots])
		check(spots[5].y == 1.0 and spots[0].y == 0.0, "두 줄이면 됨")
		for i in 5:
			check(spots[i].y != spots[i + 1].y or spots[i].x + w < spots[i + 1].x, "안 겹침")
	check(Page.tag_spots([100.0, 100.0], 1280.0, 34.0, 14.0) == [Vector2(34, 0), Vector2(148, 0)], "짧으면 한 줄")
