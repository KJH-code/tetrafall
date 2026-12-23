# 말칸 부품 견본 한 장 (버튼 5종 × 상태 · 말칸 3크기 · 도장 · 입력 칸 · 로고 · 켬/끔 · 슬라이더 · 하늘):
#   xvfb-run -a $G --audio-driver Dummy --rendering-driver opengl3 --path godot/client --resolution 1280x720 -s res://tools/paper_sheet.gd -- --out <png>
extends SceneTree

const P := preload("res://ui/paper_config.gd")
var S = null # ui_style 은 자동 로드 (View) 를 써서 첫 프레임 뒤에 읽음
var Kit = null


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var i := a.find("--out")
	_run(a[i + 1] if i >= 0 else "user://paper_sheet.png")


func _put(root: Control, c: Control, at: Vector2, sz := Vector2.ZERO) -> Control:
	root.add_child(c)
	c.position = at
	c.size = sz if sz != Vector2.ZERO else c.get_combined_minimum_size()
	return c


func _run(path: String) -> void:
	await process_frame
	S = load("res://ui/ui_style.gd")
	Kit = load("res://ui/paper_kit.gd")
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	get_root().add_child(root)
	root.add_child(Kit.sky())
	var logo = Kit.Logo.new()
	logo.fs = 84
	_put(root, logo, Vector2(24, 6), logo.custom_minimum_size)
	# 버튼 5종 × 평소·올림·눌림·못 누름
	var kinds := [["ghost", "공개 방"], ["go", "시작!"], ["on", "보통"], ["leave", "나가기"], ["armed", "정말 나가기"]]
	for r in kinds.size():
		for c in 4:
			var b: Button = S.button(kinds[r][1], func(): pass, kinds[r][0], [28, 40, 17, 17, 22][r])
			var st: String = ["normal", "hover", "pressed", "disabled"][c]
			b.add_theme_stylebox_override("normal", b.get_theme_stylebox(st))
			b.disabled = c == 3
			_put(root, b, Vector2(28 + c * 176, 126 + r * 78), Vector2(156, [54, 62, 34, 34, 44][r]))
	# 말칸 3크기 + 망점 + 꼬리
	for it in [[Rect2(748, 24, 500, 210), P.BIG, "pane", "큰 칸 5px"], [Rect2(748, 262, 236, 110), P.MID, "mine", "내 칸 4px"], [Rect2(1012, 262, 236, 110), P.SMALL, "pane", "작은 칸 3px"]]:
		var pc := PanelContainer.new()
		var sb = S.paper(it[2], int(it[0].position.x), it[1])
		if it[2] == "mine":
			sb.dots = {"color": P.ORANGE, "from": 0.45}
		pc.add_theme_stylebox_override("panel", sb)
		var v := VBoxContainer.new()
		v.add_child(S.title(it[3], P.FS_L))
		v.add_child(S.note("맞은 사람만 웃기게 날아감 1234 %"))
		pc.add_child(v)
		_put(root, pc, it[0].position, it[0].size)
	var bubble := PanelContainer.new()
	var bs = S.paper("pane", 12, P.MID)
	bs.tail = P.TAIL[0]
	bs.tail_at = 40.0
	bubble.add_theme_stylebox_override("panel", bs)
	bubble.add_child(S.title("이쪽으로!", P.FS_M))
	_put(root, bubble, Vector2(772, 400), Vector2(210, 76))
	for it in [["ABCD", P.RED, 40, Vector2(1020, 398)], ["준비 중", P.BLUE, 28, Vector2(1020, 480)], ["우승", P.RED, 22, Vector2(1160, 484)]]:
		var s: Control = S.stamp(it[0], it[1])
		s.fs = it[2]
		_put(root, s, it[3], s.custom_minimum_size)
	var e: LineEdit = S.line_edit("내 이름", 22, 12)
	_put(root, e, Vector2(748, 560), Vector2(220, 44))
	var e2: LineEdit = S.line_edit("ABCD", 28, 4)
	e2.text = "K7QX"
	e2.add_theme_stylebox_override("normal", e2.get_theme_stylebox("focus"))
	_put(root, e2, Vector2(990, 556), Vector2(130, 50))
	for on in [false, true]:
		var t: Button = S.toggle(func(_o): pass)
		S.set_toggle(t, on)
		_put(root, t, Vector2(1140 + (56 if on else 0), 562), Vector2(48, 34))
	var sl := HSlider.new()
	S.style_slider(sl)
	sl.value = 60
	_put(root, sl, Vector2(748, 636), Vector2(300, 24))
	var ck: CheckBox = S.style_check(CheckBox.new(), 15)
	ck.text = "안 죽음"
	ck.button_pressed = true
	_put(root, ck, Vector2(1080, 634))
	var note := PanelContainer.new()
	note.add_theme_stylebox_override("panel", S.paper("note", 4, P.SMALL).pad(10, 4))
	note.add_child(S.title("그날 밤, 옥상에서…", P.FS_S))
	_put(root, note, Vector2(28, 640))
	for k in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png(path)
	print("견본 저장 %s" % path)
	quit()
