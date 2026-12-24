# G3 툰·외곽선·테마 (godot/PLAN.md 7절: shaders/ 는 G3, G1·G2 는 preload 해서 부름).
#   const G3 := preload("res://shaders/g3.gd")
#   mesh.material_override = G3.toon_material(Color(...))          # 툰 + 외곽선 (next_pass)
#   G3.set_hemi(...) / G3.add_sun(...)                             # 빛 (테마는 apply_theme 이 부름)
# 화풍은 인쇄 만화 (docs/remake/design.md 4절): 망점 그늘 + px 굵기 먹선 + 망점 하늘. 수치 core/print_config.gd
#   G3.toon_material(색, {"ink": px}) — 먹선 px (720 기준, 기본 2.0, 0 이면 없음)
extends RefCounted

const C := preload("res://core/config.gd")
const Hitch := preload("res://core/hitch.gd")
const Prof := preload("res://core/prof.gd")
const Co := preload("res://core/coords.gd")
const K := preload("res://shaders/g3_config.gd")
const PR := preload("res://core/print_config.gd") # 인쇄 만화 수치 (망점·먹선 px·하늘·블록·바닥)
const TOON := preload("res://shaders/toon.gdshader")
const TOON_ALPHA := preload("res://shaders/toon_alpha.gdshader")
const BASIC := preload("res://shaders/basic.gdshader")
const BASIC_ALPHA := preload("res://shaders/basic_alpha.gdshader")
const OUTLINE := preload("res://shaders/outline.gdshader")
const SKY := preload("res://shaders/sky.gdshader")
const TERRAIN := preload("res://shaders/terrain.gdshader")
const BS := preload("res://shaders/block_style.gd")
const SPROUTS := preload("res://shaders/sprouts.gd")
const BATCH := preload("res://shaders/batch.gd")
const FLAT := preload("res://shaders/flat.gdshader")
const FLOOR := preload("res://shaders/floor.gdshader")
const PIECE := preload("res://shaders/piece.gdshader")
const PIECE_ALPHA := preload("res://shaders/piece_alpha.gdshader")
const HAZARD := preload("res://shaders/hazard.gdshader")
const GAME_LIGHT := preload("res://shaders/game_light.gd")

static var outline_on := true # 설정 '외곽선' (W12): 끄면 툰·블록 재질의 외곽선 next_pass 를 뗌 — 외곽선 그리기 (재질마다 한 번 더) 가 빠짐
static var _outlined: Array = [] # [WeakRef(재질), 붙일 외곽선 재질] — 켜고 끌 때 다시 붙일 목록 (없어진 재질은 그때 뺌)
static var _outline_cache := {} # 키 = 굵기 px → 외곽선 재질 하나 (재질마다 따로 만들던 것을 나눠 씀 — 값이 같음)
static var _globals := {} # 넣은 전역 셰이더 값 (RenderingServer 는 실행 중 읽기가 안 됨 — 테스트·확인용)


# 툰 재질 (three toon({...})). color: Color 또는 0xRRGGBB. opts: map (Texture2D), emissive (Color/숫자), emissive_energy,
# map_repeat (three texture.repeat, 기본 1), map_nearest (three magFilter Nearest), opacity (1 미만이면 투명), vertex_color (bool), color_glow,
# ink (먹선 px, 기본 INK_PX.default, 0 = 없음), outline (false = 먹선 없음 — 예전 이름), dots (망점 세기 0~1, 기본 1), dot_world (점을 면에 붙임 — 판에 박힌 것. 기본은 물체 원점의 화면 자리)
static func toon_material(color = Color.WHITE, opts := {}) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	var c := _col(color)
	var a: float = opts.get("opacity", 1.0)
	m.shader = TOON if a >= 1.0 else TOON_ALPHA
	m.set_shader_parameter("albedo", Color(c.r, c.g, c.b, a))
	m.set_shader_parameter("toon_steps", K.TOON_STEPS)
	if opts.has("map"):
		m.set_shader_parameter("albedo_tex", opts.map)
		m.set_shader_parameter("use_tex", true)
		m.set_shader_parameter("uv_scale", Vector2.ONE * float(opts.get("map_repeat", 1.0)))
		m.set_shader_parameter("tex_nearest_mag", opts.get("map_nearest", false))
	if opts.has("emissive"):
		m.set_shader_parameter("emissive", _col(opts.emissive))
	m.set_shader_parameter("emissive_energy", opts.get("emissive_energy", 1.0))
	m.set_shader_parameter("use_vertex_color", opts.get("vertex_color", false))
	m.set_shader_parameter("color_glow", opts.get("color_glow", 0.0))
	m.set_shader_parameter("dots", float(opts.get("dots", 1.0)))
	m.set_shader_parameter("dot_world", bool(opts.get("dot_world", false)))
	m.set_shader_parameter("holed", bool(opts.get("holed", opts.get("dot_world", false)))) # 판에 박힌 것은 카메라와 몸 사이에서 둥글게 뚫림
	m.set_shader_parameter("hz_tint", opts.get("hz_tint", false)) # 위험에 잠기면 물들임 (블록·바닥 재질만)
	if a < 1.0:
		m.render_priority = 1
	var ink := float(opts.get("ink", PR.INK_PX.default)) if opts.get("outline", true) else 0.0
	if ink > 0.0 and a >= 1.0:
		attach_outline(m, shared_ink(ink))
	return m


# 빛 안 받는 몸 조각 재질 (three MeshBasicMaterial: 눈 흰자·눈동자·빛나는 조각 — shaders/basic_common.gdshaderinc). 색은 예전 빛 안 받는 표준 재질과 같음.
# c8-fix F2: 가까운 몸 깎기 (near_cut) 를 툰 몸과 같이 받게 셰이더 재질로 — near_cut 은 기본 0 (끔), 몸 재질처럼 chars/baked_look.gd style 이 넣음.
# color: Color 또는 0xRRGGBB (알파 포함). opts: alpha (반투명 갈래 — 유령화·무적·opacity < 1), vertex_color (색은 정점 색 × color)
static func basic_material(color = Color.WHITE, opts := {}) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = BASIC_ALPHA if opts.get("alpha", false) else BASIC
	m.set_shader_parameter("albedo", _col(color))
	m.set_shader_parameter("use_vertex_color", opts.get("vertex_color", false))
	return m


static func is_basic(m) -> bool:
	return m is ShaderMaterial and ((m as ShaderMaterial).shader == BASIC or (m as ShaderMaterial).shader == BASIC_ALPHA)


# 먹선만 (뒤집은 껍데기). 다른 셰이더 재질 next_pass 로 붙여도 됨. px: 화면 높이 720 기준 굵기
static func ink_material(px: float = PR.INK_PX.default, min_px: float = PR.INK_MIN.default) -> ShaderMaterial:
	var o := ShaderMaterial.new()
	o.shader = OUTLINE
	o.set_shader_parameter("ink_px", px)
	o.set_shader_parameter("ink_min", min_px)
	o.set_shader_parameter("line_color", PR.INK)
	return o


