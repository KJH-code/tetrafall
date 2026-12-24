# 꾸미기 종이 (K1, docs/remake/design-2.md '꾸미기'): 대기실 위에 덮는 넓은 종이 한 장 — 왼쪽 큰 내 몸 (쓴 모자로 폴짝), 오른쪽 도장판 (모자 10 · 승리 자세 4).
# 받은 것은 물건 그림 + 이름, 누르면 '씀' 도장. 안 받은 것은 먹 실루엣 + 받는 법 한 줄. 고르면 곧바로 기억하고 (ui_prefs) 서버에 보냄 (setLook).
# 대기실 (lobby.gd) 이 자기 칸보다 넓은 종이라 따로 된 CanvasLayer 에 얹음. 자리 수치는 아래 표 (1280×720 기준 × 배율)
extends Control

const P := preload("res://ui/paper_config.gd")
const S := preload("res://ui/ui_style.gd")
const Ink := preload("res://ui/comic_ink.gd")
const Box := preload("res://ui/paper_box.gd")
const Cards := preload("res://ui/cards_ui.gd")
const Hats := preload("res://chars/hats.gd")
const Prefs := preload("res://ui/ui_prefs.gd")
const Portrait := preload("res://ui/portrait.gd")

# 종이는 대기실 쪽의 왼쪽 위에서 (음수 = 대기실보다 왼쪽으로 나감), 나머지는 종이 안 자리
const PAGE := Rect2(-352, 76, 892, 500)
const TITLE := Vector2(30, 20)
const COUNT := Vector2(30, 66) # '모은 것 3 / 13'
const BODY := Rect2(16, 96, 282, 384) # 몸 자리 (발밑 = 아래 가운데)
const BODY_H := 256.0 # 몸이 서는 높이 (위로 모자 자리를 남김)
const HATS_AT := Rect2(312, 22, 560, 304) # 모자 다섯 칸 두 줄
const POSES_AT := Rect2(312, 338, 560, 142)
const GAP := 9.0
const PIC := {"hat": 84.0, "pose": 96.0} # 그림 크기 · 받은 것은 이름이 한 줄이라 PIC_OWN 배
const PIC_OWN := 1.2
const FS_NAME := 15
const STAMP_PX := 46.0 # '씀' 도장
const CLOSE := Vector2(66, 30)
const ROOM := 1.5 # 그림 칸을 몸보다 이만큼 넉넉히 (긴 모자·폴짝·번쩍 든 트로피가 안 잘리게)
const HOP := [2, 0.42, 0.62] # 모자를 바꾸면 폴짝: 번 · 높이 (m) · 한 번 (초)
const WIN_S := 5.0 # 승리 자세를 고르면 이만큼 보여 줌
const SLAM := [2.2, 0.13] # 도장: 처음 크기 배 · 찍히는 시간 (초)


# 꾸민 몸 하나 (꾸미기 종이 · 우승 표지). win = 승리 자세를 되풀이, 아니면 서 있다가 hop() 하면 폴짝
class Model extends Cards.LiveBody:
	var pose := "" # 승리 자세 id
	var win := 0.0 # 남은 초 (INF = 계속)
	var hop_t := -1.0

	func dress(ch: String, hat, col: Color, cards_: Array, cam_: Array) -> Model:
		var c0: float = cam_[0]
		var c1: float = cam_[1]
		setup(Hats.look(ch, hat), col, cards_, "win", 3.0, [c0 + 0.62 * c1 * (ROOM - 1.0), c1 * ROOM, cam_[2]]) # 발밑은 그대로, 위로 모자·폴짝 자리
		return self

	func place(foot_: Vector2, px: float) -> Cards.LiveBody:
		return super.place(foot_, px * ROOM)

	func _step(dt: float) -> void:
		t += dt
		_now += dt * 1000.0
		win = maxf(0.0, win - dt)
		body.show_win = win > 0.0
		var z := 0.0
		if hop_t >= 0.0:
			hop_t += dt
			var u := hop_t / float(HOP[2])
			if u >= float(HOP[0]):
				hop_t = -1.0
			else:
				z = float(HOP[1]) * 4.0 * fposmod(u, 1.0) * (1.0 - fposmod(u, 1.0))
		body.position.y = z
		body.pose({"id": NO_ID, "alive": true, "x": 0.0, "y": 0.0, "z": z, "yaw": 0.0, "cards": cards, "noIdle": true, "pose": pose}, _now)


signal changed(msg: Dictionary) # 서버에 보낼 setLook

var ch := P.CHAR_FALLBACK
var col := Color.RED
var k := 1.0
var model: Model
var board: Control
var close_btn: Button
var all_stamp: Control
var cells: Array = [] # [{kind, id, r}]
var hover := -1
var slam := -1.0 # 막 찍은 도장 (초)
var slam_at := ["", ""]


