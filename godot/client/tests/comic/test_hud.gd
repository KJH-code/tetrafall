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
	check(said.call(Hud.feed_words("범준", "재혁", "fall")) == "재혁 ▸ 범준 추락!", "낙사 킬")
	check(said.call(Hud.feed_words("범준", "봇 만두", "crush")) == "봇 만두 ▸ 범준 납작!", "압사 킬")
	check(Hud.feed_words("범준", "재혁", "fall").filter(func(x): return x[1]).map(func(x): return x[0]) == ["재혁", "범준"], "이름 둘 (앞에 색 칸)")
	for q in [["P1", "이"], ["P2", "가"], ["P4", "가"], ["P8", "이"], ["Kim", "이"], ["Jay", "가"], ["", "가"]]:
		check(U.josa(q[0], "이", "가") == q[1], "%s → %s" % q)
	check(said.call(Hud.feed_words("범준", "", "fall")) == "범준 혼자 추락!", "혼자 떨어짐")
	check(said.call(Hud.feed_words("범준", "", "crush")) == "범준 블록에 납작!", "블록에 깔림")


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
			check(lines.any(func(x): return x.contains(" · 범준 (") and ok.call(x)), "%s %d번 상 %s" % [c, n, lines])
			check(t[1].throw == n, "민 사람은 날려 보낸 것으로도")
	check(Hud.CAUSE_KO.train == "전철에 쾅" and Hud.CAUSE_KO.mud == "시멘트에 꽁꽁", "약속한 글")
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


# 처음 보는 맵이면 한 줄 종이가 그림 아래, F 칸 높이로 내려옴: 오른쪽 끝이 그 칸에 안 닿고 글자는 읽을 만함
func test_rule_line_clears_the_skill_slab() -> void:
	var P := preload("res://ui/paper_config.gd")
	for vp in [Vector2(1280, 720), Vector2(960, 540), Vector2(853.33, 480), Vector2(1920, 1080), Vector2(1024, 768)]: # 853×480 = 640×360 창 (화면 배율 0.75)
		var k := P.fit(vp)
		var slab := U.slab_pos(vp, Vector2(M.SLAB.w * 2.0 + M.SLAB.gap, M.SLAB.h) * k)
		for id in M.MAPS:
			var L := Hud.rule_line(id, vp, true)
			check(vp.x * 0.5 + L.w * 0.5 + 10.0 * k <= slab.x, "%s %s: 종이 끝 %.0f · F 칸 %.0f" % [vp, id, vp.x * 0.5 + L.w * 0.5, slab.x])
			check(L.fs >= 18 and L.fs <= P.fs(M.RULE.fs, k), "%s %s: 글자 %d" % [vp, id, L.fs])
			check(Hud.rule_line(id, vp, false).fs == P.fs(M.RULE.fs, k), "%s %s: 가운데에 뜰 때는 그대로" % [vp, id])


# 연습 창: 카드 표는 핑 칸 아래, 낮은 화면에서도 아래가 안 넘침 (왼쪽 창은 허수아비 셋을 다 세워도)
func test_practice_papers_fit() -> void:
	var P := preload("res://ui/paper_config.gd")
	var Prac := preload("res://ui/practice.gd")
	for vp in [Vector2(1280, 720), Vector2(960, 540), Vector2(853.33, 480), Vector2(1920, 1080)]:
		var h: float = Prac.CARD_CELL.y * 4.0 + Prac.SHEET_HEAD + 18.0
		var s := Prac.sheet_fit(vp, h)
		check(Prac.SHEET_TOP > U.NET_TOP + U.NET_PING_H + 6.0, "핑 칸 아래 %s" % Prac.SHEET_TOP)
		check(Prac.SHEET_TOP + h * s <= vp.y - 8.0 and s >= minf(1.0, P.fit(vp)) * 0.89, "%s: 카드 표 %.2f배, 아래 %.0f" % [vp, s, Prac.SHEET_TOP + h * s])
		var w := Prac.win_fit(vp, 460.0)
		check(Prac.WIN_AT.y + 460.0 * w <= vp.y - 8.0 and w > 0.8, "%s: 왼쪽 창 %.2f배" % [vp, w])
	check(Prac.TOGGLES.all(func(t): return not t[1].contains("용암")), "지금 맵에 없는 용암은 안 적음")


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
	check(lines == ["추락왕 · 범준 (혼자 3번)", "인간 쥐포 · 봇 만두 (2번 깔림)", "초보 비행사 · 재혁 (1번 날아감)"], "세 줄 %s" % [lines])
	A.match_add(t, {"type": "matchStart"})
	check(A.match_lines(t, {1: "재혁"}).is_empty(), "새 매치면 처음부터")
	for i in 5:
		A.match_add(t, {"type": "death", "who": 2, "cause": "fall", "by": null})
		A.match_add(t, {"type": "railBreak", "x": 1, "y": 0, "who": 2})
		A.match_add(t, {"type": "launch", "who": 1})
	var two := A.match_lines(t, {1: "재혁", 2: "범준"})
	check(two.size() == 3 and two.filter(func(x): return x.contains("범준")).size() == 2, "둘이면 한 사람이 두 줄 %s" % [two])


