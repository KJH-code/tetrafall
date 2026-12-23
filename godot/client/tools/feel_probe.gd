# 손맛 재기 (N1): 누른 것이 화면·소리·몸·맞음으로 돌아오는 데 걸린 시간과, 예측을 고친 크기. 서버가 필요하고 화면은 없어도 됨 (소리는 '틀었는가' 만).
#   godot --headless --path godot/client -s res://tools/feel_probe.gd -- --server ws://localhost:4218 [--label "120ms"] [--run 30] [--reps 8] [--blocks] [--no-predict] [--json <파일>]
# 느린 인터넷은 godot/server/tools/lag-proxy.mjs 를 앞에 세움. 연습 방 (만화 판, 닌자, 허수아비 하나) 에서:
#   누름 → 화면: 앞 키·점프·대시를 누른 프레임부터 내 화면 자리 (Store.view_pos) 가 움직인 프레임까지 (1 = 누른 그 프레임)
#   뛰어다님: --run 초 동안 넉백 없이 방향·점프·대시를 무작위로 → 스냅샷마다 고친 크기 (95%·최대) 와 바로 맞춘 횟수. --blocks 면 블록이 떨어지는 채로
#   평타: 누름 → 휘두름 소리 · 팔 뻗기 (fx punch_amount) · 몸 공격 자세 (body.cur_act) · 맞음 이벤트 도착
# 끝 줄 '손 느낌 재기: …' 와 표. --json 이면 한 줄 JSON 을 덧붙임 (여러 번 돌려 한 표로 모을 때)
extends SceneTree

const C := preload("res://core/config.gd")
const Opts := preload("res://core/opts.gd")

const FPS := 60
const MOVED := 0.004 # 칸. 이만큼 움직이면 '움직였다'
const WAIT_MAX := 90 # 프레임. 이 안에 안 움직이면 실패
const SAFE := 2.6 # 뛰어다닐 때 가운데에서 이보다 멀면 안쪽으로
const HIT_DIST := 1.1 # 허수아비 앞 이만큼에서 때림
const SEED := 7

var opt := {"label": "", "run": 30.0, "reps": 8, "json": "", "blocks": false}
var store: Node
var net: Node
var input: Node
var view: Node
var main: Node
var rng := RandomNumberGenerator.new()
var hits: Array = [] # 내가 때린 hit 이벤트 시각 (ms)
var out := {}


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	for i in a.size():
		var k := a[i].trim_prefix("--")
		if k == "blocks":
			opt.blocks = true
		elif opt.has(k) and i + 1 < a.size():
			opt[k] = float(a[i + 1]) if k in ["run", "reps"] else a[i + 1]
	rng.seed = SEED
	Engine.max_fps = FPS
	store = root.get_node("Store")
	net = root.get_node("Net")
	input = root.get_node("PlayerInput")
	view = root.get_node("View")
	main = load("res://main.tscn").instantiate()
	root.add_child.call_deferred(main)
	_run()


static func now() -> float:
	return Time.get_ticks_usec() / 1000.0


func _die(why: String) -> void:
	print("손 느낌 재기 실패: %s" % why)
	quit(1)


func _until(f: Callable, sec: float) -> bool:
	var end := now() + sec * 1000.0
	while now() < end:
		if f.call():
			return true
		await process_frame
	return false


func _wait(sec: float) -> void:
	await _until(func(): return false, sec)


func _me() -> Vector3:
	return store.view_pos(store.my_id)


func _still() -> void:
	for id in ["fwd", "back", "left", "right", "jump"]:
		input.up(str(input.binds[id]))
	await _wait(0.8)


