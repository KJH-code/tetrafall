# 화면 뿌리 (CanvasLayer UI): 메뉴 · 대기실 쪽 · 플레이어 판 · 판 HUD · 결과 · 설정 · 화면 전환 (만화 칸 가르기) · 접속 글·핑.
# 지금 화면 = ui_calc.screen_of, 바뀌면 칸이 다 덮는 순간 뒤 화면을 바꿈
extends CanvasLayer
const Opts := preload("res://core/opts.gd")

const Prof := preload("res://core/prof.gd")
const Gate := preload("res://core/entry_gate.gd")

const C := preload("res://core/config.gd")
const S := preload("res://ui/ui_style.gd")
const P := preload("res://ui/paper_config.gd")
const Match := preload("res://ui/match_config.gd")
const U := preload("res://ui/ui_calc.gd")
const Portrait := preload("res://ui/portrait.gd")
const Coords := preload("res://core/coords.gd")
const Prefs := preload("res://ui/ui_prefs.gd")
const Baked := preload("res://ui/baked_panel.gd")

var menu: Control
var lobby: Control
var host_players: PanelContainer
var hud: Control
var hud_extra: Control # 판 HUD 나머지 (배너·경고·알림·콤보·이모트 바퀴·도움말·버프·아이템 칸 …)
var results: PanelContainer
var round_page: Control # 판 사이 쪽 (도장판·고르기)
var cover_page: Control # 우승 표지
var settings: Control
var wipe: Control
var status: Label
var status_box: PanelContainer # 상태 글 말칸 (연결 중·끊김일 때만)
var band_holder: Control # 위 점수 띠 자리 (대기실에선 숨김 — 승수는 매치 안에서만)
var ping: Label
var net_warn: Label # 렉·끊김 알림 (JS #netWarn: 핑 아래 빨강 칸)
var net_box: VBoxContainer
var shown := "" # 지금 보이는 화면 (menu·lobby·game·results)
var target := "" # 바뀌려는 화면 (슬래시가 덮으면 shown 이 됨)
var menu_since := -1.0 # 메뉴가 뜬 시각 (PORTRAIT_WARM_MS 뒤 카드 초상 미리 그리기)
var warmed := false
var covers_key := "" # View.covers 를 바뀔 때만 넣음


func _ready() -> void:
	layer = 10
	add_child(Portrait.new()) # 초상 그리기 (Portrait.inst)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	menu = load("res://ui/menu.gd").new()
	root.add_child(menu)
	# (W16) 내용이 드물게 바뀌는 큰 판은 그림만 구움 (ui/baked_panel.gd — 입력·초점은 그대로), --no-bake 면 예전처럼
	Baked.enabled = not Opts.args().has("--no-bake")
	lobby = load("res://ui/lobby.gd").new()
	var lb := Baked.wrap(lobby)
	root.add_child(lb)
	if lb != lobby: # 도는 3D 몸·그 위 이름 칸·버튼은 매 프레임 바뀌어 굽지 않음 (덮는 종이가 열리면 숨김)
		lb.live([lobby.stage_3d, lobby.cap_box, lobby.skill_btn], func(): return lobby.skill_card.visible or lobby.help_card.visible)
	host_players = load("res://ui/host_players.gd").new()
	root.add_child(Baked.wrap(host_players))
	hud = load("res://ui/hud.gd").new()
	root.add_child(hud)
	hud_extra = load("res://ui/hud_extra.gd").new()
	hud_extra.hud = hud
	root.add_child(hud_extra)
	# 위 점수 띠는 화면 뿌리로 (판 HUD 가 숨는 결과에도 보임)
	band_holder = Control.new()
	band_holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	band_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(band_holder)
	hud.score_panel.reparent(band_holder)
	hud.score_panel.visible = false
	cover_page = load("res://ui/cover_page.gd").new()
	root.add_child(cover_page)
	round_page = load("res://ui/round_page.gd").new() # 판 사이 쪽 — 점수 칸 위로 덮음
	root.add_child(round_page)
	results = load("res://ui/results.gd").new()
	root.add_child(results)
	status = S.title("연결 중...", P.FS_S)
	status_box = PanelContainer.new()
	status_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_box.add_theme_stylebox_override("panel", S.paper("note", 19, P.SMALL).pad(U.STATUS_PAD.x, U.STATUS_PAD.y))
	status_box.position = U.status_box_pos(false)
	status_box.add_child(status)
	root.add_child(status_box)
	root.add_child(make_net())
	settings = load("res://ui/settings.gd").new()
	root.add_child(Baked.wrap(settings))
	menu.open_settings.connect(func(): settings.visible = true)
	lobby.open_settings.connect(func(): settings.visible = true)
	wipe = load("res://ui/wipe.gd").new()
	root.add_child(wipe)
	wipe.covered.connect(func(): _show(target))
	Net.status_changed.connect(func(t):
		status.text = t
		status_box.reset_size()) # 글이 짧아지면 받침도 줄임
	PlayerInput.ui_action.connect(_on_action)
	_show(_screen_now())


