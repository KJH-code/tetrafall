# Z2 풍선에 뜬 몸 · 남끼리 맞은 몸의 50ms: 뜬 동안 버둥거림 (손발이 크게 휘돌고 NaN 0) · 풍선은 몸이 엎어져도 위로 · 얼굴·가슴을 안 가림. 시계는 가상 (ext_motion.clock)
extends RefCounted

const Body := preload("res://chars/body.gd")
const CK := preload("res://chars/cast_config.gd")
const EM := preload("res://chars/ext_motion.gd")
const FXC := preload("res://fx/fx_config.gd")
const DT := 1.0 / 60.0
const FALL := 1.5 # 풍선에 매달려 내려오는 빠르기 (칸/초)
const SWING_MIN := 0.3 # 버둥거리는 손이 적어도 오가는 m

var errors: Array = []
var now := 10.0


func check(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


func _init() -> void:
	EM.clock = func(): return now


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		EM.clock = Callable()


func _make(ch: String) -> Array:
	var b = Body.new()
	b.build(ch, Color(0.9, 0.3, 0.2))
	var p := {"id": 7, "alive": true, "x": 0.0, "y": 0.0, "z": 0.0, "yaw": 0.0}
	_run(b, p, 20)
	return [b, p]


func _run(b, p: Dictionary, n: int) -> void:
	for i in n:
		now += DT
		if p.z > 0.0: # 천천히 내려옴
			p.z -= FALL * DT
		b.pose(p, now * 1000.0)


# 몸 좌표 (앞, 왼쪽, 위)
static func _at(b, n: Node3D) -> Vector3:
	var t := n.transform
	var k := n.get_parent() as Node3D
	while k != b and k != null:
		t = k.transform * t
		k = k.get_parent() as Node3D
	return Vector3(t.origin.x, -t.origin.z, t.origin.y)


static func _basis(b, n: Node3D) -> Basis:
	var t := Basis.IDENTITY
	var k := n
	while k != b and k != null:
		t = k.basis.orthonormalized() * t
		k = k.get_parent() as Node3D
	return t


func test_others_50ms() -> void:
	var keep = Store.my_id
	var hit := {"type": "launch", "who": 7, "by": 9, "power": 9.0, "dx": 1.0, "dy": 0.0}
	for ch in CK.CHARS:
		# 남끼리: 50ms 뒤에야 날아가기 시작 (때린 쪽 멈칫도)
		Store.my_id = 1
		var bp := _make(ch)
		var b = bp[0]
		b.on_event(hit)
		var t0 := now
		while b.cfly == null and now - t0 < 0.5:
			_run(b, bp[1], 1)
		var ms := (now - t0) * 1000.0
		check(ms >= FXC.OTHERS_MS - 0.01 and ms <= FXC.OTHERS_MS + DT * 1000.0 + 0.01, "%s 남끼리 맞은 몸 %.0fms 뒤" % [ch, ms])
		b.free()
		bp = _make(ch)
		b = bp[0]
		b.on_event({"type": "launch", "who": 9, "by": 7, "power": 9.0, "dx": 1.0, "dy": 0.0})
		check(b.chold == 0.0, "%s 때린 남도 바로는 안 멈칫" % ch)
		_run(b, bp[1], ceili(FXC.OTHERS_MS / 1000.0 / DT))
		check(b.chold > 0.0, "%s 50ms 뒤 멈칫" % ch)
		b.free()
		# 내가 맞았거나 때렸으면 바로
		for me in [7, 9]:
			Store.my_id = me
			bp = _make(ch)
			b = bp[0]
			b.on_event(hit)
			check(b.cfly != null and b._others.is_empty(), "%s 내 (%d) 타격은 바로" % [ch, me])
			b.free()
	Store.my_id = keep


func test_float_flail() -> void:
	var keep = Store.my_id
	for ch in CK.CHARS:
		var bp := _make(ch)
		var b = bp[0]
		var p: Dictionary = bp[1]
		var ground: PackedFloat32Array = b.cq.duplicate()
		p.bal = 3
		p.z = 6.0
		_run(b, p, 30)
		check(b.cfloat > 0.95, "%s 뜬 자세로 넘어감 %.2f" % [ch, b.cfloat])
		var lo := Vector3.ONE * 9.0
		var hi := Vector3.ONE * -9.0
		var fine := true
		var tilt := 1.0 # 풍선이 위를 보는 정도 (1 = 똑바로)
		for i in 60:
			_run(b, p, 1)
			for v in b.cq:
				fine = fine and is_finite(v)
			for e in b.cprops:
				if str(e.tag).begins_with("bal"):
					tilt = minf(tilt, (_basis(b, e.node) * Vector3.BACK).y)
			var h := Vector3(b.cq[12], b.cq[13], b.cq[14])
			lo = lo.min(h)
			hi = hi.max(h)
		check(fine, "%s 숫자가 아닌 자세" % ch)
		check(maxf(hi.x - lo.x, hi.z - lo.z) > SWING_MIN, "%s 손이 휘돎 %s" % [ch, hi - lo])
		check(absf(b.cq[3] - ground[3]) + absf(b.cq[4] - ground[4]) + absf(b.cq[9] - ground[9]) + absf(b.cq[10] - ground[10]) > 0.1, "%s 몸이 엎어짐" % ch)
		check(tilt > 0.75, "%s 풍선은 몸이 엎어져도 위로 %.2f" % [ch, tilt])
		# 세게 맞아 빙글빙글 구르는 동안에도 (초당 12프레임), 풍선은 위로
		Store.my_id = 7
		b.on_event({"type": "launch", "who": 7, "by": 9, "power": 16.0, "dx": 1.0, "dy": 0.3})
		p.stunned = true
		tilt = 1.0
		for i in 24:
			now += 1.0 / 12.0 - DT
			_run(b, p, 1)
			for e in b.cprops:
				if str(e.tag).begins_with("bal"):
					tilt = minf(tilt, (_basis(b, e.node) * Vector3.BACK).y)
		check(tilt > 0.75, "%s 구르는 동안 풍선은 위로 %.2f" % [ch, tilt])
		Store.my_id = keep
		p.stunned = false
		b.cfly = null
		p.bal = 0
		_run(b, p, 30)
		check(b.cfloat == 0.0, "%s 터지면 버둥 끝" % ch)
		b.free()