# 나눠 쓰는 먹선 재질 (굵기마다 하나)
static func shared_ink(px: float = PR.INK_PX.default) -> ShaderMaterial:
	var key := "%.3f" % px
	if not _outline_cache.has(key):
		_outline_cache[key] = ink_material(px)
	return _outline_cache[key]


# 예전 굵기 값 (C.OUTLINE_THICKNESS = 기본 굵기) 으로 부르는 쪽: 기본 px 에 대한 배율로 바꿔 줌
static func outline_material(thickness: float = C.OUTLINE_THICKNESS) -> ShaderMaterial:
	return ink_material(PR.INK_PX.default * thickness / C.OUTLINE_THICKNESS)


static func shared_outline(thickness: float = C.OUTLINE_THICKNESS, _no_fog := false) -> ShaderMaterial:
	return shared_ink(PR.INK_PX.default * thickness / C.OUTLINE_THICKNESS)


# 몸 먹선: 원본의 사본 — 사람 굵기 (INK_PX.person, 멀어도 INK_MIN.person 까지만 가늘어짐) + 가까운 몸 깎기. 원본마다 하나 (나눠 씀)
static var _far_cache := {}
static var _far_uncut := {}


# cut 거짓 (c8-fix F3) = 가까운 몸 깎기를 안 받는 사본 (승자 클로즈업·셀카 대상 몸: body.set_near_cut_off — 몸 재질만 0 으로 하면 0.9 m 안에서 선이 다 빠진 몸이 됨). 이것도 원본마다 하나
static func far_outline(o: Material, cut := true) -> Material:
	var cache: Dictionary = _far_cache if cut else _far_uncut
	var id := o.get_instance_id()
	if not cache.has(id):
		var d := o.duplicate() as ShaderMaterial
		d.set_shader_parameter("ink_px", PR.INK_PX.person)
		d.set_shader_parameter("ink_min", PR.INK_MIN.person)
		if cut:
			d.set_shader_parameter("near_cut", K.NEAR_CUT) # c8-u3: 몸 화소가 빠지는 자리 (눈앞) 에서 껍질도 같이 빠짐. 원본 (블록·아이템과 나눠 쓰는 공용 외곽선) 은 0 그대로
			d.set_shader_parameter("near_shell", K.NEAR_CUT_SHELL)
		cache[id] = d
	return cache[id]


# 먹선 거리 전역 값 (WC.OUTLINE_FAR): x = 가늘어지기 시작, y = 가장 가는 거리 (재질마다 ink_min), z = 안 씀 (예전 배율). y = 0 이면 안 줄임
static func set_outline_far(from: float, gone: float, min_k: float) -> void:
	_set_global("g3_outline_far", Vector3(from, gone, min_k))


# 재질에 외곽선을 붙임 (설정 '외곽선' 이 꺼져 있으면 붙일 것만 기억) — set_outline_on 이 나중에 켜고 끔
static func attach_outline(m: Material, o: Material) -> void:
	o = hole_ink(m, o)
	m.next_pass = o if outline_on else null
	_outlined.append([weakref(m), o])
	if _outlined.size() > _outlined_limit:
		_outlined_limit = _prune(_outlined) # W37: 사라진 재질 기록 정리 (_track 과 같은 까닭)


# 뚫리는 재질 (블록·맵) 의 먹선: 면과 같은 자리에서 같이 빠지는 사본 (shaders/hole.gdshaderinc). 원본·종류마다 하나. 다른 재질이면 그대로
static var _hole_inks := {}


static func hole_ink(m: Material, o: Material) -> Material:
	var sm := m as ShaderMaterial
	if sm == null or not o is ShaderMaterial or (o as ShaderMaterial).shader != OUTLINE:
		return o
	var kind := 1 if sm.shader == PIECE else 2 if sm.get_shader_parameter("holed") == true else 0
	if kind == 0 or int(o.get_shader_parameter("hole") if o.get_shader_parameter("hole") != null else 0) == kind:
		return o
	var key := [o.get_instance_id(), kind]
	if not _hole_inks.has(key):
		var d := o.duplicate() as ShaderMaterial
		d.set_shader_parameter("hole", kind)
		_hole_inks[key] = d
	return _hole_inks[key]


# 이미 만든 재질을 뚫리게 (날아가는 벽·건축가 상자처럼 판에 안 박힌 툰 재질)
static func set_holed(m: Material) -> void:
	if not m is ShaderMaterial or (m as ShaderMaterial).shader != TOON:
		return
	(m as ShaderMaterial).set_shader_parameter("holed", true)
	for e in _outlined:
		if e[0].get_ref() == m:
			e[1] = hole_ink(m, e[1])
			m.next_pass = e[1] if outline_on else null


# 설정 '외곽선' (View.settings.outline, World 가 부름): 만든 재질 전부에 곧바로
static func set_outline_on(on: bool) -> void:
	outline_on = on
	var keep := []
	for e in _outlined:
		var m = e[0].get_ref()
		if m == null:
			continue
		(m as Material).next_pass = e[1] if on else null
		keep.append(e)
	_outlined = keep


# 외곽선 끄기 (JS noOutline: 하늘·용암·그림자 판·파편 등)
static func no_outline(m: Material) -> Material:
	m.next_pass = null
	for e in _outlined:
		if e[0].get_ref() == m:
			_outlined.erase(e)
			break
	return m


# 외곽선 켜기·끄기 (설정 '외곽선'): 재질들에 한 번에
static func set_outline(mats: Array, on: bool) -> void:
	for m in mats:
		if m is ShaderMaterial and (m.shader == TOON or m.shader == TOON_ALPHA):
			m.next_pass = outline_material() if on else null


# 하늘빛 (three HemisphereLight(sky, ground, intensity)) — 툰 셰이더 전역 값
static func set_hemi(sky, ground, intensity: float) -> void:
	var s := _col(sky).srgb_to_linear()
	var g := _col(ground).srgb_to_linear()
	_set_global("g3_hemi_sky", Vector3(s.r, s.g, s.b))
	_set_global("g3_hemi_ground", Vector3(g.r, g.g, g.b))
	_set_global("g3_hemi_energy", intensity)


