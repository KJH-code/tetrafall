# 머리 위 이름표 순수 계산 (Store 없이 테스트). 정답 자료: tests/fixtures/labels.json
extends RefCounted

const C := preload("res://core/config.gd")
const Co := preload("res://core/coords.gd")
const WC := preload("res://world/world_config.gd")


# 화면에서 겹치는 이름표 숨기기 (가까운 것이 이김): items = [{px: Vector2 화면 자리, dist, gap: Vector2 이 크기 안이면 겹침}]
# covers = 화면 사각형 (UI 판) — 그 안이면 숨김. 돌려줌: items 순서대로 보이나 (bool)
static func thin(items: Array, covers: Array = []) -> Array:
	var order := range(items.size())
	order.sort_custom(func(a, b): return items[a].dist < items[b].dist or (items[a].dist == items[b].dist and a < b))
	var out := []
	out.resize(items.size())
	var placed := []
	for i in order:
		var it: Dictionary = items[i]
		var ok := true
		for r in covers:
			if (r as Rect2).has_point(it.px):
				ok = false
		if ok:
			for q in placed:
				if absf(q.px.x - it.px.x) < (q.gap.x + it.gap.x) / 2 and absf(q.px.y - it.px.y) < (q.gap.y + it.gap.y) / 2:
					ok = false
					break
		out[i] = ok
		if ok:
			placed.append(it)
	return out


# c10-fix F1: 겹침 고르기 (thin) 에 넣는 거리 — 관전 따라가기 대상 (first) 은 누구보다 먼저 놓임 (−1: 실제 거리는 늘 0 이상). 크기·흐림 (label_sizes) 은 실제 거리 그대로
static func thin_dist(dist: float, first: bool) -> float:
	return -1.0 if first else dist


# 머리 위 이름표: 카메라에서 가까운 LABEL_FULL_N 명만 원래 크기, 나머지 작고 흐리게 (shared/hud-layout.js labelSizes). dists[i] → [scale, opacity]
static func label_sizes(dists: Array) -> Array:
	var order := []
	for i in dists.size():
		order.append([dists[i], i])
	order.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1])) # JS sort 는 안정 정렬
	var out := []
	for i in dists.size():
		out.append([1.0, 1.0])
	for rank in order.size():
		if rank >= C.LABEL_FULL_N:
			out[order[rank][1]] = [C.LABEL_FAR_SCALE, C.LABEL_FAR_OPACITY]
	return out


# ---- 종이 이름표 (W1 2026-12-23, 말칸 모양): 흰 종이 + 먹 테 + 왼쪽에 그 사람 색 딱지, 한 줄 '이름 37%'. 수치 WC.LABEL_PAPER.
# 원래 이름표 (bodies.gd Label3D) 는 글·자리·크기·보임을 정하는 자리로만 두고 안 그림 (layers 0) → 여기 딱지가 그대로 따라감
const PR := preload("res://core/print_config.gd")
static var _mat: StandardMaterial3D = null


static func paper_material() -> StandardMaterial3D:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA # 효과 위에 순서대로 그리려고 (칠은 불투명)
		_mat.vertex_color_use_as_albedo = true
		_mat.no_depth_test = true
		_mat.fixed_size = true
		_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		_mat.billboard_keep_scale = true
		_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mat.disable_fog = true
		_mat.render_priority = WC.LABEL_PRIORITY - 1
	return _mat