# 난간은 날아간 사람이 아니라 날린 사람 몫. 혼자 부딪힌 것·늦은 것·제가 뽑거나 날린 벽으로 부순 것은 부순 사람 몫
func test_rails_go_to_the_hitter() -> void:
	var A := preload("res://ui/awards_calc.gd")
	var rail := func(who, x := 3.0, dx := 0.6, dy := 0.8) -> Dictionary: return {"type": "railBreak", "x": x, "y": 0.0, "who": who, "dx": dx, "dy": dy}
	var count := func(list: Array) -> Array: # [[이벤트, 시각], …] → [1번 몫, 2번 몫, 3번 몫]
		var t := A.match_new()
		for e in list:
			A.match_add(t, e[0], e[1])
		return [1, 2, 3].map(func(id): return int(t.get(id, {}).get("rail", 0)))
	var hit := {"type": "launch", "who": 2, "by": 1, "power": 9.0, "dx": 0.6, "dy": 0.8}
	var r: Array = count.call([[hit, 1000.0], [rail.call(2), 1400.0], [rail.call(2, 4.0), 1400.0]])
	check(r == [2, 0, 0], "날린 사람 것 %s" % [r])
	r = count.call([[{"type": "bowl", "who": 3, "target": 2, "by": 1}, 1000.0], [rail.call(2), 1200.0]])
	check(r == [1, 0, 0], "들이받혀 날아가도 처음 때린 사람 것 %s" % [r])
	r = count.call([[{"type": "hit", "kind": "zip", "target": 2, "by": 3, "ok": true}, 1000.0], [rail.call(2), 1200.0]])
	check(r == [0, 0, 1], "발차기에 밀려 뚫음 %s" % [r])
	r = count.call([[{"type": "hit", "kind": "push", "target": 2, "by": 3, "ok": false}, 1000.0], [rail.call(2), 1200.0]])
	check(r == [0, 1, 0], "안 맞은 것은 안 셈 %s" % [r])
	r = count.call([[rail.call(2), 500.0], [hit, 1000.0], [rail.call(2), 2600.0]])
	check(r == [0, 2, 0], "맞기 전·1.5초 뒤 %s" % [r])
	r = count.call([[hit, 1000.0], [{"type": "launch", "who": 2, "by": null}, 1100.0], [rail.call(2), 1200.0]])
	check(r == [0, 1, 0], "민 사람 없이 날아감 %s" % [r])
	# 방금 맞은 갈고리가 난간 셋을 뽑음 (까닭 hookSwing 은 바로 뒤에 옴), 방금 맞은 건축가의 집이 쓰러짐
	r = count.call([[hit, 1000.0], [rail.call(2, 3.0, 0.0, -1.0), 1600.0], [rail.call(2, 4.0, 0.0, -1.0), 1600.0], [{"type": "hookSwing", "who": 2, "target": null, "k": "rail", "ms": 700.0}, 1600.0]])
	check(r == [0, 2, 0], "갈고리로 뽑은 것 %s" % [r])
	r = count.call([[hit, 1000.0], [rail.call(2, 3.0, 0.0, -1.0), 1600.0], [{"type": "facadeFall", "id": 5, "by": 2, "ax": 0.0, "ay": -1.0, "hit": [], "window": []}, 1600.0]])
	check(r == [0, 1, 0], "쓰러진 집 %s" % [r])
	# 제가 날린 벽이 지나가며 부숨. 그 벽이 사라진 뒤엔 다시 때린 사람 것
	var slab := {"type": "slab", "id": 9, "by": 2, "k": "wall", "x": 3.0, "y": 5.0, "z": 0, "dx": 0.0, "dy": -1.0, "w": 3, "h": 2}
	r = count.call([[slab, 900.0], [hit, 1000.0], [rail.call(2, 3.0, 0.0, -1.0), 1200.0], [{"type": "slabEnd", "id": 9, "x": 3.0, "y": 0.0, "why": "far"}, 1300.0], [rail.call(2), 1400.0]])
	check(r == [1, 1, 0], "날린 벽 %s" % [r])
	r = count.call([[hit, 1000.0], [{"type": "matchStart"}, 1100.0], [rail.call(2), 1200.0]])
	check(r == [0, 1, 0], "새 매치면 처음부터 %s" % [r])
	# 표지: 상과 모자 '철망 왕관' 도 때린 사람에게
	var t := A.match_new()
	for i in 3:
		A.match_add(t, hit, 1000.0 * i)
		A.match_add(t, rail.call(2, float(i)), 1000.0 * i + 300.0)
	check(A.match_lines(t, {1: "재혁", 2: "봇 만두"})[0] == "난간 파괴왕 · 재혁 (3개)" and A.match_mine(t, {1: "재혁", 2: "봇 만두"}, 1).has("rail"), "표지 %s" % [A.match_lines(t, {1: "재혁", 2: "봇 만두"})])


