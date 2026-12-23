# 플레이어 관리 (방장, 대기실 왼쪽 위): 사람마다 색 네모 · 이름 · (팀전이면 팀) · 관전/참가 · 내보내기, 팀전이면 맨 아래 '팀 섞기'. 팀전 켜기는 대기실 줄 (lobby.gd)
extends PanelContainer

const C := preload("res://core/config.gd")
const S := preload("res://ui/ui_style.gd")
const P := preload("res://ui/paper_config.gd")
const Coords := preload("res://core/coords.gd")
const Lobby := preload("res://ui/lobby.gd")

const TEAM_KO := {"red": "빨강", "blue": "파랑"}
const TEAM_COL := {"red": P.RED, "blue": P.BLUE}
const NAME_W := 132.0

var box: VBoxContainer
var title: Label
var grid: GridContainer
var shuffle: Button
var key := ""


func _ready() -> void:
	add_theme_stylebox_override("panel", S.paper("pane", 27, P.MID).pad(16, 12))
	visibility_changed.connect(func(): if visible and not S.reduced(): S.slide_in(self, -30.0))
	box = VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	add_child(box)
	title = S.title("", P.FS_M)
	box.add_child(title)
	grid = GridContainer.new()
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	box.add_child(grid)
	shuffle = S.button("팀 섞기", func(): Store.send_room({"type": "shuffleTeams"}), "ghost", P.FS_S)
	shuffle.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	box.add_child(shuffle)


func refresh(st: Dictionary) -> void:
	build(st, P.fit(get_viewport_rect().size))


# 표 만들기 (k = 화면 배율) — 테스트도 부름 (트리 밖)
func build(st: Dictionary, k: float) -> void:
	var ps: Array = st.players.duplicate()
	ps.sort_custom(func(a, b): return a.slot < b.slot)
	var team := bool(st.get("teamMode", false))
	var locked := Lobby.cover_left(st) >= 0 # 서버가 아직 우승 표지: 팀·관전·봇 내보내기를 안 받음
	var kk := JSON.stringify(ps.map(func(p): return [p.id, p.get("spectator"), p.get("nick"), p.get("team"), p.get("color"), p.get("away")])) + "|%s|%.3f|%s" % [team, k, locked]
	if kk == key:
		return
	key = kk
	position = P.LOBBY_LIST * k
	var fs := P.fs(P.FS_S, k)
	title.text = "모인 사람 %d/%d" % [ps.size(), int(C.MAX_PLAYERS)]
	title.add_theme_font_size_override("font_size", P.fs(P.FS_M, k))
	shuffle.visible = team
	shuffle.disabled = locked
	shuffle.add_theme_font_size_override("font_size", fs)
	for c in grid.get_children():
		c.free() # 바로 지움 (queue_free 면 한 프레임 동안 옛 칸까지 재서 판이 넓어짐)
	grid.columns = 5 if team else 4
	var btn := func(t: String, cb: Callable, kind := "ghost", off := locked) -> Button:
		var b: Button = S.pad(S.button(t, cb, kind, fs), 8 * k, 2)
		b.disabled = off
		return b
	for p in ps:
		var chip := Panel.new()
		chip.custom_minimum_size = Vector2(20, 24) * k
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var cb = S.paper("flat", int(p.id), [2.0, Vector2.ZERO])
		cb.fill = Coords.color(C.PLAYER_PALETTE[int(p.get("color", p.slot)) % C.PLAYER_PALETTE.size()])
		chip.add_theme_stylebox_override("panel", cb)
		grid.add_child(chip)
		var nm := str(p.get("nick", "")) if str(p.get("nick", "")) != "" else str(p.name)
		var who := S.title(nm + (" (자리 비움)" if p.get("away", false) else ""), fs, P.INK if not p.get("away", false) and not p.get("spectator", false) else P.INK_SOFT)
		who.custom_minimum_size.x = NAME_W * k
		who.clip_text = true
		grid.add_child(who)
		var id = p.id
		if team:
			var t := str(p.get("team", "red"))
			var tb: Button = btn.call(TEAM_KO.get(t, t), func(): Store.send_room({"type": "setTeam", "target": id, "team": "blue" if t == "red" else "red"}))
			tb.add_theme_color_override("font_color", TEAM_COL.get(t, P.INK) if not locked else P.INK_SOFT)
			grid.add_child(tb)
		var spec_on: bool = p.get("spectator", false)
		if p.get("isBot", false) and not spec_on: # 봇은 관전할 일이 없음 (내보내기만)
			grid.add_child(Control.new())
		else:
			grid.add_child(btn.call("참가로" if spec_on else "관전으로", func(): Store.send_room({"type": "spectate", "target": id, "on": not spec_on})))
		grid.add_child(btn.call("내보내기", func(): Store.send_room({"type": "kick", "target": id}), "leave", locked and p.get("isBot", false)) if p.id != Store.my_id else Control.new())
	reset_size() # 판 폭 = 내용 (줄어들 때도)
