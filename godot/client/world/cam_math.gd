# 관전 궤도·3인칭 카메라 순수 계산 (shared/camera.js 그대로). 게임 좌표, 숫자는 float (64비트)
# 정답 자료: tools/fixtures.mjs → tests/fixtures/camera.json
extends RefCounted

const C := preload("res://core/config.gd")


# center {x,y,z} 를 바라보며 yaw·pitch 둘레를 돎 (pitch 음수 = 내려다봄 → 카메라는 위). dist 원하는 거리.
# solid_at: Callable(x, y, z) -> bool (없으면 가림 검사 안 함). 돌려줌 {x, y, z, dist} (막혔으면 dist 줄어듦)
static func orbit_eye(center: Dictionary, yaw: float, pitch: float, dist: float, solid_at = null, step := 0.1, margin := 0.3, min_dist := 0.6) -> Dictionary:
	var cp := cos(pitch)
	var dx := -cp * cos(yaw)
	var dy := -cp * sin(yaw)
	var dz := -sin(pitch)
	var d := dist
	if solid_at != null:
		var t := min_dist
		while t <= dist:
			if solid_at.call(center.x + dx * t, center.y + dy * t, center.z + dz * t):
				d = maxf(min_dist, t - margin)
				break
			t += step
	return {"x": center.x + dx * d, "y": center.y + dy * d, "z": center.z + dz * d, "dist": d}


# 3인칭 거리 따라가기: 가까워져야 하면 바로, 멀어질 땐 천천히. cur 이 null 이면 want
static func follow_dist(cur, want: float, dt: float, rate: float) -> float:
	if cur == null or want <= cur:
		return want
	return cur + (want - cur) * (1.0 - exp(-rate * dt))


# 전체 보기 거리 배율: 판이 기본(GRID_W)보다 크면 그만큼 멀리
static func overview_scale(side: float, base: float) -> float:
	return maxf(1.0, side / base)


# ---------- 3인칭 카메라 (인쇄 만화 판, 고도 판 전용 수치 — C.TP_* 는 JS 에서 만든 옛 값이라 안 씀) ----------
# 바라보는 쪽은 마우스 그대로 (늦추지 않음). 부드럽게 하는 것은 자리와 거리뿐
const TP := {
	"dist": 5.09, # 피벗에서 카메라까지 (칸). 내 키가 화면의 22~30%: 판정 상자 (1.6칸) 는 22% 위, 그려진 몸 (머리가 크고 발을 벌려 상자보다 1/3 큼, tools/read_shot.gd) 은 30% 아래. 틈이 좁음: 4.95 면 몸 30.7%, 5.2 면 상자 21.6%
	"side": 0.8, # 피벗을 오른쪽으로 (내 몸이 바로 앞 상대를 안 가리게)
	"up": 1.6, # 피벗 높이 (발에서)
	"tilt": 0.38, # 카메라가 마우스보다 이만큼 더 위에서 돎 (라디안)
	"tilt_down": [0.22, 0.6], # 마우스가 이만큼 (라디안, 뒤 값) 아래를 보면 더하는 각이 앞 값까지 줄어듦 — 이미 위에서 보니 더 올릴 까닭이 없고, 모퉁이에서 카메라가 덜 튐
	"look": 0.2, # 화면은 마우스보다 이만큼 아래를 봄 — 지평선이 화면 위쪽 1/3, 내 발밑 바닥이 보임
	"min_z": 0.3, # 카메라는 발보다 이만큼 위까지만 (올려다볼 때)
	"fov_k": 65.0 / 75.0, # 3인칭 시야각 = 설정값 × 이것
	"follow_ms": 25.0, # 카메라 자리가 몸을 따라가는 시간 상수 (3배 = 75ms 면 거의 다 따라감)
	"cut": 6.0, # 칸. 한 프레임에 이보다 멀리 옮겨지면 (부활·새 판) 바로
	"r": 0.12, # 카메라 굵기 (가까운 자름 면 모서리가 칸 속에 안 들어가게)
	"margin": 0.25, # 막힌 칸 앞 여백
	"lens": 0.09, # 칸 면에서 적어도 이만큼 (가까운 자름 면의 모서리까지 거리): 낮은 천장·지나가는 블록 옆에 바짝 붙으면 화면 한쪽이 그 칸 속 (까만 먹선 껍질) 이었음
	"min": 0.02, # 가장 가까운 거리 (벽에 등을 붙임)
	"hide": 0.9, # 이보다 가까우면 내 몸을 숨김 (머리 속)
	"side_in": 5.0, # 옆으로 옮기는 빠르기 (칸/초)
	"in_max": 29.0, # 설 자리가 막혀 다가가는 빠르기 (칸/초). 카메라가 칸 속이면 이것과 상관없이 바로
	"slip": 33.0, # 길이 갑자기 막혀도 카메라는 이 빠르기 (칸/초) 까지만 — 그 자리가 칸 속이 아닐 때만 (모서리 너머에서 한두 프레임 미끄러져 옴)
	"slip_lift": [0.0, 0.5, 1.2], # 그 길이 칸에 막히면 이만큼 위로 비스듬히
	# 가리는 칸은 셰이더가 몸 둘레만 둥글게 뚫음 (HOLE) → 카메라는 물러난 채. 카메라가 설 자리가 칸 속이거나, 화면 한가운데까지 벽이 덮을 때만 옮김
	"spots": [[1.0, 0.0], [1.0, 0.85], [0.0, 0.0], [0.0, 0.85], [1.0, 1.9], [0.0, 1.9]], # 차례로 보는 자리 [옆으로 민 정도, 피벗을 올리는 높이 (칸)] — 처음으로 쓸 만한 것
	"near_ok": 3.6, # 그 자리에서 적어도 이만큼 (칸) 물러날 수 있어야 쓸 만함
	"near_step": 0.1, # 칸에 안 걸리는 거리를 찾는 걸음
	"ahead_eye": 0.9, # 화면 가운데가 트였는지: 피벗까지 거리의 이만큼 (비율) 안에 벽이 없어야 함
	"back_s": 0.35, # 앞 자리가 이만큼 (초) 이어서 쓸 만해야 돌아감 (들락거리지 않게)
	"raise_look": 0.2, # 한 칸 오를 때마다 화면이 이만큼 (라디안) 더 아래를 봄 — 내 몸이 화면 밑 (HUD 뒤) 으로 안 빠지게
	"waist": [0.75, 0.8], # 내 허리 (발에서 칸) 는 화면 위에서 이 비율보다 위 — 아래 사람 칸·카드 딱지 (ui/match_config.gd PLATE) 에 안 가리게 화면을 더 숙임
	"waist_max": 0.75, # 그러려고 더 숙이는 각의 한도 (라디안)
	"raise_in": 5.0, # 올리는 빠르기 (칸/초)
	"raise_out": 1.6, # 내리는 빠르기
	"out": 4.0, # 멀어지는 빠르기 (1/초)
}