# 칭호는 진짜 1등에게만: 1등이 이미 다른 칭호를 받았어도 2등에게 넘기지 않음 (넘기면 '난간 파괴왕' 이 거짓말)
func test_cover_titles_are_true() -> void:
	var A := preload("res://ui/awards_calc.gd")
	var names := {1: "가", 2: "나", 3: "다"}
	var lines := A.match_lines({1: {"selfie": 3, "rail": 6}, 2: {"rail": 2}}, names)
	check(lines == ["추락왕 · 가 (혼자 3번)", "난간 파괴왕 · 가 (6개)"], "난간 1등은 가 %s" % [lines])
	# 줄이 남으면 둘째 바퀴에서 같은 1등에게, 그 전에 다른 1등이 먼저
	lines = A.match_lines({1: {"selfie": 3, "rail": 6}, 2: {"rail": 2, "fart": 4}, 3: {"fart": 3}}, names)
	check(lines == ["추락왕 · 가 (혼자 3번)", "방귀 대장 · 나 (4번 뀜)", "난간 파괴왕 · 가 (6개)"], "모자란 줄만 두 번째 칭호 %s" % [lines])
	# 같은 수면 아직 안 받은 사람
	lines = A.match_lines({1: {"selfie": 2, "rail": 2}, 2: {"rail": 2}}, names)
	check(lines == ["추락왕 · 가 (혼자 2번)", "난간 파괴왕 · 나 (2개)"], "같으면 안 받은 사람 %s" % [lines])
	# 1번짜리 상도: 혼자 떨어진 1등이 따로 있으면 1번 떨어진 사람에게 '미끄럼 주의' 를 안 줌
	lines = A.match_lines({1: {"rail": 3, "selfie": 1}, 2: {"rail": 1}, 3: {"train": 1}}, names)
	check(lines == ["난간 파괴왕 · 가 (3개)", "무임승차 · 다 (전철에 치임)", "미끄럼 주의 · 가 (혼자 떨어짐)"], "1번짜리 %s" % [lines])
	# 아무 매치나: 뜬 수가 늘 그 일의 최댓값
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for n in 300:
		var t := {}
		for id in names:
			t[id] = {}
			for a in A.MATCH_AWARDS:
				t[id][a[0]] = rng.randi_range(0, 5)
		for line in A.match_lines(t, names):
			var ok := false
			for a in A.MATCH_AWARDS:
				var top: int = names.keys().map(func(id): return int(t[id][a[0]])).max()
				for id in names:
					var said: String = str(a[2]) % ([names[id], top] if str(a[2]).contains("%d") else [names[id]])
					ok = ok or line == said and int(t[id][a[0]]) == top
			check(ok, "1등이 아닌 사람의 칭호 '%s' %s" % [line, t])