# 가운데 위 알림 칸들 (hud_extra top_box: 아이템 시계·배너·이벤트 띠·경고·토스트) 의 화면 사각형 — 판 중 상태 글 받침이 피함 (ui_calc status_box_pos).
# 시계 줄·토스트 줄은 폭이 판 전체라 그 안의 보이는 칸으로
func _top_rects() -> Array:
	var out: Array = []
	if not hud_extra.visible or not (hud_extra.get("top_box") is Control):
		return out
	for c in (hud_extra.get("top_box") as Control).get_children():
		if not (c is Control and c.visible):
			continue
		for x in (c.get_children() if c is BoxContainer else [c]):
			if x is Control and x.visible and x.size.y > 0.0:
				out.append((x as Control).get_global_rect())
	return out


# 판 중 상태 글 받침이 피할 칸 전부: 가운데 위 알림 칸 + 'status_avoid' 무리 (연습 방 왼쪽 위 힌트·연습 창 — practice.gd avoid_rects,
# 튜토리얼 진행 띠 — tutorial_ui.gd avoid_rects: 문구가 두 줄이면 띠가 상태 글 자리까지 내려옴)
# + 가운데 '화면을 클릭하면 조작 시작' (hud_extra center: 마우스가 풀리면 — 연습 창을 열면 — 뜸. 작은 화면에서 연습 창 옆으로 비킨 받침 바로 아래에 옴)
func _avoid_rects() -> Array:
	var out := _top_rects()
	var center = hud_extra.get("center")
	if hud_extra.visible and center is Control and center.visible and center.size.y > 0.0:
		out.append((center as Control).get_global_rect())
	for n in get_tree().get_nodes_in_group("status_avoid"):
		out.append_array(n.call("avoid_rects"))
	return out


# 아래 HUD 칸 (사람 판 줄·F·R 칸·내 %·관전 안내) 의 화면 사각형 — 받침이 이 위까지만 내려감 (ui_calc status_room)
func _bottom_rects() -> Array:
	var out: Array = []
	if not hud.visible:
		return out
	for k in ["cards_row", "skills", "damage_label", "spec_label"]:
		var c = hud.get(k)
		if c is Control and c.visible and c.size.y > 0.0:
			out.append((c as Control).get_global_rect())
	return out


# 만화 판에서는 옛 모션이 없어 무시 (설정 창에서도 숨긴 키 — core/keys.gd CLASSIC_ONLY)
func _on_action(id: String, pressed: bool) -> void:
	if id == "motionToggle" and pressed and preload("res://ui/settings.gd").classic_room(Store.state):
		motion_toggle()


