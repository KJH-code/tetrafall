# 새 몸 네 명 (chars/cast.gd) 은 디딘 앞꿈치가 땅에서 밀린 m 를 빠르기·방향마다 재고 (통과 기준은 tests/comic/test_cast_motion.gd 와 같은 판정), 건축가·갈고리를 닌자·탱크 값과 견줌. 나머지 옛 몸 (외부 모델) 은 아래 W33 방식
# W33 발 미끄러짐 측정: 걷기·달리기 클립 한 바퀴 동안 '땅에 닿은 발' (둘 중 낮은 발) 이 몸 기준으로 뒤로 가는 거리 (m) 를, 코드 걸음 위상이 그 한 바퀴 동안 몸이 가는 거리와 비교.
# 위상 속도 = hs × ANIM_WALK_FREQ × gait.freq (rad/s) → 한 바퀴 거리 = 2π / (ANIM_WALK_FREQ × freq). 비 = 발이 뒤로 간 거리 / 몸이 간 거리 — 1 이면 안 미끄러짐, <1 이면 발이 땅에서 미끄러져 앞서감 (스케이트), >1 이면 뒤로 끌림.
# godot --headless --path godot/client -s res://tools/foot_slide.gd -- [캐릭터 ,로 이음 기본 ninja,tank,builder,hook]
extends SceneTree

const C := preload("res://core/config.gd")
const Pose := preload("res://chars/figure_pose.gd")
const CK := preload("res://chars/cast_config.gd")
const EM := preload("res://chars/ext_motion.gd")

const DT := 1.0 / 60.0
const SPEEDS := [1.5, 3.0, 4.5] # m/s
const DIRS := {"앞": Vector2(1, 0), "옆": Vector2(0, 1), "뒤": Vector2(-1, 0)}
const WARM := 80 # 재기 전에 흘리는 프레임 (서기 20 + 걷기로 섞임 60)
const FRAMES := 90
const DOWN := 0.002 # 발 목표가 이보다 낮으면 디딤 (m)
const HEEL := -0.05 # 뒤꿈치를 이보다 들면 떼는 중

static var now := 10.0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var a := OS.get_cmdline_user_args()
	var chars: PackedStringArray = (a[0] if a.size() > 0 else "ninja,tank,builder,hook").split(",")
	var Body = load("res://chars/body.gd")
	var Chars = load("res://chars/chars.gd")
	Body.use_ext = true
	var vp := SubViewport.new()
	root.add_child(vp)
	var worst := {}
	for ch in chars:
		if ch in CK.CHARS:
			worst[ch] = _cast(Body, ch)
			continue
		var b = Chars.make_body(ch, Color.RED)
		vp.add_child(b)
		await process_frame
		var X = b.ext
		if X == null:
			print("TFS %s 외부 모델이 없어서 못 잼" % ch)
			b.queue_free()
			continue
		var sk: Skeleton3D = X.sk
		var sc: float = (sk.global_transform.basis.get_scale() * X.get_parent().global_transform.basis.get_scale()).x
		var freq: float = float(Pose.gait_of(ch).freq)
		var need: float = TAU / (C.ANIM_WALK_FREQ * freq)
		for nm in ["walk", "run"]:
			if not X.clipset.has(nm):
				continue
			var sd = (X.info.cfg.get("clips", {}).get("stride", {}) as Dictionary).get(nm)
			var rate: float = float(sd[2]) if sd is Array and sd.size() > 2 else 1.0 # W34 박자 배율: 클립 한 바퀴 = 코드 위상 1/rate 바퀴
			var need_r := need / rate
			var n := 60
			var fR := sk.find_bone("mixamorig_RightFoot")
			var fL := sk.find_bone("mixamorig_LeftFoot")
			var prev := Vector2.ZERO
			var travel := 0.0
			var had := false
			var prev_stance := -1
			var hy_min := 1e9
			var hy_max := -1e9
			var fh := sk.find_bone("mixamorig_Hips")
			for i in n + 1:
				var t: float = float(X.clipset[nm].len) * float(i) / n
				X.preview_clip(nm, t)
				X.fade_t = 1.0 # 클립 바뀐 직후 크로스페이드 (실제 시간 0.1초) 를 건너뜀
				X.preview_clip(nm, t)
				var hy := _pos(sk, fh).y
				hy_min = minf(hy_min, hy)
				hy_max = maxf(hy_max, hy)
				var pr := _pos(sk, fR)
				var pl := _pos(sk, fL)
				var stance: int = 0 if pr.y <= pl.y else 1
				var cur: Vector3 = pr if stance == 0 else pl
				if had and stance == prev_stance:
					travel += -(cur.x - prev.x) # 몸 앞 +x → 땅에 닿은 발이 뒤로 가는 만큼
				prev = Vector2(cur.x, cur.y)
				prev_stance = stance
				had = true
			travel *= sc
			print("TFS %s %s 한 바퀴: 접지 발 뒤로 %.2f m, 코드 걸음 위상이 가는 거리 %.2f m (박자 ×%.2f), 비 %.2f, 몸 위아래 %.2f m" % [ch, nm, travel, need_r, rate, travel / need_r, (hy_max - hy_min) * sc])
		b.queue_free()
	if worst.has("ninja") and worst.has("tank"):
		for ch in worst:
			if not ch in ["ninja", "tank"]:
				var lim := maxf(worst.ninja, worst.tank)
				print("TFS %s 가장 큰 밀림 %.4f m, 닌자·탱크 %.4f m → %s" % [ch, worst[ch], lim, "안" if worst[ch] <= lim else "넘음"])
	EM.clock = Callable()
	quit()


