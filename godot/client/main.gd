# 시작 씬 (G0). 명령줄 (-- 뒤) 또는 웹 주소로 접속하고, 화면 묶음 씬을 붙임 (godot/PLAN.md 7절):
#   world/world.tscn (G1 판 그리기) 이 있으면 그것, 없으면 core/dev_view.gd (상자 그림)
#   ui/ui.tscn (G4 메뉴·HUD) 이 있으면 그것, 없으면 core/dev_ui.gd (개발용 버튼)
#   audio/audio.tscn (G5 소리) 이 있으면 붙임
# 옵션: --server ws://주소 (기본 ws://127.0.0.1:3000, 웹은 페이지 주소) · --room 코드 (바로 들어감) · --name 이름 · --profile 이름 (자리 토큰 저장 나눔)
#   성능 재연 (W12): --rec <파일> (판을 녹화) · --replay <파일> (서버 없이 같은 판을 다시 돌려 잼, core/replay.gd)
#   자동 확인: --auto host|guest [--bots N] [--drop-at 초] [--quit-after-rounds N] [--quit-after 초] [--shot 파일.png --shot-after 초]
extends Node
const Opts := preload("res://core/opts.gd")

const C := preload("res://core/config.gd")
const AutoPilot := preload("res://core/autopilot.gd")
const Seat := preload("res://core/seat.gd")

var args := {}
var world_on := true # 판을 보이는 중 (메뉴·대기실에선 거짓)


func _boot(what: String) -> void: # W41 --boot-log: 켜는 동안 단계별 ms (엔진 시작부터)
	if args.has("boot-log"):
		print("[켜기] %6.0fms  %s" % [Time.get_ticks_msec(), what])


var _boot_frames := 0
var _boot_last := 0.0


func _process(_dt: float) -> void: # W53 --boot-log: 켠 뒤 첫 프레임들의 사이 시간 (렌더·셰이더 컴파일 포함) 과 스크립트 ms (웹 첫 화면이 어디서 걸리는지)
	if _boot_frames >= 12 or not args.has("boot-log"):
		set_process(false)
		return
	var now := float(Time.get_ticks_msec())
	_boot("프레임 %d  사이 %.0fms  스크립트 %.1fms" % [_boot_frames, now - _boot_last, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0])
	_boot_last = now
	_boot_frames += 1