# W49 판 중 단축키 (기본 F6): 새 모션 ↔ 옛 모션을 바로 바꿔 같은 순간을 눈으로 비교. 새 모션이면 옛 모션으로, 그 밖이면 새 모션으로. 알림 한 줄
func motion_toggle() -> String:
	var K := preload("res://chars/chars_config.gd")
	var pn := K.toggled_preset(View.settings.get("motionFlags"))
	View.set_setting("motionFlags", K.preset_flags(pn))
	if hud_extra != null:
		hud_extra.toast("모션: %s" % str(K.EXT_MOTION_PRESET_NAMES[pn]), "good" if pn == "new" else "")
	return pn


func reduced() -> bool:
	return bool(View.settings.get("lowGfx", false)) or bool(View.settings.get("reducedMotion", false))


func _screen_now() -> String:
	var st := Store.state
	if not Store.in_room() or st.is_empty():
		return "menu"
	# 판 끝 연출 단계 (shared/victory.js — G1 카메라가 View.victory_stage 에 넣음): slow·closeup 동안은 판 화면 그대로 (승자 클로즈업을 안 가림),
	# results 부터 결과 표, lobby 면 대기실 판 (JS overStage·resultsHeroNow·closeupNow)
	var stage := over_stage()
	var m: Dictionary = st.get("match") if st.get("match") is Dictionary else {}
	var ms := str(m.get("stage", "")) if stage != "lobby" or not m.is_empty() else ""
	if ms == "cover" and cover_page != null and cover_page.closed: # '대기실로' 를 누른 사람
		return "lobby"
	return U.screen_of(true, str(st.phase), stage != "lobby", stage == "slow" or stage == "closeup", ms)


static func over_stage() -> String:
	var st := Store.state
	if st.is_empty() or st.get("phase") != "over" or Store.room.get("practice", false):
		return "lobby"
	return str(View.victory_stage)


var relock := false # 다른 화면에서 판으로 옴 (판 사이 쪽·대기실·연습 들어감): 막던 것이 풀리는 대로 마우스를 잡음 (첫 스냅샷은 메뉴가 막고 있어 PlayerInput 이 못 잡음)


# 웹에서 브라우저가 마우스 잡기를 거절했으면 PlayerInput 은 잡힌 줄 알고 있어 (키보드가 되게) 클릭이 주먹으로만 감 → 그 클릭은 '클릭하면 계속' 으로 씀
func _input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT and U.click_relocks(PlayerInput.locked, hud_extra.mouse_held(), PlayerInput.ui_blocking, shown):
		PlayerInput.lock_mouse(true)
		get_viewport().set_input_as_handled()


func _show(screen: String) -> void:
	relock = screen == "game" and shown != "game"
	if screen == "menu" and shown != "menu":
		menu_since = Time.get_ticks_msec()
	shown = screen
	target = screen
	menu.visible = screen == "menu"
	lobby.visible = screen == "lobby"
	host_players.visible = false
	hud.visible = screen == "game"
	hud_extra.visible = screen == "game"
	if band_holder != null:
		band_holder.visible = screen != "lobby"
	results.visible = screen == "results"
	if band_holder != null and screen in ["between", "cover"]: # 쪽이 덮음 — 점수 칸은 치움
		band_holder.visible = false
	if screen != "cover" and cover_page != null:
		if cover_page.closed: # '대기실로' 를 눌러 먼저 감: 표지만 치우고, 서버의 표지가 끝날 때까지 누른 것은 기억
			cover_page.visible = false
		else:
			cover_page.leave()
	if screen == "menu":
		hud.score_panel.visible = false