func _run() -> void:
	if not await _until(func(): return net.is_open(), 15.0):
		return _die("서버에 못 붙음")
	net.send({"type": "practice", "nick": "재기", "char": "ninja"})
	if not await _until(func(): return store.phase() == "playing" and not store.me().is_empty(), 15.0):
		return _die("연습 방이 안 열림")
	store.game_event.connect(func(e): if str(e.get("type", "")) == "hit" and e.get("by") != null and int(e.by) == store.my_id: hits.append(now()))
	input.lock_mouse(true)
	var w := root.find_child("World", true, false)
	if w != null:
		w.headless = false # 화면 없이도 몸을 만들고 움직이게 (공격 자세가 나오는 때를 재려고)
	await _wait(4.0) # 판 짓기·첫 몸·핑 재기
	out = {"label": str(opt.label), "predict": store.predict.active, "comic": store.state.get("comic", false), "ping": net.meter.avg}
	await _presses()
	await _roam()
	await _attack()
	_report()


# 누름 → 화면 자리가 움직인 프레임 수·ms
func _presses() -> void:
	for id in ["fwd", "jump", "dash"]:
		var fr: Array = []
		var ms: Array = []
		for i in int(opt.reps):
			await _still()
			var f: Dictionary = store.state.field
			input.set_yaw_pitch(atan2(f.d / 2.0 - _me().y, f.w / 2.0 - _me().x), 0)
			if id == "dash":
				await _until(func(): return float(store.me().dashCd) == 0.0, 3.0)
			await process_frame
			var from := _me()
			var t0 := now()
			input.down(str(input.binds[id])) # 노드들이 돌기 전 = 이번 프레임의 입력
			var n := 0
			while n < WAIT_MAX:
				await process_frame # 여기서 보이는 자리 = 방금 그린 프레임
				n += 1
				if _me().distance_to(from) > MOVED:
					break
			fr.append(n)
			ms.append(now() - t0)
			input.up(str(input.binds[id]))
		out[id] = {"frames": _mid(fr), "frames_max": fr.max(), "ms": _mid(ms)}


# 넉백 없이 뛰어다니며 고침 크기
func _roam() -> void:
	await _still()
	if opt.blocks:
		net.send({"type": "practiceSet", "key": "noBlocks", "value": false})
	var trace: Array = []
	var snaps := [0]
	var count := func(_s, _p): snaps[0] += 1
	store.state_changed.connect(count)
	store.predict.trace = trace
	var end := now() + float(opt.run) * 1000.0
	var next := 0.0
	var turn := 0.0
	while now() < end:
		var p := _me()
		var f: Dictionary = store.state.field
		var mid := Vector2(f.w / 2.0 - p.x, f.d / 2.0 - p.y)
		if now() >= next:
			next = now() + rng.randf_range(150.0, 650.0)
			turn = rng.randf_range(-3.0, 3.0)
			for id in ["fwd", "back", "left", "right"]:
				if rng.randf() < 0.5:
					input.down(str(input.binds[id]))
				else:
					input.up(str(input.binds[id]))
			if rng.randf() < 0.45:
				input.down(str(input.binds.jump))
			else:
				input.up(str(input.binds.jump))
			if rng.randf() < 0.3:
				input.press("dash")
		if mid.length() > SAFE:
			input.up(str(input.binds.back))
			input.down(str(input.binds.fwd))
			input.set_yaw_pitch(mid.angle(), 0)
		else:
			input.set_yaw_pitch(input.yaw + turn / FPS, 0)
		await process_frame
	store.predict.trace = null
	store.state_changed.disconnect(count)
	if opt.blocks:
		net.send({"type": "practiceSet", "key": "noBlocks", "value": true})
	await _still()
	var d: Array = trace.map(func(e): return float(e.d))
	d.sort()
	var all: Array = d.duplicate()
	while all.size() < snaps[0]:
		all.push_front(0.0) # 고칠 것이 없던 스냅샷
	var why := {}
	for e in trace:
		if e.why != "":
			why[e.why] = int(why.get(e.why, 0)) + 1
	out["roam"] = {"sec": opt.run, "snapshots": snaps[0], "fixes": d.size(), "p95": _pct(all, 0.95), "p95_fixes": _pct(d, 0.95), "max": d[-1] if not d.is_empty() else 0.0, "snap": why, "spare": store.predict.spare}


