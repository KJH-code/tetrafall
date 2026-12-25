# 판 HUD 나머지 (hud.gd 위에 겹침, ui.gd 가 같이 보이게): 머리 위 블록 경고 · 알림 말칸 · 이어 때린 수·되받아침 (화면 오른쪽) · '클릭하면 계속' · 이모트 바퀴 · 도움말 (H 누르는 동안).
# 화면 가장자리 빛·경직 글자·히트마커는 없앰 (2026-12-23: 맞은 것은 몸과 타격 글자로 보임)
extends Control

const C := preload("res://core/config.gd")
const S := preload("res://ui/ui_style.gd")
const P := preload("res://ui/paper_config.gd")
const M := preload("res://ui/match_config.gd")
const Cards := preload("res://ui/cards_ui.gd")
const Keys := preload("res://core/keys.gd")
const RoundEventText := preload("res://ui/round_event_text.gd")
const U := preload("res://ui/ui_calc.gd")
const BoltAlert := preload("res://ui/bolt_alert.gd") # c9 리뷰 F2: 번개 예고 고리 안이면 가운데 아래 판
const BombAlert := preload("res://ui/bomb_alert.gd") # c11: 남이 놓은 폭탄 범위 안이면 같은 자리 판

const ITEM_KO := {"control": "조종권", "knockback": "투사체", "jump": "점프력 상승", "ghost": "유령화", "brick": "설치 블록", "bomb": "폭탄", "speed": "이속 증가", "counter": "반격"}
const CAST_DROP_TEXT := {"room": "자리 없음"} # castDrop 의 why (없으면 글 없이 움찔만)
const ULT_FAIL_TEXT := {"noBlock": "블록 없음", "noSpace": "자리 없음", "busy": "사용 중", "noTarget": "대상 없음", "none": "잡을 것 없음"}
# 아래 판이 없을 때 (연습) 내 % 자리: 왼쪽 아래 구석 (hud.gd 가 읽음)
const STACK := {"corner_x": 22.0, "corner_bottom": 18.0}

var hud: Control # hud.gd (아래 칸·F·R 자리를 읽음)
var top_box: VBoxContainer
var event_chip: Label # 진행 중인 돌발 이벤트 (스냅샷 roundEvent: '블록 폭우 N초'·'돌풍 → N초' — 끝날 때까지)
var event_toast = null # c8 (Label — 알림이 넘쳐 먼저 지워질 수 있어 형 없이 둠): 그 이벤트의 시작 알림 줄 (떠 있는 동안 띠를 숨김, 사라지면 null)
var danger: Label
var toasts: VBoxContainer
var combo: Control # 이어 때린 수 (hud.gd Shout)
var combo_until := -1.0
var bolt_alert: BoltAlert # 번개 예고 '내가 대상' 신호 (돌발 이벤트 — ui/bolt_alert.gd)
var bomb_alert: BombAlert # 놓인 폭탄 '내가 맞는 자리' 신호 (ui/bomb_alert.gd)
var center: Label # '클릭하면 계속'
var wheel: Control
var wheel_items: Array[Label] = []
var help: Label
var why_until := -1.0 # 못 쓴 까닭을 R 칸에 보이는 때까지
var why_f_until := -1.0 # F 칸에
var my_streak := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	bolt_alert = BoltAlert.new()
	add_child(bolt_alert)
	bomb_alert = BombAlert.new()
	add_child(bomb_alert)
	# 위 묶음: 경고 · 알림 — 점수 칸 아래 가운데
	top_box = VBoxContainer.new()
	top_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	top_box.add_theme_constant_override("separation", 8)
	top_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top_box)
	event_chip = _note("note", 81)
	event_chip.visible = false
	top_box.add_child(event_chip)
	danger = _note("danger", 83, P.FS_M)
	danger.add_theme_color_override("font_color", P.PAPER)
	danger.visible = false
	top_box.add_child(danger)
	toasts = VBoxContainer.new()
	toasts.add_theme_constant_override("separation", 6)
	toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_box.add_child(toasts)
	combo = load("res://ui/hud.gd").Shout.new()
	combo.visible = false
	combo.tilt = 0.08
	add_child(combo)
	center = _note("pane", 87)
	center.text = "클릭하면 계속"
	center.visible = false
	add_child(center)
	view_tip = _note("note", 89)
	view_tip.visible = false
	add_child(view_tip)
	# 이모트 바퀴: 작은 말칸들이 둥글게, 고른 칸은 먹
	wheel = Control.new()
	wheel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wheel.size = Vector2(300, 300)
	wheel.visible = false
	add_child(wheel)
	for i in C.EMOTE_NAMES.size():
		var l := _note("pane", 91 + i)
		l.text = str(C.EMOTE_NAMES[i])
		wheel.add_child(l)
		wheel_items.append(l)
	var hint := S.title("%s 떼면 사용" % Keys.key_label(str(PlayerInput.binds.get("emote", "KeyG"))), P.FS_MIN)
	hint.add_theme_stylebox_override("normal", S.paper("note", 97, [2.0, Vector2.ZERO]).pad(8, 3))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wheel.add_child(hint)
	hint.position = Vector2(150, 150) - Vector2(56, 12)
	hint.size = Vector2(112, 24)
	# 도움말: 오른쪽 위, H 누르는 동안
	help = S.note("", P.FS_BODY)
	help.add_theme_stylebox_override("normal", S.paper("pane", 99, P.SMALL).pad(14, 9))
	help.mouse_filter = Control.MOUSE_FILTER_IGNORE
	help.visible = false
	add_child(help)
	Store.game_event.connect(_on_event)
	PlayerInput.ui_action.connect(func(id: String, down: bool):
		if id == "help":
			help.visible = down
			help.text = _help_text())
	PlayerInput.wheel_changed.connect(_on_wheel)


