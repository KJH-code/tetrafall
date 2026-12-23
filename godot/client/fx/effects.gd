# 만화 효과 (F1, 2026-12-23): 그림판 (assets/fx/comic.png) 도장을 찍듯 별·쐐기 줄·먼지·고리·점구름을 띄움 (MultiMesh 하나 → 그리기 1) + 튀는 조각 상자 (MultiMesh 하나).
# 빛 (가산)·연기·불티는 없음. 그림은 흐려지지 않고 망점 구멍이 커지며 사라짐 (fx/comic.gdshader). 수치 fx/fx_config.gd
# 화면 쪽: 흔들림 · 카메라 반동·시야 조임 · 1인칭 팔 반동 · 맞은 몸 찌그러짐·팔 뻗음 시각. 화면 전체 멈춤은 없음 (마지막 KO 만 — fx/ko.gd)
# 부르는 쪽은 게임 좌표 (z 위). 시각은 ms (Time.get_ticks_msec), 화면 dt 는 마지막 KO 느린 배율이 곱해져 들어옴
# burst·ring·glow·sparks·smoke·explode·quake 는 옛 이름 그대로 (판 쪽 다른 파일이 부름) — 모양만 만화 그림
extends Node3D

const C := preload("res://core/config.gd")
const Co := preload("res://core/coords.gd")
const FM := preload("res://fx/fx_math.gd")
const FXC := preload("res://fx/fx_config.gd")
const SHADER := preload("res://fx/comic.gdshader")
const ATLAS := preload("res://assets/fx/comic.png")
const PR := preload("res://core/print_config.gd")

const GRAVITY := 14.0
const OUTLINE := 1.2 # 조각 상자 먹 테 (상자 한 변 배)
# glow 의 종류 (옛 이름): 둥근 빛·별 → 별 그림, 고리 → 고리 그림, 줄 → 쐐기
const ROUND := 0
const STAR := 1
const SHOCK := 2
const STREAK := 3
# 놓는 법: 카메라를 봄 · 가는 쪽으로 길쭉 (카메라를 봄) · 바닥에 눕힘
const FACE := 0
const ALONG := 1
const FLAT := 2


# 그림 한 장
class Stamp:
	var uv := Vector3.ZERO
	var pos := Vector3.ZERO # 게임 좌표
	var vel := Vector3.ZERO
	var grav := 0.0
	var drag := 0.0
	var s0 := 1.0 # 처음 크기 (칸)
	var s1 := 1.0 # 끝 크기
	var wide := 1.0 # 폭 ÷ 길이 (ALONG)
	var rot := 0.0
	var spin := 0.0
	var mode := FACE
	var front := 0.0 # 카메라 쪽으로 당김 (칸)
	var order := 1 # 그리는 차례 (0 먼지 → 1 줄·조각 → 2 별)
	var tint := Color.WHITE # 선형
	var age := 0.0 # 음수 = 아직 기다림
	var life := 0.3
	var fade := 0.55 # 수명의 이 뒤부터 사라짐
	var pop := false # 찍히듯: 첫 프레임부터 다 큰 크기에서 살짝 넘쳤다 돌아옴


var mm := MultiMesh.new()
var mmi := MultiMeshInstance3D.new()
var mat := ShaderMaterial.new()
var live: Array[Stamp] = []
var made := 0 # 지금까지 찍은 그림 수 (확인용)
# 튀는 조각 상자
var chunk_mm := MultiMesh.new()
var chunk_mmi := MultiMeshInstance3D.new()
var chunk_mat: StandardMaterial3D
var c_pos: Array[Vector3] = []
var c_vel: Array[Vector3] = []
var c_rot: Array[Vector3] = []
var c_spin: Array[Vector3] = []
var c_color: Array[Color] = []
var c_life := PackedFloat64Array()
var c_max := PackedFloat64Array()
var c_size := PackedFloat64Array()
var c_bounced := PackedByteArray()
var ci := 0
var _new_chunks := false
var solid := func(_x: float, _y: float, z: float) -> bool: return z < 0.0 # 조각이 닿는 땅 (fx.gd 가 world.solid_at 로 바꿈)
var text = null # fx/comic_text.gd (fx.gd 가 넣음, 없으면 글자 없음)