# 접속 표시 (세로 줄, 오른쪽 맞춤): 핑 칸 (작은 말칸, 렉이면 노랑·빨강) + 렉·끊김 알림 칸. 자리는 _net_draw. 테스트도 부름
func make_net() -> VBoxContainer:
	net_box = VBoxContainer.new()
	net_box.add_theme_constant_override("separation", 6)
	net_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	net_box.z_index = 5
	ping = S.title("", P.FS_MIN)
	net_warn = S.title("", P.FS_S, P.PAPER)
	for it in [[ping, "pane", 10, 2], [net_warn, "danger", 14, 4]]:
		it[0].size_flags_horizontal = Control.SIZE_SHRINK_END
		it[0].add_theme_stylebox_override("normal", S.paper(it[1], 5, [2.0, Vector2.ZERO]).pad(it[2], it[3]))
		net_box.add_child(it[0])
	net_warn.visible = false
	return net_box


# client/net.js draw (+ reconnect 동안 '연결 끊김 · 다시 연결 중 n'): 핑 글·색 단계, 알림 글
func _net_draw() -> void:
	var v: Dictionary = Net.meter.view(Net.now_ms())
	var pt := "핑 " + Net.ping_value() # 다시 붙는 중이면 지난 핑 대신 '핑 끊김' (끊김 글은 아래 알림 칸)
	var look := U.net_look(str(v.level))
	var w := Net.warn_text()
	if Net.reconnecting:
		w = Net.ping_text() # '연결 끊김 · 다시 연결 중 N' (첫 시도 전엔 숫자 없이 — net.gd ping_text)
	elif Net.ever_open and not Net.is_open():
		w = "연결 끊김"
	var vp := get_viewport().get_visible_rect().size
	# 바뀔 때만 (W15: 글자 색 덮어쓰기·칸 바탕색·reset_size 를 프레임마다 — 테마 바뀜 알림·다시 배치가 판 중 HUD 비용의 절반이던 것)
	var key := [pt, look.fg, look.bg, w, vp, shown]
	if key == _net_key:
		return
	_net_key = key
	ping.text = pt
	S.ov_color(ping, "font_color", look.fg)
	var sb = ping.get_theme_stylebox("normal")
	if sb.fill != look.bg:
		sb.fill = look.bg
		ping.queue_redraw()
	ping.visible = not shown in ["menu", "between", "cover"] # 메뉴·판 사이 쪽·표지는 조용하게 (끊기면 알림 칸·상태 글)
	net_warn.text = w
	net_warn.visible = w != ""
	net_box.reset_size()
	net_box.position = U.net_pos(vp, net_box.size.x) if shown != "lobby" else U.net_pos_lobby(vp, net_box.size.y)
	if shown in ["between", "cover"]: # 오른쪽 위 폭탄·'제 N 권' 아래로
		net_box.position.y = Match.PAGE.net_y * P.fit(vp)
	hud.feed_drop = net_warn.size.y + 6.0 if net_warn.visible else 0.0 # 킬 말칸은 렉 알림 아래로


var _net_key := []


func _process(_d: float) -> void:
	var _pt := Prof.now() # 성능 구간 (--perf-log 만, core/prof.gd)
	_prof_process(_d)
	Prof.add("ui (HUD)", _pt)


