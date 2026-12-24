# 내 몸 이동 규칙: 서버 (C# Game.Physics.cs IntegratePlayer·MoveAxis, Game.Combat.cs Dash, Game.Cmd.cs) 를 그대로 옮긴 것 — 순수 계산.
# 클라 예측 (core/predict.gd) 이 스냅샷 pr 에서 아직 서버가 안 쓴 입력을 다시 돌릴 때 씀. 서버 규칙을 고치면 여기도 같이 (정답 자료 tests/fixtures/predict.json, tests/comic/test_predict.gd).
# 옮긴 것: 걷기·점프·2단 점프·대시·중력·격자와 떨어지는 블록 충돌·넉백 감쇠·벽 튕김·탱크 돌진·갈고리 매달리기 (날아가는 동안). 안 옮긴 것 (서버 값을 따름): 맞은 순간·F·R 시작·난간 부서짐·카드 발동.
# 시각은 스냅샷의 서버 시각 (state.time) 에 틱을 더해 감 → '몇 틱 멈칫' 의 끝이 서버와 같은 틱
extends RefCounted

const C := preload("res://core/config.gd")

const EPS := 1e-6 # C# GameUtil.EPS
const KB_STOP := 0.01 # 넉백이 이보다 작으면 0 (IntegratePlayer)
const BREAKS_EMOTE := ["dash", "push", "fire", "skill", "ult"] # 이모트를 끊는 행동 (HandleAction)
const NEVER := -1e18
const ZIP_UP := 9.0 # 매달리기가 끝나며 튀어 오르는 속도 (C# ConfigCrew.cs ZIP_UP, 같은지는 CmdTests 가 봄)


# 단단한 칸 (C# Game.SolidAt): 필드 안 바닥, 쌓인 칸, 떨어지는 블록 칸
class Field:
	var grid := PackedByteArray() # (z * d + y) * w + x
	var w := 0
	var d := 0
	var h := 0
	var edge := 0 # 무너진 바깥 줄 수
	var pieces := {} # Vector3i → true

	func solid(x: int, y: int, z: int) -> bool:
		if x >= edge and x < w - edge and y >= edge and y < d - edge:
			if z < 0:
				return true
			if z < h:
				var i := (z * d + y) * w + x
				if i < grid.size() and grid[i] != 0:
					return true
		return not pieces.is_empty() and pieces.has(Vector3i(x, y, z))


