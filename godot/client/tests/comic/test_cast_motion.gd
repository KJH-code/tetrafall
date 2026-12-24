# B1 새 몸의 움직임: 서버 windup 과 타격 자세가 맞음 · 83ms 붙듦 · 디딘 발이 안 미끄러짐 · 주먹·발이 몸 밖으로 · 멈칫 · 날아갔다 5초 안에 일어남 · 600프레임 NaN 0. 시계는 가상 (ext_motion.clock)
extends RefCounted

const C := preload("res://core/config.gd")
const Body := preload("res://chars/body.gd")
const CK := preload("res://chars/cast_config.gd")
const CM := preload("res://chars/cast_moves.gd")
const EM := preload("res://chars/ext_motion.gd")
const Launch := preload("res://chars/launch_pose.gd")
const RagW := preload("res://chars/ragdoll.gd")

const DT := 1.0 / 60.0
const HOLD_MS := 83.0
const SLIP_MAX := 0.03 # 디딘 발이 한 걸음에 밀려도 되는 m
const WEAPON_TIP := {"builder": Vector3(0.78, 0, 0), "hook": Vector3(0.64, 0, 0)}
const REACH_MAX := 0.03 # 디딘 발목이 정한 자리에서 벗어나도 되는 m

var errors: Array = []
static var now := 10.0


