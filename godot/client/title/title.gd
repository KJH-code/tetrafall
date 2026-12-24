# 메뉴·대기실 뒤 3D 그림 (옛 타이틀 장면 자리 — 2026-12-23 재혁: 타이틀 없이 바로 메뉴). 켜는 때 = 헤드리스 아님 && (방 밖 || 판 사이 대기실, 연습 방 아님).
# world/roof_stage.gd 가 있으면 그 옥상 (메뉴 = 닌자·탱크 고정, 대기실 = 온 사람들), 없으면 ui/paper_sky.gdshader 를 화면 가득.
# 노드 이름 "Title" 과 active_changed 는 main.gd·자동 조종이 씀. 옛 타이틀 장면 (title_scene.gd …) 은 아무도 안 부름
extends Node

signal active_changed(on: bool) # 켜짐/꺼짐 — main.gd 가 판 (world) 을 숨김/보임

const C := preload("res://core/config.gd")
const Coords := preload("res://core/coords.gd")
const P := preload("res://ui/paper_config.gd")
const Kit := preload("res://ui/paper_kit.gd")
const STAGE := "res://world/roof_stage.gd"
const SKY_LAYER := -1 # 3D 바로 위, 화면 판 (ui 10) 아래
const STEP_MAX := 0.1
const HOLD_MAX_MS := 4000.0 # 판이 안 지어져도 (느린 기계·이상한 상태) 무대를 이만큼만 붙듦
const WARM_HOLD_MS := 1200.0 # 재질 미리 그리기가 덜 끝났으면 무대를 붙든 채 이만큼까지 마저 함 (남은 것은 카운트다운에서)
const THEME := "meadow" # 테마를 묻는 옛 곳 (소리 묶음 차례·미리 그리기) 에 줄 값

var stage: Node3D = null
var sky: CanvasLayer = null
var screen := "" # 지금 켜 둔 화면 ("" 꺼짐 · "menu" · "lobby")
var people_key := ""
var prev_cam: Camera3D = null
var headless := false
var last_ms := 0 # 직전 프레임 시각
var hold_ms := -1.0 # 판으로 넘어가려고 무대를 붙들기 시작한 뒤 지난 ms (−1 = 안 붙듦)


func _init() -> void:
	name = "Title"


func _ready() -> void:
	headless = DisplayServer.get_name() == "headless"
	View.menu_theme = THEME
	View.changed.connect(func(k): # 화질이 바뀌면 옥상을 그 화질로 다시
		if k == "lowGfx" and stage != null:
			_drop())


# 지금 켜야 할 화면 ("" = 끔)
static func want(in_room: bool, phase: String, practice: bool) -> String:
	if not in_room:
		return "menu"
	return "lobby" if phase == "lobby" and not practice else ""


func _process(dt: float) -> void:
	var w := "" if headless else want(Store.in_room(), Store.phase(), bool(Store.room.get("practice", false)) or bool(Store.room.get("tutorial", false)))
	var now := Time.get_ticks_msec() # 실제 시계: 엔진이 느린 프레임의 dt 를 50ms 로 잘라서 (max_physics_steps_per_frame) dt 로 세면 상한이 몇 배로 늘어남
	var gone := float(now - last_ms)
	last_ms = now
	if hold(w, gone):
		pass
	elif w != screen:
		_drop()
		if w != "":
			_make(w)
	if stage == null:
		return
	if screen == "lobby" and w == "lobby":
		_people(Store.state.get("players", []))
	stage.call("step", minf(dt, STEP_MAX))


# 판으로 넘어갈 때 무대를 붙들어 둠 (R2): 판은 여러 프레임에 나눠 지어지고 그동안 카메라도 원점에 있어, 바로 치우면 빈 하늘·지붕 속 (까만 화면) 이 비침.
# 판이 다 지어지고 (View.world_ready) 화면 전환이 다 덮은 뒤 (View.covering 이 꺼짐) 에 치움. 돌려줌: 아직 붙드는 중
func hold(w: String, ms: float) -> bool:
	if w != "" or screen == "" or stage == null:
		_hold_end()
		return false
	if hold_ms < 0.0:
		hold_ms = 0.0
		View.world_ready = false
		View.opening = true
		return true
	hold_ms += ms
	if hold_ms < HOLD_MAX_MS and (not View.world_ready or View.covering or (View.warming and hold_ms < WARM_HOLD_MS)):
		return true
	_hold_end()
	return false


func _hold_end() -> void:
	hold_ms = -1.0
	View.opening = false


func _make(w: String) -> void:
	screen = w
	if ResourceLoader.exists(STAGE):
		stage = load(STAGE).new()
		add_child(stage)
		stage.call("setup", {"screen": w, "low": bool(View.settings.get("lowGfx", false))})
		prev_cam = get_viewport().get_camera_3d()
		var cam = stage.get("cam")
		if cam is Camera3D:
			var we := stage.find_children("*", "WorldEnvironment", true, false)
			if cam.environment == null and not we.is_empty(): # 숨긴 판의 WorldEnvironment 도 살아 있어 둘 중 먼저 것이 이김 → 카메라에 직접 물림
				cam.environment = (we[0] as WorldEnvironment).environment
			cam.make_current()
	else:
		sky = CanvasLayer.new()
		sky.layer = SKY_LAYER
		sky.add_child(Kit.sky())
		add_child(sky)
	active_changed.emit(true)


func _drop() -> void:
	if screen == "":
		return
	screen = ""
	people_key = ""
	_hold_end()
	if stage != null:
		stage.queue_free()
	if sky != null:
		sky.queue_free()
	stage = null
	sky = null
	if prev_cam != null and is_instance_valid(prev_cam):
		prev_cam.make_current()
	prev_cam = null
	active_changed.emit(false)


# 대기실 옥상에 설 사람 (바뀔 때만): [{id, char, color}] — color 는 Color
func _people(players: Array) -> void:
	var list := people_of(players)
	var k := str(list)
	if k == people_key:
		return
	people_key = k
	stage.call("set_people", list)


static func people_of(players: Array) -> Array:
	var out := []
	for p in players:
		if p.get("spectator", false) or p.get("dummy", false):
			continue
		out.append({"id": int(p.id), "char": preload("res://chars/hats.gd").look(str(p.get("char", P.CHAR_FALLBACK)), p.get("hat")), "color": Coords.color(C.PLAYER_PALETTE[int(p.get("color", p.get("slot", 0))) % C.PLAYER_PALETTE.size()])})
	return out
