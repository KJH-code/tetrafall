# 판 HUD (U2, ui/hud.gd · hud_extra.gd · ui_calc.gd): 사람 칸 배치·점수 칸·대시 쿨·킬 말칸 글·클릭 안내
extends RefCounted

const C := preload("res://core/config.gd")
const U := preload("res://ui/ui_calc.gd")
const M := preload("res://ui/match_config.gd")
const Hud := preload("res://ui/hud.gd")
const Extra := preload("res://ui/hud_extra.gd")
const Ink := preload("res://ui/comic_ink.gd")

var errors: Array = []


func check(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


# 1~8명이 한 줄로 화면 안에, 가운데 맞춤, 겹치지 않음, F·R 칸과도 안 겹침
func test_plates_one_row() -> void:
	for vp in [Vector2(1280, 720), Vector2(960, 540), Vector2(1920, 1080)]:
		for n in range(1, 9):
			var L := U.plate_layout(n, vp)
			check(L.at.x >= 0.0 and L.at.x + L.total <= vp.x + 0.01, "%s %d명: 화면 안 (%s + %s)" % [vp, n, L.at.x, L.total])
			check(absf(L.at.x * 2.0 + L.total - vp.x) < 0.01 and L.gap > 0.0, "%s %d명: 가운데·사이 있음" % [vp, n])
			check(L.w >= 88.0 and L.h >= 44.0 and L.at.y + L.h < vp.y, "%s %d명: 칸 %sx%s" % [vp, n, L.w, L.h])
			var k: float = U.P.fit(vp)
			var z := Vector2(M.SLAB.w * 2.0 + M.SLAB.gap, M.SLAB.h) * k
			var sl := Rect2(U.slab_pos(vp, z), z)
			check(not sl.intersects(Rect2(L.at, Vector2(L.total, L.h))) and sl.end.x <= vp.x and sl.position.x > vp.x * 0.8, "%s %d명: F·R 자리 %s" % [vp, n, sl])


# 큰 % 글자가 칸 안에 (3자리도)
func test_plate_text_fits() -> void:
	for vp in [Vector2(1280, 720), Vector2(960, 540)]:
		var L := U.plate_layout(8, vp)
		var left: float = L.w * M.PLATE.face[0]
		var fs := roundi(M.PLATE.name * L.k)
		var t := Ink.fit_text(Ink.FONT, "아주아주긴이름의봇", Hud.P.fs(M.PLATE.name, L.k), L.w - left - 12.0 * L.k)
		check(Ink.FONT.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x <= L.w - left, "%s 이름 줄임 '%s'" % [vp, t])


# 사람 칸 여덟: 먹 테·글은 칸마다가 아니라 줄 위에서 한 번에 (칸 하나가 그리기 다섯 번이라 8명 판이 160번을 넘었음), 늘 칸들 위
func test_plates_share_ink_and_words() -> void:
	var was := [Store.state, Store.my_id]
	var h = Hud.new()
	h._ready()
	Store.my_id = 1
	var ps := range(8).map(func(i): return {"id": i + 1, "slot": i, "color": i, "char": null, "name": "봇 %d" % i, "wins": 0, "damage": 12.0 * i, "alive": i != 2, "cards": [["duck", 1]] if i == 3 else []})
	var st := {"phase": "playing", "teamMode": false, "players": ps, "round": {"n": 1}}
	Store.state = st
	h.refresh(st)
	var all: Array = h.cards_row.get_children(true)
	check(h.cards_row.get_child_count() == 8 and all.size() == 10, "칸 여덟 + 얹은 것 둘 (%d)" % all.size())
	check(all[8] is Hud.Over and all[8].ink and all[9] is Hud.Over and not all[9].ink, "칸 → 먹 테 → 글 순서")
	check(h.cards.values().all(func(c): return c.panel.over == h.cards_over), "맞으면 글만 다시 그리게 이어 둠")
	ps.pop_back() # 한 명 나감: 칸만 새로, 얹은 것은 그대로
	h.refresh(st)
	check(h.cards_row.get_child_count() == 7 and h.cards_row.get_children(true).size() == 9, "다시 만들어도 둘")
	h.free()
	Store.state = was[0]
	Store.my_id = was[1]


# 대시 쿨: 총량은 스냅샷 dashMax (방귀 카드면 짧음) → 남은 시간이 0 일 때 딱 다 참
func test_dash_ring_uses_dash_max() -> void:
	check(Hud.dash_frac({"dashCd": 0.0, "dashMax": 700.0}) == 1.0, "다 참")
	check(is_equal_approx(Hud.dash_frac({"dashCd": 350.0, "dashMax": 700.0}), 0.5), "방귀 카드 절반")
	check(Hud.dash_frac({"dashCd": 700.0, "dashMax": 700.0}) == 0.0, "막 씀 = 빈 고리")
	check(is_equal_approx(Hud.dash_frac({"dashCd": C.DASH_COOLDOWN_MS * 0.25}), 0.75), "dashMax 가 없으면 설정값")


# 점수 칸: 이긴 적 있는 사람만 승수 순, 넘치면 나는 꼭
func test_win_rows() -> void:
	var ps := []
	for i in 8:
		ps.append({"id": i + 1, "slot": i, "wins": [0, 2, 1, 1, 2, 1, 1, 0][i]})
	var rows := U.win_rows(ps, 1, 4)
	check(rows.map(func(r): return r.id) == [2, 5, 3, 4], "승수 순 %s" % [rows])
	rows = U.win_rows(ps, 7, 4)
	check(rows.size() == 4 and rows[3].id == 7, "밀린 나는 마지막 자리 %s" % [rows])
	check(U.win_rows(ps.map(func(p): return {"id": p.id, "slot": p.slot, "wins": 0}), 1, 4).is_empty(), "아무도 안 이겼으면 빈칸")


func test_feed_words() -> void:
	var said := func(w: Array) -> String: return " ".join(w.map(func(x): return str(x[0])))
	check(said.call(Hud.feed_words("범준", "재혁", "fall")) == "재혁 이 범준 날려 버림", "낙사 킬")
	check(said.call(Hud.feed_words("범준", "봇 만두", "crush")) == "봇 만두 가 범준 깔아뭉갬", "압사 킬 (받침 없는 이름)")
	check(said.call(Hud.feed_words("범준", "", "fall")) == "범준 혼자 떨어짐", "혼자 떨어짐")


# 킬 말칸은 새 판 카운트다운에 비움 (같은 판이면 그대로)
func test_feed_clears_on_new_round() -> void:
	var was := [Store.state, Store.my_id]
	var h = Hud.new()
	h._ready()
	Store.my_id = 1
	var st := {"phase": "countdown", "teamMode": false, "players": [{"id": 1, "slot": 0, "color": 0, "char": "ninja", "name": "재혁", "wins": 0, "damage": 0.0, "alive": true, "cards": []}], "round": {"n": 2, "countdownLeft": 900.0}}
	Store.state = st
	h.refresh(st)
	h._feed({"type": "death", "who": 1, "cause": "fall", "by": null})
	h.refresh(st)
	check(h.feed.get_children().filter(func(c): return not c.is_queued_for_deletion()).size() == 1, "같은 판이면 그대로")
	st.round.n = 3
	h.refresh(st)
	check(h.feed.get_children().filter(func(c): return not c.is_queued_for_deletion()).is_empty(), "새 판이면 비움")
	h.free()
	Store.state = was[0]
	Store.my_id = was[1]


# '클릭하면 계속': 마우스가 안 잡혔고 다른 창이 없을 때만
func test_click_note() -> void:
	check(U.click_note("playing", true, false, false) and U.click_note("countdown", true, false, false), "안 잡히면 뜸")
	check(not U.click_note("playing", true, true, false), "잡혔으면 안 뜸")
	check(not U.click_note("playing", true, false, true) and not U.click_note("over", true, false, false), "창이 떠 있거나 판 사이면 안 뜸")


# 웹에서 브라우저가 거절하면 PlayerInput 은 잡힌 줄 앎 (키보드가 됨) → 그때 클릭은 다시 잡기, 진짜 잡힌 판 중엔 주먹 그대로
func test_click_relocks_when_denied() -> void:
	check(U.click_relocks(true, false, false, "game"), "거절당했으면 다시 잡음")
	check(not U.click_relocks(true, true, false, "game"), "잡혔으면 주먹")
	check(not U.click_relocks(false, false, false, "game"), "Esc 로 푼 것은 PlayerInput 이")
	check(not U.click_relocks(true, false, true, "game") and not U.click_relocks(true, false, false, "between"), "창·고르기 쪽의 클릭은 안 가로챔")


func test_cover_awards() -> void:
	var A := preload("res://ui/awards_calc.gd")
	var t := A.match_new()
	for i in 3:
		A.match_add(t, {"type": "death", "who": 2, "cause": "fall", "by": null})
	for i in 2:
		A.match_add(t, {"type": "death", "who": 3, "cause": "crush", "by": 1})
	A.match_add(t, {"type": "launch", "who": 1})
	var lines := A.match_lines(t, {1: "재혁", 2: "범준", 3: "봇 만두"})
	check(lines == ["범준, 혼자 3번 떨어짐", "봇 만두, 2번 납작해짐", "재혁, 그래도 1번밖에 안 날아감"], "세 줄 %s" % [lines])
	A.match_add(t, {"type": "matchStart"})
	check(A.match_lines(t, {1: "재혁"}).is_empty(), "새 매치면 처음부터")
	for i in 5:
		A.match_add(t, {"type": "death", "who": 2, "cause": "fall", "by": null})
		A.match_add(t, {"type": "railBreak", "x": 1, "y": 0, "who": 2})
		A.match_add(t, {"type": "launch", "who": 1})
	var two := A.match_lines(t, {1: "재혁", 2: "범준"})
	check(two.size() == 3 and two.filter(func(x): return x.begins_with("범준")).size() == 2, "둘이면 한 사람이 두 줄 %s" % [two])


# 표지: 콩알 카드로 작아져도 우승자는 크게 (몸이 준 만큼 당김), 커지는 카드로는 안 물러남
func test_cover_winner_stays_big() -> void:
	var Cover := preload("res://ui/cover_page.gd")
	var Props = load("res://chars/card_props.gd")
	check(Cover.body_cam([])[1] == 1.0 and Cover.body_cam([["weight", 2, -1]])[1] == 1.0, "평소·큰 몸은 그대로")
	for lv in [1, 2]:
		var body: float = Props.shape(Props.levels([["bean", lv, -1]])).body
		var s: float = Cover.body_cam([["bean", lv, -1]])[1]
		check(s < 0.9 and s > body, "콩알 %d단: %s 배로 당김 (몸은 %s)" % [lv, s, body])


# 우승 표지에서 '대기실로': 서버가 아직 표지여도 표지는 치워지고 대기실이 보임. 서버의 표지가 끝나면 누른 것도 잊음
func test_leaving_the_cover_shows_the_lobby() -> void:
	var keep := [Store.my_id, Store.room, Store.state, View.victory_stage]
	var ui = load("res://ui/ui.gd").new()
	var parts := ["menu", "lobby", "host_players", "results", "hud", "hud_extra"]
	for k in parts:
		ui.set(k, PanelContainer.new() if k in ["lobby", "host_players", "results"] else Control.new())
	ui.hud.free()
	ui.hud = preload("res://ui/hud.gd").new()
	ui.hud._ready()
	ui.cover_page = preload("res://ui/cover_page.gd").new()
	Store.my_id = 1
	Store.room = {"code": "ABCD"}
	Store.state = {"phase": "over", "comic": true, "match": {"stage": "cover", "winner": 1}, "players": [], "round": {"n": 5}}
	View.victory_stage = "lobby"
	check(ui._screen_now() == "cover", "표지: %s" % ui._screen_now())
	ui._show("cover")
	ui.cover_page.on = true
	ui.cover_page.visible = true
	ui.cover_page.closed = true # '대기실로'
	check(ui._screen_now() == "lobby", "누르면 대기실")
	ui._show("lobby")
	check(ui.lobby.visible and not ui.cover_page.visible, "표지가 대기실을 안 가림")
	check(ui.cover_page.closed and ui._screen_now() == "lobby", "서버가 아직 표지여도 되돌아가지 않음")
	ui.cover_page.free()
	for k in parts:
		ui.get(k).free()
	ui.free()
	Store.my_id = keep[0]
	Store.room = keep[1]
	Store.state = keep[2]
	View.victory_stage = keep[3]
