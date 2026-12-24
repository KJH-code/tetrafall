# 설정 창: 종이 한 장 + 왼쪽 위로 삐져나온 제목 칸 + 탭 [일반 | 모션 | 조작 키] (한 번에 하나만 보여 960×540 에서도 안 넘침). 체크 상자 없이 켬/끔 버튼.
# 값은 View.settings (이름은 JS 판과 같음), 조작 키는 core/keys.gd — 칸을 누르고 키·마우스 버튼, Esc 취소, 겹치면 빨강. 방 안이면 '방 나가기' (판 중이면 한 번 더 — LEAVE_CONFIRM_MS)
# '모션' 탭 (외부 모델 전용 비교 토글) 은 외부 몸을 쓸 때만 보임 (chars/body.gd use_ext)
extends Control

const C := preload("res://core/config.gd")
const S := preload("res://ui/ui_style.gd")
const P := preload("res://ui/paper_config.gd")
const Kit := preload("res://ui/paper_kit.gd")
const U := preload("res://ui/ui_calc.gd")
const Keys := preload("res://core/keys.gd")
const WC := preload("res://world/world_config.gd")
const Gfx := preload("res://world/gfx.gd")
const GC := preload("res://world/gfx_calc.gd")
const UiScale := preload("res://core/ui_scale.gd")
const Body := preload("res://chars/body.gd")
const K := preload("res://chars/chars_config.gd")
const Prefs := preload("res://ui/ui_prefs.gd")
const Opts := preload("res://core/opts.gd")

const CHROME_PAD := 12.0 # 창 위아래 남길 여유 (UI 좌표)
const TAB_NAT := 416.0 # 탭 내용 높이 (UI 좌표)
const TAB_MIN := 140.0 # 아주 짧은 창에서도 이 밑으로 안 줄임 — 안은 스크롤
const KEYS_OVER := 94.0 # 키 탭 안 키 목록 밖 (안내 줄 + 겹침 줄)
const TABS := [["general", "일반"], ["motion", "모션"], ["keys", "조작 키"]]
const VIEWS := {true: "3인칭", false: "1인칭"}
const MOTION_ORDER := ["gait_new", "dir", "lean", "getup", "weapon", "cloth", "gaze", "land_breath", "hit_dir", "vm_arm", "pop_fix"]