# 해 (three DirectionalLight(color, intensity), 게임 좌표 방향 dir = 해가 있는 쪽). 색·세기는 툰 셰이더 전역 값 g3_sun (선형),
# 고도 빛은 방향·그림자만 (세기 1 — 툰 셰이더는 LIGHT_COLOR 를 안 씀, 색 공간 주석 toon_common.gdshaderinc)
static func set_sun(sun: DirectionalLight3D, color, intensity: float, dir: Array) -> void:
	var c := _col(color).srgb_to_linear()
	_set_global("g3_sun", Vector3(c.r, c.g, c.b) * intensity)
	_set_global("g3_sun_on", 1.0 if intensity > 0.0 and sun.visible else 0.0)
	sun.light_color = Color.WHITE
	sun.light_energy = 1.0
	var d := Co.gxyz(float(dir[0]), float(dir[1]), float(dir[2])).normalized()
	sun.look_at_from_position(Vector3.ZERO, -d, Vector3.UP if absf(d.y) < 0.99 else Vector3.FORWARD)
	sun.shadow_bias = PR.SUN_BIAS
	sun.shadow_normal_bias = PR.SUN_NORMAL_BIAS
	sun.shadow_blur = PR.SUN_BLUR


# ===== 하늘·해 =====
# world (G1 의 World Node3D) 아래 'G3Env' 하나에 WorldEnvironment·해 DirectionalLight3D·하늘 구를 만들어 둠 (있으면 값만 바꿈).
# 인쇄 만화: 하늘·해는 맵과 상관없이 하나 (PR.SKY_LOOK·PR.SUN_DIR), 안개 없음. 해 색·하늘빛 전역 값 (g3_sun·g3_hemi_*) 은 대기실·타이틀 무대가 아직 읽어서 테마 값을 넣어 둠 (망점 재질은 안 씀)
# theme_id: config WORLD_MAP_THEME[map.id] (없으면 null)
static func apply_theme(world: Node3D, theme_id, _low_arg = null) -> void:
	var env := _env_node(world)
	var tune := preload("res://world/theme_tune.gd")
	var L = tune.theme(theme_id) if C.WORLD_THEMES.has(theme_id) else null
	var sun_col = L.sunColor if L != null else C.SUN_COLOR
	var sun_int: float = L.sunIntensity if L != null else K.SUNSET_SUN
	var hemi: Array = L.hemi if L != null else K.SUNSET_HEMI
	var m: ShaderMaterial = (env.get_node("Sky") as MeshInstance3D).material_override
	var S: Dictionary = PR.SKY_LOOK
	m.set_shader_parameter("base_col", S.base)
	m.set_shader_parameter("dot_col", S.dot)
	m.set_shader_parameter("dot_px", S.px)
	m.set_shader_parameter("dot_h", Vector4(S.gain, S.h[0], S.h[1], S.r))
	m.set_shader_parameter("dot_aa", S.aa)
	(env.get_node("Env") as WorldEnvironment).environment.background_color = S.base
	env.set_meta("g3_theme_ver", int(env.get_meta("g3_theme_ver", 0)) + 1)
	set_hemi(hemi[0], hemi[1], float(hemi[2]))
	set_sun(env.get_node("Sun"), sun_col, sun_int, PR.SUN_DIR)
	set_fog(S.base, 0.0, 0.0)
	env.set_meta("theme", theme_id)


# 안개 전역 값 — 빛 안 받는 먼 배경 (flat.gdshader) 만 읽음. 판은 끔 (far 0)
static func set_fog(color, near: float, far: float) -> void:
	_set_global("g3_fog_color", _lin3(color))
	_set_global("g3_fog_near", near)
	_set_global("g3_fog_far", far)


# 판 크기가 바뀌면 (G1): 하늘 구 가운데·그림자 거리 (JS render.js setField: 하늘 구는 판 가운데, 그림자 상자는 판 대각선 + 여백)
static func set_field(world: Node3D, w: float, d: float) -> void:
	var env := _env_node(world)
	env.get_node("Sky").position = Co.gxyz(w / 2.0, d / 2.0, 0.0)
	var sun: DirectionalLight3D = env.get_node("Sun")
	sun.directional_shadow_max_distance = sqrt(w * w + d * d) / 2.0 + K.SHADOW_REACH_PAD * 4.0


# 판 크기로 정한 그림자 거리 (set_field 와 같은 식)
static func shadow_full(w: float, d: float) -> float:
	return sqrt(w * w + d * d) / 2.0 + K.SHADOW_REACH_PAD * 4.0


# W32: 그림자 거리를 판 크기 값 (shadow_full) 이하로 줄여 적용 (world.gd 가 카메라 자리로 정함 — world/shadow_calc.gd reach)
static func set_shadow_reach(world: Node3D, dist: float) -> void:
	(_env_node(world).get_node("Sun") as DirectionalLight3D).directional_shadow_max_distance = dist


# 그림자 켜기·끄기 (JS 대기 화면 설정 '그림자', render.js setShadows)
static func set_shadows(world: Node3D, on: bool) -> void:
	(_env_node(world).get_node("Sun") as DirectionalLight3D).shadow_enabled = on


static func shadow_map_size(web: bool) -> int:
	return int(PR.SHADOW_MAP["web" if web else "pc"])


static func _env_node(world: Node3D) -> Node3D:
	var env: Node3D = world.get_node_or_null("G3Env")
	if env:
		return env
	env = Node3D.new()
	env.name = "G3Env"
	world.add_child(env)
	var we := WorldEnvironment.new()
	we.name = "Env"
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color.BLACK # 하늘빛은 툰 셰이더 (g3_hemi_*)
	e.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	e.fog_enabled = false # 안개는 툰 셰이더 (three 와 같은 smoothstep)
	we.environment = e
	env.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	RenderingServer.directional_shadow_atlas_set_size(shadow_map_size(OS.has_feature("web")), true) # 고도 기본 4096
	sun.directional_shadow_max_distance = K.SHADOW_MAX_DISTANCE
	env.add_child(sun)
	var dome := MeshInstance3D.new()
	dome.name = "Sky"
	var sm := SphereMesh.new()
	sm.radius = K.SKY_RADIUS
	sm.height = K.SKY_RADIUS * 2.0
	sm.radial_segments = 32
	sm.rings = 16
	dome.mesh = sm
	var mat := ShaderMaterial.new()
	mat.shader = SKY
	mat.render_priority = -100
	dome.material_override = mat
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	env.add_child(dome)
	return env


static func _lin3(c) -> Vector3:
	var l := _col(c).srgb_to_linear()
	return Vector3(l.r, l.g, l.b)


# 전역 셰이더 값 (project.godot [shader_globals] 에 g3_* 로 등록됨)
static func _set_global(name: String, value) -> void:
	_globals[name] = value
	RenderingServer.global_shader_parameter_set(name, value)


static func global_value(name: String):
	return _globals.get(name)


static func _col(c) -> Color:
	if c is Color:
		return c
	var i := int(c)
	return Color8((i >> 16) & 0xff, (i >> 8) & 0xff, i & 0xff)


