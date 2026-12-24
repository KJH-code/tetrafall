# 맞고 날아가기 (B1, docs/remake/design.md 5·6절): 피해 0~50 휘청 (배를 맞아 접힘) · 50~100 팔다리 휘저음 · 100 이상 뺑글뺑글 → 착지 (엉덩방아 / 얼굴 미끄럼) · 벽에 납작.
# 순수 계산: 자세 칸 (cast_moves.gd) 에 바로 씀. dx·dy = 날아가는 쪽 (몸 기준, 앞 +x 왼쪽 +y)
extends RefCounted

const M := preload("res://chars/cast_moves.gd")
const K := preload("res://chars/cast_config.gd")

const KIND_AT := [50.0, 100.0] # 피해 % → 0·1·2
const BUTT_S := 0.34 # 엉덩이로 통통 튀는 시간
const FLAT_S := 0.25 # 벽에 납작
const FLAT_K := 0.62 # 납작할 때 눌리는 정도


static func kind_of(damage: float) -> int:
	return 0 if damage < KIND_AT[0] else (1 if damage < KIND_AT[1] else 2)


static func _hz(ch: String) -> float:
	var d: Dictionary = K.SHAPE[ch]
	return d.foot + d.shin + d.thigh


# 골반·가슴을 (가는 쪽으로) 눕히고, 손·발은 가슴·골반을 따라 도는 자리로 적음
static func _lay(ch: String, q: PackedFloat32Array, dx: float, dy: float, pel_a: float, ch_a: float, hd_a: float, up: float, hands: Array, feet: Array, yaw := 0.0) -> void:
	var d: Dictionary = K.SHAPE[ch]
	var wide := 0.24 if ch == "tank" else 0.0
	var set_rot := func(o: int, a: float) -> void:
		q[o] = -dy * a
		q[o + 1] = dx * a
		q[o + 2] = yaw
	set_rot.call(3, pel_a)
	set_rot.call(6, ch_a)
	set_rot.call(9, hd_a)
	q[0] = 0.0
	q[1] = 0.0
	q[2] = up
	var Bp := M.rot(q[3], q[4], q[5])
	var Bc := M.rot(q[6], q[7], q[8])
	var hip := Vector3(0, 0, _hz(ch) + up)
	for i in 2:
		var s := 1.0 if i else -1.0
		var h: Vector3 = Bc * ((hands[i] as Vector3) + Vector3(0, s * wide, 0))
		var f: Vector3 = hip + Bp * ((feet[i] as Vector3) * Vector3(1, 1, 0.72 if ch == "tank" else 1.0) + Vector3(0, s * wide * 0.4, 0))
		var ho := 15 if i else 12
		var fo := 27 if i else 24
		var eo := 21 if i else 18
		var e := Bc * Vector3(-0.2, s, -0.2)
		for j in 3:
			q[ho + j] = h[j]
			q[fo + j] = f[j] - (d.foot if j == 2 else 0.0)
			q[eo + j] = e[j]
		var to := 33 if i else 30
		q[to] = q[4] + deg_to_rad(46.0)
		q[to + 1] = 0.0
		q[to + 2] = q[3]
	for i in range(42, 48):
		q[i] = 1.0
	q[42] = 1.18
	q[43] = 1.18
	q[44] = 1.12
	q[45] = 1.12
	q[48] = 0.0
	q[49] = 0.0
	_shield_out(q, ch)


# 방패는 팔 끝에서 바깥을 봄 (나는 동안 몸을 안 가림). 무기를 든 몸은 자루가 오른팔 끝에서 바깥으로 — 무기가 몸을 끌고 감
static func _shield_out(q: PackedFloat32Array, ch := "") -> void:
	var h := Vector3(q[12], q[13], q[14]) if K.WEAPON.has(ch) else Vector3(q[15], q[16], q[17])
	q[39] = atan2(h.y, h.x)
	q[40] = -asin(clampf(h.z / maxf(h.length(), 1e-3), -1.0, 1.0))


# 멈칫 동안: 맞은 순간 — 얼굴·배가 뒤로 꺾이고 팔이 앞에 남음
static func impact(ch: String, q: PackedFloat32Array, dx: float, dy: float, heavy: bool) -> void:
	var k := 1.0 if heavy else 0.6
	var tmp := q.duplicate()
	_lay(ch, tmp, dx, dy, 0.18 * k, 0.62 * k, 1.05 * k, -0.03, [Vector3(0.24 - dx * 0.16, -0.36, 0.1), Vector3(0.24 - dx * 0.16, 0.36, 0.16)], [Vector3(0.1, -0.2, -0.5), Vector3(-0.1, 0.2, -0.5)])
	for i in range(24, 36): # 발은 그 자리
		tmp[i] = q[i]
	q[24] -= 0.0
	tmp[0] = dx * 0.14 * k
	tmp[1] = dy * 0.14 * k
	M.mix(q, tmp, 1.0)


