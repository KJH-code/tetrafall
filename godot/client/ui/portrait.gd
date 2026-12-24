# 캐릭터 초상 (JS client/portrait.js): G2 몸 (chars.make_body, 재질은 G3 toon) 을 화면 밖 SubViewport 에 한 번 그려 ImageTexture 로 캐시.
# 아래 판 (96 얼굴)·캐릭터 카드 (128 온몸)·대기실 큰 캐릭터 (256 온몸)·결과 승자 (192 얼굴)·결과 표 (64 얼굴) 가 씀.
# 같은 (캐릭터, 색, 크기, 온몸) 은 한 번만. 한 프레임에 하나씩 그림 (대기실 들어가는 순간 8장이 한꺼번에 멈추지 않게) — tex() 가 아직이면 null,
# 다 그리면 drawn(key). 헤드리스면 안 그림 (null 그대로 → 색 상자). ui.gd 가 하나 만들어 Portrait.inst 에 둠
extends Node

const Hitch := preload("res://core/hitch.gd")
const Gate := preload("res://core/entry_gate.gd")
const PSched := preload("res://world/prewarm_sched.gd") # W41
const Ext := preload("res://chars/external.gd")
const Opts := preload("res://core/opts.gd")
const C := preload("res://core/config.gd")
const CHARS_PATH := "res://chars/chars.gd"

const PK := preload("res://ui/portrait_config.gd") # c8: 얼굴 칸 표 (카메라 쪽·크기·자리 — 예전 LEFT_SIDE 도 여기로)
const MC := preload("res://ui/match_config.gd")
const Hats := preload("res://chars/hats.gd")
const P := preload("res://ui/paper_config.gd")
const Coords := preload("res://core/coords.gd")
const PROP_BODY := ["fist", "bean"] # 물건 없이 몸이 바뀌는 카드
const NO_ID := 1000000 # 판의 누구도 아닌 id (봇 id 는 음수라 −1 이면 그 봇 자리·승리 자세를 따라감)
const FOV := 26.0
const HAT_CAM := [24.0, 10.0] # 꾸미기 모자·승리 자세 그림: [옆으로 돈 각, 내려다보는 각, (거리 배)]
const HAT_BACK := 1.4 # 모자를 쓴 얼굴 칸은 이만큼 넓게 (모자 밑동까지)
const POSE_CAM := [28.0, 5.0, 0.9]
const POSE_STEPS := 58 # 승리 자세 그림을 찍는 때 (16 ms 걸음 — 자세마다 이때 가장 잘 읽힘)
const PRIME_STEPS := 50 # prime_idle 이 부르는 pose 수 (16 ms 걸음 = 0.8 초)
const PRIME_CHUNK := PRIME_STEPS # W45: 한 조각에 부르는 pose 수. 50번 전부 = 한 조각 (몸 만들기 프레임과 따로 한 프레임). 여러 프레임에 나누면 안 됨: 새 모델 (외부) 몸의 클립 층·천이 실제 시계 (Motion_.now_s) 로 도는데 50번을 몇 ms 안에 부르는 걸 전제로 한 모습이라 (클립 가중이 아직 안 오른 쉬는 자세), 프레임에 걸쳐 시간이 흐르면 탱크 방패가 얼굴을 가리는 등 자세가 달라짐 (2026-11-13 캡처 전후 비교에서 잡음)
const MAX_INFLIGHT := 3 # W45: 동시에 만드는 초상 수 (조각으로 나눠서 한 프레임 일이 작으니 여럿을 겹쳐 돌림)
const ENTRY_HOLD_FRAMES := 90 # W45: 방 입장 첫 바퀴 (지형·맵·무대) 가 안 끝나도 이만큼만 기다림
const FACE_HALF := 0.22 # 외부 모델 얼굴 칸 세로 반 (몸 키 × 이만큼 — 머리 뼈 둘레로 투구·모자까지 + 어깨 조금). 모델마다 cfg portrait.half (키 배율) 로 덮음
const FACE_UP := 0.02 # 칸 가운데를 머리 뼈 (머리 한가운데) 에서 올림 (몸 키 × 이만큼). cfg portrait.up

