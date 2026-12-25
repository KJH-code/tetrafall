# 카메라 (render.js render 끝 부분 + main.js 관전 조작): 3인칭 (기본 — 어깨 너머, 막히면 당김, 수치 world/cam_math.gd TP) · 1인칭 · 관전 따라가기·전체 보기 (camera.js 궤도)
# · 하늘 시점 (블록 조종·마스터: 비스듬한 원근, 90도 돌리기, 1인칭에서 날아오름). 계산은 게임 좌표, 마지막에 Co.gxyz 로 고도 좌표
# 정하는 것: View.mode ("first" | "third" | "sky" | "spectate"), View.spectate_target, PlayerInput.sky
extends Node3D

const C := preload("res://core/config.gd")
const Co := preload("res://core/coords.gd")
const Keys := preload("res://core/keys.gd")
const Cam := preload("res://world/cam_math.gd")
const SkyV := preload("res://world/sky_view.gd")
const WC := preload("res://world/world_config.gd")
const Vic := preload("res://world/victory.gd")
const SpecCam := preload("res://world/spec_cam.gd")
const G3 := preload("res://shaders/g3.gd")
const SubC := preload("res://world/subway_config.gd")

var cam := Camera3D.new()
var sky_blend := 0.0 # 0 = 1·3인칭, 1 = 하늘 (SKY_TRANSITION_MS 동안 섞임)
var sky_yaw := 0.0 # 하늘 화면 위쪽 방향 (게임 yaw)
var sky_yaw_shown = null
var tp_dist = null # 3인칭 실제 거리 (막히면 줄어듦)
var tp_at = null # 카메라가 따라가는 내 몸 자리 (Cam.follow_pos — 짧게 부드럽게)
var tp_side = null # 피벗을 옆으로 민 거리 (설 자리가 막히면 줄어듦)
var tp_eye = null # 지난 프레임 카메라 자리
var tp_up := 0.0 # 피벗을 머리 위로 올린 높이 (높은 벽이 화면을 덮으면)
var tp_yaw := 0.0
var tp_pitch := 0.0
var spec_dist = null # c10 관전 따라가기 실제 거리 (따라가기가 아니면 null)
var spec_cam = null # C2 그 카메라의 상태 (SpecCam 하나 — 벽·쌓인 블록에 막히면 위·옆으로 돌아감)
var _spec_key = null # 그 상태의 [대상 id, 판 번호] — 바뀌면 처음부터
var overview_z = null
var spec := {"target": null, "overview": false, "round": null, "dist": C.SPECTATE_DIST, "overview_dist": C.SPECTATE_OVERVIEW_DIST}
var eye := {"x": 0.0, "y": 0.0, "z": 0.0} # 이번 프레임 카메라 (게임 좌표) — 확인용
var hook = null # KO 연출 등이 카메라를 덮어씀: Callable(cam: Camera3D) (render.js camHook)
var over_at = null # 판 끝 시각 (ms, 연습이면 null)
var vic_plan = null # Vic.plan (슬로모션이 이어지는 동안 클로즈업 시작을 뒤로 밂)
var vic_t := 0.0 # 승자·셀카 카메라가 날아간 시간 (초)
var last_phase := ""
var ghost_aim = null # world/ghost_aim.gd 노드 (World 가 넣음)
var bodies = null # world/bodies.gd 노드 (World 가 넣음): 클로즈업 대상 몸을 찾음 (close_uncut). 없으면 (테스트) 아무것도 안 함
var _uncut = null # 지금 가까운 몸 깎기를 꺼 둔 몸 (WeakRef, 없으면 null)
var ghost_refuse_at := -1e9 # 안 되는 투하를 누른 시각 (G4 조준 원 흔들림 자리)
var field_size = null # 그리는 판 크기 (World 가 정함: 대기실 미리보기면 미리보기 판)
var force := "" # 확인용 (명령줄 --world-view): "over" 늘 전체 보기 (WC.OVER_POSE), "third"·"first" 시점 고정


func _ready() -> void:
	cam.fov = C.FOV_DEFAULT
	cam.near = WC.CAM_CLIP[0]
	cam.far = WC.CAM_CLIP[1]
	add_child(cam)
	cam.current = true
	PlayerInput.ui_action.connect(_on_ui)
	Store.game_event.connect(_on_event)


# 내 유령 투하를 서버가 안 받음 (서버 이벤트 ghostDropFail {who, reason} — 쿨·칸 꽉 참 등): 조준 원만 살짝 흔들림, 글자 없음 (JS ghostRefuse)
static func refuse_from(e: Dictionary, my_id) -> bool:
	return str(e.get("type", "")) == "ghostDropFail" and my_id != null and e.get("who") != null and int(e.get("who")) == int(my_id)


func _on_event(e: Dictionary) -> void:
	if str(e.get("type", "")) == "finalKill" and e.get("x") != null:
		_ko_at = Vector3(float(e.x), float(e.y), maxf(0.0, float(e.get("z", 0.0))))
	if refuse_from(e, Store.my_id):
		ghost_refuse_at = Time.get_ticks_msec() * 1.0


func third() -> bool:
	if force == "third" or force == "first":
		return force == "third"
	return bool(View.settings.get("third", true))


func _on_ui(id: String, pressed: bool) -> void:
	if not pressed:
		return
	if id == "view":
		View.set_setting("third", not third())
	elif (id == "viewL" or id == "viewR") and PlayerInput.sky:
		var y := SkyV.turn_yaw(PlayerInput.yaw, 1 if id == "viewL" else -1)
		PlayerInput.set_yaw_pitch(y, PlayerInput.pitch)
		sky_yaw = y


# ---------- 관전 (main.js spectating·nextTarget·마우스·휠·점프 키) ----------
func spectating() -> bool:
	var ph := Store.phase()
	var me := Store.me()
	return (ph == "playing" or ph == "countdown") and not me.is_empty() and not me.alive


func alive_others() -> Array:
	var out := []
	for p in Store.state.get("players", []):
		if p.alive and not p.get("master", false) and (Store.my_id == null or int(p.id) != Store.my_id):
			out.append(p)
	out.sort_custom(func(a, b): return a.slot < b.slot)
	return out


func next_target(dir := 1) -> void:
	var list := alive_others()
	if list.is_empty():
		spec.target = null
		return
	var i := -1
	for k in list.size():
		if spec.target != null and int(list[k].id) == int(spec.target):
			i = k
	spec.target = int(list[(i + dir + list.size()) % list.size()].id)
	spec.overview = false


