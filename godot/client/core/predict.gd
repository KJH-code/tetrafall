# 내 조작 즉시 반응: 누른 입력을 서버 대답 전에 내 몸에 먼저 돌리고 (core/sim_move.gd), 스냅샷의 pr 이 오면 그 상태에서 아직 안 쓴 입력만 다시 돌려 고침.
# Store.predict 하나. 입력은 player_input.gd 가 30Hz 걸음마다 push, 프레임마다 frame (남은 시간만큼 한 걸음 더 그림), 화면 자리는 Store.view_pos(내 id).
# 만화 판 (스냅샷에 pr 이 있음) 에서만. 끄기: --no-predict → 입력 길까지 예전 그대로 (보간한 서버 자리)
extends RefCounted

const C := preload("res://core/config.gd")
const Sim := preload("res://core/sim_move.gd")

const PRED := {
	"melt_ms": 100.0, # 작은 어긋남을 이만큼에 녹임
	"snap": 0.6, # 칸. 이보다 크게 어긋나면 바로 맞춤
	"lunge": 1.2, # 칸. 내 평타가 나가며 한 걸음 내딛는 스냅샷이면 (탱크 어깨 박치기 0.8칸) 이만큼까지는 녹임 — 뚝 끊기지 않게
	"hand_ms": 150.0, # 예측 ↔ 보간을 갈아탈 때 (판 시작·끝) 이만큼에 옮김
	"hand_snap": 2.0, # 칸. 갈아탈 때 이보다 멀면 바로
	"held_ms": 200.0, # 갈고리에게 붙들렸다 풀리면 (돌던 자리 → 던지는 자리) 이만큼에 옮김
	"held_snap": 3.0, # 칸. 돌던 원의 지름까지는 옮겨 감
	"frame_steps": 3, # 한 프레임에 만드는 입력 수 상한 (서버 CMD_QUEUE_MAX — 더 보내도 버려짐)
	"acts_max": 6, # 입력 하나에 싣는 행동 수 상한 (서버 CMD_ACTS_MAX)
	"keep": 60, # 서버가 아직 안 쓴 입력을 이만큼까지 기억
	"gap_ms": 500.0, # 스냅샷 사이가 이보다 벌어지면 미리 누른 점프 기억을 버림
	"tiny": 0.0005, # 칸. 이보다 작은 차이는 고침으로 안 셈 (셈 오차)
	# 서버 입력 줄에 늘 남는 몫이 있으면 (멈칫한 뒤 등) 그만큼 늦게 맞음 → 걸음 시계를 조금 늦춰 줄임
	"spare_ms": 44.0, # 최근 입력이 다 이보다 오래 줄에서 기다렸으면 spare_keep 만 남기고 줄임
	"spare_keep": 36.0, # 한 틱 (33ms) + 조금. 더 줄이면 줄이 자꾸 비어 고침이 생김 (tools/feel_probe.gd 로 잼)
	"spare_window": 60, # 그걸 볼 스냅샷 수
	"drain": 0.05, # 줄이는 동안 걸음 시계를 이 비율만큼 늦춤
}
# 이 이벤트가 나에게 오면 녹이지 않고 바로 맞춤: 순간 베기·벽차기·부활·연습 제자리, 카드 발동은 SNAP_CARDS 만
const SNAP_EVENTS := ["blink", "wallKick", "respawn", "practiceReset", "tutorialStep"]
const SNAP_CARDS := ["duck", "swap"]

var on := true # --no-predict 면 거짓
var active := false # 지금 내 몸을 예측하는 중
var seq := 0 # 마지막으로 보낸 입력 번호
var pending: Array = [] # 서버가 아직 안 쓴 입력 [{seq, at, inp}]
var cur: Sim.Body = null # pending 을 다 돌린 뒤
var view := Vector3.ZERO # 이번 프레임 화면 자리 (게임 좌표)
var field := Sim.Field.new()
var trace = null # 재는 도구 (tools/feel_probe.gd): 배열이면 고침마다 {at, d, why} 를 넣음
var spare = null # 최근 입력이 서버 줄에서 기다린 가장 짧은 시간 (ms, 추정)

var _tick: float = 1000.0 / C.TICK_RATE
var _base: Sim.Body = null # 마지막 스냅샷의 서버 상태
var _base_q := 0
var _last_inp := {} # 서버가 마지막으로 쓴 입력 (줄이 비면 되풀이)
var _errs: Array = [] # 녹이는 중인 어긋남 [[x, y, z, 시작 시각, 걸리는 시간]]
var _n = null # 판 번호
var _hand = null # 예측을 막 끔: {from: Vector3, at, off} — Store.view_pos 가 보간 자리로 옮겨 감
var _join = null # 예측을 막 켬: {from: Vector3, snap, ms} — 다음 frame 이 그 자리에서 옮겨 감
var _held := false # 갈고리에게 붙들린 중 (예측 끔). 그동안 view 는 화면에 그린 보간 자리
var _zip_up: float = Sim.ZIP_UP # 매달리기 끝에 튀어 오르는 속도 (사람을 차면 HOOK_ZIP_UP)
var _waits: Array = []
var _drain := 0.0 # 더 늦출 시간 (ms)