signal drawn(key: String)

static var inst = null

var cache := {} # key → ImageTexture (못 그리면 null 로 기억)
var queue := [] # [key, char, color, size, full]
var drawing := {} # 지금 그리는 물건 딱지 (줄에서 빠졌지만 아직 cache 에 없음)
var busy := false # (옛) 한 장만 — W45 부터 inflight
var inflight := 0 # W45: 만들고 있는 초상 수
var held_frames := 0 # W45: 입장 첫 바퀴 동안 미룬 프레임 수
var Chars = null


func _ready() -> void:
	inst = self
	if ResourceLoader.exists(CHARS_PATH):
		Chars = load(CHARS_PATH)


static func key_of(char_id: String, color: Color, size: int, full: bool) -> String:
	return "%s|%s|%d|%d" % [char_id, color.to_html(false), size, 1 if full else 0]


# 있으면 텍스처, 없으면 null (그리기를 줄에 세움). size = UI 좌표 크기 — 실제로는 UI 배율만큼 크게 그림 (render_px, W9)
static func tex(char_id, color: Color, size: int, full := false) -> Texture2D:
	if inst == null or char_id == null or str(char_id) == "":
		return null
	return inst._lookup(str(char_id), color, render_px(size, float(View.ui_scale)), full)


# 그릴 픽셀 크기: UI 크기 × UI 배율 (0.25 단위로 올림 — 창 크기를 끌 때마다 새로 그리지 않게, 1 아래면 그대로, 최대 RENDER_MAX)
# 초상을 보이는 칸은 전부 EXPAND_IGNORE_SIZE·expand_icon 이라 텍스처 크기가 배치를 안 바꿈
const RENDER_MAX := 768


static func render_px(size: int, ui_scale: float) -> int:
	var k := maxf(1.0, ceilf(ui_scale * 4.0 - 0.001) / 4.0)
	return mini(maxi(size, RENDER_MAX), roundi(size * k))


func _lookup(char_id: String, color: Color, size: int, full: bool) -> Texture2D:
	var k := key_of(char_id, color, size, full)
	if cache.has(k):
		return cache[k]
	if Chars == null or DisplayServer.get_name() == "headless":
		return null
	for j in queue:
		if j[0] == k:
			return null
	queue.append([k, char_id, color, size, full])
	return null


# 초상·대기실 큰 캐릭터 (char_stage) 몸: 자기 SubViewport 장면이라 판의 위험 빛 (전역 값 g3_hz_lp) 을 안 받게 끔 (JS portrait·char-stage 는 따로 된 scene)
static func still_body(chars, char_id: String, color: Color) -> Node3D:
	var _ht := Hitch.t()
	var b = _still_body(chars, char_id, color)
	Hitch.span("초상·큰 캐릭터", char_id, _ht)
	return b


static func _still_body(chars, char_id: String, color: Color) -> Node3D:
	var Ext = load("res://chars/external.gd")
	Ext.stage = true # 외부 (Blender) 모델은 최고 품질 LOD (한 명만 크게 그림)
	var body = chars.make_body(char_id, color)
	Ext.stage = false
	if body.has_method("set_hz_light"):
		body.set_hz_light(false)
	stage_light(body)
	return body


# 무대 빛 (JS 초상·큰 캐릭터와 같은 흰 빛, G3K.STAGE_*): 몸 재질 (구운 몸·외부 모델·소품 모두 몸마다 따로) 을 전역 테마 빛 대신 이 빛으로
static func stage_light(body: Node) -> void:
	var G3 = load("res://shaders/g3.gd")
	var K = load("res://shaders/g3_config.gd")
	for mi in body.find_children("*", "MeshInstance3D", true, false):
		var m = (mi as MeshInstance3D).material_override
		if m is ShaderMaterial and _has_local_light((m as ShaderMaterial).shader):
			G3.toon_local_light(m, true, K.STAGE_HEMI[0], K.STAGE_HEMI[1], K.STAGE_HEMI[2], K.STAGE_SUN[0], K.STAGE_SUN[1])