# 가볍게 맞은 뒤 비틀 (땅에 선 채): u 0~1
static func stagger(q: PackedFloat32Array, dx: float, dy: float, t: float, power: float) -> void:
	var a := exp(-t * 5.0) * cos(t * 13.0) * 0.5 * power
	q[3] -= dy * a * 0.35
	q[4] += dx * a * 0.35
	q[6] -= dy * a
	q[7] += dx * a
	q[9] -= dy * a * 1.5
	q[10] += dx * a * 1.5
	var w := exp(-t * 4.0) * power
	q[0] += dx * 0.12 * w
	q[1] += dy * 0.12 * w
	q[2] -= 0.05 * w
	for i in 2:
		var o := 15 if i else 12
		q[o] += (-dx * 0.2 + sin(t * 16.0 + i * 2.0) * 0.1) * w
		q[o + 1] += (0.2 if i else -0.2) * w
		q[o + 2] += (0.16 + sin(t * 14.0 + i * 1.6) * 0.1) * w


# 나는 중. t = 멈칫이 끝난 뒤 초, vz 위아래 속도, turn = 도는 쪽 (±1)
static func fly(ch: String, q: PackedFloat32Array, kind: int, t: float, dx: float, dy: float, vz: float, turn: float) -> void:
	var up := 0.12
	if kind == 0: # 휘청: 엉덩이가 앞장서고 팔다리·머리가 뒤에 끌려옴 (ㄷ 자)
		var w := 0.12 * sin(t * 15.0)
		_lay(ch, q, dx, dy, 0.12, -0.5 - w, -0.42, up, [Vector3(0.1 - dx * 0.0, -0.3, 0.36 + w), Vector3(0.1, 0.3, 0.4 - w)], [Vector3(0, -0.16, -0.46), Vector3(0, 0.16, -0.44)])
		# 손발은 때린 쪽으로 뻗음
		var o := Vector3(-dx, -dy, 0)
		var side := Vector3(dy, -dx, 0)
		for i in 2:
			var s := -1.0 if i else 1.0
			var h: Vector3 = o * (0.72 if ch == "tank" else 0.56) + side * ((0.52 if ch == "tank" else 0.2) * s) + Vector3(0, 0, -0.1 + w * s)
			var f: Vector3 = o * 0.74 + side * ((0.24 if ch == "tank" else 0.13) * s) + Vector3(0, 0, _hz(ch) + up - 0.02 - w * s - K.SHAPE[ch].foot)
			for j in 3:
				q[(15 if i else 12) + j] = h[j]
				q[(27 if i else 24) + j] = f[j]
			q[33 if i else 30] = deg_to_rad(-34.0)
			q[34 if i else 31] = atan2(-dy, -dx) if absf(dx) < 0.9 or dx < 0.0 else PI
			if dx > 0.5: # 뒤에서 맞음: 발끝은 앞을 본 채 뒤로 뻗음
				q[33 if i else 30] = deg_to_rad(74.0)
				q[34 if i else 31] = 0.0
		_shield_out(q, ch)
		_flail(ch, q, t, dx, dy)
		return
	var hands := []
	var feet := []
	if kind == 1: # 누워 날며 팔은 풍차, 다리는 자전거
		for i in 2:
			var s := 1.0 if i else -1.0
			var a := t * 21.0 + i * PI
			hands.append((Vector3(cos(a) * 0.2 - 0.3, 0.5, sin(a) * 0.16 + 0.34) if i else Vector3(cos(a) * 0.38 + 0.06, -0.44, sin(a) * 0.4 + 0.2)) if ch == "tank" else Vector3(cos(a) * 0.36 + 0.1, s * 0.34, sin(a) * 0.4 + 0.12))
			# 방패 든 왼팔은 등 뒤·머리 너머에서 작게 돎 — 얼굴 (양동이·눈) 과 통을 안 가림
			var b := t * 17.0 + i * PI
			feet.append(Vector3(0.2 + cos(b) * 0.22, s * 0.15, -0.34 + sin(b) * 0.14))
		_lay(ch, q, dx, dy, 1.0 + 0.12 * sin(t * 9.0), 1.28 + 0.16 * sin(t * 9.0 + 1.0), 0.6, up + 0.05, hands, feet)
		if ch == "tank":
			var n := M.rot(q[6], q[7], q[8]) * Vector3(-0.35, 0.35, 0.87) # 뚜껑 면은 머리 위쪽을 봄 (옆에서 보면 비스듬한 타원)
			q[39] = atan2(n.y, n.x)
			q[40] = -asin(clampf(n.z, -1.0, 1.0))
	else: # 뺑글뺑글: 큰대 자로 뻗어 통째로 돎
		for i in 2:
			var s := 1.0 if i else -1.0
			var w := sin(t * 24.0 + i * 1.7) * 0.07
			hands.append(Vector3(0.04 + w, s * 0.42, 0.3 + w))
			feet.append(Vector3(0.05 - w, s * 0.3, -0.42 + w))
		_lay(ch, q, dx, dy, 0.25, 0.1, -0.2, up + 0.08, hands, feet)
		var a := t * TAU * 2.1
		q[36] = -dy * a + sin(t * 6.0) * 0.5
		q[37] = dx * a
		q[38] = turn * a * 0.35
	_flail(ch, q, t, dx, dy)
	if vz < -2.0: # 떨어질 땐 팔이 위로 들림
		var f := M.ease01((-vz - 2.0) / 5.0) * 0.18
		q[14] += f
		q[17] += f