func _unhandled_input(e: InputEvent) -> void:
	if not spectating() or PlayerInput.ui_blocking:
		return
	if e is InputEventMouseButton and e.pressed:
		match e.button_index:
			MOUSE_BUTTON_LEFT:
				var cd = Store.me().get("ghostCd")
				if cd == null:
					if PlayerInput.locked:
						next_target(1)
				elif ghost_aim != null and ghost_aim.aim != null and float(cd) == 0.0:
					Store.send_room({"type": "ghostDrop", "x": ghost_aim.aim.x, "y": ghost_aim.aim.y}) # 유령 투하 판: 클릭 = 조준한 칸에 떨어뜨리기 (다음 사람은 점프 키)
				else:
					ghost_refuse_at = Time.get_ticks_msec() * 1.0
			MOUSE_BUTTON_RIGHT:
				spec.overview = not spec.overview
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				var k: float = C.SPECTATE_ZOOM_STEP if e.button_index == MOUSE_BUTTON_WHEEL_DOWN else 1.0 / C.SPECTATE_ZOOM_STEP
				if spec.overview or Store.player(spec.target).is_empty():
					spec.overview_dist = clampf(spec.overview_dist * k, C.SPECTATE_OVERVIEW_MIN, C.SPECTATE_OVERVIEW_MAX)
				else:
					spec.dist = clampf(spec.dist * k, C.SPECTATE_DIST_MIN, C.SPECTATE_DIST_MAX)
	elif e is InputEventKey and e.pressed and not e.echo:
		if Keys.norm_code(Keys.event_code(e)) == str(PlayerInput.binds.get("jump", "")):
			next_target(1)


func update_spectate() -> void:
	var rd = Store.state.get("round", {})
	var n = rd.get("n") if typeof(rd) == TYPE_DICTIONARY else null
	if spec.round != n:
		spec.merge({"target": null, "overview": false, "round": n}, true)
	if not spectating():
		View.spectate_target = null
		return
	var t := Store.player(spec.target)
	if not spec.overview and (t.is_empty() or not t.alive):
		next_target()
	View.spectate_target = null if spec.overview else spec.target


# ---------- 프레임 앞: 시점 정하기 (몸 숨김에 씀) ----------
func pre(dt: float) -> void:
	var me := Store.me()
	var sky: bool = not me.is_empty() and me.alive and (me.get("controlling", false) or me.get("master", false))
	if sky and not PlayerInput.sky:
		# 조종 시작: 보던 방향을 90도 단위로 맞추고 그 방향을 하늘 화면 위쪽으로
		var snapped := roundf(PlayerInput.yaw / (PI / 2.0)) * (PI / 2.0)
		PlayerInput.set_yaw_pitch(snapped, PlayerInput.pitch)
		sky_yaw = snapped
	PlayerInput.sky = sky
	var step := dt * 1000.0 / C.SKY_TRANSITION_MS
	sky_blend = minf(1.0, sky_blend + step) if sky else maxf(0.0, sky_blend - step)
	update_spectate()
	update_victory()
	var mode := "spectate"
	if sky:
		mode = "sky"
	elif not me.is_empty() and me.alive:
		mode = "third" if third() else "first"
	View.set_mode(mode)


# 판 끝 연출 단계 (client/main.js 판 끝 + overStage): playing → over 에 승자 고르기, 마지막 킬 슬로모션 (View.time_scale < 1) 이 이어지면 클로즈업을 그 뒤로
func update_victory() -> void:
	var st := Store.state
	var ph := Store.phase()
	var now := Net.now_ms() # 재연이면 가상 시계 (실제 시계면 느린 기계의 재연에서 느린 그림 단계를 건너뜀)
	if last_phase == "playing" and ph == "over" and st.get("practice") == null:
		over_at = now
		View.victory_id = Vic.star_of(st)
		vic_plan = Vic.plan(View.victory_id != null, 0.0, reduced())
	last_phase = ph
	if ph == "over" and st.get("match") is Dictionary:
		_match_victory(st, now)
		return
	_stage_at = now
	if ph != "over" or over_at == null:
		over_at = null
		vic_plan = null
		View.victory_id = null
		View.victory_stage = "lobby"
		return
	var t: float = now - over_at
	var stg := Vic.stage(vic_plan, t)
	if View.time_scale < 1.0 and (stg == "slow" or stg == "closeup"):
		vic_plan = Vic.plan(View.victory_id != null, t + 1.0, reduced()) # 아직 슬로모션: 클로즈업은 끝난 뒤
		stg = Vic.stage(vic_plan, t)
	View.victory_stage = stg


# 매치 (만화 판) 는 서버 단계 (match.stage) 대로 — 판 중간에 들어와도 맞음
var _stage_at := 0.0 # 지금 단계가 시작된 시각 (ms)


func _match_victory(st: Dictionary, now: float) -> void:
	var was := str(View.victory_stage)
	var stg := Vic.match_stage(str(st["match"].get("stage", "")), View.time_scale < 1.0, was, now - _stage_at)
	if stg != was:
		_stage_at = now
	View.victory_id = null if stg == "lobby" else Vic.champion(st) if stg == "cover" else Vic.star_of(st)
	View.victory_stage = stg


func reduced() -> bool:
	return bool(View.settings.get("reducedMotion", false)) or bool(View.settings.get("lowGfx", false))


# 1인칭이면 내 몸 숨김 (3인칭은 카메라가 머리 속으로 당겨졌을 때만)
func hide_me() -> bool:
	var me := Store.me()
	if me.is_empty() or not me.alive or sky_blend > 0.0 or close_id() != null or View.victory_stage == "pick" or force == "over":
		return false
	return not third() or (tp_dist if tp_dist != null else float(Cam.TP.dist)) < float(Cam.TP.hide)