# ---- 지형 블록 (JS client/blocks.js, world.js 의 tfOn 블록). G1 이 지형 칸 (값 1) 만 MultiMesh 하나로:
#   mesh = G3.terrain_mesh(id), material_override = G3.terrain_material(id, low), use_custom_data = true,
#   custom_data = G3.terrain_custom(grid, w, d, h, skip) 의 n 번째 (순서 z → y → x, 지형 칸만, skip 칸 뺌), 칸 자리 Co.gxyz(x+.5, y+.5, z+.5)
# 테마에 지형 스타일이 없으면 셋 다 null (예전처럼 칸 색 블록)
static func terrain_style(theme_id):
	var t = C.WORLD_THEMES.get(theme_id) if theme_id != null else null
	return BS.style(t.terrain) if t != null and t.has("terrain") else null


static func terrain_mesh(theme_id) -> Mesh:
	var s = terrain_style(theme_id)
	if s == null:
		return null
	var m := BoxMesh.new()
	var k := int(s.segs) - 1
	m.subdivide_width = k
	m.subdivide_height = k
	m.subdivide_depth = k
	return m


static func terrain_material(theme_id, low_arg = null) -> ShaderMaterial:
	var low := _low(low_arg)
	var s = terrain_style(theme_id)
	if s == null:
		return null
	var m := ShaderMaterial.new()
	m.shader = TERRAIN
	var mean := Vector3.ZERO
	for t in s.tints:
		mean += _lin3(t) / 3.0
	for i in 3:
		var c := _lin3(s.tints[i])
		m.set_shader_parameter("tf_tint%d" % i, Vector3(c.x / maxf(mean.x, 0.02), c.y / maxf(mean.y, 0.02), c.z / maxf(mean.z, 0.02)))
	var brick: Array = s.brick if s.brick != null else [1, 1, 0, 0]
	var p := {
		"tf_top": _lin3(s.top), "tf_side": _lin3(s.side), "tf_rim": _lin3(s.rim), "tf_glow": _lin3(s.get("glow") if s.get("glow") != null else 0),
		"tf_disp": 0.0 if low else float(s.disp), "tf_chamfer": _v2(s.chamfer), "tf_step": 0.0 if low else float(s.step),
		"tf_blotch": _v2(s.blotch), "tf_edge": float(s.edge), "tf_height": _v2(s.height), "tf_vein": float(s.get("veins", 0.0)),
		"tf_vein_scale": float(s.get("veinScale", 1.0)), "tf_mottle": float(s.get("mottle", 0.0)), "tf_wear": float(s.get("wear", 0.0)),
		"tf_top_lift": float(s.get("topLift", 1.0)), "tf_grid": _v2(s.grid), "tf_lip": float(s.lip), "tf_strata": _v2(s.strata),
		"tf_brick": Vector4(brick[0], brick[1], brick[2], brick[3]), "tf_sheen": float(s.sheen), "tf_side_shade": float(s.sideShade),
		"tf_ao": float(s.ao), "tf_hi": float(s.hi), "tf_self": float(s.selfLight),
	}
	for k in p:
		m.set_shader_parameter(k, p[k])
	_track(m, func(l): return terrain_material(theme_id, l))
	return m


static func terrain_custom(grid: PackedByteArray, w: int, d: int, h: int, skip: Dictionary = {}) -> PackedColorArray:
	var t := Prof.now()
	var r := BS.cell_looks(grid, w, d, h, skip)
	Prof.add("G3 지형 칸 값 (cell_looks)", t)
	return r


static func _v2(a) -> Vector2:
	return Vector2(float(a[0]), float(a[1]))


# ---- 튀어나온 조각 (JS BlockDecor, sprouts.gd). 테마에 sprout 없으면 null. 격자 바뀔 때마다 sprout_update (그래픽 낮춤이면 비움)
static func sprout_node(theme_id) -> Node3D:
	var s = terrain_style(theme_id)
	if s == null or s.sprout == null:
		return null
	var t: Dictionary = C.WORLD_THEMES[theme_id]
	var pal: Array = t.glow if t.get("glow") is Array else ([s.glow] if s.get("glow") != null else [])
	var n = SPROUTS.new()
	n.name = "G3Sprouts"
	n.setup(s, pal, toon_material)
	return n


static func sprout_update(node: Node3D, grid: PackedByteArray, w: int, d: int, h: int, skip: Dictionary = {}, low_arg = null) -> void:
	var low := _low(low_arg)
	if node:
		var t := Prof.now()
		node.set_meta("g3_last", [grid, w, d, h, skip]) # set_low 이 다시 깔 때
		node.refresh(grid, w, d, h, skip, low)
		Prof.add("G3 튀어나온 조각 다시 깔기", t)


# ---- 몸 묶기 (JS batch.js, batch.gd): body 아래 G3 툰 조각을 SkinnedMesh 하나로 (툰 1 + 외곽선 1). outline: 외곽선 붙임
static func batch_mesh(body: Node3D, outline := true) -> Node3D:
	var b = BATCH.new()
	b.name = "G3Batch"
	body.add_child(b)
	b.build(body, toon_material(Color.WHITE, {"vertex_color": true, "outline": outline}))
	return b


# ---- 떠 있는 섬·먼 배경 (G1 world/scenery.gd make_mat 이 부름): opts vertex_color (꼭짓점 색 선형), outline, emissive (선형 Color), unshaded, no_fog
static func scenery_material(opts: Dictionary) -> Material:
	if opts.get("unshaded", false):
		var m := ShaderMaterial.new()
		m.shader = FLAT
		m.set_shader_parameter("use_vertex_color", opts.get("vertex_color", true))
		m.set_shader_parameter("no_fog", opts.get("no_fog", false))
		return m
	var o := {"vertex_color": opts.get("vertex_color", false), "outline": opts.get("outline", true), "ink": float(opts.get("ink", PR.INK_PX.city)), "dots": float(opts.get("dots", 1.0))}
	var t := toon_material(Color.WHITE, o)
	t.set_shader_parameter("vertex_color_linear", true)
	if opts.has("emissive"):
		t.set_shader_parameter("emissive", (opts.emissive as Color).linear_to_srgb())
	return t


# ---- 바닥 판: BoxMesh 하나에 이것 하나 (윗면 칸 체크 + 칸 줄, 옆면 rim). 테마가 없으면 (옥상) 크림색 타일 PR.FLOOR, 있으면 그 테마 두 색
static func floor_material(theme_id) -> ShaderMaterial:
	var t = C.WORLD_THEMES.get(theme_id) if theme_id != null else null
	var f: Dictionary = t.floor if t != null and t.has("floor") else PR.FLOOR
	var m := ShaderMaterial.new()
	m.shader = FLOOR
	m.set_shader_parameter("f_a", _col(f.a))
	m.set_shader_parameter("f_b", _col(f.b))
	m.set_shader_parameter("f_rim", _col(f.rim))
	var lc := _col(PR.FLOOR.line)
	lc.a = PR.FLOOR.line_a
	m.set_shader_parameter("f_line", lc)
	m.set_shader_parameter("f_line_px", PR.FLOOR.line_px)
	m.set_shader_parameter("dots", PR.FLOOR.dots)
	return m