var sh := {"amp": 0.0, "ms": 1.0, "until": 0.0}
var squash_t := {} # 플레이어 id -> 맞은 시각 (ms)
var punch_t := {} # 플레이어 id -> 팔 뻗기 시작 (ms)
var cam: Camera3D = null # 그림이 바라볼 카메라 (update 때 받음)
var _cap_on := false # 화면 덮기 상한 (FXC.SCREEN_CAP): 카메라가 트리 안에 있을 때만
var _cam_pos := Vector3.ZERO
var _cam_fwd := Vector3.FORWARD
var _cam_fov := 75.0
var lv: Dictionary = FXC.LEVELS.medium # 그림 수 배율 (fx.gd 가 화질로 정함)
var reduced := false # 움직임 줄이기
var kick := {"t0": -1e9, "ms": 1.0, "pitch": 0.0, "yaw": 0.0, "roll": 0.0, "fov": 0.0} # 카메라 반동 (도)
var vm := {"t0": -1e9, "ms": 1.0, "off": Vector3.ZERO} # 1인칭 팔 반동 (카메라 좌표 칸)


# 시각 (ms). 확인 도구 (core/fx_probe.gd·tools/fx_sheet.gd) 만 재연 가상 시계로 바꿈
static var time_src = null


static func now_ms() -> float:
	return time_src.call() if time_src != null else Time.get_ticks_usec() / 1000.0


static func _pool_mmi(m: MultiMeshInstance3D, mmesh: MultiMesh, mesh: Mesh, n: int, custom: bool) -> void:
	mmesh.transform_format = MultiMesh.TRANSFORM_3D
	mmesh.use_colors = true
	mmesh.use_custom_data = custom
	mmesh.mesh = mesh
	mmesh.instance_count = n
	mmesh.visible_instance_count = 0
	m.multimesh = mmesh
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.extra_cull_margin = 16384.0 # 효과는 필드 어디든
	m.visible = false


func _init() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	mat.shader = SHADER
	mat.render_priority = 1
	mat.set_shader_parameter("atlas", ATLAS)
	mat.set_shader_parameter("ink", PR.INK)
	mat.set_shader_parameter("paper", PR.PAPER)
	mat.set_shader_parameter("near_fade", Vector2(FXC.NEAR_FADE[0], FXC.NEAR_FADE[1]))
	mmi.material_override = mat
	_pool_mmi(mmi, mm, quad, FXC.MAX_STAMPS, true)
	add_child(mmi)
	# 조각: 빛을 안 받고 면마다 밝기가 다른 상자. 카메라 바로 앞이면 점점이 사라짐 (불투명 그대로)
	var cbox := chunk_mesh()
	chunk_mat = StandardMaterial3D.new()
	chunk_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	chunk_mat.vertex_color_use_as_albedo = true
	FM.near_fade(chunk_mat, true)
	cbox.surface_set_material(0, chunk_mat)
	_pool_mmi(chunk_mmi, chunk_mm, cbox, FXC.MAX_CHUNKS, false)
	add_child(chunk_mmi)
	for i in FXC.MAX_CHUNKS:
		c_pos.append(Vector3.ZERO)
		c_vel.append(Vector3.ZERO)
		c_rot.append(Vector3.ZERO)
		c_spin.append(Vector3.ZERO)
		c_color.append(Color.WHITE)
	c_life.resize(FXC.MAX_CHUNKS)
	c_max.resize(FXC.MAX_CHUNKS)
	c_max.fill(1.0)
	c_size.resize(FXC.MAX_CHUNKS)
	c_bounced.resize(FXC.MAX_CHUNKS)