# from 에서 dir (단위 벡터) 로 max_t 까지 가다 처음 단단한 칸에 닿는 거리 (안 닿으면 max_t). 칸 경계를 따라가므로 빠뜨리는 칸이 없음
static func ray(from: Vector3, dir: Vector3, max_t: float, solid: Callable) -> float:
	var cx := floori(from.x)
	var cy := floori(from.y)
	var cz := floori(from.z)
	var sx := 1 if dir.x > 0.0 else -1
	var sy := 1 if dir.y > 0.0 else -1
	var sz := 1 if dir.z > 0.0 else -1
	var ax := absf(dir.x)
	var ay := absf(dir.y)
	var az := absf(dir.z)
	var tx := INF if ax < 1e-9 else ((cx + 1 - from.x) if sx > 0 else (from.x - cx)) / ax
	var ty := INF if ay < 1e-9 else ((cy + 1 - from.y) if sy > 0 else (from.y - cy)) / ay
	var tz := INF if az < 1e-9 else ((cz + 1 - from.z) if sz > 0 else (from.z - cz)) / az
	var t := 0.0
	while true:
		if solid.call(cx + 0.5, cy + 0.5, cz + 0.5):
			return t
		if tx <= ty and tx <= tz:
			t = tx
			tx += 1.0 / ax
			cx += sx
		elif ty <= tz:
			t = ty
			ty += 1.0 / ay
			cy += sy
		else:
			t = tz
			tz += 1.0 / az
			cz += sz
		if t >= max_t:
			return max_t
	return max_t


# 궤도 방향 (피벗 → 카메라). pitch 음수 = 내려다봄 → 카메라는 위
static func orbit_dir(yaw: float, pitch: float) -> Vector3:
	return Vector3(-cos(pitch) * cos(yaw), -cos(pitch) * sin(yaw), -sin(pitch))


# 피벗을 도는 각: 마우스보다 tilt 만큼 더 위에서 (내려다볼수록 덜)
static func orbit_pitch(pitch: float, cfg: Dictionary = TP) -> float:
	return maxf(-PI / 2 + 0.05, pitch - lerpf(float(cfg.tilt), float(cfg.tilt_down[0]), clampf(-pitch / float(cfg.tilt_down[1]), 0.0, 1.0)))


# 화면이 보는 각: 마우스보다 look 만큼 아래, 피벗이 올라갔으면 (up 칸) 그만큼 더
static func view_pitch(pitch: float, up: float, cfg: Dictionary = TP) -> float:
	return maxf(-PI / 2 + 0.05, pitch - float(cfg.look) - float(cfg.raise_look) * up)