var send_room: Callable = func(m: Dictionary): Store.send_room(m) # 테스트가 바꿔 끼움
var box: PanelContainer
var title_box: PanelContainer
var keys_grid: GridContainer
var key_btns := {} # 행동 id → Button
var dup_label: Label
var leave_btn: Button
var leave_note: Label
var listening = null # 키를 기다리는 행동 id
var leave_armed_at := -100000.0
var sliders := {}
var checks := {} # 설정 이름 → 켬/끔 버튼
var view_btns := {} # 3인칭 (true)·1인칭 (false)
var keys_scroll: ScrollContainer
var gfx_btns := {} # 화질: "auto"·"high"·"medium"·"low" → Button
var gfx_help: Label
var gfx_note: Label # 지금 실제 화질 (자동이면 무엇으로 정했는지)
var fit_h := -1.0 # 탭 높이를 맞춘 UI 좌표 높이
var tab := "general"
var tab_btns := {}
var tab_scrolls := {}
var tab_boxes := {}
var mo_btns := {}
var mo_checks := {}
var mo_status: Label
var mo_args: Label
var stack: VBoxContainer
var key_labels := {} # 행동 id → 이름 글
var key_heads := {} # 묶음 이름 → [소제목, 옆 빈칸]
var hidden_keys := [] # 지금 숨긴 행동 (만화 판이면 Keys.CLASSIC_ONLY)
var server_edit: LineEdit # 서버 주소 (ui.json server). 웹은 페이지를 준 서버에 붙으니 칸이 없음 (null)
var server_note: Label
var voice_btn: Button # 친구 목소리 켬/끔 (ui.json voiceOff, 트는 쪽은 audio/voice.gd)
var kick_row: HBoxContainer # 방장이 판 중에: 사람마다 내보내기 (대기실은 왼쪽 위 표가 함)
var kick_flow: HFlowContainer
var kick_btns := {} # 사람 id → Button
var kick_key := ""
var kick_id = null # 한 번 눌러 '정말?' 이 된 사람
var kick_at := -100000.0
var scale_btns := {} # UI 크기 (UiScale.label) → Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(Kit.tone())
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	box = PanelContainer.new()
	box.add_theme_stylebox_override("panel", S.paper("pane", 51, P.BIG).pad(28, 18))
	center.add_child(box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	v.custom_minimum_size.x = P.SET_W - 56.0
	box.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.add_child(S.title("설정", P.FS_XL))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	for t in TABS:
		var tid: String = t[0]
		var tb := S.button(str(t[1]), func(): _pick_tab(tid), "ghost", P.FS_S)
		tb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		tab_btns[tid] = tb
		head.add_child(tb)
	v.add_child(head)
	stack = VBoxContainer.new()
	v.add_child(stack)
	for t in TABS:
		var sc := ScrollContainer.new()
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		var tbx := VBoxContainer.new()
		tbx.add_theme_constant_override("separation", 8)
		tbx.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sc.add_child(_inset(tbx))
		S.style_scroll(sc)
		stack.add_child(sc)
		tab_scrolls[t[0]] = sc
		tab_boxes[t[0]] = tbx
	var gen: VBoxContainer = tab_boxes["general"]
	_slider(gen, "마우스 감도", "sens", 0.3, 3.0, 0.1, func(x): return "%.1f배" % x)
	_slider(gen, "효과음", "sfx", 0.0, 1.0, 0.05, func(x): return "%d%%" % int(round(x * 100)))
	_slider(gen, "음악", "music", 0.0, 1.0, 0.05, func(x): return "%d%%" % int(round(x * 100)) if x > 0 else "끔")
	_slider(gen, "시야각", "fov", 60.0, 100.0, 1.0, func(x): return "%d°" % int(round(x)))
	var vrow := _row(gen, "시점")
	for on in VIEWS:
		var b := S.button(VIEWS[on], func():
			View.set_setting("third", on)
			_show_view(), "ghost", P.FS_S)
		view_btns[on] = b
		vrow.add_child(b)
	_gfx_row(gen)
	_scale_row(gen)
	var flags := _row(gen, "그림자")
	_toggle_in(flags, "shadows", "")
	_toggle_in(flags, "outline", "외곽선")
	_toggle_in(flags, "adaptRes", "해상도 자동")
	var calm := _row(gen, "움직임 줄이기")
	_toggle_in(calm, "reducedMotion", "")
	var vgap := Control.new()
	vgap.custom_minimum_size.x = 10
	calm.add_child(vgap)
	calm.add_child(S.title("친구 목소리", P.FS_S))
	voice_btn = S.toggle(func(on): Prefs.set_value("voiceOff", not on))
	calm.add_child(voice_btn)
	if not Opts.web():
		_server_row(gen)
	gfx_help = S.note("", P.FS_MIN, P.INK_SOFT) # 노트북 GPU 도움말 (하이브리드를 알아내면 그 안내가 대신, 빨강)
	gen.add_child(gfx_help)
	_motion_tab(tab_boxes["motion"])
	_keys_tab(tab_boxes["keys"])

	kick_row = _row(v, "내보내기")
	kick_row.visible = false
	kick_flow = HFlowContainer.new()
	kick_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kick_flow.add_theme_constant_override("h_separation", 12)
	kick_flow.add_theme_constant_override("v_separation", 6)
	kick_row.add_child(kick_flow)
	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 12)
	leave_btn = S.button("방 나가기", _leave, "leave", P.FS_S)
	btns.add_child(leave_btn)
	leave_note = S.note("나가면 이번 매치에서 빠집니다", P.FS_BODY, P.RED)
	leave_note.visible = false
	btns.add_child(leave_note)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btns.add_child(gap)
	btns.add_child(S.button("기본값", _reset_settings, "ghost", P.FS_S))
	btns.add_child(S.button("닫기", func(): visible = false, "go", P.FS_S))
	v.add_child(btns)
	View.changed.connect(func(k):
		if not is_inside_tree():
			return
		if k == "motionFlags":
			_show_motion()
		elif k == "third":
			_show_view()
		elif k in ["gfx", "lowGfx"]:
			_show_gfx.call_deferred())
	visible = false
	visibility_changed.connect(_on_shown)
	_show_gfx()
	_pick_tab("general")


