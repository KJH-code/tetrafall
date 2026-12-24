# 내 조작 즉시 반응 (N1): 이동 규칙이 서버와 같은가 (sim_move.gd ↔ fixtures/predict.json), 다시 돌리기·고침·바로 맞춤 (predict.gd), 입력 묶음 (player_input.gd)
extends RefCounted

const C := preload("res://core/config.gd")
const Sim := preload("res://core/sim_move.gd")

const FIX := "res://tests/fixtures/predict.json"
const MAX_DIFF := 0.005 # 칸

var errors: Array = []


func check(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


static func fixture() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(FIX))


static func field_of(w: int, d: int, h: int, cells: Array, edge := 0) -> Sim.Field:
	var f := Sim.Field.new()
	f.w = w
	f.d = d
	f.h = h
	f.edge = edge
	f.grid.resize(w * d * h)
	for c in cells:
		f.grid[(int(c[2]) * d + int(c[1])) * w + int(c[0])] = 1
	return f


static func dist(b: Sim.Body, s: Dictionary) -> float:
	return sqrt(pow(b.x - float(s.x), 2) + pow(b.y - float(s.y), 2) + pow(b.z - float(s.z), 2))


# 처음 상태 + 입력만으로 끝까지: 틱마다 서버와 같은 자리·속도·남은 공중 점프·대시
func test_predict_moves_like_server() -> void:
	var fx := fixture()
	check(fx.scenes.size() == 11, "장면 11개 (%d)" % fx.scenes.size())
	for sc in fx.scenes:
		var f := field_of(int(sc.w), int(sc.d), int(sc.h), sc.cells, int(sc.edge))
		var b := Sim.Body.new()
		b.from_snapshot(sc.start, 0.0)
		var worst := 0.0
		for i in sc.steps.size():
			var s: Dictionary = sc.steps[i]
			Sim.step(b, s["in"], fx.tick, f)
			worst = maxf(worst, dist(b, s))
			var pr: Dictionary = s.pr
			if absf(b.vz - pr.vz) > 0.01 or absf(b.kx - pr.kx) > 0.01 or absf(b.ky - pr.ky) > 0.01 or b.g != pr.g or int(b.aj) != int(pr.aj) or int(b.ad) != int(pr.ad) or b.wb != pr.wb or b.hb != pr.hb or absf(maxf(0.0, b.dash_at - b.t) - pr.dc) > 0.01:
				check(false, "%s %d틱: 상태가 다름 vz %.3f/%.3f k (%.3f, %.3f)/(%.3f, %.3f) 땅 %s/%s" % [sc.name, i, b.vz, pr.vz, b.kx, b.ky, pr.kx, pr.ky, b.g, pr.g])
				break
		check(worst <= MAX_DIFF, "%s: 가장 큰 차이 %.4f칸 > %.3f" % [sc.name, worst, MAX_DIFF])


# 어느 틱의 스냅샷에서 시작해도 그 뒤가 같음 (pr 만으로 이어짐)
func test_predict_from_any_snapshot() -> void:
	var fx := fixture()
	for sc in fx.scenes:
		var f := field_of(int(sc.w), int(sc.d), int(sc.h), sc.cells, int(sc.edge))
		var worst := 0.0
		var n: int = sc.steps.size()
		for from in range(0, n - 1, 3):
			var b := Sim.Body.new()
			b.from_snapshot(sc.steps[from], 0.0)
			for i in range(from + 1, mini(from + 9, n)):
				Sim.step(b, sc.steps[i]["in"], fx.tick, f)
				worst = maxf(worst, dist(b, sc.steps[i]))
		check(worst <= MAX_DIFF, "%s: 중간 스냅샷에서 이어 돌린 차이 %.4f칸" % [sc.name, worst])


# ---------- 가짜 서버: 입력을 늦게 받아 틱마다 하나 쓰고, 스냅샷을 늦게 돌려줌 (이동 규칙은 위에서 같다고 확인한 sim_move) ----------
const Predict := preload("res://core/predict.gd")
const TICK := 1000.0 / 30.0


