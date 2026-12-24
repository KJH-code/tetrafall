# 판 사이 만화 쪽 (docs/remake/design.md 4절): 승자 도장판 (show) → 고르기 쪽 (pick) → 공개 (reveal) → 다음 카운트다운에 왼쪽으로 넘어감.
# 진 사람은 카드 3장 (1·2·3 키 또는 마우스), 이긴 사람·관전은 진 사람들이 고르는 모습 (그 사람 색 소매의 손가락).
# 서버가 정하는 것 (남은 시간·고른 카드) 은 스냅샷 match 그대로. ui.gd 가 refresh 를 부름. 수치 match_config.gd PAGE·WIN·FACE
extends Control

const P := preload("res://ui/paper_config.gd")
const M := preload("res://ui/match_config.gd")
const S := preload("res://ui/ui_style.gd")
const Box := preload("res://ui/paper_box.gd")
const Ink := preload("res://ui/comic_ink.gd")
const Cards := preload("res://ui/cards_ui.gd")
const Portrait := preload("res://ui/portrait.gd")
const Hats := preload("res://chars/hats.gd")
const U := preload("res://ui/ui_calc.gd")

signal picked(i: int) # 내가 고른 순간 (서버로 보낸 뒤)

var page: Control # 밀려 들어오는 쪽
var bg: Control # 집중선·망점·제목: 쪽을 지을 때 한 번만 그림 (망점이 오천 개)
var fuse: Control # 타는 심지·같이 진 사람들: 매 프레임
var back: Control # 구경 칸 바탕 전부 (한 번만)
var front: Control # 구경 칸 얼굴·카드·이름 전부: 바뀐 때만
var hands: Control # 구경 칸 손가락 전부: 매 프레임
var win: Control # 승자 도장판
var win_t := -1.0 # 도장판이 뜬 뒤 흐른 실제 ms. 프레임 dt 를 더하면 안 됨 — 엔진이 50ms 로 잘라 초당 20장 아래에선 도장이 찍히기 전에 쪽이 넘어갔음
var win_at := 0.0
var key := "" # 지금 쪽 (판 번호 + 나의 처지 + 화면 크기)
var stage := ""
var faces: Array = [] # 내 카드 세 장 (Cards.Card)
var cells: Array = [] # 구경 칸 [{id, rect, cards, hand, body}]
var sent := -1 # 내가 보낸 카드 (−1 = 아직)
var shown_pick := -1 # 도장이 찍힌 카드
var pointed := -1
var left_ms := 0.0 # 스냅샷이 준 남은 시간
var left_at := 0.0 # 그 스냅샷을 받은 시각
var offers: Array = []
var next := "" # 다음 판 맵 id ("" = 안 알림)
var slide: Tween
var known := {} # 본 적 있는 사람 (id → 마지막 스냅샷 칸): 이긴 뒤 방을 나가도 도장판에 이름이 남게
var send := func(msg: Dictionary): Store.send_room(msg) # 테스트가 가로챔


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	win = Control.new()
	win.mouse_filter = Control.MOUSE_FILTER_IGNORE
	win.visible = false
	win.draw.connect(_draw_win)
	add_child(win)
	page = Control.new()
	page.mouse_filter = Control.MOUSE_FILTER_STOP
	page.visible = false
	add_child(page)
	bg = _sheet(_draw_bg)
	fuse = _sheet(_draw_top)
	back = _sheet(_draw_back)
	front = _sheet(_draw_front)
	hands = _sheet(_draw_hands)


# 쪽 전체 크기 그림 판 하나. 칸마다 따로 그리면 8명 판에서 그리기가 350번이라 층마다 한 번에 (comic_ink.gd Pen)
func _sheet(f: Callable) -> Control:
	var n := Control.new()
	n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	n.draw.connect(f)
	page.add_child(n)
	return n


func now_ms() -> float:
	return float(Time.get_ticks_msec())


# 지금 남은 시간 (ms): 스냅샷 값에서 그 뒤 흐른 만큼 뺌
func left() -> float:
	return U.left_now(left_ms, left_at, now_ms())


static func offer_of(m: Dictionary, id) -> Dictionary:
	for o in m.get("offers", []):
		if o.get("id") == id:
			return o
	return {}