func _init() -> void: # 나무에 넣기 전에 자리를 잡을 수 있게
	mouse_filter = Control.MOUSE_FILTER_STOP
	board = Control.new()
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	board.draw.connect(_draw_board)
	add_child(board)
	all_stamp = S.stamp("수집 완료")
	add_child(all_stamp)
	close_btn = S.button("닫기", func(): visible = false, "ghost", P.FS_S)
	add_child(close_btn)
	mouse_exited.connect(func(): _point(-1))


# 물건 그림이 다 그려지면 다시
func _watch_pictures() -> void:
	if Portrait.inst != null and not Portrait.inst.drawn.is_connected(_on_drawn):
		Portrait.inst.drawn.connect(_on_drawn)


func _on_drawn(key: String) -> void:
	if visible and (key.begins_with("hat:") or key.begins_with("pose:")):
		board.queue_redraw()


# 열기: 지금 캐릭터·색으로. 몸은 열 때마다 새로 (닫혀 있으면 아무것도 안 돎)
func open(ch_: String, col_: Color) -> void:
	visible = true
	_watch_pictures()
	ch = ch_
	col = col_
	_dress(true)
	refresh()


func close() -> void:
	visible = false
	if model != null:
		model.queue_free()
		model = null


# 대기실이 배율·자리를 알려 줌 (at = 대기실 쪽의 왼쪽 위)
func layout(at: Vector2, kk: float) -> void:
	k = kk
	position = (at + PAGE.position * k).round()
	size = PAGE.size * k
	board.size = size
	cells = []
	var hats: Array = Hats.HATS.keys()
	for i in hats.size():
		cells.append({"kind": "hat", "id": hats[i], "r": _slot(HATS_AT, 5, 2, i)})
	var poses: Array = Hats.POSES.keys()
	for i in poses.size():
		cells.append({"kind": "pose", "id": poses[i], "r": _slot(POSES_AT, 4, 1, i)})
	close_btn.add_theme_font_size_override("font_size", P.fs(P.FS_S, k))
	S.pad(close_btn, 4, 2)
	close_btn.size = CLOSE * k
	close_btn.position = Vector2(BODY.end.x * k - close_btn.size.x, TITLE.y * k)
	all_stamp.fs = P.fs(P.FS_L, k)
	all_stamp.position = Vector2(BODY.position.x + 20.0, BODY.position.y + 6.0) * k
	_place()
	refresh()


func _slot(r: Rect2, nx: int, ny: int, i: int) -> Rect2:
	var z := (r.size - Vector2(nx - 1, ny - 1) * GAP) / Vector2(nx, ny)
	return Rect2((r.position + Vector2(i % nx, i / nx) * (z + Vector2.ONE * GAP)) * k, z * k)


func _place() -> void:
	if model != null:
		model.place(Vector2(BODY.get_center().x, BODY.end.y) * k, BODY_H * k)


func _dress(hop: bool) -> void:
	if model != null:
		model.queue_free()
	model = Model.new().dress(ch, Prefs.worn("hat"), col, [], [0.5, 1.0, 26.0])
	model.pose = Prefs.worn("pose")
	model.hot = true
	model.spin = 0.3
	if hop:
		model.hop_t = 0.0
	add_child(model)
	_place()


func refresh() -> void:
	all_stamp.visible = Hats.next_of(Prefs.owned("hat"), Prefs.owned("pose")).is_empty()
	board.queue_redraw()


func has(c: Dictionary) -> bool:
	return c.id == "" or Prefs.owned(c.kind).has(c.id)


# 칸 누름: 받은 모자는 쓰기/벗기, 받은 자세는 고르고 한 번 보여 줌. 안 받은 것은 아무 일도 없음
func press(i: int) -> void:
	var c: Dictionary = cells[i]
	if not has(c):
		return
	var on: bool = Prefs.worn(c.kind) == c.id
	Prefs.set_value(c.kind, "" if on and c.kind == "hat" else c.id)
	if c.kind == "hat":
		_dress(true)
	elif model != null:
		model.pose = c.id
		model.win = WIN_S
		model.t = 0.0
	if not on or c.kind == "pose":
		slam = 0.0
		slam_at = [c.kind, c.id]
		View.sound_cue.emit("stamp", {})
	else:
		View.sound_cue.emit("paper", {})
	board.queue_redraw()
	changed.emit(Prefs.look_msg())


func cell_at(p: Vector2) -> int:
	for i in cells.size():
		if (cells[i].r as Rect2).has_point(p):
			return i
	return -1


func _point(i: int) -> void:
	if i != hover:
		hover = i
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if i >= 0 and has(cells[i]) else Control.CURSOR_ARROW
		board.queue_redraw()


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		_point(cell_at(e.position))
	elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		var i := cell_at(e.position)
		if i >= 0:
			press(i)


func _process(dt: float) -> void:
	if slam >= 0.0:
		slam += dt
		if slam > float(SLAM[1]):
			slam = -1.0
		board.queue_redraw()