# 화면 글 말투 (docs/remake/text.md): 설명·한 줄·칭호·받는 법 표에 안 쓰기로 한 말과 음슴체 끝이 다시 안 들어옴
func test_words_follow_the_text_rules() -> void:
	var A := preload("res://ui/awards_calc.gd")
	var Table := preload("res://core/cards.gd")
	var Hats := preload("res://chars/hats.gd")
	var full := {} # 문장으로 끝나야 하는 글 (~다. ~세요!)
	var all := {}
	for id in Table.CARDS:
		for lv in 2:
			full["카드 %s %d단" % [id, lv + 1]] = Table.CARDS[id].desc[lv]
	for ch in M.SKILLS:
		for row in M.SKILLS[ch]:
			full["기술 %s %s" % [ch, row[2]]] = row[3]
	for id in M.MAPS:
		full["맵 " + id] = M.MAPS[id].rule
	all.merge(full)
	for a in A.MATCH_AWARDS:
		all["칭호 %s %d" % [a[0], a[1]]] = a[2]
		check(RegEx.create_from_string("^\\S+( \\S+)? · %s \\(.+\\)$").search(a[2]) != null, "칭호 · 이름 (한 일) 꼴: %s" % a[2])
	for id in Hats.HATS:
		all["모자 " + id] = Hats.HATS[id].how
	for t in [Hats.NEXT_HOW, Hats.LATER_HOW]:
		all["차례 " + t] = t
	check(full.size() >= 24 + 11 + 3 and all.size() >= full.size() + 15 + 10, "표를 다 봄 %d·%d" % [full.size(), all.size()])
	var bad := RegEx.create_from_string("먼저 (\\d|%d|N)+승|구경|평타|스킬|쿨|판마다|이번 판|다음 판|새 판|비겼|이겼|주변 사람|[\\d%dN한두세](번|개|명|핀)부터|사용 불가|장착|달성|변경 가능|호스트|접속")
	for k in all:
		var hit := bad.search(all[k])
		check(hit == null, "%s: 안 쓸 말 '%s' — %s" % [k, hit.get_string() if hit != null else "", all[k]])
	var ends := RegEx.create_from_string("(니다|세요)[.!]$|번\\.$") # '라운드마다 한 번.' 은 덧붙인 토막
	for k in full:
		for s in str(full[k]).replace("1.6초", "").replace("꽥!", "").replace("텅!", "").replace("! ", "!|").replace(". ", ".|").split("|"):
			check(ends.search(s) != null, "%s: 음슴체이거나 안 끝난 문장 '%s'" % [k, s])
	for t in ["맞은 사람만 날아감.", "주먹이 커짐.", "대신 느림.", "밖으로 날려라!"]:
		check(ends.search(t) == null, "음슴체를 알아봄: " + t)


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


# 고를 상대도 자리도 없는 F (castDrop why): F 칸이 움찔 + 짧은 글, 잠깐 뒤 사라짐. 까닭이 없으면 (예전 서버) 움찔만, 남의 것은 무시
func test_cast_drop_says_why() -> void:
	var was := [Store.state, Store.my_id, Store._players_by_id]
	Store.my_id = 1
	var me := {"id": 1, "slot": 0, "color": 0, "char": "builder", "name": "재혁", "wins": 0, "damage": 0.0, "alive": true, "cards": []}
	Store.state = {"phase": "playing", "comic": true, "teamMode": false, "map": {"id": "roof"}, "players": [me], "round": {"n": 1}}
	Store._players_by_id = {1: me}
	var h = Hud.new()
	h._ready()
	var x = Extra.new()
	x.hud = h
	x._ready()
	for e in [[{"who": 1, "kind": "skill", "why": "room"}, "자리 없음"], [{"who": 1, "kind": "skill"}, ""], [{"who": 2, "kind": "skill", "why": "room"}, ""], [{"who": 1, "kind": "ult", "why": "room"}, ""], [{"who": 1, "kind": "skill", "why": "이상함"}, ""]]:
		h.slab_f.set_meta("why", "")
		x.why_f_until = -1.0
		x._on_event({"type": "castDrop"}.merged(e[0]))
		check(h.slab_f.get_meta("why", "") == e[1] and h.slab_r.get_meta("why", "") == "", "%s → '%s'" % [str(e[0]), h.slab_f.get_meta("why", "")])
		check((x.why_f_until > 0.0) == (e[1] != ""), "사라질 때를 정함 %s" % str(e[0]))
	x.free()
	h.free()
	Store.state = was[0]
	Store.my_id = was[1]
	Store._players_by_id = was[2]