class FakeServer:
	var b := Sim.Body.new()
	var f: Sim.Field
	var q := 0
	var up: Array = [] # [도착 시각, seq, inp]
	var down: Array = [] # [도착 시각, 스냅샷]
	var last := {"fwd": 0, "strafe": 0, "jump": false, "yaw": 0.0, "acts": []}
	var lag := 60.0 # 편도 ms
	var now := 0.0
	var alive := true
	var n := 1
	var events: Array = []
	var held = null # 붙들려 도는 중이면 [가운데 x, y] (예측 끔, pr.hd)
	var on_tick = null # Callable(server, 틱 번호)
	var ticks := 0

	func _init(field: Sim.Field, x: float, y: float) -> void:
		f = field
		b.x = x
		b.y = y
		b.t = 5000.0

	func send(seq: int, inp: Dictionary, at: float) -> void:
		up.append([at + lag, seq, inp.duplicate(true)])

	func tick() -> void:
		now += 1000.0 / 30.0
		ticks += 1
		if on_tick != null:
			on_tick.call(self, ticks)
		var inp: Dictionary = last.duplicate()
		inp["acts"] = []
		if not up.is_empty() and up[0][0] <= now:
			var u: Array = up.pop_front()
			q = u[1]
			inp = u[2]
			last = inp
		if held != null:
			b.t += 1000.0 / 30.0
			var a := (b.t - 5000.0) / 900.0 * 1.5 * TAU
			b.x = held[0] + cos(a) * 1.5
			b.y = held[1] + sin(a) * 1.5
			b.z = 0.6
		elif alive:
			Sim.step(b, inp, 1000.0 / 30.0, f)
		else:
			b.t += 1000.0 / 30.0
		down.append([now + lag, snap()])
		events = []

	func snap() -> Dictionary:
		var st := _snap()
		if held != null:
			st.players[0].pr["hd"] = 1
		if b.t < b.zip:
			st.players[0].pr.merge({"zip": b.zip - b.t, "zx": b.zx, "zy": b.zy})
		return st

	func _snap() -> Dictionary:
		var left := func(at: float) -> float: return maxf(0.0, at - b.t)
		return {"time": b.t, "phase": "playing", "comic": true, "round": {"n": n}, "field": {"w": f.w, "d": f.d, "h": f.h}, "pieces": [], "events": events,
			"players": [{"id": 1, "alive": alive, "x": b.x, "y": b.y, "z": b.z, "pr": {"q": q, "vz": b.vz, "kx": b.kx, "ky": b.ky, "g": b.g, "hb": b.hb, "wb": b.wb, "st": left.call(b.stun), "fz": left.call(b.freeze), "dc": left.call(b.dash_at),
				"ch": 0.0, "cx": 0.0, "cy": 0.0, "aj": b.aj, "ad": b.ad, "am": b.am, "xm": b.xm, "sp": b.sp, "jv": b.jv, "av": b.av, "gr": b.gr, "ka": b.ka, "ds": b.ds, "dm": b.dm, "em": false}}]}

	func hit(kx: float, vz: float, stun: float, freeze: float) -> void:
		b.kx = kx
		b.vz = vz
		b.g = false
		b.hb = true
		b.wb = false
		b.stun = b.t + stun
		b.freeze = b.t + freeze


# 60프레임/초로 ms 동안 돌림. inp_at(시각) → 지금 누른 것, acts_at: {프레임: [행동]}. 돌려줌: 프레임마다 {t, view, got}
func _run(s: FakeServer, pre: Predict, ms: float, inp_at: Callable, acts_at := {}) -> Array:
	var out: Array = []
	var fr := 1000.0 / 60.0
	var acc := 0.0
	var t := 0.0
	var srv := 7.0 # 서버 틱은 프레임과 어긋나게
	var acts: Array = []
	var i := 0
	var seen: Array = [Vector3.ZERO, Vector3.ZERO, 0.0] # 앞 스냅샷 자리, 마지막 자리, 받은 때 → 예측이 꺼진 동안 보간해 그림 (Store.view_pos)
	while t < ms:
		t += fr
		srv += fr
		while srv >= TICK:
			srv -= TICK
			s.tick()
		var got := false
		while not s.down.is_empty() and s.down[0][0] <= s.now:
			var st: Dictionary = s.down.pop_front()[1]
			pre.on_state(st, st.players[0], s.f.grid, t, s.lag * 2.0)
			seen = [seen[1], Vector3(st.players[0].x, st.players[0].y, st.players[0].z), t]
			got = true
		if acts_at.has(i):
			acts = acts + acts_at[i]
		acc += fr
		if acc >= TICK:
			acc -= TICK
			var inp: Dictionary = inp_at.call(t).duplicate()
			inp["acts"] = acts
			acts = []
			s.send(pre.push(inp, t), inp, s.now)
		var part: Dictionary = inp_at.call(t).duplicate()
		part["acts"] = acts
		pre.frame(part, acc, t)
		var shown: Vector3 = pre.view if pre.active else pre.hand_over((seen[0] as Vector3).lerp(seen[1], minf(1.0, (t - float(seen[2])) / TICK)), t)
		out.append({"t": t, "view": shown, "got": got, "active": pre.active, "i": i})
		i += 1
	return out


