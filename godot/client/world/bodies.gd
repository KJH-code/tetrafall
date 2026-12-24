# 사람 몸 자리: G2 의 chars/chars.gd make_body(char, color) 가 있으면 그 몸, 없으면 상자 몸 (G0 dev_view 와 같음).
# World 는 위치 (Store.view_pos 보간)·방향·보이기·머리 위 이름표만 정함. 몸 동작은 몸 노드의 pose(p, now_ms)·on_event(e) (G2)
extends Node3D
const Gate := preload("res://core/entry_gate.gd")
const Opts := preload("res://core/opts.gd")

const C := preload("res://core/config.gd")
const Co := preload("res://core/coords.gd")
const WC := preload("res://world/world_config.gd")
const Labels := preload("res://world/labels.gd")
const UI_CALC := "res://ui/ui_calc.gd" # G4 hp_view (체력전 HP)
const CHARS := "res://chars/chars.gd"
const Lod := preload("res://world/pose_lod.gd")
const OutFar := preload("res://world/outline_far.gd")
const Sh := preload("res://world/shadow_calc.gd")
const FootRings := preload("res://world/foot_rings.gd")
const HeldView := preload("res://world/held_view.gd")
const EXT := "res://chars/external.gd" # 양면 툰 스텐실 (Ext.double_stencil) — 캐릭터 스크립트가 있을 때만 읽음
const Opts_ := preload("res://core/opts.gd")
static var NO_OUTLINE_FAR: bool = Opts_.args().has("--no-outline-far") # 확인용: 외곽선 거리 끔 (전후 비교)
static var NO_SHADOW_FAR: bool = Opts_.args().has("--no-shadow-far") or Opts_.args().has("--no-shadow-opt") # 확인용 (W32): 먼 몸·시야 밖 몸 그림자 끄기를 끔 (전후 비교)
const Prof := preload("res://core/prof.gd")
const Hitch := preload("res://core/hitch.gd")
const Hats := preload("res://chars/hats.gd")

var stencil_fn = null # Callable(ShaderMaterial): 몸 재질이 스텐실을 씀 (사냥꾼의 눈 x-ray 가 몸에 가린 곳엔 안 나오게, G3.toon_stencil_write)
var nodes := {} # id -> {root, body, label, char, color}
var chars_script = null
var ui_calc = null # G4 ui/ui_calc.gd (hp_view·hp_color) — 없으면 체력전도 %
static var _white: ImageTexture
var pos_fn = null # Callable(p, pos) -> pos: 화면 위치 고치기 (World: 대기실 미리보기 판 가운데·지형 위)
var make_mat = null # Callable(Color) -> Material: G3 툰 재질 (상자 몸, 없으면 StandardMaterial3D)
var _tagged_all := false # W45: 몸 다 보임 태그를 한 번만 (사람이 바뀌면 다시)
var shown := {} # id -> 게임 좌표 화면 위치 (Vector3) — 카메라·하늘 도우미가 읽음
var cam: Camera3D = null # 몸 자세 LOD (W12, world/pose_lod.gd): 판 카메라 (지난 프레임 자리) — 없으면 모두 매 프레임
var lod_on := true # 확인용 (--no-pose-lod)
var lod := WC.POSE_LOD # 확인용 --pose-lod-near <m> 로 near 만 바꿈
var _last_now = null
var sun_node: DirectionalLight3D = null # W32: 해 (몸 그림자가 떨어지는 쪽 계산) — World 아래 G3Env/Sun, 처음 쓸 때 찾음
var foot_rings: FootRings = null # c7-u1 발밑 색 고리 (MultiMesh 하나, _ready 가 만듦 — 트리 밖 (테스트) 이면 없음)
var held_view: HeldView = null # c11-u2 든 아이템 (어깨 옆 모델 — 종류마다 MultiMesh 하나, _ready 가 만듦)
var held_thin := {} # c11-fix F7: 관전·3인칭에서 화면을 가려 옅어진 몸 (world/cam_rig.gd spec_thin 이 넣음: id → {k, at}, 1인칭·전체 보기에서는 빔) — 그 사람의 든 아이템은 안 그림 (카메라를 놓은 뒤에 정해져 한 프레임 늦음)