# G3 툰 계열 셰이더 (toon_common 을 쓰는 것 — 툰·투명 툰·스텐실 툰 등) 인지: local_light 유니폼이 있음
static func _has_local_light(sh: Shader) -> bool:
	if sh == null:
		return false
	for u in sh.get_shader_uniform_list():
		if str(u.get("name", "")) == "local_light":
			return true
	return false


# 카드 물건 딱지 (판 HUD·고르기 구경·연습 표): 냄비·오리 튜브 같은 물건만 따로 그림. 주먹·콩알은 몸 자체가 바뀌는 카드라 몸으로
static func prop_tex(card: String, size := MC.PROP_PX) -> Texture2D:
	if inst == null or not MC.CARD.has(card):
		return null
	var px := render_px(size, float(View.ui_scale))
	var k := "prop:%s|%d" % [card, px]
	if inst.cache.has(k):
		return inst.cache[k]
	if DisplayServer.get_name() == "headless" or inst.Chars == null:
		return null
	for j in inst.queue:
		if j[0] == k:
			return null
	if not inst.drawing.has(k):
		inst.queue.append([k, card, Coords.color(C.PLAYER_PALETTE[0]), px, false])
	return null


# 꾸미기 모자 그림 (도장판·표지 딱지): 모자만
static func hat_tex(id: String, size: int) -> Texture2D:
	return _shelf_tex("hat:" + id, id, Color.WHITE, size) if Hats.has(id) else null


# 승리 자세 그림 (도장판): 그 자세를 한 온몸
static func pose_tex(id: String, ch: String, col: Color, size: int) -> Texture2D:
	return _shelf_tex("pose:%s|%s|%s" % [id, ch, col.to_html(false)], [id, ch], col, size)


static func _shelf_tex(name_: String, what, col: Color, size: int) -> Texture2D:
	if inst == null:
		return null
	var px := render_px(size, float(View.ui_scale))
	var k := "%s|%d" % [name_, px]
	if inst.cache.has(k):
		return inst.cache[k]
	if DisplayServer.get_name() == "headless" or inst.Chars == null or inst.drawing.has(k):
		return null
	if not inst.queue.any(func(j): return j[0] == k):
		inst.queue.append([k, what, col, px, false])
	return null