# 스크롤 칸 안 여백: 종이 테·그림자가 칸 끝에서 안 잘리게
func _inset(c: Control) -> MarginContainer:
	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_theme_constant_override("margin_right", P.SCROLL_INSET.x)
	m.add_theme_constant_override("margin_top", P.SCROLL_INSET.y)
	m.add_theme_constant_override("margin_bottom", P.SCROLL_INSET.y)
	m.add_child(c)
	return m


# 한 줄: 이름 (제목 글꼴) + 칸들
func _row(parent: Node, text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var l := S.title(text, P.FS_S)
	l.custom_minimum_size.x = P.SET_LABEL_W
	row.add_child(l)
	parent.add_child(row)
	return row


func _slider(parent: Node, text: String, key: String, lo: float, hi: float, step: float, fmt: Callable) -> void:
	var row := _row(parent, text)
	var sl := HSlider.new()
	sl.min_value = lo
	sl.max_value = hi
	sl.step = step
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.focus_mode = Control.FOCUS_NONE
	S.style_slider(sl)
	row.add_child(sl)
	var val := S.title("", P.FS_S)
	val.custom_minimum_size.x = 60
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val)
	sl.value_changed.connect(func(x):
		val.text = fmt.call(x)
		View.set_setting(key, x))
	sliders[key] = [sl, val, fmt]


# 켬/끔 버튼 (앞에 이름 text 가 있으면 붙임)
func _toggle_in(row: HBoxContainer, key: String, text: String) -> void:
	if text != "":
		var gap := Control.new()
		gap.custom_minimum_size.x = 10
		row.add_child(gap)
		row.add_child(S.title(text, P.FS_S))
	var t := S.toggle(func(on): View.set_setting(key, on))
	row.add_child(t)
	checks[key] = t


func _show_view() -> void:
	S.choose(view_btns, bool(View.settings.get("third", false)))


# 화질: 자동·높음·보통·낮음 + 지금 실제 화질. 고르면 View.settings.gfx → world/gfx.gd 가 적용
func _gfx_row(parent: Node) -> void:
	var row := _row(parent, "화질")
	for c in WC.GFX_CHOICES:
		var id: String = c
		var b := S.button(WC.GFX_LABEL[c], func(): View.set_setting("gfx", id), "ghost", P.FS_S)
		gfx_btns[c] = b
		row.add_child(b)
	gfx_note = S.note("", P.FS_BODY, P.INK_SOFT)
	gfx_note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gfx_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	gfx_note.clip_text = true
	row.add_child(gfx_note)


func _show_gfx() -> void:
	var pick := Gfx.choice if not Gfx.plan.is_empty() else GC.migrate(View.settings) # 적용 노드가 정한 선택 (확인용 --gfx 포함)
	S.choose(gfx_btns, pick)
	gfx_note.text = ("지금 " + GC.level_text(pick, Gfx.plan).get_slice(" · ", 0)) if not Gfx.plan.is_empty() else ""
	_show_gpu_help()


# W32: 하이브리드 노트북을 알아냈으면 그 안내 (빨강, 줄바꿈), 아니면 도움말 한 줄
func _show_gpu_help() -> void:
	var warn: bool = Gfx.hint != ""
	gfx_help.text = Gfx.hint if warn else GC.GPU_HELP
	gfx_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if warn else TextServer.AUTOWRAP_OFF
	gfx_help.clip_text = not warn
	gfx_help.add_theme_color_override("font_color", P.RED if warn else P.INK_SOFT)


