# 매치 화면이 같이 쓰는 만화 부품: 카드를 단 살아 있는 몸 (LiveBody) · 카드 한 장 (Card) · 손가락 커서 (Hand).
# 수치는 match_config.gd, 색·글자 크기는 paper_config.gd. 카드 이름·설명은 서버 표 그대로 (core/cards.gd)
extends "res://ui/comic_ink.gd"

const Ink := preload("res://ui/comic_ink.gd") # 안쪽 클래스는 바깥 함수를 못 불러서 이름으로
const S := preload("res://ui/ui_style.gd")
const Hats := preload("res://chars/hats.gd")


# ---------- 카드를 단 살아 있는 몸 ----------
# 투명 무대에 몸 하나. act = 되풀이하는 짓 (match_config CARD.act · "idle"·"win"). 보일 때만 그림, hot 이면 매 프레임 아니면 LIVE_HZ
class LiveBody extends TextureRect:
	const NO_ID := 1000000 # 판의 누구도 아닌 id (봇 id 는 음수라 −1 은 봇일 수 있음)
	var vp: SubViewport
	var cam: Camera3D
	var body = null
	var ghost = null # 메아리: 한 박자 늦은 먹 그림자
	var char_id := ""
	var color := Color.RED
	var cards: Array = []
	var act := "idle"
	var every := 1.5
	var cam_set := [0.5, 1.0, 40.0] # 보는 높이 (키 배) · 거리 배 · 도는 각
	var foot := Vector2.ZERO # 발밑 자리 (부모 좌표) — 그림은 여기서 위로 LIVE_ROOM 만큼 넉넉히
	var spin := 0.0 # 천천히 좌우로 (라디안)
	var hot := false
	var t := 0.0
	var _acc := 1.0
	var _x := 0.0
	var _hit_i := 0
	var _beat := -1
	var _now := 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		stretch_mode = TextureRect.STRETCH_SCALE

	func setup(ch: String, col: Color, cards_: Array, act_: String, every_: float, cam_: Array) -> LiveBody:
		char_id = ch
		color = col
		cards = cards_
		act = act_
		every = every_
		cam_set = cam_
		return self

	# 몸이 px 높이 칸에 서게 놓음: foot_ = 발밑 가운데
	func place(foot_: Vector2, px: float) -> LiveBody:
		foot = foot_
		size = Vector2.ONE * px * M.LIVE_ROOM
		position = foot - Vector2(size.x * 0.5, size.y)
		return self

	func _ready() -> void:
		if DisplayServer.get_name() == "headless" or not ResourceLoader.exists(Portrait.CHARS_PATH):
			return
		vp = Portrait.stage_view(8)
		add_child(vp)
		texture = vp.get_texture()
		var Chars = load(Portrait.CHARS_PATH)
		body = Portrait.still_body(Chars, char_id, color)
		vp.add_child(body)
		if act == "twice":
			ghost = Portrait.still_body(Chars, char_id, color)
			ghost.silhouette(true)
			vp.add_child(ghost)
			ghost.position = Vector3(-0.55, 0, -0.3)
		for i in 24: # 쉬는 자세부터
			_step(0.016)
		cam = Camera3D.new()
		cam.fov = Portrait.FOV
		cam.near = 0.05
		cam.far = 60.0
		vp.add_child(cam)
		_aim()
		cam.current = true

	func _aim() -> void:
		var h: float = C.PLAYER_HEIGHT * C.FIGURE_SCALE
		var half := h * 0.62 * float(cam_set[1])
		var a := deg_to_rad(-float(cam_set[2])) + sin(t * 0.7) * spin
		var at := Vector3(0, h * float(cam_set[0]) + half * (M.LIVE_ROOM - 1.0), 0)
		half *= M.LIVE_ROOM
		cam.look_at_from_position(at + Vector3(cos(a), 0.12, -sin(a)) * half / tan(deg_to_rad(Portrait.FOV / 2.0)), at, Vector3.UP)

	func _process(dt: float) -> void:
		if body == null or not is_visible_in_tree():
			return
		_acc += minf(dt, 0.1)
		if not hot and _acc < 1.0 / M.LIVE_HZ:
			return
		var px := get_viewport().get_final_transform().get_scale().x * scale.x
		var want := Vector2i(maxi(8, roundi(size.x * px)), maxi(8, roundi(size.y * px)))
		if vp.size != want:
			vp.size = want
		_step(_acc)
		_acc = 0.0
		_aim()
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE

	# 한 걸음: 짓마다 몸에 줄 가짜 스냅샷 (달리기는 자리만 앞으로, 뛰기는 높이)
	func _step(dt: float) -> void:
		t += dt
		_now += dt * 1000.0
		var p := {"id": NO_ID, "alive": true, "x": 0.0, "y": 0.0, "z": 0.0, "yaw": 0.0, "cards": cards, "noIdle": true}
		var u := fposmod(t, every) / every
		var beat := int(floor(t / every))
		var z := 0.0
		match act:
			"run", "dash", "slow":
				_x += dt * ({"run": 5.6, "dash": 7.5, "slow": 1.7}[act] as float) * (1.0 if act != "dash" or u < 0.55 else 0.25)
				p.x = _x
			"jump":
				z = 0.95 * sin(PI * minf(1.0, u / 0.8)) if u < 0.8 else 0.0
			"bonk":
				z = 0.16 * absf(sin(PI * u * 5.0)) if u < 0.4 else 0.0
				body.face("hit" if u < 0.55 else "win")
			"wave":
				p.emote = 0
			"taunt":
				p.emote = C.EMOTE_CHAR if beat % 2 == 0 else -1
			"win":
				body.vic_t = maxf(body.vic_t, 0.0)
				p.emote = 1
			"balloons":
				p.bal = 3
		if act == "punch" or act == "twice" or act == "pull":
			_swing(body, 0.0)
			if ghost != null:
				_swing(ghost, 0.32)
		p.z = z
		body.position.y = z
		body.pose(p, _now)
		if ghost != null:
			ghost.pose(p, _now)

	# 주먹질: every 마다 한 번, 준비 0.12초 → 타격
	func _swing(b, late: float) -> void:
		var tt := t - late
		if tt < 0.0:
			return
		var beat := int(floor(tt / every))
		var u := fposmod(tt, every)
		var mt := "sw"
		var now: float = b.Motion_.now_ms() / 1000.0
		if int(b.get_meta(mt, -1)) != beat:
			b.set_meta(mt, beat)
			var list: Array = M.PUNCH.get(char_id, ["punch"])
			b.act = b._new_act(str(list[beat % list.size()]), now, 0.14, null, 0.4)
		if b.act != null and b.act.struck == null and u >= 0.14:
			b.act.struck = now


