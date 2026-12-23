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


# 멀어도 몸 먹선은 안 뗌 (2px 까지만 가늘어짐 — 셰이더 ink_min)
func test_ink_far() -> void:
	for ch in CK.CHARS:
		var b = make(ch)
		b.set_outline_far(true)
		var m: ShaderMaterial = b.batch.mi.material_override
		check(m.next_pass != null and not b.outline_far(), "%s 멀어도 먹선" % ch)
		check(float(m.next_pass.get_shader_parameter("ink_min")) >= PR.INK_MIN.person, "%s 최소 굵기" % ch)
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
	for ch in ["builder", "hook"]: # 옛 몸도 메뉴 뒤 먹 실루엣으로
		var b = make(ch)
		check(not b.cast, "%s 옛 몸" % ch)
		b.silhouette(true)
		for i in 3:
			b.pose({"id": 3, "alive": true, "x": 0.0, "y": 0.0, "z": 0.0, "yaw": 0.0}, i * 16.0)
		for mi in b.find_children("*", "MeshInstance3D", true, false):
			if mi.layers != 0 and mi.is_visible() and mi.mesh != null:
				check(mi.material_override == b._sil_mat, "%s 먹 (%s)" % [ch, mi.name])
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
		for i in 2: # 쉬는 두 손은 카메라 앞, 화면 아래쪽 안 (카메라 앞 = −z)
			var t: Transform3D = Transform3D.IDENTITY
			var n: Node3D = vm.twin.hands[i]
			while n != vm.anchor:
				t = n.transform * t
				n = n.get_parent()
			var h: Vector3 = vm.anchor.transform * t.origin
			var v := tan(deg_to_rad(vm.cam.fov * 0.5)) * -h.z
			check(h.z < -0.1 and h.y < 0.0 and h.y > -v * 1.1 and absf(h.x) < v * 16.0 / 9.0, "%s 손 %d 화면 안 %s" % [ch, i, h])
		if ch == "ninja":
			CM.mix(b.cq, CM.move(ch, "앞차기").S, 1.0)
			b.cur_act = {"move": "앞차기", "phase": "strike"}
			vm._follow(1.0 / 60.0)
			check(vm._legs[0][0].layers == 1 and vm._legs[1][0].layers == 0, "차는 다리만")
		vm.free()
		b.free()


const Props := preload("res://chars/card_props.gd")


# 카드 12장 × 1·2단: 저마다 몸이 바뀌고 (소품 또는 배율), 소품은 메시 하나, 다섯 장을 다 달아도 삼각형 5000 이하
func test_cards() -> void:
	check(Props.IDS.size() == 12, "카드 12장")
	for ch in CK.CHARS:
		var b = make(ch)
		var bare: int = tris(b)[0]
		var cost := []
		for id in Props.IDS:
			var most := 0
			for lv in [1, 2]:
				b.set_cards([[id, lv, -1]])
				var t := tris(b)
				check(t[1] <= 2, "%s %s 메시 %d" % [ch, id, t[1]])
				check(t[0] > bare or b.cshape.body < 1.0, "%s %s %d단 보이는 변화" % [ch, id, lv])
				most = maxi(most, t[0] - bare)
			cost.append([most, id])
		cost.sort_custom(func(x, y): return x[0] > y[0])
		var five := cost.slice(0, 5).map(func(c): return [c[1], 2, 1]) # 가장 무거운 다섯 장
		b.set_cards(five)
		b.set_balloons(3)
		var t := tris(b)
		check(t[0] <= TRI_CARDS_MAX, "%s 카드 다섯 장 + 풍선 삼각형 %d (%s)" % [ch, t[0], str(cost.slice(0, 5))])
		check(t[1] <= 3, "%s 카드 다섯 장 메시 %d" % [ch, t[1]])
		b.set_cards([])
		b.set_balloons(0)
		check(tris(b) == [bare, 1] and b.cshape.fist == 1.0, "%s 카드를 떼면 맨몸" % ch)
		b.free()