func _ready() -> void:
	PlayerInput.action_sent.connect(_on_action)
	var a := Opts.args()
	lod_on = not a.has("--no-pose-lod")
	if Opts.web():
		lod = WC.POSE_LOD_WEB
	var ni := a.find("--pose-lod-near")
	if ni >= 0 and ni + 1 < a.size():
		lod = lod.duplicate()
		lod.near = float(a[ni + 1])
	if ResourceLoader.exists(CHARS):
		chars_script = load(CHARS)
	if ResourceLoader.exists(UI_CALC):
		ui_calc = load(UI_CALC)
	foot_rings = FootRings.new()
	foot_rings.name = "FootRings"
	add_child(foot_rings)
	held_view = HeldView.new()
	held_view.name = "HeldView"
	add_child(held_view)


# 내 평타·기술: 누른 프레임에 내 몸만 먼저 준비 자세 (F1·B2 — 서버 이벤트는 확인만, chars/body.gd press_attack·press_skill)
func _on_action(a: Dictionary) -> void:
	var id = Store.my_id
	var kind := str(a.get("name"))
	if not kind in ["push", "skill", "ult"] or id == null or Store.phase() != "playing" or not nodes.has(int(id)):
		return
	var b = nodes[int(id)].body
	if b == null or not b.has_method("press_attack"):
		return
	if kind == "push":
		b.press_attack(Store.me())
	else:
		b.press_skill(Store.me(), kind)


func _spot(p: Dictionary) -> Vector3:
	var pos := Store.view_pos(int(p.id))
	return pos if pos_fn == null else pos_fn.call(p, pos)


# 빙글빙글: 돌리는 사람과 붙들린 사람이 화면 자리에서 서로를 보는 각 (chars/body.gd clink). 물건을 돌리면 null (스냅샷 각을 이어 감)
func _links(players: Array) -> void:
	for p in players:
		var n: Dictionary = nodes.get(int(p.id), {})
		if n.is_empty() or not "clink" in n.body:
			continue
		var sw = p.get("swing")
		var to = p.get("heldBy")
		if (to == null or int(to) == 0) and sw is Dictionary:
			to = sw.get("t")
		n.body.clink = null
		if to != null and int(to) != 0:
			var o := Store.player(int(to))
			if not o.is_empty():
				var d := _spot(o) - _spot(p)
				if Vector2(d.x, d.y).length() > 0.05:
					n.body.clink = atan2(d.y, d.x)


# 빙글빙글에 붙들린 몸은 화면에서만 조금 더 바깥으로 — 뚫어뻥과 줄이 보일 자리 (판정 자리는 서버 그대로, 줄은 world/hook_fx.gd)
func _held_out(n: Dictionary, p: Dictionary, ms: float) -> Vector3:
	var W: Dictionary = FXC.ROPE.whirl
	var on: bool = p.get("heldBy") != null and int(p.heldBy) != 0 and n.body.get("clink") != null
	if on:
		n["out_dir"] = Vector3(-cos(float(n.body.clink)), -sin(float(n.body.clink)), 0)
	n["out"] = move_toward(float(n.get("out", 0.0)), 1.0 if on else 0.0, ms / 1000.0 / float(W["in"] if on else W.back))
	return n.get("out_dir", Vector3.ZERO) * float(W.out) * smoothstep(0.0, 1.0, n.out)


# 굳은 사람은 그 자리에 동상으로 반쯤 묻혀 남고, 전철에 치인 사람은 앞유리에 납작 붙어 실려 감 (다시 살아나거나 맵이 바뀌면 끝)
const CK := preload("res://chars/cast_config.gd")
const FXC := preload("res://fx/fx_config.gd")
var map_view = null # World 가 줌: 지금 맵 뷰 (전철 앞머리 train_front(선로))


func _keep_dead(e: Dictionary) -> void:
	var id := int(e.get("who", 0))
	var n: Dictionary = nodes.get(id, {})
	var cause := str(e.get("cause", ""))
	if n.is_empty() or not cause in ["mud", "train"] or not n.body.has_method("still") or not shown.has(id):
		return
	var same := 0
	for o in nodes.values():
		if o.get("still") != null and o.still.kind == "train" and o.still.lane == int(e.get("lane", 0)):
			same += 1
	n["still"] = {"kind": cause, "at": shown[id], "yaw": float(Store.player(id).get("yaw", 0.0)), "dir": int(e.get("dir", 1)), "lane": int(e.get("lane", 0)), "side": float([0, 1, -1][same % 3]) * CK.STONE.side, "t0": null, "view": map_view}
	n.body.still(cause)