# 시점 키 안내는 처음 한 판에만, 잠깐. 그 키를 누르면 (시점이 바뀌면) 바로 사라지고, 다음 판·다시 켠 뒤에는 안 뜸. 연습에서는 안 뜨고 본 것으로도 안 침
func test_view_tip_once() -> void:
	var was := [View.settings.get("viewTip", false), View.settings.get("third", true), PlayerInput.binds]
	PlayerInput.binds = preload("res://core/keys.gd").default_binds()
	var vp := Vector2(1280, 720)
	var st := {"phase": "playing", "mode": "match"}
	for how in ["키", "시간", "죽음"]:
		var x = Extra.new()
		x._ready()
		View.settings.viewTip = false
		View.settings.third = true
		x._view_tip({"phase": "playing", "mode": "practice"}, true, vp)
		check(not x.view_tip.visible and not View.settings.viewTip, "%s: 연습에서는 안 뜸" % how)
		x._view_tip(st, false, vp)
		check(not x.view_tip.visible and not View.settings.viewTip, "%s: 판 시작 전에는 안 뜸" % how)
		x._view_tip(st, true, vp)
		check(x.view_tip.visible and x.view_tip.text.begins_with("V") and View.settings.viewTip == true, "%s: 첫 판에 뜸 '%s'" % [how, x.view_tip.text])
		x._view_tip(st, true, vp)
		check(x.view_tip.visible, "%s: 떠 있음" % how)
		if how == "키":
			View.settings.third = false
		elif how == "시간":
			x._tip_until = 1.0
		x._view_tip(st, how != "죽음", vp)
		check(not x.view_tip.visible, "%s: 사라짐" % how)
		for i in 3: # 다음 판
			x._view_tip(st, false, vp)
			x._view_tip(st, true, vp)
			check(not x.view_tip.visible, "%s: 두 번째 판에는 안 뜸" % how)
		x.free()
	var y = Extra.new() # 다시 켬
	y._ready()
	y._view_tip(st, true, vp)
	check(not y.view_tip.visible, "본 것을 기억")
	y.free()
	View.settings.third = was[1]
	View.set_setting("viewTip", was[0])
	PlayerInput.binds = was[2]


# 렉·끊김 알림: 표지·카드·구경 쪽에서 다른 종이를 안 덮음 (세 화면 크기, 가장 긴 글)
func test_net_notice_is_off_the_papers() -> void:
	var Match := preload("res://ui/match_config.gd")
	var P := preload("res://ui/paper_config.gd")
	var Cover := preload("res://ui/cover_page.gd")
	var ui = preload("res://ui/ui.gd").new()
	var box: VBoxContainer = ui.make_net()
	ui.ping.visible = false
	ui.net_warn.visible = true
	for vp in [Vector2(960, 540), Vector2(1280, 720), Vector2(1920, 1080), Vector2(1440, 1080)]:
		var k: float = P.fit(vp)
		for t in ["핑 튐 454ms", "연결 끊김 · 다시 연결 중 12"]:
			ui.net_warn.text = t
			box.reset_size()
			var z: Vector2 = ui.net_warn.get_combined_minimum_size()
			var r := Rect2(Match.net_spot("cover", vp, z.x), z)
			var g: Rect2 = Cover.GIFT.r
			var gift := Rect2(vp.x - (1280.0 - g.position.x) * k, g.position.y * k, g.size.x * k, g.size.y * k).grow(8.0 * k)
			check(Rect2(Vector2.ZERO, vp).encloses(r) and not r.intersects(gift), "%s 표지: 알림 %s 이 받은 것 %s 를 덮음" % [vp, r, gift])
			check(r.end.y < vp.y - 190.0 * k, "%s 표지: 버튼 위 %s" % [vp, r])
			r = Rect2(Match.net_spot("between", vp, z.x), z)
			var bomb := Rect2(vp.x - 110.0 * k, 0, 110.0 * k, 104.0 * k)
			check(r.position.y >= 54.0 * k and not r.intersects(bomb), "%s 고르기: 심지·폭탄과 안 겹침 %s" % [vp, r])
			check(r.end.y <= 104.0 * k + 0.5, "%s 구경: 칸 위 %s" % [vp, r])
			check(r.end.y <= vp.y * 0.545 - Match.FACE.h * 0.5 * k + 20.0 * k, "%s 고르기: 카드 위 %s" % [vp, r])
	ui.free()


