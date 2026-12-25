# 캐릭터 몸 하나 (client/figure.js buildFigure·figureAnim + render.js 몸 애니 부분 옮김). chars.gd make_body 가 만듦
# 몸 모양 (맨몸 + 옷·무기·소품, 노드 나무·정점·재질) 은 tools/gen-bodies.mjs 가 JS buildFigure 를 실제로 돌려 뽑은 chars/data/bodies.bin 그대로 → JS 와 같은 모양
# W7: 구운 몸 assets/models/<캐릭터>.glb (레포 뿌리 tools/bake-bodies.mjs, chars/baked.gd) 가 있으면 그 장면을 꺼내 씀 — 조립·묶기 (SurfaceTool) 없이 관절 노드만 이름으로 찾음 (chars/BAKE.md)
# 관절 (엉덩이·허리·목·어깨·팔꿈치·손·허벅지·무릎·발) 과 특별 노드 (천 자락·방패·총·활·뿔·바드 폼…) 는 그 자료의 refs 표로 찾음
# 몸 안은 게임 좌표 그대로 (앞 +x, 왼쪽 +y, 위 +z, three.js 와 같은 XYZ 회전 순서) — 맨 위 'frame' 노드 하나가 고도 (x, z, -y) 로 돌림 (core/coords.gd 와 같은 돌림)
# 아직: 광전사 분노 표시 (눈 충혈·핏줄)·어지러움 눈동자·바드 폼 전환 튀기기·유령화 반투명·체크 무늬 반복 수·그리기 수 줄이기
extends Node3D
const Opts := preload("res://core/opts.gd")

const C := preload("res://core/config.gd")
const G3 := preload("res://shaders/g3.gd")
const G3K := preload("res://shaders/g3_config.gd")
const Pose := preload("res://chars/figure_pose.gd")
const Motion := preload("res://chars/figure_motion.gd")
const Moves := preload("res://chars/moves.gd")
const K := preload("res://chars/chars_config.gd")
const Motion_ := preload("res://chars/ext_motion.gd") # W44 가상 시계 (재연·모션 QA 에서 몸 시간이 같은 시뮬 시간)
const Ragdoll := preload("res://chars/ragdoll.gd")
const Prof := preload("res://core/prof.gd")
const Hitch := preload("res://core/hitch.gd")
const Baked := preload("res://chars/baked.gd")
const BakedBatch := preload("res://chars/baked_batch.gd")
const WC := preload("res://world/world_config.gd")
const External := preload("res://chars/external.gd")
const FXC := preload("res://fx/fx_config.gd")
const SM := preload("res://audio/sound_math.gd")
const Cast := preload("res://chars/cast.gd") # B1 닌자·탱크 새 몸
const Hats := preload("res://chars/hats.gd") # K1 꾸미기 모자·종이왕관
const CK := preload("res://chars/cast_config.gd")
const CamMath := preload("res://world/cam_math.gd")
const CM := preload("res://chars/cast_moves.gd")
const Face := preload("res://chars/face.gd")
const Launch := preload("res://chars/launch_pose.gd")
const Props := preload("res://chars/card_props.gd")
const PR := preload("res://core/print_config.gd")

# 스킬·필살기 이벤트 → 몸 동작 (main.js handleEvent 의 renderer.skillMove). [동작, 준비 ms 를 e.ms 에서 받음]
const SKILL_START := {"leapWarn": ["hunterLeap", true], "aim": ["hunterAim", true], "blink": ["ninjaDash", false], "wallKick": ["ninjaWallKick", false], "charge": ["tankCharge", false], "slamWarn": ["tankSlam", true], "wallWarn": ["builderWall", true], "bigBombWarn": ["builderBig", false], "padBoost": ["builderPad", false], "song": ["bardSong", false], "rush": ["berserkerLeap", false], "rushLand": ["berserkerSlam", false], "groundShot": ["cannonJump", false], "blockGrab": ["hookSlam", true]}
# 판정 순간 → 준비하던 동작을 타격으로 (renderer.skillStrike). [동작, 준비 중일 때만]
const SKILL_STRIKE := {"leap": ["hunterLeap", false], "shot": ["hunterAim", false], "slam": ["tankSlam", false], "wallRise": ["builderWall", true], "hookThrow": ["hookThrow", false], "blockSlam": ["hookSlam", false]}
# 몸이 크게 휘청하는 공격 (render.js HEAVY_HITS)
const HEAVY_HITS := ["bomb", "shock", "projectile", "slam", "wall", "blast", "bigbomb", "quake", "blockslam", "execute", "pounce", "shell", "bigshell", "groundshot", "leapwave", "spinend"]

var char_id := ""
var hat_id := "" # 꾸미기 모자 (chars/hats.gd) — 몸 메시에 같이 구움
var cd := {} # 몸 자료 (bodies.bin 의 캐릭터 한 줄, 구운 몸이면 manifest — 같은 모양: nodes·mats·refs)
var baked := false # 구운 몸 (.glb) 으로 만듦
const GhostDepth := preload("res://chars/ghost_depth.gd")
static var use_ext: bool = (K.EXT and not Opts.web() and not Opts.args().has("--no-ext")) or Opts.args().has("--ext") # 웹은 기본 끔 (W29: 새 모델은 삼각형·텍스처가 무거움, 웹에서 켜려면 주소 ?ext=1). W14 외부 뼈대 모델이 있으면 씀 (chars/external.gd)
var ext = null # 붙은 외부 모델 (External.Ext) — 있으면 안쪽 몸 (조각) 은 관절만, 그리는 건 외부 모델
var ext_job = null # W45: 외부 모델을 프레임에 걸쳐 붙이는 중 (External.AttachJob) — world/bodies.gd 가 ext_step 을 부름. 다 붙기 전엔 몸을 안 보이고 pose 도 안 부름
static var split_ext := false # W45: 켜져 있는 동안 만든 판 몸은 외부 모델을 바로 안 붙이고 ext_job 으로 (bodies.gd 만 켬, 끄기 --no-body-split)
static var use_cast: bool = not Opts.args().has("--no-cast") # B1 새 몸 (cast.gd) — 있는 캐릭터는 외부·구운 몸보다 먼저
var cast := false # 이 몸이 새 몸인가 — 자세는 아래 'B1 새 몸' 절 (_cast_anim·_cast_apply)
static var use_glb: bool = K.GLB and not Opts.args().has("--no-glb") # 구운 몸이 있으면 씀 (테스트가 예전 조립과 둘 다 봄, 확인용 실행 인자 --no-glb 면 예전 조립)
static var use_look: bool = not Opts.args().has("--no-look") # c6-u1 구운 몸 화풍 맞추기 (chars/baked_look.gd: 살색·옷 칸만 플레이어 색·작은 눈·얇은 선). 끄면 예전 구운 몸 그대로 (확인용 실행 인자 --no-look, 테스트는 끈 채로)
var d := {} # 체형 (FIGURE_BODIES 한 줄)
var skin_color := Color.WHITE
var mats: Array[Material] = []
var nodes: Array[Node3D] = []
var refs := {} # figure 의 특별 노드 표 (gen-bodies.mjs refs: flaps·shields·gun·bow·horns·formParts…)
var torso: Node3D
var merged_count := 0 # 합친 메시 수 (K.MERGE)
var piece_mat := {} # 노드 번호 → 재질 번호 (합칠 때)
var parents: Array[int] = [] # 노드 번호 → 부모 번호 (1인칭 팔이 씀)
var cur_act = null # 지금 공격 동작 (_act_for 결과, 1인칭 팔이 씀)
var flap_s := {"x": 0.0, "v": 0.0}
var form := ""
var dizzy := 0.0 # 광전사 어지러움 남은 초 (spinEnd·끊긴 소용돌이, render.js setDizzy)
var star_at := -1e9 # 표창 던진 시각 (ms, 1인칭)
var cannon_kick_at := -1e9 # 대포 쏜 시각 (ms, 1인칭 반동)
var rage_k := 0.0 # 광전사 분노 0~1 (피해 % / BERSERK_RAGE_PCT)
var form_at := -1e9 # 바드 폼이 바뀐 시각 (초, 튀기기 연출)
var opacity := 1.0 # 유령화·무적 반투명
var drawn: Array = [] # 그리는 메시 [{mi, m (재질 표), merged, look? (조각 몸 화풍 사본 — _look_pieces)}] (반투명 바꾸기)
var look_mat: ShaderMaterial = null # 조각 몸 화풍 사본 조각들이 같이 쓰는 정점 색 툰 재질 (_look_pieces, 없으면 null)
var stars: Array[MeshInstance3D] = [] # 어지러움: 머리 위 노란 별 셋
var fx_node = null
var bonk_at := -1e9 # 머리 박음 시각 (초, headBonk)
var diving := false # 바드 기타 꽂기로 떨어지는 중 (dive ~ diveEnd)
var dive_flip := 0.0 # 그동안 몸 전체를 앞으로 뒤집는 각 (따라감)
var whirl_t0 = null # 광전사 소용돌이 시작 (초)
var parts_z0 = null # parts 노드 처음 높이 (머리 박음 눌림) # G5 효과 (squash_amount·punch_amount)
var loaded := false # 갈고리 장전 (스냅샷 loaded, 1인칭 팔이 씀)
var frame: Node3D # 게임 좌표 → 고도
var torso_mats := {} # K.SKIN 바드: 폼 → 몸통 전용 재질 (묶음 밖)
var hz_light := true # 위험 빛 받음 — 자기 SubViewport 몸 (1인칭 팔·초상·대기실 큰 캐릭터) 은 set_hz_light(false)
# 몸 색 효과 (render.js 매 프레임 bodyMat·mats 색): 시각 ms
var glow_until := -1e9
var glow_color := Color.WHITE
static var first_flash := false # 보는 사람이 1인칭 (world/world.gd 가 프레임마다): 코앞에서 맞은 몸은 테두리만 하얗게
var hit_flash_at := -1e9 # W18 맞은 몸 하얗게 번쩍 (ms, fx_config HIT_TIERS.body)
var hit_flash_ms := 0.0
var hit_flash_color := Color.WHITE
var windup_until := -1e9
var armor_until := -1e9
var armor_hit_at := -1e9
var rag_why := "" # 래그돌이 안 켜진 까닭 (확인용)
var rag_test := false # 테스트: 장면 트리 밖에서도 래그돌 켬
var rag_was_stunned := false # 래그돌: 경직이 풀린 시각 (초, 일어나기)
var rag_stun_end := -1.0
var rag_was_falling := false # W52 낙하 (판 가장자리 아래) 가 끝난 시각 — 모터 복귀 완화 (ragdoll_math sinceFall)
var rag_fall_end := -1.0
var batch = null
# 매 프레임 맞출 묶음 뼈를 부모 사슬 (조각 위 → 부모 조각 바로 아래 노드들) 이 같은 것끼리 묶음 (나머지 뼈는 늘 같은 자세)
# [{chain: Array[Node3D] (곱하는 순서, 조각 하나뿐이면 빈 배열), bones: PackedInt32Array, pieces: Array[Node3D], link: 사슬 첫 노드의 bone_links 번호 (빈 사슬 -1)}]
var bone_groups: Array = []
# 묶음 사슬들에 나오는 노드 (겹치지 않게, 위 노드가 먼저) — 묶음 사슬은 거의 다 다른 묶음 사슬 + 노드 하나라 노드마다 한 번만 곱함
var bone_links: Array[Node3D] = []
var bone_link_up: PackedInt32Array = [] # 바로 위 노드의 bone_links 번호 (부모 조각·root 바로 아래면 -1)
# ↑ shaders/batch.gd `_parent_piece` (뼈 부모 = 가장 가까운 조상 조각) 정의를 바꾸면 이 표 (노드마다 위 사슬이 하나로 정해진다는 가정) 도 같이 볼 것
var bone_link_xf: Array[Transform3D] = [] # 매 프레임 노드부터 사슬 끝까지 곱 (_sync_bones 가 채움)
var bone_skel: Skeleton3D = null
var bone_hide := 1e-6 # K.SKIN: G3 batch.gd (툰 조각 전부 → SkinnedMesh 하나, 뼈 = 조각)
var rig: Node3D # 몸 전체 기울임·공중제비·구르기 (render.js rig)
var hips: Node3D
var waist: Node3D
var neck: Node3D
var shoulders: Array[Node3D] = []
var elbows: Array[Node3D] = []
var hands: Array[Node3D] = []
var thighs: Array[Node3D] = []
var knees: Array[Node3D] = []
var feet: Array[Node3D] = []

# 자세 상태 (figureAnim fig.*)
var P := {} # 지금 자세
var V := {} # 관절 속도
var sw := {"x": 0.0, "y": 0.0, "vx": 0.0, "vy": 0.0}
var sway_id := -1
var spin_s := 0.0
var drop_s = null
var twist_k := 0.0

# 움직임 상태 (render.js animate 의 a.*)
var pid := -1 # 플레이어 id (봇은 음수)
var posed := false # pose 를 한 번이라도 받음 (= pid 가 정해짐)
var dummy := false # 연습 방 허수아비 몸 (char 'dummy')
var dummy_spin := 0.0 # 허수아비 구르기 각
var last_ms = null
var prev_pos = null
var hs := 0.0
var vz := 0.0
var vxs := 0.0
var vys := 0.0
var pvxs = null
var pvys = null
var acc_f := 0.0
var acc_s := 0.0
var walk := 0.0
var t := 0.0
var fall_vz := 0.0
var land := 0.0
var land_pow := 0.0
var recover := 0.0
var recover_pow := 0.0
var was_stunned := false
var recover_pending := false
var tumbled := false
var tumbling := false
var tumble_amt := 0.0
var tumble_spin := 0.0
var tumble_axis := Vector3(0, 1, 0)
var flip := -1.0
var flip_rest := 0.0
var air_dash_t := 0.0
var air_dashes_prev = null
var idle_t := 0.0
var vic_t := -1.0
var show_win := false # 판 밖에서 승리 자세 (ui/look_page.gd Model)
var emote_t := 0.0

# 공격·맞음 (render.js acts·hits): 시각은 초 (Time 기준)
var seq := 0
var act = null # {id, move, t0, windup, struck, rec, broken, air, local 아직 서버가 확인 안 함, late 늦게 온 만큼 (초)}
# 내 평타 이어치기 (서버 Game.Combat.cs 와 같은 셈의 어림): ready 후딜이 끝나는 때 · queued 미리 누름 · n·air_n 앞 타 번호 · until 이어치기 창 끝 (초)
var basic := {"ready": -1.0, "queued": false, "n": 0, "air_n": 0, "until": -1.0}
var hit = null # {id, t0, stop, dir (Vector2 게임), pow}
var finish_at := -1e9
var counter_at := -1e9
var armor_react_at := -1e9 # W35 (s): 아머로 버틴 시각 — 그 타는 안 휘청 (render.js armorHitAt)
var armor_break_react_at := -1e9 # W35 (s): 아머가 깨진 시각 — 그 타는 크게 휘청 (armorBreakAt)


func build(char_id_: String, color: Color, merge: bool = K.MERGE) -> void:
	var _ht := Hitch.t() # W30 히치 로거: 몸 만들기 시간·새 캐릭터 첫 등장
	_build(char_id_, color, merge)
	if Hitch.on:
		if Hitch.first("새 캐릭터", char_id_):
			Hitch.tag("새 캐릭터", char_id_)
		Hitch.span("몸 만들기", char_id_, _ht)


func _build(look: String, color: Color, merge: bool) -> void:
	char_id = Hats.split(look)[0] # 몸 모양 이름 = 캐릭터[+모자]
	hat_id = Hats.split(look)[1]
	dummy = char_id == "dummy"
	var body_kind: String = C.FIGURE_BODY.get(char_id, "lean")
	d = C.FIGURE_BODIES.get(body_kind, C.FIGURE_BODIES.lean)
	skin_color = color
	cast = use_cast and Cast.has(char_id)
	if cast:
		d = Cast.shape(char_id)
	var glb = Baked.load_char(char_id) if use_glb and not cast else null
	var baked_batch = null
	# W14: 외부 모델이 있으면 안쪽 몸은 조각 몸 (merge 끔 — 관절 노드만 쓰고 안 그림), 그 위에 외부 모델 (3단: 외부 → 구운 → 코드 조립)
	var third := merge
	var want_ext: bool = use_ext and not cast and not dummy and External.has_char(char_id) and (third or not External.vm_code(char_id)) # vm_code: 1인칭 쌍둥이는 코드 몸 (c9 리뷰 F1 대포수)
	if want_ext:
		merge = false
	if glb != null:
		cd = glb.manifest
		# 재질 (figure.js flat·costume·eyeWhiteMat…): 피부 = 플레이어 색, 근육 홈 = 피부 × FIGURE_MUSCLE_SHADE, 나머지는 옷 색 그대로
		for m in cd.mats:
			mats.append(_material(m, color))
		baked_batch = _build_glb(glb.scene, merge and K.SKIN)
		baked = baked_batch != null or not (merge and K.SKIN)
		if not baked: # 이름이 안 맞음 (다시 굽기 전 manifest 등) → 예전 조립
			push_warning("구운 몸 %s 을 못 씀 — 조각 조립으로" % char_id)
			for c in get_children():
				c.free()
			mats.clear()
			nodes.clear()
			parents.clear()
			piece_mat.clear()
			baked_batch = null
	if not baked:
		_build_pieces(color)
	refs = cd.refs
	_after_build(merge, baked_batch)
	if use_look and baked and not merge and not want_ext:
		_look_pieces() # c6 리뷰 F2: 조각 몸 (1인칭 팔 쌍둥이) 도 살색·옷 칸만 플레이어 색 (외부 모델 안쪽 몸은 안 그려서 뺌)
	if want_ext:
		if split_ext and third and not Opts.args().has("--no-body-split"):
			ext_job = External.attach_job(self, third)
		if ext_job == null:
			ext = External.attach(self, third)


func ext_pending() -> bool:
	return ext_job != null


# W45: 외부 모델 붙이기 한 조각. 돌려줌 1 = 끝 (붙었거나 못 붙임), 0 = 한 조각 함, -1 = 기다림
func ext_step() -> int:
	if ext_job == null:
		return 1
	var r: int = ext_job.step()
	if r == 1:
		ext = ext_job.e
		ext_job = null
	return r


# 예전 조립: bodies.bin 의 노드 표대로 노드·메시를 하나씩 만듦
func _build_pieces(color: Color) -> void:
	var data := {} if cast else _data()
	cd = Cast.table(char_id, hat_id) if cast else data.chars.get(char_id, data.chars[C.FIGURE_CHARS[0]])
	frame = Node3D.new()
	frame.basis = Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0)) # 게임 x→x, y→-z, z→y (coords.gd 와 같은 돌림)
	add_child(frame)
	# 재질 (figure.js flat·costume·eyeWhiteMat…): 피부 = 플레이어 색, 근육 홈 = 피부 × FIGURE_MUSCLE_SHADE, 나머지는 옷 색 그대로
	for m in cd.mats:
		mats.append(cast_material(color) if cast else _material(m, color))
	# 노드 나무: 몸 안 게임 좌표 그대로 (three.js 와 같은 XYZ 회전 순서)
	for e in cd.nodes:
		var n: Node3D
		if e.has("geo"):
			var mi := MeshInstance3D.new()
			mi.mesh = cd.meshes[int(e.geo)] if cast else _mesh(data, int(e.geo))
			if cast:
				mi.set_meta("tf_cast", true) # 묶음 (batch.gd) 이 정점 색 메시도 받게
			mi.material_override = mats[int(e.mat)]
			piece_mat[nodes.size()] = int(e.mat)
			if e.get("noShadow", false):
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			n = mi
		else:
			n = Node3D.new()
		n.rotation_order = EULER_ORDER_XYZ
		n.position = Vector3(e.p[0], e.p[1], e.p[2])
		n.quaternion = Quaternion(e.q[0], e.q[1], e.q[2], e.q[3])
		n.scale = Vector3(e.s[0], e.s[1], e.s[2])
		n.visible = not e.get("hidden", false)
		var parent: int = int(e.parent)
		(frame if parent < 0 else nodes[parent]).add_child(n)
		nodes.append(n)
		parents.append(parent)


# 구운 몸: .glb 장면을 꺼내 frame 을 몸에 붙이고 manifest 노드 표 순서대로 이름으로 노드를 찾음.
# skin_batch (판·대기실·초상 몸): 묶음 조각 (batch 표시 잎) 은 버리고 미리 구운 SkinnedMesh 를 씀 → BakedBatch. 아니면 (1인칭 팔·확인용) 조각 그대로, SkinnedMesh 는 버림
# 돌려줌: skin_batch 면 BakedBatch (실패면 null), 아니면 null. 노드를 못 찾으면 baked 가 거짓이 되게 nodes 를 비움
func _build_glb(scene: PackedScene, skin_batch: bool):
	var root := scene.instantiate() as Node3D
	frame = root.get_node_or_null("frame") as Node3D
	if frame == null:
		root.free()
		return null
	root.remove_child(frame)
	root.free()
	add_child(frame)
	var mn: Array = cd.nodes
	var keep: int = int(cd.get("batchStart", mn.size())) if skin_batch else mn.size()
	for i in mn.size():
		var e: Dictionary = mn[i]
		var parent: int = int(e.parent)
		var n := (frame if parent < 0 else nodes[parent]).get_node_or_null(NodePath(str(e.name))) as Node3D
		if n == null:
			nodes.clear()
			return null
		if i >= keep: # 묶음에 들어간 잎 (manifest 맨 끝) — 그리지도 움직이지도 않음
			n.get_parent().remove_child(n)
			n.free()
			continue
		var q := n.quaternion
		n.rotation_order = EULER_ORDER_XYZ # three.js 와 같은 회전 순서 (figureAnim 이 rotation 을 씀)
		n.quaternion = q
		n.visible = not e.get("hidden", false)
		if e.has("mat"):
			var mi := n as MeshInstance3D
			if mi == null:
				nodes.clear()
				return null
			mi.material_override = mats[int(e.mat)]
			piece_mat[nodes.size()] = int(e.mat)
			if e.get("noShadow", false):
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if skin_batch and e.get("batch", false): # 묶음에 들어간 노드 메시 (refs 가 가리켜 남긴 것) 는 자리만 — G3 batch.gd 와 같음
				mi.layers = 0
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		nodes.append(n)
		parents.append(parent)
	var sk := frame.get_node_or_null("Skeleton3D") as Skeleton3D
	if not skin_batch:
		if sk != null:
			frame.remove_child(sk)
			sk.free()
		return null
	if sk == null:
		nodes.clear()
		return null
	var bb := BakedBatch.new()
	if not bb.setup(frame, sk, nodes, skin_color):
		nodes.clear()
		return null
	if use_look:
		bb.apply_look(char_id, cd, nodes, mats) # c6-u1: 살색·옷 칸만 플레이어 색·작은 눈·얇은 선 (표에 없는 캐릭터는 그대로)
	return bb


# c6 리뷰 F2: 구운 조각 몸 (1인칭 팔 쌍둥이 — skin_batch 거짓) 의 화풍 맞추기. 묶음 몸은 baked_batch.apply_look 이 묶음 메시를 사본으로 바꾸지만
# 조각 몸은 조각마다 재질 색 하나 (피부 재질 = 플레이어 색) 라 내 팔·주먹만 플레이어 색으로 남았음 (같은 화면의 초상·3인칭 몸은 살색).
# 역할이 바뀌는 조각 (chars/baked_look.gd for_pieces — 묶음과 같은 표·규칙) 만 정점 색 사본 메시 + 이 몸의 정점 색 툰 재질 (skin_tint = 플레이어 색, 묶음 재질과 같은 꼴) 로,
# 나머지 조각은 그대로. 재질엔 묶음 몸과 같은 툰 단·림·얇은 외곽선. 눈은 안 건드림 (1인칭 팔은 팔꿈치 아래·무기만 그림). 표에 없는 캐릭터·--no-look 이면 예전 그대로
func _look_pieces() -> void:
	var Look := BakedBatch.Look
	var lk = Look.for_pieces(char_id, cd, nodes)
	if lk == null:
		return
	for i in mats.size():
		var md: Dictionary = cd.mats[i]
		Look.style(mats[i], md.get("outline", true) and not md.get("transparent", false), char_id, false) # c7-fix F7: 1인칭 팔은 림 틴트 없이
	if lk.is_empty():
		return
	look_mat = G3.toon_material(Color.WHITE, {"vertex_color": true, "outline": true})
	look_mat.set_shader_parameter("skin_tint", Color(skin_color.r, skin_color.g, skin_color.b, 1.0))
	Look.style(look_mat, true, char_id, false)
	var at := {}
	for i in lk:
		at[nodes[i]] = lk[i]
	for dr in drawn:
		var mesh = at.get(dr.mi)
		if mesh == null:
			continue
		(dr.mi as MeshInstance3D).mesh = mesh
		(dr.mi as MeshInstance3D).material_override = look_mat
		dr.look = true # _fx_colors·_apply_opacity 가 묶음 재질처럼 다룸 (정점 색 + skin_tint)