# c6 조각 상자 (한 변 1): 면마다 정점 색 = 밝기 (FXC.CHUNK_TONES — 윗면·옆 둘·밑) → 빛을 안 받아도 입체로 보임.
# 뒤집은 큰 상자 (OUTLINE 배, 검정) 를 겹쳐 먹 테로 — 삼각형 24, 그리기는 그대로 1
static func chunk_mesh() -> ArrayMesh:
	var T: Dictionary = FXC.CHUNK_TONES
	# [면 법선, 밝기]
	var faces := [
		[Vector3.UP, float(T.top)], [Vector3.DOWN, float(T.bottom)],
		[Vector3.RIGHT, float(T.side_a)], [Vector3.LEFT, float(T.side_a)],
		[Vector3.BACK, float(T.side_b)], [Vector3.FORWARD, float(T.side_b)],
	]
	var v := PackedVector3Array()
	var nrm := PackedVector3Array()
	var vc := PackedColorArray()
	for f in faces + faces.map(func(x): return [x[0], 0.0]):
		var hull: bool = f[1] == 0.0
		var n: Vector3 = f[0]
		var u := Vector3(n.y, n.z, n.x) # 면 위 두 축
		var w := n.cross(u)
		var c := Color(f[1], f[1], f[1], 1.0)
		var q := [(n - u - w) * 0.5, (n + u - w) * 0.5, (n + u + w) * 0.5, (n - u + w) * 0.5]
		# 고도 앞면 = 밖에서 볼 때 시계 방향: (b - a) × (c - a) 가 법선 반대쪽
		var tri := [0, 2, 1, 0, 3, 2] if ((q[1] - q[0]).cross(q[2] - q[0]).dot(n) > 0.0) != hull else [0, 1, 2, 0, 2, 3]
		for k in tri:
			v.append(q[k] * (OUTLINE if hull else 1.0))
			nrm.append(n)
			vc.append(c)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = nrm
	arr[Mesh.ARRAY_COLOR] = vc
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


# 납작한 고리 (튜토리얼 표시 world/tutorial_mark.gd 가 씀 — 고도 XY 면, +Z 를 봄 — three.js RingGeometry 와 같은 자리)
static func ring_mesh(inner: float, outer: float, seg: int) -> ArrayMesh:
	var v := PackedVector3Array()
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var i0 := Vector3(cos(a0), sin(a0), 0) * inner
		var o0 := Vector3(cos(a0), sin(a0), 0) * outer
		var i1 := Vector3(cos(a1), sin(a1), 0) * inner
		var o1 := Vector3(cos(a1), sin(a1), 0) * outer
		v.append_array([i0, o0, o1, i0, o1, i1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


# ---------- 도장 ----------
# 그림 하나: cell (FXC.CELLS 이름) 을 pos 에 size 칸으로 ms 동안. o: to 끝 크기 · delay ms · vel·grav·drag · rot·spin · mode FACE/ALONG/FLAT · wide 폭 비 · front · order · fade · pop
func stamp(cell: String, pos: Vector3, size: float, ms: float, tint: int = FXC.COL.yellow, o := {}) -> Stamp:
	var s := Stamp.new()
	s.uv = FXC.uv(cell)
	s.pos = pos
	s.s0 = size
	s.s1 = float(o.get("to", size))
	s.life = maxf(ms, 1.0) / 1000.0
	s.age = -float(o.get("delay", 0.0)) / 1000.0
	s.tint = Co.color(tint).srgb_to_linear()
	s.vel = o.get("vel", Vector3.ZERO)
	s.grav = float(o.get("grav", 0.0))
	s.drag = float(o.get("drag", 0.0))
	s.mode = int(o.get("mode", FACE))
	s.rot = float(o.get("rot", randf() * TAU if s.mode != ALONG else 0.0))
	s.spin = float(o.get("spin", 0.0))
	s.wide = float(o.get("wide", 0.3))
	s.front = float(o.get("front", 0.0))
	s.order = int(o.get("order", 1))
	s.fade = float(o.get("fade", FXC.FADE_FROM))
	s.pop = bool(o.get("pop", false))
	if live.size() >= FXC.MAX_STAMPS:
		live.pop_front()
	live.append(s)
	made += 1
	return s


# 별 자국: 찍히듯 나타나 ms 뒤 사라짐
func star(pos: Vector3, size: float, ms: float, tint: int = FXC.COL.paper, delay := 0.0) -> void:
	stamp("star_a" if randf() < 0.5 else "star_b", pos, size, ms, tint, {"pop": true, "front": FXC.HIT_FRONT, "order": 2, "fade": 0.8, "delay": delay})


# 쐐기 줄 n 개: dir (게임, ZERO = 사방) 쪽으로 퍼짐. 뾰족한 끝이 맞은 자리를 봄
func lines(pos: Vector3, dir: Vector3, n: int, len: float, ms: float, spread := 0.9, from := 0.35, delay := 0.0) -> void:
	var d := dir.normalized() if dir.length() > 1e-4 else Vector3.ZERO
	for i in n:
		var r := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-0.7, 1.0)).normalized()
		var v := (d + r * spread).normalized() if d != Vector3.ZERO else r
		var l := len * randf_range(0.6, 1.2)
		stamp("wedge", pos + v * (from + l * 0.5), l, ms * randf_range(0.8, 1.15), FXC.COL.paper, {"mode": ALONG, "vel": v * len / (ms / 1000.0) * 0.9, "drag": 6.0, "wide": randf_range(0.12, 0.2), "front": 0.2, "fade": 0.6, "delay": delay, "to": l * 0.7})


