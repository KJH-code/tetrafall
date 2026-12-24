# K1 꾸미기: 모자 10개가 몸 메시에 구워짐 (그리기 수 그대로) · 냄비·왕관이 덮음 · 출렁임 · 받기 규칙 · 저장 · 꾸미기 화면이 보내는 것. 사진 견본은 README '꾸미기'
extends RefCounted

const Body := preload("res://chars/body.gd")
const Cast := preload("res://chars/cast.gd")
const CK := preload("res://chars/cast_config.gd")
const Hats := preload("res://chars/hats.gd")

const HAT_TRIS := 1100 # 모자 하나의 삼각형 (8명이 다 써도 1만 아래)
const NO_ID := 1000000

var errors: Array = []


func check(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


static func make(look: String):
	var b = Body.new()
	b.build(look, Color(0.2, 0.4, 0.9))
	return b


static func drawn_meshes(b) -> Array: # [메시 수, 삼각형]
	var o := [0, 0]
	for mi in b.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh != null and mi.layers != 0 and mi.visible:
			o[0] += 1
			o[1] += mi.mesh.get_faces().size() / 3
	return o


# i 번째 프레임 (16 ms) 자세. more = 가짜 스냅샷에 더할 칸
static func step(b, i: int, more := {}) -> void:
	var p := {"id": NO_ID, "alive": true, "x": 0.0, "y": 0.0, "z": 0.0, "yaw": 0.0, "noIdle": true}
	p.merge(more, true)
	b.pose(p, i * 16.0)


func test_every_hat_is_baked_into_the_body_mesh() -> void:
	check(Hats.HATS.size() == 10 and Hats.POSES.size() == 4, "모자 10 · 자세 4")
	for ch in CK.CHARS:
		var bare = make(ch)
		var n: Array = drawn_meshes(bare)
		check(bare.chat.is_empty() and not bare.refs.has("hat"), "%s 맨머리" % ch)
		bare.free()
		for id in Hats.HATS:
			var b = make(ch + "+" + id)
			var m: Array = drawn_meshes(b)
			check(b.cast and b.char_id == ch and b.hat_id == id, "%s %s 이름 나누기" % [ch, id])
			check(m[0] == n[0], "%s %s 그리는 메시 %d (맨머리 %d)" % [ch, id, m[0], n[0]])
			check(m[1] > n[1] + 60 and m[1] <= n[1] + HAT_TRIS, "%s %s 삼각형 +%d" % [ch, id, m[1] - n[1]])
			b.free()
	check(Cast.table("tank").nodes.size() < Cast.table("tank", "cone").nodes.size() and not Cast.table("tank").refs.has("hat"), "맨몸 표는 안 바뀜")


# 모자마다 실루엣이 머리 위·옆으로 크게 나옴, 머리에서 안 뜸 (얹힌 자리에 닿음)
func test_hats_stick_out_and_sit_on_the_head() -> void:
	for ch in CK.CHARS:
		var S: Dictionary = Hats.SEAT[ch]
		for id in Hats.HATS:
			var box := AABB()
			for e in Hats.parts_of(id, S):
				var a: AABB = Transform3D(Basis(), e.p) * e.kit.mesh().get_aabb()
				box = a if box.size == Vector3.ZERO else box.merge(a)
			check(box.position.z < S.rise + 0.01, "%s %s 머리에 닿음 %.2f" % [ch, id, box.position.z])
			check(box.end.z > S.rise + 0.09 and (box.end.z > S.rise + 0.28 or box.size.y > 0.8), "%s %s 멀리서 보임 (위 %.2f 폭 %.2f)" % [ch, id, box.end.z, box.size.y])


func test_unknown_hats_fall_back_to_bare() -> void:
	check(Hats.look("ninja", "cone") == "ninja+cone", "모양 이름")
	for bad in [null, "", "crown", "nope", 3, ["cone"]]:
		check(Hats.look("ninja", bad) == "ninja", "모르는 모자 %s" % str(bad))
	check(Hats.look("dummy", "cone") == "dummy", "새 몸이 아니면 캐릭터만")
	check(preload("res://world/bodies.gd").look_of({"char": "hook", "hat": "bowl"}) == "hook+bowl" and preload("res://world/bodies.gd").look_of({"char": "hook"}) == "hook", "판 몸 모양 이름")


# 냄비 카드는 모자를 덮고, 왕관은 모자 대신 (메시 하나, 외곽선·그림자 그리기 없음)
func test_pot_and_crown_cover_the_hat() -> void:
	for ch in CK.CHARS:
		var b = make(ch + "+bowl")
		step(b, 0)
		check(b.chat.root.visible, "%s 모자 보임" % ch)
		var plain: int = drawn_meshes(b)[0]
		b.set_crown(true)
		check(not b.chat.root.visible and b.ccrown.visible, "%s 왕관이 모자 대신" % ch)
		check(drawn_meshes(b)[0] == plain + 1, "%s 왕관은 메시 하나" % ch)
		check(b.ccrown.material_override.next_pass == null and b.ccrown.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "%s 왕관 그리기 한 번" % ch)
		var low: float = b.ccrown.position.z
		b.set_cards([["pot", 1, 1]])
		check(b.ccrown.position.z > low + 0.1, "%s 냄비 위 왕관" % ch)
		b.set_crown(false)
		check(not b.chat.root.visible and not b.ccrown.visible, "%s 냄비가 모자를 덮음" % ch)
		check(b.hat_top() == 0.0, "이름표 높이 그대로")
		b.set_cards([])
		check(b.chat.root.visible and b.hat_top() > 0.0, "%s 냄비를 벗으면 다시" % ch)
		b.free()


# 용수철은 뛰면 눌리고 떨어지면 늘어남, 바나나 껍질은 떨어지면 뒤집힘
func test_hats_wobble() -> void:
	var b = make("ninja+stomp")
	for i in 30:
		step(b, i)
	var coil: Node3D = b.chat.parts[1].n
	var top: Node3D = b.chat.parts[2].n
	check(absf(coil.scale.z - 1.0) < 0.12, "서 있으면 제 길이 %.2f" % coil.scale.z)
	var most := 0.0
	var least := 9.0
	var rest: float = top.position.z
	var high := 0.0
	var z := 0.0
	var v := 9.0
	for i in 50:
		z = maxf(0.0, z + v * 0.016)
		v -= 24.0 * 0.016
		step(b, 30 + i, {"z": z})
		most = maxf(most, coil.scale.z)
		least = minf(least, coil.scale.z)
		high = maxf(high, top.position.z)
	check(least < 0.85 and most > 1.25, "용수철 %.2f ~ %.2f" % [least, most])
	check(high > rest + 0.05, "끝도 같이 올라감")
	b.free()
	b = make("tank+selfie")
	step(b, 0)
	var flap: Node3D = b.chat.parts[0].n
	check(flap.scale.z > 0.9, "늘어진 껍질")
	for i in 40:
		step(b, 1 + i, {"z": 20.0 - i * 0.18})
	check(flap.scale.z < -0.3, "떨어지면 뒤집힘 %.2f" % flap.scale.z)
	b.free()
