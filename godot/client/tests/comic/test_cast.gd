# B1 닌자·탱크 새 몸: 관절·카드 자리 · 삼각형·메시 수 · 플레이어 색 · 먹 실루엣 · 표정 · 1인칭 팔. 사진은 tools/cast_sheet.gd
extends RefCounted

const Body := preload("res://chars/body.gd")
const Cast := preload("res://chars/cast.gd")
const CK := preload("res://chars/cast_config.gd")
const CM := preload("res://chars/cast_moves.gd")
const Face := preload("res://chars/face.gd")
const PR := preload("res://core/print_config.gd")
const VM := preload("res://chars/viewmodel.gd")

const TRI_MAX := 2500
const TRI_CARDS_MAX := 5000

var errors: Array = []


func check(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


static func make(ch: String, col := Color(0.2, 0.4, 0.9)):
	var b = Body.new()
	b.build(ch, col)
	return b


static func tris(b) -> Array: # [삼각형, 그리는 메시 수]
	var n := 0
	var m := 0
	for mi in b.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh != null and mi.layers != 0 and mi.visible:
			m += 1
			n += mi.mesh.get_faces().size() / 3
	return [n, m]


func test_refs() -> void:
	for ch in CK.CHARS:
		var b = make(ch)
		check(b.cast, "%s 새 몸" % ch)
		for k in ["hips", "waist", "neck", "rig"]:
			check(b.get(k) is Node3D, "%s %s" % [ch, k])
		for k in ["shoulders", "elbows", "hands", "thighs", "knees", "feet"]:
			check(b.get(k).size() == 2 and b.get(k)[0] is Node3D and b.get(k)[1] is Node3D, "%s %s 둘" % [ch, k])
		for k in ["head", "face", "chest", "back", "waist", "butt", "hand_R", "foot_R", "foot_L"]:
			check(b.refs.card.has(k) and b._n(b.refs.card[k]) is Node3D, "%s 카드 자리 %s" % [ch, k])
		for k in Face.EXPR.keys():
			b.face(k)
			check(b.cface == k, "%s 표정 %s" % [ch, k])
		b.free()
	check(Face.EXPR.keys().size() == 6, "표정 6개")
	check(not Cast.has("builder") and not Cast.has("hook"), "건축가·갈고리는 옛 몸")


func test_budget() -> void:
	for ch in CK.CHARS:
		var b = make(ch)
		var t := tris(b)
		check(t[0] > 400 and t[0] <= TRI_MAX, "%s 삼각형 %d" % [ch, t[0]])
		check(t[1] == 1, "%s 그리는 메시 %d" % [ch, t[1]])
		b.free()


# 색은 재질에만 (메시는 색이 달라도 같은 것), 먹선은 만들 때부터 사람 굵기
func test_player_color() -> void:
	for ch in CK.CHARS:
		var a = make(ch, Color.RED)
		var b = make(ch, Color.GREEN)
		check(a.batch.mi.mesh == b.batch.mi.mesh, "%s 메시를 나눠 씀" % ch)
		check(a.batch.mi.material_override.get_shader_parameter("skin_tint") == Color.RED and b.batch.mi.material_override.get_shader_parameter("skin_tint") == Color.GREEN, "%s 플레이어 색" % ch)
		check(absf(float((a.batch.mi.material_override as ShaderMaterial).next_pass.get_shader_parameter("ink_px")) - PR.INK_PX.person) < 1e-4, "%s 먹선 사람 굵기" % ch)
		var arr: Array = a.batch.mi.mesh.surface_get_arrays(0)
		var pl := 0
		for uv in arr[Mesh.ARRAY_TEX_UV2]:
			pl += 1 if uv.x > 0.5 else 0
		check(pl > 100, "%s 플레이어 색 정점 %d" % [ch, pl])
		a.free()
		b.free()


func test_silhouette() -> void:
	for ch in CK.CHARS:
		var b = make(ch)
		var m0 = b.batch.mi.material_override
		b.silhouette(true)
		check(b.batch.mi.material_override != m0, "%s 먹 재질" % ch)
		b.pose({"id": 3, "alive": true, "x": 0.0, "y": 0.0, "z": 0.0, "yaw": 0.0}, 0.0)
		check(b.batch.mi.material_override == b._sil_mat, "%s 그리는 동안에도 먹" % ch)
		b.silhouette(false)
		check(b.batch.mi.material_override == m0, "%s 되돌림" % ch)
		b.free()


# 1인칭: 팔 (탱크는 방패도) 만 그리고, 차기 타격에선 그 다리도
func test_viewmodel() -> void:
	for ch in CK.CHARS:
		var vm = VM.new()
		vm._ready()
		var b = make(ch)
		vm._sync(b)
		vm._follow(1.0 / 60.0)
		var arms := 0
		for mi in vm.twin.find_children("*", "MeshInstance3D", true, false):
			var up: bool = vm.twin.shoulders[0].is_ancestor_of(mi) or vm.twin.shoulders[1].is_ancestor_of(mi)
			check(up == (mi.layers != 0), "%s 팔만 (%s)" % [ch, mi.name])
			arms += 1 if up else 0
		check(arms >= 6, "%s 팔 조각 %d" % [ch, arms])
		check(is_finite(vm.anchor.position.x) and vm.anchor.position.z < 0.0, "%s 자리 %s" % [ch, vm.anchor.position])
		if ch == "ninja":
			CM.mix(b.cq, CM.move(ch, "앞차기").S, 1.0)
			b.cur_act = {"move": "앞차기", "phase": "strike"}
			vm._follow(1.0 / 60.0)
			check(vm._legs[0][0].layers == 1 and vm._legs[1][0].layers == 0, "차는 다리만")
		vm.free()
		b.free()