func check(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


# 가상 시계. 정적 함수라야 함: 람다는 이 테스트 자신을 붙들어 (순환) 바꿔 끼우는 도중에 지워짐
static func _time() -> float:
	return now


func _init() -> void:
	EM.clock = _time


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		EM.clock = Callable()


func _make(ch: String):
	EM.clock = _time # 앞 테스트가 지워지며 시계를 거둬 감
	var b = Body.new()
	b.build(ch, Color(0.9, 0.3, 0.2))
	var p := {"id": 7, "alive": true, "x": 0.0, "y": 0.0, "z": 0.0, "yaw": 0.0}
	for i in 20:
		_step(b, p)
	return [b, p]


func _step(b, p: Dictionary) -> void:
	now += DT
	b.pose(p, now * 1000.0)


# 관절 자리 (몸 좌표: 앞 +x, 왼 +y, 위 +z, m)
static func at(b, n: Node3D, off := Vector3.ZERO) -> Vector3:
	var t := n.transform
	var k := n.get_parent() as Node3D
	while k != b and k != null:
		t = k.transform * t
		k = k.get_parent() as Node3D
	var g := t * off
	return Vector3(g.x, -g.z, g.y)


func test_strike_on_windup() -> void:
	for ch in CK.CHARS:
		var set_: Dictionary = C.BASIC_ATTACKS[ch]
		for air in [false, true]:
			var list: Array = set_.air if air else set_.chain
			for n in list.size():
				var bp: Array = _make(ch)
				var b = bp[0]
				var a: Dictionary = list[n]
				var S: PackedFloat32Array = CM.move(ch, "공중 표창" if air and a.name == "표창" else a.name).S
				b.on_event({"type": "attack", "who": 7, "char": ch, "n": n + 1, "air": air, "name": a.name, "windup": a.windup})
				var frames := int(round(float(a.windup) / 1000.0 / DT))
				var early := false
				for i in frames:
					_step(b, bp[1])
					early = early or _like(b.cq, S)
				b.on_event({"type": "swing", "who": 7})
				_step(b, bp[1])
				check(not early and _like(b.cq, S), "%s %s 타격 자세가 판정과 1프레임 안 (일찍 %s)" % [ch, a.name, early])
				var held := DT
				while _like(b.cq, S) and held < 0.5:
					_step(b, bp[1])
					held += DT
				check(held * 1000.0 >= HOLD_MS and held * 1000.0 < HOLD_MS + 50.0, "%s %s 타격 자세 %dms" % [ch, a.name, held * 1000.0])
				for i in 90:
					_step(b, bp[1])
				check(absf(b.cq[37]) < 0.05 and absf(b.cq[2] - CM.base(ch)[2]) < 0.12, "%s %s 끝나면 밑 자세 (돌기 %.2f)" % [ch, a.name, b.cq[37]])
				b.free()


static func _like(q: PackedFloat32Array, S: PackedFloat32Array) -> bool:
	for i in 36:
		if S[i] > CM.NO * 0.5 and absf(q[i] - S[i]) > 0.02:
			return false
	return true


# 준비 → 타격 사이에 때리는 손·발이 크게 움직이고, 타격 땐 몸통·머리보다 앞 (또는 위) 에 있음
func test_strike_reads() -> void:
	for ch in CK.CHARS:
		var b = _make(ch)[0]
		for nm in CM.MOVES[CM.own(ch)]:
			var m := CM.move(ch, nm)
			var got := []
			for ph in [m.W, m.S]:
				var q := CM.base(ch).duplicate()
				if ph != null:
					CM.mix(q, ph, 1.0)
				b.cground = not (nm.begins_with("공중") or nm.begins_with("내려") or nm.begins_with("방패 내려") or nm == "ninjaWallKick")
				b.cast_pose(q)
				got.append([at(b, b.hands[0]), at(b, b.hands[1]), at(b, b.feet[0]), at(b, b.feet[1]), at(b, b.neck, Vector3(0, 0, CK.SHAPE[ch].headZ))])
				if b.cn.weapon != null: # 뿅망치·뚫어뻥은 그 머리가 때리는 끝
					got[-1].append(at(b, b.cn.weapon, WEAPON_TIP[ch]))
				if b.cn.shield != null: # 방패로 때리는 동작은 뚜껑 테두리가 때리는 끝
					for a in 8:
						got[-1].append(at(b, b.cn.shield, Vector3(0, cos(a * TAU / 8.0), sin(a * TAU / 8.0)) * 0.48))
			var far := 0.0
			var out := -9.0
			for i in got[1].size():
				if i == 4:
					continue
				far = maxf(far, (got[1][i] - got[0][i]).length())
				var hd: Vector3 = got[1][4]
				var r: float = CK.SHAPE[ch].headR[0] * CK.SHAPE[ch].scale
				out = maxf(out, maxf(maxf(got[1][i].x - hd.x - r, got[1][i].z - hd.z - r), -got[1][i].x - r if nm == "ninjaWallKick" else -9.0))
			check(far > 0.3, "%s %s 준비→타격 %.2fm" % [ch, nm, far])
			check(out > 0.0, "%s %s 때리는 끝이 머리 앞 (%.2f)" % [ch, nm, out])
		b.free()


# 디딘 발은 정한 자리에 정말 닿음 (골반이 너무 높거나 멀지 않음)
func test_feet_reach() -> void:
	for ch in CK.CHARS:
		var b = _make(ch)[0]
		b.cground = true
		for nm in CM.MOVES[CM.own(ch)]:
			var m := CM.move(ch, nm)
			for ph in ["W", "S", "F"]:
				if m[ph] == null or m.run or nm.contains("공중") or nm in ["내려 차기", "방패 내려치기", "ninjaWallKick"]:
					continue
				var q := CM.base(ch).duplicate()
				CM.mix(q, m[ph], 1.0)
				b.cast_pose(q)
				for i in 2:
					if q[(27 if i else 24) + 2] > 0.001 or absf(q[37]) > 0.5:
						continue
					var toe := _sole(b, i, ch)
					check(absf(toe) < REACH_MAX * 1.5, "%s %s %s 발 %d 바닥에서 %.3f" % [ch, nm, ph, i, toe])
		b.free()


# 발바닥의 가장 낮은 높이 (앞꿈치·뒤꿈치)
static func _sole(b, i: int, ch: String) -> float:
	var f: float = CK.SHAPE[ch].foot
	return minf(at(b, b.feet[i], Vector3(CK.TOE[ch][0], 0, -f)).z, at(b, b.feet[i], Vector3(-CK.TOE[ch][1], 0, -f)).z)


func test_walk_no_slip() -> void:
	var most := {} # 캐릭터마다 가장 크게 밀린 m
	for ch in CK.CHARS:
		most[ch] = 0.0
		for sp in [1.5, 3.0, 4.5]:
			for dir in [Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)]:
				var bp: Array = _make(ch)
				var b = bp[0]
				var p: Dictionary = bp[1]
				var worst := 0.0
				var start := [null, null]
				var seen := 0
				var low := 9.0
				var high := -9.0
				for i in 150:
					p.x += dir.x * sp * DT
					p.y += dir.y * sp * DT
					_step(b, p)
					if i < 60:
						continue
					low = minf(low, b.cq[2])
					high = maxf(high, b.cq[2])
					for k in 2:
						var o := 27 if k else 24
						var toe := at(b, b.feet[k], Vector3(CK.TOE[ch][0], 0, -CK.SHAPE[ch].foot))
						var w := Vector2(toe.x + p.x, toe.y + p.y)
						if b.cq[o + 2] < 0.002 and b.cq[33 if k else 30] > -0.05: # 앞꿈치가 닿아 있는 동안
							if start[k] == null:
								start[k] = w
							seen += 1
							worst = maxf(worst, (w - start[k]).length())
						else:
							start[k] = null
				check(seen > 30, "%s %.1fm/s 디딘 프레임 %d" % [ch, sp, seen])
				check(worst < SLIP_MAX * (1.0 + sp * 0.35), "%s %.1fm/s %s 디딘 발 밀림 %.3f" % [ch, sp, dir, worst])
				most[ch] = maxf(most[ch], worst)
				if sp > 4.0:
					check(high - low > 0.05, "%s 통통 튐 %.3f" % [ch, high - low])
				b.free()
	# 새 두 캐릭터는 닌자·탱크 중 더 밀리는 쪽을 넘지 않음
	var lim := maxf(most.ninja, most.tank)
	print("       디딘 발 밀림 최대 m: %s" % ", ".join(most.keys().map(func(ch): return "%s %.4f" % [ch, most[ch]])))
	for ch in ["builder", "hook"]:
		check(most[ch] <= lim, "%s 디딘 발 밀림 %.4f > 닌자·탱크 %.4f" % [ch, most[ch], lim])