# 노드 나무를 만든 뒤 (두 길 같음): 관절 찾기·합치기/묶기·어지러움 별·처음 자세
func _after_build(merge: bool, baked_batch) -> void:
	rig = _n(refs.rig)
	if dummy:
		# 연습 방 허수아비 (character.js buildDummy): 나무 기둥·가로 막대 팔·자루 머리, 관절 없음 — 움직임은 rig 기울기·구르기만
		if merge and K.SKIN:
			_batch(cd, baked_batch)
		return
	hips = _n(refs.hips)
	waist = _n(refs.waist)
	neck = _n(refs.neck)
	torso = _n(refs.torso)
	for i in 2:
		shoulders.append(_n(refs.shoulders[i]))
		elbows.append(_n(refs.elbows[i]))
		hands.append(_n(refs.hands[i]))
		thighs.append(_n(refs.thighs[i]))
		knees.append(_n(refs.knees[i]))
		feet.append(_n(refs.feet[i]))
	var hammer := _n(refs.get("hammer"))
	if hammer != null:
		hammer.visible = char_id == "builder" # 건축가 무기
	if merge and K.SKIN:
		_batch(cd, baked_batch)
	elif merge:
		_merge(cd)
	else:
		for i in piece_mat:
			drawn.append({"mi": nodes[i], "m": cd.mats[piece_mat[i]], "merged": false})
	# 어지러움 별 (처음엔 숨김)
	if refs.has("pupils"):
		var sm := StandardMaterial3D.new()
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.albedo_color = Color8(0xff, 0xe0, 0x40)
		for k in 3:
			var st := MeshInstance3D.new()
			var pm := PrismMesh.new()
			pm.size = Vector3.ONE * 0.1
			st.mesh = pm
			st.material_override = sm
			st.visible = false
			frame.add_child(st)
			stars.append(st)
	P = Motion.rest_pose(d)
	V = Motion.zero_pose(P)
	if cast:
		_cast_ready()
	else:
		_apply(0.0)
	_sync_bones()


# ---------- 합친 몸 (JS client/batch.js 와 같은 뜻, 방법은 다름) ----------
# 움직이는 노드 (관절·천 자락·뿔·눈동자·보이기를 바꾸는 무기… = refs 에 나오는 노드 + 처음에 숨긴 노드) 마다, 그 아래 붙어 같이 움직이는 조각들을
# 재질 종류 (툰/basic·외곽선·발광·체크 무늬·그림자) 마다 메시 하나로 합쳐 그 노드에 붙임. 색은 정점 색. 뼈 (skin) 없이 노드 그대로라 숨기기·자세가 예전처럼.
# 투명 재질·바드 몸통 (폼마다 재질이 바뀜)·광전사 충혈 흰자 (색이 바뀜) 는 따로 그림
func _merge(cdat: Dictionary) -> void:
	var dyn := _dyn_nodes(cdat)
	# 광전사 뿔은 늘 같은 곡선 (figureAnim 이 매 프레임 같은 각) → 미리 굽혀 두고 합침
	if refs.get("horns") is Array:
		var bend: float = C.FIGURE_HORN_CURL / (C.FIGURE_HORN_SEGS - 1.0)
		for h in refs.horns:
			var segs: Array = h.get("segs", [])
			for k in segs.size():
				var sn := _n(segs[k])
				if sn != null:
					sn.rotation.x = float(h.side) * (0.15 if k == 0 else bend)
	var keep_torso: bool = refs.has("formParts")
	_merge_groups(cdat, dyn, keep_torso)


# 움직이는 노드 (figureAnim 이 돌리거나 옮기거나 보이기를 바꾸는 것 + 처음에 숨긴 노드 + 맨 위)
func _dyn_nodes(cdat: Dictionary) -> Dictionary:
	var dyn := {}
	if cast: # 새 몸: 부품이 스무 개 안팎이고 거의 다 움직임
		for i in nodes.size():
			dyn[i] = true
		return dyn
	# 움직이는 노드만 (figureAnim 이 돌리거나 보이기를 바꾸는 것). 손·발·몸통·코·악기 줄 등 refs 에 있어도 안 움직이는 건 주인 관절에 같이 합침
	for key in ["rig", "hips", "waist", "neck", "shoulders", "elbows", "thighs", "knees", "pupils", "gun", "bow", "shields", "balls", "formParts", "mohawk", "hammer", "held", "waitMark", "cannon"]:
		_collect_nodes(refs.get(key), dyn)
	for f in refs.get("flaps", []):
		_collect_nodes(f.get("obj"), dyn)
	if refs.get("rage") is Dictionary:
		for key in ["brows", "veins", "anger"]:
			_collect_nodes(refs.rage.get(key), dyn)
	if refs.has("formParts"):
		_collect_nodes(refs.get("torso"), dyn) # 바드 몸통은 폼마다 재질이 바뀜
	for i in nodes.size():
		if cdat.nodes[i].get("hidden", false) or int(cdat.nodes[i].parent) < 0:
			dyn[i] = true
	return dyn


func _merge_groups(cdat: Dictionary, dyn: Dictionary, keep_torso: bool) -> void:
	var rage_eye := -1
	if refs.get("rage") is Dictionary and refs.rage.get("eyeMat") is Dictionary:
		rage_eye = int(refs.rage.eyeMat.mat)
	var groups := {} # "주인 노드|재질 종류" → {owner, vs, ns, cs, us, m, shadow}
	for i in piece_mat:
		var mi := nodes[i] as MeshInstance3D
		var m: Dictionary = cdat.mats[piece_mat[i]]
		if m.get("transparent", false) or (keep_torso and mi == torso) or int(piece_mat[i]) == rage_eye:
			drawn.append({"mi": mi, "m": m, "merged": false})
			continue
		# 주인 = 자기 또는 가장 가까운 움직이는 조상. 주인 기준 자리 = 그 사이 (안 움직이는) 노드들의 transform 곱
		var owner: int = int(i)
		var rel := Transform3D.IDENTITY
		while not dyn.has(owner):
			rel = nodes[owner].transform * rel
			owner = parents[owner]
		var key := "%d|%s|%s|%s|%s|%s" % [owner, m.kind, m.get("outline", true), m.get("emissive", 0), JSON.stringify(m.get("plaid", [])), cdat.nodes[i].get("noShadow", false)]
		if not groups.has(key):
			groups[key] = {"owner": owner, "vs": [], "ns": [], "cs": [], "us": [], "m": m, "shadow": not cdat.nodes[i].get("noShadow", false)} # Array 에 모아 마지막에 Packed 로
		var gr: Dictionary = groups[key]
		var col: Color = _mat_color(m, skin_color)
		var arr := (mi.mesh as ArrayMesh).surface_get_arrays(0)
		var nb := rel.basis.inverse().transposed()
		var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var ns = arr[Mesh.ARRAY_NORMAL]
		var us = arr[Mesh.ARRAY_TEX_UV]
		for k in vs.size():
			gr.vs.append(rel * vs[k])
			gr.ns.append((nb * ns[k]).normalized() if ns != null and ns.size() == vs.size() else Vector3.UP)
			gr.us.append(us[k] if us != null and us.size() == vs.size() else Vector2.ZERO)
			gr.cs.append(col)
		mi.layers = 0 # 조각 자체는 안 그림 (자리만)
	for key in groups:
		var gr: Dictionary = groups[key]
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = PackedVector3Array(gr.vs)
		arr[Mesh.ARRAY_NORMAL] = PackedVector3Array(gr.ns)
		arr[Mesh.ARRAY_COLOR] = PackedColorArray(gr.cs)
		arr[Mesh.ARRAY_TEX_UV] = PackedVector2Array(gr.us)
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mi := MeshInstance3D.new()
		mi.mesh = am
		mi.material_override = _merged_material(gr.m)
		drawn.append({"mi": mi, "m": gr.m, "merged": true})
		if not gr.shadow:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		nodes[int(gr.owner)].add_child(mi)
		merged_count += 1


# K.SKIN: G3.batch_mesh (shaders/batch.gd, 테스트 test_batch) 로 툰 조각을 몸 한 메시 (툰 1 + 외곽선 1). 그림 (체크 무늬)·basic (눈)·투명 조각은 따로.
# 바드 몸통은 폼마다 재질을 통째로 바꿔서 묶으면 안 따라감 → 그 재질만 정점 색 켬 (정점 색이 없는 메시라 흰색 = 모습 같음) = 묶음에서 빠짐
func _batch(cdat: Dictionary, baked_batch = null) -> void:
	# 몸통 재질은 옷 재질과 같은 것이라 (소매 등) 몸통만 복사본을 씀 — 원본을 바꾸면 그 재질 조각이 다 묶음에서 빠짐
	var tms = refs.get("torsoMat")
	if tms is Dictionary and torso is MeshInstance3D:
		for f in tms:
			var tm = mats[int(tms[f])]
			if tm is ShaderMaterial:
				var c := (tm as ShaderMaterial).duplicate() as ShaderMaterial
				c.set_shader_parameter("use_vertex_color", true)
				torso_mats[f] = c
		var cur: Material = (torso as MeshInstance3D).material_override
		for f in tms:
			if mats[int(tms[f])] == cur and torso_mats.has(f):
				(torso as MeshInstance3D).material_override = torso_mats[f]
	if baked_batch != null:
		# 구운 몸: 묶음은 .glb 에 이미 있음 (chars/baked_batch.gd) — 처음 보이기 (망치 등) 를 바꾼 뒤라 뼈를 한 번 다 맞춤
		batch = baked_batch
		batch.sync()
	else:
		for i in piece_mat:
			if cdat.mats[piece_mat[i]].get("skin", false):
				nodes[i].set_meta("tf_skin", true) # 묶음이 피부 정점 표시 (UV2.x = 1) 로 씀 → 툰 skin_tint·skin_emissive
		batch = G3.BATCH.new()
		batch.name = "G3Batch"
		batch.cache_key = "cast/" + char_id + "+" + hat_id if cast else "" # 새 몸은 색이 메시에 안 들어가 캐릭터마다 한 번만 묶음
		frame.add_child(batch)
		batch.build(frame, cast_material(skin_color) if cast else G3.toon_material(Color.WHITE, {"vertex_color": true, "outline": true}))
		batch.set_process(false) # 뼈 맞추기는 pose 안에서 (_sync_bones)
		batch.ready.connect(func(): batch.set_process(false), CONNECT_ONE_SHOT) # _process 가 있으면 고도가 ready 때 다시 켬 → 그 뒤에 끔
	# 매 프레임 다시 맞출 뼈만 고름: 조각 → 부모 조각 (없으면 frame) 사이에 움직이는 노드가 있는 뼈. 나머지 뼈는 자세가 늘 같음 (만들 때 batch 가 한 번 맞춤)
	var dyn := _dyn_nodes(cdat)
	_collect_nodes(refs.get("parts"), dyn) # 머리 박음 눌림
	_collect_nodes(refs.get("rig"), dyn)
	for h in refs.get("horns", []):
		_collect_nodes(h.get("segs"), dyn) # figureAnim 이 매 프레임 굽힘
	var idx := {}
	for i in nodes.size():
		idx[nodes[i]] = i
	var hide = batch.get_script().get_script_constant_map().get("HIDE_SCALE", 1e-6)
	bone_hide = float(hide)
	bone_groups.clear()
	bone_links.clear()
	bone_link_up.clear()
	bone_skel = batch.skel
	var group_of := {} # 부모 사슬 (노드 id 목록 글자) → bone_groups 번호
	var link_of := {} # 사슬 노드 → bone_links 번호
	for bi in batch.pieces.size():
		var par: int = batch.skel.get_bone_parent(bi)
		var stop: Node = batch.pieces[par] if par >= 0 else batch.root
		var piece: Node3D = batch.pieces[bi]
		var chain: Array[Node3D] = [] # 조각 바로 위부터 부모 조각 바로 아래까지 (곱하는 순서)
		var key := ""
		var moving := dyn.has(idx.get(piece, -1))
		var n: Node = piece.get_parent()
		while n != null and n != stop:
			chain.append(n as Node3D)
			key += "%d," % n.get_instance_id()
			moving = moving or dyn.has(idx.get(n, -1))
			n = n.get_parent()
		if not moving:
			continue
		if not group_of.has(key):
			group_of[key] = bone_groups.size()
			# 사슬 노드를 위에서부터 bone_links 에 (이미 있으면 그대로 — 노드의 사슬 끝 (부모 조각·root) 은 어느 사슬에서나 같음)
			for j in range(chain.size() - 1, -1, -1):
				if not link_of.has(chain[j]):
					link_of[chain[j]] = bone_links.size()
					bone_links.append(chain[j])
					bone_link_up.append(link_of[chain[j + 1]] if j + 1 < chain.size() else -1)
			var pieces: Array[Node3D] = []
			bone_groups.append({"chain": chain, "bones": [], "pieces": pieces, "link": link_of[chain[0]] if chain.size() > 0 else -1})
		var g: Dictionary = bone_groups[group_of[key]]
		g.bones.append(bi)
		g.pieces.append(piece)
	for g in bone_groups:
		g.bones = PackedInt32Array(g.bones)
	bone_link_xf.resize(bone_links.size())
	for i in piece_mat:
		var mi := nodes[i] as MeshInstance3D
		if mi.layers != 0:
			drawn.append({"mi": mi, "m": cdat.mats[piece_mat[i]], "merged": false})
	drawn.append({"mi": batch.mi, "m": {"kind": "toon"}, "merged": true})
	merged_count = 1


# refs 안의 {node: i} 를 다 모음
static func _collect_nodes(v, out: Dictionary) -> void:
	if v is Dictionary:
		if v.has("node") and v.size() == 1:
			out[int(v.node)] = true
			return
		for k in v:
			_collect_nodes(v[k], out)
	elif v is Array:
		for x in v:
			_collect_nodes(x, out)


# 합친 표면 재질: 색은 정점 색 (흰 바탕 × 정점 색)
static func _merged_material(m: Dictionary) -> Material:
	if m.kind == "basic":
		if not m.get("double", false):
			return G3.basic_material(Color.WHITE, {"vertex_color": true}) # c8-fix F2: 가까운 몸 깎기를 받는 셰이더 재질 (정점 색은 sRGB 그대로 — 예전 표준 재질과 같은 색)
		var b := StandardMaterial3D.new() # 양면 (지금 몸 자료엔 없음): 예전 표준 재질 그대로 — 가까운 몸 깎기는 안 받음
		b.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		b.vertex_color_use_as_albedo = true
		b.vertex_color_is_srgb = true # 정점 색은 sRGB 그대로 (Color 값)
		b.cull_mode = BaseMaterial3D.CULL_DISABLED
		return b
	var opts := {"outline": m.get("outline", true), "vertex_color": true}
	if int(m.get("emissive", 0)) != 0:
		opts.emissive = int(m.emissive)
	if m.has("plaid"):
		_plaid_opts(opts, m.plaid)
	return G3.toon_material(Color.WHITE, opts)


# 노드 표 번호 {node: i} → 노드 (없으면 null)
func _n(r) -> Node3D:
	if r is Dictionary and r.has("node"):
		return nodes[int(r.node)]
	return null


# ---------- 만든 몸 자료 (tools/gen-bodies.mjs 가 client/figure.js 에서 뽑은 chars/data/bodies.bin) ----------
# 파일 = [u32 풀린 크기] + gzip( [u32 표 길이] [표 JSON] [float32 정점 덩어리] ), 정점은 덩어리 안 [float 시작, 개수]
static var _cache := {}


static func _data() -> Dictionary:
	if not _cache.has("data"):
		var f := FileAccess.get_file_as_bytes("res://chars/data/bodies.bin")
		var raw := f.slice(4).decompress(f.decode_u32(0), FileAccess.COMPRESSION_GZIP)
		var jl := raw.decode_u32(0)
		_cache.data = JSON.parse_string(raw.slice(4, 4 + jl).get_string_from_utf8())
		_cache.blob = raw.slice(4 + jl).to_float32_array()
		_cache.meshes = {}
		_cache.plaid = {}
	return _cache.data


static func _floats(r) -> PackedFloat32Array:
	if r == null:
		return PackedFloat32Array()
	var b: PackedFloat32Array = _cache.blob
	return b.slice(int(r[0]), int(r[0]) + int(r[1]))


