# 우승 표지 (docs/remake/design.md 4절): 매치가 끝나면 만화책 표지 한 장 — 제호, '제 N 권', 카드 물건을 다 단 큰 우승자, 웃긴 상 3줄, 한 매치 더·대기실로.
# 상은 매치 동안 받은 이벤트로만 셈 (awards_calc.gd match_*). ui.gd 가 refresh 를 부름. 수치 match_config.gd COVER
extends Control

const P := preload("res://ui/paper_config.gd")
const M := preload("res://ui/match_config.gd")
const S := preload("res://ui/ui_style.gd")
const Box := preload("res://ui/paper_box.gd")
const Ink := preload("res://ui/comic_ink.gd")
const Kit := preload("res://ui/paper_kit.gd")
const Cards := preload("res://ui/cards_ui.gd")
const Awards := preload("res://ui/awards_calc.gd")
const Look := preload("res://ui/look_page.gd")
const Hats := preload("res://chars/hats.gd")
const Prefs := preload("res://ui/ui_prefs.gd")
const Portrait := preload("res://ui/portrait.gd")

# 꾸미기 하나 받음 (1280×720 자리): 권수 딱지 아래 종이 한 장에 먹 실루엣 → 도장 '내 거!' 쾅과 함께 색
const GIFT := {"r": Rect2(1070, 152, 178, 196), "tilt": 0.05, "pic": 116.0, "tag": 16.0, "word": 26.0, "at": 1.15, "slam": [2.6, 0.12], "shake": [7.0, 0.22]}

# 우승자 몸: 판에서처럼 큰 주먹·뚜껑이 얼굴과 모자를 덮으므로 표지에서만 덜 키움
class Star extends Look.Model:
	func _step(dt: float) -> void:
		body.set_cards(cards)
		body.chand[0] = minf(body.chand[0], M.COVER.hand)
		body.cshield = minf(body.cshield, M.COVER.shield)
		super._step(dt)


static var volume := 0 # 이 창에서 본 표지 수 (제 N 권)

var send_room: Callable = func(m: Dictionary): Store.send_room(m) # 테스트가 바꿔 끼움
var tally := Awards.match_new()
var on := false
var closed := false # '대기실로' 를 누름 (이 표지가 끝날 때까지)
var sheet: Control
var logo: Kit.Logo
var body: Look.Model
var gift := [] # 이번 매치에서 받은 것 [종류, id]
var gift_box: Control
var gift_t := 0.0
var more: Button
var out: Button
var wait: Label
var lines: Array = []
var info := {}
var built := ""
var since := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	sheet = Control.new()
	sheet.mouse_filter = Control.MOUSE_FILTER_STOP
	sheet.draw.connect(_draw_sheet)
	add_child(sheet)
	Store.game_event.connect(func(e): Awards.match_add(tally, e, float(Store.state.get("time", 0.0))))


# 표지를 보일 때마다 (새 스냅샷·화면 크기)
func refresh(st: Dictionary, vp: Vector2) -> void:
	var m: Dictionary = st.get("match") if st.get("match") is Dictionary else {}
	if not on:
		on = true
		volume += 1
		since = float(Time.get_ticks_msec())
		built = ""
		_read(st, m)
		View.sound_cue.emit("cover", {})
		visible = true
		position.x = vp.x + 40.0
		create_tween().tween_property(self, "position:x", 0.0, M.COVER.in_ms / 1000.0).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var host: bool = st.get("hostId") == Store.my_id
	var key := str([vp, host, volume])
	if key != built:
		built = key
		_build(vp, host)


func leave() -> void:
	if not on and not visible:
		return
	on = false
	visible = false
	closed = false
	built = ""
	for c in sheet.get_children():
		c.queue_free()
	body = null


func _read(st: Dictionary, m: Dictionary) -> void:
	var ps: Array = st.get("players", [])
	var wid = m.get("winner")
	var team = m.get("winnerTeam")
	var who := {}
	for p in ps:
		if p.id == wid or wid == null and team != null and p.get("team") == team and int(p.get("wins", 0)) >= int(who.get("wins", -1)):
			who = p
	info = {"who": who, "team": team, "goal": int(m.get("goal", 5)), "name": ("빨강 팀" if team == "red" else "파랑 팀") if team != null else Ink.name_of(who) if not who.is_empty() else "매치", "col": (P.RED if team == "red" else P.BLUE) if team != null else Ink.color_of(who) if not who.is_empty() else P.ORANGE}
	var names := {}
	for p in ps:
		names[p.id] = Ink.name_of(p)
	lines = Awards.match_lines(tally, names, wid)
	_receive(st, m, names)