# 멈칫: 때린 쪽·맞은 쪽 둘만, 그동안 자세가 멈춤. 맞은 쪽은 떨림
func test_hold() -> void:
	for ch in CK.CHARS:
		var bp: Array = _make(ch)
		var b = bp[0]
		var a: Dictionary = C.BASIC_ATTACKS[ch].chain[0]
		b.on_event({"type": "attack", "who": 7, "char": ch, "n": 1, "air": false, "name": a.name, "windup": a.windup})
		for i in int(round(float(a.windup) / 1000.0 / DT)):
			_step(b, bp[1])
		b.on_event({"type": "swing", "who": 7})
		b.on_event({"type": "launch", "who": 9, "by": 7, "power": 9.0, "dx": 1.0, "dy": 0.0})
		check(absf(b.chold - CK.STOP_MS.launch / 1000.0) < 1e-6, "%s 때린 쪽 멈칫 %.3f" % [ch, b.chold])
		var S: PackedFloat32Array = CM.move(ch, a.name).S
		var held := 0.0
		_step(b, bp[1])
		while _like(b.cq, S) and held < 1.0:
			_step(b, bp[1])
			held += DT
		check(held >= 0.15 + CK.STRIKE_HOLD_S - 2.0 * DT, "%s 멈칫만큼 타격 자세가 길어짐 %.3f" % [ch, held])
		b.hold(40.0)
		b.hold(20.0)
		check(absf(b.chold - 0.04) < 1e-6, "긴 쪽이 이김")
		b.free()


func test_launch_kinds() -> void:
	check(Launch.kind_of(20.0) == 0 and Launch.kind_of(70.0) == 1 and Launch.kind_of(120.0) == 2, "피해 구간")
	for ch in CK.CHARS:
		var qs := []
		for k in 3:
			var q := CM.base(ch).duplicate()
			Launch.fly(ch, q, k, 0.2, -1.0, 0.0, 0.0, 1.0)
			qs.append(q)
		for pair in [[0, 1], [1, 2], [0, 2]]:
			var diff := 0.0
			for i in 39:
				diff += absf(qs[pair[0]][i] - qs[pair[1]][i])
			check(diff > 2.0, "%s 날아가기 %s 서로 다름 %.1f" % [ch, pair, diff])


