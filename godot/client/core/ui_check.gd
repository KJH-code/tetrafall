# 화면 판 입력 확인 (W16 2026-11-03): 구운 판 (ui/baked_panel.gd) 위에서도 클릭·글자 입력·hover·고르기 목록·스크롤이 그대로인지.
#   재연 (core/replay.gd --ui-check, 대기실 = --replay-warm -4) 이 부름. 창 픽셀 자리로 진짜 입력 사건을 넣고 (Input.parse_input_event) 결과를 봄.
#   끝에 "[UI 확인] n 통과, m 실패" — 창 크기·UI 크기 (--resolution, --set uiScale=1.5) 를 바꿔 여러 번
extends RefCounted

static var fails := 0
static var oks := 0


static func _check(ok: bool, what: String) -> void:
	if ok:
		oks += 1
	else:
		fails += 1
	print("[UI 확인] %s %s" % ["ok  " if ok else "FAIL", what])


static func _frames(tree: SceneTree, n := 3) -> void:
	for i in n:
		await tree.process_frame


# UI 좌표 점 → 창 픽셀
static func _px(tree: SceneTree, p: Vector2) -> Vector2:
	return tree.root.get_final_transform() * p


static func _move(tree: SceneTree, p: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = _px(tree, p)
	e.global_position = e.position
	Input.parse_input_event(e)
	await _frames(tree, 2)


static func click(tree: SceneTree, c: Control) -> void:
	await _reveal(tree, c)
	var p := c.get_global_rect().get_center()
	await _move(tree, p)
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = _px(tree, p)
		e.global_position = e.position
		Input.parse_input_event(e)
		await _frames(tree, 2)


# 스크롤 칸 안에서 가려져 있으면 (작은 창) 보이게 굴림
static func _reveal(tree: SceneTree, c: Control) -> void:
	var a := c.get_parent()
	while a != null and not (a is ScrollContainer):
		a = a.get_parent()
	if a != null:
		(a as ScrollContainer).ensure_control_visible(c)
		await _frames(tree, 3)


static func wheel(tree: SceneTree, c: Control, down := true) -> void:
	var p := c.get_global_rect().get_center()
	await _move(tree, p)
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_WHEEL_DOWN if down else MOUSE_BUTTON_WHEEL_UP
		e.pressed = pressed
		e.factor = 1.0
		e.position = _px(tree, p)
		e.global_position = e.position
		Input.parse_input_event(e)
	await _frames(tree, 3)


static func key(tree: SceneTree, code: Key, uni := 0) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.unicode = uni if pressed else 0
		e.pressed = pressed
		Input.parse_input_event(e)
	await _frames(tree, 2)


static func _ui(tree: SceneTree) -> Node:
	for n in tree.root.find_children("*", "CanvasLayer", true, false):
		if n.get("lobby") is Control and n.get("settings") is Control:
			return n
	return null


static func run(tree: SceneTree) -> void:
	var ui := _ui(tree)
	if ui == null:
		_check(false, "ui.gd 없음")
		return
	var lobby: Control = ui.lobby
	var baked := lobby.get_parent() is CanvasLayer and (lobby.get_parent() as CanvasLayer).custom_viewport != null
	var bk: Node = lobby.get_parent().get_parent() if baked else null
	print("[UI 확인] 창 %s · UI 크기 %.3f · UI 좌표 %s · bake %s" % [tree.root.size, tree.root.get_final_transform().get_scale().x, tree.root.get_visible_rect().size, "켬" if baked else "끔"])
	_check(lobby.is_visible_in_tree(), "대기실 판 보임")
	# hover: 버튼에 마우스를 올리면 다시 구움 (hover 모습)
	var keys_btn: Button = null
	for b in lobby.find_children("*", "Button", true, false):
		if (b as Button).text == "조작법":
			keys_btn = b
	await _reveal(tree, keys_btn)
	var r0: int = int(bk.renders) if bk != null else 0
	await _move(tree, keys_btn.get_global_rect().get_center())
	_check(keys_btn.is_hovered(), "'조작법' 위 hover")
	if bk != null:
		_check(int(bk.renders) > r0, "hover 하면 다시 그림 (%d → %d)" % [r0, int(bk.renders)])
	# 덮는 종이: '조작법' 클릭 → 열림, 종이를 누르면 닫힘. '기술 설명' (산 칸 — 굽지 않음) 도 같고, 다른 곳을 눌러도 닫힘
	await click(tree, keys_btn)
	_check(lobby.help_card.visible, "'조작법' 클릭 → 조작법 종이")
	await click(tree, lobby.help_card)
	_check(not lobby.help_card.visible, "종이를 누르면 닫힘")
	await click(tree, lobby.skill_btn)
	_check(lobby.skill_card.visible, "'기술 설명' 클릭 → 기술 종이")
	await click(tree, lobby.name_edit)
	_check(not lobby.skill_card.visible, "열려 있을 때 다른 곳을 누르면 닫힘")
	# 캐릭터 칸: 안 고른 칸 클릭 → 서버에 setChar, '준비 중' 은 아무것도 안 보냄
	var sent: Array = []
	var keep_send: Callable = lobby.send_room
	lobby.send_room = func(m: Dictionary): sent.append(m)
	await click(tree, lobby.card_btns.builder)
	_check(sent.is_empty(), "'준비 중' 칸 클릭 → 안 보냄 %s" % str(sent))
	var other: String = "tank" if lobby.picked == "ninja" else "ninja"
	await click(tree, lobby.card_btns[other])
	_check(sent == [{"type": "setChar", "char": other}], "캐릭터 칸 클릭 → %s" % str(sent))
	lobby.send_room = keep_send
	# 글자 칸: 클릭 → 초점, 글자 넣기
	await click(tree, lobby.name_edit)
	_check(lobby.name_edit.has_focus(), "이름 칸 클릭 → 초점")
	var before: String = lobby.name_edit.text
	for ch in "AB":
		await key(tree, OS.find_keycode_from_string(ch), ch.unicode_at(0))
	_check(lobby.name_edit.text == before + "AB", "이름 칸 글자 입력 ('%s')" % lobby.name_edit.text)
	await key(tree, KEY_BACKSPACE)
	await key(tree, KEY_BACKSPACE)
	lobby.name_edit.release_focus()
	await _frames(tree)
	_check(tree.root.get_visible_rect().encloses(lobby.start_btn.get_global_rect()) or not lobby.start_btn.visible, "시작 버튼이 스크롤 없이 화면 안")
	# 설정 창: 대기실 '설정' → 창 → '닫기' 류 버튼으로 닫힘
	var set_btn: Button = null
	for b in lobby.find_children("*", "Button", true, false):
		if (b as Button).text == "설정":
			set_btn = b
	await click(tree, set_btn)
	_check(ui.settings.visible, "대기실 '설정' 클릭 → 설정 창")
	var tg: Button = ui.settings.checks.shadows
	var was := tg.text
	await click(tree, tg)
	_check(tg.text != was, "설정 켬/끔 버튼 클릭 ('%s' → '%s')" % [was, tg.text])
	await click(tree, tg)
	var close: Button = null
	for b in (ui.settings as Node).find_children("*", "Button", true, false):
		if (b as Button).text in ["닫기", "닫기 (Esc)", "확인"] and (b as Control).is_visible_in_tree():
			close = b
	if close != null:
		await click(tree, close)
		_check(not ui.settings.visible, "설정 창 '%s' → 닫힘" % close.text)
	else:
		ui.settings.visible = false
	print("[UI 확인] %d 통과, %d 실패" % [oks, fails])