# 꾸미기 하나 받기: 매치마다 한 번 (표지에서 새로고침해도 두 번 안 줌)
func _receive(st: Dictionary, m: Dictionary, names: Dictionary) -> void:
	gift = []
	gift_t = 0.0
	if not Awards.gift_due(st, Store.my_id):
		return
	var key := "%s %s %s" % [Store.room.get("code", ""), st.get("round", {}).get("n", 0), str(m.get("winner"))]
	if str(Prefs.get_value("lookFrom", "")) == key:
		return
	Prefs.set_value("lookFrom", key)
	gift = Hats.gift(Awards.match_mine(tally, names, Store.my_id), Prefs.owned("hat"), Prefs.owned("pose"))
	if gift.is_empty():
		return
	Prefs.add_look(gift[0], gift[1])
	Prefs.set_value("lookNew", true)
	send_room.call(Prefs.look_msg()) # 처음 받은 것은 바로 쓰고 나옴


func _build(vp: Vector2, host: bool) -> void:
	for c in sheet.get_children():
		c.queue_free()
	size = vp
	sheet.size = vp
	var k := P.fit(vp)
	var off := Vector2((vp.x - 1280.0 * k) * 0.5, (vp.y - 720.0 * k) * 0.5)
	body = null
	var who: Dictionary = info.who
	if not who.is_empty():
		var r: Rect2 = M.COVER.body
		body = Star.new().dress(str(who.get("char", P.CHAR_FALLBACK)), who.get("hat"), Ink.color_of(who), cards_of(who.get("cards", []), str(who.get("hat", ""))), body_cam(who.get("cards", []), str(who.get("char", "")), str(who.get("pose", ""))))
		body.pose = str(who.get("pose", ""))
		body.win = INF
		body.hot = true
		body.spin = M.COVER.spin
		body.place(off + Vector2(r.get_center().x * k, r.end.y * k + 14.0 * k), r.size.y * k * tall_fit(str(who.get("char", "")), str(who.get("hat", "")), who.get("cards", [])))
		sheet.add_child(body)
	var front := Control.new()
	front.mouse_filter = Control.MOUSE_FILTER_IGNORE
	front.size = vp
	front.draw.connect(_draw_front.bind(front, k, off))
	sheet.add_child(front)
	gift_box = null
	if not gift.is_empty():
		var g: Rect2 = GIFT.r
		gift_box = Control.new()
		gift_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		gift_box.size = g.size * k
		gift_box.position = Vector2(vp.x - (1280.0 - g.position.x) * k, g.position.y * k)
		gift_box.rotation = GIFT.tilt
		gift_box.draw.connect(_draw_gift.bind(gift_box, k))
		sheet.add_child(gift_box)
	logo = Kit.Logo.new()
	logo.fs = 104.0 * k
	logo.position = off + Vector2(34, 18) * k
	sheet.add_child(logo)
	if host:
		more = S.button("한 번 더!", _again, "go", P.fs(P.FS_L, k))
		sheet.add_child(more)
		more.reset_size()
		more.position = vp - Vector2(34, 30) * k - more.size
		more.rotation = -0.02
	out = S.button("대기실로", func(): closed = true, "ghost", P.fs(P.FS_S, k))
	sheet.add_child(out)
	out.reset_size()
	out.position = Vector2(vp.x - 40.0 * k - out.size.x, (more.position.y if host else vp.y - 18.0 * k) - out.size.y - 14.0 * k)


# 콩알 카드로 작아진 우승자도 표지에선 크게: 몸이 준 만큼 카메라를 당김 [보는 높이, 거리 배, 도는 각]
static func body_cam(cards: Array, ch := "", pose := "") -> Array:
	var Props = load("res://chars/card_props.gd")
	var o: Dictionary = Props.shape(Props.levels(cards))
	var s := minf(1.0, float(o.body) * lerpf(1.0, float(o.head), M.COVER.head)) # 머리는 덜 줄어듦
	var turn: Dictionary = M.COVER_TURN.get(ch, {})
	return [0.52 * s, s, float(turn.get(pose, turn.get("", 24.0)))]