# ---- 테트리미노 칸: 원색 상자 (docs/remake/design.md 4절). 맵 테마와 상관없이 하나
#   mm.mesh = G3.print_piece_mesh(low) · material_override = G3.print_piece_material({transparent, opacity, ink})
#   칸 색은 인스턴스 색 (MultiMesh use_colors, sRGB, 알파는 transparent 일 때 곱함) = G3.PIECE_COLORS[모양 글자] (0xRRGGBB)
const PIECE_COLORS: Dictionary = PR.PIECE
static var _piece_mesh: ArrayMesh = null


# 옛 이름 (타이틀 장면이 아직 씀): 테마별 조각 표
static func piece_spec(theme_id) -> Dictionary:
	var s := {"style": "toy", "shape": "round", "segs": 2, "fresnel": 0.0, "crack": 0.0, "accent": [0xffffff, 0xffffff], "opacity": 1.0}
	s.merge(C.PIECE_LOOK, true)
	s.colors = C.SHAPE_COLORS.duplicate()
	var t = C.WORLD_THEMES.get(theme_id) if theme_id != null else null
	if t != null and t.has("piece"):
		var cols: Dictionary = s.colors
		s.merge(t.piece, true)
		cols.merge(t.piece.get("colors", {}), true)
		s.colors = cols
	return s


static func piece_colors(_theme_id = null) -> Dictionary:
	return PIECE_COLORS


static func piece_mesh(_theme_id = null, low_arg = null) -> ArrayMesh:
	return print_piece_mesh(low_arg)


# opts: transparent, opacity, outline (false = 먹선 없음), ink
static func piece_material(_theme_id = null, _low_arg = null, opts := {}) -> ShaderMaterial:
	var o := {"transparent": opts.get("transparent", false), "opacity": opts.get("opacity", 1.0), "ink": opts.get("ink", PR.INK_PX.piece)}
	if not opts.get("outline", true):
		o.ink = 0.0
	return print_piece_material(o)


# 블록 칸 상자: 삼각형 12개. UV = 면 안 자리 (0~1), UV2.x = 1 윗면 · 0 옆면 · -1 아랫면, 법선 = 가운데에서 바깥 (먹선 껍질이 모서리에서 안 벌어지게 — 면 법선은 셰이더가 화면 미분으로).
# low 여도 같은 모양 (이미 가장 가벼움)
static func print_piece_mesh(_low_arg = null) -> ArrayMesh:
	if _piece_mesh != null:
		return _piece_mesh
	var h: float = PR.BLOCK.size / 2.0
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var idx := PackedInt32Array()
	for f in [[Vector3.UP, Vector3.RIGHT], [Vector3.DOWN, Vector3.RIGHT], [Vector3.RIGHT, Vector3.FORWARD], [Vector3.LEFT, Vector3.BACK], [Vector3.BACK, Vector3.RIGHT], [Vector3.FORWARD, Vector3.LEFT]]:
		var n: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v := n.cross(u) # 면을 바깥에서 볼 때 u 오른쪽 · v 위
		var i0 := pos.size()
		for q in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
			var p: Vector3 = (n + u * (q.x * 2.0 - 1.0) + v * (q.y * 2.0 - 1.0)) * h
			pos.append(p)
			nrm.append(p.normalized())
			uv.append(q)
			uv2.append(Vector2(n.y, 0.0))
		idx.append_array([i0, i0 + 2, i0 + 1, i0, i0 + 3, i0 + 2]) # 고도 앞면 = 시계 방향
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = pos
	arr[Mesh.ARRAY_NORMAL] = nrm
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	arr[Mesh.ARRAY_INDEX] = idx
	_piece_mesh = ArrayMesh.new()
	_piece_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return _piece_mesh


# opts: transparent (알파 = opacity × 인스턴스 색 a, 그림자 안 드리움), opacity, ink (먹선 px, 기본 떨어지는 블록 2.8, 0 = 없음), panel (false = 안쪽 판 없음)
static func print_piece_material(opts := {}) -> ShaderMaterial:
	var B: Dictionary = PR.BLOCK
	var m := ShaderMaterial.new()
	var tr: bool = opts.get("transparent", false)
	var ink := float(opts.get("ink", PR.INK_PX.piece))
	m.shader = PIECE_ALPHA if tr else PIECE
	m.set_shader_parameter("opacity", float(opts.get("opacity", 1.0)))
	m.set_shader_parameter("edge_px", (ink if ink > 0.0 else PR.INK_PX.stack) / 2.0) # 맞닿은 칸 둘이 반씩
	m.set_shader_parameter("ink_col", PR.INK)
	m.set_shader_parameter("panel", Vector4(B.panel if opts.get("panel", true) else 0.6, B.top, B.side, B.side_k))
	m.set_shader_parameter("panel_line", Vector4(B.panel_px, B.panel_a, B.cell_px[0], B.cell_px[1]))
	m.set_shader_parameter("hz_tint", true)
	if not tr and ink > 0.0:
		attach_outline(m, shared_ink(ink))
	return m


# ---- 상승하는 위험 (JS client/hazard.js). G1 world/hazard_view.gd 가 부름:
#   표면 두 판: near = MeshInstance (mesh = hazard_mesh(false, low), 자리 = 필드 가운데 표면 높이, 크기 = 필드 + 둘레 HZ_MARGIN×2 로 scale)
#              far  = MeshInstance (mesh = hazard_mesh(true, low), 자리 = 필드 가운데 표면 높이, scale 1)
#   재질 = hazard_material(theme_id, low, far) 둘 — 매 프레임 hazard_update([near_mat, far_mat], world, {...}) 로 같은 값
#   잠긴 블록 물들임은 전역 값이라 hazard_update 가 함께 (지형·바닥·칸 재질은 늘, toon_material 은 opts hz_tint = true 인 것만)
const HZ_STYLE := {"water": 0, "lava": 1, "swamp": 2, "energy": 3, "storm": 4}
const HZ_MARGIN := 6 # world/hazard_field.gd MARGIN (JS HAZARD_MARGIN)


static func hazard_look(theme_id) -> Dictionary:
	var t = C.WORLD_THEMES.get(theme_id) if theme_id != null else null
	return t.hazard if t != null and t.has("hazard") else C.WORLD_THEMES[C.HAZARD_FALLBACK].hazard