# 물건 하나를 화면 밖에 그림: 같은 뼈에 붙는 조각을 모아 가운데를 봄
func _draw_prop(job: Array) -> void:
	var hat: bool = str(job[0]).begins_with("hat:")
	var pose: bool = str(job[0]).begins_with("pose:")
	var card: String = "" if pose else job[1]
	drawing[job[0]] = true
	var vp := stage_view(int(job[3]))
	add_child(vp)
	var o: Array = HAT_CAM if hat else POSE_CAM if pose else MC.CARD[card].prop
	var focus: Node3D = null
	var body = null
	if pose:
		body = still_body(Chars, job[1][1], job[2])
		vp.add_child(body)
		body.show_win = true
		for i in POSE_STEPS:
			body.pose({"id": NO_ID, "alive": true, "x": 0.0, "y": 0.0, "z": 0.0, "yaw": 0.0, "pose": job[1][0]}, i * 16.0)
		focus = body
	elif card in PROP_BODY:
		body = still_body(Chars, "ninja", job[2])
		vp.add_child(body)
		for i in PRIME_STEPS:
			body.pose({"id": NO_ID, "alive": true, "x": 0.0, "y": 0.0, "z": 0.0, "yaw": 0.0, "cards": [[card, 2, -1]]}, i * 16.0)
		focus = body
	else:
		var Props = load("res://chars/card_props.gd")
		focus = Node3D.new()
		vp.add_child(focus)
		var list: Array = Hats.parts_of(card, Hats.SEAT.ninja) if hat else Props.parts("ninja", {card: [1, -1]})
		var mat = load("res://chars/body.gd").cast_material(job[2])
		for e in list:
			if not hat and e.at != list[0].at:
				continue
			var mi := MeshInstance3D.new()
			mi.mesh = e.kit.mesh()
			mi.material_override = mat
			mi.position = e.p
			focus.add_child(mi)
		focus.rotation.x = -PI / 2.0 # 몸 조각 좌표 (앞, 왼쪽, 위) → 고도 (x, 위 y)
		stage_light(focus)
	var box := _bounds(focus)
	if o.size() > 3 and o[3] == "bowl": # 머리에 쓰면 엎은 냄비, 딱지에서는 바로 세우고 속을 어둡게 (엎으면 빵처럼 보임)
		focus.rotation.x = PI / 2.0
		box = _bounds(focus)
		var hole := MeshInstance3D.new()
		var disc := CylinderMesh.new()
		disc.top_radius = minf(box.size.x, box.size.z) * MC.BOWL_HOLE
		disc.bottom_radius = disc.top_radius
		disc.height = box.size.y * 0.02
		hole.mesh = disc
		var ink := StandardMaterial3D.new()
		ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ink.albedo_color = MC.P.INK
		hole.material_override = ink
		hole.position = Vector3(box.get_center().x, box.end.y, box.get_center().z)
		vp.add_child(hole)
	var at := box.get_center()
	var half := maxf(box.size.y, maxf(box.size.x, box.size.z)) * 0.56
	if card == "fist": # 주먹만 크게 (세 번째 값 = 보는 반폭)
		at = (body._n(body.refs.card.hand_R) as Node3D).global_position
		half = float(o[2])
	elif o.size() > 2: # 세 번째 값 = 거리 배
		half *= float(o[2])
	var a := deg_to_rad(float(o[0]))
	var up := deg_to_rad(float(o[1]))
	var cam := Camera3D.new()
	cam.fov = FOV
	cam.near = 0.05
	cam.far = 60.0
	vp.add_child(cam)
	cam.look_at_from_position(at + Vector3(cos(a) * cos(up), sin(up), -sin(a) * cos(up)) * half / tan(deg_to_rad(FOV / 2.0)), at, Vector3.UP)
	cam.current = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	cache[job[0]] = ImageTexture.create_from_image(img) if img != null and not img.is_empty() else null
	drawing.erase(job[0])
	vp.queue_free()
	drawn.emit(job[0])


# 몸·물건 하나를 비추는 빈 무대 (투명 바탕 + 앞 빛 하나) — 초상·카드 그림·표지가 같이 씀
static func stage_view(px: int) -> SubViewport:
	var vp := SubViewport.new()
	vp.size = Vector2i(px, px)
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.BLACK
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	we.environment = env
	vp.add_child(we)
	var key := DirectionalLight3D.new()
	vp.add_child(key)
	key.look_at_from_position(Vector3(3, 4, 2), Vector3.ZERO, Vector3.UP)
	return vp


# 메뉴에 오래 있으면 고를 수 있는 캐릭터 그림을 미리
func warm(color: Color) -> void:
	if Opts.args().has("--no-prewarm-sched"):
		for c in P.PLAYABLE:
			_lookup(str(c), color, render_px(128, float(View.ui_scale)), true)
		return
	# W41: 카드 8장을 한꺼번에 줄 세우면 (장마다 최고 LOD 몸 만들기 30ms 안팎 + 그림 읽어 오기) 메뉴에서 8프레임 연속 끊김 →
	# 캐릭터마다 스케줄러 조각 (모델·텍스처 스레드 읽기 → 끝나면 줄 세움), 장 사이 250ms 간격
	var rank := 0
	for c in P.PLAYABLE:
		var id := str(c)
		var job = Ext.WarmJob.new(id, false, true, false)
		var done := [false]
		PSched.main.add("portrait." + id, 8 + rank, func():
			if not done[0]:
				var r = job.step(null, Callable())
				if typeof(r) == TYPE_INT:
					return r # WAIT 그대로
				done[0] = bool(r)
				return false
			_lookup(id, color, render_px(128, float(View.ui_scale)), true)
			return true, 3.0, "menu", 250.0 * rank)
		rank += 1