# ---------- 카드 한 장 ----------
class Card extends Control:
	signal chosen(i: int)
	signal pointed(i: int, on: bool)

	var idx := 0
	var id := "fist"
	var lv := 1
	var k := 1.0 # 화면 배율
	var live: LiveBody = null
	var over := Control.new() # 몸 위에 그리는 것 (이름 띠·설명·번호)
	var hover := 0.0 # 0~1 (부드럽게)
	var want_hover := false
	var clickable := true
	var stamp := -1.0 # 도장 진행 (−1 없음, 0→1 내리찍는 중, 1 찍힘)
	var crumple := 0.0 # 0 멀쩡 → 1 구겨진 뭉치
	var home := Vector2.ZERO # 꽂힌 자리 (가운데)
	var tilt := 0.0
	var box: StyleBox
	var tw: Tween

	func setup(i: int, card: String, level: int, scale_k: float, who: Dictionary = {}) -> Card:
		idx = i
		id = card
		lv = level
		k = scale_k
		size = Vector2(M.FACE.w, M.FACE.h) * k
		pivot_offset = size * 0.5
		box = S.paper("pane", 40 + i * 7, [P.BIG[0] * k, P.BIG[1] * k])
		mouse_entered.connect(func(): pointed.emit(idx, true))
		mouse_exited.connect(func(): pointed.emit(idx, false))
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		if not who.is_empty():
			var c: Dictionary = M.CARD.get(id, M.CARD.fist)
			var own: Array = []
			for x in who.get("cards", []):
				if str(x[0]) != id:
					own.append(x)
			live = LiveBody.new().setup(Hats.look(str(who.get("char", P.CHAR_FALLBACK)), who.get("hat")), Ink.color_of(who), own + [[id, lv, -1]], str(c.act), float(c.every), c.cam)
			var a := art()
			live.place(Vector2(a.position.x + a.size.x * 0.44, a.end.y + 4.0 * k), a.size.x * 1.02) # 나무에는 fly_in 이 넣음 (몸 세 개를 한 프레임에 안 만들게)
		over.mouse_filter = Control.MOUSE_FILTER_IGNORE
		over.size = size
		over.draw.connect(_draw_over)
		add_child(over)
		return self

	func art() -> Rect2:
		var m := 14.0 * k
		return Rect2(m, m, size.x - m * 2.0, M.FACE.art * k - m)

	func _gui_input(e: InputEvent) -> void:
		if clickable and e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			accept_event()
			chosen.emit(idx)

	func _process(dt: float) -> void:
		var h := move_toward(hover, 1.0 if want_hover and clickable and crumple <= 0.0 else 0.0, dt * 9.0)
		if h != hover:
			hover = h
			if live != null:
				live.hot = hover > 0.0
			box.fill = P.PAPER.lerp(P.MINE, hover)
			queue_redraw()
		if tw == null or not tw.is_running():
			var e := hover * hover * (3.0 - 2.0 * hover)
			scale = Vector2.ONE * lerpf(1.0, M.FACE.hover, e)
			rotation = lerpf(tilt, tilt * 0.25, e)
			position = home - size * 0.5 - Vector2(0, M.FACE.hover_up * k * e)

	# 날아와 꽂힘 (아래에서, 차례대로)
	func fly_in(from: Vector2, delay: float) -> void:
		if not is_inside_tree():
			return
		position = from - size * 0.5
		rotation = tilt * 5.0
		tw = create_tween()
		tw.tween_interval(delay)
		tw.tween_callback(func():
			if live != null and live.get_parent() == null:
				add_child(live)
				move_child(live, 0))
		tw.tween_property(self, "position", home - size * 0.5, M.FACE.in_ms / 1000.0).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(self, "rotation", tilt, M.FACE.in_ms / 1000.0).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	# 도장 '쾅'
	func slam() -> void:
		stamp = 0.0
		clickable = false
		if not is_inside_tree():
			return
		var s := create_tween()
		s.tween_method(func(v: float):
			stamp = v
			over.queue_redraw(), 0.0, 1.0, M.FACE.stamp_ms / 1000.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		s.tween_callback(func(): _thud())

	# 고른 카드는 가운데로
	func settle(to: Vector2) -> void:
		want_hover = false
		if not is_inside_tree():
			return
		var s := create_tween()
		s.tween_interval(0.25)
		s.tween_property(self, "home", to, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	# 구겨 버린 것을 되살림 (서버가 다른 카드를 골랐을 때)
	func revive() -> void:
		if tw != null:
			tw.kill()
		crumple = 0.0
		stamp = -1.0
		visible = true
		over.visible = true
		if live != null:
			live.visible = true
		queue_redraw()
		over.queue_redraw()

	func _thud() -> void:
		var s := create_tween()
		s.tween_property(self, "scale", Vector2(1.08, 0.94), 0.04)
		s.tween_property(self, "scale", Vector2.ONE, 0.12)

	# 구겨져 떨어짐
	func toss(side: float) -> void:
		clickable = false
		want_hover = false
		if not is_inside_tree():
			return
		if tw != null:
			tw.kill()
		tw = create_tween()
		tw.tween_method(func(v: float):
			crumple = v
			if live != null:
				live.visible = v < 0.3
			over.visible = v < 0.3
			queue_redraw(), 0.0, 1.0, M.FACE.crumple_ms / 1000.0)
		var y0 := position.y
		var x0 := position.x
		tw.tween_method(func(v: float):
			position = Vector2(x0 + side * 190.0 * k * v, y0 - 120.0 * k * v + 1100.0 * k * v * v)
			rotation = tilt + side * 5.0 * v, 0.0, 1.0, M.FACE.fall_ms / 1000.0)
		tw.tween_callback(func(): visible = false)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_PREDELETE and is_instance_valid(live) and live.get_parent() == null:
			live.free() # 아직 못 넣은 몸

	func _draw() -> void:
		if crumple > 0.0:
			_draw_ball()
			return
		var pen := Ink.Pen.new(self)
		box.put(get_canvas_item(), Rect2(Vector2.ZERO, size), pen)
		var c: Dictionary = M.CARD.get(id, M.CARD.fist)
		var a := art()
		var bg: Color = c.bg
		pen.box(a, bg)
		Ink.rays(self, a.get_center() + Vector2(0, a.size.y * 0.1), a.size.x * 0.3, a.size.x * 0.52, 16, bg.lerp(Color.WHITE, 0.32), 0.09, idx * 31, PackedVector2Array([a.position, Vector2(a.end.x, a.position.y), a.end, Vector2(a.position.x, a.end.y)]), pen)
		Box.dot_field(get_canvas_item(), Rect2(a.position + Vector2(5.0 * k, a.size.y * 0.5), Vector2(a.size.x - 13.0 * k, a.size.y * 0.5 - 4.0 * k)), bg.darkened(0.42), 9.0 * k, 0.6 * k, 4.4 * k, PackedVector2Array(), pen)
		pen.outline(PackedVector2Array([a.position, Vector2(a.end.x, a.position.y), a.end, Vector2(a.position.x, a.end.y)]), P.INK, 4.0 * k)
		pen.done()

	func _draw_over() -> void:
		var f := M.FACE
		var a := art()
		var c: Dictionary = M.CARD.get(id, M.CARD.fist)
		var at: Array = c.word_at # 소리 글자는 몸 앞에
		Ink.sfx(over, str(c.word), a.position + a.size * Vector2(at[0], at[1]), f.word_fs * k, P.PAPER if c.bg == P.YELLOW else P.YELLOW, at[2])
		# 이름 띠: 그림 아래 끝에 비뚤게 걸침
		var fs := roundi(f.name_fs * k)
		var nm := Ink.card_name(id)
		var z := FONT.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		var w := z.x + 34.0 * k
		var nb := S.paper("go" if lv >= 2 else "flat", 90 + idx, [P.MID[0] * k, P.SMALL[1] * k])
		over.draw_set_transform(Vector2(20.0 * k, f.name_y * k), -0.035)
		nb.draw(over.get_canvas_item(), Rect2(0, 0, w, 58.0 * k))
		over.draw_string(FONT, Vector2(17.0 * k, 43.0 * k), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, P.INK)
		over.draw_set_transform(Vector2.ZERO)
		if lv >= 2:
			Ink.sfx(over, "2단!", Vector2(size.x - 48.0 * k, (f.name_y + 40.0) * k), 34.0 * k, P.YELLOW, 0.14)
		var ds := P.fs(f.desc_fs, k)
		var y: float = f.desc_y * k + ds
		for line in Ink.wrap(BODY, Ink.card_desc(id, lv), ds, size.x - 40.0 * k):
			over.draw_string(BODY, Vector2(20.0 * k, y), line, HORIZONTAL_ALIGNMENT_LEFT, -1, ds, P.INK)
			y += ds * 1.32
		# 번호 (누르는 키): 왼쪽 위 먹 딱지
		if clickable or stamp >= 0.0:
			over.draw_set_transform(Vector2(20.0 * k, 20.0 * k), -0.1)
			var kr := Rect2(Vector2.ONE * f.key * k * -0.5, Vector2.ONE * f.key * k)
			over.draw_rect(kr, P.INK)
			var ks := roundi(f.key_fs * k)
			over.draw_string(FONT, Vector2(-ks * 0.3, ks * 0.36), str(idx + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, ks, P.PAPER)
			over.draw_set_transform(Vector2.ZERO)
		if stamp >= 0.0:
			Ink.pick_stamp(over, Vector2(size.x * 0.66, f.art * k * 0.56), f.stamp_px * k, lerpf(f.stamp_from, 1.0, stamp))

	# 구겨진 종이: 네모 둘레를 뭉치 둘레로 옮기고 접힌 금
	func _draw_ball() -> void:
		var c := size * 0.5
		var n := 22
		var pts := PackedVector2Array()
		var r: float = M.FACE.ball * k
		for i in n:
			var a := TAU * i / n
			var d := Vector2.from_angle(a)
			var edge := minf(size.x * 0.5 / maxf(absf(d.x), 1e-3), size.y * 0.5 / maxf(absf(d.y), 1e-3))
			pts.append(c + d * lerpf(edge, r * (0.78 + 0.44 * Box.rnd(i, idx + 3)), crumple))
		Box.poly(get_canvas_item(), pts, P.PAPER, P.INK, P.BIG[0] * k)
		for i in 7:
			var a: Vector2 = pts[(i * 5 + idx) % n]
			var b := c + (pts[(i * 3 + 7) % n] - c) * 0.35 * Box.rnd(i, 8)
			draw_line(a, b, P.INK_SOFT if i % 2 == 0 else P.INK, 2.5 * k * crumple, true)


# ---------- 손가락 커서 ----------
# 가리키는 손 (끝 = position, 칸 좌표). 소매가 그 사람 색. 그리기는 칸들의 손을 모아 한 번에 (round_page.gd _draw_hands)
class Hand extends RefCounted:
	var color := P.RED
	var px: float = M.HAND.px
	var position := Vector2.ZERO
	var to := Vector2.ZERO
	var press := 0.0 # 고르는 순간 콕

	func step(dt: float) -> void:
		position = position.lerp(to, 1.0 - exp(-M.HAND.ease * dt))
		press = move_toward(press, 0.0, dt * 4.0)

	func put(ci: CanvasItem, pen: Ink.Pen) -> void:
		Ink.draw_hand(ci, position + Vector2(0, -press * 10.0 + sin(Time.get_ticks_msec() * 0.005) * 2.0), px, color, pen)
