# 받은 상태 (자동 로드 Store): 프로토콜 처리 (client/main.js ws.onmessage 몫) + 최신 스냅샷 + 화면 위치 보간.
# **읽기 전용 창구**: 다른 묶음(world·chars·ui …)은 Store.state·Store.me()·Store.view_pos() 를 읽고 신호를 받기만. 쓰기는 G0 (core/) 만
# 서버로 보내기는 Store 의 함수 (create_room·join·send_room 등) 또는 PlayerInput (조작). 프로토콜 글자는 JS 화면과 같음
extends Node

const Prof := preload("res://core/prof.gd")
const Hitch := preload("res://core/hitch.gd")

const C := preload("res://core/config.gd")
const Interp := preload("res://core/interp.gd")
const Seat := preload("res://core/seat.gd")
const Predict := preload("res://core/predict.gd")
const Opts := preload("res://core/opts.gd")

# 방 안에서 joinError 를 받아 메뉴로 갈 때 이유 앞머리: 이유와 상관없는 말 (서버 이유가 '그런 방이 없습니다'·'꽉 찼습니다' 를 이미 말함).
# 서버 메시지에 이유 종류를 따로 넣지 않음 — JS 서버에도 붙으니 이유 글만 씀
const LEFT_BACK_FAILED := "방으로 돌아가지 못했습니다. "
# 서버를 끈 닫기 (Net.server_shutdown) 로 방을 비울 때 이유: C# Rooms.SHUTDOWN_REASON (서버가 보내는 left 의 이유) 와 같은 글 — tests/test_core.gd 가 서버 소스와 맞춰 봄
const LEFT_SHUTDOWN := "서버가 꺼졌습니다. 서버가 켜지면 다시 들어오세요."

signal rooms_changed(list: Dictionary) # 공개 방 목록 {rooms, count, max}
signal joined(room: Dictionary, rejoined: bool) # 방에 들어감 (welcome)
signal join_error(reason: String)
signal left_room(reason: String) # 방 밖으로 (left)
signal state_changed(state: Dictionary, prev: Dictionary) # 스냅샷마다 (grid 는 늘 채워 둠)
var _pieces_seen := {} # W41 히치 태그용: 이미 본 블록 id
signal game_event(e: Dictionary) # 스냅샷에 실려 온 이벤트 하나씩 (state_changed 다음)
signal grid_changed(version: int) # 격자가 바뀜 (gridVersion)

var my_id = null # 내 플레이어 id (int) — 방 밖이면 null
var room := {} # {code, name, public, practice, tutorial?, link?}
var state := {} # 최신 스냅샷 (JSON 그대로, 숫자는 float)
var prev_state := {}
var rooms_list := {}
var grid := PackedByteArray() # 격자 칸 (z * d + y) * w + x
var grid_version := -1
var pending_code := "" # 들어가려는 방 (명령줄 --room, 재접속)
var clock := Interp.SnapClock.new()
var tracks := {} # 플레이어 id -> [[t, x, y, z], ...] (interp.gd)
var view_time = null # 화면 서버 시각 (보간 기준, ms)
var _players_by_id := {}
var predict := Predict.new() # 내 몸 예측 (만화 판, core/predict.gd). 입력은 PlayerInput 이 넣음


func _ready() -> void:
	predict.on = not Opts.has("no-predict")
	Net.message.connect(_on_message)
	Net.opened.connect(_on_opened)
	Net.gave_up.connect(_on_gave_up)
	Net.server_shutdown.connect(_on_server_shutdown)


# ---------- 보내기 (방 밖·방 안 메시지, rooms.js 와 같은 모양) ----------
func create_room(name: String, nick: String) -> void:
	Net.send({"type": "create", "name": name, "nick": nick})


func join(code: String) -> void:
	pending_code = code.strip_edges().to_upper()
	var tok := Seat.token(pending_code)
	Net.send({"type": "rejoin", "code": pending_code, "token": tok} if tok != "" else {"type": "join", "code": pending_code})


func leave() -> void:
	if not room.is_empty():
		Seat.drop(str(room.code))
	if not Net.is_open(): # 끊긴 채면 보낼 수도 없고 서버의 left 도 안 옴 → 여기서 바로 방 밖으로 (다시 붙어도 그 방으로 안 돌아감)
		pending_code = ""
		if in_room():
			_clear_room("")
		return
	Net.send({"type": "leave"})


# 방 안 메시지 (addBot·start·setChar·setName …: server/rooms.js roomMessage 의 type 그대로)
func send_room(msg: Dictionary) -> void:
	Net.send(msg)


# ---------- 읽기 ----------
func in_room() -> bool:
	return my_id != null