# 카메라가 당겨져 내 허리가 화면 아래 칸 뒤로 내려가면 그만큼 더 숙임. e 카메라, s 내 발, dist 피벗까지 거리 (hide 안쪽이면 몸을 안 그리니 그대로), fov 세로 시야각 (도)
static func keep_waist(vp: float, e: Vector3, s: Vector3, yaw: float, dist: float, fov: float, cfg: Dictionary = TP) -> float:
	var v := s + Vector3(0, 0, float(cfg.waist[0])) - e
	var ahead := v.x * cos(yaw) + v.y * sin(yaw)
	var under := atan((2.0 * float(cfg.waist[1]) - 1.0) * tan(deg_to_rad(fov) / 2.0)) # 화면 가운데에서 그 자리까지
	var want := atan2(v.z, maxf(ahead, 0.01)) + under
	var k := smoothstep(float(cfg.hide) * 0.85, float(cfg.hide), dist)
	return maxf(-PI / 2 + 0.05, vp - clampf(vp - want, 0.0, float(cfg.waist_max)) * k)


# 굵은 길: 카메라 자리의 네 모서리 (r) 로 가는 선 + 가운데 선. 막히면 margin 앞. floor_z 아래로는 안 내려감
static func reach(pivot: Vector3, dir: Vector3, dist: float, floor_z: float, solid: Callable, cfg: Dictionary = TP) -> float:
	var d := dist
	if dir.z < -1e-6:
		d = minf(d, maxf(float(cfg.min), (pivot.z - floor_z) / -dir.z))
	var right := Vector3(-dir.y, dir.x, 0.0)
	right = right.normalized() if right.length_squared() > 1e-9 else Vector3.RIGHT
	var up := right.cross(dir)
	var r: float = cfg.r
	var full := d
	for o in [Vector3.ZERO, right * r + up * r, right * r - up * r, -right * r + up * r, -right * r - up * r]:
		var v: Vector3 = dir * full + o
		var l := v.length()
		var hit := ray(pivot, v / l, l, solid)
		if hit < l:
			d = minf(d, near_of(hit * full / l, cfg))
	return d


# 막힌 칸까지 hit 일 때 카메라 거리: margin 앞, 아주 가까우면 그 절반
static func near_of(hit: float, cfg: Dictionary = TP) -> float:
	return maxf(hit - float(cfg.margin), minf(hit * 0.5, float(cfg.margin)))


# 고개만 돌려 at (고도 좌표) 이 화면 가운데에서 세로 시야 절반의 k 배 안에 들게
static func keep_in(cam: Camera3D, at: Vector3, k: float) -> void:
	var to := (at - cam.position).normalized()
	var d := -cam.basis.z
	var most := deg_to_rad(cam.fov) * 0.5 * k
	var a := d.angle_to(to)
	if a <= most or absf(to.y) > 0.99:
		return
	d = d.slerp(to, 1.0 - most / a)
	cam.look_at_from_position(cam.position, cam.position + d, Vector3.UP)


# ---------- 승자를 보는 카메라 (판 끝 클로즈업·표지·내 이모트 셀카) ----------
const STAR := {
	"turns": [0.0, 0.4, -0.4, 0.8, -0.8, 1.25, -1.25, 1.8, -1.8, 2.5, -2.5, PI], # 정면이 막혔을 때 옆으로 도는 각 (라디안)
	"lifts": [0.0, 0.35, 0.7, 1.05, 1.4], # 위로 드는 각 (높은 블록에 둘러싸이면 위에서)
	"turn_cost": 0.45, # 등 뒤 (PI) 까지 돌면 잃는 점수. 점수 = 트인 거리 ÷ 원하는 거리
	"lift_cost": 0.3, # 1 라디안 들면 잃는 점수
	"keep": 0.12, # 지금 각에 더하는 점수 (왔다 갔다 안 하게)
	"good": 0.92, # 이만큼 트였으면 지금 각 그대로
	"min": 1.3, # 바라볼 점에서 이보다 가까우면 못 씀 (머리·블록 속이 화면을 덮음)
	"floor": 0.2, # 발보다 이만큼 위까지만
	"ease": 7.0, # 각이 바뀌는 빠르기 (1/초)
}


# 바라볼 점 → 카메라 방향: yaw 승자가 보는 쪽, lift 기본으로 드는 각, a = [옆, 위] 로 더 돌아간 각
static func star_dir(yaw: float, lift: float, a: Vector2) -> Vector3:
	return -orbit_dir(yaw + a.x, minf(lift + a.y, 1.5))