func _process(_d: float) -> void:
	var split := Gate.on() and not Gate.no_split("portrait")
	if queue.is_empty() or inflight >= (MAX_INFLIGHT if split else 1):
		held_frames = 0
		return
	if split and not Gate.entered and held_frames < ENTRY_HOLD_FRAMES: # W45: 방 입장 첫 바퀴 (지형·맵·무대) 가 끝난 뒤에 — 카드는 전환 띠 뒤라 늦게 와도 안 보임
		held_frames += 1
		return
	if not Gate.ok("ui.portrait"):
		return # W42: 이번 프레임엔 다른 큰 일 (무대·지형·몸) 이 있음 — 다음 프레임에
	inflight += 1
	var job: Array = queue.pop_front()
	if job[0].get_slice(":", 0) in ["prop", "hat", "pose"]:
		await _draw_prop(job)
	else:
		await _draw_one(job)
	inflight -= 1


func _draw_one(job: Array) -> void:
	var _g := Gate.t()
	var k: String = job[0]
	var char_id: String = job[1]
	var size: int = job[3]
	var full: bool = job[4]
	# 빛: G3 툰 셰이더는 ALBEDO = 1 로 두고 색·하늘빛·해 세기를 전역 값 (g3_hemi_*·g3_sun — 판 테마가 정함) 에서 가져옴.
	# 그래서 고도 앰비언트는 검정이어야 하고 (아니면 하얀 실루엣), 빛은 방향만 주는 하나 (빛마다 해·하늘빛이 한 번 더 더해짐)
	var vp := stage_view(size)
	add_child(vp)
	var body = still_body(Chars, char_id, job[2])
	# 가만히 선 자세 (숨쉬기 위상을 조금 줘서 팔이 굳어 보이지 않게 — JS t 0.8)
	var split := Gate.on() and not Gate.no_split("portrait")
	if split: # W45: 몸 만들기까지가 이 프레임 일 (3~7ms), 자세 굳히기 (50번 5~10ms) 는 다음 프레임 한 조각 — 한 프레임 14ms 덩어리를 둘로.
		# 몸은 자세 굳히는 프레임에 나무에 넣음 (넣자마자 굳힘 = 예전과 같은 순서): 먼저 넣어 두면 외부 몸의 _process 가 한 프레임 먼저 돌아 천이 프레임 시간만큼 한 번에 움직여 모습이 달라짐
		Gate.done("ui.portrait", _g)
		var i := 0
		while i < PRIME_STEPS:
			await get_tree().process_frame
			if not Gate.ok("ui.portrait.prime"):
				continue
			var tp := Gate.t()
			if body.get_parent() == null:
				vp.add_child(body)
			var n := mini(PRIME_CHUNK, PRIME_STEPS - i)
			prime_chunk(body, i, n)
			i += n
			Gate.done("ui.portrait.prime", tp)
	else:
		vp.add_child(body)
		prime_idle(body)
	# 몸의 실제 크기에 맞춰 화면을 채움 (고도 y = 게임 z). 온몸 = 몸 전체, 얼굴 = 머리 (외부 모델은 머리 뼈, 코드 몸은 목 관절) 기준
	var fr := frame(body, full)
	var half: float = fr.half
	var dist := half / tan(deg_to_rad(FOV / 2.0))
	char_id = str(body.char_id) # 모양 이름 ("tank+cone") 에서 캐릭터만 — 아래 표들이 씀
	var pv := face_view(body, char_id) # c8: 얼굴 초상의 각·높이는 표 (기본 46도·0.18 = 예전 값)
	var ang := deg_to_rad(38.0 if full else float(pv.ang)) # 앞 (+x) 에서 돌린 각
	var side: float = PK.side_of(char_id, is_ext(body)) if not full else PK.side_of_full(char_id) # c8: 얼굴은 표 (몸 갈래마다), 온몸은 예전 그대로
	var at: Vector3 = fr.at
	var cam := Camera3D.new()
	cam.fov = FOV
	cam.near = 0.05
	cam.far = 60.0
	vp.add_child(cam)
	var gx := cos(ang) * dist
	var gy := side * sin(ang) * dist
	var rise := 0.0 if full else half * float(pv.rise)
	cam.look_at_from_position(at + Vector3(gx, rise, -gy), at, Vector3.UP)
	cam.current = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	if not split:
		Gate.done("ui.portrait", _g) # 몸 만들기·장면 꾸미기까지 (그림 그리기는 다음 프레임들)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	cache[k] = ImageTexture.create_from_image(img) if img != null and not img.is_empty() else null
	vp.queue_free()
	drawn.emit(k)