static func hazard_mesh(far: bool, low_arg = null) -> PlaneMesh:
	var low := _low(low_arg)
	var m := PlaneMesh.new()
	var seg: int = int(C.HAZARD_FAR_SEG) if far else int(K.HAZARD_SEG[1 if low else 0])
	m.size = Vector2.ONE * (2.0 * C.HAZARD_FAR_SIZE if far else 1.0)
	m.subdivide_width = seg - 1
	m.subdivide_depth = seg - 1
	return m


static func hazard_material(theme_id, low_arg = null, far := false) -> ShaderMaterial:
	var low := _low(low_arg)
	var L := hazard_look(theme_id)
	var m := ShaderMaterial.new()
	m.shader = hazard_shader(HZ_STYLE.get(L.style, 1), far, not low)
	m.render_priority = 1 # JS renderOrder 1: 블록 뒤에
	m.set_shader_parameter("HZ_CURVE_FROM", C.HAZARD_CURVE_FROM)
	m.set_shader_parameter("HZ_CURVE", C.HAZARD_CURVE)
	m.set_shader_parameter("HZ_NOISE_WAVE", C.HAZARD_NOISE_WAVE)
	m.set_shader_parameter("HZ_SHIMMER_N", C.HAZARD_SHIMMER_NORMAL)
	m.set_shader_parameter("HZ_FOG_MIX", C.HAZARD_FOG_MIX)
	for k in ["deep", "mid", "shallow", "foam"]:
		m.set_shader_parameter("u" + k.capitalize(), _lin3(L[k]))
	m.set_shader_parameter("uAlpha", _v2(L.alpha))
	m.set_shader_parameter("uReflect", float(L.reflect))
	m.set_shader_parameter("uDepthFade", float(L.depthFade))
	m.set_shader_parameter("uMargin", float(HZ_MARGIN))
	m.set_meta("hz_low", low)
	m.set_meta("hz_theme", theme_id)
	_track(m, func(l): return hazard_material(theme_id, l, far))
	return m


# 갈래마다 셰이더 하나 (STYLE·FAR·SHIMMER #define, 한 번 만들면 다시 씀)
static var _hz_shaders := {}


static func hazard_shader(style: int, far: bool, shimmer: bool) -> Shader:
	var key := "%d%d%d" % [style, int(far), int(shimmer)]
	if not _hz_shaders.has(key):
		var sh := Shader.new()
		sh.code = "shader_type spatial;\n#define STYLE %d\n#define FAR %d\n#define SHIMMER %d\n#include \"res://shaders/hazard.gdshaderinc\"\n" % [style, int(far), int(shimmer)]
		_hz_shaders[key] = sh
	return _hz_shaders[key]


# 닿는 곳 거리 표 (world/hazard_field.gd field() 결과) → 그림 (r = 거리/3, g = (바닥+10)/40, JS uploadField 그대로)
static func hazard_field_texture(f: Dictionary) -> ImageTexture:
	var nx: int = f.nx
	var ny: int = f.ny
	if f.has("bytes"): # W17: field() 가 같은 값을 미리 만들어 둠 (화소 15k 를 GDScript 로 돌던 4ms)
		return ImageTexture.create_from_image(Image.create_from_data(nx, ny, false, Image.FORMAT_RGBA8, f.bytes))
	var data := PackedByteArray()
	data.resize(nx * ny * 4)
	for i in nx * ny:
		data[i * 4] = roundi(f.dist[i] / 3.0 * 255.0)
		data[i * 4 + 1] = roundi(clampf((f.ground[i] + 10.0) / 40.0, 0.0, 1.0) * 255.0)
		data[i * 4 + 3] = 255
	return ImageTexture.create_from_image(Image.create_from_data(nx, ny, false, Image.FORMAT_RGBA8, data))


# 매 프레임. p: {on, time (초, 화면 시계), z (표면), pulse (0..1, 차오름 번쩍 — JS HAZARD_PULSE_DECAY 로 줄임),
#   bulge: Vector4 (발 밑 들썩 x, y, 세기, 0 — 게임 좌표), field: field() 결과 (바뀔 때만 주면 됨), rings: far_rings() 결과 [{x, y, r}]}
static func hazard_update(mats: Array, _world: Node3D, p: Dictionary) -> void:
	var on: bool = p.get("on", false)
	var theme_id = mats[0].get_meta("hz_theme") if mats.size() and mats[0].has_meta("hz_theme") else null # 테마 없음 (메뉴의 예전 노을) 이면 meta 가 null 로 지워져 있음 (get_meta 기본값 null 은 오류)
	var L := hazard_look(theme_id)
	var t: float = p.get("time", 0.0)
	var zs: float = p.get("z", -99.0)
	# 잠긴 블록 물들임 (전역)
	_set_global("g3_hz", Vector4(zs, float(L.tintDepth), float(L.band[1]) * (0.85 + 0.15 * sin(t * 5.0)), 1.0 if on else 0.0))
	_set_global("g3_hz_tint", _lin3(L.tint))
	_set_global("g3_hz_band", _lin3(L.band[0]))
	_set_global("g3_hz_mode", 1.0 if L.band[2] else 0.0)
	if not on:
		return
	var tex = hazard_field_texture(p.field) if p.has("field") else null
	var rings: Array = p.get("rings", [])
	var ring_v: Array[Vector4] = []
	for i in 16:
		ring_v.append(Vector4(rings[i].x, rings[i].y, rings[i].r, 1.0) if i < rings.size() else Vector4.ZERO)
	for m: ShaderMaterial in mats:
		var low: bool = m.get_meta("hz_low", false)
		m.set_shader_parameter("uTime", t)
		m.set_shader_parameter("uZ", zs)
		m.set_shader_parameter("uPulse", p.get("pulse", 0.0))
		m.set_shader_parameter("uWave", Vector2(float(L.wave[0]) * (0.5 if low else 1.0), float(L.wave[1])))
		m.set_shader_parameter("uBulge", p.get("bulge", Vector4.ZERO))
		m.set_shader_parameter("uRings", ring_v if not low else [])
		m.set_shader_parameter("uFog", global_value("g3_fog_color"))
		m.set_shader_parameter("uFogRange", Vector3(global_value("g3_fog_near"), global_value("g3_fog_far"), C.HAZARD_FAR_SIZE))
		m.set_shader_parameter("uHorizon", _lin3(PR.SKY_LOOK.base)) # 먼 가장자리·비침 = 하늘 바탕색
		m.set_shader_parameter("uSky", _lin3(PR.SKY_LOOK.base))
		m.set_shader_parameter("uSunDir", Vector3(PR.SUN_DIR[0], PR.SUN_DIR[1], PR.SUN_DIR[2]).normalized())
		if tex:
			m.set_shader_parameter("uField", tex)
			m.set_shader_parameter("uFieldRect", Vector4(p.field.x0, p.field.y0, p.field.w, p.field.d))