# 이 판을 누가 이겼나: {ids, team ("red"·"blue"·""), draw}. 팀전은 서버가 winnerIds 를 비우고 winnerTeam 만 실음 → 둘 다 없을 때만 비김
static func result_of(st: Dictionary) -> Dictionary:
	var rd: Dictionary = st.get("round", {})
	var ids: Array = rd.get("winnerIds") if rd.get("winnerIds") is Array else []
	var team := str(rd.winnerTeam) if st.get("teamMode", false) and rd.get("winnerTeam") in ["red", "blue"] else ""
	return {"ids": ids, "team": team, "draw": ids.is_empty() and team == ""}


# 새 스냅샷 (또는 화면 크기) 마다
func refresh(st: Dictionary) -> void:
	var m: Dictionary = st.get("match") if st.get("match") is Dictionary else {}
	var was := stage
	stage = str(m.get("stage", "none")) if not m.is_empty() and st.get("phase") == "over" else "none"
	if m.get("left") != null and (float(m.left) != left_ms or was != stage):
		left_ms = float(m.left)
		left_at = now_ms()
	offers = m.get("offers", [])
	if next_map(m) != next and stage != "none": # 다음 카운트다운에 넘어가는 쪽에는 그대로 둠
		next = next_map(m)
		bg.queue_redraw()
	for p in st.get("players", []):
		known[p.id] = p
	var vp := get_viewport_rect().size if is_inside_tree() else P.BASE
	_win_step(st, m, vp)
	if stage in ["pick", "reveal"]:
		var mine := offer_of(m, Store.my_id)
		# 내 카드 쪽은 내 것만 봄 — 남이 나가거나 바뀌어도 다시 안 지음 (다시 지으면 카드가 처음 자리에서 또 날아듦). 남들 이름 줄은 매 프레임 offers 를 읽음
		var k := str([m.get("n"), vp, mine.cards if not mine.is_empty() else offers.map(func(o): return [o.id, o.cards]), not mine.is_empty()])
		if k != key:
			var again := key != "" and page.visible
			key = k
			_build(st, m, mine, vp)
			if not again:
				_enter(vp)
		_sync(st, mine)
	elif key != "":
		key = ""
		_leave(vp)


# ---------- 승자 도장판 ----------
func _win_step(st: Dictionary, m: Dictionary, vp: Vector2) -> void:
	var on: bool = stage == "show" and str(View.victory_stage) == "closeup" and View.time_scale >= 1.0 # 판 끝 첫 프레임엔 슬로모션 전인데 closeup 으로 옴
	if on and not win.visible:
		win_t = 0.0
		win_at = now_ms()
		win.set_meta("said", false)
		win.visible = true
		win.size = vp
		View.sound_cue.emit("paper", {})
	elif not on and win.visible and not (stage == "pick" and slide_left()): # 고르기 쪽이 밀려와 덮을 때까지는 둠
		win.visible = false
	if win.visible:
		var res := result_of(st)
		var team: String = res.team
		var info := {"team": team, "n": 0, "goal": int(m.get("goal", 5)), "name": "", "col": P.PAPER, "draw": res.draw}
		if team != "":
			info.name = "빨강 팀" if team == "red" else "파랑 팀"
			info.col = P.RED if team == "red" else P.BLUE
			info.n = int(st.get("teamWins", {}).get(team, 0))
		elif not res.draw:
			var p: Dictionary = known.get(res.ids[0], {}) # 방금 나간 사람도
			info.name = Ink.name_of(p) if not p.is_empty() else "누군가"
			info.col = Ink.color_of(p) if not p.is_empty() else P.RED
			info.n = int(p.get("wins", 0))
		win.set_meta("info", info)