# 먼지 뭉치 n 개: 커지며 옆으로 퍼짐 (spread 칸/초), rise 로 오름
func puffs(pos: Vector3, n: int, size: float, ms: float, spread := 2.0, rise := 0.5, delay := 0.0, tint: int = FXC.COL.shade) -> void:
	for i in n:
		var a := TAU * (i + randf_range(-0.3, 0.3)) / maxf(1.0, n)
		var v := Vector3(cos(a), sin(a), 0.0) * spread * randf_range(0.6, 1.1)
		var s := size * randf_range(0.7, 1.15)
		stamp("puff_a" if i % 2 else "puff_b", pos + v * 0.06, s * 0.6, ms * randf_range(0.75, 1.15), tint, {"to": s, "vel": v + Vector3(0, 0, rise * randf_range(0.5, 1.3)), "drag": 5.0, "rot": randf_range(-0.4, 0.4), "order": 0, "fade": 0.5, "delay": delay})


# 튀는 납작 조각 (철망·종이·깃): 빙글 돌며 떨어짐
func bits(cell: String, pos: Vector3, dir, n: int, speed: float, size: float, tint: int, ms := 650.0) -> void:
	for i in n:
		var a := randf() * TAU
		var r := randf_range(0.4, 1.0)
		var dx: float = float(dir.x) * speed * 0.7 if dir != null else 0.0
		var dy: float = float(dir.y) * speed * 0.7 if dir != null else 0.0
		stamp(cell, pos + Vector3(randf_range(-0.2, 0.2), randf_range(-0.2, 0.2), randf_range(-0.2, 0.3)), size * randf_range(0.7, 1.2), ms * randf_range(0.8, 1.2), tint, {"vel": Vector3(dx + cos(a) * r * speed * 0.5, dy + sin(a) * r * speed * 0.5, 2.0 + randf() * speed * 0.6), "grav": GRAVITY, "spin": randf_range(-9, 9), "fade": 0.75})


# 바닥 충격 고리 (손으로 그은 붓 자국): r 칸까지 퍼짐
func shock(pos: Vector3, r: float, ms: float, tint: int = FXC.COL.paper) -> void:
	stamp("ring", pos + Vector3(0, 0, 0.06), r * 0.7, ms, tint, {"to": r * 2.2, "mode": FLAT, "order": 0, "fade": 0.6})


# ---------- 옛 이름 (모양만 만화 그림) ----------
# 파편: 색 조각 몇 개만 (예전의 절반 이하)
func burst(pos: Vector3, dir, color: int, count := int(C.FX_PARTICLES), speed := 5.0, size := 0.1, life := 0.45) -> void:
	bits("chip", pos, dir, mini(5, FXC.count(count * 0.35, lv)), speed, size * 1.7, color, life * 1000.0)


func ring(pos: Vector3, color := 0xffffff, grow := 2.2, life := 0.28, horizontal := false) -> void:
	stamp("ring", pos, 0.4, life * 1000.0, color, {"to": grow * 2.0, "mode": FLAT if horizontal else FACE, "order": 0, "fade": 0.5})


func glow(pos: Vector3, color: int, size: float, ms: float, _a := 1.0, kind := ROUND, o := {}) -> void:
	if ms <= 0.0 or size <= 0.0:
		return
	if kind == SHOCK:
		stamp("ring", pos, size, ms, color, {"to": size * float(o.get("grow", 1.0)), "mode": FLAT if o.get("flat", false) else FACE, "order": 0})
	elif kind == STREAK:
		stamp("wedge", pos, size, ms, color, {"mode": ALONG, "vel": o.get("vel", Vector3.ZERO), "wide": 0.14})
	else:
		star(pos, size, ms, color)