# 승자가 잘 보이는 각 고르기 → (옆, 위, 트인 거리). 앞이 트였으면 앞, 아니면 덜 돌고 멀리 트인 쪽
static func star_angle(at: Vector3, yaw: float, lift: float, dist: float, floor_z: float, solid: Callable, was = null) -> Vector3:
	if was != null and (was as Vector2).length() < 0.01:
		was = Vector2.ZERO
	var first: Vector2 = Vector2.ZERO if was == null else was
	var d := reach(at, star_dir(yaw, lift, first), dist, floor_z, solid)
	if d >= dist * float(STAR.good) and first == Vector2.ZERO:
		return Vector3(0.0, 0.0, d)
	var out := Vector3(first.x, first.y, d)
	var best := -INF if was == null else _star_score(first, d, dist) + float(STAR.keep)
	for l: float in STAR.lifts:
		for t: float in STAR.turns:
			var a := Vector2(t, l)
			if _star_score(a, dist, dist) <= best: # 다 트여도 못 이김
				continue
			d = reach(at, star_dir(yaw, lift, a), dist, floor_z, solid)
			var k := _star_score(a, d, dist)
			if k > best:
				best = k
				out = Vector3(t, l, d)
	return out


static func _star_score(a: Vector2, d: float, dist: float) -> float:
	return d / dist - absf(a.x) / PI * float(STAR.turn_cost) - a.y * float(STAR.lift_cost) - (1.0 if d < float(STAR.min) else 0.0)


# from → to 를 center 둘레로 돌아서 감 (t 0~1): 등 뒤에서 앞으로 갈 때 몸을 뚫고 지나가지 않게
static func arc(from: Vector3, to: Vector3, center: Vector3, t: float) -> Vector3:
	var a := Vector2(from.x - center.x, from.y - center.y)
	var b := Vector2(to.x - center.x, to.y - center.y)
	if t >= 1.0 or a.length() < 0.01 or b.length() < 0.01:
		return from.lerp(to, minf(t, 1.0))
	var v := Vector2.from_angle(lerp_angle(a.angle(), b.angle(), t)) * lerpf(a.length(), b.length(), t)
	return Vector3(center.x + v.x, center.y + v.y, lerpf(from.z, to.z, t))


# ---------- 남의 몸이 화면을 덮을 때 (X3, 3인칭·관전 따라가기 — cam_rig.gd veil_step 이 부름) ----------
# 벽은 카메라를 당겨 피하지만 사람은 못 피함 (당기면 렌즈가 몸에 닿음) → 화면을 넓게 덮는 만큼만 점점이 비치게 (body.gd set_see_thru).
# 몸 = 세로로 늘어선 공 → 화면 네모. 덮는 넓이는 화면 전체에 대한 비율 (0~1), 길이는 칸
const VEIL := {
	"far": 5.0, # 이보다 먼 몸은 안 봄 (혼자서는 화면의 몇 % 도 못 덮음)
	"balls": [[0.35, 0.4], [0.95, 0.45], [1.45, 0.4]], # 몸을 모를 때의 공 [발에서 높이, 반지름]. 새 몸은 관절 자리에서 (body.gd veil_balls)
	"body": [1.3, 0.72], # 새 몸의 공 반지름: [어깨·가슴 굵기의 몇 배 (팔·든 물건 몫), 머리 폭의 몇 배 (모자 몫)]
	"fill": 0.95, # 네모 가운데 몸이 채우는 비율 (tools/cam_probe.gd 의 raw 와 맞춤)
	"most": 0.24, # 여럿을 다 합쳐 화면의 이만큼까지는 그대로 둠. 넘으면 남는 화소가 이만큼이 되게 옅게
	"small": [0.05, 0.13], # 이보다 작게 덮는 몸은 안 건드림 (앞 값부터 천천히)
	"near": [0.9, 1.9], # 카메라에서 이 거리 (가까움, 멂) 사이로 가까울수록
	"near_k": 0.7, # 가까운 몸은 이 배만큼 더 비침
	"min": 0.15, # 아무리 덮어도 이만큼은 남김 (거기 누가 있는지·무엇을 하는지)
	"in_s": 0.09, # 1 만큼 옅어지는 데 걸리는 시간 (초) — 달려드는 몸은 금방 덮음
	"out_s": 0.45, # 되돌아올 때
}