# 동상이 떠오를 수 있는 높이: 몸통이 걸치는 칸들 위의 가장 낮은 블록 밑면 − 키. 막는 것이 없으면 INF
func still_roof(at: Vector3, st: Dictionary) -> float:
	var fn = map_view.get("grid_fn") if map_view != null else null
	var g: PackedByteArray = fn.call() if fn is Callable and fn.is_valid() else PackedByteArray()
	var f: Dictionary = st.get("field", {})
	var w := int(f.get("w", 0))
	var d := int(f.get("d", 0))
	if w * d <= 0 or g.is_empty():
		return INF
	var low := INF
	for q in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var x := floori(at.x + q.x * C.PLAYER_HALF)
		var y := floori(at.y + q.y * C.PLAYER_HALF)
		if x < 0 or y < 0 or x >= w or y >= d:
			continue
		for z in range(maxi(0, floori(at.z + C.PLAYER_HEIGHT * 0.5)), g.size() / (w * d)):
			if g[(z * d + y) * w + x] != 0:
				low = minf(low, z - C.PLAYER_HEIGHT)
				break
	return low


func _show_still(n: Dictionary, p: Dictionary, st: Dictionary, now_ms: float) -> void:
	var s: Dictionary = n.still
	var root: Node3D = n.root
	if p.alive or s.view != map_view:
		n.erase("still")
		n.body.still("")
		root.scale = Vector3.ONE
		return
	if s.t0 == null:
		s.t0 = now_ms
	var S := CK.STONE
	if s.kind == "mud":
		var site = st.get("site")
		if site is Dictionary: # 시멘트가 더 차오르면 같이 떠올라 늘 반쯤 묻힘. 위에 블록이 있으면 그 밑까지만 (상자를 뚫고 나오지 않게)
			var up := minf(float(site.get("z", 0.0)) - S.sunk, still_roof(s.at, st))
			s.at.z = maxf(s.at.z, up)
		root.visible = true
		root.position = Co.gpos(s.at)
		root.rotation = Vector3(0, Co.rot_y(s.yaw), 0)
		return
	var f = map_view.train_front(s.lane) if map_view != null and map_view.has_method("train_front") else null
	root.visible = f != null
	if f == null:
		return
	var u := clampf((now_ms - s.t0) / S.hit_ms, 0.0, 1.0) # 철퍼덕: 납작해지며 잠깐 더 퍼짐
	var wide := 1.0 + 0.3 * sin(u * PI)
	root.position = Co.gpos(f + Vector3(s.side, s.dir * S.glass, S.at))
	root.rotation = Vector3(0, Co.rot_y(s.dir * PI / 2.0), 0)
	root.scale = Vector3(lerpf(0.6, S.flat, u), wide, wide)


func _exit_tree() -> void:
	if chars_script != null:
		load(EXT).Ext.clear_look_static() # 종료 때 나눠 쓰던 외곽선 재질·스텐실 셰이더를 놓음


# 팀전이면 팀 계열 (팀 안 자리 순 명암), 아니면 고른 색 (render.js playerColor)
static func player_color(p: Dictionary, st: Dictionary) -> int:
	var team = p.get("team")
	if st.get("teamMode", false) and team != null and WC.TEAM_COLORS.has(team):
		var mates := []
		for o in st.players:
			if o.get("team") == team:
				mates.append(o)
		mates.sort_custom(func(a, b): return a.slot < b.slot)
		var idx := 0
		for i in mates.size():
			if int(mates[i].id) == int(p.id):
				idx = i
		var list: Array = WC.TEAM_COLORS[team]
		return int(list[idx % list.size()])
	var ci = p.get("color", p.get("slot", 0))
	return int(C.PLAYER_PALETTE[int(ci if ci != null else 0) % C.PLAYER_PALETTE.size()])