# ---------- 카메라 놓기 ----------
# shown: id -> 화면 위치 (게임 좌표 Vector3, Bodies.shown). solid: Callable(x, y, z) -> bool (격자)
func place(dt: float, shown: Dictionary, solid: Callable) -> void:
	var st := Store.state
	var f: Dictionary = st.get("field", {"w": C.GRID_W, "d": C.GRID_W})
	var w: float = f.w if field_size == null else field_size.x
	var d: float = f.d if field_size == null else field_size.y
	var me := Store.me()
	var yaw := PlayerInput.yaw
	var pitch := PlayerInput.pitch
	var look := {}
	var fov: float = float(View.settings.get("fov", C.FOV_DEFAULT))
	var pieces := SpecCam.cells_of(st.get("pieces", []))
	var see := wires(st)
	var mine = shown.get(Store.my_id) if Store.my_id != null else null
	var who = mine if not me.is_empty() and me.alive else shown.get(int(View.spectate_target)) if View.spectate_target != null else null
	var walls := solid
	var room := AABB() # 지하철: 역의 벽 (subway_city.gd)
	if st.get("sub") is Dictionary and who != null:
		var R: Dictionary = SubC.CITY
		var sx: float = R.side - Cam.ROOM_SIDE_IN
		room = AABB(Vector3(-sx, -R.end, R.pit - R.dark), Vector3(w + 2.0 * sx, d + 2.0 * R.end, R.ceil - R.pit + R.dark))
		walls = Cam.roomed(solid, room.position, room.end, who)
	var block := Cam.blocker(walls, pieces, see) # 카메라를 막는 칸 (비치는 칸은 뺌)
	near_to(dt, st, w, d, solid)
	var following := false # c10: 이번 프레임이 관전 따라가기 갈래인가 (아니면 spec_dist 를 잊음)
	if force == "over":
		me = {}
		yaw = WC.OVER_POSE[0]
		pitch = WC.OVER_POSE[1]
	if not me.is_empty() and me.alive and third() and mine != null:
		third_person(dt, mine, yaw, pitch, block, look, Cam.blocker(walls, {}, see), Cam.roomed(_nothing, room.position, room.end, who) if room.size.x > 0.0 else null)
	elif not me.is_empty() and me.alive and mine != null:
		var s := first_eye(dt, mine, int(me.heldBy) != 0 if me.get("heldBy") != null else false)
		eye = {"x": s.x, "y": s.y, "z": s.z + C.EYE_HEIGHT}
		var cp := cos(pitch)
		look = {"x": eye.x + cp * cos(yaw), "y": eye.y + cp * sin(yaw), "z": eye.z + sin(pitch)}
	elif force != "over" and View.spectate_target != null and shown.has(int(View.spectate_target)):
		# c10: 조금 내려다봄 (SpecCam.orbit_pitch). C2: 대상 뒤가 막히면 머리 속까지 당기는 대신 위·옆으로 돌아감 (world/spec_cam.gd step)
		var s: Vector3 = shown[int(View.spectate_target)]
		following = true
		var key := [int(View.spectate_target), spec.round]
		if key != _spec_key:
			_spec_key = key
			spec_cam = SpecCam.new()
		look = {"x": s.x, "y": s.y, "z": s.z + float(SpecCam.SPEC.look_up)}
		var e: Vector3 = spec_cam.step(dt, s, yaw, pitch, spec.dist * lerpf(1.0, float(Cam.SHRINK.watch), near_k), walls, pieces, see)
		spec_dist = spec_cam.dist
		eye = {"x": e.x, "y": e.y, "z": e.z}
	else:
		# 전체 보기: 필드 가운데, 살아 있는 사람들 높이로 천천히 따라 올라감
		var sum := 0.0
		var n := 0
		for p in st.get("players", []):
			if p.alive and shown.has(int(p.id)):
				sum += shown[int(p.id)].z
				n += 1
		var want := sum / n + C.SPECTATE_LOOK_UP if n > 0 else 2.0
		if overview_z == null:
			overview_z = want
		overview_z += (want - overview_z) * (1.0 - exp(-C.SPECTATE_OVERVIEW_FOLLOW * dt))
		look = {"x": w / 2.0, "y": d / 2.0, "z": overview_z}
		var e := Cam.orbit_eye(look, yaw, pitch, spec.overview_dist * over_k)
		eye = {"x": e.x, "y": e.y, "z": maxf(0.5, e.z)}
	if room.size.x > 0.0 and not room.has_point(who): # 벽 너머까지 날아감: 카메라는 벽 안에 남음
		var e := Vector3(eye.x, eye.y, eye.z)
		var q := e.clamp(room.position + Vector3.ONE * float(Cam.TP.hide), room.end - Vector3.ONE * float(Cam.TP.hide)) - e
		for v in [eye, look]:
			v.x += q.x
			v.y += q.y
			v.z += q.z
	if not (not me.is_empty() and me.alive and third()):
		third_reset()
	else:
		fov *= float(Cam.TP.fov_k)
	if not following:
		_spec_key = null
		spec_cam = null
		spec_dist = null
	if ghost_aim != null:
		ghost_aim.follow = shown[int(View.spectate_target)] if following else null # c11: 조준 상자 면이 화면에서 이 대상을 덮으면 지움 (world/ghost_aim.gd)
	var watch := close_id() == null and View.victory_stage != "pick"
	var mine3: bool = not following and not me.is_empty() and me.alive and third() and mine != null and sky_blend == 0.0
	spec_thin(dt, shown, look, following and watch, fov if (following or mine3) and watch else 0.0) # victory_camera 가 eye 를 바꾸기 전 — 관전·3인칭 카메라 자리로 봄
	var own := eye
	slow_camera(shown, look, Cam.blocker(solid, pieces, {}))
	if _slow_at != null: # 느린 장면 카메라가 승자를 잡음: 자리를 옮긴 것이라 바로 엶
		hole_to(dt, shown[int(View.victory_id)], true)
	else:
		hole_to(dt, who if (following or mine3) and watch and is_same(own, eye) and playing(st) else null)
	victory_camera(dt, shown, look, solid)
	_last_shot = [Vector3(eye.x, eye.y, eye.z), Vector3(look.x, look.y, look.z)]
	var at := Co.gxyz(eye.x, eye.y, eye.z)
	var to := Co.gxyz(look.x, look.y, look.z)
	sky_yaw_shown = sky_yaw if sky_yaw_shown == null or sky_blend == 0.0 else SkyV.ease_yaw(sky_yaw_shown, sky_yaw, minf(1.0, dt * 1000.0 / C.SKY_VIEW.turnMs * 3.0))
	if sky_blend > 0.0:
		var vp := get_viewport().get_visible_rect().size
		var P := SkyV.sky_pose(w, d, sky_yaw_shown, vp.x / maxf(1.0, vp.y))
		var t := sky_blend * sky_blend * (3.0 - 2.0 * sky_blend)
		fov = lerpf(fov, P.fov, t)
		at = at.lerp(Co.gxyz(P.pos[0], P.pos[1], P.pos[2]), t)
		to = to.lerp(Co.gxyz(P.look[0], P.look[1], P.look[2]), t)
	cam.fov = fov
	cam.position = at
	if not at.is_equal_approx(to):
		var dirv := (to - at).normalized()
		cam.look_at_from_position(at, to, Vector3.UP if absf(dirv.y) < 0.999 else Vector3.FORWARD) # 트리 밖 (테스트) 에서도 됨
	# 흔들림·마지막 킬 줌·화면 끝 KO 빛 (render.js: 승자 클로즈업·셀카 중에도 camHook). 하늘 시점이면 fx 가 안 함
	if hook != null:
		hook.call(cam)
		if following or mine3: # 흔들림이 카메라를 옆 칸 속으로 밀지 않게
			var q := Cam.shaken(Co.game(at), Co.game(cam.position), block)
			cam.position = Co.gxyz(q.x, q.y, q.z)
	if _slow_at != null: # KO 난 쪽을 보느라 승자가 화면 밖으로 나가지 않게
		Cam.keep_in(cam, Co.gxyz(_slow_at.x, _slow_at.y, _slow_at.z), float(Vic.MATCH.slow.keep))


# 1인칭 발 자리: 평소엔 몸 그대로, 붙들려 도는 동안만 늦게 따라감 (Cam.FIRST)
var _held_at = null
var _held_k := 0.0


