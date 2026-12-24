# c10 관전 따라가기 카메라 (고도 판 전용 수치·순수 계산, 테스트 tests/test_feel.gd test_c10_spec_*).
# 예전: 대상 가슴 높이를 수평으로 봄 → 대상 둘레의 남의 몸·떨어지는 블록이 렌즈 앞을 덮고 바닥이 안 보였음 (저중력으로 뜬 대상은 하늘만).
# 지금: 3인칭 (C.TP_TILT) 처럼 조금 내려다보고 (tilt), 바라볼 점을 머리 위로 (look_up), 시선 위의 떨어지는 칸 앞으로도 당기고 (blocked),
# 그래도 렌즈 가까이 남는 떨어지는 칸은 옅게 그림 (cell_alpha — world/pieces_view.gd). C.SPECTATE_* (JS 에서 만든 값) 은 그대로 둠.
# c10-fix F1: 대상을 가리는 남의 몸 (시선이 그 몸 상자를 지남) 은 디더로 옅게 (sight_blockers·thin_step — world/cam_rig.gd spec_thin → chars/body.gd set_see_thru).
# 당기기로는 안 됨: 바로 옆 (0.6 m) 사람 앞으로 당기면 렌즈가 대상 몸에 닿음
# c11: 유령 투하 조준 상자의 면이 화면에서 대상 몸·이름표를 덮으면 면을 지움 (screen_rect·ghost_fill — world/ghost_aim.gd, 테두리는 남김),
# 아래 안내 띠의 조작 줄은 관전 시작·조작 뒤 hint_ms 동안만 (hint_full — ui/hud.gd _spectate)
# C2 (둘째 조각): 대상 뒤가 벽·쌓인 블록이면 머리 속까지 당기는 대신 위나 옆으로 돌아가 트인 쪽에서 봄 (SWING·step — 숫자는 바라볼 점에서 칸·라디안)
# 쓰는 곳: world/cam_rig.gd (관전 갈래·몸 옅게), world/pieces_view.gd (가까운 칸 옅게), world/ghost_aim.gd (조준 상자 면), ui/hud.gd (안내 띠 접기)
extends RefCounted

const Cam := preload("res://world/cam_math.gd")

const SPEC := {
	"tilt": 0.45, # 마우스 pitch 에서 이만큼 더 내려다봄 (rad). 조작은 그대로 — pitch 0 이 이 각도
	"look_up": 1.4, # 바라볼 점 = 대상 발 + 이만큼 (m). C.SPECTATE_LOOK_UP 1.0 보다 높여 대상 발밑 바닥이 화면 가운데 아래에 옴
	"ease": 4.0, # 막힌 것이 사라져 다시 멀어지는 빠르기 (1/초, Cam.follow_dist — 당길 땐 바로)
	"fade": [1.2, 2.6], # 카메라에서 떨어지는 칸 가운데까지 거리 (m): [이 안은 fade_alpha, 이 밖은 그대로]
	"fade_alpha": 0.2, # 가장 옅을 때 알파 배율
	"thin_keep": 0.32, # c10-fix F1: 시선을 막는 남의 몸에 남길 화소 비율 (디더, 1 = 그대로). 다 지우지 않음 — 그 사람이 거기 있다는 것은 보여야 함 (이름표는 그대로)
	"thin_pad": [0.12, 0.28], # 몸 상자 (가로 ±C.PLAYER_HALF, 세로 C.PLAYER_HEIGHT) 를 이만큼 키워 시선과 겹침을 봄 (m): [옅게 시작, 옅은 몸이 되돌아가는 문턱] — 그 사이에선 지난 상태 그대로 (깜빡임 막기)
	"thin_hold_ms": 120, # 시선에서 벗어난 뒤에도 이만큼은 옅은 채 (ms, Net.now_ms). 길면 (250 이었음) 맞아서 날아가며 시선을 스친 몸이 화면 옆으로 간 뒤에도 옅은 채 남음
	"thin_ease_s": 0.12, # 옅어지고 되돌아오는 데 걸리는 시간 (초)
	"ghost_fill_hit": 0.25, # c11: 조준 상자가 화면에서 대상 (몸 + 이름표) 과 겹칠 때 면 알파 배율 (0 = 면 없음, 테두리만). c11-fix F5: 0 이면 밝은 맵에서 1~2px 테두리 선만 남아 떨어질 칸이 안 읽힘 → 옅은 면을 남김 (대상을 붉게 물들이지 않는 만큼 — stairs 20초 대상 칸 R−B ≤ 10 으로 잰 값). 따라가기에서 화면 가운데 시선은 대상 뒤 약 2.9칸 바닥에 닿아 상자가 늘 대상 머리·이름표 위에 옴
	"ghost_pad": 12.0, # 겹침을 볼 때 대상 화면 사각형을 이만큼 키움 (px — 이름표 글자가 몸 상자보다 넓음)
	"ghost_label_up": 0.3, # 대상 사각형의 위 끝 = 이름표 높이 + 이만큼 (m, 이름·피해 % 두 줄 글자의 위쪽 절반)
	"hint_ms": 8000.0, # 아래 안내 띠의 조작 줄을 보여 주는 시간 (ms, Net.now_ms — 관전 시작·대상 바뀜·전체 보기 토글·휠 거리 뒤부터). 지나면 한 줄로 접힘
	"fade_order": 9, # c10-fix F2: 옅은 칸을 그리는 순서 (render_priority) — 착지 테·위험 표면 1, 판 빛 5, 발밑 고리 7, 표식 8 뒤 (칸 너머로 비침), 이름표 WC.LABEL_PRIORITY 11 앞
}