func _draw_win() -> void:
	var info: Dictionary = win.get_meta("info", {})
	if info.is_empty():
		return
	var vp := win.size
	var k := P.fit(vp)
	var W: Dictionary = M.WIN
	var e := 1.0 - pow(1.0 - clampf(win_t / W.in_ms, 0.0, 1.0), 3.0)
	var text := "무승부!" if info.draw else "%s 승리!" % info.name
	var fs: float = W.fs * k
	var tw := Ink.FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(fs)).x
	if tw > vp.x * 0.62:
		fs *= vp.x * 0.62 / tw
		tw = vp.x * 0.62
	var at := Vector2((W.x + 20.0) * k - (1.0 - e) * (tw + 260.0 * k), W.y * k + (vp.y - 720.0 * k) * 0.5)
	# 색 조각 띠 + 외침 + 도장 자리
	var goal: int = info.goal
	var slot: float = W.slot * k
	var row_w := goal * slot + (goal - 1) * float(W.slot_gap) * k
	var ci := win.get_canvas_item()
	var sb := S.paper("pane", 31, [P.BIG[0] * k, P.BIG[1] * k])
	var pen := Ink.Pen.new(win)
	if not info.draw:
		var r := Rect2(-26.0 * k, 0, row_w + 64.0 * k, slot + 34.0 * k)
		pen.at = Transform2D(-0.03, at + Vector2(0, fs * 0.62))
		sb.put(ci, r, pen)
		pen.box(Rect2(r.position + Vector2(5, 5) * k, Vector2(12.0 * k, r.size.y - 10.0 * k)), info.col)
		pen.at = Transform2D.IDENTITY
		var s := clampf((win_t - W.stamp_at) / W.stamp_ms, 0.0, 1.0)
		if s >= 1.0 and not win.get_meta("said"):
			win.set_meta("said", true)
			View.sound_cue.emit("stamp", {})
		for i in goal:
			var c := at + Vector2(14.0 * k + slot * 0.5 + i * (slot + W.slot_gap * k), fs * 0.62 + 17.0 * k + slot * 0.5)
			c = at + Vector2(0, fs * 0.62) + (c - at - Vector2(0, fs * 0.62)).rotated(-0.03)
			var last: bool = i == info.n - 1
			Ink.win_stamp(win, c, slot, false, 0, 1.0, P.RED, pen)
			if i < info.n and not last or last and s > 0.0:
				Ink.win_stamp(win, c, slot, true, i, lerpf(W.stamp_from, 1.0, s) if last else 1.0, P.RED, pen)
		pen.done()
	Ink.shout(win, text, at + Vector2(tw * 0.5, 0), fs, info.col if not info.draw else P.PAPER, -0.04)


# ---------- 쪽 ----------
func _enter(vp: Vector2) -> void:
	page.visible = true
	if not is_inside_tree():
		return
	if slide != null:
		slide.kill()
	page.position.x = vp.x + 60.0
	slide = create_tween()
	slide.tween_property(page, "position:x", 0.0, M.PAGE.in_ms / 1000.0).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	View.sound_cue.emit("paper", {})


# 쪽이 아직 밀려 들어오는 중인가 (막 pick 이 된 첫 스냅샷에는 아직 안 떴음)
func slide_left() -> bool:
	return is_inside_tree() and (not page.visible or page.position.x > 0.5)


func _leave(vp: Vector2) -> void:
	if not page.visible:
		return
	if slide != null:
		slide.kill()
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not is_inside_tree():
		return
	slide = create_tween()
	slide.tween_property(page, "position:x", -vp.x - 80.0, M.PAGE.out_ms / 1000.0).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	slide.tween_callback(func():
		page.visible = false
		_clear())
	View.sound_cue.emit("paper", {})


func _clear() -> void:
	for c in faces:
		c.queue_free()
	faces.clear()
	for c in cells:
		if c.body != null and c.body.get_parent() == null:
			c.body.free()
		c.root.queue_free()
	cells.clear()


var title := ""
var bg_col := P.YELLOW
var bg_seed := 0


func _build(st: Dictionary, m: Dictionary, mine: Dictionary, vp: Vector2) -> void:
	_clear()
	sent = -1
	shown_pick = -1
	pointed = -1
	page.mouse_filter = Control.MOUSE_FILTER_STOP
	page.size = vp
	for n in [bg, fuse, back, front, hands]:
		n.size = vp
		n.queue_redraw()
	bg_seed = int(m.get("n", 1))
	if mine.is_empty():
		title = "카드를 고르는 중" if result_of(st).draw else "진 사람이 카드를 고르는 중"
		bg_col = P.BLUE
		_build_watch(vp)
	else:
		title = "모두 카드 1장씩 고르세요" if result_of(st).draw else "카드 1장을 고르세요"
		bg_col = P.ORANGE
		_build_pick(mine, vp)