# 몸 하나의 상태. '…까지' 는 모두 서버 시각 (ms)
class Body:
	var t := 0.0
	var x := 0.0
	var y := 0.0
	var z := 0.0
	var vz := 0.0
	var kx := 0.0
	var ky := 0.0
	var g := true
	var hb := false # 맞은 넉백인가
	var wb := false # 이번 넉백에 벽에 튕겼는가
	var stun := NEVER
	var freeze := NEVER
	var dash_at := NEVER # 대시가 다시 되는 시각
	var charge := NEVER # 탱크 돌진 끝
	var cx := 0.0
	var cy := 0.0
	var zip := NEVER # 갈고리 매달리기로 날아가는 끝
	var zx := 0.0 # 그동안 옆 속도 (칸/초)
	var zy := 0.0
	var zu := ZIP_UP # 끝나며 튀어 오르는 속도 (사람을 차면 다름, predict.gd)
	var emote := NEVER
	var ghost := NEVER # 유령화 끝
	var start := NEVER # 카운트다운 끝 (그 앞 틱에는 서버가 몸을 안 움직임)
	var aj := 1.0 # 남은 공중 점프·공중 대시
	var ad := 1.0
	var am := 1.0
	var xm := 1.0
	var sp := 1.0 # 배율·속도 (interfaces.md pr)
	var jv := 7.5
	var av := 7.5
	var gr := 1.0
	var ka := 1.0
	var ds := 6.0
	var dm := 1500.0
	# pr 에 없는 것: 미리 누른 점프 (이때까지 기억)·공중에서 새로 누른 점프. 내 입력 기록으로 메움 (predict.gd)
	var jq := NEVER
	var aq := false

	func copy() -> Body:
		var b := Body.new()
		b.t = t; b.x = x; b.y = y; b.z = z; b.vz = vz; b.kx = kx; b.ky = ky; b.g = g; b.hb = hb; b.wb = wb
		b.stun = stun; b.freeze = freeze; b.dash_at = dash_at; b.charge = charge; b.cx = cx; b.cy = cy; b.emote = emote; b.ghost = ghost; b.start = start
		b.aj = aj; b.ad = ad; b.am = am; b.xm = xm; b.sp = sp; b.jv = jv; b.av = av; b.gr = gr; b.ka = ka; b.ds = ds; b.dm = dm
		b.zip = zip; b.zx = zx; b.zy = zy; b.zu = zu
		b.jq = jq; b.aq = aq
		return b

	# 스냅샷 players[] 한 칸 (x·y·z + pr) → 서버 시각 time 의 상태. jq·aq 는 그대로 둠
	func from_snapshot(p: Dictionary, time: float) -> void:
		var pr: Dictionary = p.pr
		t = time
		x = p.x; y = p.y; z = p.z
		vz = pr.vz; kx = pr.kx; ky = pr.ky; g = pr.g; hb = pr.hb; wb = pr.wb
		stun = _until(pr.st)
		freeze = _until(pr.fz)
		dash_at = _until(pr.dc)
		charge = _until(pr.ch)
		cx = pr.cx; cy = pr.cy
		zip = _until(pr.get("zip", 0.0))
		zx = pr.get("zx", 0.0); zy = pr.get("zy", 0.0)
		emote = _until(p.get("emoteLeft", 0.0)) if pr.em else NEVER
		ghost = _until(p.get("ghostLeft", 0.0))
		aj = pr.aj; ad = pr.ad; am = pr.am; xm = pr.xm
		sp = pr.sp; jv = pr.jv; av = pr.av; gr = pr.gr; ka = pr.ka; ds = pr.ds; dm = pr.dm

	func _until(left: float) -> float:
		return t + left if left > 0.0 else NEVER

	func pos() -> Vector3:
		return Vector3(x, y, z)


# 한 틱: 입력을 넣고 (행동 포함) 몸을 dt_ms 만큼 움직임. inp = {fwd, strafe, jump, yaw, acts}
static func step(b: Body, inp: Dictionary, dt_ms: float, f: Field) -> void:
	b.t += dt_ms
	if b.t < b.start:
		return # 카운트다운: 서버는 입력을 읽고 버림
	acts(b, inp)
	var left := dt_ms / 1000.0
	while left > 0.0:
		var h := minf(left, C.MAX_STEP_DT)
		_integrate(b, inp, h, f)
		left -= h
	if b.zip != NEVER and b.t >= b.zip: # 다 날아감 (Game.CharHook.cs ZipTick — 몸을 움직인 뒤)
		b.zip = NEVER
		b.vz = b.zu
		b.g = false


# 행동만 (HandleAction 의 jump·dash, 나머지는 이모트만 끊음)
static func acts(b: Body, inp: Dictionary) -> void:
	for a in inp.get("acts", []):
		if a in BREAKS_EMOTE:
			b.emote = NEVER
		if a == "jump":
			if not b.g:
				b.aq = true
			else:
				b.jq = b.t + C.JUMP_BUFFER_MS
		elif a == "dash":
			if b.t < b.stun or b.t < b.dash_at or (not b.g and b.ad <= 0.0):
				continue
			var yaw: float = inp.yaw
			var mv = move_dir(inp)
			var dx: float = mv[0] if mv != null else cos(yaw)
			var dy: float = mv[1] if mv != null else sin(yaw)
			b.kx = dx * b.ds
			b.ky = dy * b.ds
			b.hb = false
			b.dash_at = b.t + b.dm
			if not b.g:
				b.ad -= 1.0


# 누른 방향 → 게임 좌표 단위 벡터 [x, y] (64비트), 안 누름이면 null (MoveDir)
static func move_dir(inp: Dictionary):
	var f := clampf(float(inp.fwd), -1.0, 1.0)
	var s := clampf(float(inp.strafe), -1.0, 1.0)
	if f == 0.0 and s == 0.0:
		return null
	var c := cos(float(inp.yaw))
	var n := sin(float(inp.yaw))
	var x := c * f + n * s
	var y := n * f - c * s
	var l := sqrt(x * x + y * y)
	if l == 0.0:
		l = 1.0
	return [x / l, y / l]