# 몸 모양 이름 (render.js: 연습 방 허수아비는 'dummy' — 캐릭터 없는 허수아비 모양, B2 make_body 가 그림)
static func look_of(p: Dictionary) -> String:
	if p.get("dummy", false):
		return "dummy"
	var c = p.get("char")
	return Hats.look(str(c), p.get("hat")) if c != null else "" # 꾸미기 모자까지 ("tank+cone") — 바뀌면 몸을 새로


func _make(p: Dictionary, color: int) -> Dictionary:
	var root := Node3D.new()
	var body: Node3D
	if chars_script != null:
		var BodyS = load("res://chars/body.gd")
		BodyS.split_ext = Gate.on() and not Gate.no_split("body") # W45: 외부 모델 붙이기를 프레임에 걸침 (끝날 때까지 몸 숨김)
		body = chars_script.make_body(look_of(p), Co.color(color))
		BodyS.split_ext = false
	else:
		body = _box_body(color)
	root.add_child(body)
	if body.has_method("add_batch_shadow_twin"):
		body.add_batch_shadow_twin() # W37: 코드 몸 그림자는 껍질 없는 쌍둥이가
	_stencil(body)
	var lab := make_label()
	lab.position.y = C.PLAYER_HEIGHT + C.LABEL_ABOVE_HEAD + WC.LABEL_LIFT
	root.add_child(lab)
	# 체력전: 이름 아래 작은 HP 막대 (뒤판 + 채움, 화면 크기 고정). 그리기 순서는 이름표와 같게 (뒤판 = 외곽선, 채움 = 글자)
	var bar_back := _bar_sprite(Color(0, 0, 0, 0.7))
	var bar_fill := _bar_sprite(Color.WHITE)
	bar_back.render_priority = WC.LABEL_PRIORITY - 1
	bar_fill.render_priority = WC.LABEL_PRIORITY
	for b in [bar_back, bar_fill]:
		b.position.y = lab.position.y
		b.visible = false
		root.add_child(b)
	add_child(root)
	var n := {"root": root, "body": body, "label": lab, "char": look_of(p), "color": color, "bar_back": bar_back, "bar_fill": bar_fill}
	_lift_label(n)
	return n


# 머리 위 이름표 (이름·피해 %). c6: 반투명 효과 (번쩍·불덩이 1, 판 빛·블록 출렁 5, 갈고리 호 6, 바닥 표시 8, 위험 고리 9) 보다 뒤에 그림 — 예전 (순서 0) 엔 효과가 글자를 덮었음.
# 머리 위 상태 글자·사냥 표식 (12)·조준 표시 (13) 는 이름표보다 위 그대로 (WC.LABEL_PRIORITY 주석)
static func make_label() -> Label3D:
	var lab := Label3D.new()
	lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lab.fixed_size = true
	lab.pixel_size = WC.LABEL_PIXEL
	lab.font_size = WC.LABEL_FONT[0]
	lab.outline_size = WC.LABEL_FONT[1]
	lab.no_depth_test = true
	lab.render_priority = WC.LABEL_PRIORITY
	lab.outline_render_priority = WC.LABEL_PRIORITY - 1
	return lab


# render.js bodyOrder: 사람 몸은 x-ray 복사본보다 앞 (스텐실 쓰기)
func _stencil(body: Node3D) -> void:
	if stencil_fn != null and body.get("drawn") is Array:
		for dr in body.drawn:
			if dr.get("mi") is GeometryInstance3D and dr.mi.material_override is ShaderMaterial:
				stencil_fn.call(dr.mi.material_override)
				if chars_script != null:
					load(EXT).Ext.double_stencil(dr.mi.material_override) # c7-u1: 양면 툰 (천) 재질도 스텐실을 씀 — G3.toon_stencil_write 는 toon.gdshader 만 바꿈


# W19 외부 (Blender) 모델이 코드 몸보다 크면 (투구 깃) 이름표 (와 HP 막대) 를 그만큼 올림 (<id>.json label_lift). W45: 외부 모델이 나중에 붙으면 (ext_job) 붙은 뒤에 다시 부름
func _lift_label(n: Dictionary) -> void:
	var ext = n.body.get("ext")
	if ext != null and ext.get("info") is Dictionary:
		var lab: Label3D = n.label
		lab.position.y = C.PLAYER_HEIGHT + C.LABEL_ABOVE_HEAD + WC.LABEL_LIFT + float(ext.info.cfg.get("label_lift", 0.0))
		for k in ["bar_back", "bar_fill"]:
			(n[k] as Node3D).position.y = lab.position.y