const SWING := {
	"near_k": 0.58, # 원하는 거리의 이만큼까지는 그냥 당김 (기본 4.5칸이면 2.6칸). 더 가까워질 자리면 돌아감
	"min": 1.8, # 바라볼 점 (머리) 에서 이보다 가까이는 어떤 때에도 안 감
	"lifts": [0.0, 0.3, 0.55, 0.8, 1.05], # 위로 드는 각
	"turns": [0.0, 0.4, -0.4, 0.8, -0.8, 1.25, -1.25, 1.8, -1.8, 2.5, -2.5, PI], # 옆으로 도는 각
	"top": 1.5, # 올려 본 각의 한도 (바로 위 바로 앞)
	"lift_cost": 0.6, # 위로 든 각의 세제곱에 곱해 잃는 점수 (조금 드는 것은 거의 공짜, 바로 위에서 정수리만 보는 것은 비쌈). 점수 = 트인 거리 ÷ 원하는 거리
	"turn_cost": 0.3, # 1 라디안 옆으로 돌면 잃는 점수 (내가 보던 쪽이 바뀌므로 되도록 위로)
	"hide_cost": 0.4, # 가슴이 가리는 자리
	"near_cost": 1.0, # near_k 보다 가까운 자리
	"move_cost": 0.25, # 지금 각에서 1 라디안 옮겨 갈 때마다 잃는 점수 (반대쪽으로 휙 넘어가지 않게)
	"keep": 0.25, # 지금 가 있는 (가는) 각에 더하는 점수 — 왔다 갔다 안 하게
	"chest": 0.5, # 가슴 = 바라볼 점에서 이만큼 아래
	"tight_s": 0.1, # 가던 쪽이 좁아졌으면 (min 까지는) 이 간격으로만 다시 찾음 (초)
	"again_s": 1.0, # 돌아가 있는 동안 더 나은 각을 다시 찾는 간격 (초)
	"back_s": 0.9, # 제자리가 이만큼 (초) 이어서 트여야 돌아옴
	"drop": 1, # 떨어지는 칸은 이만큼 (칸) 아래까지 내려온 것으로 봄 → 가리기 전에 미리 돎. 크면 머리 위에 떠 있기만 한 블록에도 돌아가 버림
	"ease": 8.0, # 각이 바뀌는 빠르기 (1/초)
	"rate": 3.5, # 각이 바뀌는 빠르기의 한도 (라디안/초)
	"rate_back": 1.6, # 제자리로 돌아올 때
	"ease_hid": 16.0, # 지금 가려져 있을 때 (어차피 안 보이는 동안이라 빨리 지나감)
	"rate_hid": 9.0,
	"there": 0.05, # 가려는 각에 다 온 것으로 치는 차이 (라디안)
	"pull": 24.0, # 당기는 빠르기의 한도 (칸/초). 있을 자리가 칸 속이면 이것과 상관없이 바로
	"cut": 6.0, # 대상이 한 프레임에 이보다 멀리 옮겨지면 처음부터
	"out_max": 12.0, # 사방이 막혔을 때 (벽 밖에서 봄) 물러나는 한도
	"scan": 0.1, # 칸 속이 아닌 거리를 찾는 걸음
}


