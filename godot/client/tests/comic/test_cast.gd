# B1 네 캐릭터 새 몸 (닌자·탱크·건축가·갈고리): 관절·카드 자리 · 삼각형·메시 수 · 플레이어 색 · 먹 실루엣 · 표정 · 1인칭 팔. 사진은 tools/cast_sheet.gd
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
	check(Face.EXPR.keys().size() == 7, "표정 7개 (B2 하품)")
	check(CK.CHARS == ["ninja", "tank", "builder", "hook"], "새 몸 넷 %s" % str(CK.CHARS))


# 옛 건축가·갈고리 외부 모델·구운 몸이 만화 화면에 안 나옴: 외부·구운 몸을 켜도 새 몸이 먼저
func test_no_old_bodies() -> void:
	var keep := [Body.use_ext, Body.use_glb]
	Body.use_ext = true
	Body.use_glb = true
	for ch in CK.CHARS:
		var b = make(ch)
		check(b.cast and not b.baked and b.ext == null and not b.ext_pending(), "%s 새 몸만" % ch)
		b.free()
	Body.use_ext = keep[0]
	Body.use_glb = keep[1]


# 실루엣 규칙 (design-2.md 두 몸): 건축가 = 넓은 어깨·짧은 다리·넓고 납작한 머리, 갈고리 = 좁은 어깨·퍼진 가운
func test_proportions() -> void:
	var N: Dictionary = CK.SHAPE.ninja
	var B: Dictionary = CK.SHAPE.builder
	var H: Dictionary = CK.SHAPE.hook
	check(absf(B.shoulderY / N.shoulderY - 1.35) < 0.02, "건축가 어깨 %.2f배" % (B.shoulderY / N.shoulderY))
	check(absf(H.shoulderY / N.shoulderY - 0.95) < 0.02, "갈고리 어깨 %.2f배" % (H.shoulderY / N.shoulderY))
	check(B.headR[1] > N.headR[1] and B.headR[2] < N.headR[2], "건축가 머리는 넓고 납작")
	var tall := {}
	for ch in CK.CHARS:
		var b = make(ch)
		var box := AABB()
		for i in b.nodes.size():
			if b.nodes[i] is MeshInstance3D and (b.neck as Node3D).is_ancestor_of(b.nodes[i]) and b.nodes[i].visible:
				var a: AABB = up(b, b.nodes[i]) * b.nodes[i].mesh.get_aabb()
				box = a if box.size == Vector3.ZERO else box.merge(a)
		tall[ch] = box.end.y
		var hat: Vector3 = up(b, b.neck) * (b.refs.hat_at as Vector3)
		check(b.refs.hat_at is Vector3 and hat.y > box.end.y - 0.16 and hat.y < box.end.y + 0.02, "%s 모자 자리 = 머리 꼭대기 (%.2f / %.2f)" % [ch, hat.y, box.end.y])
		b.free()
	var leg: float = (B.foot + B.shin + B.thigh) * B.scale / tall.builder
	check(leg > 0.25 and leg < 0.31, "건축가 다리 = 키의 %.0f%%" % (leg * 100.0))
	for ch in ["builder", "hook"]:
		check(tall[ch] > tall.ninja and tall[ch] < tall.tank + 0.05, "%s 키 %.2f (닌자 %.2f ~ 탱크 %.2f)" % [ch, tall[ch], tall.ninja, tall.tank])


# 몸 노드 안 자리 (고도 좌표)
static func up(b, n: Node3D) -> Transform3D:
	var t := n.transform
	var k := n.get_parent() as Node3D
	while k != b and k != null:
		t = k.transform * t
		k = k.get_parent() as Node3D
	return t


# 닫힌 덩어리: 새 두 몸의 조각은 가장자리가 없거나 (닫힘), 뚫린 끝이 몸의 다른 덩어리 속에 묻혀 있음. 띠 (Kit.strip·cap, 뒷면 없는 그림) 만 예외
func test_closed_meshes() -> void:
	for ch in ["builder", "hook"]:
		var b = make(ch)
		var shells := [] # 덩어리마다 {tri: 점 셋씩, edge: 가장자리 점, flat}
		for n in b.nodes:
			if not (n is MeshInstance3D) or not n.is_visible():
				continue
			var a: Array = n.mesh.surface_get_arrays(0)
			var t := up(b, n)
			for s in split(a[Mesh.ARRAY_INDEX], a[Mesh.ARRAY_VERTEX].size()):
				var cnt := {}
				var p := PackedVector3Array()
				for i in range(0, s.size(), 3):
					for j in 3:
						p.append(t * (a[Mesh.ARRAY_VERTEX][s[i + j]] as Vector3))
						var e := [s[i + j], s[i + (j + 1) % 3]]
						e.sort()
						cnt[e] = cnt.get(e, 0) + 1
				var edge := {}
				var bad := 0
				for e in cnt:
					if cnt[e] == 1:
						edge[e[0]] = t * (a[Mesh.ARRAY_VERTEX][e[0]] as Vector3)
						edge[e[1]] = t * (a[Mesh.ARRAY_VERTEX][e[1]] as Vector3)
					elif cnt[e] > 2:
						bad += 1
				check(bad == 0, "%s 세 면이 만나는 모서리 %d" % [ch, bad])
				shells.append({"tri": p, "edge": edge.values(), "name": "조각 %d (부모 %d) 색 %s" % [b.nodes.find(n), b.parents[b.nodes.find(n)], (a[Mesh.ARRAY_COLOR][s[0]] as Color).to_html(false)]})
		var open_ends := 0
		for i in shells.size():
			var S: Dictionary = shells[i]
			if S.edge.is_empty() or flat(S.tri):
				continue
			var out := 0
			for v in S.edge:
				var w := 0.0
				for j in shells.size():
					if j != i:
						w += winding(shells[j].tri, v)
				out += 1 if absf(w) < 0.4 else 0
			open_ends += 1
			check(out == 0, "%s 뚫린 끝이 밖에 보임: 점 %d/%d %s" % [ch, out, S.edge.size(), S.name])
		check(shells.size() > 50 and open_ends > 5, "%s 덩어리 %d · 묻힌 끝 %d" % [ch, shells.size(), open_ends])
		b.free()