func _note(kind: String, seed_n: int, fs := P.FS_S) -> Label:
	var l := S.title("", fs)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	l.add_theme_stylebox_override("normal", S.paper(kind, seed_n, P.SMALL).pad(14, 4))
	return l


func _now() -> float:
	return float(Time.get_ticks_msec())


func _name(p: Dictionary) -> String:
	return Cards.name_of(p)


# ---------- 알림·이어 때린 수 ----------
# 돌려주는 값 = 그 알림 줄 (c8: 돌발 이벤트 띠가 시작 알림이 떠 있는 동안 비킴 — event_toast)
func toast(text: String, kind := "") -> Label:
	# 같은 글이 아직 떠 있으면 새로 쌓지 않고 그 줄 시간만 다시 (같은 알림이 겹쳐 두 줄 뜨던 것)
	var l: Label = null
	for x in toasts.get_children():
		if x is Label and (x as Label).text == text and not x.is_queued_for_deletion():
			l = x
	if l != null:
		var old = l.get_meta("tw", null)
		if old is Tween:
			(old as Tween).kill()
	else:
		l = _note({"me": "danger", "good": "mine"}.get(kind, "pane"), 101 + absi(hash(text)) % 50)
		if kind == "me":
			l.add_theme_color_override("font_color", P.PAPER)
		l.text = text
		toasts.add_child(l)
	while toasts.get_child_count() > 4:
		toasts.get_child(0).free()
	var tw := l.create_tween()
	l.set_meta("tw", tw)
	tw.tween_interval(C.TOAST_MS / 1000.0)
	tw.tween_callback(l.queue_free)
	return l


func show_combo(text: String, taken: bool, ms: float) -> void:
	combo.color = P.RED if taken else P.YELLOW
	combo.text = text
	combo.queue_redraw()
	combo.visible = true
	combo_until = _now() + ms
	if is_inside_tree():
		combo.pop(1.4)