func _prof_process(_d: float) -> void:
	_net_draw()
	_put_covers()
	if not warmed and shown == "menu" and menu_since >= 0.0 and Time.get_ticks_msec() - menu_since >= C.PORTRAIT_WARM_MS and Portrait.inst != null:
		warmed = true
		Portrait.inst.warm(Coords.color(C.PLAYER_PALETTE[int(Prefs.get_value("color", 0)) % C.PLAYER_PALETTE.size()]))
	# 메뉴·대기실·결과·설정이 떠 있거나 글자 칸에 커서가 있으면 게임 키·마우스 잡기를 막음 (판 중 HUD 는 안 막음)
	var focus := get_viewport().gui_get_focus_owner()
	# 다른 화면 (연습 창·튜토리얼 창) 은 'ui_blocker' 무리 + blocking() — 여기서 한 번에 정해야 서로 덮어쓰지 않음
	var others := get_tree().get_nodes_in_group("ui_blocker").any(func(n): return bool(n.call("blocking")))
	PlayerInput.ui_blocking = settings.visible or shown in ["menu", "lobby", "results", "between", "cover"] or focus is LineEdit or others
	if relock and shown == "game":
		relock = false
		if Store.phase() in ["countdown", "playing"] and not PlayerInput.locked and PlayerInput._can_auto_capture():
			PlayerInput.lock_mouse(true) # 웹은 브라우저가 거절할 수 있음 — 그때는 '클릭하면 계속' 말칸 (hud_extra.gd), 키보드는 그대로 됨
	PlayerInput.typing = focus is LineEdit or focus is TextEdit
	status_box.visible = not Net.is_open() # 연결 중·끊김 글만 (판 시간은 HUD)
	# 판 중엔 판 시간 아래, 가운데 위 알림·튜토리얼 띠·연습 힌트·연습 창과 겹치면 그 아래 (아래 HUD 에 닿으면 그 옆)
	status_box.position = U.status_box_pos(hud.visible, status_box.size, _avoid_rects(), U.status_room(get_viewport().get_visible_rect().size, _bottom_rects()))
	var now := _screen_now()
	if now != target:
		var kind = U.wipe_kind(target, now)
		target = now
		if kind == null or not wipe.play(kind, reduced()):
			_show(now)
	var st := Store.state
	# 판들은 새 스냅샷이 왔을 때·화면 크기·화면이 바뀌었을 때·REFRESH_MS 마다만 다시 계산 (웹은 매 프레임 다시 만드는 비용이 큼 — 스냅샷 30Hz 보다 자주 볼 게 없음)
	var vp := get_viewport().get_visible_rect().size
	var tnow := Time.get_ticks_msec()
	if not is_same(st, _drawn_state) or vp != _drawn_vp or shown != _drawn_screen or tnow - _drawn_at >= REFRESH_MS:
		_drawn_state = st
		_drawn_vp = vp
		_drawn_screen = shown
		_drawn_at = tnow
		_refresh_panels(st)
	elif _panel_late: # W53: 문이 미룬 조각 (입장 첫 바퀴) 만 다음 프레임에
		_refresh_panels(st, false)


const REFRESH_MS := 100
var _drawn_state = null
var _drawn_vp := Vector2.ZERO
var _drawn_screen := ""
var _drawn_at := 0


# 화면 판 갱신 구간 (히치 로거 --hitch·F3 가 켜졌을 때만 — --budget 의 분류 합에 겹쳐 세지 않게)
func _pn() -> int:
	return Prof.now() if Prof.hitch else 0


func _pa(name: String, t0: int) -> void:
	if Prof.hitch:
		Prof.add(name, t0)


# W53: 대기실 판 첫 갱신을 둘로 나눠 (A = 점수 띠 + 대기실 판, B = 방장 판 + 얼굴 데우기 + HUD 카드 미리 만들기) 입장 첫 바퀴 (Gate.entered 거짓) 동안
# 큰 일 문 (Gate) 을 거침 — 한 프레임에 월드 조각 (소품·몸 만들기 8~12ms) 과 HUD 첫 갱신 (A+B 11~13ms) 이 겹쳐 25ms 를 넘던 것. 못 돈 조각은 다음 프레임에 (_panel_late).
# 첫 바퀴가 끝나면 (평소 100ms 갱신) 문 없이 한 번에. 끄기 --no-panel-split
var _panel_a := true # 이번 갱신에서 A 가 아직 남음 (미룬 것)
var _panel_b := true
var _panel_late := false # 미룬 조각이 있어 다음 프레임에 다시


func _panel_gate(name: String) -> bool:
	return Gate.entered or not Gate.on() or Gate.no_split("panel") or Gate.ok(name)


func _vp_size() -> Vector2: # 트리 밖 (테스트) 이면 기본 창
	return get_viewport().get_visible_rect().size if is_inside_tree() else Vector2(1280, 720)


