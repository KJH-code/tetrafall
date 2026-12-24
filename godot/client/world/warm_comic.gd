# 만화 판 재질 미리 그리기 (R2): 판에서 처음 그려질 때 셰이더를 짓느라 멈칫하던 재질을 메뉴·대기실에서 하나씩 아주 작게 그려 둠.
# 판 (world) 은 메뉴·대기실 동안 숨어 있어 그 아래에 붙이면 안 그려짐 → 부르는 쪽이 숨김을 안 물려받는 자리 (world.gd warm_spot) 에 붙임.
# 목록 = ① 숨은 판에 이미 붙어 있는 노드의 재질 (collect: 타격 별판·조각·난간 파편·착지 신호·예고 칸·유령 조준·'위!') + ② 일이 터질 때 만드는 재질 (events: 유령·잔상·몸·카드 소품·예고 원·표창·이름표)
#   + ③ 화면 글자 별판·집중선 (canvas). 같은 모양 (그리는 노드 종류 + core/mat_first.gd mat_key) 은 한 번만. 안 쓰는 옛 것 (SKIP) 은 뺌.
# 빠진 것 찾기: 자동 조종 --mat-first ('판에서 처음' 줄). 순수 목록이라 tests/comic/test_warm.gd 가 봄
extends RefCounted

const MF := preload("res://core/mat_first.gd")
const WarmScan := preload("res://world/warm_scan.gd")
const GhostDepth := preload("res://chars/ghost_depth.gd")
const Marks := preload("res://world/marks.gd")
const Shots := preload("res://world/shots.gd")
const Labels := preload("res://world/labels.gd")
const PR := preload("res://core/print_config.gd")

# 만화 판에서 안 쓰는 옛 묶음 (용암·하늘 시점·필드 아이템·옛 건축 상자·옛 갈고리·돌발 이벤트·떠 있는 섬·판 빛)
const SKIP := ["bblocks.gd", "hazard_view.gd", "sky_aids.gd", "items_view.gd", "hook_fx.gd", "bolt_fx.gd", "hand_aim.gd", "event_fx.gd", "scenery.gd", "game_light.gd", "light_fx.gd", "sprouts.gd", "warm_scan.gd"]
# 이 안에서도 만화 판이 쓰는 노드 (판자 벽·조각·분홍 줄·뚫어뻥 컵·화살표) 는 스크립트의 warm_nodes 에 적혀 있음 → 그것만 봄
const SIZE := 0.001 # 그리는 상자 크기 (칸) — 화면에 안 보임
const DIST := 2.0 # 카메라 앞 거리


# 한 항목: {key, mat, kind, shadow}. kind = "mesh"·"skin"·"multi"(+col)(+cd)·"label3d"·"canvas"
static func entry(mat, kind: String, shadow := false) -> Dictionary:
	return {"key": kind + ("" if mat == null else "|" + MF.mat_key(mat)), "mat": mat, "kind": kind, "shadow": shadow}


# 3D 글자: 엔진이 켜고 끈 것마다 재질 갈래를 따로 만듦 → 같은 설정으로
static func label(billboard: int, no_depth: bool, fixed_size: bool) -> Dictionary:
	var e := entry(null, "label3d")
	e.flags = [billboard, no_depth, fixed_size]
	e.key += str(e.flags)
	return e


static func entries(world: Node, g3) -> Array:
	var out := []
	var seen := {}
	for e in events(g3) + collect(world):
		if not seen.has(e.key):
			seen[e.key] = true
			out.append(e)
	return out


