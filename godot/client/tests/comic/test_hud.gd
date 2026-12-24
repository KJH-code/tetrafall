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
	var said := func(w: Array) -> String: return " ".join(w.map(func(x): return str(x[0]) + str(x[2])))
	check(said.call(Hud.feed_words("범준", "재혁", "fall")) == "재혁이 범준 날려 버림", "낙사 킬")
	check(said.call(Hud.feed_words("P1", "봇 호떡", "fall")) == "봇 호떡이 P1 날려 버림", "조사는 이름에 붙음")
	check(said.call(Hud.feed_words("범준", "봇 만두", "crush")) == "봇 만두가 범준 깔아뭉갬", "압사 킬 (받침 없는 이름)")
	for q in [["P1", "이"], ["P2", "가"], ["P4", "가"], ["P8", "이"], ["Kim", "이"], ["Jay", "가"], ["", "가"]]:
		check(U.josa(q[0], "이", "가") == q[1], "%s → %s" % q)
	check(said.call(Hud.feed_words("범준", "", "fall")) == "범준 혼자 떨어짐", "혼자 떨어짐")


# 하얀 사람의 색 칸도 종이 위에서 보임 (먹 테)
func test_feed_swatch() -> void:
	var sw: Panel = Hud.swatch(Color.WHITE)
	var b: StyleBoxFlat = sw.get_theme_stylebox("panel")
	check(b.bg_color == Color.WHITE and b.border_width_left >= 2 and b.border_color.get_luminance() < 0.1, "먹 테")
	sw.free()


# 새 맵의 죽음 (전철·굳음): 킬 알림 (민 사람 있음·없음)·죽은 화면·결과 표와 원인 글·표지의 상, 어디에도 빈칸이나 영어가 없음. 새 무기 이름도
func test_new_deaths_have_words_everywhere() -> void:
	var A := preload("res://ui/awards_calc.gd")
	var latin := RegEx.create_from_string("[A-Za-z]")
	var ok := func(t: String) -> bool: return t.strip_edges() != "" and latin.search(t) == null
	for c in ["train", "mud"]:
		var seen := {}
		for kn in ["", "재혁"]:
			var w: Array = Hud.feed_words("범준", kn, c)
			var t := " ".join(w.map(func(x): return str(x[0])))
			check(w.all(func(x): return ok.call(str(x[0]))) and t.contains("범준") and (kn == "" or t.contains(kn)), "%s 킬 알림 '%s'" % [c, t])
			seen[t] = true
		check(seen.size() == 2 and not seen.keys().any(func(t): return t.contains("쓰러")), "%s: 다른 죽음과 다른 말 %s" % [c, seen.keys()])
		check(ok.call(str(Hud.CAUSE_KO.get(c, ""))) and Hud.CAUSE_KO[c] != Hud.CAUSE_KO.hp, "%s 죽은 화면" % c)
		check(ok.call(str(preload("res://ui/results.gd").CAUSE_KO.get(c, ""))), "%s 결과 표" % c)
		check(ok.call(U.cause_text(c, null)) and ok.call(U.cause_text(c, "slab")), "%s 원인 글 '%s'" % [c, U.cause_text(c, "slab")])
		for n in [1, 3]:
			var t := A.match_new()
			for i in n:
				A.match_add(t, {"type": "death", "who": 2, "cause": c, "by": 1})
			var lines := A.match_lines(t, {1: "재혁", 2: "범준"})
			check(lines.any(func(x): return x.begins_with("범준") and ok.call(x)), "%s %d번 상 %s" % [c, n, lines])
			check(t[1].throw == n, "민 사람은 날려 보낸 것으로도")
	check(Hud.CAUSE_KO.train == "전철에 실려 감" and Hud.CAUSE_KO.mud == "굳어 버림", "약속한 글")
	for w in ["slab", "facade", "swing", "swingBump", "zip"]:
		check(ok.call(U.weapon_ko(w)), "무기 이름 %s = %s" % [w, U.weapon_ko(w)])
	check(Extra.ULT_FAIL_TEXT.get("none") == "잡을 것 없음", "빙글빙글 헛손질")