func _build_pick(o: Dictionary, vp: Vector2) -> void:
	var k := P.fit(vp)
	var F: Dictionary = M.FACE
	var step: float = (F.w + F.gap) * k
	for i in o.cards.size():
		var c: Cards.Card = Cards.Card.new().setup(i, str(o.cards[i]), int(o.lv[i]), k, Store.me())
		c.tilt = F.tilt[i % 3]
		c.home = Vector2(vp.x * 0.5 + (i - (o.cards.size() - 1) * 0.5) * step, vp.y * 0.545 + F.dy[i % 3] * k)
		c.chosen.connect(choose)
		c.pointed.connect(_on_point)
		page.add_child(c)
		faces.append(c)
		c.fly_in(Vector2(c.home.x + (i - 1) * 160.0 * k, vp.y + F.h * k), M.PAGE.in_ms * 0.0006 + i * F.in_step / 1000.0)


# 내 카드를 고름 (키·마우스 같은 길). 서버로는 한 번만
func choose(i: int) -> void:
	if stage != "pick" or sent >= 0 or shown_pick >= 0 or i < 0 or i >= faces.size():
		return
	sent = i
	send.call({"type": "cardPick", "i": i})
	View.sound_cue.emit("cardPick", {})
	_mark(i)
	picked.emit(i)


func _on_point(i: int, on: bool) -> void:
	_point(i if on else (-1 if pointed == i else pointed))


func _point(i: int) -> void:
	if i == pointed or stage != "pick" or sent >= 0:
		return
	pointed = i
	for c in faces:
		c.want_hover = c.idx == i
	if i >= 0:
		View.sound_cue.emit("cardFlip", {})
	send.call({"type": "cardHover", "i": i})


# 도장 '쾅' + 나머지는 구겨져 떨어짐. 이미 다른 카드에 찍었는데 서버 답이 다르면 (시간이 다 돼 대신 고름) 그 카드로 바꿈
func _mark(i: int) -> void:
	if shown_pick == i:
		return
	var redo := shown_pick >= 0
	shown_pick = i
	for c in faces:
		if redo:
			c.revive()
		if c.idx == i:
			c.slam()
			c.settle(Vector2(page.size.x * 0.5, c.home.y))
		else:
			c.toss(-1.0 if c.idx < i else 1.0)
	if is_inside_tree():
		get_tree().create_timer(M.FACE.stamp_ms / 1000.0).timeout.connect(func(): View.sound_cue.emit("stamp", {}))


# 스냅샷에 맞춤: 고른 카드·남들 손가락
func _sync(_st: Dictionary, mine: Dictionary) -> void:
	if not mine.is_empty() and mine.get("pick") != null and int(mine.pick) != shown_pick:
		_mark(int(mine.pick))
	for c in cells:
		for o in offers:
			if o.id != c.id:
				continue
			c.hover = int(o.get("hover", -1)) if o.get("hover") != null else -1
			var pk := int(o.pick) if o.get("pick") != null else -1
			if pk != c.pick:
				c.pick = pk
				c.pick_t = 0.0
				if pk >= 0:
					c.hand.press = 1.0
					View.sound_cue.emit("stamp", {})
					if c.body != null:
						c.body.cards = c.body.cards.filter(func(x): return str(x[0]) != str(o.cards[pk])) + [[str(o.cards[pk]), int(o.lv[pk]), -1]]
						c.body.act = "taunt"


# ---------- 구경 칸 (이긴 사람) ----------
func _build_watch(vp: Vector2) -> void:
	var k := P.fit(vp)
	var area := Rect2(26.0 * k, 104.0 * k, vp.x - 52.0 * k, vp.y - 130.0 * k)
	var rects := U.watch_cells(offers.size(), area, 14.0 * k)
	for i in offers.size():
		var o: Dictionary = offers[i]
		var who := Store.player(o.id)
		var r: Rect2 = rects[i]
		var root := Control.new()
		root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.position = r.position.round() # 칸 바탕·카드는 다른 판에 그려서 반 픽셀도 안 어긋나게
		root.size = r.size.round()
		root.clip_contents = true # 산 몸이 칸 밖으로 안 나가게
		page.add_child(root)
		page.move_child(root, front.get_index())
		var cell := {"id": o.id, "root": root, "who": who, "cards": o.cards, "lv": o.lv, "hover": -1, "pick": -1, "pick_t": 9.0, "body": null, "seed": i, "k": k}
		if offers.size() <= 3 and not who.is_empty():
			var b := Cards.LiveBody.new().setup(Hats.look(str(who.get("char", P.CHAR_FALLBACK)), who.get("hat")), Ink.color_of(who), who.get("cards", []), "idle", 1.8, [0.5, 1.0, 30.0 + 14.0 * i])
			b.place(Vector2(r.size.x * 0.2, r.size.y + 6.0 * k), minf(r.size.y * 0.88, r.size.x * 0.6))
			cell.body = b # 나무에는 _process 가 한 프레임에 하나씩 넣음 (몸 만들기가 몰리지 않게)
		var h := Cards.Hand.new()
		h.color = Ink.color_of(who) if not who.is_empty() else P.RED
		h.px = clampf(r.size.y * 0.24, 44.0 * k, M.HAND.px * k)
		h.position = Vector2(r.size.x * 0.7, r.size.y * 1.2)
		h.to = h.position
		cell.hand = h
		cells.append(cell)