func _bar_sprite(c: Color) -> Sprite3D:
	if _white == null:
		var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
		img.fill(Color.WHITE)
		_white = ImageTexture.create_from_image(img)
	var s := Sprite3D.new()
	s.texture = _white
	s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	s.fixed_size = true
	s.no_depth_test = true
	s.shaded = false
	s.modulate = c
	return s


# 체력전 머리 위 HP 막대 (hv = G4 ui_calc.hp_view: {hp, max, frac, low}, null 이면 숨김). 이름 바로 아래, 크기는 이름표 크기를 따라감
func _hp_bar(n: Dictionary, hv, lab: Label3D) -> void:
	var back: Sprite3D = n.bar_back
	var fill: Sprite3D = n.bar_fill
	var on: bool = hv != null and lab.visible
	back.visible = on
	fill.visible = on
	if not on:
		return
	var k: float = lab.pixel_size / WC.LABEL_PIXEL # 이름표 크기 (가까운 4명 / 먼 사람·하늘)
	var w: float = WC.HP_BAR[0]
	var h: float = WC.HP_BAR[1]
	var frac := clampf(float(hv.frac), 0.0, 1.0)
	# 4px 텍스처 → pixel_size 로 화면 px 크기 (fixed_size): 폭 w·높이 h px
	back.pixel_size = WC.LABEL_PIXEL * k
	fill.pixel_size = back.pixel_size
	back.scale = Vector3(w / 4.0, h / 4.0, 1)
	fill.scale = Vector3(maxf(0.001, w * frac) / 4.0, (h - 2) / 4.0, 1)
	var dy: float = WC.HP_BAR[2] # 이름 아래로 (px, 이름표 글자 기준)
	back.offset = Vector2(0, -dy / (h / 4.0)) # offset 은 텍스처 px (scale 전) 단위
	fill.offset = Vector2((-(w - w * frac) / 2.0) / maxf(0.001, w * frac) * 4.0, -dy / ((h - 2) / 4.0))
	fill.modulate = ui_calc.hp_color(frac) if ui_calc.has_method("hp_color") else Color.WHITE
	back.modulate.a = 0.7 # (예전 lab.modulate.a × 0.7 — 그땐 여기서 늘 a = 1 이라 실제로 0.7·1, W15 에 이름표 투명도를 프레임마다 1 로 되돌리지 않게 바꾼 뒤에도 같은 모습)
	fill.modulate.a = 1.0


func _box_body(color: int) -> Node3D:
	var root := Node3D.new()
	var mat: Material
	if make_mat != null:
		mat = make_mat.call(Co.color(color))
	else:
		mat = StandardMaterial3D.new()
		mat.albedo_color = Co.color(color)
	var body := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = C.PLAYER_HALF
	cm.height = C.PLAYER_HEIGHT
	body.mesh = cm
	body.position.y = C.PLAYER_HEIGHT / 2
	body.material_override = mat
	root.add_child(body)
	var nose := MeshInstance3D.new()
	var nb := BoxMesh.new()
	nb.size = Vector3(0.3, 0.15, 0.15)
	nose.mesh = nb
	nose.position = Vector3(0.35, C.PLAYER_HEIGHT * 0.75, 0)
	nose.material_override = mat
	root.add_child(nose)
	return root