# 궤도 pitch (Cam.orbit_eye 에 넣는 값): 3인칭 TP_TILT 와 같은 꼴. 바로 위 (−90도) 는 넘지 않음
static func orbit_pitch(pitch: float, tilt: float = float(SPEC.tilt)) -> float:
	return maxf(-PI / 2 + 0.05, pitch - tilt)


# 떨어지는 조각 (스냅샷 pieces) 의 칸 자리 모음: Vector3i → true
static func cells_of(pieces) -> Dictionary:
	var cells := {}
	if not pieces is Array:
		return cells
	for pc in pieces:
		for c in pc.cells:
			cells[Vector3i(int(c[0]), int(c[1]), int(c[2]))] = true
	return cells


# 가림 검사: 격자 (solid: Callable(x, y, z) -> bool) 이거나 떨어지는 칸 (cells_of)
static func blocked(solid: Callable, cells: Dictionary) -> Callable:
	if cells.is_empty():
		return solid
	return func(x: float, y: float, z: float) -> bool:
		return solid.call(x, y, z) or cells.has(Vector3i(floori(x), floori(y), floori(z)))


# 카메라에서 dist (m) 떨어진 칸의 알파 배율: fade[0] 안 = fade_alpha, fade[1] 밖 = 1, 사이는 곧게
static func cell_alpha(dist: float, cfg: Dictionary = SPEC) -> float:
	var f: Array = cfg.fade
	var k := clampf((dist - float(f[0])) / (float(f[1]) - float(f[0])), 0.0, 1.0)
	return lerpf(float(cfg.fade_alpha), 1.0, k)


# ---- c10-fix F1 대상을 가리는 남의 몸 ----

# 선분 a → b 가 상자 [lo, hi] 를 지나는가 (끝점이 안에 있어도 참)
static func seg_hits_box(a: Vector3, b: Vector3, lo: Vector3, hi: Vector3) -> bool:
	var t0 := 0.0
	var t1 := 1.0
	var d := b - a
	for i in 3:
		if absf(d[i]) < 1e-9:
			if a[i] < lo[i] or a[i] > hi[i]:
				return false
			continue
		var u0: float = (lo[i] - a[i]) / d[i]
		var u1: float = (hi[i] - a[i]) / d[i]
		t0 = maxf(t0, minf(u0, u1))
		t1 = minf(t1, maxf(u0, u1))
		if t0 > t1:
			return false
	return true


# 시선을 막는 몸의 id (작은 것부터). eye: 카메라, ends: 시선 끝점들 (바라볼 점·대상 발), others: id → 발 자리 (대상은 뺀 것) — 모두 게임 좌표 (z 가 위).
# 몸 상자 = 발 자리에서 가로 ±half·세로 0..height 를 pad 만큼 키운 것. 눈 → 끝점 선분 가운데 하나라도 지나면 막는 몸
static func sight_blockers(eye: Vector3, ends: Array, others: Dictionary, pad: float, half: float, height: float) -> Array:
	var out := []
	for id in others:
		var s: Vector3 = others[id]
		var lo := Vector3(s.x - half - pad, s.y - half - pad, s.z - pad)
		var hi := Vector3(s.x + half + pad, s.y + half + pad, s.z + height + pad)
		for e in ends:
			if seg_hits_box(eye, e, lo, hi):
				out.append(id)
				break
	out.sort()
	return out