func sparks(pos: Vector3, dir: Vector3, _color: int, n: int, _speed: float, len: float, ms: float, spread := 0.7) -> void:
	lines(pos, dir, mini(n, 8), len, ms, spread)


func smoke(pos: Vector3, _color: int, n: int, size: float, ms: float, rise := 0.6, spread := 0.6, _a := 0.75) -> void:
	puffs(pos, mini(n, 5), size, minf(ms, 700.0), spread * 2.0, rise)


# 돌·흙 조각 n 개: dir ({x,y} 또는 null) 쪽으로 튀어 한 번 튀고 멈춘 뒤 작아짐
func chunks(pos: Vector3, dir, color: int, n: int, speed: float, size: float, life := 1.1) -> void:
	var col := Co.color(color)
	for i in n:
		var k := ci % FXC.MAX_CHUNKS
		ci += 1
		var a := randf() * TAU
		var r := 0.4 + randf() * 0.6
		var dx: float = float(dir.x) * speed * 0.6 if dir != null else 0.0
		var dy: float = float(dir.y) * speed * 0.6 if dir != null else 0.0
		c_pos[k] = pos + Vector3(randf_range(-0.2, 0.2), randf_range(-0.2, 0.2), randf_range(0.0, 0.2))
		c_vel[k] = Vector3(cos(a) * r * speed * 0.55 + dx, sin(a) * r * speed * 0.55 + dy, 2.0 + randf() * speed * 0.7)
		c_rot[k] = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
		c_spin[k] = Vector3(randf_range(-12, 12), randf_range(-12, 12), randf_range(-8, 8))
		var l := life * (0.7 + randf() * 0.5)
		c_life[k] = l
		c_max[k] = l
		c_size[k] = size * (0.6 + randf() * 0.8)
		c_bounced[k] = 0
		c_color[k] = col
	_new_chunks = true


# 폭발 (숨긴 캐릭터 폭탄·포탄·건축가 블록): 별 + 줄 + 먼지 + 조각. k = 크기 (FXC.BOOM_K)
func explode(pos: Vector3, k := 1.0, dir = null, _ground_z = null, with_chunks := true) -> void:
	var B := FXC.BOOM
	star(pos, B.star[0] * k, B.star[1], FXC.COL.orange)
	lines(pos, Vector3.ZERO, FXC.count(B.lines[0], lv), B.lines[1] * k, B.lines[2], 1.0, 0.5 * k)
	puffs(pos, FXC.count(B.puffs[0], lv), B.puffs[1] * k, 600.0, 3.0 * k, 0.8, 60.0)
	if with_chunks:
		chunks(pos, dir, 0x6a5e52, FXC.count(B.chunks[0] * k, lv), B.chunks[1], B.chunks[2])


# 땅 충격 (내려찍기·착지): 붓 고리 + 먼지 + 돌 조각
func quake(pos: Vector3, r: float, _ring_color := -1, _dust := -1) -> void:
	var Q := FXC.QUAKE
	shock(pos, r * Q.ring[0] * 0.5, Q.ring[1])
	var n := FXC.count(Q.puffs[0], lv)
	for i in n:
		var a := TAU * i / n + randf() * 0.4
		puffs(pos + Vector3(cos(a) * r * 0.7, sin(a) * r * 0.7, 0.12), 1, Q.puffs[1], 520.0, 1.0, 0.6)
	chunks(pos + Vector3(0, 0, 0.1), null, FXC.COL.dust, FXC.count(Q.chunks[0], lv), Q.chunks[1], Q.chunks[2])


# ---------- 타격 ----------
# 맞은 자리 그림 (grade = FXC.HIT 이름, dir = 밀린 쪽 {x,y} 또는 null). 글자·집중선·화면은 fx.gd
func impact(pos: Vector3, dir, grade: String) -> void:
	var H: Dictionary = FXC.HIT[grade]
	var at := pos
	var d3 := Vector3.ZERO
	if dir != null:
		at -= Vector3(float(dir.x), float(dir.y), 0.0) * FXC.HIT_PUSH
		d3 = Vector3(float(dir.x), float(dir.y), 0.25)
	if H.star[0] > 0.0:
		star(at, H.star[0], H.star[1])
	lines(at, d3 if grade == "jab" else Vector3.ZERO, FXC.count(H.lines[0], lv), H.lines[1], H.lines[2], 0.6 if grade == "jab" else 1.0, 0.3 if grade == "jab" else 0.75)