static func _go(fwd: float, yaw := 0.0) -> Dictionary:
	return {"fwd": fwd, "strafe": 0.0, "jump": false, "yaw": yaw}


func _start(x: float, y: float, cells: Array = []) -> Array:
	var s := FakeServer.new(field_of(19, 19, 16, cells), x, y)
	var pre := Predict.new()
	pre.trace = []
	_run(s, pre, 600.0, func(_t): return _go(0.0)) # 줄에 여유가 생길 때까지
	pre.trace = []
	return [s, pre]


# 왕복 120ms: 앞 키·점프·대시를 누른 프레임에 화면 자리가 움직이고, 넉백 없이 뛰어다니면 고칠 것이 없음
func test_predict_responds_same_frame() -> void:
	var a := _start(5.0, 5.0)
	var s: FakeServer = a[0]
	var pre: Predict = a[1]
	check(pre.active, "예측 켜짐")
	var at := pre.view
	var fr := _run(s, pre, 100.0, func(_t): return _go(1.0))
	check((fr[0].view as Vector3).x - at.x > 0.02, "앞 키: 첫 프레임에 %.3f칸" % [fr[0].view.x - at.x])
	fr = _run(s, pre, 700.0, func(_t): return _go(1.0), {2: ["jump"], 20: ["jump"]})
	check(fr[1].view.z < 1e-6 and fr[2].view.z > 0.02, "점프: 누른 프레임에 뜸 (%.3f → %.3f)" % [fr[1].view.z, fr[2].view.z])
	var top := 0.0
	for x in fr:
		top = maxf(top, x.view.z)
	check(top > 2.0, "2단 점프도 예측 (꼭대기 %.2f칸)" % top)
	_run(s, pre, 900.0, func(_t): return _go(0.0))
	at = pre.view
	fr = _run(s, pre, 100.0, func(_t): return _go(0.0, 1.5), {0: ["dash"]})
	check(fr[0].view.distance_to(at) > 0.03, "대시: 첫 프레임에 %.3f칸" % fr[0].view.distance_to(at))
	_run(s, pre, 1200.0, func(t): return _go(1.0 if fmod(t, 400.0) < 250.0 else -1.0, t / 300.0), {10: ["jump"], 30: ["jump"], 60: ["jump"]})
	var worst := 0.0
	for x in pre.trace:
		worst = maxf(worst, x.d)
	check(worst < 0.01, "고칠 것이 없음 (가장 큰 고침 %.4f칸, %d번)" % [worst, pre.trace.size()])