# hide_me: 1인칭이면 내 몸 숨김. sky: 하늘 시점 (이름표 이름만·작게)
func update(st: Dictionary, my_id, hide_me: bool, sky: bool, now_ms: float) -> void:
	var seen := {}
	var ring_cols := {} # id → 플레이어 색 (발밑 고리 — 이름표와 같은 색)
	shown.clear()
	_links(st.get("players", []))
	var crown = st.match.get("crown") if st.get("match") is Dictionary else null
	var frame_ms: float = 0.0 if _last_now == null else maxf(0.0, now_ms - float(_last_now))
	_last_now = now_ms
	var ol_cfg := WC.outline_far_cfg(WC.body_press) # W45 몸 압박 (적응형 해상도가 바닥에서도 느릴 때): 먼 몸 외곽선·그림자·자세 LOD 거리를 당긴 표 (0 단계면 원래 표 그대로)
	var sh_cfg := WC.shadow_cfg(WC.body_press)
	var lod_use: Dictionary = WC.pose_lod_cfg(lod, WC.body_press)
	var builds_cap: int = WC.BODY_BUILDS_PER_FRAME_SPLIT if Gate.on() and not Gate.no_split("body") else WC.BODY_BUILDS_PER_FRAME # W45: 붙이기를 나눈 때는 한 프레임에 새 몸 하나
	var jobs := 0 # W45: 이번 프레임에 외부 모델 붙이기 조각을 돌린 몸 수 (WC.BODY_JOBS_PER_FRAME 까지)
	var builds := 0 # 이번 프레임에 만든 몸 수 (WC.BODY_BUILDS_PER_FRAME 까지, 내 몸은 따로)
	var build_ms := 0.0 # W41: 이번 프레임 몸 만들기에 쓴 ms — WC.BODY_BUILD_MS 넘으면 남은 몸은 다음 프레임 (처음 만드는 몸 하나가 30ms 라 둘이 한 프레임에 몰리면 60ms)
	var planes: Array = []
	var cpos := Vector3.ZERO
	var use_lod: bool = lod_on and cam != null and cam.is_inside_tree()
	if use_lod:
		planes = cam.get_frustum()
		cpos = cam.global_position
	var to_sun := Vector3(0.4, 1.0, 0.4).normalized()
	if use_lod and not NO_SHADOW_FAR:
		if sun_node == null and get_parent() != null:
			sun_node = get_parent().get_node_or_null("G3Env/Sun") as DirectionalLight3D
		if sun_node != null and sun_node.is_inside_tree():
			to_sun = sun_node.global_transform.basis.z.normalized() # 빛은 −Z 로 비춤 → +Z = 해가 있는 쪽
	for p in st.get("players", []):
		var id := int(p.id)
		seen[id] = true
		var color := player_color(p, st)
		ring_cols[id] = color
		var n: Dictionary = nodes.get(id, {})
		var mine0: bool = my_id != null and id == int(my_id)
		if not n.is_empty() and (n.char != look_of(p) or (chars_script == null and n.color != color)):
			if (builds >= builds_cap or build_ms >= WC.BODY_BUILD_MS or not Gate.ok("body")) and not mine0:
				shown[id] = Store.view_pos(id) if pos_fn == null else pos_fn.call(p, Store.view_pos(id))
				continue # W32: 이번 프레임 만들 몸이 찼음 — 지금 몸 (옛 캐릭터) 을 두고 다음 프레임에 바꿈
			n.root.queue_free() # 캐릭터·색이 바뀜 → 몸 새로
			n = {}
		if n.is_empty():
			if (builds >= builds_cap or build_ms >= WC.BODY_BUILD_MS or not Gate.ok("body")) and not mine0:
				var sp := Store.view_pos(id)
				shown[id] = sp if pos_fn == null else pos_fn.call(p, sp) # 자리는 알려 줌 (카메라·하늘 도우미) — 몸은 다음 프레임에
				continue # W32: 몸 만들기 분산
			if not mine0:
				builds += 1
			var _tb := Time.get_ticks_usec()
			n = _make(p, color)
			build_ms += (Time.get_ticks_usec() - _tb) / 1000.0
			Gate.done("body", _tb) # W42: 입장 쪼개기 — 이 프레임 큰 일 합에 셈 (월드의 지형·무대·ui 의 큰 캐릭터와 한 프레임에 몰리지 않게)
			nodes[id] = n
		var pos := Store.view_pos(id)
		if pos_fn != null:
			pos = pos_fn.call(p, pos)
		shown[id] = pos
		var root: Node3D = n.root
		var mine: bool = my_id != null and id == int(my_id)
		# W45: 외부 모델을 프레임에 걸쳐 붙이는 중이면 한 조각 (한 프레임 몸 조각 수·ms 상한, 내 몸은 상한 밖) — 다 붙기 전엔 몸을 안 보이고 pose 도 안 부름
		var pend: bool = n.body.has_method("ext_pending") and n.body.ext_pending()
		if pend and (mine or (jobs < WC.BODY_JOBS_PER_FRAME and build_ms < WC.BODY_BUILD_MS)):
			var _tj := Time.get_ticks_usec()
			var r: int = n.body.ext_step()
			if r >= 0:
				jobs += 1
				build_ms += (Time.get_ticks_usec() - _tj) / 1000.0
				Gate.done("body.ext", _tj) # 큰 조각 (4ms 이상) 만 이 프레임 큰 일 합에 셈
			if r == 1:
				_stencil(n.body)
				_lift_label(n)
			pend = n.body.ext_pending()
		root.visible = p.alive and not p.get("master", false)
		root.position = Co.gpos(pos + _held_out(n, p, frame_ms))
		root.rotation = Vector3(0, Co.rot_y(p.yaw), 0)
		if n.has("still"):
			_show_still(n, p, st, now_ms)
		(n.body as Node3D).visible = not (mine and hide_me) and not pend
		if pend:
			n["posed_at"] = null
		if not pend and use_lod and not NO_OUTLINE_FAR and n.body.has_method("set_outline_far"): # W31: 먼 몸은 외곽선 껍질을 뗌 (시야각 70° 기준 거리, 켜고 끄는 문턱에 여유)
			var of := OutFar.far_state(root.global_position.distance_to(cpos), cam.fov, bool(n.body.outline_far()), mine, ol_cfg) # W45: 몸 압박이면 더 가까이서 뗌
			n.body.set_outline_far(of)
		if not pend and use_lod and not NO_SHADOW_FAR and n.body.has_method("set_shadow_off"): # W32: 먼 몸·몸도 그림자도 시야 밖인 몸은 해 그림자를 끔
			var so: bool = Sh.far_off(root.global_position.distance_to(cpos), cam.fov, bool(n.body.shadow_off()), mine, sh_cfg) # W45: 몸 압박 2단계면 더 가까이서 끔
			if not so and root.visible and not mine:
				var sc := root.global_position + Vector3(0, C.PLAYER_HEIGHT * 0.5, 0)
				so = not Sh.visible_or_shadow(planes, sc, to_sun, float(lod.margin) + float(WC.SHADOW.view_pad), root.global_position.y)
			n.body.set_shadow_off(so)
		if not pend and n.body.has_method("pose"):
			var iv := 0.0
			if use_lod and root.visible and not mine:
				var c := root.global_position + Vector3(0, C.PLAYER_HEIGHT * 0.5, 0)
				iv = Lod.interval_ms(c.distance_to(cpos), Lod.in_view(planes, c, float(lod.margin)), false, lod_use) # W45: 몸 압박이면 먼 단 거리를 당김
			if Lod.due(now_ms, n.get("posed_at"), iv, frame_ms):
				n.body.pose(p, now_ms)
				n["posed_at"] = now_ms
				if Prof.on:
					Prof.add_us("몸 LOD 자세 함 (번)", 1000)
			elif Prof.on:
				Prof.add_us("몸 LOD 자세 안 함 (번)", 1000)
		if n.body.has_method("set_crown"): # 종이왕관 (match.crown)
			n.body.set_crown(crown != null and int(crown) == id)
		var lab: Label3D = n.label
		if not n.has("lab_y"):
			n["lab_y"] = lab.position.y
		lab.position.y = n.lab_y + (n.body.hat_top() if n.body.has_method("hat_top") else 0.0)
		var name := str(p.get("nick", "")) if str(p.get("nick", "")) != "" else str(p.get("name", ""))
		var hv = ui_calc.hp_view(p, st) if ui_calc != null and not sky else null
		var txt: String = name if sky or hv != null else "%s\n%d%%" % [name, int(p.get("damage", 0))]
		if lab.text != txt:
			lab.text = txt
		_hp_bar(n, hv, lab)
		# 색은 바뀔 때만, 투명도는 thin_labels 가 정한 값 그대로 (W15: 예전엔 여기서 a = 1 → thin_labels 가 다시 흐리게 — 이름표마다 프레임마다 두 번 다시 그림)
		var lc := Co.color(color).lightened(WC.LABEL_LIGHTEN)
		lc.a = lab.modulate.a
		if lab.modulate != lc:
			lab.modulate = lc
		lab.visible = p.alive and not (mine and not sky) # 내 % 는 화면 아래 HUD
	if Hitch.on: # W45: 사람 몸이 다 보이는 순간 (붙는 중인 몸 없음) — 입장 쪼개기 전후 비교
		var all_ok: bool = seen.size() >= 2 and nodes.size() >= seen.size()
		if all_ok:
			for id in seen:
				var nn: Dictionary = nodes.get(id, {})
				if nn.is_empty() or (nn.body.has_method("ext_pending") and nn.body.ext_pending()):
					all_ok = false
		if all_ok and not _tagged_all:
			Hitch.tag("몸 다 보임", "%d명" % seen.size())
		_tagged_all = all_ok
	for id in nodes.keys():
		if not seen.has(id):
			nodes[id].root.queue_free()
			nodes.erase(id)
	if foot_rings != null: # c7-u1: 발밑 색 고리 (판 중·살아 있는 사람, 1인칭의 나·하늘 시점은 안 그림 — world/foot_ring_math.gd)
		foot_rings.update(get_parent(), st, my_id, hide_me, sky, shown, ring_cols)
	if held_view != null: # c11-u2: 든 아이템을 어깨 옆에 (판 중·살아 있는 사람, 1인칭의 나·옅어진 몸은 안 그림 — world/held_math.gd)
		held_view.update(st.get("players", []), my_id, hide_me, shown, now_ms, str(st.get("phase", "")), held_thin)