# 날려 보냄 → 떨어짐 → 5초 안에 서 있음. 물리 (래그돌) 도 켠 채
func test_launch_gets_up() -> void:
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	var w = RagW.new()
	root.add_child(w)
	RagW._inst = w
	for ch in CK.CHARS:
		for dmg in [20.0, 70.0, 120.0]:
			var bp: Array = _make(ch)
			var b = bp[0]
			var p: Dictionary = bp[1]
			b.rag_test = true
			root.add_child(b)
			p.stunned = true
			p.damage = dmg
			b.on_event({"type": "launch", "who": 7, "by": 9, "power": 9.0, "dx": -1.0, "dy": 0.0, "damage": dmg})
			check(b.cfly != null and b.cfly.kind == Launch.kind_of(dmg) and b.chold > 0.1, "%s %d%% 날아감" % [ch, dmg])
			var t := 0.0
			var modes := {}
			while t < 0.9:
				t += DT
				p.x -= 7.0 * DT if t < 0.7 else 0.0
				p.z = maxf(0.0, 5.0 * t - 8.0 * t * t)
				_step(b, p)
				if b.cfly != null:
					modes[b.cfly.mode] = true
			check(modes.has("fly") and modes.size() == 2, "%s %d%% 날다 떨어짐 %s" % [ch, dmg, modes.keys()])
			p.stunned = false
			var up := 9.0
			for i in 300:
				_step(b, p)
				var h := at(b, b.neck).z
				if up > 8.0 and absf(h - _stand(ch)) < 0.12 and b.cfly == null:
					up = i * DT
			check(up < 5.0, "%s %d%% 일어남 %.2f초" % [ch, dmg, up])
			check(absf(at(b, b.neck).z - _stand(ch)) < 0.12, "%s %d%% 5초 뒤 서 있음" % [ch, dmg])
			root.remove_child(b)
			b.free()
	RagW._inst = null
	w.free()


func _stand(ch: String) -> float:
	var b = _make(ch)[0]
	var z := at(b, b.neck).z
	b.free()
	return z


func test_600_frames_finite() -> void:
	var rng := RandomNumberGenerator.new()
	for ch in CK.CHARS:
		rng.seed = 5
		var bp: Array = _make(ch)
		var b = bp[0]
		var p: Dictionary = bp[1]
		var set_: Dictionary = C.BASIC_ATTACKS[ch]
		var bad := 0
		for i in 600:
			if i % 20 == 0:
				match rng.randi() % 7:
					0: b.on_event({"type": "attack", "who": 7, "char": ch, "n": 1 + rng.randi() % set_.chain.size(), "air": false, "name": set_.chain[0].name, "windup": 60.0})
					1: b.on_event({"type": "swing", "who": 7})
					2: b.on_event({"type": "airJump", "who": 7})
					3: b.on_event({"type": "launch", "who": 7, "by": 9, "power": 9.0, "dx": rng.randf_range(-1, 1), "dy": rng.randf_range(-1, 1), "damage": rng.randf() * 150.0})
					4: b.on_event({"type": "hit", "ok": true, "target": 7, "by": 9})
					5: p.emote = rng.randi() % 5
					6: p.emote = -1
				p.stunned = rng.randf() < 0.3
				p.vic = rng.randf() < 0.1
			p.x += rng.randf_range(-0.1, 0.12)
			p.y += rng.randf_range(-0.1, 0.1)
			p.z = maxf(-0.2, p.z + rng.randf_range(-0.12, 0.11))
			p.yaw += rng.randf_range(-0.2, 0.2)
			_step(b, p)
			for v in b.cq:
				bad += 0 if is_finite(v) else 1
			for n in b.nodes:
				var tr: Transform3D = n.transform
				bad += 0 if tr.origin.is_finite() and tr.basis.x.is_finite() and tr.basis.y.is_finite() and tr.basis.z.is_finite() else 1
		check(bad == 0, "%s NaN %d" % [ch, bad])
		b.free()