static func _time() -> float:
	return now


# 새 몸: 판에서처럼 매 프레임 pose 를 부르며 걷게 하고 디딘 앞꿈치의 땅 자리를 봄. 돌려주는 값 = 가장 크게 밀린 m
static func _cast(Body, ch: String) -> float:
	EM.clock = _time
	var top := 0.0
	for sp in SPEEDS:
		for nm in DIRS:
			var b = Body.new()
			b.build(ch, Color.RED)
			var p := {"id": 7, "alive": true, "x": 0.0, "y": 0.0, "z": 0.0, "yaw": 0.0}
			var start := [null, null]
			var from := [Vector2.ZERO, Vector2.ZERO]
			var worst := 0.0
			var seen := 0
			var went := 0.0 # 디디는 동안 몸이 간 거리
			var back := 0.0 # 그동안 디딘 발이 몸에서 뒤로 간 거리
			for i in WARM + FRAMES:
				if i >= 20:
					p.x += DIRS[nm].x * sp * DT
					p.y += DIRS[nm].y * sp * DT
				now += DT
				b.pose(p, now * 1000.0)
				if i < WARM:
					continue
				for k in 2:
					var o := 27 if k else 24
					var toe := _at(b, b.feet[k], Vector3(CK.TOE[ch][0], 0, -CK.SHAPE[ch].foot))
					if b.cq[o + 2] >= DOWN or b.cq[33 if k else 30] <= HEEL:
						start[k] = null
						continue
					var w := Vector2(toe.x + p.x, toe.y + p.y)
					if start[k] == null:
						start[k] = w
					else:
						went += sp * DT
						back -= (Vector2(toe.x, toe.y) - from[k]).dot(DIRS[nm])
					from[k] = Vector2(toe.x, toe.y)
					seen += 1
					worst = maxf(worst, (w - start[k]).length())
			b.free()
			top = maxf(top, worst)
			print("TFS %s %.1f m/s %s: 디딘 발 밀림 최대 %.4f m, 디딘 동안 발이 뒤로 %.2f m / 몸이 간 %.2f m, 비 %.3f, 디딘 프레임 %d" % [ch, sp, nm, worst, back, went, back / maxf(went, 1e-6), seen])
	return top


# 관절 자리 (몸 좌표: 앞 +x, 왼 +y, 위 +z, m)
static func _at(b, n: Node3D, off: Vector3) -> Vector3:
	var t := n.transform
	var k := n.get_parent() as Node3D
	while k != b and k != null:
		t = k.transform * t
		k = k.get_parent() as Node3D
	var g := t * off
	return Vector3(g.x, -g.z, g.y)


static func _pos(sk: Skeleton3D, bi: int) -> Vector3:
	var t := Transform3D.IDENTITY
	var b := bi
	while b >= 0:
		t = sk.get_bone_pose(b) * t
		b = sk.get_bone_parent(b)
	return t.origin