# 몸 하나가 덮는 화면 비율. ci 세계 → 카메라 (고도 좌표), tan_ 시야 절반의 (가로, 세로) 탄젠트, balls 몸의 공 [[가운데 (고도 좌표), 반지름]]
static func veil_cover(ci: Transform3D, tan_: Vector2, balls: Array, cfg: Dictionary = VEIL) -> float:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for b: Array in balls:
		var r: float = b[1]
		var c: Vector3 = ci * (b[0] as Vector3)
		var d := -c.z
		if d < -r * 0.5: # 카메라 뒤
			continue
		d = maxf(d, r) # 렌즈에 닿은 공은 그 자리에 둔 것으로 (가까운 몸 깎기 near_cut 이 그 안을 지움)
		var at := Vector2(c.x, c.y) / d / tan_
		var e := Vector2(r, r) / d / tan_
		lo = lo.min(at - e)
		hi = hi.max(at + e)
	if lo.x > hi.x:
		return 0.0
	lo = lo.clampf(-1.0, 1.0)
	hi = hi.clampf(-1.0, 1.0)
	return (hi.x - lo.x) * (hi.y - lo.y) / 4.0 * float(cfg.fill)


static func veil_balls(foot: Vector3, cfg: Dictionary = VEIL) -> Array:
	return cfg.balls.map(func(b): return [foot + Vector3(0, b[0], 0), b[1]])


# 덮는 몸들 {id: [비율, 카메라에서 거리]} → {id: 남길 화소 비율} (그대로 둘 몸은 빠짐)
static func veil_want(covers: Dictionary, cfg: Dictionary = VEIL) -> Dictionary:
	var sum := 0.0
	for id in covers:
		sum += covers[id][0]
	var out := {}
	if sum <= float(cfg.most):
		return out
	for id in covers:
		var c: float = covers[id][0]
		var w := smoothstep(float(cfg.small[0]), float(cfg.small[1]), c)
		if w <= 0.0:
			continue
		var k := float(cfg.most) / sum
		# 가까운 몸은 더. 막 넘긴 때 (k 가 1 근처) 뚝 바뀌지 않게 넘긴 만큼만
		k *= lerpf(1.0, lerpf(float(cfg.near_k), 1.0, smoothstep(float(cfg.near[0]), float(cfg.near[1]), covers[id][1])), minf(1.0, (1.0 - k) * 3.0))
		out[id] = lerpf(1.0, maxf(k, float(cfg.min)), w)
	return out


# 지금 남긴 비율 {id: k} 를 원하는 쪽으로 한 프레임. 다 돌아온 몸은 빠짐
static func veil_step(prev: Dictionary, want: Dictionary, dt: float, cfg: Dictionary = VEIL) -> Dictionary:
	var out := {}
	for id in want.keys() + prev.keys():
		if out.has(id):
			continue
		var was: float = prev.get(id, 1.0)
		var to: float = want.get(id, 1.0)
		var k := move_toward(was, to, dt / float(cfg.in_s if to < was else cfg.out_s))
		if k < 1.0:
			out[id] = k
	return out


# ---------- 1인칭 (Y2): 빙글빙글에 붙들려 도는 동안 눈 자리는 이만큼 (ms) 늦게 따라감 → 도는 원이 작아져 화면이 덜 돎. 바라보는 쪽은 늘 마우스. back_s 놓인 뒤 제자리로 (초) ----------
const FIRST := {"held_ms": 150.0, "back_s": 0.25, "near_in": Vector2(0.08, 2.25)} # near_in 가까운 몸 깎기 (NEAR_CUT 0.3~0.75칸) 를 [이만큼 눈 쪽으로, 폭을 이만큼 배 좁게] = 0.22~0.42칸 — 붙어 선 상대는 또렷하고, 렌즈를 덮는 겹친 몸은 빠짐


# ---------- 둥근 구멍 (Y2): 카메라와 몸 사이의 칸·벽·소품을 몸 둘레만 망점으로 비치게 (shaders/hole.gdshaderinc, 자리는 cam_rig.gd hole_to) ----------
# 셰이더 전역 값 (project.godot g3_hole_*) 은 hole_globals() 와 같아야 함 — 테스트 tests/comic/test_hole.gd
const HOLE := {
	"r": [1.7, 1.55], # 반지름 (칸, 몸 있는 데서) [가로, 세로]. 바로 옆에서 붙어 싸우는 상대까지만 — 크면 벽 뒤에 숨은 상대가 다 보임
	"mid": 0.9, # 구멍 가운데 = 발에서 이만큼 위
	"edge": 0.62, # 여기 (반지름의 비율) 부터 점이 자라기 시작해 끝에서 다 메워짐
	"keep": 0.07, # 한가운데에도 남기는 점의 넓이: 벽이 거기 있다는 것은 보임
	"px": 8.0, # 점 간격 (px, 720 기준)
	"near": [1.8, 3.4], # 렌즈에서 [다 지움, 다 그림] (칸). 몸을 안 가려도 코앞을 지나는 블록이 화면 절반을 덮지 않게 (멀쩡한 칸 하나가 화면의 1/7 까지). 뒤 값은 카메라 거리보다 짧게
	"near_top": [-0.45, 0.1], # 그 칸의 윗면이 렌즈보다 이만큼 위 (칸, 음수 = 아래) 부터 [안 지움, 다 지움] — 내려다보이는 단·지붕은 앞을 안 가리니 그대로
	"front": [-0.5, -0.2], # 몸 가운데보다 시선 쪽으로 이만큼 앞 [다 뚫음, 안 뚫음] (칸)
	"over": [0.05, 0.5], # 발보다 윗면이 이만큼 높은 것부터 [안 뚫음, 다 뚫음] (칸) — 바닥과 딛고 선 칸은 그대로
	"in_s": 0.12, # 켜지고 꺼지는 데 걸리는 시간 (초)
}