# 구경 칸 안 작은 카드 i 의 자리 (가운데)·크기·기울기
func mini_card(cell: Dictionary, i: int) -> Dictionary:
	var z: Vector2 = cell.root.size
	var x0 := z.x * 0.4
	var w := minf((z.x - x0) / 3.6, z.y * 0.52)
	return {"at": Vector2(x0 + w * 0.6 + i * w * 1.08, z.y * 0.52 + [0.05, -0.03, 0.07][i % 3] * z.y), "size": Vector2(w, w * 1.26), "tilt": [-0.09, 0.03, 0.1][i % 3]}


func _draw_back() -> void:
	var pen := Ink.Pen.new(back)
	for c in cells:
		var z: Vector2 = c.root.size
		var col: Color = Ink.color_of(c.who) if not c.who.is_empty() else P.GREY
		pen.at = Transform2D(0.0, c.root.position)
		pen.clip = Rect2(c.root.position, z)
		pen.box(Rect2(Vector2.ZERO, z), col.lerp(P.PAPER, 0.35))
		Ink.rays(back, Vector2(z.x * 0.21, z.y * 0.62), z.y * 0.42, z.x, 18, col.lerp(P.PAPER, 0.62), 0.05, c.seed * 13, PackedVector2Array(), pen)
		Box.dot_field(RID(), Rect2(0, z.y * 0.45, z.x, z.y * 0.55), col.darkened(0.25), 10.0 * c.k, 0.4, 4.6 * c.k, PackedVector2Array(), pen)
	pen.done()


func _draw_front() -> void:
	var pen := Ink.Pen.new(front)
	for c in cells:
		pen.at = Transform2D(0.0, c.root.position)
		pen.clip = Rect2(c.root.position, c.root.size)
		_put_cell(pen, c)
	pen.done()


func _draw_hands() -> void:
	var pen := Ink.Pen.new(hands)
	for c in cells:
		pen.at = Transform2D(0.0, c.root.position)
		pen.clip = Rect2(c.root.position, c.root.size).grow(-5.0 * c.k)
		c.hand.put(hands, pen)
	pen.done()