# 맞으면: 첫 스냅샷부터 0.1초 안에 서버가 말한 길에 붙음 (녹이는 몫 0, 그 뒤 고침도 없음)
func test_predict_hit_joins_server() -> void:
	var a := _start(5.0, 9.0)
	var s: FakeServer = a[0]
	var pre: Predict = a[1]
	s.on_tick = func(sv: FakeServer, n: int): if n == s.ticks and sv.b.t > 5900.0 and not sv.has_meta("hit"):
		sv.set_meta("hit", sv.now)
		sv.hit(9.0, 7.0, 640.0, 150.0)
	pre.trace = []
	var fr := _run(s, pre, 900.0, func(_t): return _go(1.0))
	check(s.has_meta("hit") and not pre.trace.is_empty(), "맞음 → 고침 있음")
	if pre.trace.is_empty():
		return
	var first: float = pre.trace[0].at
	for e in pre.trace:
		check(e.at <= first + 1.0 or e.d < 0.01, "첫 고침 뒤로는 서버와 같은 길 (%.0fms 뒤 %.3f칸)" % [e.at - first, e.d])
	# 고친 뒤 0.1초: 화면 자리 = 서버가 그 입력을 다 쓴 뒤의 자리 (늦게 온 스냅샷과 맞춰 봄)
	for x in fr:
		if x.t >= first + 100.0:
			check(pre._melt(x.t).length() < 1e-6, "0.1초 뒤 녹이는 몫 0")
			break
	check(fr[-1].view.distance_to(Vector3(5, 9, 0)) > 3.0, "날아감 (%.1f칸)" % fr[-1].view.distance_to(Vector3(5, 9, 0)))


# 순간 베기·부활: 한 번에 새 자리로, 옛 자리 쪽으로 되돌아가는 프레임이 없음
func test_predict_teleport_no_ghost_back() -> void:
	var a := _start(5.0, 9.0)
	var s: FakeServer = a[0]
	var pre: Predict = a[1]
	s.on_tick = func(sv: FakeServer, _n: int): if sv.b.t > 5800.0 and not sv.has_meta("blink"):
		sv.set_meta("blink", true)
		sv.b.x += 4.0
		sv.events = [{"type": "blink", "who": 1}]
	var fr := _run(s, pre, 600.0, func(_t): return _go(0.0))
	var jumps := 0
	for i in range(1, fr.size()):
		var dx: float = fr[i].view.x - fr[i - 1].view.x
		jumps += 1 if absf(dx) > 0.01 else 0
		check(dx > -0.001, "되돌아감 없음 (%d프레임 %.3f)" % [i, dx])
	check(jumps == 1 and absf(fr[-1].view.x - 9.0) < 0.01, "한 프레임에 옮김 (%d번, 끝 %.2f)" % [jumps, fr[-1].view.x])
	# 짧게 옮겨진 순간 베기 (0.6칸 미만) 도 녹이지 않음
	s.on_tick = func(sv: FakeServer, _n: int): if not sv.has_meta("blink2"):
		sv.set_meta("blink2", true)
		sv.b.x += 0.5
		sv.events = [{"type": "blink", "who": 1}]
	fr = _run(s, pre, 400.0, func(_t): return _go(0.0))
	jumps = 0
	for i in range(1, fr.size()):
		jumps += 1 if absf(fr[i].view.x - fr[i - 1].view.x) > 0.01 else 0
	check(jumps == 1, "짧은 순간 베기도 한 프레임 (%d)" % jumps)
	# 죽음 → 예측 끔 → 멀리서 부활: 켜지는 첫 프레임이 새 자리
	s.on_tick = func(sv: FakeServer, _n: int): sv.alive = false
	_run(s, pre, 300.0, func(_t): return _go(0.0))
	check(not pre.active and pre.hand_over(Vector3(9, 9, 0), 1e9) == Vector3(9, 9, 0), "죽으면 예측 끔")
	s.on_tick = null
	s.alive = true
	s.b.x = 2.0
	s.b.y = 2.0
	s.events = [{"type": "respawn", "who": 1}]
	fr = _run(s, pre, 400.0, func(_t): return _go(0.0))
	for x in fr:
		if x.active:
			check(x.view.distance_to(Vector3(2, 2, 0)) < 0.01, "부활: 새 자리 %s" % x.view)