func _attack() -> void:
	net.send({"type": "dummyAdd"})
	if not await _until(func(): return store.state.players.any(func(p): return p.get("dummy", false)), 3.0):
		out["attack"] = null
		return
	var world := root.find_child("World", true, false)
	var audio := root.find_child("Audio", true, false)
	var sfx = audio.get("sfx") if audio != null else null
	var fx = null # fx/fx.gd (world.fx_root 아래)
	for n in world.fx_root.get_children() if world != null else []:
		if n.get("effects") != null:
			fx = n
	var r := {"sound": [], "arm": [], "pose": [], "hit": []}
	for i in int(opt.reps):
		# 허수아비 앞으로
		var end := now() + 4000.0
		while now() < end:
			var dm: Dictionary = store.state.players.filter(func(p): return p.get("dummy", false))[0]
			var v := Vector2(dm.x - _me().x, dm.y - _me().y)
			input.set_yaw_pitch(v.angle(), 0)
			if v.length() > HIT_DIST:
				input.down(str(input.binds.fwd))
			else:
				input.up(str(input.binds.fwd))
				if not dm.stunned and _me().z < 0.01 and dm.z < 0.01:
					break
			await process_frame
		await _still()
		await process_frame
		hits.clear()
		var played: int = sfx.played if sfx != null else 0
		var body = world.bodies.nodes.get(store.my_id, {}).get("body") if world != null else null
		var t0 := now()
		var got := {}
		input.press("attack")
		if sfx != null and sfx.played > played:
			got["sound"] = now() - t0
		for n in WAIT_MAX:
			await process_frame
			var ms := now() - t0
			if not got.has("sound") and sfx != null and sfx.played > played:
				got["sound"] = ms
			if not got.has("arm") and fx != null and fx.effects.punch_amount(store.my_id) > 0.0:
				got["arm"] = ms
			if not got.has("pose") and body != null and body.cur_act != null:
				got["pose"] = ms
			if not hits.is_empty():
				got["hit"] = hits[0] - t0
				break
		for k in got:
			r[k].append(got[k])
		await _wait(0.9)
	out["attack"] = {}
	for k in r:
		out.attack[k] = _mid(r[k]) if not r[k].is_empty() else null
	out.attack["n"] = r.hit.size()


static func _mid(a: Array):
	return _pct(a, 0.5)


static func _pct(a: Array, q: float):
	if a.is_empty():
		return null
	var s := a.duplicate()
	s.sort()
	return s[clampi(ceili(s.size() * q) - 1, 0, s.size() - 1)]


static func _n(v, f := "%.0f") -> String:
	return "—" if v == null else f % v


func _report() -> void:
	print("[%s] 먼저 움직임 %s · 만화 판 %s · 핑 %sms" % [out.label, "켬" if out.predict else "끔", out.comic, _n(out.ping)])
	for id in ["fwd", "jump", "dash"]:
		print("  %s → 화면 %s프레임 (최대 %s) · %sms" % [{"fwd": "앞 키", "jump": "점프", "dash": "대시"}[id], out[id].frames, out[id].frames_max, _n(out[id].ms)])
	var R: Dictionary = out.roam
	print("  뛰어다님 %.0f초: 스냅샷 %d · 고침 %d번 · 95%% %s칸 (고친 것만 %s) · 최대 %s칸 · 바로 맞춤 %s · 줄 여유 %sms" % [R.sec, R.snapshots, R.fixes, _n(R.p95, "%.3f"), _n(R.p95_fixes, "%.3f"), _n(R.max, "%.3f"), R.snap, _n(R.spare)])
	if out.attack != null:
		print("  평타 → 소리 %sms · 팔 휘두름 %sms · 공격 자세 %sms · 맞음 %sms (%d번)" % [_n(out.attack.sound, "%.1f"), _n(out.attack.arm), _n(out.attack.pose), _n(out.attack.hit), out.attack.n])
	if str(opt.json) != "":
		var f := FileAccess.open(str(opt.json), FileAccess.READ_WRITE if FileAccess.file_exists(str(opt.json)) else FileAccess.WRITE)
		f.seek_end()
		f.store_line(JSON.stringify(out))
		f.close()
	print("손 느낌 재기: 끝")
	quit(0)