func me() -> Dictionary:
	return player(my_id) if my_id != null else {}


func player(id) -> Dictionary:
	return _players_by_id.get(int(id), {}) if id != null else {}


func phase() -> String:
	return str(state.get("phase", ""))


# 화면에 그릴 위치 (게임 좌표 x, y 바닥 · z 위): 내 몸은 예측한 자리 (만화 판, core/predict.gd), 그 밖은 서버 시각보다 조금 늦게 두 스냅샷 사이에서 (client/interp.js, render.js 와 같은 지연)
func view_pos(id) -> Vector3:
	if my_id == null or id == null or int(id) != my_id:
		return _interp_pos(id)
	return predict.view if predict.active else predict.hand_over(_interp_pos(id), Net.now_ms())


func _interp_pos(id) -> Vector3:
	var p := player(id)
	if p.is_empty():
		return Vector3.ZERO
	var tr: Array = tracks.get(int(id), [])
	if view_time == null or tr.is_empty():
		return Vector3(p.x, p.y, p.z)
	var delay: float = C.INTERP_DELAY_SELF_MS if int(id) == my_id else C.INTERP_DELAY_MS
	var v = Interp.sample_track(tr, view_time - delay, C.INTERP_EXTRAP_MS)
	return v if v != null else Vector3(p.x, p.y, p.z)


func _process(delta: float) -> void:
	var _pt := Prof.now() # 성능 구간 (--perf-log 만, core/prof.gd)
	_prof_process(delta)
	Prof.add("store 시계", _pt)


func _prof_process(delta: float) -> void:
	# 화면 시계는 프레임 dt 로 흐름: 0.1초까지만, KO 슬로모션·히트스톱이면 느리게 (main.js dt = min(0.1, …) × ko.timeScale → render 의 snapClock.advance).
	# 예전엔 실제 시간 그대로라 마지막 킬 슬로모션에도 사람 위치는 제 빠르기로 움직였음 (몸 동작만 느림)
	view_time = clock.advance(Net.now_ms(), clock_dt_ms(delta, View.time_scale))


static func clock_dt_ms(delta: float, time_scale: float) -> float:
	return minf(0.1, delta) * time_scale * 1000.0


# ---------- 받기 ----------
func _on_opened(reconnect: bool) -> void:
	# 링크·명령줄로 정한 방, 또는 끊기기 전 방 → 자리 토큰이 있으면 같은 자리로
	if reconnect and not room.is_empty():
		pending_code = str(room.code)
	if pending_code != "":
		join(pending_code)


# 다시 붙기를 포기함 (Net.gave_up): 방 안이면 방을 비우고 메뉴로, 이유는 지금 상태 글
func _on_gave_up() -> void:
	if in_room():
		pending_code = ""
		_clear_room(Net.status)


# 서버를 끈 닫기 (Net.server_shutdown): 아직 방 안이면 서버의 left 를 못 읽은 것 (한 poll 에 left 와 닫기가 같이 옴) → 같은 이유로 방을 비우고 메뉴로
# (예전엔 다시 붙기를 다 쓸 때까지 약 60초 대기실·판에 갇힘). left 를 이미 처리했으면 방 밖이라 아무 일 없음
func _on_server_shutdown() -> void:
	if in_room():
		pending_code = ""
		_clear_room(LEFT_SHUTDOWN)


# 들어가기 거절 (joinError) 처리: 방 안에서 받았으면 다시 붙은 뒤 그 방으로 못 돌아간 것 (서버가 다시 켜져 방이 사라짐·자리 유지가 지났는데 방이 꽉 참) → 'left' (방을 비우고 메뉴로),
# 방 밖이면 'error' (메뉴 글만)
static func join_error_action(in_room_now: bool) -> String:
	return "left" if in_room_now else "error"


# 방 밖으로: 방·스냅샷·보간 기록을 비우고 left_room(reason). keep_seat 면 자리 토큰은 둠 (다른 창이 내 자리를 가져간 경우)
func _clear_room(reason: String, keep_seat := false) -> void:
	if not room.is_empty() and not keep_seat:
		Seat.drop(str(room.code))
	my_id = null
	Net.meter.leave_room()
	predict.reset()
	room = {}
	state = {}
	prev_state = {}
	tracks.clear()
	_players_by_id.clear()
	clock.reset()
	left_room.emit(reason)