# ---------- 화면 (흔들림·반동) ----------
func shake(amp: float, ms := C.FX_SHAKE_MS) -> void:
	FM.shake_take(sh, now_ms(), amp * FXC.reduced_k("shake", reduced), ms)


# 카메라에 더할 흔들림 (게임 좌표, 없으면 ZERO)
func shake_offset() -> Vector3:
	var a := FM.shake_amp(sh, now_ms())
	if a <= 0.0:
		return Vector3.ZERO
	return Vector3(randf_range(-1, 1) * a, randf_range(-1, 1) * a, randf_range(-1, 1) * a * 0.6)


# 카메라 반동 (도): 지금 남은 것보다 세면 바꿈
func cam_kick(pitch: float, yaw: float, roll: float, fov := 0.0, ms: float = FXC.KICK.ms) -> void:
	var m := FXC.reduced_k("kick", reduced)
	var fm := FXC.reduced_k("fov", reduced)
	var cur := kick_now()
	var amp := absf(pitch) + absf(yaw) + absf(roll) + fov * 40.0
	if amp * m <= absf(cur.x) + absf(cur.y) + absf(cur.z) + cur.w * 40.0 or (amp * m <= 0.0 and fov * fm <= 0.0):
		return
	kick = {"t0": now_ms(), "ms": ms, "pitch": pitch * m, "yaw": yaw * m, "roll": roll * m, "fov": fov * fm}


# 지금 반동 (pitch, yaw, roll 도, 시야 조임 0~1)
func kick_now(now := now_ms()) -> Vector4:
	var k := FXC.kick_k(now - float(kick.t0), float(kick.ms))
	return Vector4(kick.pitch * k, kick.yaw * k, kick.roll * k, kick.fov * k)


# 1인칭 팔 반동 (카메라 좌표: 오른쪽 +x, 위 +y, 뒤 +z)
func vm_kick(off: Vector3, ms: float = FXC.VM_KICK_MS) -> void:
	vm = {"t0": now_ms(), "ms": ms, "off": off * (0.5 if reduced else 1.0)}


func vm_offset(now := now_ms()) -> Vector3:
	return vm.off * FXC.kick_k(now - float(vm.t0), float(vm.ms))


func hit_squash(id) -> void:
	squash_t[int(id)] = now_ms()


# 0~ 찌그러짐 정도 (0 = 평상시) — 몸 (G2) 이 읽음
func squash_amount(id) -> float:
	return _timer(squash_t, id, FM.squash)


func start_punch(id) -> void:
	punch_t[int(id)] = now_ms()


# 0~1 팔 뻗은 정도 — 몸 (G2) 이 읽음
func punch_amount(id) -> float:
	return _timer(punch_t, id, FM.punch)


func _timer(d: Dictionary, id, f: Callable) -> float:
	if id == null or not d.has(int(id)):
		return 0.0
	var v: float = f.call(now_ms() - d[int(id)])
	if v < 0.0:
		d.erase(int(id))
		return 0.0
	return v


# 지금 떠 있는 그림 수 (비용 확인용)
func stats() -> Dictionary:
	return {"stamps": mm.visible_instance_count, "chunks": chunk_mm.visible_instance_count, "draws": int(mmi.visible) + int(chunk_mmi.visible)}


func clear() -> void:
	live.clear()
	c_life.fill(0.0)
	mm.visible_instance_count = 0
	mmi.visible = false
	chunk_mm.visible_instance_count = 0
	chunk_mmi.visible = false


func update(dt: float, camera: Camera3D) -> void:
	cam = camera
	_cap_on = cam != null and cam.is_inside_tree()
	var cb := cam.global_basis.orthonormalized() if _cap_on else Basis()
	if _cap_on:
		_cam_pos = cam.global_position
		_cam_fwd = -cb.z
		_cam_fov = cam.fov
	if not live.is_empty() or mm.visible_instance_count > 0:
		_update_stamps(dt, cb)
	if chunk_mm.visible_instance_count > 0 or _new_chunks:
		_update_chunks(dt)
	_new_chunks = false