# 방에 새로 들어옴·다시 붙음·나감: 서버가 번호를 1부터 다시 받음
func reset() -> void:
	active = false
	seq = 0
	pending.clear()
	cur = null
	_base = null
	_base_q = 0
	_last_inp = {}
	_errs.clear()
	_n = null
	_hand = null
	_join = null
	_held = false
	_waits.clear()
	_drain = 0.0
	spare = null


# 입력 하나 (30Hz 걸음): 번호를 붙여 기억하고 내 몸을 한 틱 움직임. 돌려줌: 번호
func push(inp: Dictionary, now: float) -> int:
	seq += 1
	pending.append({"seq": seq, "at": now, "inp": inp})
	while pending.size() > int(PRED.keep):
		pending.pop_front()
	if active:
		Sim.step(cur, inp, _tick, field)
	return seq


# 프레임마다: 다음 걸음까지 남은 시간 (part_ms) 만큼 지금 누른 입력으로 한 걸음 더 그림 → 누른 프레임에 바로 움직임
func frame(inp: Dictionary, part_ms: float, now: float) -> void:
	if not active:
		return
	var b := cur
	if part_ms > 0.01:
		b = cur.copy()
		Sim.step(b, inp, part_ms, field)
	if _join != null: # 막 켬: 그리던 자리에서 옮겨 감. 이번에 그릴 자리와 견줘야 그 프레임에 안 튐
		var d: Vector3 = _join.from - b.pos() - _melt(now)
		if d.length() < float(_join.snap):
			_errs.append([d, now, _join.ms])
		_join = null
	view = b.pos() + _melt(now)


func _melt(now: float) -> Vector3:
	var off := Vector3.ZERO
	for i in range(_errs.size() - 1, -1, -1):
		var e: Array = _errs[i]
		var k := 1.0 - (now - float(e[1])) / float(e[2])
		if k <= 0.0:
			_errs.remove_at(i)
		else:
			off += e[0] * minf(1.0, k)
	return off


# 스냅샷마다 (Store): st 스냅샷, p 내 칸, grid 격자. recv 받은 시각, rtt 왕복 (모르면 null)
func on_state(st: Dictionary, p: Dictionary, grid: PackedByteArray, recv: float, rtt = null) -> void:
	var ph := str(st.get("phase", ""))
	if not on or not p.has("pr"):
		_leave(p, recv)
		return
	var q := int(p.pr.q)
	var used: Array = []
	while not pending.is_empty() and int(pending[0].seq) <= q:
		used.append(pending.pop_front())
	if not used.is_empty():
		_measure(recv - float(used[-1].at), rtt)
	if not (ph == "playing" or ph == "countdown") or not p.get("alive", false) or p.get("controlling", false) or p.get("master", false):
		_base = null
		_leave(p, recv)
		return
	if p.pr.has("hd"):
		_base = null
		_leave(p, recv)
		_held = true
		return
	_set_field(st, grid)
	var t: float = st.time
	var b := Sim.Body.new()
	_carry_jump(b, used, t)
	b.from_snapshot(p, t)
	for e in st.get("events", []):
		if str(e.get("type", "")) == "hookZip" and int(e.who) == int(p.id):
			_zip_up = C.HOOK_ZIP_UP if str(e.get("k", "")) == "who" else Sim.ZIP_UP
	b.zu = _zip_up
	if ph == "countdown":
		b.start = t + float(st.get("round", {}).get("countdownLeft", 0.0))
	if not used.is_empty():
		_last_inp = used[-1].inp
	_base = b
	_base_q = q
	var next := b.copy()
	for c in pending:
		Sim.step(next, c.inp, _tick, field)
	var n = st.get("round", {}).get("n")
	var fresh: bool = n != _n # 새 판: 앞 판 자리에서 미끄러져 오지 않게
	_n = n
	if active:
		var d := Vector3(cur.x - next.x, cur.y - next.y, cur.z - next.z)
		_fix(d, "새 판" if fresh else _snap_event(st, int(p.id)), recv, float(PRED.lunge if _has_event(st, "swing", int(p.id)) else PRED.snap))
	else:
		active = true
		_hand = null
		_errs.clear()
		if not fresh:
			_join = {"from": view, "snap": float(PRED.held_snap if _held else PRED.hand_snap), "ms": float(PRED.held_ms if _held else PRED.hand_ms)}
		_held = false
	cur = next