# 서버 주소: 늘 켜진 서버 (docs/remake/server.md) 의 주소를 붙여 넣음. 비우면 이 PC 서버. 그 아래 지금 붙은 곳
func _server_row(parent: Node) -> void:
	var row := _row(parent, "서버 주소")
	server_edit = S.line_edit("비우면 내 PC 서버 · 예: wss://주소", P.FS_BODY, 200)
	S.body(server_edit) # 주소는 본문 글꼴 (l·1·I 가 구별되게)
	server_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	server_edit.text_submitted.connect(func(_t): _save_server())
	row.add_child(server_edit)
	row.add_child(S.button("연결", _save_server, "ghost", P.FS_S))
	server_note = S.note("", P.FS_BODY, P.INK_SOFT)
	server_note.clip_text = true
	parent.add_child(server_note)


func _save_server() -> void:
	if Store.in_room():
		return
	var u := Net.clean_url(server_edit.text)
	if u == "" and server_edit.text.strip_edges() != "":
		_server_say("주소가 올바르지 않습니다. 예: wss://주소", P.RED)
		return
	Prefs.set_value("server", u)
	server_edit.text = u
	server_edit.release_focus()
	Net.switch_to(Net.pick_url({}, u, Net.BuildInfo.SERVER))
	_show_server()


func _server_say(t: String, c := P.INK_SOFT) -> void:
	if server_note.text != t:
		server_note.text = t
		server_note.add_theme_color_override("font_color", c)


# 지금 붙은 곳 한 줄 (창이 떠 있는 동안 계속). 고치는 중이면 '이상해요' 글을 덮지 않게 커서가 칸 안일 땐 그대로 둠
func _show_server() -> void:
	if server_edit == null:
		return
	server_edit.editable = not Store.in_room()
	if server_edit.has_focus():
		return
	var where: String = Net.server_name(Net.url)
	if Store.in_room():
		_server_say("지금: %s · 방에서 나가면 바꿀 수 있습니다" % where)
	elif Net.stopped != "":
		_server_say("지금: %s · %s" % [where, Net.stopped], P.RED)
	elif Net.is_open():
		_server_say("지금: %s · 연결됨" % where)
	else:
		_server_say("지금: %s · %s" % [where, "연결 안 됨" if Net.down() else "연결 중…"], P.RED if Net.down() else P.INK_SOFT)


# UI 크기 (core/ui_scale.gd): 자동 (창 크기에 맞춤) · 80~200% 고정
func _scale_row(parent: Node) -> void:
	var row := _row(parent, "UI 크기")
	for c in UiScale.CHOICES:
		var choice = c
		var b := S.button(UiScale.label(c), func(): _pick_scale(choice), "ghost", P.FS_S)
		scale_btns[UiScale.label(c)] = b
		row.add_child(b)


func _pick_scale(choice) -> void:
	View.set_setting("uiScale", choice)
	_show_scale() # (UI 좌표 높이가 바뀌면 탭 높이는 _process 가 다시 맞춤)


func _show_scale() -> void:
	S.choose(scale_btns, UiScale.label(View.settings.get("uiScale", "auto")))


# W49 모션 탭 (외부 몸 전용): 프리셋 셋 + 지금 상태 + 개별 토글. 고르면 다음 프레임부터
func _motion_tab(parent: VBoxContainer) -> void:
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 8)
	for pn in ["new", "old", "min"]:
		var id: String = pn
		var b := S.button(str(K.EXT_MOTION_PRESET_NAMES[pn]), func(): View.set_setting("motionFlags", K.preset_flags(id)), "ghost", P.FS_S)
		mo_btns[pn] = b
		prow.add_child(b)
	parent.add_child(prow)
	mo_status = S.note("")
	parent.add_child(mo_status)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 6)
	for n in MOTION_ORDER:
		var name: String = n
		var l := S.note(str(K.EXT_MOTION_LABELS[name]))
		l.custom_minimum_size.x = 190
		grid.add_child(l)
		var t := S.toggle(func(on):
			var d: Dictionary = (View.settings.get("motionFlags", {}) as Dictionary).duplicate()
			d[name] = on
			View.set_setting("motionFlags", d), P.FS_BODY)
		mo_checks[name] = t
		grid.add_child(t)
	parent.add_child(grid)
	mo_args = S.note("", P.FS_BODY, P.RED)
	mo_args.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(mo_args)