# ---------- B2: 누른 프레임의 준비 자세 (F·R) ----------
const READY := {"skillCd": 0.0, "ult": 100.0, "ultMax": 100.0}


# 준비 자세가 시작됨 = 정한 동작을 하고 있고 몸이 밑 자세에서 움직였음
func _pressed(b, p: Dictionary, kind: String) -> bool:
	b.press_skill(p, kind)
	b.basic_step(p)
	var before: PackedFloat32Array = b.cq.duplicate()
	_step(b, p)
	var moved := 0.0
	for i in 36:
		moved = maxf(moved, absf(b.cq[i] - before[i]))
	return b.act != null and b.act.move in CK.PRESS[b.char_id] and moved > 0.05


func test_press_skill_same_frame() -> void:
	for ch in CK.CHARS:
		for kind in ["skill", "ult"]:
			var bp: Array = _make(ch)
			var b = bp[0]
			var p: Dictionary = bp[1]
			p.merge(READY, true)
			check(_pressed(b, p, kind), "%s %s 누른 다음 프레임에 준비 자세" % [ch, kind])
			for i in 9: # 150ms 까지는 기다림
				_step(b, p)
			check(b.act != null, "%s %s 확인을 기다리는 동안 자세 유지" % [ch, kind])
			for i in 5:
				_step(b, p)
			check(b.act == null, "%s %s 200ms 안에 확인이 없으면 풀림" % [ch, kind])
			for i in 60:
				_step(b, p)
			check(absf(b.cq[37]) < 0.05 and absf(b.cq[2] - CM.base(ch)[2]) < 0.12, "%s %s 밑 자세로 돌아옴" % [ch, kind])
			b.free()


func test_press_skill_refused() -> void:
	for ch in CK.CHARS:
		for c in [["skill", {"skillCd": 400.0}], ["ult", {"ult": 99.0}], ["skill", {"stunned": true}], ["ult", {"heldBy": 3}]]:
			var bp: Array = _make(ch)
			var p: Dictionary = bp[1]
			p.merge(READY, true)
			p.merge(c[1], true)
			check(not _pressed(bp[0], p, c[0]), "%s %s %s 이면 안 나옴" % [ch, c[0], c[1]])
			bp[0].free()


# 서버 확인이 오면 처음부터 다시 하지 않고 이어서 타격까지
func test_press_skill_confirmed() -> void:
	var sure := {"ninja": [["skillWindup", {"kind": "ninja", "ms": 150}], ["blink", {}]], "tank": [["skillWindup", {"kind": "tank", "ms": 150}], ["charge", {}]],
		"builder": [["wallWarn", {"cells": [], "ms": 350}], ["wallRise", {}]], "hook": [["skillWindup", {"kind": "hook", "ms": 150}], ["hookThrow", {"yaw": 0.0, "ms": 110}]]}
	for ch in CK.CHARS:
		var bp: Array = _make(ch)
		var b = bp[0]
		var p: Dictionary = bp[1]
		p.merge(READY, true)
		b.press_skill(p, "skill")
		for i in 4:
			_step(b, p)
		var t0: float = b.act.t0
		var e: Dictionary = {"type": sure[ch][0][0], "who": 7}
		e.merge(sure[ch][0][1])
		b.on_event(e)
		check(b.act != null and b.act.t0 == t0 and not b.act.get("local", false), "%s 확인이 와도 준비가 이어짐" % ch)
		for i in int(ceil(float(e.ms) / 1000.0 / DT)):
			_step(b, p)
		check(b.act != null and b.act.struck == null, "%s 서버가 칠 때까지 준비" % ch)
		e = {"type": sure[ch][1][0], "who": 7}
		e.merge(sure[ch][1][1])
		b.on_event(e)
		_step(b, p)
		check(_like(b.cq, CM.move(ch, CK.PRESS[ch][0]).S), "%s 확인된 기술의 타격 자세" % ch)
		b.free()