static func hole_globals(cfg: Dictionary = HOLE) -> Dictionary:
	return {
		"g3_hole_a": Vector4(cfg.r[0], cfg.r[1], cfg.edge, cfg.keep),
		"g3_hole_b": Vector4(cfg.mid, cfg.px, cfg.near[0], cfg.near[1]),
		"g3_hole_c": Vector4(cfg.front[0], cfg.front[1], cfg.over[0], cfg.over[1]),
		"g3_hole_d": Vector2(cfg.near_top[0], cfg.near_top[1]),
	}


# 구멍이 그 칸을 뚫는 정도 0~1 (hole.gdshaderinc hole_front 와 같은 식, 게임 좌표). cell 칸, foot 구멍이 있는 몸의 발, eye 카메라
static func hole_front(cell: Vector3i, foot: Vector3, eye: Vector3, cfg: Dictionary = HOLE) -> float:
	var mid := Vector3(foot.x, foot.y, maxf(0.0, foot.z) + float(cfg.mid))
	var at := Vector3(cell) + Vector3.ONE * 0.5
	at.z = maxf(at.z, mid.z)
	var s := (at - mid).dot((mid - eye).normalized())
	return (1.0 - smoothstep(float(cfg.front[0]), float(cfg.front[1]), s)) * smoothstep(float(cfg.over[0]), float(cfg.over[1]), cell.z + 1.0 - mid.z + float(cfg.mid))


# 막힌 칸 가운데 구멍이 반 넘게 뚫는 것은 뺀 것 (재는 도구·테스트가 '내 몸이 보이는가' 를 볼 때)
static func unholed(solid: Callable, foot: Vector3, eye: Vector3) -> Callable:
	return func(x: float, y: float, z: float) -> bool: return solid.call(x, y, z) and hole_front(Vector3i(floori(x), floori(y), floori(z)), foot, eye) < 0.5


# ---------- 후반에 다가가기 (Y2): 남은 땅이 작아지면 카메라도 가까이 ----------
const SHRINK := {
	"side": [8.0, 5.0], # 남은 땅 폭 (칸): 앞 값부터 다가가 뒤 값에서 다 옴
	"mine": 4.2 / 5.09, # 다 왔을 때 내 카메라 거리 (평소의 비율)
	"watch": 3.8 / 4.7, # 구경 카메라
	"rate": 0.5, # 다가가는 빠르기 (1/초)
	"over_min": 0.55, # 전체 보기 거리는 이 배율까지 줄어듦
	"over_pad": 2.0, # 전체 보기: 남은 땅 둘레로 이만큼 (칸) 더 보임
}


# 남은 땅의 폭 (칸): 무너진 줄을 뺀 폭. 공사장은 시멘트 위로 나온 칸 넓이의 제곱근 (바깥 벽 줄은 뺌). 땅 모양을 모르면 판 폭
static func land_side(st: Dictionary, w: float, d: float, solid: Callable) -> float:
	var side := minf(w, d)
	if st.get("roof") is Dictionary:
		side -= 2.0 * float((st.roof as Dictionary).get("edge", 0))
	if st.get("site") is Dictionary and float((st.site as Dictionary).get("z", -1.0)) >= 0.0:
		var z := floorf(float(st.site.z)) + 0.5
		var n := 0
		for y in range(1, int(d) - 1):
			for x in range(1, int(w) - 1):
				n += int(solid.call(x + 0.5, y + 0.5, z))
		side = minf(side, sqrt(n))
	return side


# 다가간 정도 0~1
static func shrink_of(side: float, cfg: Dictionary = SHRINK) -> float:
	return clampf((float(cfg.side[0]) - side) / (float(cfg.side[0]) - float(cfg.side[1])), 0.0, 1.0)


# pivot 에서 dir 로 hi ~ lo 가운데 칸에 안 걸리는 가장 먼 거리 (없으면 -1)
static func open_spot(pivot: Vector3, dir: Vector3, lo: float, hi: float, solid: Callable, cfg: Dictionary = TP) -> float:
	var d := hi
	while d >= lo:
		if is_free(pivot + dir * d, solid, cfg):
			return d
		d -= float(cfg.near_step)
	return -1.0