# pr 에 없는 것: 경직 중에 미리 누른 점프, 멈칫 중 누른 2단 점프 — 내 입력 기록으로 이어받아 서버와 같이 뜀
func test_predict_buffered_jumps() -> void:
	var a := _start(5.0, 9.0)
	var s: FakeServer = a[0]
	var pre: Predict = a[1]
	s.on_tick = func(sv: FakeServer, _n: int): if not sv.has_meta("hit"):
		sv.set_meta("hit", true)
		sv.b.stun = sv.b.t + 420.0 # 땅에서 경직만
	var up := _run(s, pre, 1600.0, func(_t): return _go(0.0), {18: ["jump"]}) # 떠서 내려올 때까지
	check(up.any(func(x): return x.view.z > 1.0) and pre.view.z == 0.0, "미리 누른 점프로 뜀")
	check(pre.trace.is_empty(), "경직 중 미리 누른 점프 (고침 %s)" % [pre.trace])
	s.on_tick = func(sv: FakeServer, _n: int): if sv.b.z > 0.9 and not sv.has_meta("air"):
		sv.set_meta("air", true)
		sv.b.freeze = sv.b.t + 260.0 # 공중에서 멈칫만
	pre.trace = []
	var fr := _run(s, pre, 1200.0, func(_t): return _go(0.0), {0: ["jump"], 24: ["jump"]})
	var late := 0
	for e in pre.trace:
		late += 1 if e.at > pre.trace[0].at + 1.0 and e.d > 0.01 else 0
	check(s.has_meta("air") and not pre.trace.is_empty() and late == 0, "멈칫 중 누른 2단 점프: 멈칫이 온 뒤로 고침 없음 (%s)" % [pre.trace])
	var top := 0.0
	for x in fr:
		top = maxf(top, x.view.z)
	check(top > 2.0, "2단 점프로 오름 (%.2f)" % top)


# 갈고리에게 붙들려 도는 동안은 예측을 끄고 서버 자리를 따라감. 풀려 던져질 때 자리가 튀지 않음 (서버는 원 위에서 던지는 자리로 한 번에 옮김)
func test_predict_held_and_released() -> void:
	var a := _start(5.0, 9.0)
	var s: FakeServer = a[0]
	var pre: Predict = a[1]
	var t0: float = s.b.t
	s.on_tick = func(sv: FakeServer, _n: int):
		if sv.b.t > t0 + 200.0 and not sv.has_meta("grab"):
			sv.set_meta("grab", sv.b.t)
			sv.held = [5.0 - 1.5, 9.0]
		elif sv.held != null and sv.b.t > float(sv.get_meta("grab")) + 900.0:
			sv.held = null
			sv.b.x = 5.0 - 1.5 + 0.6 # 갈고리 앞에서 던져짐
			sv.b.y = 9.0
			sv.hit(8.9, 6.0, 900.0, 130.0)
	var fr := _run(s, pre, 1900.0, func(_t): return _go(1.0)) # 붙들린 동안 앞 키를 눌러도
	var off := 0
	var back := -1
	for i in range(1, fr.size()):
		var step: float = fr[i].view.distance_to(fr[i - 1].view)
		if not fr[i].active:
			off += 1
			check(fr[i].view.distance_to(Vector3(3.5, 9, 0.6)) < 2.0 or off < 12, "돌던 원 위 (%d프레임 %s)" % [i, fr[i].view])
		elif back < 0 and off > 0:
			back = i
			check(step <= 0.25, "풀린 프레임에 튐 %.3f칸" % step)
		elif back > 0:
			check(step <= 0.25, "풀린 뒤 %d프레임째 튐 %.3f칸" % [i - back, step])
	check(off > 40 and back > 0, "붙들린 동안 예측 끔 (%d프레임), 풀리면 켬 (%d)" % [off, back])
	check(fr[-1].view.x > 6.0, "던져진 쪽으로 날아감 %s" % fr[-1].view)


# 매달려 날아가 튀어 오르기까지 스냅샷 하나로 앎: 시작 뒤로는 고칠 것이 없음. 사람을 차면 덜 튀어 오름
func test_predict_zip() -> void:
	for k in ["rail", "who"]:
		var a := _start(5.0, 9.0)
		var s: FakeServer = a[0]
		var pre: Predict = a[1]
		s.on_tick = func(sv: FakeServer, _n: int): if not sv.has_meta("zip"):
			sv.set_meta("zip", true)
			sv.b.freeze = sv.b.t + 99.0
			sv.b.zip = sv.b.t + 100.0 + 7.5 * TICK
			sv.b.zx = 14.0
			sv.b.zy = 3.0
			sv.b.vz = 5.0
			sv.b.zu = C.HOOK_ZIP_UP if k == "who" else Sim.ZIP_UP
			sv.b.g = false
			sv.events = [{"type": "hookZip", "who": 1, "k": k, "to": [9, 10, 1], "ms": 350}]
		pre.trace = []
		var fr := _run(s, pre, 1200.0, func(_t): return _go(0.0))
		var late := 0
		for e in pre.trace:
			late += 1 if e.at > pre.trace[0].at + 1.0 and e.d > 0.02 else 0
		check(not pre.trace.is_empty() and late == 0, "%s: 날아가기 시작한 뒤 고침 없음 %s" % [k, pre.trace])
		check(fr[-1].view.x > 8.0, "%s: 날아감 %s" % [k, fr[-1].view])