# 서버 예고가 없는 R: 확인되면 짧은 준비 뒤 저절로 타격. 거절이면 바로 풀림
func test_press_ult() -> void:
	for c in [["ninja", "empower", {"ms": 5000}], ["builder", "facade", {"id": 1, "ms": 900}]]:
		var bp: Array = _make(c[0])
		var b = bp[0]
		var p: Dictionary = bp[1]
		p.merge(READY, true)
		b.press_skill(p, "ult")
		_step(b, p)
		var e: Dictionary = {"type": c[1], "who": 7}
		e.merge(c[2])
		b.on_event(e)
		var hit := false
		for i in 14:
			_step(b, p)
			hit = hit or _like(b.cq, CM.move(c[0], CK.PRESS[c[0]][2]).S)
		check(hit, "%s R 타격 자세" % c[0])
		b.free()
	var bp: Array = _make("hook")
	bp[1].merge(READY, true)
	bp[0].press_skill(bp[1], "ult")
	_step(bp[0], bp[1])
	bp[0].on_event({"type": "ultFail", "who": 7, "reason": "target"})
	check(bp[0].act == null, "갈고리 R 헛손질이면 바로 풀림")
	bp[0].free()


# 평타 준비 중에 누르면 기억했다가 맞힌 순간 (서버 Cast 와 같음)
func test_press_after_hit() -> void:
	for ch in CK.CHARS:
		var bp: Array = _make(ch)
		var b = bp[0]
		var p: Dictionary = bp[1]
		p.merge(READY, true)
		var a: Dictionary = C.BASIC_ATTACKS[ch].chain[0]
		b.press_attack(p)
		b.basic_step(p)
		_step(b, p)
		b.on_event({"type": "attack", "who": 7, "char": ch, "n": 1, "air": false, "name": a.name, "windup": a.windup})
		b.press_skill(p, "skill")
		b.basic_step(p)
		check(b.act != null and not b.act.move in CK.PRESS[ch], "%s 평타 준비가 끊기지 않음" % ch)
		for i in int(round(float(a.windup) / 1000.0 / DT)):
			b.basic_step(p)
			_step(b, p)
		b.on_event({"type": "swing", "who": 7})
		b.on_event({"type": "hit", "who": 8, "target": 8, "by": 7, "ok": true, "kind": "push"})
		b.basic_step(p)
		_step(b, p)
		check(b.act != null and b.act.move == CK.PRESS[ch][0], "%s 맞히면 바로 기술 준비로" % ch)
		b.free()


# ---------- 빙글빙글 ----------
func test_swing_and_held() -> void:
	var bp: Array = _make("hook")
	var b = bp[0]
	b.on_event({"type": "hookSwing", "who": 7, "target": 8, "k": "", "ms": 900})
	for i in 40:
		var a := wrapf(i * DT * CK.RING.rate, -PI, PI)
		bp[1].swing = {"t": 8, "k": "", "a": a, "in": 900.0 - i * 16.0}
		b.clink = a
		_step(b, bp[1])
		if i > 8:
			check(absf(wrapf(b.cq[38] - a, -PI, PI)) < 0.01, "붙든 쪽을 봄 %.2f" % (b.cq[38] - a))
	bp[1].erase("swing")
	b.clink = null
	b.on_event({"type": "hookSwingEnd", "who": 7, "target": 8, "ok": true})
	_step(b, bp[1])
	check(b.act != null and b.act.move == "hookFling" and absf(b.cq[38]) < 0.3, "던지는 쪽으로 홱")
	b.free()
	for ch in CK.CHARS:
		bp = _make(ch)
		b = bp[0]
		bp[1].merge({"heldBy": 3, "stunned": true, "z": 0.6}, true)
		for i in 30:
			var a := wrapf(i * DT * CK.RING.rate, -PI, PI)
			bp[1].merge({"x": 1.5 * cos(a), "y": 1.5 * sin(a)}, true)
			b.clink = wrapf(a + PI, -PI, PI)
			_step(b, bp[1])
		check(b.cring.k == "held" and at(b, b.neck).z < 1.2 and b.cface_now == "fly", "%s 붙들려 누움" % ch)
		var hd := at(b, b.neck)
		var ft := (at(b, b.feet[0]) + at(b, b.feet[1])) / 2.0
		var out := Vector2(cos(b.clink), sin(b.clink))
		var lie := Vector2(hd.x - ft.x, hd.y - ft.y).dot(out) / (hd - ft).length() # 1 = 완전히 누워 머리가 돌리는 사람 쪽
		check(lie > 0.8, "%s 머리가 돌리는 사람 쪽 %.2f" % [ch, lie])
		bp[1].heldBy = 0
		b.clink = null
		b.on_event({"type": "launch", "who": 7, "by": 3, "power": 11.0, "dx": 1.0, "dy": 0.0})
		_step(b, bp[1])
		check(b.cfly != null and b.cfly.mode == "fly", "%s 풀리면 날아가는 자세" % ch)
		b.free()