# 판에 붙어 있는 노드의 재질. 비어 있는 MultiMesh·숨은 노드도 셈 (첫 타격 때 켜지는 것이 그것)
static func collect(root: Node) -> Array:
	var out := []
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var s: Script = n.get_script()
		if s != null and (s.resource_path.get_file() in SKIP or s.resource_path.get_file() in WarmScan.SKIP_SCRIPTS) and n != root:
			if n.get("warm_nodes") is Array:
				stack.append_array(n.warm_nodes)
			continue
		stack.append_array(n.get_children())
		var kind := ""
		var mesh: Mesh = null
		var over: Material = null
		if n is MultiMeshInstance3D:
			var mm := (n as MultiMeshInstance3D).multimesh
			if mm == null:
				continue
			kind = "multi" + ("+col" if mm.use_colors else "") + ("+cd" if mm.use_custom_data else "")
			mesh = mm.mesh
			over = (n as MultiMeshInstance3D).material_override
		elif n is MeshInstance3D:
			kind = "mesh"
			mesh = (n as MeshInstance3D).mesh
			over = (n as MeshInstance3D).material_override
		elif n is CanvasItem and (n as CanvasItem).material is ShaderMaterial:
			out.append(entry((n as CanvasItem).material, "canvas"))
			continue
		elif n is Label3D:
			out.append(label((n as Label3D).billboard, (n as Label3D).no_depth_test, (n as Label3D).fixed_size))
			continue
		else:
			continue
		var shadow := (n as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if over is BaseMaterial3D and over.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED: # 모양이 정해지기 전 자리 채움 (인쇄 만화엔 빛 받는 표준 재질이 없음)
			continue
		if over != null:
			out.append(entry(over, kind, shadow))
		elif mesh != null:
			for i in mesh.get_surface_count():
				var m = n.get_surface_override_material(i) if n is MeshInstance3D else null
				if m == null:
					m = mesh.surface_get_material(i)
				if m != null:
					out.append(entry(m, kind, shadow))
	return out


# 일이 터질 때 (또는 몸이 들어올 때) 코드가 새로 만드는 재질. 진짜 만드는 함수를 불러 모양이 어긋나지 않게
static func events(g3) -> Array:
	var ink: Material = g3.shared_ink(PR.INK_PX.person)
	var body: ShaderMaterial = g3.toon_material(Color.WHITE, {"vertex_color": true, "ink": PR.INK_PX.person}) # 몸·카드 소품 (한 재질)
	g3.toon_stencil_write(body, true)
	var body_far: ShaderMaterial = body.duplicate() # 판에서 거리 따라 먹선 사본 (종이색 테까지) 으로 바뀐 몸
	body_far.next_pass = g3.far_outline(ink)
	var ghost: ShaderMaterial = g3.toon_material(Color.WHITE, {"opacity": 0.5})
	var out := [
		entry(body_far, "skin", true), entry(body, "skin", true), entry(GhostDepth.with_prepass(ghost), "skin"),
		entry(WarmScan.std_material(WarmScan.SKIN_KEYS[0]), "skin"), entry(g3.basic_material(PR.INK), "skin"), # 잔상 · 메아리 먹 그림자
		entry(Marks.flat_mat(0xffffff, 1.0), "mesh"), entry(Marks.dot_mat(0xffffff, 0.35), "mesh"), # 예고 원·칸
		entry(Shots._flat(0xffffff), "mesh"), # 표창
		entry(Marks.flat_mat(0xffffff, 0.5), "multi"), # 블록 출렁 (판자에 부딪힘·솟는 땅)
		entry(g3.print_piece_material({"transparent": true}), "multi+col"), # 하늘에서 기다리는 블록
		entry(Labels.paper_material(), "mesh"), label(BaseMaterial3D.BILLBOARD_ENABLED, true, true), # 이름표 딱지·글자
	]
	return out


# 항목 하나를 카메라 앞에 그림 (host 아래). 부르는 쪽이 다음 프레임에 치움
static func spawn(host: Node, e: Dictionary, cam: Camera3D, g3) -> Node:
	if e.kind == "canvas":
		var l := CanvasLayer.new()
		l.layer = int(PR.POST.layer) - 1
		var r := ColorRect.new()
		r.material = e.mat
		r.size = Vector2.ONE
		l.add_child(r)
		host.add_child(l)
		return l
	var n: Node3D
	var box := BoxMesh.new()
	box.size = Vector3.ONE * SIZE
	if e.kind == "label3d":
		n = Label3D.new()
		n.text = "가"
		n.pixel_size = SIZE * SIZE
		n.billboard = e.flags[0]
		n.no_depth_test = e.flags[1]
		n.fixed_size = e.flags[2]
	elif e.kind == "skin":
		n = Node3D.new()
		var piece := MeshInstance3D.new()
		piece.mesh = box
		piece.material_override = g3.toon_material(Color.WHITE)
		n.add_child(piece)
	elif e.kind == "mesh":
		n = MeshInstance3D.new()
		n.mesh = box
		n.material_override = e.mat
	else:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = "+col" in e.kind
		mm.use_custom_data = "+cd" in e.kind
		mm.mesh = box
		mm.instance_count = 1
		n = MultiMeshInstance3D.new()
		n.multimesh = mm
		n.material_override = e.mat
	host.add_child(n)
	if e.kind == "skin":
		var mi: MeshInstance3D = g3.batch_mesh(n).mi
		mi.material_override = e.mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if e.shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	elif n is GeometryInstance3D:
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if e.shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if cam != null and cam.is_inside_tree():
		n.global_transform = cam.global_transform.translated_local(Vector3(0, 0, -DIST))
	return n