func _show_motion() -> void:
	var fl = View.settings.get("motionFlags", {})
	var pn: String = K.preset_of(fl)
	S.choose(mo_btns, pn)
	for n in mo_checks:
		S.set_toggle(mo_checks[n], bool((fl as Dictionary).get(n, true)) if fl is Dictionary else true)
	mo_status.text = "지금: %s · 게임 중 %s 키로 바로 전환" % [str(K.EXT_MOTION_PRESET_NAMES[pn]), Keys.key_label(PlayerInput.binds.get("motionToggle", "F6"))]
	var off: Array = K.arg_off_names()
	mo_args.text = ("실행 인자로 꺼짐: " + " · ".join(off.map(func(n): return str(K.EXT_MOTION_LABELS[n])))) if not off.is_empty() else ""
	mo_args.visible = not off.is_empty()


# 조작 키: 묶음 이름 + [행동 | 키 칸]
func _keys_tab(kt: VBoxContainer) -> void:
	var kh := HBoxContainer.new()
	var khint := S.note("칸을 누르고 새 키나 마우스 버튼을 누르세요 · Esc: 취소")
	khint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kh.add_child(khint)
	kh.add_child(S.button("키 기본값", _reset_keys, "ghost", P.FS_S))
	kt.add_child(kh)
	keys_scroll = ScrollContainer.new()
	keys_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	keys_grid = GridContainer.new()
	keys_grid.columns = 2
	keys_grid.add_theme_constant_override("v_separation", 6)
	keys_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	keys_scroll.add_child(_inset(keys_grid))
	kt.add_child(keys_scroll)
	S.style_scroll(keys_scroll)
	var group := ""
	for a in Keys.ACTIONS:
		if a.group != group:
			group = a.group
			var head := S.title(group, P.FS_S, P.RED)
			var side := Control.new()
			keys_grid.add_child(head)
			keys_grid.add_child(side)
			key_heads[group] = [head, side]
		var l := S.note(a.label)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		keys_grid.add_child(l)
		var id: String = a.id
		var b := S.pad(S.button("", func(): _listen(id), "ghost", P.FS_S), 9, 3) as Button
		b.custom_minimum_size.x = 190
		b.set_meta("kind", "ghost")
		key_btns[id] = b
		key_labels[id] = l
		keys_grid.add_child(b)
	dup_label = S.note("", P.FS_BODY, P.RED)
	dup_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	kt.add_child(dup_label)


func _pick_tab(id: String) -> void:
	tab = id
	for t in TABS:
		tab_scrolls[t[0]].visible = t[0] == id
	tab_btns["motion"].visible = Body.use_ext
	S.choose(tab_btns, id)
	if id == "motion":
		_show_motion()
	elif id == "keys":
		_show_binds()
	_fit_tabs()


# 캡처·테스트용: 탭 열기
func open_tab(id: String) -> void:
	_pick_tab(id)


func _on_shown() -> void:
	if not visible:
		listening = null
		return
	for key in sliders:
		sliders[key][0].set_value_no_signal(float(View.settings.get(key, 1.0)))
		sliders[key][1].text = sliders[key][2].call(float(View.settings.get(key, 1.0)))
	for key in checks:
		S.set_toggle(checks[key], bool(View.settings.get(key, false)))
	S.set_toggle(voice_btn, not bool(Prefs.get_value("voiceOff", false)))
	if server_edit != null:
		server_edit.text = str(Prefs.get_value("server", ""))
	leave_btn.visible = Store.in_room()
	_show_view()
	_show_gfx()
	_show_scale()
	_show_motion()
	_disarm()
	kick_id = null
	_kick_list()
	_show_binds()
	_pick_tab(tab if tab != "motion" or Body.use_ext else "general")