func _refresh_panels(st: Dictionary, fresh := true) -> void:
	if fresh:
		_panel_a = true
		_panel_b = true
	_panel_late = false
	var t := _pn() # W42: 화면 판마다 구간 (--hitch·--perf-log 일 때만)
	if shown == "game" and not st.is_empty():
		hud.refresh(st)
		_pa("panel ·HUD refresh", t)
		t = _pn()
		hud_extra.refresh(st)
		_pa("panel ·HUD extra refresh", t)
	if round_page != null and not st.is_empty():
		round_page.refresh(st)
	if cover_page == null:
		pass
	elif shown == "cover" and not st.is_empty():
		cover_page.refresh(st, _vp_size())
	elif cover_page.on and not (st.get("match") is Dictionary and str(st.match.get("stage", "")) == "cover"):
		cover_page.leave() # 표지가 끝남 (새 매치·대기실)
	if shown == "results" and not st.is_empty():
		results.refresh(st)
		_pa("panel ·results refresh", t)
	t = _pn()
	if shown == "results" and not st.is_empty():
		hud.score_band(st, _vp_size(), true) # 판 사이 위 점수 띠 (JS body.ui-dark #score)
		_pa("panel ·score band", t)
	if shown == "lobby" and not st.is_empty():
		if _panel_a:
			if _panel_gate("ui.panel.a"):
				var ta := Gate.t()
				t = _pn()
				hud.score_band(st, _vp_size(), true)
				_pa("panel ·score band", t)
				t = _pn()
				lobby.refresh(st)
				_pa("panel ·lobby refresh", t)
				Gate.done("ui.panel.a", ta)
				_panel_a = false
			else:
				_panel_late = true
		if _panel_b and not _panel_late:
			if _panel_gate("ui.panel.b"):
				var tb := Gate.t()
				t = _pn()
				hud.warm_faces(st)
				_pa("panel ·lobby warm faces", t)
				if Gate.ok("ui.hud") and not Opts.args().has("--no-hud-prebuild"): # W42: 판 HUD 카드 8장을 숨은 채 한 장씩 (판 시작 때 만들던 것)
					var tp := Gate.t()
					hud.prebuild_cards(st, _vp_size())
					Gate.done("ui.hud", tp)
					_pa("panel ·HUD card prebuild", tp)
				var host: bool = st.get("hostId") == Store.my_id
				host_players.visible = host
				if host:
					t = _pn()
					host_players.refresh(st)
					_pa("panel ·host players refresh", t)
				Gate.done("ui.panel.b", tb)
				_panel_b = false
			else:
				_panel_late = true


# Enter: 대기실·판 끝에 방장이면 시작 (판 중 Enter 는 블록 하드드롭이라 PlayerInput 이 가짐)
func _unhandled_key_input(e: InputEvent) -> void:
	if not (e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_ENTER):
		return
	var st := Store.state
	if get_viewport().gui_get_focus_owner() is LineEdit or settings.visible or st.is_empty() or st.get("hostId") != Store.my_id or not st.get("canStart", false):
		return
	if st.phase == "lobby" or st.phase == "over":
		Store.send_room({"type": "start"})
		get_viewport().set_input_as_handled()


# 보이는 판의 화면 사각형 → View.covers (그 안의 3D 머리 위 이름표는 G1 이 숨김 — 대기실 이름표가 판과 겹치던 것).
# 대기실 판·플레이어 관리·결과 판·설정 창·Tab 점수표·부활 판. 바뀔 때만 넣음. View 에 covers 가 없는 판이면 set 이 그냥 무시
func _put_covers() -> void:
	var rects: Array = []
	var list: Array = [lobby, host_players, results, settings, hud.get("board"), hud.get("respawn")]
	for c in list:
		if c is Control and (c as Control).is_visible_in_tree():
			rects.append((c as Control).get_global_rect())
	var k := str(rects)
	if k == covers_key:
		return
	covers_key = k
	View.set("covers", rects)