# 정점 묶음 → ArrayMesh (몸끼리 같이 씀). three 는 반시계가 앞면, 고도는 시계가 앞면 → 삼각형 두 점을 바꿈. uv 의 v 는 뒤집음
static func _mesh(data: Dictionary, gi: int) -> ArrayMesh:
	if _cache.meshes.has(gi):
		return _cache.meshes[gi]
	var g: Dictionary = data.geos[gi]
	var pos := _floats(g.pos)
	var nor := _floats(g.get("nor"))
	var uvs := _floats(g.get("uv"))
	var n := int(g.n)
	var vs := PackedVector3Array()
	var ns := PackedVector3Array()
	var us := PackedVector2Array()
	vs.resize(n)
	if nor.size() == n * 3:
		ns.resize(n)
	if uvs.size() == n * 2:
		us.resize(n)
	for tri in range(0, n - 2, 3):
		for k in 3:
			var src: int = tri + k
			var dst: int = tri + [0, 2, 1][k]
			vs[dst] = Vector3(pos[src * 3], pos[src * 3 + 1], pos[src * 3 + 2])
			if ns.size() == n:
				ns[dst] = Vector3(nor[src * 3], nor[src * 3 + 1], nor[src * 3 + 2])
			if us.size() == n:
				us[dst] = Vector2(uvs[src * 2], 1.0 - uvs[src * 2 + 1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = vs
	if ns.size() == n:
		arr[Mesh.ARRAY_NORMAL] = ns
	if us.size() == n:
		arr[Mesh.ARRAY_TEX_UV] = us
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_cache.meshes[gi] = am
	return am


# 재질 하나 (gen-bodies.mjs mats 한 줄)
static func _mat_color(m: Dictionary, skin: Color) -> Color:
	if m.get("skin", false):
		return skin
	if m.get("shade", false):
		# 근육 홈 = 피부 × FIGURE_MUSCLE_SHADE. 구운 몸 manifest 는 건축가 안전모 테 값도 (figure.js fig.shade k·contrast: 모자 × FIGURE_HAT_TRIM, 어두운 모자면 흰색 쪽으로)
		if m.get("contrast", false) and skin.r * 0.3 + skin.g * 0.59 + skin.b * 0.11 < C.FIGURE_TRIM_DARK:
			return skin.lerp(Color.WHITE, C.FIGURE_TRIM_LIGHTEN)
		var k: float = float(m.get("shadeK", C.FIGURE_MUSCLE_SHADE))
		return Color(skin.r * k, skin.g * k, skin.b * k)
	return Color.from_rgba8((int(m.color) >> 16) & 0xff, (int(m.color) >> 8) & 0xff, int(m.color) & 0xff)


static func _material(m: Dictionary, skin: Color) -> Material:
	var col := _mat_color(m, skin)
	var alpha: float = m.opacity if m.get("transparent", false) else 1.0
	if m.kind == "basic":
		# c8-fix F2: 눈 흰자·눈동자·빛나는 조각 = 빛 안 받는 셰이더 재질 (G3.basic_material — 예전 표준 재질과 같은 색). 표준 재질은 가까운 몸 깎기 (near_cut) 를 못 받아
		# 눈앞에서 몸은 점점이 빠지는데 눈알만 불투명하게 떠 있었음. near_cut 값은 툰 재질처럼 화풍 맞추기 (baked_look.style) 가 넣음. 재질 수는 예전과 같음 (몸마다 재질 표 한 줄에 하나)
		if not m.get("double", false):
			return G3.basic_material(Color(col.r, col.g, col.b, alpha), {"alpha": alpha < 1.0})
		var b := StandardMaterial3D.new() # 양면 (지금 몸 자료엔 없음): 예전 표준 재질 그대로 — 가까운 몸 깎기는 안 받음
		b.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		b.albedo_color = Color(col.r, col.g, col.b, alpha)
		if alpha < 1.0:
			b.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		b.cull_mode = BaseMaterial3D.CULL_DISABLED
		return b
	var opts := {"outline": m.get("outline", true), "opacity": alpha}
	if int(m.get("emissive", 0)) != 0:
		opts.emissive = int(m.emissive)
	if m.has("plaid"):
		_plaid_opts(opts, m.plaid)
	return G3.toon_material(col, opts)


# 체크 무늬 재질 값 (figure.js plaidTexture: repeat FIGURE_PLAID_REPEAT, magFilter Nearest — 밉맵은 three 기본처럼 만듦)
static func _plaid_opts(opts: Dictionary, fills: Array) -> void:
	opts.map = _plaid(fills)
	opts.map_repeat = C.FIGURE_PLAID_REPEAT
	opts.map_nearest = true


# 체크 무늬 천 (figure.js plaidTexture: 32×32 에 칠한 사각형을 그 투명도로 겹침)
static func _plaid(fills: Array) -> Texture2D:
	var key := JSON.stringify(fills)
	if not _cache.has("plaid"):
		_cache.plaid = {} # 구운 몸 (.glb) 만 쓰면 bodies.bin 을 안 읽어 캐시가 아직 없음
	if _cache.plaid.has(key):
		return _cache.plaid[key]
	var img := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
	for f in fills:
		var c := Color.html(str(f[0]))
		var a: float = f[1]
		for y in range(int(f[3]), mini(32, int(f[3]) + int(f[5]))):
			for x in range(int(f[2]), mini(32, int(f[2]) + int(f[4]))):
				img.set_pixel(x, y, img.get_pixel(x, y).lerp(Color(c.r, c.g, c.b, 1.0), a))
	img.generate_mipmaps() # three CanvasTexture 기본 (minFilter LinearMipmapLinear)
	var tex := ImageTexture.create_from_image(img)
	_cache.plaid[key] = tex
	return tex


# 자동 로드 Store (이름으로 직접 쓰면 '-s' 테스트 실행에선 컴파일이 안 됨 → 노드로 찾음, 없으면 null)
static func _store():
	return _autoload("Store")


static var _al := {} # 찾은 자동 로드 (W15: 몸마다 프레임마다 5번 get_node 하던 것)


static func _autoload(name: String):
	var n = _al.get(name)
	if n != null and is_instance_valid(n):
		return n
	var ml = Engine.get_main_loop()
	n = ml.root.get_node_or_null(name) if ml is SceneTree else null
	if n != null:
		_al[name] = n
	return n


# ---------- 매 프레임 (World 가 부름) ----------
# ---- 외곽선 거리 (W31, world/bodies.gd 가 카메라 거리로 부름): 먼 몸은 외곽선 껍질 (next_pass — 몸이 한 번 더 그려짐) 을 뗌.
# 처음 부를 때 이 몸의 재질 중 외곽선을 가진 것을 모아 (나눠 쓰는 재질은 건드리지 않음) 가까울 땐 굵기가 거리로 줄어드는 사본 (G3.far_outline) 으로 바꿔 둠
const OUTLINE_SHADER := "res://shaders/outline.gdshader"
static var _ol_owner := {} # 재질 id → 몸 id (먼저 모은 몸이 주인)
const OL_OWNER_MAX := 1024


# W50: 몸을 만들고 지울 때마다 재질 id 가 쌓이기만 하던 것 — 한계를 넘으면 사라진 재질의 기록을 버림
static func prune_ol_owner() -> int:
	if _ol_owner.size() <= OL_OWNER_MAX:
		return 0
	var n := 0
	for k in _ol_owner.keys():
		if instance_from_id(int(k)) == null:
			_ol_owner.erase(k)
			n += 1
	return n
var _ol: Array = [] # [[재질, 가까울 때 외곽선, 그 외곽선의 원본 (공용 외곽선)]]
var _ol_built := false
var _ol_far := false


func set_outline_far(far: bool) -> void:
	if cast:
		far = false # 사람 먹선은 멀어도 안 뗌 (2px 까지만 가늘어짐)
	if not _ol_built:
		_collect_outline()
	if _ol.is_empty():
		return
	var off := far or not G3.outline_on
	var e0: Array = _ol[0]
	if _ol_far == far and (e0[0] as Material).next_pass == (null if off else _ol_pass(e0)):
		return
	_ol_far = far
	for e in _ol:
		(e[0] as Material).next_pass = null if off else _ol_pass(e)


# 이 몸에 붙일 외곽선 사본: 보통은 가까운 몸 깎기를 같이 받는 것, 깎기를 꺼 둔 동안 (set_near_cut_off) 은 안 깎는 것 (G3.far_outline(원본, false))
func _ol_pass(e: Array) -> Material:
	var o: Material = G3.far_outline(e[2], false) if _nc_off else e[1]
	return _thin_pass(o) if _thin < 1.0 else o # c10-fix F1: 옅은 동안은 이 몸만의 사본 (파일 끝)


# ---- c8-fix F3 가까운 몸 깎기 끄기 (world/cam_rig.gd 가 부름: 승자 클로즈업·내 이모트 셀카 대상) ----
# 클로즈업 카메라는 앞이 막히면 가슴에서 WC.VICTORY_PULL[1] (0.6 m) 까지 다가감 = 가까운 몸 깎기 거리 (G3K.NEAR_CUT) 안 → 주인공 몸이 방충망 무늬로 빠졌음.
# 끄는 동안: 이 몸이 지금 그리는 재질 (툰·눈·외부 모델 부품·소품, 반투명이면 안쪽 재질) 의 near_cut 을 0 으로 (원래 값은 기억), 외곽선은 안 깎는 사본으로 (몸만 끄면 선 없는 몸이 됨).
# 끄는 동안 새로 끼워지는 재질 (유령화·무적 반투명, 바드 폼 몸통) 은 pose 끝에서 다시 훑어 같이 끔. 되돌리면 기억한 값 그대로
var _nc_off := false
var _nc_saved := {} # 재질 id → [재질, 원래 near_cut]
var _nc_seen := {} # 훑어 본 재질 id
var _nc_mis: Array = [] # 이 몸 아래 메시 노드 (끌 때 한 번 모음)
var _nc_ext = null # 모을 때의 외부 모델 (나중에 붙으면 다시 모음)


func set_near_cut_off(off: bool) -> void:
	if off == _nc_off:
		return
	_nc_off = off
	if off:
		_nc_sweep()
	else:
		for e in _nc_saved.values():
			(e[0] as ShaderMaterial).set_shader_parameter("near_cut", e[1])
		_nc_saved.clear()
		_nc_seen.clear()
		_nc_mis.clear()
		_nc_ext = null
	if _ol_built:
		for e in _ol:
			if (e[0] as Material).next_pass != null:
				(e[0] as Material).next_pass = _ol_pass(e)


func near_cut_off() -> bool:
	return _nc_off


# 재질의 원래 near_cut (깎기를 꺼 둔 동안 0 으로 덮인 재질이면 기억해 둔 값)
func _near_cut_of(m: ShaderMaterial):
	var e = _nc_saved.get(m.get_instance_id())
	return e[1] if e != null else m.get_shader_parameter("near_cut")


func _nc_sweep() -> void:
	if _nc_mis.is_empty() or _nc_ext != ext:
		_nc_mis = find_children("*", "MeshInstance3D", true, false)
		_nc_ext = ext
	for mi in _nc_mis:
		if not is_instance_valid(mi):
			continue
		var m := GhostDepth.inner((mi as MeshInstance3D).material_override) as ShaderMaterial
		if m == null or _nc_seen.has(m.get_instance_id()):
			continue
		_nc_seen[m.get_instance_id()] = true
		var nc = m.get_shader_parameter("near_cut")
		if nc == null or Vector2(nc) == Vector2.ZERO:
			continue
		_nc_saved[m.get_instance_id()] = [m, nc]
		m.set_shader_parameter("near_cut", Vector2.ZERO)


func outline_far() -> bool:
	return _ol_far


static var _prop_ink := {} # 공용 외곽선 id → 소품이 나눠 쓰는 사본

# 외곽선을 모은 뒤에 붙은 재질 (카드 소품·풍선) 도 몸과 같은 사본으로: 안 그러면 눈앞에서 소품 면만 빠지고 먹선 껍질이 까맣게 남음
# old = 갈아 끼우기 앞의 재질 (버림)
func _ol_add(m: Material, old: Material = null) -> void:
	if old != null:
		_ol = _ol.filter(func(e): return e[0] != old)
	var np := m.next_pass as ShaderMaterial
	if not _ol_built or np == null:
		return
	if not _prop_ink.has(np.get_instance_id()):
		var d := G3.far_outline(np).duplicate() as Material
		d.next_pass = null # 몸 먹선에 붙는 종이색 테 (world.gd paper_rim) 는 소품엔 없음 — 그리기 수 그대로
		_prop_ink[np.get_instance_id()] = d
	var e := [m, _prop_ink[np.get_instance_id()], np]
	_ol.append(e)
	m.next_pass = null if _ol_far else _ol_pass(e)


# ---- 그림자 거리 (W32, world/bodies.gd 가 부름): 너무 멀거나 (shadow_calc.far_off) 몸도 그림자 자리도 시야 밖인 몸은 해 그림자를 끔 (그림자 패스 삼각형이 몸마다 줄음).
# 처음 부를 때 이 몸의 해 그림자를 던지는 메시 (SHADOWS 켬·그림자 전용) 를 모아 원래 설정을 기억, 켜면 그대로 되돌림. 이후에 붙은 메시는 안 건드림 (계속 던짐)
var _sh: Array = [] # [[MeshInstance3D, 원래 cast_shadow]]
var _sh_built := false
var _sh_off := false


# W37: 코드 몸 (조각 합친 SkinnedMesh 하나) 은 외곽선 껍질 (next_pass) 이 있어 해 그림자 패스가 같은 메시를 두 번 그림 (껍질도 한 번 더 제출) →
# 보이는 메시는 그림자를 끄고 같은 메시·스킨·뼈대의 그림자 전용 쌍둥이 (재질 없음 = 껍질 없음) 가 던짐. 판 몸 (World bodies._make) 만 부름. WC.SHADOW.batch_twin
var _twin: MeshInstance3D = null


func add_batch_shadow_twin() -> void:
	if _twin != null or batch == null or ext != null or not WC.shadow_opt or not WC.batch_twin_on or not bool(WC.SHADOW.get("batch_twin", false)):
		return
	var src: MeshInstance3D = batch.mi
	if src == null or src.mesh == null or src.get_parent() == null or _sh_built:
		return
	var tw := MeshInstance3D.new()
	tw.name = "batch_sh"
	tw.mesh = src.mesh
	tw.skin = src.skin
	tw.transform = src.transform
	tw.layers = src.layers
	tw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	src.get_parent().add_child(tw)
	if src.skin != null and batch.skel != null:
		tw.skeleton = tw.get_path_to(batch.skel)
	src.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_twin = tw


func set_shadow_off(off: bool) -> void:
	if off == _sh_off:
		return
	if not _sh_built:
		_collect_shadow()
	_sh_off = off
	for e in _sh:
		var mi = e[0]
		if not is_instance_valid(mi):
			continue
		if int(e[1]) == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			(mi as Node3D).visible = not off # 그림자 전용 메시는 cast OFF 로 끄면 화면에 그려져 버림 (OFF = 그림자만 안 던짐) → 숨김으로
		else:
			(mi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if off else int(e[1])


func shadow_off() -> bool:
	return _sh_off


func _collect_shadow() -> void:
	_sh_built = true
	for mi in find_children("*", "MeshInstance3D", true, false):
		var cs: int = (mi as GeometryInstance3D).cast_shadow
		if cs != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			_sh.append([mi, cs])


func _collect_outline() -> void:
	_ol_built = true
	var me := get_instance_id()
	var seen := {}
	for mi in find_children("*", "MeshInstance3D", true, false):
		var mats := []
		var m3 := mi as MeshInstance3D
		if m3.material_override != null:
			mats.append(m3.material_override)
		elif m3.mesh != null:
			for i in m3.mesh.get_surface_count():
				var m: Material = m3.get_surface_override_material(i)
				mats.append(m if m != null else m3.mesh.surface_get_material(i))
		for m in mats:
			if m == null or seen.has(m.get_instance_id()) or m.next_pass == null:
				continue
			seen[m.get_instance_id()] = true
			var np := m.next_pass as ShaderMaterial
			if np == null or np.shader == null or np.shader.resource_path != OUTLINE_SHADER:
				continue
			if _ol_owner.has(m.get_instance_id()) and _ol_owner[m.get_instance_id()] != me and instance_from_id(int(_ol_owner[m.get_instance_id()])) != null:
				continue # 다른 몸과 나눠 쓰는 재질
			_ol_owner[m.get_instance_id()] = me
			prune_ol_owner()
			var far_o: Material = G3.far_outline(np)
			var e := [m, far_o, np]
			_ol.append(e)
			if G3.outline_on:
				m.next_pass = _ol_pass(e)


func pose(p: Dictionary, now_ms: float) -> void:
	pid = int(p.id)
	posed = true
	if dummy:
		_dummy_pose(p, now_ms)
		return
	if cstill != "": # 동상·앞유리에 붙은 몸은 굳어 있음
		return
	while not _others.is_empty() and Motion_.now_ms() >= float(_others[0].at):
		on_event(_others.pop_front().e)
	if not _parent_shown():
		# 몸 자리가 숨음 (죽음·마스터): 자세 계산을 쉼. 다시 보이면 처음처럼 (몸 자체만 숨긴 1인칭 내 몸은 1인칭 팔이 관절을 베끼니 계속)
		_ragdoll(p)
		last_ms = null
		prev_pos = null
		return
	var dt := 0.0 if last_ms == null else clampf((now_ms - last_ms) / 1000.0, 0.0, 0.1)
	var view = _autoload("View")
	if view != null:
		dt *= float(view.time_scale) # KO 슬로모션·히트스톱 (JS main.js dt × ko.timeScale)
	last_ms = now_ms
	var t0 := Prof.now() # 성능 구간 (--perf-log 만)
	var pos := _view_pos(p)
	_move_state(p, pos, dt)
	loaded = p.get("loaded", false) == true
	var st := _anim_state(p, now_ms)
	t0 = _prof("몸 움직임 상태", t0)
	var rw = _ragdoll(p)
	if rw != null:
		rw.restore(self)
	if cast:
		_cast_anim(p, st, dt)
		_cast_apply(dt)
	else:
		_figure_anim(st, dt)
		_apply(dt)
	t0 = _prof("몸 figureAnim", t0)
	if rw != null:
		_ragdoll_capture(rw, p, st, pos, dt)
		rw.apply(self)
	t0 = _prof("몸 래그돌 잡기·넣기", t0)
	_sync_bones()
	t0 = _prof("몸 코드 묶음 뼈", t0)
	if ext != null:
		ext.sync(st)
	t0 = _prof("몸 외부 몸 sync", t0)
	_apply_opacity()
	_fx_colors(p)
	if _nc_off:
		_nc_sweep() # c8-fix F3: 가까운 몸 깎기를 꺼 둔 동안 새로 끼워진 재질 (반투명·폼 몸통) 도 같이 끔
	if _thin < 1.0:
		_thin_sweep() # c10-fix F1: 옅은 동안 새로 끼워진 재질도 같이 옅게
	_prof("몸 재질 (투명·색 효과)", t0)
	# 맞은 순간 찌그러짐 (G5 fx.squash_amount, render.js g.scale): 게임 (x, y 넓게, z 낮게) = 고도 (x, z 넓게, y 낮게)
	var sq := _fx_amount("squash_amount")
	scale = Vector3(1.0 + 0.28 * sq, 1.0 - 0.32 * sq, 1.0 + 0.28 * sq) if not cast else _cast_scale()


# 속도·공중·걷기·착지·경직 회복·2단 점프·공중 대시·가만히 (render.js animate·figureFlight·figureHabits)
func _move_state(p: Dictionary, pos: Vector3, dt: float) -> void:
	if prev_pos == null or dt <= 0.0:
		prev_pos = pos
		return
	var pp: Vector3 = prev_pos
	var vx := (pos.x - pp.x) / maxf(dt, 1e-3)
	var vy := (pos.y - pp.y) / maxf(dt, 1e-3)
	var vzr := (pos.z - pp.z) / maxf(dt, 1e-3)
	prev_pos = pos
	var k := 1.0 - exp(-C.ANIM_SMOOTH * dt)
	hs += (Vector2(vx, vy).length() - hs) * k
	vz += (vzr - vz) * k
	var air := absf(vz) > C.ANIM_AIR_VZ or not _feet_on_ground(pos)
	var walking := not air and hs > C.ANIM_WALK_MIN_SPEED
	if walking:
		walk += dt * hs * C.ANIM_WALK_FREQ * float(Pose.gait_of(char_id).freq)
	vxs += (vx - vxs) * k
	vys += (vy - vys) * k
	var stunned: bool = p.get("stunned", false)
	# 구르기: 경직 중 빠르게 날아가면 날아가는 쪽으로 머리부터
	var fast := hs > C.FIGURE_TUMBLE_MIN_SPEED
	tumbling = stunned and (fast or (tumbling and hs > C.FIGURE_TUMBLE_MIN_SPEED * 0.4))
	var yaw: float = p.get("yaw", 0.0)
	if tumbling:
		tumbled = true
		var lx := cos(yaw) * vxs + sin(yaw) * vys
		var ly := -sin(yaw) * vxs + cos(yaw) * vys
		var ln := Vector2(lx, ly).length()
		if ln > 0.5:
			tumble_axis = Vector3(-ly / ln, lx / ln, 0)
		tumble_spin += dt * C.FIGURE_TUMBLE_SPEED
	elif tumble_spin != 0.0:
		var to := PI * 2 * ceilf(tumble_spin / (PI * 2) - 0.25)
		tumble_spin += (to - tumble_spin) * k
		if absf(to - tumble_spin) < 0.01:
			tumble_spin = 0.0
	tumble_amt += ((1.0 if tumbling else 0.0) - tumble_amt) * k
	# 경직이 풀리면 (땅에 닿은 뒤) 쪼그렸다 일어남
	if was_stunned and not stunned:
		recover_pending = true
	if stunned:
		recover_pending = false
	was_stunned = stunned
	if recover_pending and not air:
		recover = 1.0
		recover_pow = 1.0 if tumbled else 0.5
		recover_pending = false
		tumbled = false
	recover = maxf(0.0, recover - dt / C.FIGURE_RECOVER_S)
	# 착지: 떨어진 속도만큼 무릎
	if air:
		fall_vz = minf(fall_vz, vz)
	elif fall_vz < -C.ANIM_AIR_VZ:
		land = 1.0
		land_pow = minf(1.0, -fall_vz / C.FIGURE_LAND_FALL_VZ)
		fall_vz = 0.0
	else:
		fall_vz = 0.0
	land = maxf(0.0, land - dt / C.FIGURE_LAND_S)
	# 2단 점프 공중제비 (airJump 이벤트가 flip = 0)
	if flip >= 0.0:
		flip += dt
		if stunned or flip >= C.FIGURE_FLIP_S:
			flip = -1.0
	# 몸 기준 가속도
	if pvxs != null and dt > 0.0:
		var ax: float = (vxs - pvxs) / dt
		var ay: float = (vys - pvys) / dt
		acc_f = cos(yaw) * ax + sin(yaw) * ay
		acc_s = -sin(yaw) * ax + cos(yaw) * ay
	pvxs = vxs
	pvys = vys
	# 공중 대시: 공중에서 남은 공중 대시가 줄면 슈퍼맨 자세 잠깐
	var ad = p.get("airDashes")
	if air and ad != null and air_dashes_prev != null and float(ad) < float(air_dashes_prev):
		air_dash_t = C.FIGURE_AIR_DASH.s
	air_dashes_prev = ad
	air_dash_t = 0.0 if stunned else maxf(0.0, air_dash_t - dt)
	var busy := walking or air or stunned or act != null or float(p.get("emote", -1)) >= 0 or bool(p.get("noIdle", false)) # noIdle: 대기실 큰 캐릭터 (외부 몸) — 평소 버릇 동작 안 함
	idle_t = 0.0 if busy else idle_t + dt
	t += dt
	dizzy = maxf(0.0, dizzy - dt)
	rage_k = clampf(float(p.get("damage", 0.0)) / C.BERSERK_RAGE_PCT, 0.0, 1.0) if char_id == "berserker" else 0.0
	# 유령화: 반투명 느리게 일렁, 부활·콤보 뒤 무적은 빠르게 깜빡 (render.js)
	var ms := Motion_.now_ms() * 1.0
	if float(p.get("ghostLeft", 0.0)) > 0.0:
		opacity = 0.35 + 0.1 * sin(ms / 120.0)
	elif float(p.get("shieldLeft", 0.0)) > 0.0 or float(p.get("iframeLeft", 0.0)) > 0.0:
		opacity = 0.45 + 0.25 * sin(ms / 60.0)
	else:
		opacity = 1.0
	# 판 끝 승자: 승리 포즈 시간
	var won := _is_winner(p)
	vic_t = (vic_t + dt if vic_t >= 0.0 else 0.0) if won else -1.0
	emote_t = emote_t + dt if float(p.get("emote", -1)) >= 0 else 0.0
	set_meta("air", air)
	set_meta("walking", walking)


func _is_winner(p: Dictionary) -> bool:
	if show_win: # 우승 표지·꾸미기 종이
		return true
	var store = _store()
	if store == null:
		return false
	var st: Dictionary = store.state
	if st.get("phase") != "over" or st.get("practice", false):
		return false
	# 마지막 킬 슬로모션 동안 (View.victory_stage 'slow') 은 아직 — 클로즈업과 함께 포즈 시작 (render.js winners·victoryHold)
	var view = _autoload("View")
	if view != null:
		if str(view.victory_stage) == "slow":
			return false
		if view.victory_id != null and int(view.victory_id) == pid:
			return true
	var rd: Dictionary = st.get("round", {})
	for w in rd.get("winnerIds", []):
		if int(w) == pid:
			return true
	var wt = rd.get("winnerTeam")
	return wt != null and p.get("team") == wt


const _CORNERS: Array[Vector2] = [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]


# 발밑 (네 모서리) 바로 아래가 바닥·블록인가 (render.js feetOnGround)
func _feet_on_ground(s: Vector3) -> bool:
	if s.z <= 0.03 and s.z > -0.3:
		return true
	var store = _store()
	if store == null:
		return true
	var f: Dictionary = store.state.get("field", {})
	var grid: PackedByteArray = store.grid
	if f.is_empty():
		return true
	var w := int(f.w)
	var dd := int(f.d)
	var hh := int(f.get("h", C.GRID_H))
	var h: float = C.PLAYER_HALF
	for c in _CORNERS:
		var gx := floori(s.x + c.x * h)
		var gy := floori(s.y + c.y * h)
		var gz := floori(s.z - 0.08)
		if gx < 0 or gy < 0 or gx >= w or gy >= dd or gz >= hh:
			continue
		if gz < 0:
			return true
		var i := (gz * dd + gy) * w + gx
		if i < grid.size() and grid[i] != 0:
			return true
	return false


# figureAnim 에 넘길 상태 (render.js figureAnim(fig, {...}))
func _anim_state(p: Dictionary, now_ms: float) -> Dictionary:
	basic_step(p)
	return {
		"air": get_meta("air", false), "walking": get_meta("walking", false), "hs": hs, "walk": walk, "vz": vz, "t": t,
		"stunned": p.get("stunned", false), "emote": int(p.get("emote", -1)), "emoteT": emote_t, "victory": vic_t, "pose": str(p.get("pose", "")),
		"hit": _hit_for(p, now_ms), "act": _act_for(now_ms), "accF": acc_f, "accS": acc_s,
		"mvF": cos(float(p.get("yaw", 0.0))) * vxs + sin(float(p.get("yaw", 0.0))) * vys, "mvS": -sin(float(p.get("yaw", 0.0))) * vxs + cos(float(p.get("yaw", 0.0))) * vys, "vw": Vector2(vxs, vys), # W43 몸 기준 이동 (앞·왼쪽 m/s)·월드 이동
		"tumble": tumble_amt, "recover": recover * recover_pow, "land": land * land_pow,
		"flip": flip / C.FIGURE_FLIP_S if flip >= 0.0 else -1.0, "idle": idle_t, "airDash": air_dash_t / C.FIGURE_AIR_DASH.s,
		"form": str(p.get("bard", {}).get("form", "")) if p.get("bard") is Dictionary else "", "dizzy": dizzy / C.BERSERK_DIZZY_S, "punch": _fx_amount("punch_amount"), "whirl": _whirl_time(p), "glide": p.get("bard") is Dictionary and float(p.bard.get("glideLeft", 0.0)) > 0.0 and get_meta("air", false), "amp": p.get("bard") is Dictionary and float(p.bard.get("ampLeft", 0.0)) > 0.0,
		"loaded": p.get("loaded", false) == true, "ammo": float(p.get("cannon", {}).get("ammo", 3)) if p.get("cannon") is Dictionary else 3.0,
	}


# ---------- 몸 자세 (figure.js figureAnim) ----------
func _figure_anim(st: Dictionary, dt: float) -> void:
	var T := Motion.rest_pose(d)
	var tt: float = st.t
	var hit_ = st.hit
	if hit_ != null and hit_.id != sway_id:
		sway_id = hit_.id
		sw.x = hit_.dx * C.FIGURE_HIT_LEAN * hit_.pow
		sw.y = hit_.dy * C.FIGURE_HIT_LEAN * hit_.pow
		sw.vx = hit_.dx * C.FIGURE_HIT_KICK * hit_.pow
		sw.vy = hit_.dy * C.FIGURE_HIT_KICK * hit_.pow
	var frozen: bool = hit_ != null and hit_.age < hit_.stop
	if not frozen:
		Motion.step_sway(sw, dt)
	var actv = st.act
	cur_act = actv
	if st.walking:
		Pose.gait_pose(T, d, st.hs, st.walk, Pose.gait_of(char_id))
	else:
		T.waistPitch = d.hunch + sin(tt * 2.0) * 0.02 # 숨쉬기
		for i in 2:
			T.shOut[i] += sin(tt * 1.7 + i) * 0.03
		if char_id == "hunter" and actv == null:
			# 사냥꾼 킁킁: 몇 초마다 고개를 내밀고 빠르게 까딱
			var ph := fmod(tt, C.FIGURE_SNIFF_EVERY)
			var on := sin(PI * ph / C.FIGURE_SNIFF_LEN) if ph < C.FIGURE_SNIFF_LEN else 0.0
			T.neckPitch += on * (0.25 + sin(tt * 38.0) * 0.12)
			T.waistPitch += on * 0.12
	if st.air:
		Pose.air_pose(T, d, st.vz, tt, actv != null and actv.phase != "broken")
	if st.airDash > 0.0 and not st.stunned:
		Pose.overlay_t(T, Pose.SUPERMAN, minf(1.0, st.airDash * 4.0))
	if not st.stunned and not (st.flip >= 0.0):
		Pose.acc_lean(T, st.accF, st.accS)
	if st.flip >= 0.0:
		var tuck := minf(1.0, minf(st.flip * 5.0, (1.0 - st.flip) * 3.0))
		T.thFwd = [1.9 * tuck, 1.9 * tuck]
		T.knee = [2.2 * tuck, 2.2 * tuck]
		T.shFwd = [1.2 * tuck, 1.2 * tuck]
		T.shOut = [0.3, 0.3]
		T.elbow = [1.6 * tuck, 1.6 * tuck]
		T.waistPitch = 0.5 * tuck
		T.neckPitch = 0.3 * tuck
	if st.stunned:
		# 맞고 날아가는 중: 팔다리를 크게 벌리고 버둥
		T.shOut = [1.5 + sin(tt * 20.0) * 0.3, 1.5 + cos(tt * 18.0) * 0.3]
		T.shFwd = [sin(tt * 16.0) * 0.5, cos(tt * 15.0) * 0.5]
		T.thOut = [0.35, 0.35]
		T.thFwd = [sin(tt * 17.0) * 0.5, -sin(tt * 17.0) * 0.5]
		T.knee = [0.5, 0.5]
		T.neckPitch = -0.3
		T.waistRoll = 0.0
		T.waistSide = 0.0
		if st.tumble > 0.0:
			var c: float = st.tumble
			for i in 2:
				T.thFwd[i] = T.thFwd[i] * (1.0 - c) + 1.6 * c
				T.knee[i] = T.knee[i] * (1.0 - c) + 2.0 * c
				T.shFwd[i] = T.shFwd[i] * (1.0 - c) + 1.0 * c
				T.shOut[i] = T.shOut[i] * (1.0 - c) + 0.6 * c
			T.elbow = [1.2, 1.2]
			T.waistPitch = 0.6 * c
			T.neckPitch = 0.4 * c
	elif st.recover > 0.0:
		# 경직이 풀림: 쪼그려 앉았다가 손으로 균형 잡으며 일어남
		var r: float = st.recover * st.recover * (3.0 - 2.0 * st.recover)
		for i in 2:
			T.thFwd[i] += 1.1 * r
			T.knee[i] += 1.9 * r
			T.shFwd[i] += 0.7 * r
			T.shOut[i] += 0.6 * r
			T.elbow[i] += 0.3 * r
		T.waistPitch += 0.55 * r
		T.neckPitch -= 0.45 * r
	if st.land > 0.0 and not st.air and not st.stunned:
		# 착지: 무릎을 굽혀 받음
		var l: float = st.land
		for i in 2:
			T.thFwd[i] += 0.6 * C.FIGURE_LAND_KNEE * l
			T.knee[i] += 1.1 * C.FIGURE_LAND_KNEE * l
			T.shOut[i] += 0.5 * l
		T.waistPitch += 0.3 * C.FIGURE_LAND_KNEE * l
		T.neckPitch -= 0.2 * C.FIGURE_LAND_KNEE * l
	if st.dizzy > 0.0 and not st.stunned:
		# 소용돌이 끝: 어지러워 비틀 — 허리·고개가 느리게 휘청, 무릎 풀리고 팔은 허우적
		var z := minf(1.0, st.dizzy * 1.5)
		T.waistSide += sin(tt * 4.5) * 0.35 * z
		T.waistRoll += sin(tt * 2.9) * 0.4 * z
		T.neckPitch += sin(tt * 3.7) * 0.3 * z - 0.15 * z
		for i in 2:
			T.knee[i] += (0.45 + sin(tt * 4.5 + i * 2) * 0.25) * z
			T.thFwd[i] += 0.25 * z
			T.shOut[i] += (0.7 + sin(tt * 6.0 + i * 1.7) * 0.4) * z
			T.elbow[i] += 0.4 * z
	_costume_pose(T, st, actv, tt)
	if st.idle > C.FIGURE_IDLE_AFTER and not st.walking and not st.air and not st.stunned and actv == null and st.emote < 0 and not (st.victory >= 0.0):
		# 평소 버릇: 가만히 있으면 몇 초마다 캐릭터별 짧은 동작
		var hb = C.FIGURE_IDLE.get(char_id)
		if hb != null:
			var ph := fmod(st.idle - C.FIGURE_IDLE_AFTER, hb.every)
			if ph < hb.len:
				Pose.idle_pose(T, hb.kind, ph / hb.len, ph, st.form)
	if st.emote == 1:
		T.shOut = [2.3 + sin(tt * 12.0) * 0.5, 2.3 - sin(tt * 12.0) * 0.5] # 춤: 양팔을 번갈아 위로 펌프
		T.elbow = [0.6, 0.6]
		T.thFwd = [0.2 * sin(tt * 12.0), -0.2 * sin(tt * 12.0)]
	elif st.emote == 0:
		T.shOut[0] = 2.7 # 손 흔들기
		T.elbow[0] = 0.5 + sin(st.emoteT * 12.0) * 0.5
	elif st.emote == 2:
		T.shFwd = [0.5, 0.5] # 웃기: 배를 잡고 들썩
		T.shOut = [0.1, 0.1]
		T.elbow = [1.7, 1.7]
		T.waistPitch = -0.25 + sin(st.emoteT * 22.0) * 0.18
		T.neckPitch = -0.3
	elif st.emote == 3:
		T.shFwd[1] = 1.4 # 도발: 왼팔을 앞으로 뻗어 손짓
		T.shOut[1] = 0.1
		T.elbow[1] = 0.6 + sin(st.emoteT * 10.0) * 0.6
		T.waistPitch = 0.1 + sin(st.emoteT * 8.0) * 0.12
	if st.punch > 0.0:
		# 밀치기: 오른팔을 앞으로 쭉, 몸을 살짝 비틂
		T.shFwd[0] = PI / 2 * st.punch
		T.shOut[0] = 0.1
		T.elbow[0] = 0.05
		T.waistRoll = 0.25 * st.punch
	if frozen:
		Motion.hit_pose(T, hit_.dx, hit_.dy, hit_.pow)
	# 따라가기: 관절마다 스프링 (히트스톱은 바로 그 자세)
	if frozen:
		for key in T:
			P[key] = T[key].duplicate() if T[key] is Array else T[key]
			V[key] = [0.0, 0.0] if T[key] is Array else 0.0
	else:
		var lim: float = C.FIGURE_LAG_ACC_MAX
		var f := clampf(st.accF, -lim, lim) * dt
		var sd := clampf(st.accS, -lim, lim) * dt
		for i in 2:
			V.shFwd[i] -= f * C.FIGURE_LAG_ARM
			V.shOut[i] += (-sd if i else sd) * C.FIGURE_LAG_ARM
		V.neckPitch -= f * C.FIGURE_LAG_NECK
		Motion.spring_pose(P, V, T, dt, C.FIGURE_SPRING_FLIP if st.flip >= 0.0 else 1.0)
	if st.punch > 0.0 and not frozen and actv == null:
		# 밀치기 팔은 늦게 따라오면 안 보임 (0.22초짜리) → 바로 그 자세
		for k in ["shFwd", "shOut", "elbow"]:
			P[k][0] = T[k][0]
			V[k][0] = 0.0
	# 공격 동작: 따라가기를 건너뛰고 바로 덮어씀
	var spin := 0.0
	var a = actv if (actv != null and (actv.phase == "broken" or (not frozen and (not st.stunned or Moves.MOVES[actv.move].get("stunOk", false))))) else null
	if a != null:
		var m: Dictionary = Moves.MOVES.get(a.move, Moves.MOVES.punch)
		match a.phase:
			"wind":
				Motion.overlay(P, T, m.get("W"), Motion.ease01(a.u * 1.4), V)
			"strike":
				Motion.overlay(P, T, m.get("W"), 1.0 - a.u, V)
				Motion.overlay(P, T, m.get("S"), Motion.ease01(a.u * 2.0), V)
			"rec":
				Motion.overlay(P, T, m.get("S"), 1.0 - Motion.ease01(a.u * 2.2 if a.air else a.u), V)
				if m.get("pull", false):
					Motion.overlay(P, T, {"shFwd": [null, 0.4], "elbow": [null, 2.0], "waistPitch": -0.3}, sin(PI * minf(1.0, a.u * 1.5)), V)
			"broken":
				if sw.get("broken_id") != a.id:
					sw.broken_id = a.id
					sw.vx -= C.FIGURE_HIT_KICK * 0.3
				Motion.overlay(P, T, Moves.BROKEN, 1.0 if a.u < 0.25 else 1.0 - Motion.ease01((a.u - 0.25) / 0.75), V)
		if m.has("spin") and (a.phase == "strike" or a.phase == "rec"):
			spin = m.spin * Motion.ease01(a.u * 0.2 if a.phase == "strike" else 0.2 + a.u * 0.8)
		if m.has("turn") and (a.phase == "strike" or a.phase == "rec"):
			spin = m.turn * (Motion.ease01(a.u) if a.phase == "strike" else 1.0 - Motion.ease01((a.u - 0.6) / 0.4))
	# 도발·승리 포즈 (figure.js POSES)
	if a == null and not frozen and not st.stunned:
		var who := "metal" if (char_id == "bard" and st.form == "metal") else char_id
		if Moves.POSES.has(who):
			if st.victory >= 0.0:
				Motion.pose_at(P, T, V, who, "victory", st.victory, INF)
			elif st.emote == C.EMOTE_CHAR:
				Motion.pose_at(P, T, V, who, "taunt", st.emoteT, C.EMOTE_MS / 1000.0)
	if st.whirl >= 0.0 and not frozen:
		# 광전사 R 분노 소용돌이: 도끼 든 팔을 쭉 뻗고 팽이처럼 (처음 0.25초에 빨라짐). 도끼 쪽으로 기울고 고개는 뒤로 젖혀짐
		var w: float = st.whirl
		var ramp := minf(1.0, w / 0.25)
		spin = -PI * 2.0 * C.BERSERK_SPIN_TURNS_PER_S * ((w * w) / 0.5 if w < 0.25 else w - 0.125)
		Motion.overlay(P, T, {"shOut": [1.55, 1.45], "shFwd": [0.35, 0.15], "elbow": [0.05, 0.35], "waistSide": -0.4, "waistPitch": -0.1, "neckPitch": -0.45, "thOut": [0.2, 0.3], "knee": [0.35, 0.2]}, ramp, V)
	if st.glide and not frozen:
		# 음유 천천히 낙하: 팔 벌리고 단풍 씨앗처럼 빙글빙글
		spin = fmod(tt * PI * 2.0 * C.BARD_GLIDE_TURNS_PER_S, PI * 2.0)
		Motion.overlay(P, T, {"shOut": [1.45, 1.45], "shFwd": [0.25, 0.25], "elbow": [0.15, 0.15], "thFwd": [0.25, 0.25], "knee": [0.4, 0.4], "neckPitch": -0.25}, 1.0, V)
	# 도는 동작이 끝나면 가장 가까운 한 바퀴 각으로
	if spin != 0.0:
		spin_s = spin
	else:
		var to := roundf(spin_s / (PI * 2)) * PI * 2
		spin_s += (to - spin_s) * (1.0 - exp(-C.FIGURE_SETTLE * dt))
		if absf(to - spin_s) < 1e-3:
			spin_s = 0.0
	# 땅에 있으면 더 뻗은 다리의 발이 바닥에 닿게 엉덩이를 내림
	var drop := 0.0
	var floating: bool = a != null and Moves.MOVES.get(a.move, {}).get("float", false) and a.phase != "wind"
	if not st.air and st.flip < 0.0 and not (st.tumble > 0.0) and not floating:
		var reach := 0.0
		for i in 2:
			reach = maxf(reach, (d.thigh * cos(P.thFwd[i]) + d.shin * cos(P.thFwd[i] - P.knee[i])) * cos(P.thOut[i]))
		drop = maxf(0.0, d.thigh + d.shin - reach)
	if drop_s == null or frozen:
		drop_s = drop
	else:
		drop_s += (drop - drop_s) * (1.0 - exp(-C.FIGURE_DROP_FOLLOW * dt))
	twist_k += ((1.0 if (a != null and a.phase != "broken") else 0.0) - twist_k) * (1.0 - exp(-C.FIGURE_HIP_TWIST_FOLLOW * dt))
	_costume_parts(st, a, dt, tt)
	_face(st, tt)
	set_meta("pose_ok", _pose_ok())


func _pose_ok() -> bool:
	for k in P:
		var v = P[k]
		if v is Array:
			for x in v:
				if not is_finite(x):
					return false
		elif not is_finite(v):
			return false
	return is_finite(sw.x) and is_finite(sw.y)


# 자세 → 관절 회전 (figure.js figureAnim 끝부분) + 몸 전체 기울임·공중제비·구르기 (render.js rig)
func _apply(_dt: float) -> void:
	if not get_meta("pose_ok", true):
		P = Motion.rest_pose(d)
		V = Motion.zero_pose(P)
		sw = {"x": 0.0, "y": 0.0, "vx": 0.0, "vy": 0.0}
	var lean := minf(1.0, hs / C.MOVE_SPEED) * C.ANIM_LEAN
	var flip_angle := 0.0
	if flip >= 0.0:
		var f := flip / C.FIGURE_FLIP_S
		flip_angle = PI * 2 * f * f * (3.0 - 2.0 * f)
	var dash: float = C.FIGURE_AIR_DASH.tilt * minf(1.0, (air_dash_t / C.FIGURE_AIR_DASH.s) * 4.0)
	dive_flip += ((C.FIGURE_DIVE_FLIP if diving else 0.0) - dive_flip) * (1.0 - exp(-14.0 * _dt))
	rig.rotation = Vector3(0, lean + flip_angle + dash + dive_flip, 0)
	if tumble_spin != 0.0:
		rig.basis = Basis(tumble_axis, tumble_spin) * rig.basis
	var drop: float = drop_s if drop_s != null else 0.0
	hips.position.z = d.foot + d.shin + d.thigh + P.hipsZ - drop
	var hip_twist: float = P.waistRoll * C.FIGURE_HIP_TWIST * twist_k
	hips.rotation = Vector3(0, 0, spin_s + hip_twist)
	waist.rotation = Vector3(-(P.waistSide + sw.y), P.waistPitch + sw.x, P.waistRoll - hip_twist)
	neck.rotation = Vector3(sw.y * 0.5, P.neckPitch - sw.x * 0.5, 0)
	# 머리 박음: 머리가 확 숙여지고 몸이 살짝 눌렸다 돌아옴 (압사 납작과 다르게 금방 펴짐)
	var parts := _n(refs.get("parts"))
	if parts != null:
		if parts_z0 == null:
			parts_z0 = parts.position.z
		var bonk := 1.0 - (Motion_.now_ms() / 1000.0 - bonk_at) / (C.HEAD_BONK_FX_MS / 1000.0)
		var kb := sin(PI * minf(1.0, (1.0 - bonk) * 3.0)) * bonk if bonk > 0.0 else 0.0
		neck.rotation.y += C.HEAD_BONK_NOD * kb
		parts.position.z = parts_z0 - C.HEAD_BONK_SQUASH * kb
	for i in 2:
		var side := 1.0 if i else -1.0 # 0 = 오른쪽(-y)
		shoulders[i].rotation = Vector3(side * P.shOut[i], -P.shFwd[i], -side * P.shTwist[i])
		elbows[i].rotation = Vector3(0, -P.elbow[i], 0)
		thighs[i].rotation = Vector3(side * P.thOut[i], -P.thFwd[i], 0)
		knees[i].rotation = Vector3(0, P.knee[i], 0)


# ---------- 옷·무기가 바꾸는 자세 (figure.js figureAnim 의 fig.axe·forms·cannon·gun 부분) ----------
func _costume_pose(T: Dictionary, st: Dictionary, actv, tt: float) -> void:
	if refs.has("axe") and not st.stunned and actv == null and st.emote < 0 and not st.air and not (st.dizzy > 0.0) and not (st.whirl >= 0.0):
		# 도끼를 어깨에 걸침: 오른팔꿈치를 접어 자루가 어깨 위로 넘어감
		T.shFwd[0] = 0.35
		T.shOut[0] = 0.55
		T.elbow[0] = 1.95
	if refs.has("formParts") and not st.stunned and actv == null and st.emote < 0 and (not st.air or st.amp) and not st.glide:
		# 바드: 악기를 가슴 앞에 들고 (왼손 목, 오른손 줄). 메탈은 대기 중 헤드뱅잉
		T.shFwd = [0.45, 0.75]
		T.shOut = [0.3, 0.05]
		T.elbow = [1.6, 1.45]
		if st.amp:
			# 앰프 연주: 다리 벌리고 버팀 + 미친 듯이 줄 긁기 + 크게 헤드뱅잉
			var bang := maxf(0.0, sin(tt * C.BARD_HEADBANG_HZ * 1.6 * PI * 2.0))
			T.neckPitch += bang * 0.8 - 0.2
			T.waistPitch += bang * 0.2 + 0.1
			T.elbow[0] += sin(tt * 30.0) * 0.35
			T.thOut = [0.35, 0.35]
			for i in 2:
				T.knee[i] += 0.35
				T.thFwd[i] += 0.2
		elif st.form == "metal" and not st.walking:
			var bang := maxf(0.0, sin(tt * C.BARD_HEADBANG_HZ * PI * 2.0))
			T.neckPitch += bang * 0.55 - 0.1
			T.waistPitch += bang * 0.12
			T.elbow[0] += sin(tt * C.BARD_HEADBANG_HZ * PI * 4.0) * 0.25 # 줄 긁기
	var hold = ext.info.cfg.get("hold") if ext != null else null
	if refs.has("cannon") and hold is Dictionary and not st.stunned and st.emote < 0:
		# 외부 몸 (cfg "hold" = 우리 관절 값): 모델 대포가 손에 붙어 있으니 어깨에 메는 대신 모델의 쉬는 자세 (두 손으로 앞에 듦) 로
		for k in hold:
			T[k] = (hold[k] as Array).duplicate()
	elif refs.has("cannon") and not st.stunned and st.emote < 0:
		# 대포를 어깨에 멘 자세: 오른손은 대포를 받치고, 왼손은 허리에 척 (걸으면 왼팔만 흔들림)
		T.shFwd[0] = 0.25
		T.shOut[0] = 1.75
		T.elbow[0] = 1.7
		if not st.walking:
			T.shFwd[1] = -0.35
			T.shOut[1] = 0.75
			T.elbow[1] = 2.0
	if refs.has("gun") and st.loaded and not st.stunned and not st.air and st.emote < 0:
		# 장전된 권총을 든 오른손: 팔꿈치를 굽혀 총을 앞으로 (걸을 땐 흔들림 반만)
		T.elbow[0] = 1.5
		T.shFwd[0] = 0.2 + T.shFwd[0] * 0.3 if st.walking else 0.25
		T.shOut[0] = 0.15


# 옷·무기 보이기·흔들림 (figure.js figureAnim 끝부분: 총·활·방패 손에, 천 자락, 뿔, 바드 폼, 남은 포탄)
func _costume_parts(st: Dictionary, a, dt: float, tt: float) -> void:
	var move: Dictionary = Moves.MOVES.get(a.move, {}) if a != null else {}
	var acting: bool = a != null and a.phase != "broken"
	if refs.has("gun") and refs.gun is Dictionary:
		var in_hand: bool = (acting and move.get("gun", false)) or st.loaded
		_vis(refs.gun.get("inHand"), in_hand)
		_vis(refs.gun.get("holster"), not in_hand)
		_vis(refs.gun.get("spark"), st.loaded and int(Motion_.now_ms() / 90.0) % 3 != 0)
	if refs.has("bow") and refs.bow is Dictionary:
		var bow_in: bool = acting and move.get("bow", false)
		_vis(refs.bow.get("inHand"), bow_in)
		_vis(refs.bow.get("back"), not bow_in)
	if refs.has("shields") and refs.shields is Dictionary:
		var front: bool = acting and move.get("shield", false)
		_vis(refs.shields.get("front"), front)
		_vis(refs.shields.get("back"), not front)
	if refs.has("balls") and refs.balls is Array:
		for i in refs.balls.size():
			_vis(refs.balls[i], i < st.ammo)
	if refs.has("formParts"):
		var f: String = "metal" if st.form == "metal" else "bard"
		if f != form:
			if form != "":
				form_at = Motion_.now_ms() / 1000.0
			form = f
			for k in refs.formParts:
				for r in refs.formParts[k]:
					_vis(r, k == f)
			var tm = refs.get("torsoMat", {}).get(f)
			if tm != null and torso is MeshInstance3D:
				(torso as MeshInstance3D).material_override = torso_mats.get(f, mats[int(tm)])
	# 천 자락: 빨리 움직이거나 날아가면 뒤로 날리고 살랑임. 멈추면 앞으로 한 번 넘어갔다 내려옴 (스프링)
	var flaps: Array = refs.get("flaps", [])
	if not flaps.is_empty() and dt > 0.0:
		var sp: float = 1.0 if st.stunned else (minf(1.0, st.hs / C.MOVE_SPEED) if (st.walking or st.air) else 0.0)
		var fw: float = C.FIGURE_FLAP_SPRING.w
		var steps := maxi(1, ceili(dt / C.FIGURE_SPRING_STEP))
		for j in steps:
			flap_s.v += (fw * fw * (sp - flap_s.x) - 2.0 * C.FIGURE_FLAP_SPRING.damp * fw * flap_s.v) * (dt / steps)
			flap_s.x += flap_s.v * (dt / steps)
		for i in flaps.size():
			var fl: Dictionary = flaps[i]
			var o := _n(fl.get("obj"))
			if o != null:
				o.rotation.y = float(fl.base) + flap_s.x * float(fl.lift) + sin(tt * 9.0 + i * 1.7) * float(fl.flutter) * (0.3 + maxf(0.0, flap_s.x))
	# 광전사 뿔: 마디마다 같은 각으로 위로 꺾여 매끈한 C 자
	if refs.has("horns") and refs.horns is Array:
		var bend: float = C.FIGURE_HORN_CURL / (C.FIGURE_HORN_SEGS - 1.0)
		for h in refs.horns:
			var segs: Array = h.get("segs", [])
			for k in segs.size():
				var sn := _n(segs[k])
				if sn != null:
					sn.rotation.x = float(h.side) * (0.15 if k == 0 else bend)


var _rage_eye = null # 분노 눈 흰자 재질에 지난번 넣은 색 (같으면 안 올림)


# 광전사 분노·어지러운 눈·별·바드 폼 튀기기 (figure.js figureAnim 끝부분, render.js 별)
func _face(st: Dictionary, tt: float) -> void:
	var rage = refs.get("rage")
	if rage is Dictionary:
		# 분노 (0~1): 눈썹이 안쪽 아래로 찌푸려지고, 흰자가 충혈, 0.35 넘으면 핏줄이 섬 (높으면 벌떡벌떡), 0.5 넘으면 빡침 표시
		var k := rage_k
		for b in rage.get("brows", []):
			var bn := _n(b.get("mesh"))
			if bn != null:
				bn.rotation.x = float(b.side) * (0.15 + 0.6 * k)
		if rage.get("eyeMat") is Dictionary:
			var em = mats[int(rage.eyeMat.mat)]
			var ec := Color(1.0, 1.0 - 0.55 * k, 1.0 - 0.6 * k)
			if em is StandardMaterial3D:
				(em as StandardMaterial3D).albedo_color = ec
			elif G3.is_basic(em) and ec != _rage_eye: # c8-fix F2: 눈 재질이 셰이더 재질 — 값이 바뀔 때만 올림 (W15: 같은 값이어도 재질을 다시 올림)
				_rage_eye = ec
				(em as ShaderMaterial).set_shader_parameter("albedo", ec)
		var beat := 1.0 + 0.25 * maxf(0.0, sin(tt * 9.0)) * k
		for v in rage.get("veins", []):
			var vn := _n(v)
			if vn != null:
				vn.visible = k > 0.35
				vn.scale = Vector3(beat, beat, 1.0)
		var an := _n(rage.get("anger"))
		if an != null:
			an.visible = k > 0.5
			an.scale = Vector3.ONE * (0.8 + 0.5 * maxf(0.0, sin(tt * 9.0)))
	# 어지러움: 눈동자가 흰자 안에서 빙글빙글 (두 눈이 반대로) + 머리 위 노란 별 셋
	var pupils = refs.get("pupils")
	if pupils is Array:
		var on := minf(1.0, st.dizzy * 2.0) if st.dizzy > 0.0 else 0.0
		var r: float = C.FIGURE_EYE * 0.45
		for i in pupils.size():
			var pn := _n(pupils[i])
			if pn != null:
				var ang := tt * 14.0 * (-1.0 if i else 1.0)
				pn.position = Vector3(C.FIGURE_EYE * 0.88 * (1.0 - on * 0.15), cos(ang) * r * on, sin(ang) * r * on)
	for i in stars.size():
		stars[i].visible = st.dizzy > 0.0
		if stars[i].visible:
			var ang := Motion_.now_ms() / 180.0 + i * PI * 2.0 / 3.0
			stars[i].position = Vector3(cos(ang) * 0.32, sin(ang) * 0.32, C.PLAYER_HEIGHT * C.FIGURE_SCALE + 0.15)
			stars[i].rotation = Vector3(0, 0, ang * 2.0)
	# 바드 폼 전환: 메탈은 모히칸이 머리에서 확 솟아오름 (넘쳤다 돌아옴), 음유시인은 모자가 툭 얹힘
	if refs.has("formParts"):
		var u := minf(1.0, (Motion_.now_ms() / 1000.0 - form_at) / (C.BARD_FORM_POP_MS / 1000.0))
		var pop := sin(u * PI * 0.5) * (1.0 + 0.35 * sin(u * PI)) if u < 1.0 else 1.0
		if form == "metal":
			var mh := _n(refs.get("mohawk"))
			if mh != null:
				mh.scale = Vector3(1, 1, maxf(0.01, pop))
		else:
			var parts_b: Array = refs.formParts.get("bard", [])
			if not parts_b.is_empty() and _n(parts_b[0]) != null:
				_n(parts_b[0]).position.z = (1.0 - pop) * 0.15


# 유령화·무적 반투명: 그리는 메시마다 투명 재질로 바꿔 끼움 (처음 한 번 만들어 둠)
func _apply_opacity() -> void:
	for dr in drawn:
		if dr.get("ext", false):
			continue # 외부 모델은 ext.fx 가
		var mi: MeshInstance3D = dr.mi
		if not dr.has("solid"):
			dr.solid = mi.material_override
		if opacity >= 1.0:
			if mi.material_override != dr.solid:
				mi.material_override = dr.solid
			continue
		if not dr.has("alpha"):
			var m: Dictionary = dr.m
			if m.kind == "basic" and G3.is_basic(dr.solid):
				# c8-fix F2: 눈 (빛 안 받는 셰이더 재질) 의 반투명 갈래 — 같은 색·같은 가까운 몸 깎기 값 (깎기를 꺼 둔 동안이면 원래 값), 제 빛 가진 몸 표시도 그대로
				var sb := dr.solid as ShaderMaterial
				var bc: Color = sb.get_shader_parameter("albedo")
				var ab: ShaderMaterial = G3.basic_material(bc, {"alpha": true, "vertex_color": sb.get_shader_parameter("use_vertex_color") == true})
				ab.set_shader_parameter("near_cut", _near_cut_of(sb))
				ab.set_shader_parameter("local_light", sb.get_shader_parameter("local_light"))
				G3.toon_hazard_light(ab, hz_light) # 이 몸의 다른 셰이더 재질과 같은 표시 (눈 셰이더는 안 씀 — set_hz_light 가 몸 아래 재질에 다 넣는 것과 같게)
				dr.alpha = ab
				dr.col = bc
			elif m.kind == "basic":
				var b := (dr.solid as StandardMaterial3D).duplicate() as StandardMaterial3D
				b.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				dr.alpha = b
			else:
				var vc: bool = dr.merged or dr.get("look", false) or cast # 정점 색 메시 (묶음·조각 몸 화풍 사본)
				var col := Color.WHITE if vc else _mat_color(m, skin_color)
				var opts := {"opacity": 0.5, "outline": false, "vertex_color": vc}
				if int(m.get("emissive", 0)) != 0:
					opts.emissive = int(m.emissive)
				if m.has("plaid"):
					_plaid_opts(opts, m.plaid)
				dr.alpha = G3.toon_material(col, opts)
				if cast:
					dr.alpha.set_shader_parameter("skin_multiply", true)
				if (baked and vc) or cast: # 구운 묶음·조각 몸 화풍 사본: 피부 정점은 흰색 + skin_tint (baked_batch.gd)
					dr.alpha.set_shader_parameter("skin_tint", (dr.solid as ShaderMaterial).get_shader_parameter("skin_tint"))
				if (batch is BakedBatch and batch.look) or look_mat != null: # c6-u1: 반투명 재질도 사본 메시와 같은 툰 단·림 (외곽선 없음)
					BakedBatch.Look.style(dr.alpha, false, char_id, look_mat == null) # 이 몸의 캐릭터 (c7-fix F10) · 조각 몸 (1인칭 팔, look_mat) 은 림 틴트 없이 (F7)
				var nc = _near_cut_of(dr.solid) if dr.solid is ShaderMaterial else null
				if nc != null: # 안 넣으면 겹쳐 선 무적 상대가 화면을 막으로 덮음
					dr.alpha.set_shader_parameter("near_cut", nc)
				G3.toon_hazard_light(dr.alpha, hz_light)
				dr.col = col
		var am: Material = dr.alpha
		if am is StandardMaterial3D:
			var c: Color = (am as StandardMaterial3D).albedo_color
			(am as StandardMaterial3D).albedo_color = Color(c.r, c.g, c.b, opacity)
		elif am is ShaderMaterial:
			var c2: Color = dr.col
			(am as ShaderMaterial).set_shader_parameter("albedo", Color(c2.r, c2.g, c2.b, opacity))
		mi.material_override = GhostDepth.wrap_in(dr) # W35: 깊이 선 먼저 (안쪽 삼각형이 앞과 섞이지 않게)


# 위험 빛 받기 (W3): 전역 위험 빛이 자기 SubViewport 장면에도 걸려서 그 몸만 끔. 지금 붙은 재질·바드 폼 몸통·반투명 재질 다 (나중에 만드는 반투명도 따름)
func set_hz_light(on: bool) -> void:
	hz_light = on
	G3.hazard_light_under(self, on)
	for m in torso_mats.values():
		G3.toon_hazard_light(m, on)
	for dr in drawn:
		for k in ["solid", "alpha"]:
			if dr.has(k):
				G3.toon_hazard_light(dr[k], on)


# G5 효과 노드: group "fx" 노드 (fx/fx.gd, World 의 Fx 아래) 의 effects (fx/effects.gd) — Fx 바로 아래만 찾으면 fx.gd 라 못 찾아 늘 0 이던 것
static func fx_effects(f):
	return f.effects if f != null and f.get("effects") != null and f.effects.has_method("squash_amount") else null


# G5 효과 값 (fx/effects.gd squash_amount·punch_amount). 효과 노드를 한 번 찾아 둠, 없으면 0
func _fx_amount(fn: String) -> float:
	if fx_node == null or not is_instance_valid(fx_node):
		fx_node = null
		if is_inside_tree():
			fx_node = fx_effects(get_tree().get_first_node_in_group("fx"))
	if fx_node == null or not _has_id():
		return 0.0
	return float(fx_node.call(fn, pid))


# 광전사 소용돌이 경과 초 (render.js whirlTime: 스냅샷 berserker.spinLeft·spinMs), 아니면 -1
func _whirl_time(p: Dictionary) -> float:
	var bz = p.get("berserker")
	if not (bz is Dictionary) or not (float(bz.get("spinLeft", 0.0)) > 0.0) or not p.get("alive", true):
		whirl_t0 = null
		return -1.0
	var now := Motion_.now_ms() / 1000.0
	if whirl_t0 == null:
		whirl_t0 = now - (float(bz.get("spinMs", 0.0)) - float(bz.spinLeft)) / 1000.0
	return minf(now - whirl_t0, float(bz.get("spinMs", 0.0)) / 1000.0)


# 묶은 몸 뼈 자세 = 지금 조각 자리 (매 프레임 _apply 뒤에 바로 — 초상처럼 pose 뒤 곧바로 한 번 그리는 곳도 맞게)
# 움직이는 뼈만 (G3 batch.gd sync 와 같은 셈 — 부모 조각 기준 자리, 안 보이면 크기 거의 0)
# (사슬은 만들 때 미리 모아 둠 — 다른 스크립트 속성·함수를 매 뼈 부르면 느림)
# 같은 부모 사슬은 한 번만 곱함: 사슬 노드마다 (위 노드부터) 노드 → 사슬 끝 곱을 한 번 (숨은 노드는 그 아래에 크기 bone_hide),
# 묶음 곱 gp = 그 묶음 사슬 첫 노드의 곱 → 뼈 = gp × 조각. 예전 (조각부터 하나씩 곱함) 과 곱하는 순서가 같아 결과가 같음 (묶는 방식만 다름).
# 뼈마다 엔진 호출은 set_bone_pose 한 번 (자리·돌림·크기로 나누는 건 엔진이)
func _sync_bones() -> void:
	if bone_skel == null:
		return
	var sk := bone_skel
	var hb := Transform3D(Basis().scaled(Vector3.ONE * bone_hide), Vector3.ZERO)
	var hide_scale := Vector3.ONE * bone_hide
	var lx := bone_link_xf
	for i in bone_links.size():
		var n := bone_links[i]
		var a := n.transform
		if not n.visible:
			a = a * hb
		var up := bone_link_up[i]
		lx[i] = lx[up] * a if up >= 0 else a
	for g: Dictionary in bone_groups:
		var li: int = g.link
		var gp: Transform3D = lx[li] if li >= 0 else Transform3D() # 묶음 P (멤버 P = 자세 표와 이름이 겹치지 않게)
		var bones: PackedInt32Array = g.bones
		var pieces: Array[Node3D] = g.pieces
		for k in bones.size():
			var p := pieces[k]
			var xf := gp * p.transform
			if not p.visible:
				xf.basis = Basis(xf.basis.get_rotation_quaternion()).scaled(hide_scale)
			sk.set_bone_pose(bones[k], xf)


# ---------- 래그돌 (JS render.js ragdollCapture·RAGDOLL_CHARS, 물리는 chars/ragdoll.gd) ----------
# 켜는 몸: RAGDOLL_CHARS 캐릭터, 살아 있고 필드에 있음 (마스터 아님), 보이는 몸 (1인칭 내 몸은 World 가 숨김), 판 화면 (메인 뷰포트) 의 몸 —
# 초상·큰 캐릭터 몸은 자기 SubViewport 라 끔 (봇 id 가 음수라 id 로는 못 가림). rag_test: 테스트가 트리 밖 몸을 켬
func _ragdoll(p: Dictionary):
	var main_view: bool = rag_test or (is_inside_tree() and get_viewport() == get_tree().root)
	var on: bool = K.RAGDOLL and merged_count > 0 and char_id in C.RAGDOLL_CHARS and p.get("alive", true) == true \
		and not p.get("master", false) and main_view and _shown()
	rag_why = "" if on or not Prof.on else "끔: RAGDOLL %s 합침 %d id %d 캐릭터 %s 살아 %s 마스터 %s 판 화면 %s 보임 %s" % [K.RAGDOLL, merged_count, pid, char_id, p.get("alive"), p.get("master"), main_view, _shown()]
	var rw = Ragdoll.of(self) if on else Ragdoll._inst
	if rw == null or not is_instance_valid(rw):
		if on:
			rag_why = "래그돌 세계 없음"
		return null
	if not on:
		rw.remove(self)
		return null
	if not rw.has(self):
		rw.create(self)
		if not rw.has(self):
			rag_why = "만들기 실패"
	return rw


static func _prof(name: String, t0: int) -> int:
	if not (Prof.on or Prof.hitch):
		return 0
	Prof.add(name, t0)
	return Prof.now()


# 부모 쪽 (몸 노드 위) 이 다 보이는가
func _parent_shown() -> bool:
	var n: Node = get_parent()
	while n is Node3D:
		if not (n as Node3D).visible:
			return false
		n = n.get_parent()
	return true


# 보이는가 (부모 Node3D 까지 visible — 트리 밖에서도)
func _shown() -> bool:
	var n: Node = self
	while n is Node3D:
		if not (n as Node3D).visible:
			return false
		n = n.get_parent()
	return true


func _ragdoll_capture(rw, p: Dictionary, st: Dictionary, pos: Vector3, _dt: float) -> void:
	var now := Motion_.now_ms() / 1000.0
	var limp: bool = p.get("stunned", false) == true
	if rag_was_stunned and not limp:
		rag_stun_end = now
	rag_was_stunned = limp
	var fell: bool = pos.z < C.RAGDOLL_FALL_Z
	if rag_was_falling and not fell:
		rag_fall_end = now
	rag_was_falling = fell
	var h = st.get("hit")
	var hi = null # 맞은 방향 (게임, 단위) — 서버가 준 방향, 없으면 몸 뒤쪽
	if h != null:
		var yaw: float = p.get("yaw", 0.0)
		var hd := Vector2(-cos(yaw), -sin(yaw))
		if hit != null and hit.get("dir") is Vector2 and (hit.dir as Vector2).length() > 1e-6:
			hd = (hit.dir as Vector2).normalized()
		hi = {"id": h.id, "x": hd.x, "y": hd.y, "pow": h["pow"]}
	var act = st.get("act")
	var phase = act.phase if act != null else ("pose" if int(p.get("emote", -1)) >= 0 or vic_t >= 0.0 else null)
	rw.capture(self, {"key": _cast_key() if cast else null, "stunned": limp, "sinceStun": now - rag_stun_end if rag_stun_end >= 0.0 else INF, "hitAge": h.age if h != null else null,
		"falling": fell, "sinceFall": now - rag_fall_end if rag_fall_end >= 0.0 else INF, "act": phase}, hi, _dt)


func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE or what == NOTIFICATION_PREDELETE:
		var rw = Ragdoll._inst
		if rw != null and is_instance_valid(rw) and rw.has(self):
			rw.remove(self)


# ---------- 몸 색 효과 (render.js 의 bodyMat·mats 색 부분, B4 가 넘김) ----------
# 피부만: 경직 하얗게 깜빡 (70ms) · 발광 경직 0x664400 / 조종권 0x005566 / 점프 강화 0x1a5a1a / 닌자 강화 깜빡 EMPOWER_GLOW.
# 몸 전체 (옷 포함): 스킬·필살기 빛 · 지상 F 준비 하얗게 · 탱크 아머 금속 번쩍 (버틴 순간 하양)
func _fx_event(ty: String, e: Dictionary) -> void:
	var now := Motion_.now_ms() * 1.0
	match ty:
		"skill", "ult", "ultRefund":
			var ult := ty != "skill"
			glow_until = now + (C.ULT_AURA_MS if ult else C.SKILL_GLOW_MS)
			glow_color = _hex(C.ULT_AURA_COLOR if ult else C.SKILL_AURA_COLOR)
		"skillWindup":
			windup_until = now + float(e.get("ms", C.SKILL_WINDUP_MS))
		"charge":
			armor_until = now + C.TANK_CHARGE_MS + 120.0
		"slamWarn":
			armor_until = now + float(e.get("ms", 0.0)) + 150.0
		"slam", "armorBreak":
			armor_until = -1e9
		"armor":
			armor_hit_at = now


static func _hex(v) -> Color:
	return Color.hex((int(v) << 8) | 0xff)


# 지금 프레임 색: [피부 색, 피부 발광, 나머지 발광]
func fx_colors(p: Dictionary, now: float) -> Array:
	if cast: # 인쇄 만화: 평소엔 색을 안 건드리고, 맞은 순간만 온몸이 하얀 한 칸
		var on := now - hit_flash_at >= 0.0 and now - hit_flash_at < CK.HIT_WHITE_MS
		var c := Color(1, 1, 1) if on else Color(0, 0, 0)
		return [skin_color, c, c]
	var stunned: bool = p.get("stunned", false) == true
	var skin := Color.WHITE if stunned and int(now / 70.0) % 2 == 0 else skin_color
	var se := Color(0, 0, 0)
	if stunned:
		se = _hex(0x664400)
	elif p.get("hasControl", false) == true:
		se = _hex(0x005566)
	if float(p.get("jumpLeft", 0.0)) > 0.0 and not stunned:
		se = _hex(0x1a5a1a)
	var emp := float(p.get("empower", 0.0))
	if emp > 0.0 and int(now / (70.0 if emp < 1500.0 else 160.0)) % 2 == 1:
		se = _hex(C.EMPOWER_GLOW)
	var oe := Color(0, 0, 0)
	if now < glow_until:
		oe = glow_color
		se = glow_color
	var hf := now - hit_flash_at
	if hf >= 0.0 and hf < hit_flash_ms:
		var k := 1.0 - hf / hit_flash_ms
		oe = oe.lerp(hit_flash_color, k * k)
		se = se.lerp(hit_flash_color, k * k)
	var wu := windup_until - now
	if wu > 0.0:
		var v := 0.55 + 0.45 * clampf(1.0 - wu / C.SKILL_WINDUP_MS, 0.0, 1.0)
		oe = Color(v, v, v)
		se = oe
	if now < armor_until:
		var c := Color.WHITE if now - armor_hit_at < 90.0 else _hex(C.ARMOR_SHINE) * (0.5 + 0.5 * absf(sin(now / 70.0)))
		oe = Color(c.r, c.g, c.b)
		se = oe
	return [skin, se, oe]


# 재질에 넣기: 묶은 몸 = 묶음 재질 하나 (emissive = 나머지, skin_tint·skin_emissive = 피부 정점만 — G3 툰이 받음, 정점 표시는 조각 meta tf_skin),
# 따로 그리는 조각은 제 재질 (피부 재질은 색·발광 둘 다)
func _fx_colors(p: Dictionary) -> void:
	var f := fx_colors(p, Motion_.now_ms() * 1.0)
	var skin: Color = f[0]
	if ext != null:
		ext.fx(f, opacity)
	for dr in drawn:
		if dr.get("ext", false):
			continue
		var m = (dr.mi as MeshInstance3D).material_override
		if not (m is ShaderMaterial) or dr.m.get("kind") == "basic":
			continue # 빛 안 받는 조각 (눈) 은 번쩍 없이 그대로 (c8-fix F2: 셰이더 재질이 됐어도 예전처럼 건너뜀)
		if int(dr.m.get("emissive", 0)) != 0:
			continue # 제 발광이 있는 조각은 그대로
		if cast and dr.get("fx_first", false) != first_flash:
			dr.fx_first = first_flash
			(m as ShaderMaterial).set_shader_parameter("flash_edge", CK.HIT_WHITE_FIRST if first_flash else Vector2.ZERO)
		# 값·재질이 지난번과 같으면 건너뜀 (W15: set_shader_parameter 는 같은 값이어도 재질을 다시 올림 — 몸마다 프레임마다 2~3번)
		if dr.get("fx_m") == m and dr.get("fx_v") == f:
			continue
		dr.fx_m = m
		dr.fx_v = f
		var sm := m as ShaderMaterial
		var look_piece: bool = dr.get("look", false) or (cast and not dr.merged) # 조각 몸 화풍 사본 (_look_pieces): 묶음 재질처럼 skin_tint·skin_emissive
		var is_skin: bool = not dr.merged and not look_piece and dr.m.get("skin", false)
		sm.set_shader_parameter("emissive", f[1] if is_skin else f[2])
		if is_skin:
			sm.set_shader_parameter("albedo", Color(skin.r, skin.g, skin.b, 1.0))
		elif look_piece or cast or dr.mi == (batch.mi if batch != null else null):
			sm.set_shader_parameter("skin_emissive", f[1])
			sm.set_shader_parameter("skin_tint", Color(skin.r, skin.g, skin.b, 1.0 if skin != skin_color or baked or cast else 0.0)) # 구운 묶음은 피부 정점이 흰색 — 늘 몸 색을 칠함


# ---------- 몸 복제 (B4: 순간 베기 잔상·사냥꾼의 눈) ----------
# 지금 자세 그대로 굳은 복사본 (보이는 메시는 다 material 로). 돌려받은 노드를 원하는 곳에 add_child 하고 global_transform = 몸의 global_transform
func snapshot(material: Material) -> Node3D:
	var holder := Node3D.new()
	var f := frame.duplicate() as Node3D
	holder.add_child(f)
	if not Opts.args().has("--ghost-all-lods"):
		prune_extras(frame, f)
	var tinted := []
	for mi in f.find_children("*", "MeshInstance3D", true, false):
		var g := mi as MeshInstance3D
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if g.layers != 0:
			g.material_override = material
			tinted.append(g)
	holder.set_meta("tinted", tinted) # W42 snapshot_fill 이 재질만 다시 입힐 메시
	return holder


# 복제 (duplicate) 는 장면 모델을 처음 모양대로 다시 지어 살아 있는 몸이 떼어 둔 다른 LOD 메시 (lod0 1.8만 삼각형 · vm · lod1~3) 까지 도로 달아 놓음 —
# 잔상이 LOD 5겹을 겹쳐 그리고 (삼각형 4만+, 투명도도 겹침), 풀로 들고 있으면 스킨 버퍼가 몸마다 +1MB 남. 원본에 없는 메시는 지움 (W42, 끄기 --ghost-all-lods = 예전 겹친 모습)
static func prune_extras(src: Node, dst: Node) -> int:
	var matched := {}
	var stack := [[src, dst]]
	while not stack.is_empty():
		var pr: Array = stack.pop_back()
		var a: Node = pr[0]
		var b: Node = pr[1]
		matched[b.get_instance_id()] = true
		for c in a.get_children(true):
			var d: Node = b.get_node_or_null(NodePath(str(c.name).replace("@", "_")))
			if d != null:
				stack.append([c, d])
	var extra := []
	var walk := [dst]
	while not walk.is_empty():
		var n: Node = walk.pop_back()
		for c in n.get_children(true):
			if not matched.has(c.get_instance_id()) and c is MeshInstance3D:
				extra.append(c)
			else:
				walk.append(c)
	for e in extra:
		e.get_parent().remove_child(e)
		e.free()
	return extra.size()


# W42 잔상 풀: snapshot 으로 만든 복제본 (holder) 을 다시 씀 — 노드·메시를 새로 안 만들고 지금 자세 (노드 변환·보임·뼈 자세) 만 베끼고 재질만 갈아 끼움.
# 구조가 안 맞으면 (몸이 다시 지어짐 등) false — 부른 쪽이 holder 를 버리고 snapshot 으로 새로 만듦
func snapshot_fill(holder: Node3D, material: Material) -> bool:
	if holder.get_child_count() != 1 or not holder.has_meta("tinted"):
		return false
	if not copy_pose(frame, holder.get_child(0)):
		return false
	for g in holder.get_meta("tinted"):
		(g as MeshInstance3D).material_override = material
	return true


# src 의 자세를 snapshot 복제본 dst 에 베낌. 복제 (duplicate) 는 장면에서 만든 모델을 처음 모양대로 다시 지어 (떼어 둔 LOD 메시도 도로 달림, 안 쓰는 노드는 그대로 둠),
# 그래서 자식은 인덱스가 아니라 이름 (내부 노드의 '@' 는 복제에서 '_') 으로 찾음. src 쪽 노드를 dst 에서 못 찾으면 false
static func copy_pose(src: Node, dst: Node) -> bool:
	var stack := [[src, dst]]
	while not stack.is_empty():
		var pr: Array = stack.pop_back()
		var a: Node = pr[0]
		var b: Node = pr[1]
		if a is Node3D:
			if not (b is Node3D):
				return false
			(b as Node3D).transform = (a as Node3D).transform
			(b as Node3D).visible = (a as Node3D).visible
			if a is Skeleton3D:
				var sa := a as Skeleton3D
				var sb := b as Skeleton3D
				var bc := sa.get_bone_count()
				if sb == null or bc != sb.get_bone_count():
					return false
				for i in bc:
					sb.set_bone_pose(i, sa.get_bone_pose(i))
		for c in a.get_children(true):
			var d: Node = b.get_node_or_null(NodePath(str(c.name).replace("@", "_")))
			if d == null:
				if c is PhysicalBoneSimulator3D or c is PhysicalBone3D or not (c is Node3D):
					continue # 래그돌 물리 뼈·도우미는 복제본에 없어도 됨 (그리지 않는 노드)
				return false
			stack.append([c, d])
	return true


# 살아 움직이는 몸 위에 한 겹 더 (GeometryInstance3D.material_overlay — 묶은 몸도 같은 뼈로). null 이면 끔
func set_overlay(material: Material) -> void:
	for dr in drawn:
		(dr.mi as MeshInstance3D).material_overlay = material


func _vis(r, on: bool) -> void:
	var n := _n(r)
	if n != null:
		n.visible = on


# 허수아비 (render.js animate 의 figure 없는 몸): 밀리면 앞으로 기울고 (ANIM_LEAN), 경직 중 빨리 날아가면 구름 → 멈추면 바로 섬. 맞으면 찌그러짐
func _dummy_pose(p: Dictionary, now_ms: float) -> void:
	var dt := 0.0 if last_ms == null else clampf((now_ms - last_ms) / 1000.0, 0.0, 0.1)
	var view = _autoload("View")
	if view != null:
		dt *= float(view.time_scale)
	last_ms = now_ms
	var pos := _view_pos(p)
	if prev_pos != null and dt > 0.0:
		var pp: Vector3 = prev_pos
		var v := Vector2(pos.x - pp.x, pos.y - pp.y).length() / maxf(dt, 1e-3)
		hs += (v - hs) * (1.0 - exp(-C.ANIM_SMOOTH * dt))
	prev_pos = pos
	if p.get("stunned", false) == true and hs > C.ANIM_TUMBLE_MIN_SPEED:
		dummy_spin -= dt * C.ANIM_TUMBLE_SPEED
	else:
		dummy_spin += (roundf(dummy_spin / TAU) * TAU - dummy_spin) * (1.0 - exp(-C.ANIM_SMOOTH * dt))
	if rig != null:
		rig.rotation = Vector3(0, minf(1.0, hs / C.MOVE_SPEED) * C.ANIM_LEAN + dummy_spin, 0)
	_sync_bones()
	_fx_colors(p) # 몸 색 효과도 (사냥꾼 표식 번쩍 glow_until 등 — render.js 는 허수아비도 mats 발광)
	var sq := _fx_amount("squash_amount")
	scale = Vector3(1.0 + 0.28 * sq, 1.0 - 0.32 * sq, 1.0 + 0.28 * sq)


# 화면 (보간) 자리: Store.view_pos, 그 사람이 없으면 (0 벡터 — 초상·테스트) 스냅샷 자리 그대로
func _view_pos(p: Dictionary) -> Vector3:
	var store = _store()
	var vp: Vector3 = store.view_pos(pid) if store != null else Vector3.ZERO
	if vp == Vector3.ZERO:
		vp = Vector3(float(p.get("x", 0.0)), float(p.get("y", 0.0)), float(p.get("z", 0.0)))
	return vp


# pid 가 정해졌나 (봇 id 는 음수라 pid ≥ 0 으로는 못 봄)
func _has_id() -> bool:
	return posed or pid != -1


# ---------- 서버 이벤트 (main.js handleEvent → renderer 의 몸 부분) ----------
func on_event(e: Dictionary) -> void:
	if not _has_id() or dummy:
		return
	var now := Motion_.now_ms() / 1000.0
	var who = e.get("who")
	var mine: bool = who != null and int(who) == pid
	var target = e.get("target")
	var hit_me: bool = target != null and int(target) == pid
	var ty: String = str(e.get("type", ""))
	if cast and not e.get("others_late", false) and others_hit(e, pid):
		var late := e.duplicate()
		late.others_late = true
		_others.append({"at": Motion_.now_ms() + float(FXC.OTHERS_MS), "e": late})
		return
	if mine:
		_fx_event(ty, e)
	if cast:
		_cast_event(ty, e, mine, hit_me, now)
	match ty:
		"star": # 닌자 표창 한 발 (1인칭 왼손 표창이 잠깐 빔)
			if mine:
				star_at = Motion_.now_ms()
		"shellFire": # 대포 반동 (1인칭 대포가 화면 쪽으로 툭)
			if mine:
				cannon_kick_at = Motion_.now_ms()
		"attack":
			if mine:
				_attack_start(e, now)
		"swing":
			if mine:
				if act != null and act.has("press") and act.get("local", false): # 기억해 둔 기술의 준비가 먼저 — 이 판정은 앞 평타 것
					pass
				elif act != null and act.struck == null and act.broken == null:
					act.struck = now
				else:
					act = _new_act("punch", now, 0.0, now, 0.3)
		"interrupt":
			if mine:
				_basic_stop(now)
				if e.get("kind") == "skill":
					windup_until = -1e9 # 준비 중 끊김: 하얀 번쩍도 바로 끔 (main.js windupUntil.delete)
				if act == null:
					act = _new_act("punch", now, 0.0, null, 0.3)
				seq += 1
				act.id = seq
				act.broken = now
				if e.get("kind") == "ult" and refs.has("pupils"):
					dizzy = C.BERSERK_DIZZY_S * 0.5 # 끊긴 소용돌이: 잠깐 어지러움
		"combo":
			if hit_me and e.get("finish", false):
				finish_at = now
		"counter":
			if hit_me:
				counter_at = now
		"armor":
			if mine:
				armor_react_at = now
		"armorBreak":
			if mine:
				armor_break_react_at = now
		"hit":
			if hit_me and e.get("ok", false):
				# 닌자 표창: 판정은 즉시지만 맞는 몸짓은 표창이 닿을 때 (main.js handleEvent STAR_FLY_MS — fx.gd·audio.gd 와 같은 때)
				if star_wait(e) and is_inside_tree():
					var late := e.duplicate()
					late.late = true
					get_tree().create_timer(C.STAR_FLY_MS / 1000.0).timeout.connect(on_event.bind(late))
					return
				var heavy: bool = e.get("crit", false) or e.get("kind") == "blast" or e.get("kind") == "bigbomb"
				_hit_react(_dir_from(e.get("by")), heavy, e.get("crit", false), str(e.get("kind", "")), now)
				hit_flash(SM.hit_tier(e))
		"hook":
			if hit_me:
				var dv = _dir_from(who)
				_hit_react(-dv if dv != null else null, false, false, "", now)
				_skill_move("hookDragged", 0.0, now)
			elif mine and not cast and e.get("block") != null and target == null:
				_skill_move("hookZip", 0.0, now)
		"airJump":
			if mine:
				flip = 0.0
		"headBonk":
			if mine:
				bonk_at = now
		"dive":
			if mine:
				diving = true
				if act != null and act.move == "기타 꽂기" and act.broken == null:
					act.hold = true
					if act.struck == null:
						act.struck = now
				else:
					act = _new_act("기타 꽂기", now, 0.0, now, 0.4, true)
					act.hold = true
		"diveEnd":
			if mine:
				diving = false
				if act != null and act.get("hold", false):
					act.hold = false
					act.struck = now - C.FIGURE_STRIKE_S # 바로 회복으로
		# death crush: 납작 몸은 world/marks.gd crush_flat 하나만 (render.js crushFlat 곡선 그대로 — 여기서도 만들면 둘이 겹쳐 그려짐)
		"spinEnd":
			if mine and refs.has("pupils"):
				dizzy = C.BERSERK_DIZZY_S
		"form":
			if mine:
				_skill_move("bardRiff" if e.get("form") == "metal" else "bardHeal", 0.0, now)
		_:
			if mine and SKILL_START.has(ty):
				var s: Array = SKILL_START[ty]
				_skill_move(s[0], float(e.get("ms", 0.0)) if s[1] else 0.0, now)
			elif mine and SKILL_STRIKE.has(ty):
				var s: Array = SKILL_STRIKE[ty]
				if act != null and act.move == s[0] and act.broken == null:
					if act.struck == null:
						act.struck = now
				elif not s[1]:
					_skill_move(s[0], 0.0, now)


# 남끼리 맞은 것: 별·글자 (fx/fx.gd) 와 화면 보간처럼 FXC.OTHERS_MS 늦게 (pose 가 꺼내 다시 부름)
var _others := [] # 기다리는 [{at 시각 (ms), e}]


# 이 몸 (id) 이 낀 타격인데 나 (이 화면의 사람) 는 안 낀 것인가
static func others_hit(e: Dictionary, id: int) -> bool:
	if not str(e.get("type", "")) in ["hit", "launch"]:
		return false
	var in_it := [e.get("who"), e.get("target"), e.get("by")].filter(func(v): return v != null).map(func(v): return int(v))
	var store = _store()
	return id in in_it and store != null and store.my_id != null and not int(store.my_id) in in_it


# 때린 사람 → 나 방향 (게임, 단위). 모르면 null
func _dir_from(by):
	if by == null:
		return null
	var store = _store()
	if store == null:
		return null
	var me: Dictionary = store.player(pid)
	var a: Dictionary = store.player(int(by))
	if me.is_empty() or a.is_empty():
		return null
	var v := Vector2(float(me.x) - float(a.x), float(me.y) - float(a.y))
	return v.normalized() if v.length() > 0.0 else Vector2(1, 0)


func _new_act(move: String, now: float, windup: float, struck, rec: float, air := false) -> Dictionary:
	seq += 1
	if cast: # 타격 자세를 83ms 붙듦 (그만큼 회복에서 뺌), 동작을 시작할 때의 자세에서 이어짐
		cfrom = cq.duplicate()
		return {"id": seq, "move": move, "t0": now, "windup": windup, "struck": struck, "rec": maxf(0.08, rec - (CK.STRIKE_HOLD_S - C.FIGURE_STRIKE_S)), "broken": null, "air": air, "lf": -1.0, "ss": CK.STRIKE_HOLD_S + float(CM.move(char_id, move).hold)}
	return {"id": seq, "move": move, "t0": now, "windup": windup, "struck": struck, "rec": rec, "broken": null, "air": air, "lf": K.lead_frac(char_id, move), "ss": K.strike_s(char_id, move)}


# ---- 누른 프레임의 준비 자세 (F1): 내 평타는 서버 attack 을 안 기다리고 바로 시작. 늦게 온 attack 은 확인만 (_attack_start), 안 오면 FXC.LOCAL_ATTACK_MS 뒤 풀림 (_act_for)
# 준비·후딜 중에 눌렀으면 서버처럼 기억했다가 후딜이 끝나는 프레임에 시작 (basic_step)
func press_attack(p: Dictionary) -> void:
	if not C.BASIC_ATTACKS.has(char_id) or not _can_attack(p):
		return
	var now := Motion_.now_ms() / 1000.0
	if now < basic.ready or (act != null and act.struck == null and act.broken == null):
		basic.queued = true
	else:
		_local_attack(p, now)


static func _can_attack(p: Dictionary) -> bool:
	return bool(p.get("alive", false)) and not p.get("stunned", false) and not p.get("controlling", false)


# 내 F·R 도 누른 프레임에 준비 자세부터 (B2). kind "skill" / "ult". 쿨이 남았거나 게이지가 모자라거나 다른 기술 중이면 아무것도 안 함.
# 평타 준비 중·빗나간 후딜 중이면 서버 (Cast) 처럼 기억했다가 맞힌 순간 또는 후딜이 끝날 때
func press_skill(p: Dictionary, kind: String) -> void:
	if not cast or not CK.PRESS.has(char_id) or not _can_skill(p, kind):
		return
	var now := Motion_.now_ms() / 1000.0
	if act != null and act.broken == null and act.move in _skill_moves(): # 다른 기술 중 (따라감까지 갔으면 새로 냄)
		if act.struck == null or act.get("auto", false) or now < act.struck + act.ss:
			return
	elif act != null and act.struck == null and act.broken == null or now < basic.ready and not basic.get("landed", false):
		basic.queued = false
		basic.cast = kind
		return
	_press_start(p, kind, now)


func _press_start(p: Dictionary, kind: String, now: float) -> void:
	basic.cast = ""
	basic.queued = false
	var air: bool = get_meta("air", false)
	var move: String = CK.PRESS[char_id][2 if kind == "ult" else (1 if air else 0)]
	act = _new_act(move, now, CK.PRESS_WIND_S, null, CM.move(char_id, move).rec, air)
	act.local = true
	act.press = kind


static func _can_skill(p: Dictionary, kind: String) -> bool:
	if not _can_attack(p) or p.get("swing") != null or p.get("heldBy") != null:
		return false
	return float(p.get("ult", 0.0)) >= float(p.get("ultMax", 100.0)) if kind == "ult" else float(p.get("skillCd", 0.0)) <= 0.0


func _skill_moves() -> Array:
	return CK.PRESS.get(char_id, []) + ["hookOver", "hookZip", "hookKick", "hookFling"]


# 프레임마다: 미리 누른 평타·기술
func basic_step(p: Dictionary) -> void:
	if str(basic.get("cast", "")) != "":
		var at := Motion_.now_ms() / 1000.0
		if not _can_skill(p, basic.cast):
			basic.cast = ""
		elif not (act != null and act.struck == null and act.broken == null) and (at >= basic.ready or basic.get("landed", false)):
			_press_start(p, basic.cast, at)
	if not basic.queued:
		return
	var now := Motion_.now_ms() / 1000.0
	if not _can_attack(p):
		basic.queued = false
	elif now >= basic.ready:
		_local_attack(p, now)


func _basic_stop(now: float) -> void:
	basic.queued = false
	basic.cast = ""
	basic.ready = now


func _local_attack(p: Dictionary, now: float) -> void:
	basic.queued = false
	var air: bool = get_meta("air", false)
	var list: Array = C.BASIC_ATTACKS[char_id].air if air else C.BASIC_ATTACKS[char_id].chain
	var last: int = basic.air_n if air else basic.n
	var n := last + 1 if last > 0 and last < list.size() and now < basic.until else 1
	var name := str(list[n - 1].name)
	var windup := float(list[n - 1].windup)
	if char_id == "ninja" and float(p.get("empower", 0.0)) > 0.0 and (air or n <= 3): # 닌자 강화: 표창
		name = "표창"
		windup = float(C.NINJA_STAR.windup)
	if loaded and list[n - 1].has("loaded"): # 갈고리 장전: 셋째 타가 '뻥'
		name = str(list[n - 1].loaded.name)
		windup = float(list[n - 1].loaded.windup)
	act = null
	_attack_start({"char": char_id, "n": n, "air": air, "name": name, "windup": windup}, now)
	act.local = true


# attack 이벤트: 준비 시작. 동작 이름은 평타 표의 name (갈고리 주먹만 'hook:주먹'), 회복 시간은 평타 표의 rec (render.js attackStart)
func _attack_start(e: Dictionary, now: float) -> void:
	var ch := str(e.get("char", ""))
	var air: bool = e.get("air", false)
	var def = null
	var set_ = C.BASIC_ATTACKS.get(ch)
	var n := int(e.get("n", 1))
	if set_ != null:
		var list: Array = set_.air if air else set_.chain
		if n >= 1 and n <= list.size():
			def = list[n - 1]
	var nm := str(e.get("name", ""))
	var move := "punch"
	if ch == "hook" and nm == "주먹":
		move = "hook:주먹"
	elif air and nm == "표창":
		move = "공중 표창"
	elif Moves.MOVES.has(nm):
		move = nm
	var w = e.get("windup", 0.0)
	var windup: float = float(w) / 1000.0 if (w != null and float(w) >= 0.0) else 0.0
	var rec := 0.3
	if def != null and def.get("rec") != null and float(def.rec) >= 0.0:
		rec = float(def.rec) / 1000.0
	var t0 := now
	if act != null and act.get("local", false) and act.struck == null and act.broken == null: # 누른 프레임에 이미 시작함: 시각은 그대로 두고 확인만
		t0 = act.t0
		if act.move == move and act.air == air:
			act.windup = windup
			act.local = false
		else:
			act = _new_act(move, t0, windup, null, rec, air)
		act.late = now - t0
	else:
		act = _new_act(move, now, windup, null, rec, air)
	var size: int = (set_.air if air else set_.chain).size() if set_ != null else 0
	basic.landed = false
	basic.ready = t0 + windup + rec
	basic.until = t0 + windup + C.BASIC_CHAIN_WINDOW_MS / 1000.0
	basic["air_n" if air else "n"] = n if n < size else 0


func _skill_move(move: String, windup_ms: float, now: float) -> void:
	basic.queued = false
	var rec: float = Moves.MOVES.get(move, {}).get("rec", 0.4)
	if cast and CM.has_move(char_id, move):
		var m := CM.move(char_id, move)
		rec = m.rec
		var wind: float = m.wind if windup_ms <= 0.0 else windup_ms / 1000.0
		if act != null and act.move == move and act.broken == null and (act.struck == null or act.get("auto", false)): # 누른 프레임이나 예고에 이미 준비를 시작함
			act.local = false
			if windup_ms > 0.0:
				act.windup = now - act.t0 + wind
				act.late = 0.0
			else:
				act.struck = maxf(now, act.t0 + wind)
				act.auto = true
			return
		act = _new_act(move, now, wind, null if windup_ms > 0.0 else now + wind, rec)
		act.auto = windup_ms <= 0.0 and wind > 0.0
		return
	act = _new_act(move, now, windup_ms / 1000.0, null if windup_ms > 0.0 else now, rec)


# 맞은 순간 (render.js hitReact). dir = 밀린 방향 (게임 Vector2, 없으면 null)
func _hit_react(dir, heavy: bool, crit: bool, kind: String, now: float) -> void:
	# 탱크 아머 (render.js hitReact): 버틴 타는 얼굴만 찡그리는 정도 (멈칫 없음), 깨진 타는 크게 (멈칫 ×1.5), 같은 틱에 armor·armorBreak 가 hit 보다 먼저 옴
	var armor := armor_reaction(now - armor_react_at, now - armor_break_react_at)
	if not armor.is_empty():
		seq += 1
		hit = {"id": seq, "t0": now, "stop": armor.stop, "dir": dir, "pow": armor.pow}
		if armor.breaks and act != null and act.broken == null:
			act = null
		return
	var finish := now - finish_at < 0.2
	var counter := now - counter_at < 0.2
	var base: float = C.FIGURE_HIT_FINISH if finish else (C.FIGURE_HIT_HEAVY if (heavy or crit or kind in HEAVY_HITS) else 1.0)
	var power := minf(3.0, base * (C.FIGURE_HIT_COUNTER if counter else 1.0))
	var stop := C.HITSTOP_MS * (C.CRIT_HITSTOP_MULT if crit else 1.0) / 1000.0
	if cast:
		stop = CK.STOP_MS["single" if heavy or crit or kind != "" else "light"] * (1.5 if crit else 1.0) / 1000.0
	seq += 1
	hit = {"id": seq, "t0": now, "stop": stop, "dir": dir, "pow": power}
	_basic_stop(now)
	if act != null and act.broken == null:
		act = null


# W35 아머 맞음 반응 (순수): age_s = 버팀·깨짐 이벤트 뒤 초. 200ms 안이면 {pow, stop, breaks}, 아니면 {}
static func armor_reaction(held_age: float, break_age: float) -> Dictionary:
	if held_age < 0.2:
		return {"pow": C.FIGURE_HIT_ARMOR, "stop": 0.0, "breaks": false}
	if break_age < 0.2:
		return {"pow": C.FIGURE_HIT_ARMOR_BREAK, "stop": C.HITSTOP_MS * 1.5 / 1000.0, "breaks": true}
	return {}


# 표창 맞음은 표창이 닿을 때까지 기다림 (fx.gd·audio.gd 와 같은 규칙, late = 다시 부른 것)
static func star_wait(e: Dictionary) -> bool:
	return e.get("star", false) and not e.get("late", false)


# ---- c10-fix F1 몸 옅게 (world/cam_rig.gd 가 부름: 관전 따라가기에서 대상을 가리는 남의 몸 — 순수 계산 world/spec_cam.gd) ----
# keep = 디더로 남길 화소 비율 (1 = 예전 그대로). 이 몸이 지금 그리는 셰이더 재질 (툰·눈·외부 모델 부품·소품, 반투명이면 안쪽 재질) 의 near_keep 에 넣음:
# 가까운 몸 깎기 (near_cut) 와 같은 화소 난수에 상한만 얹어 (toon_common) 어느 화소도 예전보다 더 덮지 않음. 알파 섞기가 아니라 화소 버리기 → 해 그림자·깊이는 그대로.
# 외곽선은 이 몸만의 사본에 같은 값 (몸들이 나눠 쓰는 사본을 바꾸면 남의 몸 선도 빠짐) — _ol_pass 가 옅은 동안 그 사본을 돌려줌.
# 옅은 동안 새로 끼워지는 재질 (유령화·무적 반투명, 바드 폼 몸통) 은 pose 끝에서 다시 훑음. 1 로 되돌리면 넣은 값을 지우고 (셰이더 기본 1) 사본도 버림
var _thin := 1.0
var _thin_mats := {} # 재질 id → near_keep 을 넣은 재질
var _thin_ol := {} # 원래 외곽선 (나눠 쓰는 사본) id → 이 몸만의 사본
var _thin_mis: Array = [] # 이 몸 아래 메시 노드 (옅게 시작할 때 한 번 모음)
var _thin_ext = null # 모을 때의 외부 모델 (나중에 붙으면 다시 모음)
var _thin_drawn := -1 # 모을 때의 그리는 메시 수 (drawn — 옅은 동안 풍선·왕관·카드 소품이 새로 붙으면 다시 모음)


func set_see_thru(keep: float) -> void:
	keep = clampf(keep, 0.0, 1.0)
	if keep == _thin:
		return
	var edge := _thin >= 1.0 or keep >= 1.0 # 옅게 시작·끝: 외곽선 사본을 갈아 끼움
	_thin = keep
	if keep < 1.0:
		_thin_sweep()
		for m in _thin_mats.values():
			(m as ShaderMaterial).set_shader_parameter("near_keep", keep)
		for o in _thin_ol.values():
			(o as ShaderMaterial).set_shader_parameter("near_keep", keep)
	else:
		for m in _thin_mats.values():
			(m as ShaderMaterial).set_shader_parameter("near_keep", null) # 넣은 값을 지움 = 셰이더 기본 (1)
		_thin_mats.clear()
		_thin_mis.clear()
		_thin_ext = null
	if edge and _ol_built:
		for e in _ol:
			if (e[0] as Material).next_pass != null:
				(e[0] as Material).next_pass = _ol_pass(e)
	if keep >= 1.0:
		_thin_ol.clear()


func see_thru() -> float:
	return _thin


# 지금 자세의 몸을 공 셋으로 (골반·가슴·머리) [[자리 (고도 좌표), 반지름]] — 카메라가 화면을 얼마나 덮는지 어림 (world/cam_math.gd veil_cover). 트리 밖이거나 새 몸이 아니면 빈 목록
func veil_balls() -> Array:
	if not cast or hips == null or neck == null or not is_inside_tree():
		return []
	var S: Dictionary = CK.SHAPE[char_id]
	var a := hips.global_position
	var b := neck.global_position
	var k := float(S.scale) * scale.y
	var r := maxf(float(S.shoulderY), float(S.chestR)) * k * float(CamMath.VEIL.body[0])
	var up := (b - a).normalized() if a.distance_to(b) > 0.01 else Vector3.UP
	return [[a, r], [a.lerp(b, 0.6), r], [b + up * float(S.headZ) * k, float(S.headW) * k * float(CamMath.VEIL.body[1])]]


func _thin_sweep() -> void:
	if _thin_mis.is_empty() or _thin_ext != ext or _thin_drawn != drawn.size():
		_thin_mis = find_children("*", "MeshInstance3D", true, false)
		_thin_ext = ext
		_thin_drawn = drawn.size()
	for mi in _thin_mis:
		if not is_instance_valid(mi):
			continue
		var m := GhostDepth.inner((mi as MeshInstance3D).material_override) as ShaderMaterial
		if m == null or _thin_mats.has(m.get_instance_id()):
			continue
		_thin_mats[m.get_instance_id()] = m
		m.set_shader_parameter("near_keep", _thin)


# 옅은 동안 붙일 외곽선: 원래 사본 (o) 을 베낀 이 몸만의 것 (o 마다 하나 — 같은 o 면 같은 사본)
func _thin_pass(o: Material) -> Material:
	var id := o.get_instance_id()
	if not _thin_ol.has(id):
		var d := o.duplicate() as ShaderMaterial
		d.set_shader_parameter("near_keep", _thin)
		_thin_ol[id] = d
	return _thin_ol[id]


# W18 맞은 몸 번쩍: 단계별 ms (0 = 없음), 치명은 금빛 섞음. 스킬 빛·준비·아머 번쩍보다 앞 (짧음)
func hit_flash(tier: String) -> void:
	var ms := float(FXC.tier(tier).body)
	if ms <= 0.0:
		return
	hit_flash_at = Motion_.now_ms() * 1.0
	hit_flash_ms = ms
	hit_flash_color = _hex(FXC.HIT_BODY_COLOR).lerp(_hex(FXC.HIT_FLASH_COLOR.crit), 0.5 if tier == "crit" else 0.0)


# figureAnim 에 넘길 맞은 것 (몸 기준 밀린 방향). 오래되면 버림
func _hit_for(p: Dictionary, _now_ms: float):
	if hit == null:
		return null
	var now := Motion_.now_ms() / 1000.0
	var age: float = now - hit.t0
	if age > 2.0:
		hit = null
		return null
	var dx := -1.0
	var dy := 0.0
	if hit.dir != null:
		var yaw: float = p.get("yaw", 0.0)
		dx = cos(yaw) * hit.dir.x + sin(yaw) * hit.dir.y
		dy = -sin(yaw) * hit.dir.x + cos(yaw) * hit.dir.y
	return {"id": hit.id, "age": age, "stop": hit.stop, "dx": dx, "dy": dy, "pow": hit.pow}


# figureAnim 에 넘길 지금 공격 단계 (render.js actFor). 끝났으면 지움
func _act_for(_now_ms: float):
	if act == null:
		return null
	var now := Motion_.now_ms() / 1000.0
	if act.rec <= 0.0 or now - act.t0 > C.FIGURE_ACT_MAX_S or not (Moves.MOVES.has(act.move) or cast and CM.has_move(char_id, act.move)):
		act = null
		return null
	if act.broken != null:
		var ub: float = (now - act.broken) / C.FIGURE_BROKEN_S
		if ub >= 1.0:
			act = null
			return null
		return {"id": act.id, "move": act.move, "phase": "broken", "u": ub, "air": act.air}
	if act.get("auto", false) and now >= act.struck:
		act.auto = false
	if act.struck == null or act.get("auto", false): # auto = 때가 정해진 타격 (서버 예고가 없는 기술): 그때까지 준비
		var age: float = now - act.t0
		if act.get("local", false) and age > FXC.LOCAL_ATTACK_MS / 1000.0: # 서버가 안 받은 공격
			if not act.has("press"):
				_basic_stop(now)
			act = null
			return null
		if act.struck == null and age > act.windup + C.FIGURE_SWING_WAIT_S + float(act.get("late", 0.0)):
			act = null
			return null
		return {"id": act.id, "move": act.move, "phase": "wind", "u": minf(1.0, age / act.windup) if act.windup > 0.0 else 1.0, "air": act.air, "ws": act.windup, "lf": act.get("lf", -1.0)}
	if act.get("hold", false):
		return {"id": act.id, "move": act.move, "phase": "strike", "u": 1.0, "air": act.air, "ws": act.windup, "lf": act.get("lf", -1.0)} # 기타 꽂기: 떨어지는 동안 타격 자세 그대로
	var s: float = now - act.struck
	var ss: float = act.get("ss", C.FIGURE_STRIKE_S)
	if s < ss:
		return {"id": act.id, "move": act.move, "phase": "strike", "age": s, "u": s / ss, "air": act.air, "ws": act.windup, "lf": act.get("lf", -1.0)}
	var r: float = (s - ss) / act.rec
	if r >= 1.0:
		act = null
		return null
	return {"id": act.id, "move": act.move, "phase": "rec", "u": r, "air": act.air, "ws": act.windup, "lf": act.get("lf", -1.0)}


# ==================== B1 새 몸 (닌자·탱크): 자세 칸 (cast_moves.gd) → 관절. 공격·이벤트 시각은 위 act·hit 를 같이 씀 ====================
var cn := {} # 관절·얼굴 부품 노드 (이름 → 노드 / [오른쪽, 왼쪽])
var cq := PackedFloat32Array() # 지금 자세 (CM.N 칸)
var cv := PackedFloat32Array() # 칸 속도 (스프링)
var cfrom := PackedFloat32Array() # 지금 동작을 시작할 때의 자세
var cph := 0.0 # 걸음 위상 (0~1, 오른발이 닿는 때 0) — 실제로 간 거리만큼 나아감
var cpos = null # 지난 화면 자리 (걸음 거리 재기)
var cwalk := 0.0 # 걷기 발로 섞인 정도
var ct := 0.0
var cdrop := 0.0 # 디딘 발에 맞춰 골반을 내린 양
var chold := 0.0 # 멈칫 남은 초 (hold — 때린 쪽·맞은 쪽 둘만)
var chold_hit := false # 맞은 쪽이면 떨림
var cfly = null # 날아가기 {t, kind, dir (게임 Vector2), mode "fly"/"butt"/"face", land_t, turn}
var cflat := -1.0 # 벽에 납작 시각 (초, 음수 = 아님)
var cflat_dir := Vector2(1, 0)
var cface := "" # face() 로 정한 표정 (빈 글자 = 스스로)
var cface_now := "idle"
var ceye := {}
var cground := true
var cspeed := 0.0
var cflap := {"x": 0.0, "v": 0.0, "z": 0.0, "vz": 0.0}
var cstun_t := 0.0
var cemote := -1 # 지금 이모트 (1인칭 손)
var _sil := false
var _sil_mat: ShaderMaterial = null
var _echo = null # 메아리 주먹의 먹 그림자 몸


# 새 몸 재질: 정점 색 × 플레이어 색 (UV2.x = 1 인 정점만), 먹선은 처음부터 사람 굵기
static func cast_material(color: Color) -> ShaderMaterial:
	var m := G3.toon_material(Color.WHITE, {"vertex_color": true, "ink": PR.INK_PX.person})
	m.set_shader_parameter("near_cut", G3K.NEAR_CUT) # 눈앞을 지나는 남의 몸은 그 화소만 빠짐 (먹선 사본 G3.far_outline 과 같은 값). 제 빛을 가진 몸 (초상·1인칭 팔) 은 셰이더가 뺌
	m.set_shader_parameter("skin_multiply", true)
	m.set_shader_parameter("skin_tint", Color(color.r, color.g, color.b, 1.0))
	return m


func _cast_ready() -> void:
	for k in ["upm", "form", "thm", "shm", "handm", "footm", "eyes", "pupils", "lids", "shut"]:
		cn[k] = [_n(refs[k][0]), _n(refs[k][1])]
	cn.mouth = _n(refs.mouth)
	cn.ch = char_id
	for k in ["weapon", "cup", "cap", "stache", "patch", "smirk", "headm"]:
		cn[k] = _n(refs.get(k))
		if cn[k] != null:
			cpart[k] = {"rest": cn[k].transform, "x": 0.0, "v": 0.0}
	cn.parts = _n(refs.parts)
	cn.masked = false
	cn.sc = hips.get_parent()
	cn.shield = _n(refs.get("shield"))
	cn.eye_at = [cn.eyes[0].position, cn.eyes[1].position]
	cn.flaps = []
	for f in refs.flaps:
		cn.flaps.append(_n(f.obj))
	_hat_ready()
	cq = CM.base(char_id).duplicate()
	cv.resize(CM.N)
	cfrom = cq.duplicate()
	Face.apply(cn, "idle", 1.0, 0.0, ceye)
	_cast_flaps(0.0)
	_cast_apply(0.0)


# 멈칫: 이 몸의 동작을 ms 만큼 멈춤 (이미 더 오래 멈춰 있으면 그대로)
func hold(ms: float) -> void:
	chold = maxf(chold, ms / 1000.0)


# 표정을 정함 ("idle","glare","hit","fly","scared","win"). 빈 글자면 스스로 고름
func face(name: String) -> void:
	cface = name if Face.EXPR.has(name) else ""


# 먹 실루엣 (메뉴 뒤 두 사람·메아리 그림자)
func silhouette(on: bool) -> void:
	_sil = on
	if _sil_mat == null:
		_sil_mat = G3.basic_material(PR.INK)
	_cover(_sil_mat if on else null)


# 몸 전체를 한 재질로 덮음 (null = 원래 색으로)
func _cover(mat) -> void:
	for dr in drawn:
		var mi := dr.mi as MeshInstance3D
		mi.material_overlay = null
		if mat != null:
			if not dr.has("color_mat"):
				dr.color_mat = mi.material_override
			mi.material_override = mat
			dr.solid = mat
		elif dr.has("color_mat"):
			mi.material_override = dr.color_mat
			dr.solid = dr.color_mat
			dr.erase("color_mat")


# 죽은 뒤에도 남는 몸: "mud" 시멘트에 굳은 회색 동상 · "train" 전철 앞유리에 붙은 큰대자 · "" 원래대로. 자리·두께는 world/bodies.gd
static var _stone_mat: ShaderMaterial
var cstill := ""


func still(kind: String) -> void:
	if not cast or kind == cstill:
		return
	cstill = kind
	_cover(null)
	act = null
	cfly = null
	cflat = -1.0
	cq = CM.base(char_id).duplicate()
	for i in CM.N:
		cv[i] = 0.0
	last_ms = null
	prev_pos = null
	if kind == "":
		return
	set_balloons(0)
	if kind == "mud":
		Launch.stuck(char_id, cq)
	else:
		Launch.splat(char_id, cq)
	cast_pose(cq, "scared" if kind == "mud" else "fly")
	if kind == "mud":
		if _stone_mat == null:
			_stone_mat = G3.toon_material(CK.STONE.gray)
		_cover(_stone_mat)


func _cast_event(ty: String, e: Dictionary, mine: bool, hit_me: bool, now: float) -> void:
	match ty:
		"hit":
			if hit_me and e.get("ok", false) and e.get("by") != null and _store() != null: # 바꿔치기 가면 = 나를 때린 사람 색
				var by: Dictionary = _store().player(int(e.by))
				if not by.is_empty():
					card_mask(Color.hex((int(C.PLAYER_PALETTE[int(by.get("color", 0)) % C.PLAYER_PALETTE.size()]) << 8) | 0xff))
			if e.get("ok", false) and e.get("by") != null and int(e.by) == pid:
				basic.landed = true
				if e.get("kind") == "zip": # 매달려 날아가 발차기
					act = null
					_skill_move("hookKick", 0.0, now)
			if e.get("ok", false) and e.get("by") != null and int(e.by) == pid and not e.get("star", false):
				hold(CK.STOP_MS.single if e.get("crit", false) else CK.STOP_MS.light) # 때린 쪽도 같이 멈칫 (타격 자세 그대로)
				chold_hit = false
		"launch":
			if mine:
				var dir := Vector2(float(e.get("dx", 1.0)), float(e.get("dy", 0.0)))
				var store = _store()
				var dmg := float(store.player(pid).get("damage", 0.0)) if store != null else 0.0
				_cast_launch(dir, float(e.get("damage", dmg)))
			elif e.get("by") != null and int(e.by) == pid:
				hold(CK.STOP_MS.launch)
				chold_hit = false
		"echo":
			if mine:
				_cast_echo(e)
		"skillWindup":
			if mine and CK.PRESS.has(char_id):
				_skill_move(CK.PRESS[char_id][0], float(e.get("ms", C.SKILL_WINDUP_MS)), now)
		"castDrop", "ultFail": # 서버가 안 받은 기술: 준비 자세를 바로 풂
			if mine:
				basic.cast = ""
				if act != null and act.get("local", false) and act.has("press"):
					act = null
		"empower":
			if mine and char_id == "ninja":
				_skill_move("ninjaSeal", 0.0, now)
		"facade":
			if mine and char_id == "builder":
				_skill_move("builderHouse", 0.0, now)
		"hookOver":
			if mine:
				act = null
				_skill_move("hookOver", 0.0, now)
			elif hit_me and cfly == null:
				var to = _dir_from(e.get("who"))
				_cast_launch(-to if to != null else Vector2(1, 0), float(_store().player(pid).get("damage", 0.0)))
		"hookZip":
			if mine:
				act = null
				_skill_move("hookZip", 0.0, now)
				act.hold = true
				var ms := float(e.get("ms", 0.0))
				act.zip = now + ms / 1000.0
				act.up = str(e.get("k", "")) != "who"
				var at = e.get("to")
				if at is Array and cpos != null and Vector2(float(at[0]) - cpos.x, float(at[1]) - cpos.y).length() > 0.3:
					act.face = atan2(float(at[1]) - cpos.y, float(at[0]) - cpos.x)
		"hookSwing":
			if mine:
				_skill_move("hookSwing", 0.0, now)
		"hookSwingEnd":
			if mine:
				act = null
				if e.get("ok", false):
					for i in [36, 37, 38]: # 던지는 쪽 (보는 쪽) 으로 홱
						cq[i] = 0.0
					_skill_move("hookFling", 0.0, now)
				else:
					act = _new_act("hookSwing", now, 0.0, now, 0.3)
					act.broken = now


func _cast_launch(dir: Vector2, damage: float) -> void:
	seq += 1
	cfly = {"t": 0.0, "kind": Launch.kind_of(damage), "dir": dir.normalized() if dir.length() > 1e-3 else Vector2(1, 0), "mode": "fly", "land_t": 0.0, "turn": 1.0 if seq % 2 == 0 else -1.0}
	cflat = -1.0
	hold(CK.STOP_MS.launch)
	chold_hit = true
	act = null


# 메아리 주먹: 그 자리에 먹 그림자가 한 박자 늦게 같은 주먹
func _echo_body() -> Node3D:
	var b = load("res://chars/body.gd").new()
	b.build(char_id, skin_color)
	b.silhouette(true)
	b._sil_mat.set_shader_parameter("near_cut", CK.ECHO_CUT) # 이 그림자만 (메뉴·카드의 실루엣은 저마다 자기 재질이라 그대로)
	return b


func _cast_echo(e: Dictionary) -> void:
	if not is_inside_tree() or get_parent() == null or get_parent().get_parent() == null:
		return
	if _echo == null or not is_instance_valid(_echo):
		_echo = _echo_body()
		get_parent().get_parent().add_child(_echo)
		tree_exiting.connect(func(): if is_instance_valid(_echo): _echo.queue_free(), CONNECT_ONE_SHOT)
	var b = _echo
	var Co := preload("res://core/coords.gd")
	b.position = Co.gpos(Vector3(float(e.x), float(e.y), float(e.z)))
	b.rotation = Vector3(0, Co.rot_y(float(e.yaw)), 0)
	var set_ = C.BASIC_ATTACKS.get(char_id)
	var list: Array = set_.air if e.get("air", false) else set_.chain
	var nm := str(list[clampi(int(e.get("n", 1)) - 1, 0, list.size() - 1)].name)
	b.visible = true
	var tw: Tween = b.create_tween()
	tw.tween_method(func(t: float): b.cast_show(nm, t), 0.0, CK.ECHO_S, CK.ECHO_S)
	tw.tween_callback(func(): b.visible = false)


# 동작 하나를 그 자리에서 보임 (메아리·견본): t 초 (준비 0.07초 → 타격 → 회복)
func cast_show(move: String, t: float, windup := 0.07) -> void:
	var a := {"move": move, "phase": "wind", "u": t / windup}
	if t >= windup:
		a = {"move": move, "phase": "strike", "u": 0.0, "age": t - windup}
	if t >= windup + CK.STRIKE_HOLD_S:
		a = {"move": move, "phase": "rec", "u": minf(1.0, (t - windup - CK.STRIKE_HOLD_S) / 0.25)}
	cq = CM.base(char_id).duplicate()
	CM.act_pose(char_id, a, CM.base(char_id), cq)
	_cast_apply(0.0)
	_sync_bones()


# 가슴 가운데 (이 노드 좌표, 고도) — 1인칭 카메라 기준점
func cast_chest() -> Vector3:
	var t: Transform3D = waist.transform
	var n: Node3D = waist.get_parent()
	while n != self and n != null:
		t = n.transform * t
		n = n.get_parent() as Node3D
	return t * Vector3(0, 0, d.shoulderZ)


func emote_now() -> int:
	return cemote


# 자세 하나를 그대로 (견본·테스트): q = 칸 배열
func cast_pose(q: PackedFloat32Array, expr := "") -> void:
	cq = q
	if expr != "":
		ceye.clear()
		cn.masked = clv.has("swap")
		Face.apply(cn, expr, 1.0, 10.0, ceye)
		cface_now = expr
	_cast_flaps(0.0)
	_cast_apply(0.0)
	_sync_bones()


# 래그돌이 이 몸의 열쇠 자세를 따르는 정도: 나는 중·평소 1 (물리 쉼), 땅에 떨어진 동안만 물리가 섞여 출렁
func _cast_key() -> float:
	return CK.RAG_GROUND_SNAP if cfly != null and cfly.mode != "fly" else 1.0


# 카드 (스냅샷 모양 그대로 [[id, 단, 남은 횟수], …]). 같으면 아무것도 안 함. 몸 변화는 배율, 소품은 조각을 뼈에 달아 한 메시로 묶음.
# 남은 횟수만 바뀌면 (맞는 순간·떨어지는 순간) 새로 안 짓고 보이는 조각만 바꿈
func set_cards(cards: Array) -> void:
	if not cast or cards == ccards:
		return
	ccards = cards.duplicate(true)
	clv = Props.levels(cards)
	var key := ""
	for id in clv:
		key += "%s%d%s " % [id, clv[id][0], clv[id][1] >= 0]
	if key == ccard_key:
		_card_show()
		return
	ccard_key = key
	cshape = Props.shape(clv)
	chand = [cshape.fist, 1.0]
	cshield = cshape.shield
	_card_build()
	_hat_show()


# 허리에 달린 풍선 수 (스냅샷 bal): 세 개를 미리 만들어 두고 (첫 pose) 보이는 것만 바꿈
func set_balloons(n: int) -> void:
	if not cast:
		return
	if cbals.is_empty():
		_balloon_build()
	if n == cbal:
		return
	cbal = n
	_balloon_show()


# 바꿔치기 가면의 색 (나를 때린 사람)
func card_mask(c: Color) -> void:
	cmask = c
	for n in cprops:
		((n.node as MeshInstance3D).material_override as ShaderMaterial).set_shader_parameter("skin_tint", Color(c.r, c.g, c.b, 1.0))
	if cprop_batch != null:
		(cprop_batch.mi.material_override as ShaderMaterial).set_shader_parameter("skin_tint", Color(c.r, c.g, c.b, 1.0))


var _card_mat: Material = null # 카드 소품의 재질

func _card_build() -> void:
	for n in cparts:
		n.node.free()
	cparts.clear()
	if cprop_batch != null:
		drawn = drawn.filter(func(dr): return dr.mi != cprop_batch.mi)
		cprop_batch.free()
		cprop_batch = null
	var list: Array = Props.parts(char_id, clv)
	if not list.is_empty():
		var mat := cast_material(cmask)
		_ol_add(mat, _card_mat)
		_card_mat = mat
		cparts = _hang(list, mat)
		if batch != null: # 안 묶는 몸 (1인칭) 은 조각 그대로
			cprop_batch = _prop_batch("G3Props", "", mat, cparts)
			drawn.append(_prop_dr(cprop_batch))
			if _sil:
				silhouette(true)
	_card_show()


# 조각을 뼈에 닮: list = card_props.gd 의 [{at, kit 또는 mesh, tag, p, left}]
func _hang(list: Array, mat: Material) -> Array:
	var o := []
	for e in list:
		var mi := MeshInstance3D.new()
		mi.mesh = e.mesh if e.has("mesh") else e.kit.mesh()
		mi.material_override = mat
		mi.set_meta("tf_cast", true)
		mi.set_meta("tf_prop", true)
		mi.position = e.p
		(_n(refs.card[e.at]) as Node3D).add_child(mi)
		o.append({"node": mi, "tag": e.tag, "at": e.p, "left": e.left})
	return o


func _prop_batch(title: String, key: String, mat: Material, list: Array):
	var o = G3.BATCH.new()
	o.name = title
	o.cache_key = key
	frame.add_child(o)
	o.build(frame, mat, list.map(func(e): return e.node))
	return o


func _prop_dr(b) -> Dictionary:
	var dr: Dictionary = (drawn[0] as Dictionary).duplicate() if not drawn.is_empty() else {}
	dr.mi = b.mi
	dr.mat = b.mi.material_override
	dr.solid = dr.mat
	dr.erase("alpha")
	dr.prop = true
	return dr


# 남은 횟수에 맞는 조각만 보임. cprops = 지금 보이는 소품 (카드 + 풍선)
func _card_show() -> void:
	cprops = []
	for e in cparts:
		var l: Array = e.left
		var on: bool = l.is_empty() or clv[e.tag][1] >= l[0] and clv[e.tag][1] <= l[1]
		(e.node as Node3D).visible = on
		if on:
			cprops.append(e)
	if cprop_batch != null:
		cprop_batch.sync()
	cprops += cbals.slice(0, cbal)


# 풍선 셋: 메시는 모든 몸이 나눠 쓰고 (색이 정점에 있음) 몸마다 노드·뼈·재질만. 숨겨 둠
static var _balloon_meshes := []

func _balloon_build() -> void:
	if _balloon_meshes.is_empty():
		_balloon_meshes = Props.balloons(BALLOONS).map(func(e): return {"at": e.at, "mesh": e.kit.mesh(), "tag": e.tag, "p": e.p, "left": []})
	var mat := cast_material(cmask)
	_ol_add(mat)
	cbals = _hang(_balloon_meshes, mat)
	if batch != null:
		cbal_batch = _prop_batch("G3Balloons", "cast/balloons", mat, cbals)
		cbal_batch.ready.connect(func(): cbal_batch.set_process(cbal > 0), CONNECT_ONE_SHOT) # _process 가 있으면 고도가 ready 때 켬
		cbal_batch.mi.visible = false
		cbal_dr = _prop_dr(cbal_batch)
	_balloon_show()


func _balloon_show() -> void:
	for i in cbals.size():
		cbals[i].node.visible = i < cbal
	if cbal_batch != null:
		var on := cbal > 0
		cbal_batch.sync()
		cbal_batch.set_process(on)
		if on != cbal_batch.mi.visible:
			cbal_batch.mi.visible = on
			if on:
				drawn.append(cbal_dr)
				if _sil:
					silhouette(true)
			else:
				drawn = drawn.filter(func(dr): return dr.mi != cbal_batch.mi)
	_card_show()


# 소품 흔들림: 추·냄비·풍선은 몸이 움직인 만큼 늦게 따라오고, 용수철은 디디면 납작
func _card_motion(dt: float) -> void:
	if cprops.is_empty():
		return
	cwob.v += (90.0 * (cflap.x - cwob.x) - 5.0 * cwob.v) * minf(dt, 0.03)
	cwob.x += cwob.v * minf(dt, 0.03)
	var sw: float = clampf(cwob.v * 0.05, -0.6, 0.6)
	var walk_k := cwalk if cground else 0.0
	for e in cprops:
		var n: Node3D = e.node
		match e.tag:
			"weight": n.rotation = Vector3(sin(cph * TAU) * 0.5 * walk_k, 0.25 * cwob.x + sw, 0)
			"pot": n.rotation = Vector3(sin(cph * TAU * 2.0) * 0.05 * walk_k, -0.06 * cwob.x + sw * 0.25, 0)
			"butt": n.scale = Vector3.ONE * (1.0 + 0.05 * sin(ct * 5.0) + 0.05 * sin(cph * TAU * 2.0) * walk_k)
			"duck": n.rotation = Vector3(sin(cph * TAU) * 0.12 * walk_k, sw * 0.3, 0)
			"leaf": n.rotation = Vector3(0.05 * sin(ct * 2.0), -0.1 * cwob.x + sw * 0.4, 0)
			"spring0", "spring1":
				var o := 27 if e.tag == "spring1" else 24
				n.scale.z = cspring[1 if e.tag == "spring1" else 0]
				n.visible = cq[o + 2] > -9.0


# 풍선은 몸이 어떻게 돌아도 위로: 관절을 다 놓은 뒤에 (앞에서 하면 구르는 몸보다 한 프레임 늦어 발밑에 매달림)
func _balloons_up() -> void:
	var sw: float = clampf(cwob.v * 0.05, -0.6, 0.6)
	for i in mini(cbal, cbals.size()):
		var n: Node3D = cbals[i].node
		n.basis = _upright(n.get_parent()) * Basis.from_euler(Vector3(0.12 * sin(ct * 1.7 + i * 2.1), clampf(-BALLOON_TRAIL[0] * cwob.x + sw * 0.25, -BALLOON_TRAIL[1], BALLOON_TRAIL[1]) + 0.1 * sin(ct * 1.3 + i), 0)) # 몸이 엎어져도 풍선은 위로


# 부모 노드가 기운 만큼 되돌리는 회전 (몸 앞·위 기준). 트리 밖에서도 되게 손으로 올라감
func _upright(n: Node) -> Basis:
	var b := Basis.IDENTITY
	while n != null and n != frame:
		b = (n as Node3D).basis.orthonormalized() * b
		n = n.get_parent()
	return b.inverse()


func _cast_scale() -> Vector3:
	var sq: float = cq[48]
	var s := Vector3(1.0 + sq * 0.55, 1.0 - sq, 1.0 + sq * 0.55)
	if cflat >= 0.0: # 게임 (앞, 왼쪽, 위) → 고도 (x, 위 y, −왼쪽 z)
		var f := Launch.flat_scale(cflat, cflat_dir.x, cflat_dir.y)
		s = Vector3(f.x, f.z, f.y)
	return s


func _cast_anim(p: Dictionary, st: Dictionary, dt: float) -> void:
	if chold > 0.0 and dt > 0.0: # 멈칫: 동작 시계를 그만큼 미룸
		var u := minf(chold, dt)
		chold -= u
		dt -= u
		if act != null:
			act.t0 += u
			if act.struck != null:
				act.struck += u
	ct += dt
	var yaw: float = p.get("yaw", 0.0)
	var stunned: bool = p.get("stunned", false) == true
	var air: bool = st.air
	var pos := _view_pos(p)
	var mv := Vector2.ZERO # 이번 프레임에 간 거리 (게임 m)
	if cpos != null:
		mv = Vector2(pos.x - cpos.x, pos.y - cpos.y)
		if mv.length() > 1.2: # 순간이동
			mv = Vector2.ZERO
	cpos = pos
	cspeed = hs
	cground = not air
	var body_dir := func(v: Vector2) -> Vector2: return Vector2(cos(yaw) * v.x + sin(yaw) * v.y, -sin(yaw) * v.x + cos(yaw) * v.y)
	var q := CM.base(char_id).duplicate()
	var expr := "idle"
	# ---- 밑 자세
	var walking: bool = st.walking and not stunned
	if walking:
		cph = fposmod(cph + mv.length() / (2.0 * CM.step_len(char_id, hs) * cshape.body), 1.0) # 콩알탄은 작은 만큼 발이 바퀴처럼 빨리
		var dv: Vector2 = body_dir.call(Vector2(vxs, vys))
		CM.walk(char_id, q, cph, hs, dv.normalized() if dv.length() > 0.05 else Vector2(1, 0))
	elif air and not stunned:
		CM.air(char_id, q, vz, ct)
	cfloat = move_toward(cfloat, 1.0 if air and cbal > 0 and not stunned else 0.0, dt * FLOAT.blend)
	if cfloat > 0.0:
		CM.mix(q, _float_pose(), CM.ease01(cfloat))
	elif not stunned:
		var ex := CM.idle(char_id, q, ct, st.idle)
		if ex != "" and expr == "idle":
			expr = ex
	cwalk = move_toward(cwalk, 1.0 if walking else 0.0, dt * CK.WALK_BLEND)
	if st.airDash > 0.0 and not stunned:
		CM.mix(q, CM.wide(char_id, "dash", CM.AIR_DASH), minf(1.0, st.airDash * 4.0))
		expr = "glare"
	if flip >= 0.0:
		var f := minf(1.0, flip / CK.FLIP_S)
		CM.mix(q, CM.wide(char_id, "tuck", CM.TUCK), minf(1.0, minf(f * 6.0, (1.0 - f) * 4.0)))
		q[37] = TAU * CM.ease01(f)
	if st.land > 0.0 and not air and not stunned:
		CM.mix(q, CM.wide(char_id, "land", CM.LAND), st.land * CM.LAND_K[char_id], not walking)
	if st.recover > 0.0 and not stunned:
		CM.mix(q, CM.wide(char_id, "getup", CM.GETUP), CM.ease01(st.recover))
		expr = "hit"
	if clv.has("fist") and not air: # 왕주먹: 무거워서 처지고, 걸으면 뒤로 끌림
		var dr := CK.CARD_DRAG * float(clv.fist[0])
		q[14] -= dr
		q[12] -= dr * cwalk * 0.9
		q[6] += 0.1 * float(clv.fist[0])
	# 이모트·도발·승리
	cemote = -1
	if not stunned and st.act == null:
		cemote = 99 if st.victory >= 0.0 else int(st.emote)
		if st.victory >= 0.0:
			expr = CM.win(char_id, st.pose, q, st.victory) # 꾸미기에서 고른 자세
		elif st.emote == C.EMOTE_CHAR:
			CM.timeline(char_id, "taunt", q, st.emoteT, C.EMOTE_MS / 1000.0)
			expr = "glare"
		elif st.emote >= 0:
			CM.emote(char_id, st.emote, q, st.emoteT)
			expr = "win"
	_cup(cemote == 99 and st.pose == "kiss")
	# ---- 스프링으로 따라감 (걷는 발은 곧바로 — 늦게 따라오면 미끄러짐)
	if dt > 0.0:
		var body := q.slice(0, 12)
		var feet := q.slice(24, 36)
		CM.spring(cq, cv, q, dt)
		if cwalk > 0.0 and walking:
			for i in 12:
				cq[24 + i] = lerpf(cq[24 + i], feet[i], cwalk)
				cv[24 + i] *= 1.0 - cwalk
				cq[i] = lerpf(cq[i], body[i], cwalk) # 골반·가슴의 통통·뒤뚱은 한 걸음이 0.15초라 스프링이 못 따라가 죽음
				cv[i] *= 1.0 - cwalk
		if cfloat > 0.0: # 휘젓는 손발이 스프링에 눌려 작아지지 않게
			for i in 24:
				cq[12 + i] = lerpf(cq[12 + i], q[12 + i], cfloat)
				cv[12 + i] *= 1.0 - cfloat
		if flip >= 0.0:
			cq[37] = q[37]
			cv[37] = 0.0
		elif absf(cq[37]) > PI or absf(cq[36]) > PI or absf(cq[38]) > PI: # 돌고 난 뒤 가까운 바퀴로
			for i in [36, 37, 38]:
				cq[i] = wrapf(cq[i], -PI, PI)
	# ---- 공격 (스프링을 건너뛰고 그 자세)
	var a = st.act
	cur_act = a
	if a != null and not stunned:
		a.go = walking
		CM.act_pose(char_id, a, cfrom, cq)
		for i in CM.N:
			cv[i] = 0.0
		expr = "hit" if a.phase == "broken" else str(CK.ACT_FACE.get(a.move, ["glare", "glare"])[1 if a.phase == "rec" else 0])
		if act != null and act.has("zip"):
			_cast_zip(yaw)
	_cast_ring(p, dt, yaw)
	# ---- 맞음·날아가기
	_cast_hit(p, st, dt, air, stunned, body_dir)
	if cring.k == "held":
		expr = "fly"
	elif cfly != null:
		expr = "fly" if cfly.mode == "fly" else "hit"
	elif stunned or (st.hit != null and st.hit.age < 0.35):
		expr = "hit"
	elif pos.z < -0.5 or cfloat > 0.5 and st.act == null:
		expr = "scared"
	elif expr == "idle" and _cast_danger(p):
		expr = "scared"
	cface_now = cface if cface != "" else expr
	cn.masked = clv.has("swap")
	Face.apply(cn, cface_now, ct, maxf(dt, 0.004), ceye, Vector2(sin(ct * 0.7) * 0.05, 0.0) if cface_now == "idle" else Vector2.ZERO, 1.0 if cfly != null and cfly.mode == "butt" or cring.k == "held" or a != null and a.move == "hookFling" and a.phase == "rec" else 0.0)
	_cast_flaps(dt)
	_cast_parts(dt)
	set_cards(p.get("cards", []) if p.get("cards") is Array else [])
	set_balloons(int(p.get("bal", 0)) if p.get("bal") != null else 0)
	_card_motion(dt)
	_hat_motion(dt)


# 매달려 날아가는 동안: 붙은 쪽을 보고 두 다리를 앞으로. 닿으면 (물건) 뒤로 한 바퀴 돌며 튀어 오름
func _cast_zip(yaw: float) -> void:
	if act.has("face"):
		cq[38] = wrapf(float(act.face) - yaw, -PI, PI)
	cq[36] += 0.16 * sin(ct * 19.0) # 대롱대롱
	if Motion_.now_ms() / 1000.0 >= float(act.zip):
		if act.up:
			flip = 0.0
		act = null


# 빙글빙글 (갈고리 R): 돌리는 몸은 붙든 쪽을 보고 두 손으로 버티며 발을 구르고, 붙들린 몸은 얼굴이 끌려간 채 팔다리가 바깥으로 뻗음
var cring := {"k": "", "t": 0.0, "a": 0.0, "raw": INF}
var clink = null # 상대가 화면에 있는 쪽 (판 좌표 각 — world/bodies.gd 가 프레임마다, 없으면 스냅샷 각을 이어 감)


func _cast_ring(p: Dictionary, dt: float, yaw: float) -> void:
	var held: bool = p.get("heldBy") != null and int(p.heldBy) != 0
	var sw = p.get("swing")
	var k := "held" if held else ("swing" if sw is Dictionary else "")
	if k != cring.k:
		cring = {"k": k, "t": 0.0, "a": 0.0, "raw": INF}
	if k == "":
		return
	cring.t += dt
	if sw is Dictionary:
		if cring.raw == INF:
			cring.a = float(sw.a)
		elif float(sw.a) != cring.raw:
			cring.a += wrapf(float(sw.a) - cring.a, -PI, PI) * 0.35
		cring.a += CK.RING.rate * dt
		cring.raw = float(sw.a)
	var ang: float = float(clink) if clink != null else cring.a
	var q := cq.duplicate()
	if held:
		cfly = null
		cflat = -1.0
		Launch.held(char_id, q, ct)
	else:
		if act != null and act.move == "hookSwing":
			act = null
		CM.swing_pose(char_id, q, cring.t)
	CM.mix(cq, q, CM.ease01(cring.t / CK.RING["in"]))
	cq[38] = wrapf(ang - yaw, -PI, PI)
	for i in CM.N:
		cv[i] = 0.0


# 지금 돌리는 각 (판 좌표) — 뽑아 든 물건을 그리는 world/held_view.gd 가 읽음
func ring_angle() -> float:
	return cring.a


# 모자·콧수염·안대·뚫어뻥 컵·볼
var cpart := {}


func _cast_parts(dt: float) -> void:
	if cpart.is_empty():
		return
	var P_ := CK.PART
	var hurt := cface_now == "hit" or cface_now == "fly"
	var goal := {"cap": (P_.cap[1] if cface_now == "fly" else P_.cap[0]) if hurt else 0.0, "stache": P_.stache if hurt else 0.0, "patch": P_.patch if hurt else 0.0, "cup": P_.cup - 1.0 if loaded else 0.0, "headm": P_.cheek if loaded and cup_on() else 0.0}
	var n := maxi(1, ceili(dt / 0.01))
	for k in cpart:
		var s: Dictionary = cpart[k]
		if not goal.has(k):
			continue
		for j in n if dt > 0.0 else 0:
			var h := dt / n
			s.v += (P_.spring[0] * (float(goal[k]) - s.x) - P_.spring[1] * s.v) * h
			s.x += s.v * h
		var r: Transform3D = s.rest
		var nd: Node3D = cn[k]
		match k:
			"cap": nd.transform = Transform3D(CM.rot(0.9 * s.x * sin(ct * 21.0), -1.4 * s.x, 0.0) * r.basis, r.origin + Vector3(-0.2 * s.x, 0, s.x))
			"stache": # 걸을 땐 반 박자 늦게 출렁
				nd.transform = Transform3D(CM.rot(0.0, s.x + P_.bob * cwob_s, 0.0) * r.basis.scaled(Vector3(1, 1, 1.0 + 0.35 * maxf(0.0, s.x))), r.origin)
			"patch": nd.transform = Transform3D(CM.rot(0.0, 0.0, s.x), Vector3.ZERO) * r
			"cup": nd.transform = Transform3D(r.basis.scaled(Vector3.ONE * (1.0 + s.x * (1.0 + 0.12 * sin(ct * 6.0)))), r.origin)
			"headm": nd.transform = Transform3D(r.basis.scaled(Vector3(1.0, 1.0 + s.x, 1.0)), r.origin)
	# 통통 튀는 높이를 반 박자 늦게 따라감
	if dt > 0.0:
		cwob_v += (260.0 * ((cq[2] - CM.base(char_id)[2]) * 6.0 - cwob_s) - 9.0 * cwob_v) * minf(dt, 0.03)
		cwob_s = clampf(cwob_s + cwob_v * minf(dt, 0.03), -1.0, 1.0)


var cweapon := 1.0 # 무기 크기 배율 (1인칭 팔)
var cwob_s := 0.0
var cwob_v := 0.0


func cup_on() -> bool:
	return cn.get("cup") != null


# 풍선이 달려 뜬 동안: 허리가 매달린 채 앞으로 엎어져 두 팔은 헤엄치듯 휘젓고 다리는 헛발질
const FLOAT := {"blend": 6.0, "pelvis": 0.62, "chest": 0.9, "head": 0.15, "arm": 13.0, "leg": 16.0, "swing": 2.4, "sway": 0.2}
const BALLOON_TRAIL := [0.2, 0.3] # 풍선이 가는 쪽 반대로 눕는 각: 빠르기 배, 한도 (라디안)
var cfloat := 0.0 # 섞인 정도 0~1


func _float_pose() -> PackedFloat32Array:
	var q := cq.duplicate()
	var hands := []
	var feet := []
	for i in 2:
		var s := 1.0 if i else -1.0
		var a := ct * FLOAT.arm + i * PI
		var b := ct * FLOAT.leg + i * PI
		hands.append(Vector3(cos(a) * 0.32 + 0.14, s * 0.36, sin(a) * 0.36 + 0.16))
		feet.append(Vector3(cos(b) * 0.26, s * 0.15, -0.44 + sin(b) * 0.13))
	Launch._lay(char_id, q, 1.0, 0.0, FLOAT.pelvis, FLOAT.chest, FLOAT.head, 0.1, hands, feet)
	q[36] = sin(ct * FLOAT.swing) * FLOAT.sway # 매달려 흔들흔들
	q[37] = sin(ct * FLOAT.swing * 0.7 + 1.0) * FLOAT.sway * 0.6
	q[38] = 0.0
	return q


# 머리 위에 블록이 떨어지는 중인가 (표정만)
func _cast_danger(p: Dictionary) -> bool:
	var store = _store()
	if store == null:
		return false
	for f in store.state.get("fac", []): # 집 앞면이 내 쪽으로 넘어옴
		var dx: float = float(p.get("x", 0.0)) - float(f.x) - 0.5
		var dy: float = float(p.get("y", 0.0)) - float(f.y) - 0.5
		var fw: float = dx * float(f.ax) + dy * float(f.ay)
		if fw > 0.0 and fw < CK.SCARED_FAC[0] and absf(dx * float(f.ay) - dy * float(f.ax)) < CK.SCARED_FAC[1]:
			return true
	for pc in store.state.get("pieces", []):
		if float(pc.get("eta", 9e9)) < CK.SCARED_ETA_MS:
			for c in pc.get("shadow", []):
				if absf(float(c[0]) + 0.5 - float(p.get("x", 0.0))) < 0.8 and absf(float(c[1]) + 0.5 - float(p.get("y", 0.0))) < 0.8:
					return true
	return false


func _cast_hit(p: Dictionary, st: Dictionary, dt: float, air: bool, stunned: bool, body_dir: Callable) -> void:
	var h = st.hit
	cstun_t = cstun_t + dt if stunned else 0.0
	# launch 이벤트를 못 받았어도 (중간에 들어옴) 경직 중 빨리 날면 날아가기로
	if cring.k == "held":
		return
	if cfly == null and stunned and air and hs > CK.FLY_MIN_SPEED and cstun_t > 0.05:
		_cast_launch(Vector2(vxs, vys), float(p.get("damage", 0.0)))
		chold = 0.0
	if cfly != null:
		if chold <= 0.0:
			cfly.t += dt
		if not stunned and cfly.t > 0.2:
			cfly = null
	if cfly == null:
		cflat = -1.0
		if h != null and not (st.act != null and st.act.phase != "broken"):
			if h.age < h.stop:
				Launch.impact(char_id, cq, h.dx, h.dy, h["pow"] > 1.2)
			elif h.age < 1.2:
				var q := cq.duplicate()
				Launch.stagger(q, h.dx, h.dy, h.age - h.stop, minf(1.4, h["pow"]))
				cq = q
		if stunned and h == null:
			Launch.stagger(cq, -1.0, 0.0, fmod(cstun_t, 0.5), 0.5)
		return
	# ---- 날아가는 중
	var dv: Vector2 = body_dir.call(cfly.dir)
	if chold > 0.0:
		Launch.impact(char_id, cq, dv.x, dv.y, true)
		return
	var sp := Vector2(vxs, vys)
	if cflat >= 0.0:
		cflat += dt
		if cflat > Launch.FLAT_S:
			cflat = -1.0
	elif cfly.mode == "fly" and cfly.t > 0.06 and cfly.get("sp", 0.0) > CK.FLAT_SPEED and sp.length() < cfly.sp * 0.45 and air:
		cflat = 0.0 # 옆 속도가 갑자기 죽음 = 벽에 박힘
		cflat_dir = dv
	cfly.sp = maxf(sp.length(), float(cfly.get("sp", 0.0)) * exp(-dt * 6.0))
	if cfly.mode == "fly" and not air and cfly.t > 0.12:
		cfly.mode = "face" if (cfly.kind > 0 and (dv.x > -0.2 or cfly.turn > 0.0) and sp.length() > 1.0) or dv.x > 0.5 else "butt"
		cfly.land_t = 0.0
	elif cfly.mode != "fly" and air and vz > 1.5:
		cfly.mode = "fly"
	var q := cq.duplicate()
	var w := 1.0
	if cflat >= 0.0:
		Launch.flat(char_id, q)
	elif cfly.mode == "fly":
		Launch.fly(char_id, q, cfly.kind, cfly.t, dv.x, dv.y, vz, cfly.turn)
		w = CM.ease01(cfly.t / 0.07)
	else:
		cfly.land_t += dt
		Launch.ground(char_id, q, cfly.mode, cfly.land_t, sp.length())
		w = CM.ease01(cfly.land_t / 0.06 + 0.3)
	for i in CM.N:
		cq[i] = lerpf(cq[i], q[i], w)
		cv[i] = 0.0


# 천 자락 (묶은 소매·망토): 빠르면 뒤로 뜨고, 떨어지면 위로, 멈추면 한 번 넘쳤다 처짐
func _cast_flaps(dt: float) -> void:
	if dt > 0.0:
		var tx := clampf(hs / C.MOVE_SPEED, 0.0, 1.6)
		var tz := clampf(-vz / 6.0, -0.5, 1.0)
		var n := maxi(1, ceili(dt / 0.01))
		for j in n:
			var h := dt / n
			cflap.v += (150.0 * (tx - cflap.x) - 9.0 * cflap.v) * h
			cflap.x += cflap.v * h
			cflap.vz += (120.0 * (tz - cflap.z) - 9.0 * cflap.vz) * h
			cflap.z += cflap.vz * h
	for i in cn.flaps.size():
		var f: Dictionary = refs.flaps[i]
		var fl := sin(ct * (13.0 + i * 2.0) + i * 1.7) * float(f.flutter) * (0.12 + maxf(0.0, cflap.x) * 0.8 + absf(cflap.z) * 0.6)
		var a: float = float(f.base) + cflap.x * float(f.lift) + cflap.z * 0.9 + fl + 0.03 * sin(ct * 2.1 + i)
		if char_id == "tank" and (clv.has("weight") or clv.has("fart")):
			a += CK.CARD_CAPE
		(cn.flaps[i] as Node3D).basis = Basis(Vector3(0, 0, 1), -float(f.yaw) + fl * 0.6) * Basis(Vector3(0, 1, 0), a)


# 자세 칸 → 관절 (IK)
func _cast_apply(_dt: float) -> void:
	var q := cq
	var hz: float = d.foot + d.shin + d.thigh
	var Bp := CM.rot(q[3], q[4], q[5])
	var Bc := CM.rot(q[6], q[7], q[8])
	var Bh := CM.rot(q[9], q[10], q[11])
	var jit := Vector3.ZERO # 맞은 쪽만 멈칫 동안 떨림
	if chold > 0.0 and chold_hit:
		var n := int(chold * 60.0)
		jit = Vector3(0.04 if n % 2 == 0 else -0.04, 0.025 if n % 4 < 2 else -0.025, 0.0)
	rig.basis = CM.rot(q[36], q[37], q[38])
	rig.position = Vector3(jit.x, jit.y, 0.8)
	var hp := Vector3(q[0], q[1], hz + q[2])
	# 발목 자리: 뒤꿈치를 들면 앞꿈치가, 앞꿈치를 들면 뒤꿈치가 그 자리에 남음 (바닥에 있을 때만)
	var ank: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	for i in 2:
		var o := 27 if i else 24
		var t := 33 if i else 30
		var pit := q[t]
		var w := 1.0 - smoothstep(0.0, 0.16, q[o + 2])
		var L: float = CK.TOE[char_id][0] if pit > 0.0 else CK.TOE[char_id][1]
		var up: float = d.foot * cos(pit) + L * absf(sin(pit))
		var fw: float = (L * (1.0 - cos(pit)) + d.foot * sin(pit)) if pit > 0.0 else -(L * (1.0 - cos(pit)) - d.foot * sin(pit))
		ank[i] = Vector3(q[o] + cos(q[t + 1]) * fw * w, q[o + 1] + sin(q[t + 1]) * fw * w, q[o + 2] + lerpf(d.foot, up, w))
	var full: float = (d.thigh + d.shin) * 0.995
	var drop := 0.0
	if cground and cfly == null:
		for i in 2:
			var o := 27 if i else 24
			if q[o + 2] > 0.03:
				continue
			var hj := hp + Bp * Vector3(0, (1.0 if i else -1.0) * d.hipY, 0)
			var r := Vector2(ank[i].x - hj.x, ank[i].y - hj.y).length()
			drop = maxf(drop, hj.z - (ank[i].z + sqrt(maxf(0.0, full * full - r * r))))
	drop = minf(drop, CK.MAX_DROP)
	hp.z -= drop
	var lift: float = cshape.lift # 용수철: 디딘 발은 눌리고 든 발은 늘어남, 몸은 그만큼 위로
	var comp := 0.0
	if lift > 0.0:
		for i in 2:
			var up := smoothstep(0.0, 0.14, q[(27 if i else 24) + 2]) if cground else 1.0
			cspring[i] = lerpf(0.84 - clampf(q[48], -0.2, 0.3) * 1.2, 1.12, up)
			comp = maxf(comp, (1.0 - cspring[i]) * (1.0 - up))
	(cn.parts as Node3D).position = Vector3(0, 0, -0.8 + (lift * (1.0 - comp) * d.scale * cshape.body))
	(cn.sc as Node3D).scale = Vector3.ONE * d.scale * cshape.body
	hips.position = hp
	hips.basis = Bp
	var wp := hp + Bp * Vector3(0, 0, d.waistUp)
	waist.basis = Bp.transposed() * Bc
	neck.basis = (Bc.transposed() * Bh).scaled(Vector3.ONE * cshape.head)
	var cc := wp + Bc * Vector3(0, 0, d.shoulderZ)
	var grip = null # 왼손이 쥘 자루 자리
	for i in 2:
		var s := 1.0 if i else -1.0
		var o := 15 if i else 12
		var e := 21 if i else 18
		var sho := cc + Bc * Vector3(0, s * d.shoulderY, 0)
		var goal := cc + Vector3(q[o], q[o + 1], q[o + 2])
		if i == 1 and grip != null:
			goal = goal.lerp((grip as Vector3) - ((grip as Vector3) - sho).normalized() * absf(cpart.weapon.rest.origin.z), clampf(q[49], 0.0, 1.0))
		var r := CM.ik(sho, goal, d.upper, d.lower, Vector3(q[e], q[e + 1], q[e + 2]), maxf(1.0, q[46 + i]))
		var st: float = r[2]
		var U: Basis = r[0]
		shoulders[i].basis = Bc.transposed() * U
		elbows[i].position = Vector3(0, 0, -d.upper * st)
		elbows[i].rotation = Vector3(0, -r[1], 0)
		hands[i].position = Vector3(0, 0, -d.lower * st)
		(cn.upm[i] as Node3D).scale = Vector3(1, 1, st)
		(cn.form[i] as Node3D).scale = Vector3(1, 1, st)
		(cn.handm[i] as Node3D).scale = Vector3.ONE * q[42 + i] * chand[i]
		if i == 0 and cn.weapon != null:
			var gl := Bc * shoulders[0].basis * elbows[0].basis
			var Wb := CM.rot(q[41], q[40], q[39])
			var at: Vector3 = cpart.weapon.rest.origin * q[42] * chand[0]
			(cn.weapon as Node3D).transform = Transform3D((gl.transposed() * Wb).scaled(Vector3.ONE * cweapon * (1.0 + (q[42] - 1.0) * float(CK.WEAPON[char_id].smear))), at)
			if q[49] > 0.01:
				grip = sho + U * Vector3(0, 0, -d.upper * st) + gl * (Vector3(0, 0, -d.lower * st) + at) + Wb.x * float(CK.WEAPON[char_id].grip)
		if i == 1 and cn.shield != null:
			var gl := Bc * shoulders[1].basis * elbows[1].basis
			(cn.shield as Node3D).basis = (gl.transposed() * CM.rot(q[41], q[40], q[39])).scaled(Vector3.ONE * cshield)
		# 다리: 무릎은 골반 앞 + 발끝 쪽
		var f := ank[i]
		var t := 33 if i else 30
		var hj := hp + Bp * Vector3(0, s * d.hipY, 0)
		var pole := Bp * Vector3(1, s * 0.12, 0) + Vector3(cos(q[t + 1]), sin(q[t + 1]), 0) * 0.7
		var g := CM.ik(hj, f, d.thigh, d.shin, pole, cleg)
		var T: Basis = g[0]
		T = Basis(-T.x, -T.y, T.z)
		thighs[i].basis = Bp.transposed() * T
		knees[i].position = Vector3(0, 0, -d.thigh * g[2])
		knees[i].rotation = Vector3(0, g[1], 0)
		feet[i].position = Vector3(0, 0, -d.shin * g[2])
		(cn.thm[i] as Node3D).scale = Vector3(1, 1, g[2])
		(cn.shm[i] as Node3D).scale = Vector3(1, 1, g[2])
		var Sh := T * knees[i].basis
		feet[i].basis = Sh.transposed() * CM.rot(q[t + 2], q[t], q[t + 1])
		(cn.footm[i] as Node3D).scale = Vector3.ONE * q[44 + i]
	P.waistRoll = 0.0
	_balloons_up()


var ccards := []
var clv := {} # 카드 id → [단, 남은 횟수]
var cshape := {"fist": 1.0, "shield": 1.0, "body": 1.0, "head": 1.0, "lift": 0.0}
var cbal := 0
var cmask := Color("35b3dc") # 바꿔치기 가면 색 (나를 때린 사람)
const BALLOONS := 3 # 몸에 보이는 풍선은 셋까지 (card_props.gd balloons 의 자리 수)
var ccard_key := "" # 지금 지어 둔 소품 (카드·단)
var cprops := [] # 지금 보이는 소품 [{node, tag, at, left}]
var cparts := [] # 지어 둔 카드 소품 (남은 횟수에 따라 숨은 것도)
var cprop_batch = null
var cbals := [] # 풍선 셋 (숨은 것도)
var cbal_batch = null
var cbal_dr := {} # 풍선이 보일 때만 drawn 에 넣는 칸
var cwob := {"x": 0.0, "v": 0.0}
var cspring := [1.0, 1.0] # 용수철이 눌린 정도 [오른발, 왼발]
var chand := [1.0, 1.0] # 카드가 바꾼 손 크기 [오른손, 왼손] (왕주먹)
var cshield := 1.0
var cleg := CK.LEG_STRETCH # 다리가 늘어나는 한계 (1인칭은 더)


# ---------- 꾸미기 모자·종이왕관 (K1, chars/hats.gd) ----------
var chat := {} # 모자: {root, rest, parts: [{n, tag, p}], x·v 출렁 (용수철 길이), s·sv 기욺, f 뒤집힌 정도, h·hv 떠오름}
var ccrown: MeshInstance3D = null # 종이왕관 (처음 쓸 때 만듦)
var ccrown_y := 0.0 # 왕관 꼭대기 (서 있을 때 높이)
var cneck := Transform3D() # 몸 → 목 (서 있을 때)
var crowned := false


var ccup: MeshInstance3D = null # 트로피


func _hat_ready() -> void:
	cneck = _under(neck, self)
	if not refs.has("hat"):
		return
	var r := _n(refs.hat.root)
	chat = {"root": r, "rest": r.transform, "parts": [], "x": 0.0, "v": 0.0, "s": 0.0, "sv": 0.0, "f": 0.0, "h": 0.0, "hv": 0.0, "top": 0.0}
	for e in refs.hat.parts:
		chat.parts.append({"n": nodes[int(e.node)], "tag": e.tag, "p": e.p})
		chat.top = maxf(chat.top, _top_y(nodes[int(e.node)], cd.meshes[cd.nodes[int(e.node)].geo]))


# 왕관은 모자 대신, 냄비 카드는 모자를 덮음 (왕관은 냄비 위로 올라앉아 누가 우승자였는지 늘 보임)
func _hat_show() -> void:
	if not chat.is_empty():
		(chat.root as Node3D).visible = not crowned and not clv.has("pot")
	if ccrown != null:
		ccrown.visible = crowned
		ccrown.position.z = Hats.crown_z(char_id) + (Hats.POT_LIFT if clv.has("pot") else 0.0)
		ccrown_y = _top_y(ccrown, ccrown.mesh)


# 지난 매치 우승자의 종이왕관 (스냅샷 match.crown — world/bodies.gd 가 부름)
func set_crown(on: bool) -> void:
	if not cast or on == crowned:
		return
	crowned = on
	if ccrown == null:
		ccrown = MeshInstance3D.new()
		ccrown.mesh = Hats.crown_mesh(char_id)
		ccrown.material_override = Hats.crown_material()
		ccrown.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ccrown.set_meta("tf_cast", true)
		ccrown.set_meta("tf_prop", true)
		ccrown.position = Vector3((refs.hat_at as Vector3).x, 0, 0)
		neck.add_child(ccrown)
	drawn = drawn.filter(func(dr): return dr.mi != ccrown)
	if on:
		drawn.append({"mi": ccrown, "m": {"kind": "toon"}, "merged": true, "prop": true, "solid": ccrown.material_override})
	_hat_show()
	if _sil:
		silhouette(true)


# 트로피 뽀뽀: 그 자세를 하는 동안만 빈 손에 트로피 (처음 할 때 만듦)
func _cup(on: bool) -> void:
	if ccup == null:
		if not on:
			return
		ccup = MeshInstance3D.new()
		ccup.mesh = Hats.cup_mesh()
		ccup.material_override = cast_material(Color.WHITE)
		(hands[CM.CUP_HAND[char_id]] as Node3D).add_child(ccup)
	ccup.visible = on
	if on: # 손목이 어떻게 돌아도 트로피는 늘 바로 섬
		var up := Quaternion((ccup.get_parent() as Node3D).global_basis.orthonormalized().inverse() * Vector3.UP if ccup.is_inside_tree() else Vector3.BACK, Vector3.BACK).inverse()
		ccup.basis = Basis(up)


# 모자·왕관이 이름표를 가리지 않게 이름표를 올릴 높이 (m)
func hat_top() -> float:
	var y: float = ccrown_y if crowned else chat.top if not chat.is_empty() and (chat.root as Node3D).visible else 0.0
	return maxf(0.0, y + Hats.LABEL_GAP - C.PLAYER_HEIGHT - C.LABEL_ABOVE_HEAD - WC.LABEL_LIFT)


# 가만히 서 있을 때 이 조각의 꼭대기 (몸 자리에서 잰 높이)
func _top_y(n: Node3D, m: Mesh) -> float:
	return (cneck * _under(n, neck) * m.get_aabb()).end.y


static func _under(n: Node3D, top: Node) -> Transform3D:
	var t := Transform3D()
	while n != null and n != top:
		t = n.transform * t
		n = n.get_parent() as Node3D
	return t


# 모자가 몸보다 늦게 따라옴: 뛰면 용수철이 늘었다 줄고, 달리면 뒤로 눕고, 떨어지면 바나나 껍질이 뒤집히고, 맞으면 통째로 뜀
func _hat_motion(dt: float) -> void:
	if chat.is_empty() or not (chat.root as Node3D).visible:
		return
	var M := Hats.MOVE
	var air := not cground
	var hurt := cface_now == "hit" or cface_now == "fly"
	var goal_x: float = clampf(-vz * M.coil, -0.5, 0.9) if air else M.bob * cwob_s
	var goal_h: float = M.hop if hurt and not cpart.has("cap") else 0.0
	var n := maxi(1, ceili(dt / 0.01)) if dt > 0.0 else 0
	for j in n:
		var h := dt / n
		chat.v += (M.spring[0] * (goal_x - chat.x) - M.spring[1] * chat.v) * h
		chat.x = clampf(chat.x + chat.v * h, -0.7, 1.3)
		chat.sv += (M.spring[0] * 0.6 * (cflap.x - chat.s) - M.spring[1] * chat.sv) * h
		chat.s += chat.sv * h
		chat.hv += (M.spring[0] * 2.0 * (goal_h - chat.h) - M.spring[1] * 2.0 * chat.hv) * h
		chat.h += chat.hv * h
		chat.f += (clampf(-vz / M.flap, 0.0, 1.0) * float(air) - chat.f) * minf(1.0, h * 9.0)
	var walk_k := cwalk if cground else 0.0
	var r: Transform3D = chat.rest
	(chat.root as Node3D).transform = Transform3D(r.basis * CM.rot(0.0, -1.2 * chat.h, 0.0), r.origin + r.basis * Vector3(0, 0, chat.h))
	for e in chat.parts:
		var nd: Node3D = e.n
		match e.tag:
			"sway": nd.rotation = Vector3(M.roll * sin(cph * TAU) * walk_k + 0.04 * sin(ct * 1.9 + e.p.y * 9.0), clampf(-M.sway * chat.s - 0.05 * chat.v, -0.7, 0.7), 0)
			"coil": nd.scale.z = 1.0 + chat.x
			"top":
				var base: float = chat.parts[1].p.z
				nd.position = Vector3(0, 0, base + (e.p.z - base) * (1.0 + chat.x))
				nd.rotation = Vector3(M.roll * 1.6 * sin(cph * TAU) * walk_k, clampf(-M.sway * 1.3 * chat.s, -0.7, 0.7), 0)
			"flap": # 바깥으로 뻗은 껍질을 위로 젖힘 (뒤집힌 채로는 바람에 파르르)
				var up: float = M.peel[0] * chat.f + M.peel[1] * chat.x + M.peel[2] * chat.f * sin(ct * M.peel[3] + e.p.x * 40.0)
				nd.basis = Basis(Vector3(-e.p.y, e.p.x, 0).normalized(), -up)
			"puff": nd.scale = Vector3.ONE * (1.0 + M.puff[0] * sin(ct * M.puff[1]) + 0.4 * absf(chat.x))