# 탭 높이 = TAB_NAT, 창이 짧으면 (창 − 탭 밖 틀) 만큼으로 줄임 (넘치면 그 탭 안이 스크롤). 탭을 바꿔도 창이 안 들썩임
func _fit_tabs() -> void:
	fit_h = get_viewport_rect().size.y if is_inside_tree() else 540.0
	var chrome := box.get_combined_minimum_size().y - stack.get_combined_minimum_size().y
	var h := clampf(fit_h - CHROME_PAD - chrome, TAB_MIN, TAB_NAT)
	for t in TABS:
		(tab_scrolls[t[0]] as Control).custom_minimum_size.y = h
	keys_scroll.custom_minimum_size.y = maxf(h - KEYS_OVER, 40.0)


# '정말 나가기' 풀기 (LEAVE_CONFIRM_MS 지나면·창을 다시 열면)
func _disarm() -> void:
	leave_note.visible = false
	leave_armed_at = -100000.0
	leave_btn.text = "방 나가기"
	S.style_button(leave_btn, "leave", P.FS_S)


func _process(_d: float) -> void:
	if visible and get_viewport_rect().size.y != fit_h:
		_fit_tabs()
	if visible:
		if kick_id != null and Time.get_ticks_msec() - kick_at > C.LEAVE_CONFIRM_MS:
			kick_id = null
		_kick_list()
		_show_server()
	if leave_armed_at > 0.0 and Time.get_ticks_msec() - leave_armed_at > C.LEAVE_CONFIRM_MS:
		_disarm()


# 판 중에 내보낼 수 있는 사람: 방장일 때 나 말고 사람만 (봇은 매치 밖에서만). 대기실·연습 방이면 없음
static func kick_targets(st: Dictionary, my_id, practice: bool) -> Array:
	if practice or st.is_empty() or my_id == null or st.get("hostId") != my_id or str(st.get("phase", "")) == "lobby":
		return []
	return st.get("players", []).filter(func(p): return p.id != my_id and not p.get("isBot", false) and not p.get("dummy", false))


func _kick_list() -> void:
	var list := kick_targets(Store.state, Store.my_id, bool(Store.room.get("practice", false)))
	var key := str(list.map(func(p): return [p.id, p.get("nick"), p.get("name")])) + str(kick_id)
	if key == kick_key:
		return
	kick_key = key
	kick_btns = {}
	for c in kick_flow.get_children():
		c.free()
	for p in list:
		var id = p.id
		var cell := HBoxContainer.new()
		cell.add_theme_constant_override("separation", 6)
		var nm := S.title(str(p.get("nick", "")) if str(p.get("nick", "")) != "" else str(p.get("name", "?")), P.FS_S)
		nm.custom_minimum_size.x = P.SET_KICK_NAME_W
		nm.clip_text = true
		cell.add_child(nm)
		var b := S.pad(S.button("정말?" if kick_id == id else "내보내기", func(): _kick(id), "armed" if kick_id == id else "leave", P.FS_S), 8, 3) as Button
		b.custom_minimum_size.x = P.SET_KICK_BTN_W
		cell.add_child(b)
		kick_btns[id] = b
		kick_flow.add_child(cell)
	kick_row.visible = not list.is_empty()
	_fit_tabs()


# 한 번 누르면 '정말?', LEAVE_CONFIRM_MS 안에 한 번 더 누르면 내보냄 (메시지는 대기실 표와 같음)
func _kick(id) -> void:
	if kick_id != id:
		kick_id = id
		kick_at = Time.get_ticks_msec()
	else:
		kick_id = null
		send_room.call({"type": "kick", "target": id})
	_kick_list.call_deferred() # 누른 버튼을 그 신호 안에서 지우지 않게


# 지금 방이 예전 판 (서버 TF_CLASSIC=1) 인가. 방 밖이면 만화 판으로 봄
static func classic_room(st: Dictionary) -> bool:
	return not st.is_empty() and st.get("comic", false) != true