# 옅게 할 몸들의 다음 상태. prev·돌려주는 값: id → {"k": 지금 남길 비율 (1 = 그대로), "at": 마지막으로 시선을 막은 시각 ms}.
# hit: 좁은 문턱 (thin_pad[0]) 으로 막는 id, near: 넓은 문턱 (thin_pad[1]) 으로 막는 id — 이미 옅은 몸은 near 에만 있어도 계속 막는 것으로 침.
# 막는 동안 + 그 뒤 thin_hold_ms 는 thin_keep 쪽으로, 지나면 1 쪽으로 thin_ease_s 에 걸쳐 감. 1 로 다 돌아온 몸은 빠짐
static func thin_step(prev: Dictionary, hit: Array, near: Array, now_ms: float, dt: float, cfg: Dictionary = SPEC) -> Dictionary:
	var out := {}
	var keep := float(cfg.thin_keep)
	var step: float = (1.0 - keep) * dt / maxf(1e-6, float(cfg.thin_ease_s))
	var ids := {}
	for id in prev:
		ids[id] = true
	for id in hit:
		ids[id] = true
	for id in ids:
		var was = prev.get(id)
		var blocking: bool = hit.has(id) or (was != null and near.has(id))
		var at: float = now_ms if blocking else float(was.at)
		var want: float = keep if blocking or now_ms - at < float(cfg.thin_hold_ms) else 1.0
		var k: float = move_toward(float(was.k) if was != null else 1.0, want, step)
		if k < 1.0 or want < 1.0:
			out[id] = {"k": k, "at": at}
	return out


# ---- c11 유령 조준 상자가 대상을 안 덮게 + 안내 띠 접기 ----

# 화면 점들의 바깥 사각형 (점이 없으면 빈 Rect2)
static func screen_rect(points: PackedVector2Array) -> Rect2:
	if points.is_empty():
		return Rect2()
	var lo := points[0]
	var hi := points[0]
	for p in points:
		lo = lo.min(p)
		hi = hi.max(p)
	return Rect2(lo, hi - lo)


# 조준 상자 면의 알파 배율. box: 조준 칸의 화면 사각형, target: 대상 (몸 + 이름표) 의 화면 사각형, following: 관전 따라가기인가.
# 따라가기에서 target 을 ghost_pad 만큼 키운 것과 box 가 겹치면 ghost_fill_hit, 아니면 1 (전체 보기는 늘 1 — 면 + 테두리 예전 그대로)
static func ghost_fill(box: Rect2, target: Rect2, following: bool, cfg: Dictionary = SPEC) -> float:
	if not following:
		return 1.0
	return float(cfg.ghost_fill_hit) if target.grow(float(cfg.ghost_pad)).intersects(box, true) else 1.0


# 안내 띠에 조작 줄까지 보여 줄 때인가: 마지막 조작 (t_last_ms — 관전 시작 포함) 뒤 hint_ms 가 안 지났으면 참
static func hint_full(now_ms: float, t_last_ms: float, cfg: Dictionary = SPEC) -> bool:
	return now_ms - t_last_ms < float(cfg.hint_ms)


# ---- C2 벽을 비켜 가는 구경 카메라 ----

# 떨어지는 칸 (cells_of) 을 n 칸 아래까지 내려온 것으로 늘린 것
static func dropped(cells: Dictionary, n: int) -> Dictionary:
	var out := {}
	for c: Vector3i in cells:
		for k in n + 1:
			out[Vector3i(c.x, c.y, c.z - k)] = true
	return out


# 바라볼 점 → 카메라 방향: a = 제자리에서 (옆, 위) 로 더 돌아간 각
static func swing_dir(yaw: float, orbit: float, a: Vector2) -> Vector3:
	return Cam.orbit_dir(yaw + a.x, maxf(orbit - a.y, -float(SWING.top)))


# 그냥 당겨도 되는 가장 짧은 거리
static func near_dist(dist: float) -> float:
	return maxf(float(SWING.min), dist * float(SWING.near_k))


# 그 각에서 물러날 수 있는 거리. 가운데 선에서 벌써 near_dist 보다 짧으면 (못 쓸 각) 굵은 길은 안 잼
static func open_dist(look: Vector3, dir: Vector3, dist: float, block: Callable) -> float:
	var hit := Cam.ray(look, dir, dist, block)
	if hit < dist and Cam.near_of(hit) < near_dist(dist):
		return Cam.near_of(hit)
	return Cam.reach(look, dir, dist, -INF, block)