func first_eye(dt: float, mine: Vector3, held: bool) -> Vector3:
	_held_k = 1.0 if held else move_toward(_held_k, 0.0, dt / float(Cam.FIRST.back_s))
	if _held_k <= 0.0 or (_held_at != null and (_held_at as Vector3).distance_to(mine) > float(Cam.TP.cut)):
		_held_at = null
		return mine
	_held_at = mine if _held_at == null else (_held_at as Vector3).lerp(mine, 1.0 - exp(-dt * 1000.0 / float(Cam.FIRST.held_ms)))
	return mine.lerp(_held_at, _held_k)


# 3인칭 자리: 바라보는 쪽은 마우스 그대로, 자리만 짧게 따라감. look 에 바라볼 점을 채움
# block 카메라가 설 수 없는 칸 (떨어지는 칸까지), still 그중 가만히 있는 것 (null 이면 block), hard 카메라가 못 넘는 벽 (역의 벽, 없으면 null)
# 가리는 칸은 셰이더가 몸 둘레를 뚫으므로 (Cam.HOLE) 당기지 않음. 설 자리가 칸 속이거나 벽이 화면 가운데까지 덮을 때만 위·옆으로 옮김 (Cam.TP.spots)
var tp_pick := 0 # 지금 쓰는 자리 (TP.spots 번호)
var _pick_s := 0.0 # 그보다 앞 자리가 쓸 만해진 뒤 흐른 시간
var near_k := 0.0 # 후반에 다가간 정도 0~1 (Cam.SHRINK)


func third_person(dt: float, mine: Vector3, yaw: float, pitch: float, block: Callable, look: Dictionary, still = null, hard = null) -> void:
	var T := Cam.TP
	var was = tp_at
	tp_at = Cam.follow_pos(tp_at, mine, dt)
	var s: Vector3 = tp_at
	var smooth: bool = was != null and (was as Vector3).distance_to(s) <= 1.0 and dt > 0.0
	var swing := absf(angle_difference(tp_yaw, yaw)) + absf(pitch - tp_pitch)
	tp_yaw = yaw
	tp_pitch = pitch
	var right := Vector3(sin(yaw), -cos(yaw), 0.0)
	var dir := Cam.orbit_dir(yaw, Cam.orbit_pitch(pitch))
	var head := s + Vector3(0, 0, float(T.up))
	var most := float(T.dist) * lerpf(1.0, float(Cam.SHRINK.mine), near_k)
	var floor_z := s.z + float(T.min_z)
	var walls: Callable = still if still != null else block
	# 쓸 만한 첫 자리. 앞 자리로 돌아가는 것은 잠깐 (back_s) 이어서 쓸 만할 때만
	var best := 0
	var best_k := -INF
	for i in T.spots.size():
		var pivot := head + right * float(T.side) * float(T.spots[i][0]) + Vector3(0, 0, float(T.spots[i][1]))
		var far := _far(pivot, dir, most, floor_z, hard)
		var d := Cam.open_spot(pivot, dir, minf(float(T.near_ok), far), far, block)
		var k := 0.0 if d < 0.0 else 1.0
		if d >= 0.0 and _ahead_open(pivot, dir * d, yaw, pitch, float(T.spots[i][1]), walls):
			k = 2.0
		if k > best_k:
			best = i
			best_k = k
		if k >= 2.0:
			break
	if best < tp_pick and smooth:
		_pick_s += dt
		if _pick_s >= float(T.back_s):
			tp_pick = best
	else:
		tp_pick = best
		_pick_s = 0.0
	var at: Array = T.spots[tp_pick]
	var side := float(T.side) * float(at[0])
	if tp_side == null or not smooth:
		tp_side = side
		tp_up = float(at[1])
	else:
		tp_side = move_toward(tp_side, side, dt * float(T.side_in))
		tp_up = move_toward(tp_up, float(at[1]), dt * float(T.raise_in if float(at[1]) > tp_up else T.raise_out))
	var pivot := head + right * float(tp_side) + Vector3(0, 0, tp_up)
	var far := _far(pivot, dir, most, floor_z, hard)
	var want := Cam.open_spot(pivot, dir, float(T.min), far, block)
	if want < 0.0:
		want = float(T.min)
	if tp_dist == null:
		tp_dist = want
	else:
		tp_dist = maxf(want, tp_dist - float(T.in_max) * dt) if want < tp_dist else Cam.follow_dist(tp_dist, want, dt, float(T.out))
		tp_dist = minf(tp_dist, far)
		if not Cam.is_free(pivot + dir * float(tp_dist), block):
			tp_dist = Cam.near_spot(pivot, dir, tp_dist, float(T.min), far, block) if want - tp_dist < 1.0 or tp_dist >= float(T.near_ok) else want
	var e := pivot + dir * float(tp_dist)
	if smooth and tp_eye != null:
		e = Cam.slip(tp_eye, e, dt, swing * float(T.dist), block)
	e = Cam.off_walls(e, block)
	tp_eye = e
	eye = {"x": e.x, "y": e.y, "z": e.z}
	var vp := Cam.keep_waist(Cam.view_pitch(pitch, tp_up), e, s, yaw, float(tp_dist), float(View.settings.get("fov", C.FOV_DEFAULT)) * float(T.fov_k))
	look.merge({"x": e.x + cos(vp) * cos(yaw), "y": e.y + cos(vp) * sin(yaw), "z": e.z + sin(vp)}, true)


# 후반에 다가가기 (Cam.SHRINK): 남은 땅이 작아지면 내 카메라·구경 카메라는 천천히 가까이, 전체 보기는 남은 땅 크기로. 판이 새로 시작하면 (땅이 다 돌아오면) 바로 처음 거리
var over_k := 1.0 # 전체 보기 거리 배율
var land := 0.0 # 남은 땅의 폭 (칸)
var _land_key = null


func near_to(dt: float, st: Dictionary, w: float, d: float, solid: Callable) -> void:
	var key := [Store.grid_version, w, d, (st.roof as Dictionary).get("edge") if st.get("roof") is Dictionary else 0, floorf(float((st.site as Dictionary).get("z", -1.0))) if st.get("site") is Dictionary else -1.0]
	var fresh: bool = _land_key == null
	if key != _land_key: # 칸을 다 세는 것은 땅이 바뀐 때만
		_land_key = key
		land = Cam.land_side(st, w, d, solid)
	var S: Dictionary = Cam.SHRINK
	var k := Cam.shrink_of(land)
	var full := Cam.overview_scale(maxf(w, d), C.GRID_W)
	var o := maxf(float(S.over_min), full * (land + float(S.over_pad)) / (minf(w, d) + float(S.over_pad)))
	var t := 1.0 - exp(-float(S.rate) * dt)
	near_k = k if fresh or k <= 0.0 else lerpf(near_k, k, t)
	over_k = o if fresh or o > over_k else lerpf(over_k, o, t)