# 키를 키우는 것 (모자·냄비·스프링 신발·치켜든 자석) 이 화면 위로 안 잘리게 몸을 줄이는 배율. 단 것이 없으면 1
static func tall_fit(ch: String, hat: String, cards: Array) -> float:
	var T: Dictionary = M.COVER_TALL.get(ch, M.COVER_TALL[P.CHAR_FALLBACK])
	var on := cards_of(cards, hat)
	var lv := {}
	for c in on:
		lv[str(c[0])] = clampi(int(c[1]), 1, 2) - 1
	var tall := float(T.get(hat, 0)) if Hats.has(hat) else 0.0
	if lv.has("bean"):
		tall *= M.COVER_FIT.bean[lv.bean]
	for id in lv:
		tall = maxf(tall, T.get(id, 0))
	if lv.has("spring"):
		tall = maxf(tall, T[""]) + M.COVER_FIT.spring[lv.spring]
	return minf(1.0, M.COVER_FIT.top / maxf(tall, 1.0))


# 표지에서 몸에 다는 카드: 물건이 너무 많으면 한 덩어리로 뭉쳐서 얼굴·모자·팔이 안 읽힘 → COVER_ORDER 앞의 것 COVER.props 개만
static func cards_of(cards: Array, hat := "") -> Array:
	cards = cards.filter(func(c): return not M.COVER_HIDE.has(str(c[0])) and not (str(c[0]) == "pot" and Hats.has(hat))) # 고른 모자를 자랑하는 자리: 냄비로 안 덮음
	var things := cards.filter(func(c): return M.COVER_ORDER.has(str(c[0])))
	things.sort_custom(func(a, b): return M.COVER_ORDER.find(str(a[0])) < M.COVER_ORDER.find(str(b[0])))
	return cards.filter(func(c): return not things.has(c)) + things.slice(0, M.COVER.props)


func _draw_sheet() -> void:
	var z := sheet.size
	var k := P.fit(z)
	var c: Color = info.get("col", P.ORANGE)
	var base := c.lerp(P.YELLOW, 0.2) if c.get_luminance() < 0.75 else P.ORANGE
	sheet.draw_rect(Rect2(-40, 0, z.x + 80, z.y), base)
	sheet.draw_rect(Rect2(-46, -6, z.x + 92, z.y + 12), P.INK, false, 12.0)
	var off := Vector2((z.x - 1280.0 * k) * 0.5, (z.y - 720.0 * k) * 0.5)
	var at := Vector2(off.x + M.COVER.body.get_center().x * k, z.y * 0.56)
	Ink.rays(sheet, at, z.y * 0.1, z.x, 26, base.lerp(P.PAPER, 0.5), 0.075, volume, PackedVector2Array([Vector2(-40, 0), Vector2(z.x + 40, 0), Vector2(z.x + 40, z.y), Vector2(-40, z.y)]))
	Box.dot_field(sheet.get_canvas_item(), Rect2(0, z.y * 0.42, z.x, z.y * 0.58), base.darkened(0.42), 14.0 * k, 0.4, 6.4 * k)
	# 우승자 뒤 삐죽 말풍선
	var pts := PackedVector2Array()
	for i in 34:
		pts.append(at + Vector2.from_angle(TAU * i / 34.0) * Vector2(1.12, 0.94) * (330.0 if i % 2 == 0 else 262.0) * k * (0.92 + 0.16 * Box.rnd(i, volume + 2)))
	var sh := PackedVector2Array()
	for p in pts:
		sh.append(p + Vector2(9, 11) * k)
	sheet.draw_colored_polygon(sh, P.INK)
	Box.poly(sheet.get_canvas_item(), pts, P.YELLOW, P.INK, 7.0 * k)