static func _integrate(b: Body, inp: Dictionary, dt: float, f: Field) -> void:
	if b.t < b.freeze:
		return # 멈칫
	var ix := 0.0
	var iy := 0.0
	if b.g:
		b.aj = b.am
		b.ad = b.xm
	if b.t < b.charge:
		ix = b.cx * C.TANK_CHARGE_SPEED
		iy = b.cy * C.TANK_CHARGE_SPEED
	elif b.t < b.zip:
		ix = b.zx
		iy = b.zy
	elif b.t >= b.stun and b.t >= b.emote:
		var mv = move_dir(inp)
		if mv != null:
			ix = mv[0] * C.MOVE_SPEED * b.sp
			iy = mv[1] * C.MOVE_SPEED * b.sp
		if (inp.jump or b.t < b.jq) and b.g:
			b.vz = b.jv
			b.g = false
			b.jq = NEVER
		elif b.aq and not b.g and b.aj > 0.0:
			b.vz = b.av
			b.aj -= 1.0
	b.aq = false
	var k := exp(-(C.KB_DAMPING_GROUND if b.g else C.KB_DAMPING_AIR * b.ka) * dt)
	b.kx *= k
	b.ky *= k
	if absf(b.kx) < KB_STOP:
		b.kx = 0.0
	if absf(b.ky) < KB_STOP:
		b.ky = 0.0
	if b.kx == 0.0 and b.ky == 0.0:
		b.hb = false
	b.vz -= C.GRAVITY * b.gr * dt
	_move_axis(b, 0, (ix + b.kx) * dt, f)
	_move_axis(b, 1, (iy + b.ky) * dt, f)
	b.g = false
	_move_axis(b, 2, b.vz * dt, f)


# axis: 0 = x, 1 = y, 2 = z
static func _move_axis(b: Body, axis: int, delta: float, f: Field) -> void:
	if delta == 0.0:
		return
	var prev_z := b.z
	if axis == 0:
		b.x += delta
	elif axis == 1:
		b.y += delta
	else:
		b.z += delta
	var ghost := b.t < b.ghost
	if ghost and (axis != 2 or delta > 0.0):
		return # 유령: 옆·위로는 통과
	# 겹친 단단한 칸들의 그 축 번호 가운데 가장 작은·큰 것 (OverlappingSolid)
	var half: float = C.PLAYER_HALF
	var lo := 1 << 30
	var hi := -(1 << 30)
	var x1 := floori(b.x + half - EPS)
	var y1 := floori(b.y + half - EPS)
	var z1 := floori(b.z + C.PLAYER_HEIGHT - EPS)
	for z in range(floori(b.z + EPS), z1 + 1):
		if ghost and z + 1 > prev_z + 1e-6:
			continue # 유령: 원래 그 위에 있던 칸에만 섬
		for y in range(floori(b.y - half + EPS), y1 + 1):
			for x in range(floori(b.x - half + EPS), x1 + 1):
				if f.solid(x, y, z):
					var c := x if axis == 0 else (y if axis == 1 else z)
					lo = mini(lo, c)
					hi = maxi(hi, c)
	if hi < lo:
		return
	if axis == 2:
		if delta < 0.0:
			b.z = hi + 1.0
			b.g = true
		else:
			b.z = lo - C.PLAYER_HEIGHT
		b.vz = 0.0
		return
	var at: float = lo - half if delta > 0.0 else hi + 1.0 + half
	if axis == 0:
		b.x = at
	else:
		b.y = at
	# 넉백으로 날아가다 벽에 박히면 그 속도를 위로 (맞을 때마다 한 번)
	var speed := absf(b.kx if axis == 0 else b.ky)
	if b.t < b.stun and speed >= C.WALL_BOUNCE_MIN_SPEED:
		if not b.wb:
			b.wb = true
			b.vz = maxf(b.vz, minf(C.WALL_BOUNCE_MAX_UP, speed * C.WALL_BOUNCE_RATIO))
			b.g = false
		if b.vz > 0.0:
			return
	if axis == 0:
		b.kx = 0.0
	else:
		b.ky = 0.0