# 풍선이 붙고 터질 때·오리와 냄비를 쓸 때 (맞는 순간·떨어지는 순간): 새 메시·재질·노드 없이 보이는 것만 바뀜
func test_hits_make_nothing_new() -> void:
	for ch in CK.CHARS:
		var b = make(ch)
		var p := {"id": 3, "alive": true, "x": 0.0, "y": 0.0, "z": 0.0, "yaw": 0.0, "cards": [["duck", 2, 2], ["pot", 2, 2], ["fist", 1, -1]], "bal": 0}
		b.pose(p, 0.0)
		var ids := func() -> Array:
			var o := []
			for n in b.find_children("*", "", true, false):
				o.append(n.get_instance_id())
				if n is MeshInstance3D and n.mesh != null:
					o.append_array([n.mesh.get_rid(), n.material_override.get_rid() if n.material_override != null else null])
			return o
		var was: Array = ids.call()
		var bare: Array = tris(b)
		var seen := []
		for s in [[1, 2, 2], [2, 2, 1], [3, 1, 1], [0, 0, 0], [5, 0, 0]]:
			p.bal = s[0]
			p.cards = [["duck", 2, s[1]], ["pot", 2, s[2]], ["fist", 1, -1]]
			b.pose(p, 16.0)
			var tags := {}
			for e in b.cprops:
				check(e.node.visible, "보이는 것만 cprops 에")
				tags[e.tag] = tags.get(e.tag, 0) + 1
			seen.append([range(3).filter(func(i): return tags.has("bal%d" % i)).size(), tags.get("duck", 0), tags.get("pot", 0)])
			check(b.cbal_batch.mi.visible == (s[0] > 0) and b.drawn.filter(func(dr): return dr.mi == b.cbal_batch.mi).size() == mini(1, s[0]), "%s 풍선 %d: 그리는 목록" % [ch, s[0]])
		check(seen == [[1, 3, 1], [2, 3, 1], [3, 2, 1], [0, 1, 1], [3, 1, 1]], "%s 풍선·오리 조각 (몸 + 마개)·냄비 %s" % [ch, seen])
		check(ids.call() == was, "%s 새로 만든 것 없음" % ch)
		p.bal = 0
		b.pose(p, 32.0)
		check(tris(b)[1] == bare[1], "%s 풍선이 다 터지면 메시 수 그대로" % ch)
		p.cards = [["duck", 1, 1]]
		b.pose(p, 48.0)
		check(b.cprops.size() == 2 and b.cparts.size() == 3, "%s 카드가 바뀌면 다시 지음 (%d/%d)" % [ch, b.cprops.size(), b.cparts.size()])
		b.free()


func test_card_shapes() -> void:
	check(Props.shape(Props.levels([["fist", 1, -1]])).fist == 1.8 and Props.shape(Props.levels([["fist", 2, -1]])).fist == 2.4, "왕주먹 1.8·2.4배")
	var s := Props.shape(Props.levels([["bean", 1, -1]]))
	check(s.body == 0.62 and absf(s.body * s.head - 0.85) < 1e-5 and Props.shape(Props.levels([["bean", 2, -1]])).body == 0.5, "콩알탄 몸 0.62·0.5 · 머리 0.85")
	check(Props.levels([["nope", 1, 0], ["duck", 3, 1]]) == {"duck": [2, 1]}, "모르는 카드는 버리고 단은 2까지")
	# 스냅샷에 온 카드가 pose 로 바로 붙음 + 가면은 때린 사람 색
	var b = make("ninja")
	b.pose({"id": 3, "alive": true, "x": 0.0, "y": 0.0, "z": 0.0, "yaw": 0.0, "cards": [["swap", 1, -1], ["duck", 1, 0]], "bal": 2}, 0.0)
	b.pose({"id": 3, "alive": true, "x": 0.0, "y": 0.0, "z": 0.0, "yaw": 0.0, "cards": [["swap", 1, -1], ["duck", 1, 0]], "bal": 2}, 16.0)
	check(b.clv.has("duck") and b.cbal == 2 and b.cprops.size() == 4, "스냅샷 카드·풍선 (%d)" % b.cprops.size())
	b.card_mask(Color.GREEN)
	check(b.cprop_batch.mi.material_override.get_shader_parameter("skin_tint") == Color.GREEN and not b.cn.eyes[0].visible, "가면 색·자기 눈 가림")
	b.free()