# 떨어지는 블록·무너진 줄도 단단함·허공으로 봄
func test_predict_field() -> void:
	var pre := Predict.new()
	var g := PackedByteArray()
	g.resize(10 * 10 * 4)
	pre._set_field({"field": {"w": 10, "d": 10, "h": 4}, "roof": {"edge": 2}, "pieces": [{"cells": [[3, 4, 2], [3, 5, 2]]}]}, g)
	check(pre.field.solid(3, 4, 2) and not pre.field.solid(3, 4, 1), "떨어지는 블록 칸")
	check(pre.field.solid(2, 2, -1) and not pre.field.solid(1, 5, -1) and not pre.field.solid(8, 5, -1), "무너진 바깥 두 줄은 허공")


# 만화 판의 여섯 행동은 따로 안 보내고 다음 입력에 실음. action_sent 는 누른 프레임에 그대로 (휘두름 소리·준비 자세)
func test_predict_input_packs_actions() -> void:
	var keep := [Store.state, Store.predict.on, PlayerInput._acts, PlayerInput.enabled, PlayerInput.locked]
	var got: Array = []
	var f := func(a): got.append(str(a.name))
	PlayerInput.action_sent.connect(f)
	PlayerInput._acts = []
	PlayerInput.enabled = true
	PlayerInput.locked = true
	Store.predict.on = true
	Store.state = {"comic": true, "phase": "playing"}
	for id in ["attack", "jump", "dash", "skill", "ult", "rotL"]:
		PlayerInput.press(id)
	check(got == ["push", "jump", "dash", "skill", "ult", "rotate"], "누른 순서대로 신호 %s" % [got])
	var c := PlayerInput.cmd()
	check(c.acts == ["push", "jump", "dash", "skill", "ult"] and c.type == "input" and not c.has("seq"), "입력에 실림 %s" % [c])
	Store.state = {"phase": "playing"} # 예전 서버·튜토리얼 방 (TF_CLASSIC)
	check(not PlayerInput.packed(), "만화 판이 아니면 예전 길")
	Store.state = {"comic": true, "phase": "playing"}
	Store.predict.on = false
	check(not PlayerInput.packed(), "--no-predict 면 예전 길")
	PlayerInput.action_sent.disconnect(f)
	Store.state = keep[0]
	Store.predict.on = keep[1]
	PlayerInput._acts = keep[2]
	PlayerInput.enabled = keep[3]
	PlayerInput.locked = keep[4]


# 줄에 늘 한 틱 넘게 남으면 걸음 시계를 늦춰 줄임. 왕복을 모르거나 여유가 작으면 그대로
func test_predict_drains_spare() -> void:
	var pre := Predict.new()
	for i in 80:
		pre._measure(150.0 + (i % 5) * 4.0, 120.0)
	check(pre.clock(16.0) == 16.0, "여유 30ms: 그대로")
	pre = Predict.new()
	for i in 80:
		pre._measure(190.0 + (i % 5) * 4.0, 120.0)
	var total := 0.0
	var frames := 0
	while pre._drain > 0.0 and frames < 1000:
		total += 16.0 - pre.clock(16.0)
		frames += 1
	check(absf(total - TICK) < 1e-6 and frames > 30, "한 틱만큼만 천천히 줄임 (%.1fms, %d프레임)" % [total, frames])
	check(pre.clock(16.0) == 16.0 and pre._waits.is_empty(), "줄인 뒤엔 다시 잼")