# 표지의 우승자: 카드를 많이 달아도 얼굴·모자·팔이 읽히게 물건 수를 줄이고, 고른 모자는 냄비가 안 덮고, 자세마다 카메라 각이 있음
func test_cover_star_reads() -> void:
	var M := preload("res://ui/match_config.gd")
	var P := preload("res://ui/paper_config.gd")
	var Cover := preload("res://ui/cover_page.gd")
	var Hats := preload("res://chars/hats.gd")
	var all: Array = M.CARD.keys().map(func(id): return [id, 2, -1])
	var ids: Array = Cover.cards_of(all, "").map(func(c): return c[0])
	check(ids.size() <= 2 + M.COVER.props and ids.has("fist") and not ids.has("swap"), "물건 %d개 (+ 몸 모양 카드) %s" % [M.COVER.props, ids])
	check(not Cover.cards_of([["pot", 1, 0]], "cone").any(func(c): return c[0] == "pot") and Cover.cards_of([["pot", 1, 0]], "").size() == 1, "고른 모자가 있으면 냄비는 뺌")
	for id in M.CARD:
		check(M.COVER_ORDER.has(id) or M.COVER_HIDE.has(id) or id in ["fist", "bean"], "%s: 차례표에 있음" % id)
	for ch in P.PLAYABLE:
		for pose in [""] + Hats.POSES.keys():
			check(M.COVER_TURN[ch].has(pose), "%s '%s' 카메라 각" % [ch, pose])
			check(Cover.body_cam([], ch, pose)[2] == M.COVER_TURN[ch][pose], "%s '%s' 각을 씀" % [ch, pose])
	check(Cover.tall_fit("tank", "", []) == 1.0 and Cover.tall_fit("tank", "", [["pot", 1, 0]]) < 1.0 and Cover.tall_fit("tank", "cone", []) < Cover.tall_fit("tank", "rail", []), "머리에 얹은 만큼 작게")
	# 모자·카드마다 잰 키 × 배율이 화면 안. 스프링 카드는 다리를 늘리고, 콩알은 모자를 키움
	for ch in P.PLAYABLE:
		var T: Dictionary = M.COVER_TALL[ch]
		for hat in Hats.HATS:
			check(T.has(hat), "%s %s 키를 잼" % [ch, hat])
			check(T[hat] * Cover.tall_fit(ch, hat, []) <= M.COVER_FIT.top + 0.01, "%s %s 화면 안" % [ch, hat])
			check((T[hat] + M.COVER_FIT.spring[1]) * Cover.tall_fit(ch, hat, [["spring", 2, -1]]) <= M.COVER_FIT.top + 0.01, "%s %s + 스프링" % [ch, hat])
			check(Cover.tall_fit(ch, hat, [["bean", 2, -1]]) <= Cover.tall_fit(ch, hat, []), "%s %s + 콩알" % [ch, hat])
		check((T[""] + M.COVER_FIT.spring[1]) * Cover.tall_fit(ch, "", [["spring", 2, -1]]) <= M.COVER_FIT.top + 0.01, "%s 스프링만" % ch)
	check(Cover.body_cam([], "ninja", "모르는 자세")[2] == M.COVER_TURN.ninja[""], "모르는 자세는 기본")