func _on_event(e: Dictionary) -> void:
	var me_id = Store.my_id
	bolt_alert.on_event(e, Store.me(), Net.now_ms()) # boltWarn·bolt 만 봄
	bomb_alert.on_event(e, Net.now_ms()) # bombPlace 만 봄 (시각 = 오래된 기억 버리기)
	match str(e.get("type", "")):
		"ultFail": # 내 R 을 못 씀: R 칸 위에 짧은 까닭
			if e.get("who") == me_id and hud != null and hud.get("slab_r") != null:
				hud.slab_r.set_meta("why", str(ULT_FAIL_TEXT.get(str(e.get("reason", "")), "지금은 못 씁니다")))
				why_until = _now() + C.ULT_FAIL_MS
		"streak":
			if e.get("who") == me_id:
				my_streak = int(e.n)
				if my_streak >= int(M.COMBO.min):
					show_combo("%d타!" % my_streak, false, C.COMBO_TEXT_MS)
		"castDrop": # 기억해 둔 F·R 이 버려짐: 그 칸이 살짝 움찔. F 가 까닭 (why) 을 달고 오면 R 처럼 짧은 글도
			if e.get("who") == me_id and hud != null and hud.get("slab_r") != null:
				(hud.slab_r if e.get("kind") == "ult" else hud.slab_f).flinch()
				if e.get("kind") != "ult" and CAST_DROP_TEXT.has(e.get("why")):
					hud.slab_f.set_meta("why", CAST_DROP_TEXT[e.why])
					why_f_until = _now() + C.ULT_FAIL_MS
		"controlStart":
			if e.get("who") != me_id and Store.state.get("mode") != "master": # 블록 마스터는 블록마다 옴
				toast("%s 블록 조종 시작. 그림자를 조심!" % _name(Store.player(e.get("who"))))
		"counter":
			if e.get("by") == me_id:
				show_combo("카운터!", false, C.COUNTER_TEXT_MS)
		"zombie":
			if e.get("who") == me_id:
				toast("마스터 편이 됐다! 하늘에서 블록으로 남은 사람을 깔아라", "good")
			else:
				toast("%s 마스터 편으로" % _name(Store.player(e.get("who"))))
		"pickup": # 반격 (counter) 은 바로 뒤 masterStall 이 알림 → 여기선 넘김 (줍는 사람에게 같은 내용 두 줄 안 뜨게). 고르기는 U.pickup_toast
			var got := U.pickup_toast(e, me_id, ITEM_KO)
			if got != "":
				toast(got, "good")
		"masterStall": # 블록 마스터 반격 아이템: 마스터 편 새 블록이 잠깐 멈춤
			var me := Store.me()
			var mine: bool = bool(me.get("master", false)) or bool(me.get("zombie", false))
			toast(U.master_stall_text(e, me, _name(Store.player(e.get("who")))), "me" if mine else "good")
		"lava":
			toast("용암! 위로", "me")
		"roundEvent": # 돌발 이벤트 (방 옵션): 블록 폭우·돌풍·보급·저중력·빙판 시작
			var ev_text := RoundEventText.text(e, _view_yaw())
			if ev_text != "":
				event_toast = toast(ev_text)


# 화면 위쪽이 향하는 게임 방향 (돌풍 화살표): 하늘 시점이면 카메라의 sky_yaw, 이모트 셀카·승자 클로즈업이면 그 몸 yaw 의 반대
# (카메라가 몸 앞에서 돌아봄), 아니면 보는 방향 (1·3인칭·관전 카메라가 따라 도는 yaw). 고르기는 RoundEventText.view_yaw
func _view_yaw() -> float:
	var rig = hud.call("_rig") if hud != null else null
	var sky_yaw = null
	var close_yaw = null
	if rig != null:
		if str(View.mode) == "sky":
			sky_yaw = float(rig.sky_yaw)
		var close: Dictionary = Store.player(rig.close_id())
		if not close.is_empty():
			close_yaw = float(close.get("yaw", 0.0))
	return RoundEventText.view_yaw(PlayerInput.yaw, sky_yaw, close_yaw)


func _on_wheel(pick: int) -> void:
	wheel.visible = pick != -2
	if pick == -1: # 바퀴를 열 때: 전용 도발 칸 이름 = 내 캐릭터
		wheel_items[int(C.EMOTE_CHAR)].text = str(C.EMOTE_CHAR_NAMES.get(str(Store.me().get("char", "")), C.EMOTE_NAMES[int(C.EMOTE_CHAR)]))
	for i in wheel_items.size():
		var on := i == pick
		wheel_items[i].add_theme_stylebox_override("normal", S.paper("on" if on else "pane", 91 + i, P.SMALL).pad(14, 5))
		wheel_items[i].add_theme_color_override("font_color", P.PAPER if on else P.INK)


func _help_text() -> String:
	var b: Dictionary = PlayerInput.binds
	var k := func(id): return Keys.key_label(str(b.get(id, "")))
	return "%s 이동   %s 점프 (공중에서 한 번 더)   %s 대시\n%s 때리기   %s 기술   %s 필살기\n%s 이모트   %s 시점" % [
		Keys.group_label(b, ["fwd", "left", "back", "right"]), k.call("jump"), k.call("dash"), k.call("attack"), k.call("skill"), k.call("ult"), k.call("emote"), k.call("view")]


# 첫 판에 한 번: 시점 바꾸는 키. 잠깐 떠 있다가 사라지고, 그 키를 누르면 바로. 연습·튜토리얼은 제 안내가 있음
const VIEW_TIP_MS := 7000.0
var view_tip: Label
var _tip_until := 0.0
var _tip_third = null


func _view_tip(st: Dictionary, on: bool, vp: Vector2) -> void:
	if bool(View.settings.get("viewTip", false)) and _tip_until <= 0.0:
		return
	var third := bool(View.settings.get("third", true))
	if _tip_until <= 0.0 and on and str(st.get("mode", "")) != "practice" and PlayerInput.binds.get("view", "") != "":
		_tip_until = _now() + VIEW_TIP_MS
		_tip_third = third
		view_tip.text = "%s: 1인칭 ↔ 3인칭" % Keys.key_label(str(PlayerInput.binds.view))
		View.set_setting("viewTip", true)
	if _tip_until > 0.0 and (_now() > _tip_until or third != _tip_third or not on):
		_tip_until = 0.0
	view_tip.visible = _tip_until > 0.0 and not center.visible
	view_tip.position = Vector2((vp.x - view_tip.size.x) / 2.0, (hud.above_cards(vp) if hud != null else vp.y - 60.0) - view_tip.size.y)