# ---- 판 빛 (JS game-light.js, game_light.gd): world 아래 "G3Light" 하나
static func game_light(world: Node3D) -> Node3D:
	var n = world.get_node_or_null("G3Light")
	if n:
		return n
	n = GAME_LIGHT.new()
	n.name = "G3Light"
	n.low = low
	world.add_child(n)
	return n



# ---- 그래픽 낮춤 한데 묶기 (설정 lowGfx 하나 = JS render.js setLowGfx): G3.low 가 기준, low 인자를 안 주면 이 값.
# set_low(world, on): 이미 만든 G3 재질 (지형·칸·위험) 을 그 자리에서 낮은 판 값으로, 튀어나온 조각 비움/다시, 판 빛 끔, 그림자 끔.
# 모양이 다른 것 (칸 모양 low = 둥근 상자·위험 판 격자 수) 은 G1 이 world 를 다시 깔 때 (apply_theme) 새로 받음 — JS 도 setPieceLook 으로 다시 만듦
static var low := false
static var _mats: Array = [] # [WeakRef 재질, Callable(low) → 같은 설정의 새 재질]
static var _sprouts: Array = [] # WeakRef 조각 노드


# W50: 끝낼 때 정적 목록·캐시를 비움. _mats 의 Callable (람다) 이 이 스크립트를 쥐고 있어 종료 때 'g3.gd 가 아직 쓰임 · 누수 객체' 로 남던 것 (world._exit_tree 가 부름)
static func clear_static() -> void:
	_hole_inks = {}
	_mats = []
	_outlined = []
	_sprouts = []
	_outline_cache = {}
	_far_cache = {}
	_far_uncut = {}
	_piece_mesh = null
	_hz_shaders = {}
	_stencil_toon = null


static func _low(arg) -> bool:
	return low if arg == null else bool(arg)


# W37: 몸·판마다 재질을 새로 만드는데 (방마다 8명 × 재질 10~30개) 목록은 set_low 때만 정리돼서 판마다 WeakRef·Callable 이 쌓이던 것 (몸 하나 만들고 지울 때마다 객체 +10~29, 긴 판 누수) →
# 목록이 한계를 넘으면 사라진 재질만 제자리에서 버림 (set_low 도는 중엔 건드리지 않음 — 거기서 pop_back 으로 맨 뒤 둘을 뺌). 한계는 살아 있는 수의 두 배 (최소 512)
static var _mats_busy := false
static var _mats_limit := 512
static var _outlined_limit := 512


static func _prune(list: Array) -> int:
	var live := list.filter(func(e): return e[0].get_ref() != null)
	list.clear()
	list.append_array(live)
	return maxi(512, live.size() * 2)


static func _track(m: ShaderMaterial, make: Callable) -> void:
	_mats.append([weakref(m), make])
	if _mats.size() > _mats_limit and not _mats_busy:
		_mats_limit = _prune(_mats)


static func set_low(world: Node3D, on: bool) -> void:
	low = on
	_mats_busy = true
	var keep := []
	for e in _mats:
		var m = e[0].get_ref()
		if m == null:
			continue
		keep.append(e)
		var fresh: ShaderMaterial = e[1].call(on)
		var other: ShaderMaterial = e[1].call(not on)
		_mats.pop_back() # 새로 만든 둘은 따라가지 않음 (방금 _track 에 들어감)
		_mats.pop_back()
		if fresh.shader != m.shader:
			m.shader = fresh.shader
		for u in fresh.shader.get_shader_uniform_list(): # 낮춤에 따라 다른 값만 (판마다 바뀌는 값 — 위험 표면 높이·거리 표 등 — 은 그대로)
			var v = fresh.get_shader_parameter(u.name)
			if v != other.get_shader_parameter(u.name):
				m.set_shader_parameter(u.name, v)
		for k in fresh.get_meta_list():
			m.set_meta(k, fresh.get_meta(k))
	_mats = keep
	_mats_busy = false
	if world:
		for n in world.find_children("G3Sprouts", "", true, false):
			if n.has_meta("g3_last"):
				var a: Array = n.get_meta("g3_last")
				n.refresh(a[0], a[1], a[2], a[3], a[4], on)
		var gl = world.get_node_or_null("G3Light")
		if gl:
			gl.low = on
		var env := world.get_node_or_null("G3Env")
		if env:
			set_shadows(world, not on)


# ---- 첫 진입 멈춤 줄이기 (JS render.js prewarmLobby): 고도는 처음 그릴 때 셰이더를 만듦 (Compatibility 는 미리 만들기 없음) →
# 메뉴에서 쉴 때 G3 셰이더를 쓰는 모든 갈래 (보통 메시·MultiMesh (인스턴스 색·custom)·SkinnedMesh, 그림자 패스 포함) 를 카메라 앞에 아주 작게 한 번씩 그려 둠.
# 만든 셰이더는 Shader 자원 (g3.gd preload) 에 남아 판에서 다시 안 만듦. frames 뒤 스스로 치움. 반환: 그 노드 (done 신호)
static func prewarm(world: Node3D, theme_id = null, frames := 3, part := -1) -> Node3D:
	var _ht := Hitch.t()
	var r := _prewarm(world, theme_id, frames, part)
	Hitch.span("미리 그리기", "%s%s" % [str(theme_id), (" 조각 %d" % part) if part >= 0 else ""], _ht)
	return r


# W41: 한 프레임에 재질 14개 × 2 (+몸·빛 무리) 를 다 그리면 셰이더 컴파일이 한꺼번에 몰림 → 조각 (재질 PREWARM_PER_PART 개씩 + 마지막 조각 = 몸 묶음·빛 무리). part = 0 .. prewarm_parts()-1, -1 = 예전처럼 전부
const PREWARM_PER_PART := 3
const PREWARM_MATS := 14


static func prewarm_parts() -> int:
	return ceili(PREWARM_MATS / float(PREWARM_PER_PART)) + 1