# 둥근 구멍을 보는 몸 (게임 좌표 발 자리, null 이면 닫음) 에 놓음. 셰이더 전역 값이라 재질·그리기 수는 그대로
var hole = null # 지금 구멍이 있는 몸 자리 (확인용)
var hole_k := 0.0
var _hole_was := Vector4.ZERO


# 판 (카운트다운·싸움·판 끝) 인가. 대기실·메뉴에서는 구멍을 안 냄
static func playing(st: Dictionary) -> bool:
	return str(st.get("phase", "")) in ["countdown", "playing", "over"]


# 바로 닫음 (방을 나감·대기실로 감 — world.gd)
func hole_off() -> void:
	if hole_k > 0.0 or _hole_was != Vector4.ZERO:
		hole_k = 0.0
		hole_to(0.0, null)


# now: 서서히 열지 않고 바로 (카메라가 자리를 옮긴 때)
func hole_to(dt: float, foot, now := false) -> void:
	var H: Dictionary = Cam.HOLE
	if foot != null:
		if hole == null or (hole as Vector3).distance_to(foot) > float(Cam.TP.cut):
			hole_k = 0.0
		hole = foot
	hole_k = 1.0 if now and foot != null else move_toward(hole_k, 1.0 if foot != null else 0.0, dt / float(H.in_s))
	if hole_k <= 0.0:
		hole = null
	var at := Co.gxyz(hole.x, hole.y, maxf(0.0, hole.z) + float(H.mid)) if hole != null else Vector3.ZERO # 떨어지는 동안에도 판 바닥은 안 뚫음
	var g := Vector4(at.x, at.y, at.z, hole_k)
	if g != _hole_was:
		_hole_was = g
		RenderingServer.global_shader_parameter_set("g3_hole", g)


static func _nothing(_x: float, _y: float, _z: float) -> bool:
	return false


# 그 피벗에서 물러날 수 있는 한도: 발 높이 아래로는 안 내려가고 못 넘는 벽 앞까지
func _far(pivot: Vector3, dir: Vector3, most: float, floor_z: float, hard) -> float:
	if hard != null:
		return Cam.reach(pivot, dir, most, floor_z, hard)
	return minf(most, maxf(float(Cam.TP.min), (pivot.z - floor_z) / -dir.z)) if dir.z < -1e-6 else most


# 그 자리에서 화면 한가운데가 내 몸 있는 데까지 트였는가
func _ahead_open(pivot: Vector3, back: Vector3, yaw: float, pitch: float, up: float, walls: Callable) -> bool:
	var vp := Cam.view_pitch(pitch, up)
	var l := back.length() * float(Cam.TP.ahead_eye)
	return Cam.ray(pivot + back, Vector3(cos(vp) * cos(yaw), cos(vp) * sin(yaw), sin(vp)), l, walls) >= l


# 3인칭을 벗어남 (죽음·1인칭·하늘 시점): 다음에 켜질 때 처음부터
func third_reset() -> void:
	tp_dist = null
	tp_at = null
	tp_side = null
	tp_eye = null
	tp_up = 0.0
	tp_pick = 0
	_pick_s = 0.0


# 뒤가 비쳐 보여 카메라를 안 막는 칸: 지금 맵 뷰가 주는 것 (난간 철망·스크린도어·거푸집 윗부분) + 건축가 벽 윗칸
var map_view = null # 지금 맵 뷰 (world.gd 가 바꿔 줌, 없으면 null)


func wires(st: Dictionary) -> Dictionary:
	var out: Dictionary = map_view.wire_cells(st) if is_instance_valid(map_view) else {}
	soften_frames(out)
	var bb = st.get("bblocks")
	var tops: Dictionary = Cam.wall_tops(bb) if bb is Array and not bb.is_empty() else {}
	if tops.is_empty():
		return out
	tops.merge(out)
	return tops


# 비치는 칸의 틀 (기둥·살) 과 판 위에 걸친 배경 (공사장 크레인 고리, 맵 뷰의 town) 은 눈앞에서 지움 (Cam.FRAME): 지금 맵 뷰의 메시 가운데 점이 다 비치는 칸 안에 든 것을 찾아, 그 노드의 재질만 near_cut 을 넣은 사본으로 (그리기 수 그대로).
# 맵·메시가 바뀔 때만 훑음
var _frame_seen := {} # 노드 id → 살펴본 [메시 id, 조각 수]
var _frame_done := {} # 노드 id → true (틀로 정해 재질을 바꾼 것)
var _frame_verts := {} # [메시 id, 표면] → 꼭짓점
var _frame_ink := {} # [원래 먹선 id, 굵기 어림] → 눈앞에서 지워지는 사본
var _frame_wires := {} # 지난번 비치는 칸


func soften_frames(cells: Dictionary) -> void:
	if cells.is_empty() or is_same(cells, _frame_wires) or not map_view is Node3D:
		return
	_frame_wires = cells
	var town = map_view.get("town")
	for n: Node in map_view.get_children():
		var mm: MultiMesh = (n as MultiMeshInstance3D).multimesh if n is MultiMeshInstance3D else null
		var mesh: Mesh = mm.mesh if mm != null else (n as MeshInstance3D).mesh if n is MeshInstance3D else null
		var id: int = n.get_instance_id()
		var count := 1 if mm == null else mm.instance_count if mm.visible_instance_count < 0 else mm.visible_instance_count
		if mesh == null or count == 0:
			continue
		var key := [mesh.get_instance_id(), count]
		if _frame_done.has(id) or _frame_seen.get(id) == key:
			continue
		_frame_seen[id] = key
		for i in mesh.get_surface_count():
			var own: Material = (n as GeometryInstance3D).material_override
			var m := (own if own != null else mesh.surface_get_material(i)) as ShaderMaterial
			var air := is_same(n, town)
			if m == null or not (m.shader == G3.TOON) or not (air or Cam.in_wires(_frame_points(n, mm, mesh, i, count), cells)):
				continue
			var d := m.duplicate() as ShaderMaterial
			d.set_shader_parameter("near_cut", Cam.FRAME.cut)
			var ink := _ink_of(m, float(Cam.FRAME.air_shell if air else Cam.FRAME.shell))
			if ink != null:
				G3.attach_outline(d, ink)
			_frame_done[id] = true
			if own != null:
				(n as GeometryInstance3D).material_override = d
			elif mm != null:
				mesh.surface_set_material(i, d)
			else:
				(n as MeshInstance3D).set_surface_override_material(i, d)