# ---------- 매 프레임 (ui.gd 가 판 화면일 때 부름) ----------
func refresh(st: Dictionary) -> void:
	var vp := get_viewport_rect().size
	var now := _now()
	var p := Store.me()
	var playing: bool = st.get("phase") == "playing"
	var alive: bool = not p.is_empty() and bool(p.get("alive", false))
	# 점수 칸이 있으면 그 아래, 없으면 맨 위부터
	var sp: Control = hud.get("score_panel") if hud != null else null
	top_box.position = Vector2((vp.x - top_box.size.x) / 2.0, sp.position.y + sp.size.y + 14.0 if sp != null and sp.visible else 12.0)
	top_box.size.x = minf(vp.x - 40, 760)
	_event_chip(st)
	# 내 머리 위로 떨어지는 블록이 곧 깔 때 (서버가 계산한 남은 시간)
	var dg = p.get("danger") if alive and playing else null
	danger.visible = dg != null
	if dg != null:
		danger.text = "머리 위! %.1f" % (float(dg) / 1000.0)
	# 번개·폭탄 예고: 내가 그 안이면 가운데 아래 판. 시각은 판 시계 (녹화 재연에서도 스냅샷과 같은 빠르기)
	bolt_alert.refresh(p, Net.now_ms(), playing, str(View.mode))
	bomb_alert.refresh(st, p, Net.now_ms(), playing, str(View.mode), bolt_alert.plate.visible) # 번개 판이 떠 있으면 숨김
	if combo.visible and now > combo_until:
		combo.visible = false
	var k := P.fit(vp)
	combo.fs = M.COMBO.fs * k
	combo.position = Vector2(vp.x * M.COMBO.x, vp.y * M.COMBO.y)
	if why_until > 0.0 and now > why_until:
		why_until = -1.0
		hud.slab_r.set_meta("why", "")
	if why_f_until > 0.0 and now > why_f_until:
		why_f_until = -1.0
		hud.slab_f.set_meta("why", "")
	# 마우스가 풀려 있으면 (관전 빼고): 사람 칸 위 작은 말칸. 웹은 브라우저가 클릭 없이 다시 못 잡게 해서 카운트다운에도 — 키보드는 그대로 됨
	center.visible = U.click_note(str(st.get("phase", "")), not p.is_empty() and (alive or not playing), mouse_held(), PlayerInput.ui_blocking)
	center.position = Vector2((vp.x - center.size.x) / 2.0, (hud.above_cards(vp) if hud != null else vp.y - 60.0) - center.size.y)
	_view_tip(st, alive and playing, vp)
	# 이모트 바퀴·도움말 자리
	wheel.position = vp / 2.0 - wheel.size / 2.0
	var n := wheel_items.size()
	for i in n:
		var a := -PI / 2.0 + TAU * float(i) / float(n)
		var l := wheel_items[i]
		l.position = Vector2(150, 150) + Vector2(cos(a), sin(a)) * 108.0 - l.size / 2.0
	help.position = Vector2(vp.x - help.size.x - 18, 14)


# 마우스가 진짜 잡혀 있나 (웹은 lock_mouse 뒤에도 브라우저가 거절할 수 있음)
static func mouse_held() -> bool:
	return PlayerInput.locked and (not OS.has_feature("web") or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED)


# 진행 중인 돌발 이벤트 띠: 시작 알림이 사라진 뒤에도 끝날 때까지 한 줄 (돌풍 화살표는 지금 보는 방향 기준으로 매 프레임). 판 중에만
func _event_chip(st: Dictionary) -> void:
	var ev_status := RoundEventText.status(st.get("roundEvent"), _view_yaw()) if st.get("phase") == "playing" else ""
	# c8: 시작 알림 ('돌풍 ↑') 이 떠 있는 동안은 띠 ('돌풍 ↑ 5초') 를 숨김 — 같은 내용 두 줄 대신 알림 → 띠 한 줄씩
	var toast_alive: bool = is_instance_valid(event_toast) and not (event_toast as Label).is_queued_for_deletion()
	if not toast_alive:
		event_toast = null
	event_chip.visible = U.event_chip_on(ev_status, toast_alive)
	if ev_status != "":
		event_chip.text = ev_status