static func _prewarm(world: Node3D, theme_id = null, frames := 3, part := -1) -> Node3D:
	var cam := world.get_viewport().get_camera_3d() if world.is_inside_tree() else null
	var root := Node3D.new()
	root.name = "G3Prewarm"
	world.add_child(root)
	if cam:
		root.global_transform = cam.global_transform.translated_local(Vector3(0, 0, -2.0))
	var tid = theme_id if theme_id != null else "volcano"
	var makers: Array = [ # 재질은 고른 조각 몫만 만듦 (재질 만들기도 조각 비용)
		func(): return toon_material(Color.WHITE), func(): return toon_material(Color.WHITE, {"opacity": 0.5}), func(): return toon_material(Color.WHITE, {"vertex_color": true, "outline": false}),
		func(): return toon_material(Color.WHITE, {"hz_tint": true}), func(): return terrain_material(tid), func(): return floor_material(tid), func(): return piece_material(tid), func(): return piece_material(null), func(): return piece_material(tid, null, {"transparent": true}), # 테마가 늘 투명이어도 (수정) 불투명 갈래까지
		func(): return hazard_material(tid, null, false), func(): return hazard_material(tid, null, true), func(): return scenery_material({"unshaded": true}), func(): return scenery_material({"vertex_color": true}),
	]
	var box := BoxMesh.new()
	box.size = Vector3.ONE * 0.001
	var i := 0
	var last_part := prewarm_parts() - 1
	var sel: Array = makers
	if part >= 0 and part < last_part:
		sel = makers.slice(part * PREWARM_PER_PART, (part + 1) * PREWARM_PER_PART)
	elif part >= last_part:
		sel = []
	for mk in sel:
		var m = mk.call()
		if m == null:
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = box
		mi.material_override = m
		mi.position = Vector3(i * 0.002, 0, 0)
		root.add_child(mi)
		var mm := MultiMesh.new() # 인스턴스 갈래 (지형·칸·조각·판 빛은 이것)
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = box
		mm.instance_count = 1
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = m
		mmi.position = Vector3(i * 0.002, 0.002, 0)
		root.add_child(mmi)
		i += 1
	if part >= 0 and part < last_part: # 재질 조각: 몸 묶음·빛 무리는 마지막 조각
		return _prewarm_finish(root, frames)
	# 몸 묶음 (SkinnedMesh 갈래)
	var body := Node3D.new()
	var piece := MeshInstance3D.new()
	piece.mesh = box
	piece.material_override = toon_material(Color.WHITE)
	body.add_child(piece)
	body.position = Vector3(0, -0.002, 0)
	root.add_child(body)
	batch_mesh(body)
	var gl := game_light(world) # 판 빛 무리 (빈 프레임도 셰이더는 그림) 는 halos 하나로

	var halo := MultiMeshInstance3D.new()
	halo.multimesh = MultiMesh.new()
	halo.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	halo.multimesh.use_colors = true
	halo.multimesh.mesh = QuadMesh.new()
	halo.multimesh.instance_count = 1
	halo.material_override = gl.get_node("Halos").material_override
	halo.scale = Vector3.ONE * 0.001
	root.add_child(halo)
	return _prewarm_finish(root, frames)


static func _prewarm_finish(root: Node3D, frames: int) -> Node3D:
	var t := Engine.get_main_loop() as SceneTree # 트리 밖 world 여도
	var left := [frames]
	var rid := root.get_instance_id() # 노드를 직접 잡지 않음 (먼저 지워져도 됨)
	var me := [null] # 람다는 지역 변수를 값으로 잡음 → 자기 자신은 배열로 (B4 찾음)
	var tick := func():
		left[0] -= 1
		if left[0] > 0:
			return
		t.process_frame.disconnect(me[0])
		var n = instance_from_id(rid)
		if n != null:
			n.queue_free()
	me[0] = tick
	t.process_frame.connect(tick)
	return root



# ---- 재질별 빛 덮어쓰기 (B2 1인칭 팔: JS viewmodel 은 늘 노을 빛 — 하늘빛 0xffe2d2/0x8a90b8 ×1.15, 해 SUN_COLOR ×1.25). 인자 생략 = 그 노을 빛
# mat: G3 툰 재질 (toon_material·batch_mesh 재질). on = false 면 전역 빛으로 되돌림
static func toon_local_light(mat: ShaderMaterial, on := true, sky = K.SUNSET_HEMI[0], ground = K.SUNSET_HEMI[1], energy: float = K.SUNSET_HEMI[2], sun_color = C.SUN_COLOR, sun_energy: float = K.SUNSET_SUN) -> void:
	mat.set_shader_parameter("local_light", on)
	mat.set_shader_parameter("local_hemi_sky", _lin3(sky))
	mat.set_shader_parameter("local_hemi_ground", _lin3(ground))
	mat.set_shader_parameter("local_hemi_energy", energy)
	mat.set_shader_parameter("local_sun", _lin3(sun_color) * sun_energy)


# ---- 위험 빛 끄기 (W3): 위험 빛은 전역 값 (g3_hz_lp, hz_light.gdshaderinc) 이라 자기 SubViewport 장면 (1인칭 팔·초상·대기실 큰 캐릭터) 에도 걸림
# → 그 재질만 hz_light = false. mat 이 G3 툰 계열 ShaderMaterial 이 아니면 그대로
static func toon_hazard_light(mat: Material, on: bool) -> void:
	if mat is ShaderMaterial:
		(mat as ShaderMaterial).set_shader_parameter("hz_light", on)


# root 아래 모든 메시의 재질 (material_override) 에 toon_hazard_light
static func hazard_light_under(root: Node, on: bool) -> void:
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		toon_hazard_light((mi as MeshInstance3D).material_override, on)


# ---- 스텐실: 3인칭 내 몸에 가린 곳엔 x-ray 안 비침 (JS 사냥꾼의 눈: 몸을 x-ray 복사본 뒤에 그려 renderOrder 로 가름 — 고도 Compatibility 는
# 깊이 미리 쓰기라 순서로 못 가름 → 스텐실). 내 몸 툰 재질은 스텐실 K.STENCIL_MY_BODY 를 쓰고, x-ray 재질은 그 값인 칸엔 안 그림.
#   G3.toon_stencil_write(mat, on)  — 내 몸 (batch_mesh 재질·toon_material) 만. 불투명 툰만 (다른 셰이더면 그대로)
#   G3.xray_skip_body(mat)           — x-ray 재질 (BaseMaterial3D) 에. 내 몸보다 뒤에 그려지게 투명 순서로 (색·알파 그대로)
static var _stencil_toon: Shader = null


static func toon_stencil_shader() -> Shader:
	if _stencil_toon == null:
		_stencil_toon = Shader.new()
		_stencil_toon.code = "shader_type spatial;\nrender_mode diffuse_lambert, specular_disabled;\nstencil_mode write, compare_always, %d;\n#include \"res://shaders/toon_common.gdshaderinc\"\n" % K.STENCIL_MY_BODY
	return _stencil_toon


static func toon_stencil_write(mat: ShaderMaterial, on := true) -> void:
	if mat == null:
		return
	if on and mat.shader == TOON:
		mat.shader = toon_stencil_shader()
	elif not on and mat.shader == _stencil_toon and _stencil_toon != null:
		mat.shader = TOON


static func xray_skip_body(mat: BaseMaterial3D) -> void:
	mat.stencil_mode = BaseMaterial3D.STENCIL_MODE_CUSTOM
	mat.stencil_flags = BaseMaterial3D.STENCIL_FLAG_READ
	mat.stencil_compare = BaseMaterial3D.STENCIL_COMPARE_NOT_EQUAL
	mat.stencil_reference = K.STENCIL_MY_BODY
	if mat.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA # 불투명 몸 (스텐실 쓰기) 다음에 그려지게