# 건축가는 망치에 끌려가며 왼손으로 안전모를 붙잡고, 갈고리는 뚫어뻥이 뒤에서 덜렁
static func _flail(ch: String, q: PackedFloat32Array, t: float, dx: float, dy: float) -> void:
	if ch == "builder":
		var h: Vector3 = M.rot(q[9], q[10], q[11]) * Vector3(0.02, 0.1, K.SHAPE.builder.headZ + 0.34)
		var top: Vector3 = M.rot(q[6], q[7], q[8]) * Vector3(0, 0, K.SHAPE.builder.torso - K.SHAPE.builder.shoulderZ) + h
		var e: Vector3 = M.rot(q[6], q[7], q[8]) * Vector3(0.1, 1, 0.3)
		for j in 3:
			q[15 + j] = top[j]
			q[21 + j] = e[j]
		q[43] = 1.0
		q[47] = 1.3
		q[12] = dx * 0.5 + 0.08 * sin(t * 11.0)
		q[13] = dy * 0.5 - 0.3
		q[14] = 0.16 + 0.1 * cos(t * 11.0)
		_shield_out(q, ch)
	elif ch == "hook":
		q[39] += 0.5 * sin(t * 13.0)
		q[40] += 0.4 * cos(t * 13.0)


# 뚫어뻥에 붙들려 도는 몸: 얼굴이 가운데로 끌려가고 (앞 = 돌리는 사람 쪽) 팔다리는 바깥으로 쫙 펴져 팔랑임
static func held(ch: String, q: PackedFloat32Array, t: float) -> void:
	var hands := []
	var feet := []
	for i in 2:
		var s := 1.0 if i else -1.0
		var w := sin(t * 27.0 + i * 1.9)
		hands.append(Vector3(-0.12 + 0.06 * w, s * 0.44, -0.12 + 0.12 * w))
		feet.append(Vector3(0.12 * w, s * 0.2, -0.5))
	_lay(ch, q, 1.0, 0.0, 1.36, 1.26, 0.28, -0.12, hands, feet)
	q[0] = -K.RING.out
	q[36] = 0.12 * sin(t * 9.0)
	q[37] = 0.0
	for i in range(42, 48):
		q[i] = 1.15


# 시멘트에 굳은 몸: 한 손을 번쩍 들고 허우적대던 그대로
static func stuck(ch: String, q: PackedFloat32Array) -> void:
	_lay(ch, q, 1.0, 0.0, 0.05, 0.16, -0.4, -0.05, [Vector3(0.16, -0.26, 0.46), Vector3(0.36, 0.34, 0.12)], [Vector3(-0.08, -0.16, -0.5), Vector3(0.16, 0.16, -0.48)])
	for i in 2:
		q[33 if i else 30] = 0.0


# 전철 앞유리에 붙은 몸: 큰대자 (두께는 world/bodies.gd 가 누름)
static func splat(ch: String, q: PackedFloat32Array) -> void:
	_lay(ch, q, 1.0, 0.0, 0.0, 0.0, 0.1, 0.0, [Vector3(0.05, -0.5, 0.36), Vector3(0.05, 0.52, 0.2)], [Vector3(0.02, -0.34, -0.42), Vector3(0.02, 0.3, -0.5)])
	q[9] = 0.3
	for i in 2:
		q[33 if i else 30] = deg_to_rad(50.0) # 발끝까지 유리에