# 카메라를 놓은 뒤: 크기·흐림 (labelSizes), 하늘 시점이면 작게 + 화면에서 겹치는 이름표는 먼저 놓인 것만 (render.js thinLabels)
func thin_labels(cam: Camera3D, sky: bool) -> void:
	var vis: Array[Label3D] = []
	var first: Label3D = null # c10-fix F1: 관전 따라가기 대상의 이름표 — 겹침 고르기에서 맨 먼저 (바로 옆 사람이 카메라에 더 가까우면 대상 이름표가 사라졌음)
	var follow = View.spectate_target if str(View.mode) == "spectate" else null
	for id in nodes:
		var l: Label3D = nodes[id].label
		if l.visible and nodes[id].root.visible:
			vis.append(l)
			if follow != null and int(id) == int(follow):
				first = l
	var dists := []
	for l in vis:
		dists.append(l.global_position.distance_to(cam.global_position))
	var sizes := Labels.label_sizes(dists)
	var k := float(C.SKY_VIEW.label) if sky else 1.0
	# 화면에서 겹치면 가까운 것만 (하늘 시점은 SKY_VIEW.labelGap, 보통은 이름표 크기 × 배율), UI 판 (View.covers) 뒤면 숨김
	var items := []
	var idx := []
	for i in vis.size():
		var l := vis[i]
		var px: float = WC.LABEL_PIXEL * sizes[i][0] * k
		if not is_equal_approx(l.pixel_size, px): # (Label3D 값은 float32 — 그냥 != 면 늘 다름)
			l.pixel_size = px
		if not is_equal_approx(l.modulate.a, float(sizes[i][1])):
			l.modulate.a = sizes[i][1]
		if cam.is_position_behind(l.global_position):
			continue
		var g: Vector2 = Vector2(C.SKY_VIEW.labelGap[0], C.SKY_VIEW.labelGap[1]) if sky else Vector2(WC.LABEL_GAP[0], WC.LABEL_GAP[1]) * sizes[i][0]
		items.append({"px": cam.unproject_position(l.global_position), "dist": Labels.thin_dist(dists[i], l == first), "gap": g})
		idx.append(i)
	var shown := Labels.thin(items, View.covers)
	for j in idx.size():
		if not shown[j]:
			vis[idx[j]].visible = false


func on_event(e: Dictionary) -> void:
	if e.get("type") == "death":
		_keep_dead(e)
	for id in nodes:
		var b = nodes[id].body
		if b.has_method("on_event"):
			b.on_event(e)