# at 에서 가장 가까운 그런 거리 (lo ~ hi, 없으면 at 그대로)
static func near_spot(pivot: Vector3, dir: Vector3, at: float, lo: float, hi: float, solid: Callable, cfg: Dictionary = TP) -> float:
	var step := float(cfg.near_step)
	for i in ceili((hi - lo) / step) + 1:
		for s: float in [-1.0, 1.0]:
			var d := at + s * step * i
			if d >= lo and d <= hi and is_free(pivot + dir * d, solid, cfg):
				return d
	return at


# 카메라 상자 (굵기 r) 가 단단한 칸에 안 걸리는가
static func is_free(at: Vector3, solid: Callable, cfg: Dictionary = TP) -> bool:
	var r: float = float(cfg.r) * 0.5
	for x in [-r, r]:
		for y in [-r, r]:
			for z in [-r, r]:
				if solid.call(at.x + x, at.y + y, at.z + z):
					return false
	return true


# 지난 프레임 자리 from 에서 to 로: 한 프레임에 slip × dt 까지만 (마우스를 휙 돌린 만큼 swing 은 더 — 시점엔 안 늦음). 그만큼 간 자리가 칸 속이면 조금 덜 가 보고, 다 안 되면 바로 to
static func slip(from: Vector3, to: Vector3, dt: float, swing: float, solid: Callable, cfg: Dictionary = TP) -> Vector3:
	var far := from.distance_to(to)
	var step := maxf(float(cfg.slip) * dt, swing * 1.1 + 0.1)
	if far <= step:
		return to
	var dir := (to - from) / far
	for lift: float in cfg.slip_lift: # 모퉁이가 곧은 길을 막으면 그 위로 넘어감
		var v := (dir + Vector3(0, 0, lift)).normalized() * step
		for k in [1.0, 0.8, 0.6, 0.4, 0.2]:
			if is_free(from + v * k, solid, cfg):
				return from + v * k
	return to


# 칸 면에 렌즈가 닿지 않게 그 면에서 lens 만큼 떨어뜨림 (양쪽이 다 막혔으면 그대로)
static func off_walls(e: Vector3, solid: Callable, cfg: Dictionary = TP) -> Vector3:
	var r := float(cfg.lens)
	for a in 3:
		var d := Vector3.ZERO
		d[a] = r
		var hi: bool = solid.call(e.x + d.x, e.y + d.y, e.z + d.z)
		if hi != solid.call(e.x - d.x, e.y - d.y, e.z - d.z):
			e[a] = floorf(e[a] + r) - r - 1e-4 if hi else floorf(e[a] - r) + 1.0 + r + 1e-4
	return e


# 흔들려서 from → to 로 밀린 렌즈: 칸 면 앞 lens 까지만
static func shaken(from: Vector3, to: Vector3, solid: Callable, cfg: Dictionary = TP) -> Vector3:
	var far := from.distance_to(to)
	if far < 1e-6:
		return to
	var dir := (to - from) / far
	var open := far + float(cfg.lens)
	var t := ray(from, dir, open, solid)
	return off_walls(to if t >= open else from + dir * maxf(0.0, t - float(cfg.lens)), solid, cfg)


# 카메라가 따라가는 몸 자리: 짧게 부드럽게, 멀리 옮겨졌으면 바로
static func follow_pos(cur, to: Vector3, dt: float, cfg: Dictionary = TP) -> Vector3:
	if cur == null or (cur as Vector3).distance_to(to) > float(cfg.cut):
		return to
	return (cur as Vector3).lerp(to, 1.0 - exp(-dt * 1000.0 / float(cfg.follow_ms)))


# 옥상 난간의 윗칸 (철망) — 뒤가 비쳐 보이니 카메라를 안 막음. rails 는 둘레를 (0,0)→(W−1,0)→(W−1,D−1)→(0,D−1)→(0,1) 한 바퀴 (interfaces.md roof)
static func wire_cells(rails: String, w: int, d: int) -> Dictionary:
	var out := {}
	var n := rails.length()
	if w < 2 or d < 2 or n != 2 * (w - 1) + 2 * (d - 1):
		return out
	for i in n:
		if rails[i] == "0":
			continue
		var x := i
		var y := 0
		if i >= 2 * (w - 1) + (d - 1):
			x = 0
			y = d - 1 - (i - 2 * (w - 1) - (d - 1))
		elif i >= (w - 1) + (d - 1):
			x = w - 1 - (i - (w - 1) - (d - 1))
			y = d - 1
		elif i >= w - 1:
			x = w - 1
			y = i - (w - 1)
		out[Vector3i(x, y, 1)] = true
	return out