# 가만히 선 자세로 미리 굳힘 (초상·대기실 큰 캐릭터): body.pose 는 시간으로 관절을 쉬는 자세로 부드럽게 옮기므로 (처음 호출은 dt 0 = 관절 처음 값),
# 만든 그 프레임에 그리면 외부 모델이 팔을 벌린 처음 자세 (T·A 포즈) 로 한 번 찍힘. 미리 몇십 번 불러 쉬는 자세에서 시작
static func prime_idle(body: Node) -> void:
	prime_chunk(body, 0, PRIME_STEPS)


# prime_idle 의 i0 번째부터 n 번 (W45: 조각으로 나눠 부르기 — 시각 i × 16ms 는 그대로라 한 번에 부른 것과 같은 자세)
static func prime_chunk(body: Node, i0: int, n: int) -> void:
	if body.has_method("pose"):
		for i in range(i0, i0 + n):
			body.pose({"id": NO_ID, "alive": true, "x": 0.0, "y": 0.0, "z": 0.0, "yaw": 0.0}, i * 16.0)


# 카메라가 볼 곳: {at: 눈여겨볼 점 (고도 좌표), half: 화면 세로 반 (m, 시야 FOV 안에 들어갈 크기)}.
# 온몸 = 몸 상자 가운데. 얼굴 = 외부 모델이면 머리 뼈 (Head — 머리 한가운데, 모델마다 키·머리 높이·앞뒤 자리가 달라 몸 상자로는 안 맞음)
# 없으면 (코드 몸) 목 관절 위 머리 상자. 가로 자리는 머리 (몸) 자리 — 몸 뿌리 기준으로 보면 앞뒤로 어긋난 몸 (자세 숙임·모델 자리) 은 얼굴이 옆으로 잘림
static func frame(body: Node3D, full: bool) -> Dictionary:
	var box := _bounds(body)
	var z_top := box.end.y if box.size != Vector3.ZERO else C.PLAYER_HEIGHT
	var z_bot := box.position.y if box.size != Vector3.ZERO else 0.0
	var cx := box.get_center().x if box.size != Vector3.ZERO else 0.0
	var cz := box.get_center().z if box.size != Vector3.ZERO else 0.0
	var ext0 = body.get("ext")
	if ext0 != null and ext0.has_method("bone_point"):
		# 외부 모델: 키는 정해진 값 (PLAYER_HEIGHT × FIGURE_SCALE × cfg height — external.gd _place), 발바닥 0, 가로는 몸 뿌리.
		# 메시 상자 (skinned AABB) 는 만든 그 프레임엔 아직 자세 반영 전이라 틀릴 수 있음
		z_bot = 0.0
		z_top = C.PLAYER_HEIGHT * C.FIGURE_SCALE * float(ext0.info.cfg.get("height", 1.0))
		cx = 0.0
		cz = 0.0
	var h := maxf(0.3, z_top - z_bot)
	if full:
		var top := z_top + h * 0.04
		var bot := z_bot - h * 0.03
		return {"at": Vector3(cx, (top + bot) / 2.0, cz), "half": (top - bot) / 2.0 * 1.08}
	var ext = body.get("ext")
	if ext != null and ext.has_method("bone_point"):
		var hp = ext.bone_point("Head")
		if hp != null:
			var pc: Dictionary = ext.info.cfg.get("portrait", {})
			var half_e: float = h * float(pc.get("half", FACE_HALF))
			var up: float = h * float(pc.get("up", FACE_UP))
			var sh: Array = pc.get("shift", [0.0, 0.0]) # 머리 뼈에서 가로 어긋남 m (고도 x·z) — 머리 모양이 뼈와 앞뒤·좌우로 어긋난 모델
			return {"at": Vector3((hp as Vector3).x + float(sh[0]), (hp as Vector3).y + up, (hp as Vector3).z + float(sh[1])), "half": half_e}
	var neck = body.get("neck")
	if neck is Node3D and (neck as Node3D).is_inside_tree():
		var hat = body.get("chat") # 꾸미기 모자는 빼고 잼 (모자가 크면 얼굴이 칸 밑으로 잘림)
		var hatted: bool = hat is Dictionary and not hat.is_empty() and hat.root.visible
		if hatted:
			hat.root.visible = false
		var hb := _bounds(neck) # 목 아래 달린 조각 = 머리 (투구·뿔·모자·눈)
		if hatted:
			hat.root.visible = true
		if hb.size != Vector3.ZERO:
			var fr := PK.face_frame(str(body.get("char_id")), hb.get_center(), hb.size.y) # c8: 캐릭터마다 표 (portrait_config.gd FACE), 없으면 예전 식
			return hat_frame(fr) if hatted else fr
		var np: Vector3 = (neck as Node3D).global_position
		return {"at": np + Vector3(0, 0.15, 0), "half": 0.25}
	return {"at": Vector3(cx, z_top - h * 0.12, cz), "half": h * 0.2}