# ---------- 동상·앞유리 ----------
func test_still_bodies() -> void:
	for ch in CK.CHARS:
		var bp: Array = _make(ch)
		var b = bp[0]
		var was: Material = b.drawn[0].mi.material_override
		b.still("mud")
		check(b.drawn[0].mi.material_override == Body._stone_mat, "%s 동상은 회색 한 재질" % ch)
		var q: PackedFloat32Array = b.cq.duplicate()
		bp[1].alive = false
		for i in 30:
			_step(b, bp[1])
		check(b.cq == q, "%s 굳은 채 안 움직임" % ch)
		b.still("train")
		check(b.drawn[0].mi.material_override == was, "%s 앞유리의 몸은 제 색" % ch)
		b.still("")
		bp[1].alive = true
		for i in 60:
			_step(b, bp[1])
		check(absf(b.cq[2] - CM.base(ch)[2]) < 0.12 and b.drawn[0].mi.material_override == was, "%s 다음 판엔 원래대로" % ch)
		b.free()


# ---------- 무기가 제 머리·몸통에 안 박힘 (때리는 순간·서 있을 때·걸을 때) ----------
func test_weapon_clear_of_body() -> void:
	for ch in ["builder", "hook"]:
		var b = _make(ch)[0]
		b.cground = true
		var list := [["서기", CM.base(ch)]]
		for i in 8:
			var q := CM.base(ch).duplicate()
			CM.walk(ch, q, i / 8.0, C.MOVE_SPEED, Vector2(1, 0))
			list.append(["걷기 %d" % i, q])
		for nm in CM.MOVES[ch]:
			for ph in ["W", "S", "F"]:
				if CM.move(ch, nm)[ph] != null:
					var q := CM.base(ch).duplicate()
					if ph == "F":
						CM.mix(q, CM.move(ch, nm).S, 1.0)
					CM.mix(q, CM.move(ch, nm)[ph], 1.0)
					list.append(["%s %s" % [nm, ph], q])
		var S: Dictionary = CK.SHAPE[ch]
		for it in list:
			b.cast_pose(it[1])
			var deep := 0.0
			for pt in WEAPON_PTS[ch]:
				var g: Vector3 = at(b, b.cn.weapon, pt)
				var h: Vector3 = _local(b, b.neck, g) - Vector3(0, 0, S.headZ)
				var r := Vector3(S.headR[0], S.headR[1], S.headR[2])
				deep = maxf(deep, (1.0 - (h / r).length()) * r.x)
			check(deep < 0.07, "%s %s 무기가 머리에 %.2f 박힘" % [ch, it[0], deep])
		b.free()


# 망치 머리 두 끝 둘레·컵 둘레
static var WEAPON_PTS := {"builder": _ring(0.6, 0.33, 0.212) + _ring(0.6, -0.33, 0.212) + _ring(0.6, 0.0, 0.212), "hook": [Vector3(0.64, 0.2, 0), Vector3(0.64, -0.2, 0), Vector3(0.64, 0, 0.2), Vector3(0.64, 0, -0.2), Vector3(0.42, 0, 0)]}


static func _ring(x: float, z: float, r: float) -> Array:
	var out := []
	for i in 8:
		out.append(Vector3(x + r * cos(i * TAU / 8.0), r * sin(i * TAU / 8.0), z))
	return out