# 착지. mode "butt" 엉덩방아 · "face" 얼굴 미끄럼. t = 닿은 뒤 초, slide = 지금 옆 속도 (m/s)
static func ground(ch: String, q: PackedFloat32Array, mode: String, t: float, slide: float) -> void:
	var hz := _hz(ch)
	var tank := ch == "tank"
	var hop := absf(sin(PI * minf(1.0, t / BUTT_S) * 2.0)) * exp(-t * 9.0) * 0.26 # 통·통
	var w := sin(t * 21.0) * exp(-t * 4.0)
	for i in range(36, 39):
		q[i] = 0.0
	if mode == "butt": # 다리 쭉 벌리고 앉아 두 손으로 뒤를 짚음, 머리는 어질
		var pz := (0.2 if tank else 0.15) - hz + hop
		_lay(ch, q, 0.0, 0.0, 0.0, 0.0, 0.0, pz, [Vector3(-0.26, -0.32, -0.34), Vector3(-0.2, 0.34, -0.3)], [Vector3.ZERO, Vector3.ZERO])
		q[4] = -0.35
		q[7] = -0.42 + 0.3 * w
		q[9] = 0.22 * sin(t * 7.0)
		q[10] = 0.12 + 0.5 * exp(-t * 8.0)
		var leg := 0.42 if tank else 0.5
		var s0 := 0.3 if tank else 0.2
		for i in 2:
			var s := 1.0 if i else -1.0
			var o := 27 if i else 24
			q[o] = leg
			q[o + 1] = s * (s0 + 0.03)
			q[o + 2] = 0.02 + hop * 1.5 + (0.1 * exp(-t * 6.0) * absf(sin(t * 16.0 + i)))
			q[33 if i else 30] = deg_to_rad(-62.0)
			q[34 if i else 31] = s * 0.35
		q[18] = -1.0
		q[19] = -0.5
		q[20] = 0.3
		q[21] = -1.0
		q[22] = 0.5
		q[23] = 0.3
		q[39] = deg_to_rad(-150.0 if K.WEAPON.has(ch) else 110.0)
		q[40] = deg_to_rad(4.0 if K.WEAPON.has(ch) else -30.0)
	else: # 얼굴로 미끄러짐: 엉덩이가 하늘로, 다리는 뒤로 달랑
		var pz := (0.42 if tank else 0.34) - hz + hop
		_lay(ch, q, 1.0, 0.0, 1.62, 1.86 if not tank else 1.75, 1.5, pz, [Vector3(-0.05, -0.26, 0.36), Vector3(-0.05, 0.26, 0.36)], [Vector3(0, 0, 0), Vector3(0, 0, 0)])
		var k := clampf(slide / 4.0, 0.0, 1.0)
		for i in 2:
			var s := 1.0 if i else -1.0
			var o := 27 if i else 24
			var kick := sin(t * 18.0 + i * PI) * (0.05 + 0.1 * k) * exp(-t * 1.5)
			q[o] = -0.42
			q[o + 1] = s * (0.24 if tank else 0.14)
			q[o + 2] = 0.24 + kick + 0.2 * exp(-t * 5.0)
			q[33 if i else 30] = deg_to_rad(96.0)
			q[34 if i else 31] = 0.0
			var ho := 15 if i else 12
			q[ho] = -0.34
			q[ho + 1] = s * (0.6 if tank else 0.36)
			q[ho + 2] = -0.02
		q[39] = deg_to_rad(-160.0 if K.WEAPON.has(ch) else 60.0)
		q[40] = deg_to_rad(-8.0 if K.WEAPON.has(ch) else 60.0)
	q[48] = 0.22 * exp(-t * 10.0) * cos(t * 26.0)


# 벽에 납작: 큰대 자
static func flat(ch: String, q: PackedFloat32Array) -> void:
	_lay(ch, q, 0.0, 0.0, 0.0, 0.0, 0.0, 0.14, [Vector3(0.06, -0.4, 0.34), Vector3(0.06, 0.4, 0.28)], [Vector3(0.05, -0.32, -0.36), Vector3(0.05, 0.32, -0.38)])
	for i in range(36, 39):
		q[i] = 0.0


# 납작 몸 크기 (게임 좌표 배율): 벽 쪽 축을 누르고 나머지를 부풀림
static func flat_scale(t: float, dx: float, dy: float) -> Vector3:
	var k := FLAT_K * (1.0 - M.ease01((t - FLAT_S * 0.7) / (FLAT_S * 0.3)))
	return Vector3(1.0 - k, 1.0 + k * 0.3, 1.0 + k * 0.22) if absf(dx) >= absf(dy) else Vector3(1.0 + k * 0.3, 1.0 - k, 1.0 + k * 0.22)