func _ready() -> void:
	args = parse_args(Opts.args())
	_boot("main _ready 시작")
	if Opts.web():
		# 웹: 주소 뒤 ?room=코드&server=ws://…&auto=host&bots=3 … 를 명령줄 옵션처럼 (값 없는 건 true)
		var q = JSON.parse_string(str(JavaScriptBridge.eval("JSON.stringify(Object.fromEntries(new URLSearchParams(location.search)))", true)))
		if typeof(q) == TYPE_DICTIONARY:
			for k in q:
				args[k] = q[k] if str(q[k]) != "" else true
	var skip_x := str(args.get("skip", "")) # W53 측정용: --skip world,title,ui (웹 ?skip=…) 로 그 묶음을 안 붙임 — 첫 프레임 비용이 어디서 나는지 가르기
	var world := _scene_or("res://world/world.tscn", "res://core/dev_view.gd") if not "world" in skip_x else Node.new()
	_boot("world 불러옴")
	add_child(world)
	_boot("world 추가")
	if not "title" in skip_x: # 메뉴·대기실 뒤 옥상 그림: 켜져 있는 동안 판 (world) 은 숨김 (빛·이름표가 섞이지 않게)
		var title: Node = load("res://title/title.gd").new()
		title.active_changed.connect(func(on): _show_world(world, not on))
		add_child(title)
	_boot("title 추가")
	if not "ui" in skip_x: add_child(_scene_or("res://ui/ui.tscn", "res://core/dev_ui.gd"))
	_boot("ui 추가")
	for g6 in ["res://ui/perf.gd", "res://ui/practice.gd", "res://ui/tutorial_ui.gd", "res://world/tutorial_mark.gd"]: # G6: F3 성능 표시·연습 창·튜토리얼 (띠·목표 칸 빛)
		if ResourceLoader.exists(g6):
			add_child(load(g6).new())
	_boot("F3·연습·튜토리얼 추가")
	if not args.has("replay"): # W48 성능·모션 보고서: 방 안에서 프레임 간격·히치 태그를 모아 결과 화면 버튼·F4 로 복사 (core/report.gd). 재연 (성능 측정) 에선 안 붙임
		add_child(load("res://core/report.gd").new())
		add_child(load("res://ui/report_ui.gd").new())
	if ResourceLoader.exists("res://audio/audio.tscn"):
		add_child(load("res://audio/audio.tscn").instantiate())
	_boot("audio 추가")
	Seat.profile = str(args.get("profile", ""))
	if args.has("room"):
		Store.pending_code = str(args.room).to_upper()
	if args.has("auto"):
		var ap := AutoPilot.new()
		ap.args = args
		add_child(ap)
	if args.has("nan-hunt"): # W49 뼈 NaN·영 스케일이 처음 생기는 곳 추적 (tools/nan_hunt.gd, 재연·판 중 둘 다)
		var nh: Node = load("res://tools/nan_hunt.gd").new()
		nh.args = args
		add_child(nh)
	if args.has("rec") or args.has("replay"): # 성능 재연 (W12, core/replay.gd): 녹화는 판과 같이, 재연은 서버 없이
		var rp: Node = load("res://core/replay.gd").new()
		rp.args = args
		add_child(rp)
		if args.has("replay"):
			return
	if args.has("soak") and ResourceLoader.exists("res://tools/soak.gd"): # W50 스트레스·장시간 시험 (tools/soak.gd, 서버 필요 — tools/soak.mjs)
		var sk: Node = load("res://tools/soak.gd").new()
		sk.args = args
		add_child(sk)
	if args.has("motion-qa"): # W44 판 중 가벼운 모션 QA (팝 카운터만, 한 판 끝에 user://motion_qa.txt)
		var qa: Node = load("res://core/motion_qa.gd").new()
		qa.args = args
		add_child(qa)
	Net.start(Net.default_url(args))


# 판을 숨김/보임. CanvasLayer (머리 위 이름표 등) 는 부모 Node3D 를 숨겨도 그대로 보여서 같이
# (숨긴 동안 스스로 켜지는 층 — 1인칭 팔 — 은 다시 끄고, 돌아올 때 주인의 on 을 따름)
func _show_world(world: Node, on: bool) -> void:
	world_on = on
	world.set("visible", on)
	for l: CanvasLayer in world.find_children("*", "CanvasLayer", true, false):
		if not l.has_meta("title_watch"):
			l.set_meta("title_watch", true)
			l.visibility_changed.connect(func(): if not world_on and l.visible: _hide_layer(l), CONNECT_DEFERRED) # 신호 안에서 바로 끄면 엔진이 다시 켬
		if not on and l.visible:
			_hide_layer(l)
		elif on and l.has_meta("title_hid"):
			l.remove_meta("title_hid")
			var own = l.get_parent().get("on")
			l.visible = own if own is bool else true


func _hide_layer(l: CanvasLayer) -> void:
	l.set_meta("title_hid", true)
	l.visible = false


func _scene_or(scene_path: String, fallback_script: String) -> Node:
	if ResourceLoader.exists(scene_path):
		return load(scene_path).instantiate()
	var n: Node = load(fallback_script).new()
	n.name = fallback_script.get_file().get_basename()
	return n


static func parse_args(list: PackedStringArray) -> Dictionary:
	var out := {}
	var i := 0
	while i < list.size():
		var a := list[i]
		if a.begins_with("--"):
			var k := a.substr(2)
			if i + 1 < list.size() and not list[i + 1].begins_with("--"):
				out[k] = list[i + 1]
				i += 1
			else:
				out[k] = true
		i += 1
	return out