# 종이 한 장 (글자 px 단위, 가운데 원점): 먹 바탕 → 종이 → 색 딱지. 네 모서리는 seed 로 조금씩 어긋남
static func paper_mesh(text_w: float, color: Color, seed_i: int) -> ArrayMesh:
	var P: Dictionary = WC.LABEL_PAPER
	var r := RandomNumberGenerator.new()
	r.seed = seed_i * 7919 + 13
	var h := float(P.h) / 2.0
	var w := (text_w + float(P.pad) * 2.0 + float(P.tab)) / 2.0
	var c := []
	for q in [Vector2(-w, -h), Vector2(w, -h), Vector2(w, h), Vector2(-w, h)]:
		c.append(q + Vector2(r.randf_range(-1, 1), r.randf_range(-1, 1)) * float(P.skew))
	var ink := float(P.ink)
	var inner := []
	for q in c:
		inner.append(q - Vector2(signf(q.x), signf(q.y)) * ink)
	var tab := float(P.tab) / (w * 2.0)
	var quads := [[c, PR.INK], [inner, PR.PAPER],
		[[inner[0], inner[0].lerp(inner[1], tab + 0.02), inner[3].lerp(inner[2], tab - 0.02), inner[3]], color],
		[[inner[0].lerp(inner[1], tab + 0.02), inner[0].lerp(inner[1], tab + 0.02) + Vector2(ink * 0.7, 0), inner[3].lerp(inner[2], tab - 0.02) + Vector2(ink * 0.7, 0), inner[3].lerp(inner[2], tab - 0.02)], PR.INK]]
	var pos := PackedVector3Array()
	var col := PackedColorArray()
	var idx := PackedInt32Array()
	for q in quads:
		var i0 := pos.size()
		for p in q[0]:
			pos.append(Vector3(p.x, p.y, 0))
			col.append(q[1])
		idx.append_array([i0, i0 + 1, i0 + 2, i0, i0 + 2, i0 + 3])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = pos
	arr[Mesh.ARRAY_COLOR] = col
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


# nodes = Bodies.nodes (id → {root, label, color, …}), 이름표 자리가 정해진 뒤 매 프레임
static func paper(nodes: Dictionary) -> void:
	for id in nodes:
		var n: Dictionary = nodes[id]
		var lab: Label3D = n.label
		var tag: MeshInstance3D = n.get("paper")
		if tag == null or not is_instance_valid(tag):
			lab.layers = 0
			tag = MeshInstance3D.new()
			tag.name = "PaperTag"
			tag.material_override = paper_material()
			tag.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			tag.custom_aabb = AABB(Vector3(-1, -1, -1), Vector3(2, 2, 2)) # 화면 크기 고정이라 점 단위 크기로 시야 판정하면 안 됨
			var tx := Label3D.new()
			tx.name = "Text"
			tx.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			tx.fixed_size = true
			tx.no_depth_test = true
			tx.font_size = WC.LABEL_PAPER.font
			tx.outline_size = 0
			tx.modulate = PR.INK
			tx.render_priority = WC.LABEL_PRIORITY
			tx.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			lab.get_parent().add_child(tag)
			lab.get_parent().add_child(tx)
			n["paper"] = tag
			n["paper_text"] = tx
			n["paper_key"] = ""
		var text: Label3D = n.paper_text
		tag.visible = lab.visible
		text.visible = lab.visible
		if not lab.visible:
			continue
		var s := lab.text.replace("\n", " ")
		var key := "%s|%d" % [s, int(n.get("color_now", n.color))]
		if n.paper_key != key:
			n.paper_key = key
			text.text = s
			var f: Font = text.font if text.font != null else ThemeDB.get_project_theme().default_font if ThemeDB.get_project_theme() != null and ThemeDB.get_project_theme().default_font != null else ThemeDB.fallback_font
			var tw := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, int(WC.LABEL_PAPER.font)).x
			tag.mesh = paper_mesh(tw, Co.color(int(n.get("color_now", n.color))), int(id))
			text.offset = Vector2(float(WC.LABEL_PAPER.tab) / 2.0, 0)
		if tag.position != lab.position:
			tag.position = lab.position
			text.position = lab.position
		if not is_equal_approx(text.pixel_size, lab.pixel_size) or tag.scale == Vector3.ONE:
			text.pixel_size = lab.pixel_size
			tag.scale = Vector3.ONE * lab.pixel_size