# 그 자리에서 가슴이 보이는가
static func sees_chest(at: Vector3, eye: Vector3, block: Callable) -> bool:
	var c := at - Vector3(0, 0, float(SWING.chest))
	var v := eye - c
	return Cam.ray(c, v.normalized(), v.length(), block) >= v.length()


static func _swing_score(a: Vector2, d: float, dist: float) -> float:
	return d / dist - absf(a.x) * float(SWING.turn_cost) - pow(a.y, 3.0) * float(SWING.lift_cost) - (float(SWING.near_cost) if d < near_dist(dist) else 0.0)


# 돌아갈 각 후보, 덜 돌아가는 것부터
static var _tried: Array[Vector2] = []


static func _tries() -> Array[Vector2]:
	if _tried.is_empty():
		for l: float in SWING.lifts:
			for t: float in SWING.turns:
				_tried.append(Vector2(t, l))
		_tried.sort_custom(func(a, b): return _swing_score(a, 1.0, 1.0) > _swing_score(b, 1.0, 1.0))
	return _tried


# 돌아갈 각 고르기 → (옆, 위, 트인 거리). was = 지금 가려는 각 (없으면 null), now = 지금 돌아가 있는 각 (처음이면 null)
static func pick_swing(look: Vector3, yaw: float, orbit: float, dist: float, block: Callable, was = null, now = null) -> Vector3:
	var out := Vector3(0, 0, 0)
	var best := -INF
	var tries := _tries()
	for i in range(-1, tries.size()):
		if i < 0 and was == null:
			continue
		var a: Vector2 = was if i < 0 else tries[i]
		var plus: float = float(SWING.keep) if i < 0 else 0.0
		if _swing_score(a, dist, dist) + plus <= best: # 다 트여도 못 이김 (뒤는 더 돌아가는 각뿐)
			break
		if now != null:
			plus -= Vector2(angle_difference(now.x, a.x), a.y - now.y).length() * float(SWING.move_cost)
			if _swing_score(a, dist, dist) + plus <= best:
				continue
		var dir := swing_dir(yaw, orbit, a)
		var d := open_dist(look, dir, dist, block)
		var k := _swing_score(a, d, dist) + plus
		if k > best and not sees_chest(look, look + dir * d, block):
			k -= float(SWING.hide_cost)
		if k > best:
			best = k
			out = Vector3(a.x, a.y, d)
	return out


# 구경 카메라 한 대의 상태 = 이 스크립트를 new 한 것 (대상·판이 바뀌면 cam_rig.gd 가 새로 만듦)
var off := Vector2.ZERO # 지금 제자리에서 (옆, 위) 로 돌아간 각
var goal := Vector2.ZERO # 가려는 각
var goal_d := 0.0 # 거기서 트인 거리
var dist = null # 지금 거리 (null = 처음)
var at := Vector3.ZERO # 지난 프레임 대상 자리
var hid := false # 돌아가는 길이 지금 가려져 있는가 (그러면 더 빨리 돎)
var clear_s := 0.0 # 제자리가 이어서 트인 시간
var pick_s := 0.0 # 각을 고른 뒤 지난 시간