func _on_message(m: Dictionary) -> void:
	match str(m.get("type", "")):
		"rooms":
			rooms_list = m
			rooms_changed.emit(m)
		"rejoinError":
			Seat.drop(str(m.code)) # 자리 유지 시간이 지났거나 방이 없어짐 → 보통 들어가기로
			Net.send({"type": "join", "code": m.code})
		"joinError":
			pending_code = ""
			if join_error_action(in_room()) == "left":
				_clear_room(LEFT_BACK_FAILED + str(m.get("reason", "")))
			else:
				join_error.emit(str(m.get("reason", "")))
		"welcome":
			my_id = int(m.id)
			predict.reset() # 서버도 이 접속의 번호를 1부터 다시 셈
			room = m.room
			Hitch.tag("방 입장", str(room.get("code", "")))
			pending_code = ""
			Seat.save(str(room.code), str(m.get("token", "")))
			joined.emit(room, bool(m.get("rejoined", false)))
		"left":
			_clear_room(str(m.get("reason", "")), bool(m.get("replaced", false)))
		"state":
			if my_id == null:
				return # 방을 나간 직후 남은 스냅샷
			_on_state(m)


# 한 프레임에 스냅샷이 여럿 오면 (net.gd _flush) 앞의 것은 light: 상태·보간 버퍼·격자·이벤트는 그대로, state_changed 만 마지막 것에서 한 번
# (prev 는 그 프레임 첫 스냅샷 전 상태 — 판 시작·끝 같은 바뀜을 놓치지 않게)
var _frame_prev = null


func _on_state(m: Dictionary) -> void:
	var light: bool = m.get("_light", false)
	if light and _frame_prev == null:
		_frame_prev = state
	prev_state = state
	if m.has("grid"):
		var g: Array = m.grid
		grid = PackedByteArray(g)
		grid_version = int(m.get("gridVersion", 0))
		grid_changed.emit(grid_version)
	state = m
	if Hitch.on and str(m.get("phase", "")) != str(prev_state.get("phase", "")):
		Hitch.tag("판 단계", str(m.get("phase", "")))
	if m.has("room"):
		room = m.room
	_players_by_id.clear()
	var t: float = m.time
	clock.on_snapshot(t, m.recvAt)
	var seen := {}
	for p in m.players:
		var id := int(p.id)
		_players_by_id[id] = p
		seen[id] = true
		if not tracks.has(id):
			tracks[id] = []
		Interp.push_track(tracks[id], t, p.x, p.y, p.z)
	for id in tracks.keys():
		if not seen.has(id):
			tracks.erase(id)
	if my_id != null:
		predict.on_state(m, me(), grid, m.recvAt, Net.meter.avg)
	var _ps := Prof.now()
	if not light:
		if _frame_prev != null:
			prev_state = _frame_prev
			_frame_prev = null
		state_changed.emit(state, prev_state)
	Prof.add("store ·state 신호 받는 쪽", _ps)
	if Hitch.on:
		for e in m.get("events", []):
			var who = e.get("who", e.get("by"))
			var ch := str(_players_by_id.get(int(who), {}).get("char", "")) if who != null else ""
			var et := Hitch.event_tag(e, ch)
			if not et.is_empty() and str(e.get("type", "")) != "hit": # 타격은 너무 잦아 뺌 (KO·스킬·필살기가 원인 후보)
				Hitch.tag(et[0], et[1])
				if Hitch.first("첫 이벤트", str(et[1])): # 이 실행에서 처음 본 종류 = 처음 쓰는 이펙트·재질 후보
					Hitch.tag("첫 이벤트", str(et[1]))
		var seen_p: Dictionary = {}
		for pc in m.get("pieces", []):
			seen_p[pc.get("id", -1)] = true
			if not _pieces_seen.has(pc.get("id", -1)):
				_pieces_seen[pc.get("id", -1)] = true
				Hitch.tag("블록 낙하 시작", "%s%s" % [str(pc.get("shape", "")), " (하늘)" if pc.get("sky", false) else ""])
		for id in _pieces_seen.keys():
			if not seen_p.has(id):
				_pieces_seen.erase(id)
	_ps = Prof.now()
	if Prof.on or Prof.hitch: # 재는 중이면 받는 쪽마다 따로 (같은 순서로 부름 — 동작 같음)
		var conns := get_signal_connection_list("game_event")
		for e in m.get("events", []):
			for c in conns:
				var _pc := Prof.now()
				(c.callable as Callable).call(e)
				var o = (c.callable as Callable).get_object()
				Prof.add("이벤트→%s.%s" % [str(o.get_script().resource_path.get_file()) if o != null and o.get_script() != null else "?", (c.callable as Callable).get_method()], _pc)
	else:
		for e in m.get("events", []):
			game_event.emit(e)
	Prof.add("store ·이벤트 신호 받는 쪽", _ps)