static func _local(b, n: Node3D, g: Vector3) -> Vector3:
	var o := at(b, n)
	var ax := [at(b, n, Vector3(1, 0, 0)) - o, at(b, n, Vector3(0, 1, 0)) - o, at(b, n, Vector3(0, 0, 1)) - o]
	return Vector3((g - o).dot(ax[0]) / ax[0].length_squared(), (g - o).dot(ax[1]) / ax[1].length_squared(), (g - o).dot(ax[2]) / ax[2].length_squared())


# 전철 앞머리를 따라가고, 시멘트가 오르면 떠오르고, 다시 살아나면 원래대로 (world/bodies.gd)
class FakeMap extends Node3D:
	var front = Vector3(7.0, 3.0, 0.0)
	var grid_fn := Callable()
	func train_front(_i: int):
		return front


func test_dead_bodies_ride_and_stand() -> void:
	var Bodies := load("res://world/bodies.gd")
	var w = Bodies.new()
	var map := FakeMap.new()
	w.map_view = map
	var ids := [[21, "tank", {"cause": "train", "dir": -1, "lane": 0}], [22, "hook", {"cause": "mud"}], [23, "ninja", {"cause": "fall"}]]
	for it in ids:
		var root := Node3D.new()
		var b = Body.new()
		b.build(it[1], Color(0.9, 0.3, 0.2))
		root.add_child(b)
		w.add_child(root)
		w.nodes[it[0]] = {"root": root, "body": b}
		w.shown[it[0]] = Vector3(4.0, 5.0, 0.2)
		var e: Dictionary = {"type": "death", "who": it[0]}
		e.merge(it[2])
		w.on_event(e)
	check(not w.nodes[23].has("still"), "떨어진 사람은 안 남음")
	var dead := {"alive": false}
	var st := {"site": {"z": 0.4}}
	for ms in [1000.0, 1200.0]:
		w._show_still(w.nodes[21], dead, st, ms)
		w._show_still(w.nodes[22], dead, st, ms)
	var tr: Node3D = w.nodes[21].root
	check(tr.visible and absf(tr.scale.x - CK.STONE.flat) < 1e-4 and absf(-tr.position.z - (3.0 - CK.STONE.glass)) < 0.6, "앞유리에 납작 %s %s" % [tr.position, tr.scale])
	var was := tr.position
	map.front = Vector3(7.0, 1.0, 0.0)
	w._show_still(w.nodes[21], dead, st, 1300.0)
	check(absf((tr.position - was).length() - 2.0) < 1e-4, "전철과 같이 감")
	map.front = null
	w._show_still(w.nodes[21], dead, st, 1400.0)
	check(not tr.visible, "전철이 굴로 들어가면 안 보임")
	var mud: Node3D = w.nodes[22].root
	check(mud.visible and absf(mud.position.y - 0.2) < 1e-4, "동상은 굳은 자리")
	st.site.z = 2.0
	w._show_still(w.nodes[22], dead, st, 1500.0)
	check(absf(mud.position.y - (2.0 - CK.STONE.sunk)) < 1e-4, "시멘트가 차오르면 반쯤 묻힌 채 떠오름 %.2f" % mud.position.y)
	var grid := PackedByteArray() # 동상 위 (4, 5) 5층에 상자: 시멘트가 더 올라도 그 밑까지만
	grid.resize(10 * 10 * 12)
	grid[(5 * 10 + 5) * 10 + 4] = 1
	map.grid_fn = func(): return grid
	st["field"] = {"w": 10, "d": 10}
	st.site.z = 9.0
	w._show_still(w.nodes[22], dead, st, 1600.0)
	check(absf(mud.position.y - (5.0 - C.PLAYER_HEIGHT)) < 1e-4, "동상이 위 상자를 뚫고 나오지 않음 %.2f" % mud.position.y)
	for id in [21, 22]:
		w._show_still(w.nodes[id], {"alive": true}, st, 2000.0)
		check(not w.nodes[id].has("still") and w.nodes[id].root.scale == Vector3.ONE and w.nodes[id].body.cstill == "", "다음 판엔 원래대로")
	w.free()
	map.free()