# 구경 칸 하나의 얼굴·카드·이름을 pen 에 모음 (pen.at = 칸 왼쪽 위)
func _put_cell(pen: Ink.Pen, c: Dictionary) -> void:
	var k: float = c.k
	var z: Vector2 = c.root.size
	var home := pen.at
	if c.body == null and not c.who.is_empty(): # 칸이 많으면 멈춘 얼굴
		var t := Portrait.tex(Hats.look(str(c.who.get("char", "")), c.who.get("hat")), Ink.color_of(c.who), int(M.PLATE.face_px))
		if t != null:
			var s := minf(z.y * 1.0, z.x * 0.44)
			pen.picture(t, Rect2(z.x * 0.19 - s * 0.5, z.y - s, s, s))
	for i in c.cards.size():
		var u := mini_card(c, i)
		var falling := 0.0
		if c.pick >= 0 and c.pick != i:
			falling = clampf(c.pick_t / 0.6, 0.0, 1.0)
			if falling >= 1.0:
				continue
			u.at += Vector2(0, -40.0 * falling * k + 420.0 * falling * falling * k)
			u.tilt += (1.0 if i % 2 == 0 else -1.0) * 4.0 * falling
		var on: bool = c.hover == i and c.pick < 0
		pen.at = home * Transform2D(u.tilt * (0.3 if on else 1.0), Vector2.ONE * (1.08 if on or c.pick == i else 1.0), 0.0, u.at)
		var r := Rect2(u.size * -0.5, u.size)
		var id := str(c.cards[i])
		pen.box(Rect2(r.position + Vector2(5, 6) * k, r.size), P.INK)
		pen.box(r, P.PAPER)
		var m: float = u.size.x * 0.06
		var a := Rect2(r.position + Vector2(m, m), Vector2(r.size.x - m * 2.0, r.size.x - m * 2.0))
		pen.box(a, M.CARD.get(id, M.CARD.fist).bg)
		var t := Portrait.prop_tex(id)
		if t != null:
			pen.picture(t, a.grow(-a.size.x * 0.05))
		pen.frame(a, P.INK, maxf(2.0, 2.6 * k))
		pen.frame(r, P.INK, 3.6 * k)
		var words := falling <= 0.0 # 글은 모양을 다 그린 뒤에 얹혀 옆 카드·칸 밖으로 나가므로, 떨어지는 카드에는 안 씀
		if words:
			var room := r.end.y - a.end.y
			var fs := mini_fs(id, r.size.x * 0.86, room * 0.62)
			var tz := Ink.FONT.get_string_size(Ink.card_name(id), HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
			pen.say(Ink.FONT, Ink.card_name(id), Vector2(-tz.x * 0.5, a.end.y + room * 0.5 + fs * 0.32), fs, P.INK)
		if int(c.lv[i]) >= 2:
			pen.at = home * Transform2D(0.14, u.at + Vector2(u.size.x * 0.36, -u.size.y * 0.46))
			pen.box(Rect2(-20.0 * k, -11.0 * k, 40.0 * k, 22.0 * k), P.YELLOW)
			pen.frame(Rect2(-20.0 * k, -11.0 * k, 40.0 * k, 22.0 * k), P.INK, 2.5 * k)
			if words:
				pen.say(Ink.FONT, "2단", Vector2(-14.0 * k, 6.0 * k), roundi(15.0 * k), P.RED)
		pen.at = home
		if c.pick == i:
			Ink.pick_stamp(front, u.at + Vector2(u.size.x * 0.2, -u.size.y * 0.1), u.size.x * 0.62, lerpf(3.0, 1.0, clampf(c.pick_t / 0.16, 0.0, 1.0)), pen)
	# 이름 딱지 + 칸 테
	var nm := Ink.name_of(c.who) if not c.who.is_empty() else "?"
	var nf := P.fs(P.FS_M, k)
	var nz := Ink.FONT.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, nf)
	pen.box(Rect2(0, 0, nz.x + 22.0 * k, nf * 1.5), P.INK)
	pen.say(Ink.FONT, nm, Vector2(10.0 * k, nf * 1.1), nf, P.PAPER)
	pen.frame(Rect2(Vector2.ZERO, z).grow(-2.5 * k), P.INK, 5.0 * k)


# 구경 칸들이 다시 그려야 하는가 (고른 순간 0.7초 동안은 매 프레임)
func _front_key() -> Array:
	var out := []
	for c in cells:
		out.append([c.hover, c.pick, minf(c.pick_t, 0.7), c.body == null and not c.who.is_empty() and Portrait.tex(Hats.look(str(c.who.get("char", "")), c.who.get("hat")), Ink.color_of(c.who), int(M.PLATE.face_px)) != null, c.cards.map(func(id): return Portrait.prop_tex(str(id)) != null)])
	return out


func mini_fs(id: String, w: float, h: float) -> int:
	var fs := maxi(9, roundi(h))
	while fs > 9 and Ink.FONT.get_string_size(Ink.card_name(id), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w:
		fs -= 1
	return fs


# ---------- 바탕: 집중선 + 망점 + 제목 + 타는 심지 ----------
func _draw_bg() -> void:
	var z := bg.size
	var k := P.fit(z)
	var ci := bg.get_canvas_item()
	var edge := PackedVector2Array([Vector2(-46.0 * k, 0), Vector2(z.x + 46.0 * k, 0), Vector2(z.x + 8.0, z.y), Vector2(-8.0, z.y)])
	var pen := Ink.Pen.new(bg)
	Box.poly(ci, edge, bg_col, P.INK, 12.0 * k, pen)
	var light := bg_col.lerp(P.YELLOW if bg_col == P.ORANGE else P.SKY, 0.62)
	Ink.rays(bg, Vector2(z.x * 0.5, z.y * 0.58), z.y * 0.2, z.x * 0.75, int(M.PAGE.rays), light, 0.06, bg_seed * 17, Geometry2D.offset_polygon(edge, -5.0 * k)[0], pen)
	Box.dot_field(ci, Rect2(0, z.y * 0.5, z.x, z.y * 0.5), bg_col.darkened(0.3), 13.0 * k, 0.5, 5.8 * k, PackedVector2Array(), pen)
	pen.done()
	_draw_next(k)
	Ink.shout(bg, title, Vector2(44.0 * k + Ink.FONT.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(M.PAGE.title * k)).x * 0.5, 54.0 * k), M.PAGE.title * k, P.YELLOW if bg_col == P.BLUE else P.PAPER, -0.035, false)