# 점을 나눠 쓰는 삼각형끼리 묶음
static func split(ix: PackedInt32Array, n: int) -> Array:
	var root := range(n)
	var find := func(x: int) -> int:
		while root[x] != x:
			root[x] = root[root[x]]
			x = root[x]
		return x
	for i in range(0, ix.size(), 3):
		for j in 2:
			root[find.call(ix[i + j])] = find.call(ix[i + j + 1])
	var o := {}
	for i in range(0, ix.size(), 3):
		var r: int = find.call(ix[i])
		if not o.has(r):
			o[r] = []
		o[r].append_array([ix[i], ix[i + 1], ix[i + 2]])
	return o.values()


# 띠·눈동자처럼 모든 면이 거의 한쪽을 보면 그림 (뒷면이 없어도 됨)
static func flat(p: PackedVector3Array) -> bool:
	var sum := Vector3.ZERO
	var area := 0.0
	for i in range(0, p.size(), 3):
		var c := (p[i + 1] - p[i]).cross(p[i + 2] - p[i])
		sum += c
		area += c.length()
	return sum.length() > area * 0.8


# 감긴 수 (안이면 ±1, 밖이면 0)
static func winding(p: PackedVector3Array, v: Vector3) -> float:
	var w := 0.0
	for i in range(0, p.size(), 3):
		var a := p[i] - v
		var b := p[i + 1] - v
		var c := p[i + 2] - v
		var la := a.length()
		var lb := b.length()
		var lc := c.length()
		w += 2.0 * atan2(a.dot(b.cross(c)), la * lb * lc + a.dot(b) * lc + b.dot(c) * la + c.dot(a) * lb)
	return w / (4.0 * PI)


func test_budget() -> void:
	var tank = make("tank")
	var most: int = tris(tank)[0]
	tank.free()
	for ch in CK.CHARS:
		var b = make(ch)
		var t := tris(b)
		check(t[0] > 400 and t[0] <= TRI_MAX, "%s 삼각형 %d" % [ch, t[0]])
		check(ch in ["ninja", "tank"] or t[0] <= most, "%s 삼각형 %d (탱크 %d 이하)" % [ch, t[0], most])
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
	for ch in ["hunter", "bard"]: # 옛 몸도 먹 실루엣이 됨 (만화 판에서는 안 씀)
		var b = make(ch)
		check(not b.cast, "%s 옛 몸" % ch)
		b.silhouette(true)
		for i in 3:
			b.pose({"id": 3, "alive": true, "x": 0.0, "y": 0.0, "z": 0.0, "yaw": 0.0}, i * 16.0)
		for mi in b.find_children("*", "MeshInstance3D", true, false):
			if mi.layers != 0 and mi.is_visible() and mi.mesh != null:
				check(mi.material_override == b._sil_mat, "%s 먹 (%s)" % [ch, mi.name])
		b.free()


# 눈앞에 서면 화면을 덮던 둘: 메아리의 먹 그림자는 다른 몸보다 멀리서부터 깎고 (메뉴·카드의 실루엣은 그대로), 무적·유령 반투명 몸도 보통 몸과 같이 깎음
func test_near_bodies_are_cut() -> void:
	var cut := preload("res://shaders/g3_config.gd").NEAR_CUT
	var Ghost := preload("res://chars/ghost_depth.gd")
	for ch in CK.CHARS:
		var b = make(ch)
		var sh = b._echo_body()
		for dr in sh.drawn:
			var nc = (dr.mi.material_override as ShaderMaterial).get_shader_parameter("near_cut")
			check(nc != null and nc.x > cut.x and nc.y >= cut.y * 2.0, "%s 그림자 깎기 %s" % [ch, nc])
		sh.free()
		var plain = make(ch)
		plain.silhouette(true)
		check(plain._sil_mat.get_shader_parameter("near_cut") == null, "%s 보통 실루엣은 안 깎음" % ch)
		plain.free()
		b.opacity = 0.5
		b._apply_opacity()
		for dr in b.drawn:
			var am = Ghost.inner(dr.mi.material_override) as ShaderMaterial
			check(am == dr.alpha and am.get_shader_parameter("near_cut") == cut, "%s 반투명 몸 깎기 %s" % [ch, am.get_shader_parameter("near_cut")])
		b.set_near_cut_off(true)
		check(Ghost.inner(b.drawn[0].mi.material_override).get_shader_parameter("near_cut") == Vector2.ZERO, "%s 클로즈업이면 끔" % ch)
		b.set_near_cut_off(false)
		check(Ghost.inner(b.drawn[0].mi.material_override).get_shader_parameter("near_cut") == cut, "%s 되돌림" % ch)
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
	for ch in CK.CHARS: # 네 캐릭터에 같은 조각이 빠짐없이
		for id in Props.IDS:
			for lv in [1, 2]:
				for left in [-1, lv]:
					var at := func(who: String) -> Array: return Props.parts(who, {id: [lv, left]}).map(func(e): return [e.at, e.tag, e.left])
					check(at.call(ch) == at.call("ninja") and (id == "bean" or not at.call(ch).is_empty()), "%s %s %d단 조각" % [ch, id, lv])
					for e in at.call(ch):
						check(Cast.table(ch).refs.card.has(e[0]), "%s %s 붙는 자리 %s" % [ch, id, e[0]])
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