# c6: 카메라를 보는 효과의 지름 (칸) 을 화면 높이 × FXC.SCREEN_CAP 까지만 (at = 고도 좌표 자리). 바닥에 눕힌 것 (flat)·카메라가 없을 때 (테스트) 는 그대로
func _capped(size: float, at: Vector3, flat := false) -> float:
	if flat or not _cap_on:
		return size
	return FM.cap_size(size, (at - _cam_pos).dot(_cam_fwd), _cam_fov, FXC.SCREEN_CAP)


func _update_stamps(dt: float, cb: Basis) -> void:
	for i in range(live.size() - 1, -1, -1):
		var s := live[i]
		s.age += dt
		if s.age >= s.life:
			live.remove_at(i)
	var n := 0
	var flat := Basis(Vector3.RIGHT, -PI / 2)
	for order in 3: # 먼지 → 줄·조각 → 별 (한 MultiMesh 안에서는 넣은 차례대로 덮음)
		for s in live:
			if s.order != order or s.age < 0.0:
				continue
			if s.age > 0.0 and dt > 0.0:
				var h := minf(dt, s.age)
				s.vel.z -= s.grav * h
				if s.drag > 0.0:
					s.vel *= exp(-s.drag * h)
				s.pos += s.vel * h
				s.rot += s.spin * h
			var t := s.age / s.life
			var k := lerpf(s.s0, s.s1, 1.0 - (1.0 - t) * (1.0 - t))
			if s.pop:
				k *= 1.0 + 0.22 * exp(-s.age / 0.025) # 찍히는 순간만 크게
			var gp := Co.gpos(s.pos)
			var tr: Transform3D
			if s.mode == ALONG:
				var gv := Co.gpos(s.vel)
				var along := gv - cb.z * gv.dot(cb.z)
				along = along.normalized() if along.length() > 1e-4 else cb.x
				tr = Transform3D(Basis(along * k, cb.z.cross(along) * k * s.wide, cb.z), gp + cb.z * s.front)
			elif s.mode == FLAT:
				tr = Transform3D((flat * Basis(Vector3.BACK, s.rot)).scaled_local(Vector3(k, k, k)), gp)
			else:
				gp += cb.z * s.front
				k = _capped(k, gp)
				tr = Transform3D((cb * Basis(Vector3.BACK, s.rot)).scaled_local(Vector3(k, k, k)), gp)
			mm.set_instance_transform(n, tr)
			mm.set_instance_custom_data(n, Color(s.uv.x, s.uv.y, s.uv.z, 0.0))
			mm.set_instance_color(n, Color(s.tint.r, s.tint.g, s.tint.b, 1.0 - clampf((t - s.fade) / (1.0 - s.fade), 0.0, 1.0)))
			n += 1
	mm.visible_instance_count = n
	mmi.visible = n > 0


func _update_chunks(dt: float) -> void:
	var n := 0
	for k in FXC.MAX_CHUNKS:
		if c_life[k] <= 0.0:
			continue
		c_life[k] -= dt
		if c_life[k] <= 0.0:
			continue
		var v := c_vel[k]
		var p := c_pos[k]
		v.z -= GRAVITY * dt
		var nz := p.z + v.z * dt
		if v.z < 0.0 and solid.call(p.x, p.y, nz - 0.03):
			if not c_bounced[k]:
				v = Vector3(v.x * 0.45, v.y * 0.45, -v.z * 0.3)
				c_bounced[k] = 1
				c_spin[k] *= 0.4
			else:
				v = Vector3(v.x * 0.2, v.y * 0.2, 0.0)
				c_spin[k] = Vector3.ZERO
		else:
			p.z = nz
		p.x += v.x * dt
		p.y += v.y * dt
		c_vel[k] = v
		c_pos[k] = p
		c_rot[k] += c_spin[k] * dt
		var fade := minf(1.0, c_life[k] / (c_max[k] * 0.3)) # 끝 30% 에 작아짐
		var r := c_rot[k]
		chunk_mm.set_instance_transform(n, Transform3D(Basis.from_euler(r).scaled_local(Vector3.ONE * c_size[k] * fade), Co.gpos(p)))
		chunk_mm.set_instance_color(n, c_color[k])
		n += 1
	chunk_mm.visible_instance_count = n
	chunk_mmi.visible = n > 0