# 다음 판 맵 (맵을 섞는 방만 — 서버가 정해 둔 방에는 match.next 를 안 보냄)
static func next_map(m: Dictionary) -> String:
	return str(m.next) if m.get("next") is String and M.MAPS.has(m.next) else ""


# '다음 맵: 지하철' 말칸: 제목 오른쪽
func _draw_next(k: float) -> void:
	if next == "":
		return
	var N: Dictionary = M.NEXT
	var fs := P.fs(N.fs, k)
	var pad: float = N.pad * k
	var x := 44.0 * k + Ink.FONT.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(M.PAGE.title * k)).x + float(N.x) * k
	var head := "다음 맵:"
	var hw := Ink.FONT.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var nw := Ink.FONT.get_string_size(M.MAPS[next].name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var box := S.paper("pane", 45, P.MID)
	box.tail = P.TAIL[0] * k
	box.tail_at = float(N.h) * k * 0.6
	var pen := Ink.Pen.new(bg)
	pen.at = Transform2D(0.02, Vector2(x, float(N.y) * k))
	box.put(RID(), Rect2(0, 0, pad * 2.5 + hw + nw, float(N.h) * k), pen)
	var y := float(N.h) * k * 0.5 + fs * 0.36
	pen.say(Ink.FONT, head, Vector2(pad, y), fs, P.INK)
	pen.say(Ink.FONT, M.MAPS[next].name, Vector2(pad * 1.5 + hw, y), fs, M.MAPS[next].col)
	pen.done()


func _draw_top() -> void:
	var z := fuse.size
	var k := P.fit(z)
	var pen := Ink.Pen.new(fuse)
	_put_fuse(pen, z, k)
	if not faces.is_empty():
		_put_others(pen, z, k)
	pen.done()


# 남은 시간: 오른쪽 위 폭탄, 심지가 왼쪽으로 뻗어 타들어 옴. 고르는 시간이 아니면 (공개) 안 그림
func _put_fuse(pen: Ink.Pen, z: Vector2, k: float) -> void:
	if stage != "pick":
		return
	var t := left()
	var full := float(M.PAGE.full_ms)
	var f := clampf(t / full, 0.0, 1.0)
	var low: bool = t < M.PAGE.low_s * 1000.0
	var r := 38.0 * k
	var c := Vector2(z.x - 66.0 * k, 58.0 * k)
	var pts := PackedVector2Array()
	for i in 25:
		var u := f * i / 24.0
		pts.append(c + Vector2(-r * 0.7 - u * M.PAGE.fuse.x * k, -r * 0.72 + sin(u * 9.0) * 9.0 * k))
	pen.path(pts, P.INK, 12.0 * k)
	pen.path(pts, P.PAPER, 5.0 * k)
	var tip := pts[24]
	var star := PackedVector2Array()
	var jig := now_ms() * 0.02
	for i in 14:
		star.append(tip + Vector2.from_angle(TAU * i / 14.0 + jig * 0.1) * (17.0 if i % 2 == 0 else 7.5) * k * (0.85 + 0.3 * Box.rnd(i, int(jig))))
	Box.poly(fuse.get_canvas_item(), star, P.YELLOW, P.INK, 3.0 * k, pen)
	var g := 1.0 + (0.12 * absf(sin(t * 0.0063)) if low else 0.0)
	pen.disc(c, r * g + 3.0 * k, P.INK)
	pen.disc(c, r * g, P.RED if low else P.INK)
	pen.disc(c + Vector2(-0.38, -0.4) * r, r * 0.16, P.PAPER)
	var s := str(int(ceil(t / 1000.0)))
	var fs := roundi(40.0 * k * g)
	var w := Ink.FONT.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	pen.say(Ink.FONT, s, c + Vector2(-w * 0.5, fs * 0.36), fs, P.PAPER)


# 같이 진 사람들: 맨 아래 이름 (다 골랐으면 그 카드 딱지)
func _put_others(pen: Ink.Pen, z: Vector2, k: float) -> void:
	var list := offers.filter(func(o): return o.id != Store.my_id)
	if list.is_empty():
		return
	var fs := P.fs(P.FS_S, k)
	var tags := []
	for o in list:
		var p: Dictionary = known.get(o.id, {})
		if p.is_empty():
			continue
		var done: bool = o.get("pick") != null
		var nm := Ink.name_of(p) + ("" if done else " 고민 중")
		var w := Ink.FONT.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		tags.append({"o": o, "p": p, "done": done, "name": nm, "w": w + 36.0 * k, "all": w + 36.0 * k + (58.0 * k if done else 0.0)})
	var spots := tag_spots(tags.map(func(t): return t.all), z.x, 34.0 * k, 14.0 * k)
	for i in tags.size():
		var o: Dictionary = tags[i].o
		var x: float = spots[i].x
		var y: float = z.y - 26.0 * k - (spots[-1].y - spots[i].y) * fs * 2.1
		var r := Rect2(x, y - fs * 0.95, tags[i].w, fs * 1.6)
		pen.box(Rect2(r.position + Vector2(3, 4) * k, r.size), P.INK)
		pen.box(r, P.PAPER)
		pen.box(Rect2(r.position, Vector2(14.0 * k, r.size.y)), Ink.color_of(tags[i].p))
		pen.frame(r, P.INK, 3.0 * k)
		pen.say(Ink.FONT, tags[i].name, Vector2(x + 22.0 * k, y + fs * 0.22), fs, P.INK)
		if tags[i].done:
			Ink.sticker(fuse, Vector2(r.end.x + 28.0 * k, y - 6.0 * k), 38.0 * k, str(o.cards[int(o.pick)]), int(o.lv[int(o.pick)]), -1, i, pen)


# 딱지 자리: 폭이 widths 인 것을 왼쪽부터 놓고 화면을 넘으면 다음 줄로 (x = 왼쪽 끝, y = 몇째 줄 — 마지막 줄이 맨 아래)
static func tag_spots(widths: Array, view_w: float, margin: float, gap: float) -> Array:
	var out := []
	var x := margin
	var line := 0
	for w in widths:
		if x > margin and x + float(w) > view_w - margin:
			x = margin
			line += 1
		out.append(Vector2(x, line))
		x += float(w) + gap
	return out


func _exit_tree() -> void:
	_clear()


func _process(dt: float) -> void:
	if win.visible:
		win_t = now_ms() - win_at
		win.queue_redraw()
	if not page.visible:
		return
	fuse.queue_redraw()
	for c in cells:
		if c.body != null and c.body.get_parent() == null:
			c.root.add_child(c.body)
			c.root.move_child(c.body, 0)
			break
	for c in cells:
		c.pick_t += dt
		var i: int = c.pick if c.pick >= 0 else c.hover
		var z: Vector2 = c.root.size
		if i >= 0:
			var u := mini_card(c, i)
			c.hand.to = u.at + Vector2(u.size.x * (0.3 if c.pick >= 0 else 0.05), u.size.y * 0.3)
		else:
			c.hand.to = Vector2(z.x * 0.72 + sin(now_ms() * 0.0013 + c.seed) * z.x * 0.1, z.y * 0.86)
		c.hand.step(dt)
	if cells.is_empty():
		return
	hands.queue_redraw()
	var fk := _front_key()
	if fk != front.get_meta("key", []):
		front.set_meta("key", fk)
		front.queue_redraw()


func _input(e: InputEvent) -> void:
	if stage != "pick" or faces.is_empty() or not (e is InputEventKey) or not e.pressed or e.echo:
		return
	var i := U.pick_key(e)
	if i >= 0:
		if is_inside_tree():
			get_viewport().set_input_as_handled()
		choose(i)


# 고르기 쪽이 화면을 덮고 있나 (ui.gd 가 게임 입력을 막음)
func blocking() -> bool:
	return stage in ["pick", "reveal"]


# 확인용 사진 (자동 조종): i 번째 카드를 가리킴
func fake_hover(i: int) -> void:
	_point(i)