# ---------- 그리기 ----------
func _draw_board() -> void:
	var pen := Ink.Pen.new(board)
	var page: Box = S.paper("pane", 47, P.BIG)
	page.put(RID(), Rect2(Vector2.ZERO, size), pen)
	# 몸 뒤: 망점 바닥 + 발밑 그림자
	var foot := Vector2(BODY.get_center().x, BODY.end.y - 12.0) * k
	Box.dot_field(RID(), Rect2(Vector2(BODY.position.x + 10.0, BODY.position.y + BODY.size.y * 0.45) * k, Vector2(BODY.size.x - 26.0, BODY.size.y * 0.55) * k), P.ORANGE.lerp(P.PAPER, 0.35), P.DOTS[0] * 1.6 * k, 0.4, P.DOTS[2] * 1.5 * k, PackedVector2Array(), pen)
	var oval := PackedVector2Array()
	for i in 20:
		oval.append(foot + Vector2.from_angle(TAU * i / 20.0) * Vector2(92, 17) * k)
	pen.fill(oval, P.INK)
	pen.say(Ink.FONT, "꾸미기", TITLE * k + Vector2(0, P.fs(P.FS_XL, k) * 0.86), P.fs(P.FS_XL, k), P.INK)
	var hats := Prefs.owned("hat")
	var poses := Prefs.owned("pose")
	pen.say(Ink.FONT, "모은 것 %d / %d" % [hats.size() + poses.size(), Hats.HATS.size() + Hats.POSES.size() - 1], COUNT * k + Vector2(0, P.fs(P.FS_S, k) * 0.86), P.fs(P.FS_S, k), P.RED)
	for i in cells.size():
		_draw_cell(pen, i, hats, poses)
	pen.done()


func _draw_cell(pen: Ink.Pen, i: int, hats: Array, poses: Array) -> void:
	var c: Dictionary = cells[i]
	var r: Rect2 = c.r
	var own := has(c)
	var on: bool = own and Prefs.worn(c.kind) == c.id
	var b: Box = S.paper("mine" if on else "pane" if own else "off", 60 + i, P.SMALL)
	if own and i == hover and not on:
		b.fill = P.HOVER.pane
	b.put(RID(), r, pen)
	var w := r.size.x - 12.0 * k
	var px: float = PIC[c.kind] * k * (PIC_OWN if own and c.kind == "hat" else 1.0)
	var how := "" if own else Hats.how_of(c.kind, c.id, hats, poses)
	var fb := P.fs(P.FS_MIN, k)
	var rows := [] if own else Ink.wrap(S.BODY, how, fb, w)
	var text_y := r.end.y - 9.0 * k - (rows.size() - 1) * fb * 1.22 # 받는 법 첫 줄 바닥
	if not own: # 작은 창은 글이 세 줄까지 → 그림이 글 위에서 끝나게 줄임
		px = minf(px, text_y - fb - r.position.y - 5.0 * k)
	var pr := Rect2(r.position.x + (r.size.x - px) * 0.5, r.position.y + 5.0 * k, px, px)
	var tex: Texture2D = Portrait.hat_tex(c.id, int(PIC.hat)) if c.kind == "hat" else Portrait.pose_tex(c.id, ch, col, int(PIC.pose))
	if tex != null:
		pen.picture(tex, pr, Color.WHITE if own else P.INK)
	var fs := P.fs(FS_NAME, k)
	if own:
		var nm := Hats.name_of(c.kind, c.id)
		pen.say(Ink.FONT, nm, Vector2(r.get_center().x - Ink.FONT.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x * 0.5, r.end.y - 14.0 * k), fs, P.INK)
	else:
		for t in rows:
			pen.say(S.BODY, t, Vector2(r.get_center().x - S.BODY.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fb).x * 0.5, text_y), fb, P.RED if how == Hats.NEXT_HOW else P.INK)
			text_y += fb * 1.22
	if on:
		var grow := 1.0
		if slam >= 0.0 and slam_at == [c.kind, c.id]:
			grow = lerpf(float(SLAM[0]), 1.0, clampf(slam / float(SLAM[1]), 0.0, 1.0))
		word_stamp(pen, "쓰는 중", Vector2(r.end.x - 20.0 * k, r.position.y + 20.0 * k), STAMP_PX * k, grow)


# 겹테 동그라미 도장 + 글 (빨강)
static func word_stamp(pen: Ink.Pen, text: String, at: Vector2, px: float, grow := 1.0, tilt := -0.22) -> void:
	var was := pen.at
	pen.at = was * Transform2D(tilt, Vector2.ONE * grow, 0.0, at)
	pen.disc(Vector2.ZERO, px * 0.5, P.PAPER)
	pen.ring(Vector2.ZERO, px * 0.46, P.RED, px * 0.08)
	pen.ring(Vector2.ZERO, px * 0.37, P.RED, px * 0.03)
	var fs := roundi(px * (0.52 if text.length() < 2 else 0.33))
	pen.say(Ink.FONT, text, Vector2(-Ink.FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x * 0.5, fs * 0.36), fs, P.RED, 0, 1)
	pen.at = was