# 안 쓰는 키는 줄째로 숨김 (묶음이 다 숨으면 소제목도)
func _show_rows(classic: bool) -> void:
	hidden_keys = [] if classic else Keys.CLASSIC_ONLY
	var used := {}
	for a in Keys.ACTIONS:
		var on: bool = not a.id in hidden_keys
		key_btns[a.id].visible = on
		key_labels[a.id].visible = on
		key_labels[a.id].text = _label_of(a.id)
		if on:
			used[a.group] = true
	for g in key_heads:
		for n in key_heads[g]:
			n.visible = used.has(g)


func _show_binds() -> void:
	_show_rows(classic_room(Store.state))
	var dup := Keys.conflicts(PlayerInput.binds, hidden_keys)
	for id in key_btns:
		var b: Button = key_btns[id]
		b.text = "키를 누르세요" if listening == id else Keys.key_label(PlayerInput.binds.get(id, ""))
		var kind: String = "on" if listening == id else ("dup" if dup.has(PlayerInput.binds.get(id, "")) else "ghost")
		if b.get_meta("kind", "ghost") != kind: # 모양이 바뀔 때만 다시 칠함
			b.set_meta("kind", kind)
			S.pad(S.style_button(b, kind, P.FS_S), 9, 3)
	var lines := []
	for code in dup:
		lines.append("%s: %s" % [Keys.key_label(code), " · ".join(dup[code].map(func(i): return _label_of(i)))])
	dup_label.text = ("겹치는 키 (둘 다 실행) · %s" % " / ".join(lines)) if not lines.is_empty() else ""


func _label_of(id: String) -> String:
	for a in Keys.ACTIONS:
		if a.id == id:
			return a.get("classic", a.label) if hidden_keys.is_empty() else a.label
	return id


func _listen(id: String) -> void:
	listening = null if listening == id else id # 기다리는 칸을 다시 누르면 취소
	_show_binds()


# 키를 기다리는 동안은 게임보다 먼저 가로챔 (Esc = 취소)
func _input(e: InputEvent) -> void:
	if listening == null or not visible:
		return
	if e is InputEventKey and e.pressed and not e.echo:
		get_viewport().set_input_as_handled()
		if e.physical_keycode == KEY_ESCAPE:
			listening = null
		else:
			_set_bind(listening, Keys.norm_code(Keys.event_code(e)))
		_show_binds()
	elif e is InputEventMouseButton and e.pressed:
		var code := Keys.event_code(e)
		if code != "":
			get_viewport().set_input_as_handled()
			_set_bind(listening, code)
			_show_binds()


func _set_bind(id: String, code: String) -> void:
	if code == "":
		return
	var b: Dictionary = PlayerInput.binds.duplicate()
	b[id] = code
	PlayerInput.set_binds(b)
	Keys.save_binds(b)
	listening = null


func _reset_keys() -> void:
	var b := Keys.default_binds()
	PlayerInput.set_binds(b)
	Keys.save_binds(b)
	_show_binds()


func _reset_settings() -> void:
	for kv in [["sens", 1.0], ["sfx", 1.0], ["music", 1.0], ["fov", C.FOV_DEFAULT], ["shadows", true], ["outline", true], ["gfx", "auto"], ["adaptRes", true], ["third", true], ["reducedMotion", false], ["uiScale", "auto"], ["motionFlags", K.preset_flags("new")]]:
		View.set_setting(kv[0], kv[1])
	Prefs.set_value("voiceOff", false) # (서버 주소는 설정이 아니라 어디로 붙을지라 안 지움)
	_on_shown()


# 방 나가기: 판 중이면 한 번 더 (LEAVE_CONFIRM_MS 안에), 아니면 바로
func _leave() -> void:
	var me := Store.me()
	var need := U.leave_needs_confirm(Store.phase(), bool(Store.room.get("practice", false)), me.get("alive", true))
	var now := Time.get_ticks_msec()
	if need and now - leave_armed_at > C.LEAVE_CONFIRM_MS:
		leave_armed_at = now
		leave_note.visible = true
		leave_btn.text = "정말 나가기"
		S.style_button(leave_btn, "armed", P.FS_S)
		return
	_disarm()
	visible = false
	Store.leave()