# 카운트다운 한 줄: 세 맵 모두 나오고 화면 안에 듦. 처음 보는 맵이면 그림도, 한 번 본 뒤로는 한 줄만. 예전 판·판 중에는 없음
func test_rule_line_in_countdown() -> void:
	var Prefs := preload("res://ui/ui_prefs.gd")
	var P := preload("res://ui/paper_config.gd")
	var was := [Store.state, Store.my_id, Prefs._load().duplicate()]
	Prefs._load().erase("seenMaps")
	var h = Hud.new()
	h._ready()
	Store.my_id = 1
	var st := {"phase": "countdown", "comic": true, "teamMode": false, "map": {"id": "roof", "choice": "mix"}, "players": [{"id": 1, "slot": 0, "color": 0, "char": "ninja", "name": "재혁", "wins": 0, "damage": 0.0, "alive": true, "cards": []}], "round": {"n": 1, "countdownLeft": 2900.0}}
	Store.state = st
	for id in ["roof", "subway", "site"]:
		for again in [false, true]:
			st.map.id = id
			st.round.n += 1
			h.refresh(st)
			check(h.rule.visible and h.rule_key == [id, st.round.n, not again], "%s: 한 줄%s — %s" % [id, "만" if again else " + 그림", h.rule_key])
			h.refresh(st)
			check(h.rule_key[2] == not again, "같은 카운트다운 동안은 그림이 그대로")
		for vp in [Vector2(960, 540), Vector2(1280, 720)]:
			var k: float = P.fit(vp)
			var fs := P.fs(M.RULE.fs, k)
			var w := 0.0
			for t in [M.MAPS[id].name, M.MAPS[id].rule]:
				w += Ink.FONT.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + M.RULE.pad * 2.0 * k
			check(w < vp.x * 0.92, "%s %s: 한 줄 폭 %d" % [vp, id, w])
	check(Prefs.get_value("seenMaps") == ["roof", "subway", "site"], "본 맵을 기억함 %s" % str(Prefs.get_value("seenMaps")))
	st.phase = "playing"
	h.refresh(st)
	check(not h.rule.visible, "시작하면 떼어짐")
	st.phase = "countdown"
	st.comic = false
	h.refresh(st)
	check(not h.rule.visible, "예전 판에는 없음")
	h.free()
	Prefs._data = was[2]
	Prefs.set_value("seenMaps", was[2].get("seenMaps", []))
	Store.state = was[0]
	Store.my_id = was[1]


# 맵 그림 표: 맵마다 있고, 모양·색·자리가 다 읽히고, 칸 밖으로 넘친 것은 잘림
func test_map_pictures_parse() -> void:
	var n := Control.new()
	for id in M.MAPS:
		var shapes: PackedStringArray = str(M.MAP_PIC.get(id, "")).split("|", false)
		check(shapes.size() > 40, "%s 그림 모양 %d개" % [id, shapes.size()])
		for s in shapes:
			var w := s.split(" ")
			if w[0] == "t":
				check(w.size() == 7 and w[6].is_valid_html_color(), "글 '%s'" % s)
				continue
			check(w[0] in ["z", "l", "o"] and (w[1] == "-" or M.PIC_DOTS.has(w[1]) or w[1].is_valid_html_color()), "채움 '%s'" % s.left(40))
			check(w[2] == "-" or w[2].get_slice(":", 0).is_valid_html_color() and float(w[2].get_slice(":", 1)) > 0.0, "테 '%s'" % s.left(40))
			check(w.size() == 6 if w[0] == "o" else (w.size() % 2 == 1 and w.size() >= 7), "자리 '%s'" % s.left(60))
		var pen := Ink.Pen.new(n)
		var r := Rect2(100, 50, 300, 140)
		pen.clip = r
		Ink.map_pic(pen, id, r)
		check(pen.idx.size() > 600 and Array(pen.idx).max() < pen.pts.size() and pen.pts.size() == pen.uvs.size() and pen.pts.size() == pen.cols.size(), "%s 한 벌 (세모 %d)" % [id, pen.idx.size() / 3])
		check(Array(pen.pts).all(func(p): return r.grow(0.01).has_point(p)), "%s 칸 밖으로 안 나감" % id)
	n.free()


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