# 건축가 벽의 맨 윗칸 (나무 격자라 비쳐 보임) — 두 칸 넘게 쌓인 묶음만. bblocks 는 스냅샷 그대로 [{x, y, z, kind, group}]
static func wall_tops(bblocks: Array) -> Dictionary:
	var top := {} # 묶음 → [가장 낮은 z, 가장 높은 z]
	for b in bblocks:
		if str(b.get("kind", "")) == "wall":
			var t: Array = top.get_or_add(b.get("group"), [int(b.z), int(b.z)])
			t[0] = mini(t[0], int(b.z))
			t[1] = maxi(t[1], int(b.z))
	var out := {}
	for b in bblocks:
		var t = top.get(b.get("group"))
		if t != null and str(b.get("kind", "")) == "wall" and t[1] > t[0] and int(b.z) == t[1]:
			out[Vector3i(int(b.x), int(b.y), int(b.z))] = true
	return out


# ---------- 비치는 칸의 틀 (난간·안전망 기둥, 유리문 살) ----------
# 그 칸은 카메라가 지나가고 멈춰 서기도 함 → 렌즈가 기둥 속에 들면 화면이 먹선 껍질의 까만 뒷면으로 덮임 (공사장 모서리 기둥). 틀 재질만 눈앞에서 지움 (몸과 같은 near_cut)
const FRAME := {
	"cut": Vector2(0.35, 0.8), # 카메라에서 [안 그림, 다 그림] (칸)
	"shell": 0.1, # 틀 굵기 어림: 반대편 먹선도 같이 지워지게 (outline.gdshader near_shell)
	"air_shell": 0.6, # 판 위에 걸친 배경 (공사장 크레인의 고리와 짐) 의 굵기 어림
	"sample": 48, # 메시마다 살펴볼 점 수
	"in": 0.5, "all": 0.95, # 그 가운데 비치는 칸 안에 든 비율 · 그 아랫칸까지 합친 비율이 이만큼이면 틀
	"over": 0.12, # 칸 위·옆으로 이만큼 삐져나온 것까지
}


# 이 점들 (게임 좌표) 이 비치는 칸의 틀인가: 반 넘게 비치는 칸 안, 나머지도 바로 그 아랫칸 (유리문 기둥은 아랫벽부터 섬)
static func in_wires(points: PackedVector3Array, wires: Dictionary, cfg: Dictionary = FRAME) -> bool:
	if points.is_empty() or wires.is_empty():
		return false
	var hit := 0
	var under := 0
	var o := float(cfg.over)
	for v in points:
		var at := 0
		for q in [Vector3(o, o, 0), Vector3(-o, o, 0), Vector3(o, -o, 0), Vector3(-o, -o, 0)]:
			if wires.has(Vector3i((v + q).floor())) or wires.has(Vector3i((v + q - Vector3(0, 0, o)).floor())):
				at = 2
				break
			if wires.has(Vector3i((v + q + Vector3(0, 0, 1)).floor())):
				at = 1
		hit += int(at == 2)
		under += int(at == 1)
	return hit >= points.size() * float(cfg["in"]) and hit + under >= points.size() * float(cfg["all"])


# 방 (역): 네 벽과 천장 밖도 막힌 것으로 — 벽은 격자에 없어서, 판 밖으로 날아가는 동안 카메라가 벽 뒤의 어둠으로 나갔음. 보는 사람이 이미 방 밖이면 그대로 (벽에 붙어 갇히지 않게)
const ROOM_SIDE_IN := 2.0 # 옆벽 앞에 늘어선 기둥 (subway_city.gd _side) 앞까지만: 옆벽에서 이만큼 안쪽
static func roomed(solid: Callable, lo: Vector3, hi: Vector3, who: Vector3) -> Callable:
	if not AABB(lo, hi - lo).has_point(who):
		return solid
	return func(x: float, y: float, z: float) -> bool:
		return x < lo.x or y < lo.y or x >= hi.x or y >= hi.y or z >= hi.z or solid.call(x, y, z)


# 카메라를 막는 칸: 격자 (solid) 와 떨어지는 칸 (pieces), 비치는 칸 (wires — 철망·스크린도어·벽 윗칸) 은 뺌. solid 는 (x, y, z) → bool
static func blocker(solid: Callable, pieces: Dictionary, wires: Dictionary) -> Callable:
	if pieces.is_empty() and wires.is_empty():
		return solid
	return func(x: float, y: float, z: float) -> bool:
		var c := Vector3i(floori(x), floori(y), floori(z))
		return pieces.has(c) or (solid.call(x, y, z) and not wires.has(c))