# 모자 쓴 얼굴 칸: 턱은 그 자리, 위로 모자가 보일 만큼 물러남
static func hat_frame(f: Dictionary) -> Dictionary:
	return {"at": f.at + Vector3(0, f.half * (HAT_BACK - 1.0), 0), "half": f.half * HAT_BACK}


# 얼굴 초상 카메라 각·높이 {ang (도), rise}: 외부 모델이면 json "portrait", 아니면 표 FACE 의 그 캐릭터 줄 (PK.view_of — 안 적혀 있으면 예전 값)
static func face_view(body: Node, char_id: String) -> Dictionary:
	if is_ext(body):
		return PK.view_of(body.get("ext").info.cfg.get("portrait", {}))
	return PK.view_of(PK.FACE.get(char_id, {}))


# 외부 모델이 붙은 몸인지 (얼굴 칸을 머리 뼈·json "portrait" 로 잡는 갈래)
static func is_ext(body: Node) -> bool:
	var ext = body.get("ext")
	return ext != null and ext.has_method("bone_point")


# 아래 MeshInstance3D 들의 전역 상자 (고도 좌표)
static func _bounds(n: Node) -> AABB:
	var out := AABB()
	var first := true
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if not m.is_inside_tree() or not m.is_visible_in_tree(): # 트리 밖이면 전역 자리를 모름 (테스트)
			continue
		var b: AABB = m.global_transform * m.get_aabb()
		if first:
			out = b
			first = false
		else:
			out = out.merge(b)
	if n is MeshInstance3D and n.is_inside_tree():
		var b0: AABB = (n as MeshInstance3D).global_transform * (n as MeshInstance3D).get_aabb()
		out = b0 if first else out.merge(b0)
	return out