# 그 표면의 점 몇 개 (게임 좌표)
func _frame_points(n: Node3D, mm: MultiMesh, mesh: Mesh, i: int, count: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	var key := [mesh.get_instance_id(), i]
	if not _frame_verts.has(key): # 그래픽 카드에서 되읽으므로 (웹에서 느림) 메시마다 한 번만
		var arr := mesh.surface_get_arrays(i)
		_frame_verts[key] = arr[Mesh.ARRAY_VERTEX] if not arr.is_empty() and arr[Mesh.ARRAY_VERTEX] != null else PackedVector3Array()
	var v: PackedVector3Array = _frame_verts[key]
	var many := int(Cam.FRAME.sample)
	for k in mini(many, v.size() * count):
		var at := v[k * v.size() / many if v.size() > many else k % v.size()]
		var p: Vector3 = map_view.transform * n.transform * (at if mm == null else mm.get_instance_transform(k % count) * at)
		out.append(Vector3(p.x, -p.z, p.y))
	return out


# 이 재질의 먹선 (설정에서 꺼져 있어도) 을 눈앞에서 같이 지워지는 사본으로
func _ink_of(m: Material, shell: float) -> Material:
	var o: Material = m.next_pass
	for e in G3._outlined:
		if o == null and e[0].get_ref() == m:
			o = e[1]
	if o == null:
		return null
	var key := [o.get_instance_id(), shell]
	if not _frame_ink.has(key):
		var d := o.duplicate() as ShaderMaterial
		d.set_shader_parameter("near_cut", Cam.FRAME.cut)
		d.set_shader_parameter("near_shell", shell)
		_frame_ink[key] = d
	return _frame_ink[key]


# 남의 몸을 디더로 옅게 (body.set_see_thru). 두 까닭 가운데 더 옅은 쪽:
#   on = 관전 따라가기 (c10-fix F1): 대상을 가리는 몸 (눈 → 바라볼 점·눈 → 대상 발 선분이 그 몸 상자를 지남) — SpecCam.sight_blockers·thin_step
#   veil_fov > 0 = 관전 따라가기·내 3인칭 (X3): 화면을 넓게 덮는 몸 — Cam.veil_cover·veil_want·veil_step. 값은 세로 시야각 (도)
# 둘 다 끄면 (1인칭·전체 보기·하늘 시점·승자 클로즈업·대상 없음) 옅게 한 몸을 다 되돌림
var thin := {} # id → {"k": 남길 비율, "at": 마지막으로 막은 시각 ms} (확인용으로도 봄)
var _sight := {} # 그중 관전 시선 쪽 상태 (SpecCam.thin_step)
var _veil := {} # 그중 화면을 덮는 쪽 상태: id → 남길 비율
var veil_sum := 0.0 # 이번 프레임에 남의 몸들이 덮는 화면 비율 어림 (확인용: tools/cam_probe.gd)
var _thin_bodies := {} # id → 옅게 한 몸 (WeakRef)


func spec_thin(dt: float, shown: Dictionary, look: Dictionary, on: bool, veil_fov := 0.0) -> void:
	if not on and veil_fov <= 0.0 and thin.is_empty() and _thin_bodies.is_empty():
		return
	if on or veil_fov > 0.0:
		var tid := int(View.spectate_target) if on else int(Store.my_id)
		var others := {}
		for p in Store.state.get("players", []):
			if p.alive and int(p.id) != tid and shown.has(int(p.id)):
				others[int(p.id)] = shown[int(p.id)]
		var e := Vector3(eye.x, eye.y, eye.z)
		if on:
			var ends := [Vector3(look.x, look.y, look.z), shown[tid]]
			var pad: Array = SpecCam.SPEC.thin_pad
			_sight = SpecCam.thin_step(_sight, SpecCam.sight_blockers(e, ends, others, float(pad[0]), C.PLAYER_HALF, C.PLAYER_HEIGHT),
				SpecCam.sight_blockers(e, ends, others, float(pad[1]), C.PLAYER_HALF, C.PLAYER_HEIGHT), Net.now_ms(), dt)
		else:
			_sight = {}
		_veil = Cam.veil_step(_veil, _veil_want(e, Vector3(look.x, look.y, look.z), others, tid, veil_fov) if veil_fov > 0.0 else {}, dt)
	else:
		_sight = {}
		_veil = {}
	var next := _sight.duplicate()
	for id in _veil:
		if not next.has(id) or float(next[id].k) > float(_veil[id]):
			next[id] = {"k": _veil[id], "at": next[id].at if next.has(id) else Net.now_ms()}
	thin = next
	for id in _thin_bodies.keys():
		if not next.has(id):
			var b = _thin_bodies[id].get_ref()
			if b != null:
				b.set_see_thru(1.0)
			_thin_bodies.erase(id)
	if bodies == null:
		return
	if bodies.get("held_thin") != null: # c11-fix F7: 옅어진 몸의 든 아이템은 안 그림 (world/held_math.gd thinned). 테스트의 가짜 몸 묶음엔 이 값이 없음
		bodies.held_thin = next
	for id in next:
		var n = bodies.nodes.get(id)
		var body = n.body if n != null and n.get("body") != null and n.body.has_method("set_see_thru") else null
		var was = _thin_bodies[id].get_ref() if _thin_bodies.has(id) else null
		if was != null and was != body:
			was.set_see_thru(1.0) # 몸을 새로 만든 경우: 앞 몸은 되돌림
		if body != null:
			body.set_see_thru(float(next[id].k))
			for o in body.get("_thin_ol").values() if body.get("_thin_ol") is Dictionary else []:
				o.next_pass = null # 옅은 동안은 이 몸만의 먹선 사본: 종이색 테 (world.gd paper_rim) 를 뗌 — 빠진 화소 뒤로 비치지 않게
			_thin_bodies[id] = weakref(body)
		else:
			_thin_bodies.erase(id)


# 이번 프레임에 화면을 덮는 몸들 → id → 남길 비율. e 눈, to 바라볼 점 (게임 좌표), others 살아 있는 남 id → 발 자리, tid 보는 대상 (안 봄)
func _veil_want(e: Vector3, to: Vector3, others: Dictionary, tid: int, veil_fov: float) -> Dictionary:
	var at := Co.gxyz(e.x, e.y, e.z)
	var d := Co.gxyz(to.x, to.y, to.z) - at
	if d.length_squared() < 1e-8:
		return {}
	var vp := get_viewport().get_visible_rect().size if is_inside_tree() else Vector2(16, 9)
	var ty := tan(deg_to_rad(veil_fov) / 2.0)
	var tan_ := Vector2(ty * vp.x / maxf(1.0, vp.y), ty)
	var ci := Transform3D(Basis.looking_at(d, Vector3.UP if absf(d.normalized().y) < 0.999 else Vector3.FORWARD), at).affine_inverse()
	var covers := {}
	var feet := {}
	for id in others:
		feet[id] = Co.gpos(others[id])
	if bodies != null:
		for id in bodies.nodes: # 져서 날아가는 (그려지고 있는) 몸도
			var r = bodies.nodes[id].get("root") if bodies.nodes[id] is Dictionary else null
			if r != null and r.visible and r.is_inside_tree() and int(id) != tid:
				feet[int(id)] = r.global_position
	for id in feet:
		var foot: Vector3 = feet[id]
		var far := at.distance_to(foot)
		if far > float(Cam.VEIL.far):
			continue
		var n = bodies.nodes.get(id) if bodies != null else null
		var balls: Array = n.body.veil_balls() if n != null and n.get("body") != null and n.body.has_method("veil_balls") else []
		if balls.is_empty():
			balls = Cam.veil_balls(foot)
		var c := Cam.veil_cover(ci, tan_, balls)
		if c > 0.0:
			for b in balls:
				far = minf(far, at.distance_to(b[0]))
			covers[id] = [c, far]
	veil_sum = 0.0
	for id in covers:
		veil_sum += covers[id][0]
	return Cam.veil_want(covers)


# 클로즈업 대상: 판 끝 승자 (closeup 동안) 또는 내 이모트 셀카 (살아서 이모트 중, 하늘 시점 아님)
func close_id():
	if View.victory_stage in ["closeup", "cover"] and View.victory_id != null:
		return View.victory_id
	if View.victory_stage == "pick": # 카드 고르기: 판 전체 카메라 (셀카보다 먼저)
		return null
	var me := Store.me()
	if not me.is_empty() and me.alive and int(me.get("emote", -1)) >= 0 and sky_blend == 0.0 and force == "":
		return Store.my_id
	return null


# c8-fix F3: 클로즈업 대상 (승자·내 이모트 셀카) 몸은 가까운 몸 깎기 (G3K.NEAR_CUT — 1인칭·관전 카메라 앞을 지나는 남의 몸용) 에서 뺌.
# 이 카메라는 앞이 막히면 가슴에서 Cam.STAR.min 까지 당겨짐 = 깎는 거리 안 → 주인공 몸이 방충망 무늬로 빠졌음.
# id = 지금 대상 (없으면 null). 대상이 바뀌거나 (몸을 새로 만든 경우 포함) 끝나면 앞 몸은 되돌림. 프레임마다 불러도 됨 (같은 몸이면 아무것도 안 함)
func close_uncut(id) -> void:
	var body = null
	if id != null and bodies != null:
		var n = bodies.nodes.get(int(id))
		if n != null and n.get("body") != null and n.body.has_method("set_near_cut_off"):
			body = n.body
	var was = _uncut.get_ref() if _uncut != null else null
	if was == body:
		return
	if was != null:
		was.set_near_cut_off(false)
	if body != null:
		body.set_near_cut_off(true)
	_uncut = weakref(body) if body != null else null


# 마지막 KO 의 느린 화면 동안 (내가 죽었거나 관전이면): 판 전체 대신 승자를 가까이 — 승자 뒤에서 KO 난 쪽을 봐서 둘 다 한 화면에 (고개를 그쪽으로 돌리는 것은 fx/ko.gd cam_hook). 승자 클로즈업이 여기서 이어짐
var _ko_at = null # 마지막 KO 자리 (게임 Vector3)


func slow_camera(shown: Dictionary, look: Dictionary, block: Callable) -> void:
	_slow_at = null
	var p := Store.player(View.victory_id)
	if View.victory_stage != "slow" or View.time_scale >= 1.0 or p.is_empty() or not shown.has(int(p.id)):
		return
	var cramped := false # 내가 이겼고 살아 있으면 내 시점 그대로. 다만 블록 사이에 끼여 3인칭이 머리까지 당겨졌으면 (화면이 벽뿐) 승자 카메라로
	if bool(Store.me().get("alive", false)):
		cramped = third() and tp_dist != null and int(p.id) == Store.my_id and (float(tp_dist) < float(Cam.STAR.min) or not Cam.is_free(Vector3(eye.x, eye.y, eye.z), block))
		if not cramped and _slow == null:
			return
	var K: Dictionary = Vic.MATCH.slow
	var s: Vector3 = shown[int(p.id)]
	var at := s + Vector3(0, 0, float(K.look))
	var away: Vector3 = at - _ko_at if _ko_at != null else Vector3.ZERO
	var flat := Vector2(away.x, away.y)
	var yaw := flat.angle() + float(K.turn) if flat.length() > 0.1 else float(p.yaw)
	var lift := clampf(atan2(away.z, maxf(flat.length(), 0.1)), K.lift[0], K.lift[1]) # KO 난 쪽이 아래면 더 위에서
	var shot := Cam.star_angle(at, yaw, lift, float(K.dist), s.z + float(Cam.STAR.floor), block, _slow)
	if shot.z < float(Cam.STAR.min): # 사방이 막힘
		if cramped:
			_see_all(look)
			_slow_shot = [Vector3(eye.x, eye.y, eye.z), Vector3(look.x, look.y, look.z)]
		return
	_slow = Vector2(shot.x, shot.y)
	_slow_at = at
	var e := at + Cam.star_dir(yaw, lift, _slow) * shot.z
	eye = {"x": e.x, "y": e.y, "z": e.z}
	look.merge({"x": at.x, "y": at.y, "z": at.z}, true)
	_slow_shot = [e, at]


# 승자가 블록 속에 끼어 어디서도 안 보임: 판 전체
func _see_all(look: Dictionary) -> void:
	var f: Dictionary = Store.state.get("field", {})
	var all := Vic.pick_shot(0.0, float(f.get("w", C.GRID_W)), float(f.get("d", C.GRID_D)))
	eye = {"x": all.eye.x, "y": all.eye.y, "z": all.eye.z}
	look.merge({"x": all.look.x, "y": all.look.y, "z": all.look.z}, true)


# 승자를 보는 자리: 앞에서 dist 만큼, 앞이 막혔으면 (블록·소품·난간) 옆·위로 돌아가 트인 쪽 (Cam.star_angle). 다 막혀 몸에 닿을 만큼이면 null.
# 각은 부드럽게 바뀌고, 그 길이 막히면 바로 옮김
var _star = null # 지금 돌아간 각 [옆, 위] (null = 처음)
var _slow = null # 느린 화면 카메라의 그 각
var _slow_shot: Array = [] # 느린 화면 카메라의 [눈, 바라볼 점]: 클로즈업이 여기서 날아감 (관전 자리에서 다시 날아오지 않게)
var _slow_at = null # 느린 화면 카메라가 보는 승자 몸 (게임 Vector3, 아니면 null)


func star_eye(at: Vector3, yaw: float, lift: float, dist: float, floor_z: float, block: Callable, dt: float):
	var best := Cam.star_angle(at, yaw, lift, dist, floor_z, block, _star)
	if best.z < float(Cam.STAR.min):
		return null
	var to := Vector2(best.x, best.y)
	var a: Vector2 = to if _star == null else (_star as Vector2).lerp(to, 1.0 - exp(-float(Cam.STAR.ease) * dt))
	var far := Cam.reach(at, Cam.star_dir(yaw, lift, a), dist, floor_z, block)
	if far < minf(best.z, dist * float(Cam.STAR.good)): # 도는 길이 막힘
		a = to
		far = best.z
	_star = a
	return at + Cam.star_dir(yaw, lift, a) * far


# 승자·셀카 카메라 (render.js victoryCamera): 대상 앞 VICTORY_DIST·VICTORY_UP 으로 VICTORY_FLY_S 동안 날아감 (움직임 줄이기면 바로)
# 매치의 카드 고르기·표지는 _match_camera 가 맡음
func victory_camera(dt: float, shown: Dictionary, look: Dictionary, solid: Callable) -> void:
	if View.victory_stage in ["pick", "cover"]:
		_match_camera(dt, shown, look, solid)
		return
	_vic_shot = ""
	var id = close_id()
	var p := Store.player(id)
	if id == null or p.is_empty() or not shown.has(int(id)):
		vic_t = 0.0
		_star = null
		if View.victory_stage != "slow":
			_slow = null
			_slow_shot = []
			_ko_at = null
		close_uncut(null)
		return
	close_uncut(id)
	var s: Vector3 = shown[int(id)]
	var up: float = C.VICTORY_LOOK_UP if View.victory_stage == "closeup" and id == View.victory_id else 0.0
	var at := s + Vector3(0, 0, C.PLAYER_HEIGHT * 0.55 + up)
	var front := Vector2(C.VICTORY_DIST, s.z + C.VICTORY_UP - at.z)
	var block := Cam.blocker(solid, SpecCam.cells_of(Store.state.get("pieces", [])), {}) # 철망도 막는 것으로 (카메라가 철망 속에 안 들어가게)
	var e = star_eye(at, float(p.yaw), front.angle(), front.length(), s.z + float(Cam.STAR.floor), block, dt)
	if e == null: # 사방이 막힘: 있던 카메라 그대로. 그 자리도 블록 속이면 (승자가 떨어진 블록에 끼임) 판 전체를 봄
		if not Cam.is_free(Vector3(eye.x, eye.y, eye.z), block):
			_see_all(look)
		return
	var lava: Dictionary = Store.state.get("lava", {})
	if lava.get("active", false): # 위험이 차오른 판: 카메라가 표면 아래로 들어가지 않게 (표면 판 밑이면 화면이 한 색)
		e.z = maxf(e.z, float(lava.z) + WC.CAM_ABOVE_HAZARD)
	if vic_t == 0.0: # 구경하던 사람이 마지막 KO 로 지면 카메라 자리가 판 전체 보기로 뛰어 있음 → 지난 프레임에 보던 자리에서 날아감
		_fly_from = _last_shot if not _last_shot.is_empty() and (_last_shot[0] as Vector3).distance_to(Vector3(eye.x, eye.y, eye.z)) > float(Cam.TP.cut) else []
	vic_t += dt
	if not _fly_from.is_empty() and _slow_shot.is_empty():
		eye = {"x": _fly_from[0].x, "y": _fly_from[0].y, "z": _fly_from[0].z}
		look.merge({"x": _fly_from[1].x, "y": _fly_from[1].y, "z": _fly_from[1].z}, true)
	if not _slow_shot.is_empty():
		eye = {"x": _slow_shot[0].x, "y": _slow_shot[0].y, "z": _slow_shot[0].z}
		look.merge({"x": _slow_shot[1].x, "y": _slow_shot[1].y, "z": _slow_shot[1].z}, true)
	var fly: float = C.VICTORY_FLY_S if _slow_shot.is_empty() else float(Vic.MATCH.slow.fly)
	var k := 1.0 if reduced() else minf(1.0, vic_t / fly)
	var from := Vector3(eye.x, eye.y, eye.z)
	var on := Cam.arc(from, e, at, k * k * (3.0 - 2.0 * k))
	if k < 1.0 and not Cam.is_free(on, block): # 날아가는 길에 블록: 바로 그 자리로
		vic_t = C.VICTORY_FLY_S
		k = 1.0
		on = e
	eye = {"x": on.x, "y": on.y, "z": on.z}
	for i in 3:
		var a: String = ["x", "y", "z"][i]
		look[a] = lerpf(look[a], at[i], k * k * (3.0 - 2.0 * k))


# 카드 고르기 = 판 전체를 천천히 돎, 표지 = 우승자 앞에서 천천히 좌우로 (우승자가 판에 없으면 판 전체). 장면이 바뀌면 앞 장면 자리에서 VICTORY_FLY_S 동안 이어 날아감
var _vic_shot := "" # "pick" | "cover"
var _vic_t := 0.0 # 그 장면이 이어진 초
var _vic_from: Array = [] # 앞 장면의 [눈, 바라볼 점]
var _fly_from: Array = [] # 클로즈업이 날아가기 시작한 [눈, 바라볼 점] (비었으면 지금 자리에서 이어서)
var _last_shot: Array = [] # 지난 프레임의 [눈, 바라볼 점] (게임 좌표)


func _match_camera(dt: float, shown: Dictionary, look: Dictionary, solid: Callable) -> void:
	var f: Dictionary = Store.state.get("field", {})
	var id = close_id()
	var p := Store.player(id)
	var on := id != null and not p.is_empty() and shown.has(int(id))
	close_uncut(id if on else null)
	var kind := "cover" if on else "pick"
	vic_t = 0.0
	if kind != _vic_shot:
		_vic_shot = kind
		_vic_t = 0.0
		_vic_from = _last_shot
	_vic_t += dt
	var shot := Vic.pick_shot(_vic_t, float(f.get("w", C.GRID_W)), float(f.get("d", C.GRID_D)))
	var block := Cam.blocker(solid, SpecCam.cells_of(Store.state.get("pieces", [])), {})
	if on:
		var c := Vic.cover_shot(_vic_t, shown[int(id)], float(p.yaw))
		var v: Vector3 = c.eye - c.look
		var e = star_eye(c.look, atan2(v.y, v.x), asin(v.z / v.length()), v.length(), shown[int(id)].z + float(Cam.STAR.floor), block, dt)
		if e != null: # 사방이 막혔으면 판 전체
			shot = {"eye": e, "look": c.look}
	var k := 1.0 if reduced() or _vic_from.is_empty() else minf(1.0, _vic_t / C.VICTORY_FLY_S)
	var t := k * k * (3.0 - 2.0 * k)
	var at: Vector3 = shot.eye if t >= 1.0 else Cam.arc(_vic_from[0], shot.eye, shot.look, t)
	if t < 1.0 and not Cam.is_free(at, block): # 날아가는 길에 블록: 바로 그 자리로
		_vic_from = []
		at = shot.eye
		t = 1.0
	var to: Vector3 = shot.look if t >= 1.0 else (_vic_from[1] as Vector3).lerp(shot.look, t)
	eye = {"x": at.x, "y": at.y, "z": at.z}
	look.merge({"x": to.x, "y": to.y, "z": to.z}, true)