# 어긋남 d (예전 자리 − 새 자리): 작으면 녹이고, 크거나 why 가 있으면 바로 맞춤
func _fix(d: Vector3, why: String, now: float, snap: float) -> void:
	var l := d.length()
	if l < float(PRED.tiny):
		return
	if why == "" and l >= snap:
		why = "큼"
	if trace != null:
		trace.append({"at": now, "d": l, "why": why})
	if why != "":
		_errs.clear()
	else:
		_errs.append([d, now, float(PRED.melt_ms)])


static func _has_event(st: Dictionary, type: String, id: int) -> bool:
	for e in st.get("events", []):
		if str(e.get("type", "")) == type and e.get("who") != null and int(e.who) == id:
			return true
	return false


static func _snap_event(st: Dictionary, id: int) -> String:
	for e in st.get("events", []):
		var ty := str(e.get("type", ""))
		var mine: bool = (e.get("who") != null and int(e.who) == id) or (e.get("with") != null and int(e.with) == id)
		if mine and (ty in SNAP_EVENTS or (ty == "cardUse" and str(e.get("card", "")) in SNAP_CARDS)):
			return ty
	return ""


# pr 에 없는 두 가지 — 미리 누른 점프 (jq)·멈칫 중 누른 2단 점프 (aq): 앞 스냅샷의 서버 상태에서 그 사이 쓰인 입력을 돌려 이어받음
func _carry_jump(b: Sim.Body, used: Array, t: float) -> void:
	if _base == null or t <= _base.t or t - _base.t > float(PRED.gap_ms):
		return
	var ticks := roundi((t - _base.t) / _tick)
	var r := _base.copy()
	var hold := _last_inp.duplicate()
	hold["acts"] = []
	for i in ticks - used.size():
		if _last_inp.is_empty():
			break
		Sim.step(r, hold, _tick, field) # 줄이 비어 마지막 입력을 되풀이한 틱
	for i in used.size():
		if used.size() - i > ticks:
			Sim.acts(r, used[i].inp) # 줄이 넘쳐 행동만 처리한 입력
		else:
			Sim.step(r, used[i].inp, _tick, field)
	b.jq = r.jq
	b.aq = r.aq


func _set_field(st: Dictionary, grid: PackedByteArray) -> void:
	var f: Dictionary = st.get("field", {})
	field.w = int(f.get("w", 0))
	field.d = int(f.get("d", 0))
	field.h = int(f.get("h", 0))
	field.grid = grid
	var roof = st.get("roof")
	field.edge = int(roof.get("edge", 0)) if roof is Dictionary else 0
	field.pieces = {}
	for pc in st.get("pieces", []):
		for c in pc.cells:
			field.pieces[Vector3i(int(c[0]), int(c[1]), int(c[2]))] = true


# 예측 끔 (죽음·판 끝·조종 중): 화면 자리는 보간으로 옮겨 감
func _leave(p: Dictionary, now: float) -> void:
	if active:
		_hand = {"from": view, "at": now, "off": null} if p.get("alive", false) else null
	active = false
	_join = null
	_held = false
	cur = null
	_errs.clear()


# 예측이 꺼졌을 때 Store.view_pos: 보간 자리 v 에, 끄기 직전 자리에서 옮겨 오는 몫을 더함
func hand_over(v: Vector3, now: float) -> Vector3:
	var out := _hand_off(v, now)
	if _held:
		view = out # 풀리면 여기서부터 옮겨 감
	return out


func _hand_off(v: Vector3, now: float) -> Vector3:
	if _hand == null:
		return v
	if _hand.off == null:
		var d: Vector3 = _hand.from - v
		_hand.off = d if d.length() < float(PRED.hand_snap) else Vector3.ZERO
	var k := 1.0 - (now - float(_hand.at)) / float(PRED.hand_ms)
	if k <= 0.0:
		_hand = null
		return v
	return v + _hand.off * minf(1.0, k)


# ---------- 걸음 시계: 서버 줄에 늘 남는 몫 줄이기 ----------
# ack = 보낸 때부터 그 번호가 쓰인 스냅샷이 올 때까지 (ms). 왕복을 빼면 줄에서 기다린 시간. 가장 짧은 것도 한 틱을 넘으면 그만큼은 늘 남는 몫
func _measure(ack: float, rtt) -> void:
	if rtt == null:
		return
	_waits.append(ack - float(rtt))
	if _waits.size() < int(PRED.spare_window):
		return
	spare = _waits.min()
	_waits.pop_front()
	if _drain <= 0.0 and float(spare) > float(PRED.spare_ms):
		_drain = minf(_tick, float(spare) - float(PRED.spare_keep))


# 이번 프레임에 걸음 시계를 얼마나 흘릴까 (ms)
func clock(dt_ms: float) -> float:
	if _drain <= 0.0:
		return dt_ms
	var cut := minf(_drain, dt_ms * float(PRED.drain))
	_drain -= cut
	if _drain <= 0.0:
		_waits.clear() # 줄인 뒤의 값으로 다시 잼
	return dt_ms - cut