func _draw_front(n: Control, k: float, off: Vector2) -> void:
	var z := n.size
	# 권수 딱지: 제호 오른쪽
	var fs := roundi(30.0 * k)
	n.draw_set_transform(Vector2(z.x - 176.0 * k, 34.0 * k), 0.06)
	n.draw_rect(Rect2(Vector2(5, 6) * k, Vector2(140, 92) * k), P.INK)
	n.draw_rect(Rect2(Vector2.ZERO, Vector2(140, 92) * k), P.PAPER)
	n.draw_rect(Rect2(Vector2.ZERO, Vector2(140, 92) * k), P.INK, false, 4.5 * k)
	n.draw_string(Ink.FONT, Vector2(0, 42.0 * k), "제 %d 권" % volume, HORIZONTAL_ALIGNMENT_CENTER, 140.0 * k, fs, P.INK)
	n.draw_string(Ink.FONT, Vector2(0, 76.0 * k), "%d승!" % int(info.goal), HORIZONTAL_ALIGNMENT_CENTER, 140.0 * k, roundi(21.0 * k), P.RED)
	n.draw_set_transform(Vector2.ZERO)
	# 큰 제목
	var name_w: float = 640.0 * k
	var t1 := str(info.name)
	var f1: float = M.COVER.title * k
	var w1 := Ink.FONT.get_string_size(t1, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(f1)).x
	if w1 > name_w:
		f1 *= name_w / w1
		w1 = name_w
	var y := z.y - 172.0 * k
	Ink.shout(n, t1, Vector2(off.x + 44.0 * k + w1 * 0.5, y), f1, P.PAPER, -0.05)
	var f2: float = M.COVER.title * 1.22 * k
	var t2 := "우승!" if not info.who.is_empty() or info.get("team") != null else "끝!"
	var w2 := Ink.FONT.get_string_size(t2, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(f2)).x
	Ink.shout(n, t2, Vector2(off.x + 72.0 * k + w2 * 0.5, y + 104.0 * k), f2, P.RED, -0.05)
	# 웃긴 상: 표지 문구처럼 크기가 다른 띠
	var yy := 196.0 * k
	for i in lines.size():
		var af := roundi(float(M.COVER.award[mini(i, 2)]) * k)
		var text := str(lines[i])
		var aw := Ink.FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, af).x
		var r := Rect2(0, 0, aw + 26.0 * k, af * 1.7)
		n.draw_set_transform(Vector2(off.x + [36.0, 58.0, 40.0][i % 3] * k, yy), [-0.045, 0.02, -0.02][i % 3])
		n.draw_rect(Rect2(Vector2(4, 5) * k, r.size), P.INK)
		n.draw_rect(r, [P.PAPER, P.INK, P.MINE][i % 3])
		n.draw_rect(r, P.INK, false, 3.5 * k)
		n.draw_string(Ink.FONT, Vector2(13.0 * k, af * 1.2), text, HORIZONTAL_ALIGNMENT_LEFT, -1, af, P.PAPER if i % 3 == 1 else P.INK)
		yy += af * 1.7 + 17.0 * k
	n.draw_set_transform(Vector2.ZERO)


# 받은 것: 도장이 찍히기 전엔 먹 실루엣, 쾅 하면 색
func _draw_gift(n: Control, k: float) -> void:
	var pen := Ink.Pen.new(n)
	var z := n.size
	var done: float = gift_t - GIFT.at
	(S.paper("pane", 71, P.MID) as Box).put(RID(), Rect2(Vector2.ZERO, z), pen)
	var px: float = GIFT.pic * k
	var tex: Texture2D = Portrait.hat_tex(gift[1], int(GIFT.pic)) if gift[0] == "hat" else Portrait.pose_tex(gift[1], str(Store.me().get("char", P.CHAR_FALLBACK)), Ink.color_of(Store.me()), int(GIFT.pic))
	if tex != null:
		pen.picture(tex, Rect2((z.x - px) * 0.5, 40.0 * k, px, px), Color.WHITE if done >= 0.0 else P.INK)
	pen.say(Ink.FONT, "새로 얻음", Vector2(GIFT.tag * k, 30.0 * k), P.fs(P.FS_S, k), P.RED) # 왼쪽: 오른쪽 위는 도장 자리
	var title: String = Hats.name_of(gift[0], gift[1]) if done >= 0.0 else "?"
	var fs := P.fs(P.FS_M, k)
	pen.say(Ink.FONT, title, Vector2((z.x - Ink.FONT.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x) * 0.5, 182.0 * k), fs, P.INK)
	if done >= 0.0:
		Ink.word_stamp(pen, "내 거!", Vector2(z.x - 14.0 * k, 24.0 * k), roundi(GIFT.word * k), lerpf(GIFT.slam[0], 1.0, clampf(done / GIFT.slam[1], 0.0, 1.0)))
	pen.done()


func _process(dt: float) -> void:
	if not on or gift_box == null or not visible:
		return
	var was := gift_t - float(GIFT.at)
	gift_t += dt
	var now := gift_t - float(GIFT.at)
	var end: float = GIFT.slam[1] + GIFT.shake[1]
	if was < 0.0 or was < end: # 찍힌 뒤엔 가만히
		gift_box.queue_redraw()
	if was < 0.0 and now >= 0.0:
		View.sound_cue.emit("stamp", {})
	var s := now - float(GIFT.slam[1]) # 찍히는 순간 쪽이 덜컹
	sheet.position = Vector2(0, float(GIFT.shake[0]) * (1.0 - s / GIFT.shake[1]) * cos(s * 70.0)) if s >= 0.0 and s < GIFT.shake[1] else Vector2.ZERO


func _again() -> void:
	if float(Time.get_ticks_msec()) - since > M.COVER.lock_ms: # 뜨자마자 눌린 것은 넘김
		Store.send_room({"type": "start"})


func blocking() -> bool:
	return on and not closed