# 한 프레임. s 대상 발, want 원하는 거리, solid 격자, pieces 떨어지는 칸 (cells_of), wires 비치는 칸 → 카메라 자리 (게임 좌표)
func step(dt: float, s: Vector3, yaw: float, pitch: float, want: float, solid: Callable, pieces: Dictionary, wires: Dictionary) -> Vector3:
	if dist != null and at.distance_to(s) > float(SWING.cut):
		dist = null
	var first: bool = dist == null
	at = s
	var look := s + Vector3(0, 0, float(SPEC.look_up))
	var orbit := orbit_pitch(pitch)
	var block := Cam.blocker(solid, pieces, wires)
	var soon := Cam.blocker(solid, dropped(pieces, int(SWING.drop)), wires)
	_aim(dt, first, look, yaw, orbit, want, solid, soon, wires)
	var need := near_dist(want)
	var free := goal_d
	if first:
		off = goal
		dist = goal_d
		hid = false
	else:
		_turn(dt)
		free = Cam.reach(look, swing_dir(yaw, orbit, off), want, -INF, block)
		hid = free < need
		if hid: # 돌아가는 길이 가려짐: 멈추지 않고 그 너머로 지나감
			free = maxf(goal_d, float(SWING.min))
		elif off.distance_to(goal) < float(SWING.there): # 다 와 있음: 곧 막힐 것까지 보고 미리 당김
			free = minf(free, goal_d)
		dist = maxf(free, dist - float(SWING.pull) * dt) if free < dist else Cam.follow_dist(dist, free, dt, float(SPEC.ease))
	var dir := swing_dir(yaw, orbit, off)
	if not Cam.is_free(look + dir * dist, block):
		dist = _free_dist(look, dir, want, block) if hid else free
		if dist == null: # 그 길은 다 칸 속: 바로 가려던 자리로
			off = goal
			dir = swing_dir(yaw, orbit, off)
			dist = goal_d
	return look + dir * dist


# 가려는 각 정하기: 제자리가 트였으면 제자리, 아니면 트인 쪽
func _aim(dt: float, first: bool, look: Vector3, yaw: float, orbit: float, want: float, solid: Callable, soon: Callable, wires: Dictionary) -> void:
	var need := near_dist(want)
	pick_s += dt
	var home := swing_dir(yaw, orbit, Vector2.ZERO)
	var d := open_dist(look, home, want, soon)
	var ok: bool = d >= need and sees_chest(look, look + home * d, soon)
	clear_s = clear_s + dt if ok else 0.0
	if ok and (first or goal == Vector2.ZERO or clear_s >= float(SWING.back_s)):
		goal = Vector2.ZERO
		goal_d = d
		return
	if goal != Vector2.ZERO and pick_s < float(SWING.again_s): # 가던 쪽이 아직 트였으면 그대로
		var g := swing_dir(yaw, orbit, goal)
		goal_d = open_dist(look, g, want, soon)
		if goal_d >= need or (goal_d >= float(SWING.min) and pick_s < float(SWING.tight_s)):
			return
	pick_s = 0.0
	var was = goal if goal != Vector2.ZERO and not first else null
	var now = null if first else off
	var p := pick_swing(look, yaw, orbit, want, soon, was, now)
	if p.z < float(SWING.min): # 떨어지는 칸에 둘러싸임: 그 칸은 없는 셈 치고
		p = pick_swing(look, yaw, orbit, want, Cam.blocker(solid, {}, wires), was, now)
	goal = Vector2(p.x, p.y)
	goal_d = p.z
	if goal_d < float(SWING.min): # 격자에 갇힘: 벽 밖 바로 위에서
		goal = Vector2(0.0, float(SWING.lifts[-1]))
		goal_d = want
		while goal_d < float(SWING.out_max) and not Cam.is_free(look + swing_dir(yaw, orbit, goal) * goal_d, soon):
			goal_d += float(SWING.scan)


# 지금 각을 가려는 각 쪽으로 (옆은 짧은 쪽으로)
func _turn(dt: float) -> void:
	var v := Vector2(angle_difference(off.x, goal.x), goal.y - off.y)
	var l := v.length()
	if l < 1e-4:
		off = goal
		return
	var most: float = float(SWING.rate_hid) if hid else float(SWING.rate_back) if goal == Vector2.ZERO else float(SWING.rate)
	off += v / l * minf(l * (1.0 - exp(-float(SWING.ease_hid if hid else SWING.ease) * dt)), most * dt)
	off.x = wrapf(off.x, -PI, PI)


# 그 방향에서 칸 속이 아닌 거리 가운데 지금 거리에 가장 가까운 것 (없으면 null)
func _free_dist(look: Vector3, dir: Vector3, want: float, block: Callable):
	var k := 0.0
	while k < maxf(want, dist):
		for d: float in [dist - k, dist + k]:
			if d >= float(SWING.min) and d <= want and Cam.is_free(look + dir * d, block):
				return d
		k += float(SWING.scan)
	return null
