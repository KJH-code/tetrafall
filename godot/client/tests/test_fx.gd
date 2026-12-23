# 효과 계산 중 JS 와 같은 것 (흔들림·찌그러짐·마지막 킬 줌, tools/fixtures-fx.mjs 정답)·조각 상자·화면 덮기 상한·이름표 순서·돌발 이벤트. 만화 타격 (F1) 은 tests/comic/test_fx_comic.gd
extends RefCounted

const C := preload("res://core/config.gd")
const Co := preload("res://core/coords.gd")
const FM := preload("res://fx/fx_math.gd")
const Effects := preload("res://fx/effects.gd")
const KO := preload("res://fx/ko.gd")
const FX := preload("res://fx/fx.gd")
const G3 := preload("res://shaders/g3.gd")

var errors: Array = []


func check(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


func near(a: float, b: float, eps := 1e-6) -> bool:
	return absf(a - b) <= eps * maxf(1.0, absf(b))


func js():
	return JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/fx.json"))


func root() -> Window:
	return (Engine.get_main_loop() as SceneTree).root


func test_shake_matches_js() -> void:
	var sh := {"amp": 0.0, "ms": 1.0, "until": 0.0}
	for r in js().shake:
		FM.shake_take(sh, 1000.0 + r.t, r.amp, r.ms)
		check(near(sh.amp, r.gotAmp) and near(sh.ms, r.gotMs) and near(sh["until"] - 1000.0, r.gotUntil), "흔들림 t=%s: %s vs JS %s %s %s" % [r.t, sh, r.gotAmp, r.gotMs, r.gotUntil])
	check(FM.shake_amp(sh, sh["until"]) == 0.0, "끝나면 흔들림 0")
	check(near(FM.shake_amp(sh, sh["until"] - sh.ms * 0.5), sh.amp * 0.25), "흔들림은 남은 비율 제곱")


func test_squash_punch_match_js() -> void:
	var d = js()
	for r in d.squash:
		check(near(maxf(0.0, FM.squash(r[0])), r[1]), "찌그러짐 %s: %s vs JS %s" % [r[0], FM.squash(r[0]), r[1]])
	for r in d.punch:
		check(near(maxf(0.0, FM.punch(r[0])), r[1]), "팔 뻗음 %s: %s vs JS %s" % [r[0], FM.punch(r[0]), r[1]])
func test_final_zoom_matches_js() -> void:
	var ko := KO.new()
	var cam := Camera3D.new()
	root().add_child(cam)
	for r in js().cam:
		cam.fov = 70.0
		cam.look_at_from_position(Co.gxyz(r.eye[0], r.eye[1], r.eye[2]), Co.gxyz(r.look[0], r.look[1], r.look[2]), Vector3.UP)
		ko.slow = {"start": 0.0, "until": C.KO_FINAL_MS, "x": float(r.target[0]), "y": float(r.target[1]), "z": float(r.target[2])}
		ko.cam_hook(cam, float(r.t))
		var f := Co.game(-cam.basis.z)
		check(near(cam.fov, r.fov, 1e-5), "줌 t=%s 시야 %s vs JS %s" % [r.t, cam.fov, r.fov])
		check(f.distance_to(Vector3(r.fwd[0], r.fwd[1], r.fwd[2])) < 1e-4, "줌 t=%s 보는 쪽 %s vs JS %s" % [r.t, f, r.fwd])
	cam.free()
	ko.free()

# marks.gd 의 납작 몸 만들기만 기록 (몸 복제는 트리 안이어야 함)

class MarksRec extends "res://world/marks.gd":
	var flats_for := []

	func crush_flat(who) -> void:
		flats_for.append(who)


func test_w3_js_diffs() -> void:
	# W3 2026-11-02 JS 대조: 몸 찌그러짐·밀치기 팔 값은 group fx 노드의 effects 에서 (Fx 바로 아래만 찾아 늘 0 이던 것)
	var Body := preload("res://chars/body.gd")
	var F = load("res://fx/fx.gd").new()
	var e = Body.fx_effects(F)
	check(e != null and e == F.effects, "몸이 찾는 효과 노드 = fx.gd 의 effects")
	check(Body.fx_effects(null) == null, "fx 없으면 null")
	F.free()
	# 납작 몸은 marks.gd 하나만 (body.gd 에서도 만들면 둘이 겹침)
	var holder := Node3D.new()
	var b = load("res://chars/chars.gd").make_body("tank", Color(0.5, 0.5, 0.9))
	b.pid = 3
	holder.add_child(b)
	var before := holder.find_children("*", "", true, false).size()
	b.on_event({"type": "death", "cause": "crush", "who": 3})
	check(holder.find_children("*", "", true, false).size() == before, "몸 (body.gd) 은 압사 납작 몸을 안 만듦")
	holder.free()
	var mk := MarksRec.new()
	mk.on_event({"type": "death", "cause": "crush", "who": 3})
	mk.on_event({"type": "death", "cause": "fall", "who": 4})
	check(mk.flats_for == [3], "marks.gd 가 death crush 로만 만듦 %s" % [mk.flats_for])
	mk.free()
	# 사냥꾼 표식 꽉 참 = 금빛 (main.js mark)
	var FX := load("res://fx/fx.gd")
	check(FX.mark_color(C.HUNTER_MARK_MAX) == int(C.HUNT_MARK_UI.full) and FX.mark_color(1) == 0xff3a2a, "표식 불꽃 색 (꽉 차면 HUNT_MARK_UI.full)")


func test_w3_skill_fx_like_js() -> void:
	# W3 JS 대조: 지상 F 준비 발밑 흰 고리 (render.js skillWindup) · 바드 diveEnd 파편·고리 (render.js diveEnd) · 대형 포탄 빛 (bigShellMat emissive)
	var Effects := preload("res://fx/effects.gd")
	var BF := preload("res://world/body_fx.gd")
	var bf = BF.new()
	var fx = Effects.new()
	bf.effects = fx
	bf.on_event({"type": "diveEnd", "what": "hit", "x": 1.0, "y": 2.0, "z": 1.0})
	var n0: int = fx.made
	check(n0 > 0, "diveEnd 맞힘: 그림이 나옴")
	bf.on_event({"type": "diveEnd", "what": "land", "x": 1.0, "y": 2.0, "z": 0.0, "r": 2.0})
	check(fx.made > n0, "diveEnd 땅: 그림이 나옴")
	fx.free()
	# 지상 F 준비 (F1): 고리 대신 머리 위 작은 별 + 줄, 준비 시간 (SKILL_WINDUP_MS) 동안
	fx = Effects.new()
	bf.effects = fx
	bf.bodies = {"shown": {5: Vector3(1, 2, 3)}}
	bf.on_event({"type": "skillWindup", "who": 5, "ms": 400})
	var stars: Array = fx.live.filter(func(x): return x.order == 2)
	check(stars.size() == 1 and stars[0].pos.z > 3.0 + C.PLAYER_HEIGHT and is_equal_approx(stars[0].life, C.SKILL_WINDUP_MS / 1000.0), "준비 = 머리 위 별 하나")
	fx.free()
	bf.effects = null
	# 둔화 고리: 남은 둔화가 있으면 보임, 내 몸 1인칭이면 숨김 (JS 는 몸 그룹 자식)
	var d := {}
	var slow := {"alive": true, "slowLeft": 500}
	bf.third = func() -> bool: return false
	bf._status(d, slow, Vector3.ZERO, true, 0.0)
	check(not d.slow.node.visible, "둔화 고리: 내 1인칭이면 숨김")
	bf._status(d, slow, Vector3.ZERO, false, 0.0)
	check(d.slow.node.visible, "둔화 고리: 남은 보임")
	bf.third = func() -> bool: return true
	bf._status(d, slow, Vector3.ZERO, true, 0.0)
	check(d.slow.node.visible, "둔화 고리: 내 3인칭이면 보임")
	bf._status(d, {"alive": true, "slowLeft": 0}, Vector3.ZERO, false, 0.0)
	check(not d.slow.node.visible, "둔화 끝나면 숨김")
	bf.free()
	# 준비 중 끊기면 하얀 번쩍 바로 끔 (main.js windupUntil.delete), 평타 끊김은 그대로
	var b = load("res://chars/chars.gd").make_body("ninja", Color(0.5, 0.5, 0.9))
	b.pid = 4
	b.on_event({"type": "skillWindup", "who": 4, "ms": 400})
	check(b.windup_until > 0.0, "준비 시작")
	b.on_event({"type": "interrupt", "kind": "attack", "who": 4})
	check(b.windup_until > 0.0, "평타 끊김은 준비 번쩍 그대로")
	b.on_event({"type": "interrupt", "kind": "skill", "who": 4})
	check(b.windup_until == -1e9, "준비 중 끊기면 하얀 번쩍 끔")
	b.free()
	# 대형 포탄 몸통 스스로 빛남 (render.js bigShellMat emissive 0x501000)
	var sh = load("res://world/shots.gd").new()
	sh.make_mat = func(c: Color): return G3.toon_material(c)
	var m: ShaderMaterial = sh._big_shell_mat()
	check((m.get_shader_parameter("emissive") as Color).is_equal_approx(Color8(0x50, 0x10, 0x00)), "대형 포탄 빛 0x501000")
	sh.free()
# ---------- W18 이펙트 (fx/fx_config.gd) ----------
const FXC := preload("res://fx/fx_config.gd")
# 조각은 땅에 닿으면 한 번 튀고 멈춤

func test_w18_chunks_bounce() -> void:
	var fx := Effects.new()
	fx.lv = FXC.LEVELS.high
	fx.chunks(Vector3(2, 2, 1), null, 0x888888, 6, 6.0, 0.2, 3.0)
	for i in 120:
		fx._update_chunks(1.0 / 60.0)
	for k in 6:
		check(fx.c_pos[k].z >= -0.05 and fx.c_vel[k].z == 0.0 and fx.c_bounced[k] == 1, "조각 %d 땅 위에 멈춤 %s %s" % [k, fx.c_pos[k], fx.c_vel[k]])
	fx.free()

# 맞은 몸 번쩍 (단계별 ms) · 표창 맞음 몸짓은 표창이 닿을 때 (STAR_FLY_MS 뒤, JS main.js 와 같음)

func test_w18_body_flash_and_star_delay() -> void:
	var b = load("res://chars/chars.gd").make_body("ninja", Color(0.5, 0.5, 0.9))
	b.pid = 4
	var p := {"id": 4, "alive": true}
	var now := Time.get_ticks_msec() * 1.0
	check((b.fx_colors(p, now)[2] as Color).is_equal_approx(Color(0, 0, 0)), "평소엔 번쩍 없음")
	b.hit_flash("light")
	check((b.fx_colors(p, Time.get_ticks_msec() * 1.0)[2] as Color).r > 0.5, "잔타도 한 칸 번쩍 (BODY_FLASH_MS)")
	b.hit_flash("crit")
	var oe: Color = b.fx_colors(p, Time.get_ticks_msec() * 1.0)[2]
	check(oe.r > 0.8 and oe.g > 0.8, "치명 맞음 = 몸 밝게 %s" % oe)
	check((b.fx_colors(p, Time.get_ticks_msec() + FXC.tier("crit").body + 1.0)[2] as Color).is_equal_approx(Color(0, 0, 0)), "번쩍 끝")
	var Body := preload("res://chars/body.gd")
	check(Body.star_wait({"type": "hit", "star": true}) and not Body.star_wait({"type": "hit", "star": true, "late": true}) and not Body.star_wait({"type": "hit"}), "표창 맞음만 기다림 (late 면 바로)")
	b.on_event({"type": "hit", "by": 9, "target": 4, "ok": true, "star": true, "late": true})
	check(b.hit != null, "표창이 닿으면 (late) 몸짓")
	b.free()

# ---------- c6 (2026-11-15) 효과 모양: 얇은 고리·빛 안 받는 조각·화면 덮기 상한·이름표를 효과 위로 ----------


# 조각 상자: 면마다 밝기 (모두 0.5 이상 — 검은 면 없음), 재질은 빛을 안 받고 카메라 바로 앞이면 흐려짐, 앞면 방향은 BoxMesh 와 같음 (뒷면 지우기에 안 사라짐)

func test_c6_chunk_tones() -> void:
	var T: Dictionary = FXC.CHUNK_TONES
	for k in T:
		check(float(T[k]) >= 0.5 and float(T[k]) <= 1.0, "조각 면 밝기 %s = %s (0.5 이상)" % [k, T[k]])
	check(float(T.top) > float(T.side_a) and float(T.side_a) > float(T.side_b) and float(T.side_b) > float(T.bottom), "윗면 > 옆 > 밑 (입체로 읽힘)")
	var arr := Effects.chunk_mesh().surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var vc: PackedColorArray = arr[Mesh.ARRAY_COLOR]
	check(v.size() == 72 and vc.size() == 72, "조각 상자 삼각형 %d (상자 12 + 먹 테 12)" % (v.size() / 3))
	for k in range(36, 72):
		check(vc[k].r == 0.0 and near(maxf(maxf(absf(v[k].x), absf(v[k].y)), absf(v[k].z)), 0.5 * Effects.OUTLINE), "먹 테는 검고 상자보다 큼")
	# BoxMesh 의 앞면 감는 방향 (삼각형 법선 · 면 법선의 부호)
	var box := BoxMesh.new().get_mesh_arrays()
	var bv: PackedVector3Array = box[Mesh.ARRAY_VERTEX]
	var bn: PackedVector3Array = box[Mesh.ARRAY_NORMAL]
	var bi: PackedInt32Array = box[Mesh.ARRAY_INDEX]
	var want := signf((bv[bi[1]] - bv[bi[0]]).cross(bv[bi[2]] - bv[bi[0]]).dot(bn[bi[0]]))
	var bad := 0
	var tones := {}
	for t in 12:
		var a := v[t * 3]
		var nn := n[t * 3].round() # 법선은 눌러 저장돼 조금 어긋남
		if signf((v[t * 3 + 1] - a).cross(v[t * 3 + 2] - a).dot(nn)) != want:
			bad += 1
		for k in 3:
			var p := v[t * 3 + k]
			if not near(maxf(maxf(absf(p.x), absf(p.y)), absf(p.z)), 0.5) or not near(p.dot(nn), 0.5):
				bad += 1 # 한 변 1 상자의 그 면 위
			var c := vc[t * 3 + k]
			if c.a != 1.0 or c.r != c.g or c.g != c.b:
				bad += 1
			tones[Vector3i(nn)] = c.r
	check(want != 0.0 and bad == 0, "조각 상자 면·감는 방향 (어긋남 %d)" % bad)
	var q := 1.0 / 255.0 # 정점 색은 8비트로 저장됨
	check(tones.size() == 6, "면 6개 %s" % str(tones))
	for e in [[Vector3i.UP, T.top], [Vector3i.DOWN, T.bottom], [Vector3i.RIGHT, T.side_a], [Vector3i.LEFT, T.side_a], [Vector3i.BACK, T.side_b], [Vector3i.FORWARD, T.side_b]]:
		check(absf(float(tones.get(e[0], -1.0)) - float(e[1])) <= q, "면 %s 밝기 %s (바라는 값 %s)" % [e[0], tones.get(e[0]), e[1]])
	var fx := Effects.new()
	var m: StandardMaterial3D = fx.chunk_mm.mesh.surface_get_material(0)
	check(m == fx.chunk_mat and m.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED and m.vertex_color_use_as_albedo, "조각 재질: 빛 안 받음 + 정점 색 (면 밝기) × 칸 색")
	check(m.distance_fade_mode == BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER and near(m.distance_fade_min_distance, FM.FX_NEAR_FADE[0]) and near(m.distance_fade_max_distance, FM.FX_NEAR_FADE[1]), "조각 재질: 카메라 바로 앞이면 화소를 점점이 버려 사라짐 (거리는 FX_NEAR_FADE 그대로)")
	# c6 리뷰 F1: 조각은 불투명 패스 (알파 흐림 + 깊이 쓰기 + 먼저 그리기면 안 보이는 조각이 깊이만 남겨 뒤 효과를 도려냄). 버린 화소는 깊이를 안 씀
	check(m.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED and m.depth_draw_mode == BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY and m.render_priority == 0, "조각은 불투명 (투명 %d · 깊이 %d · 순서 %d)" % [m.transparency, m.depth_draw_mode, m.render_priority])
	check(m.albedo_color.a == 1.0 and not m.no_depth_test, "조각 색 알파는 안 씀 · 깊이 검사 그대로 (연기·빛이 조각 앞뒤를 가림)")
	var probe := StandardMaterial3D.new()
	FM.near_fade(probe)
	check(probe.distance_fade_mode == BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA, "near_fade 기본은 알파 흐림")
	fx.free()


# 화면 덮기 상한: 지름 ≤ 화면 높이 × frac (그 깊이에서), 작은 것은 그대로. 카메라를 보는 고리·빛에만 (바닥에 눕힌 것·카메라 없음은 그대로)
func test_c6_screen_cap() -> void:
	check(near(FM.cap_size(10.0, 2.5, 75.0, 0.45), 0.45 * 2.0 * 2.5 * tan(deg_to_rad(37.5))), "2.5칸·75도: %s" % FM.cap_size(10.0, 2.5, 75.0, 0.45))
	check(near(FM.cap_size(10.0, 2.5, 75.0, 0.45), 1.7265, 1e-3), "2.5칸·75도 = 1.73칸")
	check(near(FM.cap_size(10.0, 7.0, 60.0, 0.45), 0.45 * 14.0 * tan(deg_to_rad(30.0))) and near(FM.cap_size(10.0, 7.0, 60.0, 0.45), 3.637, 1e-3), "7칸·60도 = 3.64칸")
	check(FM.cap_size(1.0, 2.5, 75.0, 0.45) == 1.0 and FM.cap_size(0.3, 7.0, 60.0, 0.45) == 0.3, "작은 크기는 그대로")
	check(FM.cap_size(5.0, 0.0, 75.0, 0.45) == 0.0 and FM.cap_size(5.0, -3.0, 75.0, 0.45) == 0.0, "카메라 뒤 = 0")
	check(FM.cap_size(10.0, 5.0, 75.0, 0.45) > FM.cap_size(10.0, 2.5, 75.0, 0.45) and FM.cap_size(10.0, 2.5, 90.0, 0.45) > FM.cap_size(10.0, 2.5, 75.0, 0.45), "멀수록·시야가 넓을수록 상한이 큼")
	check(FXC.SCREEN_CAP > 0.0 and FXC.SCREEN_CAP <= 0.5, "상한 %s (화면 높이의 절반 이하)" % FXC.SCREEN_CAP)
	# 효과 풀: 카메라를 보는 고리·빛에만, 바닥에 눕힌 것·카메라 없음은 그대로 (헤드리스는 MultiMesh 칸 자리를 못 읽어 크기 정하는 함수로 확인)
	var fx := Effects.new()
	var at := Vector3.ZERO
	fx.update(0.016, null)
	check(not fx._cap_on and fx._capped(40.0, at) == 40.0, "카메라가 없으면 그대로")
	var cam := Camera3D.new() # 트리 밖 카메라도 없는 것과 같음
	fx.update(0.016, cam)
	check(not fx._cap_on and fx._capped(40.0, at) == 40.0, "트리 밖 카메라면 그대로")
	cam.free()
	# 카메라가 2.5칸 앞에서 봄 (러너에선 카메라가 트리에 못 들어가 update 가 넣는 값을 손으로)
	fx._cap_on = true
	fx._cam_pos = Vector3(0, 0, 2.5)
	fx._cam_fwd = Vector3(0, 0, -1)
	fx._cam_fov = 75.0
	var cap := FM.cap_size(INF, 2.5, 75.0, FXC.SCREEN_CAP)
	check(near(fx._capped(40.0, at), cap) and near(cap, 2.5 * 2.0 * tan(deg_to_rad(37.5)) * FXC.SCREEN_CAP), "카메라를 보는 큰 효과 지름 %s = 화면 높이 × %s" % [fx._capped(40.0, at), FXC.SCREEN_CAP])
	check(fx._capped(40.0, at, true) == 40.0, "바닥에 눕힌 것은 그대로")
	check(fx._capped(0.5, at) == 0.5, "작은 효과는 그대로")
	check(near(fx._capped(40.0, Vector3(3.0, -2.0, 0.0)), cap), "깊이 (보는 방향 거리) 로 잼 — 화면 가장자리여도 같은 상한")
	check(fx._capped(40.0, Vector3(0, 0, 5.0)) == 0.0, "카메라 뒤는 0")
	fx.free()


# 머리 위 이름·% 는 효과 빛 (가산) 보다 뒤에 그려 효과와 겹쳐도 위에 보임. 체력전 HP 막대도 같은 순서
func test_c6_label_above_fx() -> void:
	var Bodies := preload("res://world/bodies.gd")
	var WC := preload("res://world/world_config.gd")
	var fx := Effects.new()
	var lab: Label3D = Bodies.make_label()
	check(lab.render_priority == WC.LABEL_PRIORITY and lab.render_priority > fx.mat.render_priority, "이름표 순서 %d > 만화 그림 %d" % [lab.render_priority, fx.mat.render_priority])
	check(lab.outline_render_priority == WC.LABEL_PRIORITY - 1 and lab.outline_render_priority > fx.mat.render_priority, "이름표 외곽선 %d 도 만화 그림 위, 글자 아래" % lab.outline_render_priority)
	check(lab.outline_render_priority > fx.chunk_mat.render_priority, "이름표가 조각 위")
	# c6 리뷰 F3: 이 풀 밖의 반투명 효과 (판 빛 5 · 바닥 표시 8 …) 도 이름표 외곽선보다 앞 순서 — 만들 수 있는 재질은 직접
	var gl = preload("res://shaders/game_light.gd").new()
	var halo: Material = (gl.get_node("Halos") as MultiMeshInstance3D).material_override
	check(halo != null and lab.outline_render_priority > halo.render_priority, "이름표가 판 빛 (%d) 위" % (halo.render_priority if halo != null else -1))
	gl.free()
	var mark: StandardMaterial3D = preload("res://world/marks.gd").flat_mat(0xffffff, 0.5)
	check(lab.outline_render_priority > mark.render_priority, "이름표가 바닥 표시 (%d) 위" % mark.render_priority)
	# 나머지 (함수 안에서 만드는 재질: 빛 터짐·블록 출렁·갈고리 호·위험 고리 …) 는 소스의 순서 값을 훑음:
	# 이름표 외곽선 (WC.LABEL_PRIORITY - 1) 보다 작거나, 이름표 위에 뜨는 표시 (머리 위 상태 글자·음표·사냥 표식 12 · 조준 표시 13) 이거나
	var above := {"res://world/body_fx.gd": [12], "res://world/shots.gd": [13]}
	var re := RegEx.create_from_string("render_priority\\s*=\\s*(-?\\d+)")
	var seen := {}
	var top := -1000
	for dir in ["res://world", "res://fx", "res://shaders", "res://chars"]:
		for f in DirAccess.get_files_at(dir):
			if not f.ends_with(".gd"):
				continue
			var path: String = dir.path_join(f)
			for hit in re.search_all(FileAccess.get_file_as_string(path)):
				var v := int(hit.get_string(1))
				seen[v] = true
				if above.get(path, []).has(v):
					check(v > WC.LABEL_PRIORITY, "%s 순서 %d 는 이름표 (%d) 위 표시" % [f, v, WC.LABEL_PRIORITY])
					continue
				top = maxi(top, v)
				check(v < WC.LABEL_PRIORITY - 1, "%s 순서 %d < 이름표 외곽선 %d" % [f, v, WC.LABEL_PRIORITY - 1])
	for v in [5, 6, 8, 12, 13]:
		check(seen.has(v), "소스에서 순서 %d 를 찾음 (훑기가 실제로 도는지)" % v)
	check(top == 8 and WC.LABEL_PRIORITY == 11, "효과 순서 최대 %d < 외곽선 %d < 이름표 %d < 위 표시 12" % [top, WC.LABEL_PRIORITY - 1, WC.LABEL_PRIORITY])
	check(lab.no_depth_test and lab.billboard == BaseMaterial3D.BILLBOARD_ENABLED and lab.fixed_size and near(lab.pixel_size, WC.LABEL_PIXEL, 1e-5) and lab.font_size == WC.LABEL_FONT[0] and lab.outline_size == WC.LABEL_FONT[1], "이름표 나머지 값은 예전 그대로")
	lab.free()
	fx.free()
	var b = Bodies.new()
	var n: Dictionary = b._make({"id": 1, "x": 0.0, "y": 0.0, "z": 0.0, "alive": true}, 0xff0000)
	check((n.label as Label3D).render_priority == WC.LABEL_PRIORITY, "몸 이름표가 make_label 을 씀")
	check((n.bar_fill as Sprite3D).render_priority == WC.LABEL_PRIORITY and (n.bar_back as Sprite3D).render_priority == WC.LABEL_PRIORITY - 1, "HP 막대: 뒤판 %d · 채움 %d" % [n.bar_back.render_priority, n.bar_fill.render_priority])
	b.free()
const RL := preload("res://world/ring_look.gd")


# 메시의 정점 색에 col 이 있는지 (정점 색은 8비트로 저장됨)
func _has_color(m: ArrayMesh, col: Color) -> bool:
	var q := 1.5 / 255.0
	for c in m.surface_get_arrays(0)[Mesh.ARRAY_COLOR]:
		if absf(c.r - col.r) <= q and absf(c.g - col.g) <= q and absf(c.b - col.b) <= q and absf(c.a - col.a) <= q:
			return true
	return false


# 메시 정점의 [가장 안 반지름, 가장 바깥 반지름] (눕힌 고리: 고도 xz)
func _radii(m: ArrayMesh) -> Array:
	var lo := INF
	var hi := 0.0
	for v in m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		var r := Vector2(v.x, v.z).length()
		lo = minf(lo, r)
		hi = maxf(hi, r)
		check(absf(v.y) < 1e-6, "고리는 바닥에 눕힘")
	return [lo, hi]


# 예고 고리 모양 (ring_look windup — 손 조준 world/hand_aim.gd 이 씀): 굵은 띠 (반지름의 20% 이상) · 흰 심 + 그 사람 색 + 잉크 테 · 수명의 75% 까지 또렷
func test_c7_windup_ring_thick() -> void:
	var G3C := preload("res://shaders/g3_config.gd")
	check(RL.band_frac("windup") >= 0.2 and near(RL.band_frac("windup"), 0.24, 1e-6), "띠 폭 ÷ 반지름 %s" % RL.band_frac("windup"))
	var color := int(C.PLAYER_PALETTE[1])
	var m: ArrayMesh = RL.mesh("windup", color)
	var rr := _radii(m)
	check(near(rr[0], 0.76, 1e-5) and near(rr[1], 1.0, 1e-5) and (rr[1] - rr[0]) / rr[1] >= 0.2, "메시 단면 %s (0.76 ~ 1.0)" % [rr])
	check(_has_color(m, Color(1, 1, 1, 1)), "흰 심")
	check(_has_color(m, Color(G3C.OUTLINE_COLOR.r, G3C.OUTLINE_COLOR.g, G3C.OUTLINE_COLOR.b, RL.INK_ALPHA)) and near(RL.INK_ALPHA, 0.6), "잉크 테 (외곽선 색, 알파 0.6)")
	check(_has_color(m, RL.tint_of(color)) and not _has_color(m, RL.tint_of(int(C.PLAYER_PALETTE[0]))), "그 사람 색 띠")
	check(_has_color(m, Color(1, 1, 1, 0)), "안쪽 끝은 투명 (부드러운 안 가장자리)")
	check(RL.tint_of(0xffffff).is_equal_approx(Color(1, 1, 1, 1)) and RL.tint_of(color).is_equal_approx(Co.color(color)), "정점 색 = 팔레트 값 그대로 (선형으로 안 바꿈 — c7-fix F2)")
	for pc in C.PLAYER_PALETTE: # 어두운 팔레트 (0x2c2c38 등) 도 제 색 그대로 고리 메시에 들어감 (선형으로 바꾸면 거의 검정이 돼 서로 안 갈림)
		check(_has_color(RL.mesh("aura", int(pc)), Co.color(int(pc))) and _has_color(RL.mesh("windup", int(pc)), Co.color(int(pc))), "팔레트 %06x 고리 색 그대로" % int(pc))
	# 띠 순서: 안 → 바깥으로 이어지고 (틈 없음) 흰 심 0.80~0.88 · 색 0.88~0.97 · 잉크 0.97~1.0
	var bands: Array = RL.LOOKS.windup.bands
	for i in bands.size() - 1:
		check(near(bands[i][1], bands[i + 1][0]), "띠 %d 와 %d 사이 틈 없음" % [i, i + 1])
	check(bands[1] == [0.80, 0.88, "core", "core"] and bands[2] == [0.88, 0.97, "tint", "tint"] and bands[3] == [0.97, 1.0, "ink", "ink"], "띠 표 %s" % [bands])
	# 곡선: 반지름 0.95 → 1.25 ease-out · 알파는 75% 까지 1, 끝에 0
	check(near(RL.windup_radius(0.0), 0.95) and near(RL.windup_radius(1.0), 1.25) and near(RL.windup_radius(2.0), 1.25), "반지름 0.95 → 1.25칸")
	check(RL.windup_radius(0.5) > (0.95 + 1.25) / 2.0 and near(RL.windup_radius(0.5), 0.95 + 0.3 * 0.75), "ease-out (절반에 이미 3/4)")
	var prev := 2.0
	for i in 21:
		var u := i / 20.0
		var a := RL.windup_alpha(u)
		check(a <= prev + 1e-9, "알파는 늘지 않음 (u=%s)" % u)
		prev = a
		if u <= 0.75:
			check(a >= 0.9, "u=%s 알파 %s (75%% 까지 또렷)" % [u, a])
	check(RL.windup_alpha(1.0) == 0.0 and near(RL.windup_alpha(0.875), 0.5), "끝에 0 (뒤 25%% 에 곧게)")


# 바닥 고리 모양 (ring_look aura — 벼락·보급이 씀): 같은 색이면 같은 메시, 흰 심 + 색 두 단
func test_c7_aura_mesh_cached() -> void:
	var m5: ArrayMesh = RL.mesh("aura", int(C.PLAYER_PALETTE[1]))
	check(m5 == RL.mesh("aura", int(C.PLAYER_PALETTE[1])) and m5 != RL.mesh("aura", int(C.PLAYER_PALETTE[3])), "같은 색이면 기억해 둔 메시")
	check(_has_color(m5, Color(1, 1, 1, 1)) and _has_color(m5, RL.tint_of(int(C.PLAYER_PALETTE[1]))), "흰 심 + 색")
	var bands: Array = RL.LOOKS.aura.bands
	check(bands.size() == 2 and bands[0][2] == "core" and bands[1][3] == "tint" and near(bands[0][1], bands[1][0]), "2단: 안 = 흰 심, 바깥 = 색 %s" % [bands])
	var rr := _radii(m5)
	check(near(RL.band_frac("aura"), 0.14, 1e-6) and near(rr[0], 0.86, 1e-5) and near(rr[1], 1.0, 1e-5), "띠 폭 = 반지름의 14%% %s" % [rr])
	check(near(RL.AURA.r, 0.58) and near(RL.AURA.alpha, 0.85), "처음 반지름 0.58칸·알파 0.85")


# 하늘 시점 생존자 삼각뿔은 이름표 위 · 조준 표시 (13) 아래 순서 (나머지 도우미는 그대로 3)

func test_c7_sky_marker_above_label() -> void:
	var WC := preload("res://world/world_config.gd")
	var sa = preload("res://world/sky_aids.gd").new()
	sa._ready()
	var order: int = (sa.cone.material_override as StandardMaterial3D).render_priority
	check(order > WC.LABEL_PRIORITY and order < 13, "삼각뿔 순서 %d (이름표 %d 위, 조준 13 아래)" % [order, WC.LABEL_PRIORITY])
	for n in [sa.ghost, sa.pillar, sa.beam]:
		check((n.material_override as StandardMaterial3D).render_priority == 3, "착지 칸·빛 기둥 순서는 그대로 3")
	sa.free()

# 새 고리 재질 모양은 판 들어올 때 미리 그려 두는 표 (warm_scan.gd STD_KEYS) 안 — 처음 쓸 때 셰이더를 안 만듦
func test_c7_ring_materials_warm() -> void:
	var WS := preload("res://world/warm_scan.gd")
	var MF := preload("res://core/mat_first.gd")
	var have := []
	for k in WS.STD_KEYS:
		have.append(MF.mat_key(WS.std_material(k)))
	var wm: StandardMaterial3D = RL.material(1.0, int(RL.WINDUP.priority))
	var am: StandardMaterial3D = RL.material(float(RL.AURA.alpha))
	check(have.has(MF.mat_key(wm)) and have.has(MF.mat_key(am)), "고리 재질 열쇠 %s 가 표준 표 안" % MF.mat_key(wm))
	check(wm.vertex_color_use_as_albedo and not wm.vertex_color_is_srgb and wm.next_pass == null and wm.distance_fade_mode == BaseMaterial3D.DISTANCE_FADE_DISABLED, "열쇠에 안 잡히는 갈래 (정점 색 sRGB·거리 흐림·덧패스) 도 표준 재질과 같음")
	check(wm.render_priority == 9 and am.render_priority == 0 and near(am.albedo_color.a, 0.85) and near(wm.albedo_color.a, 1.0), "순서·처음 알파")


# ---------- c9-u3 돌발 이벤트 세계 연출 (fx/event_fx.gd · event_fx_math.gd · event_fx_config.gd) ----------
const EFX := preload("res://fx/event_fx.gd")
const EM := preload("res://fx/event_fx_math.gd")
const EK := preload("res://fx/event_fx_config.gd")


# 판 대신: 격자와 격자 버전만 (빙판이 칸 윗면을 찾을 때 씀)

class FakeWorld extends RefCounted:
	var built_version := 1
	var g := PackedByteArray()

	func grid() -> PackedByteArray:
		return g


func _ev_state(kind, left := 3000.0, dir = null, n := 19, items := []) -> Dictionary:
	var st := {"phase": "playing", "field": {"w": n, "d": n, "h": 4}, "items": items, "lava": {"active": false, "z": -1.0}}
	if kind != null:
		st["roundEvent"] = {"kind": kind, "left": left, "dir": dir}
	return st


func _ev_shown(e) -> Dictionary: # 보이는 겹 → 인스턴스 수
	var out := {}
	for id in e.layers:
		var n: MultiMeshInstance3D = e.layers[id]
		if n.visible:
			out[id] = n.multimesh.visible_instance_count
	return out


func _ev_world(n: int) -> FakeWorld:
	var w := FakeWorld.new()
	w.g.resize(n * n * 4)
	return w


# 표에 5종 모두 있고, 종류마다 그 겹만 보임. 모르는 종류 (다른 단위의 새 이벤트 포함)·판 중 아님·끝남·방향 없는 돌풍은 인스턴스 0
func test_c9_event_fx_kinds() -> void:
	for k in ["wind", "ice", "lowgrav", "rain", "supply", "common"]:
		check(EK.EVENT_FX.has(k), "표에 %s" % k)
	check(EK.RUNNING == ["wind", "ice", "lowgrav", "rain"], "스냅샷으로 도는 종류 넷 (보급은 게임 이벤트)")
	var e = EFX.new()
	e.keep = true
	e.world = _ev_world(19)
	var f := Vector3i(19, 19, 4)
	check(_ev_shown(e).is_empty(), "처음엔 아무것도 안 보임 (평소 그리기 0)")
	for k in ["bolt", "", "supply", "meteor"]:
		e.update(0.1, null, _ev_state(k), false)
		check(_ev_shown(e).is_empty(), "모르는 종류 '%s' 는 인스턴스 0 (%s)" % [k, _ev_shown(e)])
	e.update(0.1, null, _ev_state("wind", 3000.0, {"x": 1, "y": 0}), false)
	check(_ev_shown(e) == {"wind": EM.count("wind", f, false, EK.EVENT_FX)}, "돌풍 = 바람 줄만 (%s)" % _ev_shown(e))
	e.update(0.1, null, _ev_state("lowgrav"), false)
	check(_ev_shown(e) == {"lowgrav": EM.count("lowgrav", f, false, EK.EVENT_FX)}, "저중력 = 티끌만 (%s)" % _ev_shown(e))
	e.update(0.1, null, _ev_state("rain"), false)
	check(_ev_shown(e) == {"rain": EM.count("rain", f, false, EK.EVENT_FX)}, "폭우 = 세로 줄만 (%s)" % _ev_shown(e))
	e.update(0.1, null, _ev_state("ice"), false)
	e.update(1.0, null, _ev_state("ice", 2000.0), false)
	var ice := _ev_shown(e)
	check(ice.get("ice", 0) == 19 * 19 and ice.get("glint", 0) > 0 and ice.size() == 2, "빙판 = 칸마다 판 + 반짝 줄 (%s)" % ice)
	e.update(0.1, null, _ev_state("wind", 3000.0, null), false)
	check(_ev_shown(e).is_empty(), "방향 없는 돌풍은 안 그림")
	e.update(0.1, null, _ev_state("rain", 0.0), false)
	check(_ev_shown(e).is_empty(), "남은 시간 0 이면 안 그림")
	var lobby := _ev_state("rain")
	lobby["phase"] = "lobby"
	e.update(0.1, null, lobby, false)
	check(_ev_shown(e).is_empty(), "판 중이 아니면 안 그림")
	e.update(0.1, null, _ev_state("rain"), false)
	e.update(0.1, null, _ev_state(null), false)
	check(_ev_shown(e).is_empty() and e.kind == "", "이벤트가 끝나면 (스냅샷에서 빠지면) 숨김")
	e.update(0.1, null, {}, false)
	check(_ev_shown(e).is_empty(), "방 밖 (빈 상태) 에서도 돎")
	e.free()


# 돌풍 줄은 시간이 흐르면 dir 쪽으로 감 (네 방향), 긴 축 = dir
func test_c9_wind_follows_dir() -> void:
	var w: Dictionary = EK.EVENT_FX.wind
	var f := Vector3i(19, 19, 16)
	var dt := 0.05
	for d: Vector2 in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		var a := EM.wind_rows(48, f, 1.0, d, w, 1.0)
		var b := EM.wind_rows(48, f, 1.0 + dt, d, w, 1.0)
		var moved := 0
		for i in a.size():
			var dv: Vector3 = b[i][0] - a[i][0]
			if dv.length() > 2.0: # 필드 밖으로 나가 반대편에서 다시 나옴
				continue
			var along := dv.x * d.x + dv.y * d.y
			var side := absf(dv.x * d.y - dv.y * d.x)
			if along > float(w.speed) * (1.0 - float(w.jitter)) * dt - 1e-4 and along < float(w.speed) * (1.0 + float(w.jitter)) * dt + 1e-4 and side < 1e-4 and absf(dv.z) < 1e-6:
				moved += 1
		check(moved >= 44, "방향 %s: %d/48 줄이 dir 쪽으로 %s칸/초" % [d, moved, w.speed])
		# 그리는 노드: 줄 메시의 긴 축 (X) 이 dir (고도 좌표) 과 나란함
		var e = EFX.new()
		e.keep = true
		e.update(1.0, null, _ev_state("wind", 3000.0, {"x": d.x, "y": d.y}), false)
		var axis := Co.gxyz(d.x, d.y, 0.0)
		var ok := true
		for row in e.put.wind:
			var x: Vector3 = row[0].basis.x
			if x.normalized().dot(axis) < 0.999 or x.length() < float(w.len[0]) - 1e-3 or x.length() > float(w.len[1]) + 1e-3:
				ok = false
		check(ok and e.put.wind.size() == 72 and e.layers.wind.multimesh.visible_instance_count == 72, "방향 %s: 줄의 긴 축 = dir, 길이 %s~%s" % [d, w.len[0], w.len[1]])
		e.free()
	check(EM.wind_dir({"x": 0, "y": -3}) == Vector2(0, -1) and EM.wind_dir(null) == Vector2.ZERO and EM.wind_dir({"x": 0, "y": 0}) == Vector2.ZERO, "방향 읽기")
	# 카메라 쪽으로 돌려 세움: 긴 축 그대로, 앞면 (+Z) 이 카메라 쪽, 축끼리 직각
	for cam: Vector3 in [Vector3(3, 5, 9), Vector3(-4, 0.2, 1), Vector3(0, 30, 0)]:
		var t := EM.streak_xform(Vector3(1, 2, 3), Vector3(1, 0, 0), 2.0, 0.05, cam)
		check(near(t.basis.x.x, 2.0) and near(t.basis.y.length(), 0.05) and t.basis.z.dot(cam - Vector3(1, 2, 3)) > 0.0 and absf(t.basis.x.dot(t.basis.y)) < 1e-5 and absf(t.basis.z.dot(t.basis.x)) < 1e-5, "줄 돌려 세우기 (카메라 %s)" % cam)
	check(is_finite(EM.streak_xform(Vector3.ZERO, Vector3(1, 0, 0), 2.0, 0.05, Vector3(5, 0, 0)).basis.y.x), "카메라가 긴 축 위여도 값이 깨지지 않음")


# 줄·티끌은 판 10·19 에서 필드 + 1칸 안, 개수는 표의 상한 안
func test_c9_streaks_in_field() -> void:
	var cfg: Dictionary = EK.EVENT_FX
	var w: Dictionary = cfg.wind
	var m := float(cfg.common.margin)
	check(EM.count("wind", Vector3i(10, 10, 16), false, cfg) == 40 and EM.count("wind", Vector3i(19, 19, 16), false, cfg) == 72, "돌풍 줄 수: 판 10 = 40, 판 19 = 72")
	var mid := EM.count("wind", Vector3i(14, 14, 16), false, cfg)
	check(mid > 40 and mid < 72 and EM.count("wind", Vector3i(40, 40, 16), false, cfg) == 72 and EM.count("wind", Vector3i(4, 4, 16), false, cfg) == 40, "사이는 선형 (판 14 = %d), 밖은 끝 값" % mid)
	check(EM.count("lowgrav", Vector3i(19, 19, 16), false, cfg) == 80 and EM.count("lowgrav", Vector3i(10, 10, 16), false, cfg) == 40 and EM.count("lowgrav", Vector3i(15, 15, 16), false, cfg) == 50, "티끌 수: 판 19 = 80, 넓이에 비례, 최소 40")
	check(EM.count("rain", Vector3i(10, 10, 16), false, cfg) == 40 and EM.count("rain", Vector3i(19, 19, 16), false, cfg) == 40, "세로 줄 40")
	check(EM.count("wind", Vector3i.ZERO, false, cfg) == 0 and EM.count("bolt", Vector3i(19, 19, 16), false, cfg) == 0 and EM.count("supply", Vector3i(19, 19, 16), false, cfg) == 0, "판 없음·모르는 종류는 0")
	for n: int in [10, 19]:
		var f := Vector3i(n, n, 16)
		for d: Vector2 in [Vector2(1, 0), Vector2(0, -1)]:
			var bad := 0
			var faded := 0
			for ti in 40:
				for r in EM.wind_rows(EM.count("wind", f, false, cfg), f, ti * 0.37, d, w, m):
					var c: Vector3 = r[0]
					var hx := absf(d.x) * float(r[1]) * 0.5
					var hy := absf(d.y) * float(r[1]) * 0.5
					if c.x - hx < -m - 1e-4 or c.x + hx > n + m + 1e-4 or c.y - hy < -m - 1e-4 or c.y + hy > n + m + 1e-4 or c.z < float(w.z[0]) or c.z > float(w.z[1]) or float(r[1]) < float(w.len[0]) or float(r[1]) > float(w.len[1]):
						bad += 1
					if float(r[2]) < 1.0:
						faded += 1
			check(bad == 0, "판 %d 방향 %s: 줄 전체가 필드 + %s칸 안, 높이 %s~%s (%d개 어김)" % [n, d, m, w.z[0], w.z[1], bad])
			check(faded > 0, "판 %d: 가장자리에서 흐려지는 줄이 있음 (툭 나타나지 않음)" % n)
		var g: Dictionary = cfg.lowgrav
		var rn: Dictionary = cfg.rain
		var out := 0
		for ti in 40:
			for e in EM.mote_rows(EM.count("lowgrav", f, false, cfg), f, ti * 0.9, g):
				var p: Vector3 = e[0]
				if p.x < 0.0 or p.x > n or p.y < 0.0 or p.y > n or p.z < float(g.z[0]) or p.z > float(g.z[1]) or not [0, 1].has(e[1]) or absf(float(e[3])) > float(g.sway[0]) + 1e-6:
					out += 1
			for e in EM.rain_rows(EM.count("rain", f, false, cfg), f, ti * 0.21, rn):
				var p: Vector3 = e[0]
				if p.x < 0.0 or p.x > n or p.y < 0.0 or p.y > n or p.z - float(rn.len) * 0.5 < float(rn.z[0]) - 1e-4 or p.z + float(rn.len) * 0.5 > float(rn.z[1]) + 1e-4:
					out += 1
		check(out == 0, "판 %d: 티끌·세로 줄이 필드 안 (%d개 어김)" % [n, out])
	# 티끌은 오르고 세로 줄은 내려옴
	var f19 := Vector3i(19, 19, 16)
	var up := 0
	var down := 0
	var m0 := EM.mote_rows(80, f19, 2.0, cfg.lowgrav)
	var m1 := EM.mote_rows(80, f19, 2.1, cfg.lowgrav)
	var r0 := EM.rain_rows(40, f19, 2.0, cfg.rain)
	var r1 := EM.rain_rows(40, f19, 2.02, cfg.rain)
	for i in 80:
		if m1[i][0].z > m0[i][0].z:
			up += 1
	for i in 40:
		if r1[i][0].z < r0[i][0].z:
			down += 1
	check(up >= 74 and down >= 36, "티끌은 위로 (%d/80), 세로 줄은 아래로 (%d/40)" % [up, down])
	# 높이는 그 자리 바닥 (기둥 꼭대기·위험 액체 표면) 위: 지형이 높은 맵·액체가 찬 판에서 묻히지 않음
	var f4 := Vector3i(4, 4, 4)
	var g4 := PackedByteArray()
	g4.resize(4 * 4 * 4)
	g4[(0 * 4 + 1) * 4 + 1] = 1
	g4[(1 * 4 + 1) * 4 + 1] = 1
	g4[(2 * 4 + 3) * 4 + 3] = 12 # 떠 있는 칸도 꼭대기
	var tops := EM.column_tops(g4, f4)
	check(tops.size() == 16 and tops[1 * 4 + 1] == 2 and tops[3 * 4 + 3] == 3 and tops[0] == 0, "기둥 꼭대기 표")
	check(EM.column_tops(PackedByteArray(), f4).is_empty(), "격자가 없으면 빈 표")
	check(EM.surface_at(tops, f4, 1.5, 1.2, false, 0.0) == 2.0 and EM.surface_at(tops, f4, 0.5, 0.5, false, 9.0) == 0.0 and EM.surface_at(tops, f4, 0.5, 0.5, true, 1.3) == 1.3 and EM.surface_at(tops, f4, 1.5, 1.5, true, 1.3) == 2.0, "바닥 높이 = 꼭대기, 액체가 더 높으면 그 표면")
	check(EM.surface_at(tops, f4, 4.7, 5.0, false, 0.0) == 3.0 and EM.surface_at(tops, f4, -0.9, -0.2, false, 0.0) == 0.0 and EM.surface_at(PackedInt32Array(), f4, 1.5, 1.5, false, 0.0) == 0.0, "필드 밖은 가장 가까운 가장자리 칸, 표가 없으면 0")
	check(near(EM.follow(0.0, 2.0, 0.05, 8.0), 0.8) and EM.follow(0.0, 2.0, 1.0, 8.0) == 2.0 and EM.follow(1.0, 1.0, 0.1, 8.0) == 1.0, "바닥 높이를 부드럽게 따라감")
	var e = EFX.new()
	e.keep = true
	var wd := FakeWorld.new()
	wd.g.resize(19 * 19 * 4)
	for i in 19 * 19: # 판 전체가 높이 2
		wd.g[i] = 1
		wd.g[19 * 19 + i] = 1
	e.world = wd
	var st := _ev_state("lowgrav", 3000.0)
	e.update(0.5, null, st, false)
	var lo := INF
	for row in e.put.lowgrav:
		lo = minf(lo, row[0].origin.y)
	check(lo >= 2.0, "티끌은 지형 꼭대기 위에서 오름 (가장 낮은 %s)" % lo)
	st.lava = {"active": true, "z": 3.5}
	e.update(0.1, null, st, false)
	lo = INF
	for row in e.put.lowgrav:
		lo = minf(lo, row[0].origin.y)
	check(lo >= 3.5, "액체가 차오르면 그 표면 위 (가장 낮은 %s)" % lo)
	e.update(0.1, null, _ev_state("wind", 3000.0, {"x": 1, "y": 0}), false)
	lo = INF
	for row in e.put.wind:
		lo = minf(lo, row[0].origin.y)
	check(lo >= 2.0 + float(w.z[0]) - 1e-4, "바람 줄도 지형 위 (가장 낮은 %s)" % lo)
	e.update(0.1, null, _ev_state("rain"), false)
	lo = INF
	for row in e.put.rain:
		lo = minf(lo, row[0].origin.y)
	check(lo >= 2.0 + float(cfg.rain.z[0]), "세로 줄도 지형 위 (가장 낮은 %s)" % lo)
	e.free()


# 들어올 때 0.4초·끝날 때 0.6초 동안 알파가 흐려짐. 길이는 게임 이벤트의 ms, 못 받았으면 처음 본 left
func test_c9_event_fade() -> void:
	var c: Dictionary = EK.EVENT_FX.common
	check(near(float(c.fade_in), 0.4) and near(float(c.fade_out), 0.6), "들어올 때 0.4초, 끝날 때 0.6초")
	check(EM.fade(5000.0, 5000.0, c) == 0.0 and near(EM.fade(4800.0, 5000.0, c), 0.5) and EM.fade(4600.0, 5000.0, c) == 1.0, "들어올 때 0 → 1")
	check(EM.fade(3000.0, 5000.0, c) == 1.0 and EM.fade(600.0, 5000.0, c) == 1.0 and near(EM.fade(300.0, 5000.0, c), 0.5) and EM.fade(0.0, 5000.0, c) == 0.0 and EM.fade(-5.0, 5000.0, c) == 0.0, "끝날 때 1 → 0")
	check(EM.fade(3000.0, 3000.0, c) == 0.0 and near(EM.fade(2900.0, 3000.0, c), 0.25), "도중에 들어옴 (길이 = 처음 본 left): 그때부터 들어옴")
	# 노드: 게임 이벤트가 먼저 오면 그 ms, 안 오면 처음 본 left. 스냅샷 사이엔 프레임 dt 로 줄임
	var e = EFX.new()
	e.keep = true
	e.on_round_event({"type": "roundEvent", "kind": "rain", "ms": 6000.0})
	e.update(0.0, null, _ev_state("rain", 5900.0), false)
	check(e.total == 6000.0 and e.left == 5900.0, "길이 = 게임 이벤트 ms (%s)" % e.total)
	var a0: float = e.put.rain[0][1].a + e.put.rain[1][1].a
	e.update(0.1, null, _ev_state("rain", 5900.0), false)
	check(near(e.left, 5800.0), "같은 스냅샷이면 dt 로 줄임 (%s)" % e.left)
	e.update(0.1, null, _ev_state("rain", 5600.0), false)
	check(e.left == 5600.0, "새 스냅샷이면 그 값")
	var a1: float = e.put.rain[0][1].a + e.put.rain[1][1].a
	check(a1 > a0, "들어오며 진해짐 (%s → %s)" % [a0, a1])
	e.update(0.1, null, _ev_state(null), false)
	e.update(0.1, null, _ev_state("lowgrav", 2500.0), false)
	check(e.total == 2500.0, "게임 이벤트를 못 받았으면 처음 본 left (%s)" % e.total)
	e.on_round_event({"type": "roundEvent", "kind": "lowgrav", "ms": 6000.0})
	check(e.total == 6000.0, "뒤늦게 온 게임 이벤트의 ms 로 고침")
	e.free()


# 빙판 판은 바닥 표시 아래: 띄움 < 그림자 칸 띄움, 그리는 순서 < 0 (그림자 칸 0·착지 테 1·발밑 고리 7 아래). 위험 액체에 잠긴 칸은 빠짐
func test_c9_ice_below_ground_marks() -> void:
	var WC := preload("res://world/world_config.gd")
	var ic: Dictionary = EK.EVENT_FX.ice
	var c: Dictionary = EK.EVENT_FX.common
	check(float(ic.lift) > 0.0 and float(ic.lift) + float(ic.glint.lift) < float(WC.SHADOW_LIFT), "판·반짝 줄 띄움 %s < 그림자 칸 %s" % [float(ic.lift) + float(ic.glint.lift), WC.SHADOW_LIFT])
	check(float(ic.lift) < float(WC.FOOT_RING.lift), "발밑 고리 띄움 %s 보다 아래" % WC.FOOT_RING.lift)
	check(int(c.order_floor) == -2 and int(ic.glint.order) < 0 and int(ic.glint.order) > int(c.order_floor), "판 순서 −2, 반짝 줄은 그 위·0 아래")
	check(int(c.order_air) == 3 and int(c.order_air) < int(WC.FOOT_RING.order), "줄·티끌·기둥 순서 3 (발밑 고리 %d 아래)" % WC.FOOT_RING.order)
	# 4×4×4 판: (1, 1) 기둥 높이 2, (2, 0) 높이 1, 나머지 바닥 (0)
	var f := Vector3i(4, 4, 4)
	var g := PackedByteArray()
	g.resize(4 * 4 * 4)
	g[(0 * 4 + 1) * 4 + 1] = 1
	g[(1 * 4 + 1) * 4 + 1] = 1
	g[(0 * 4 + 0) * 4 + 2] = 10
	var rows := EM.ice_cells(g, f, false, 0.0)
	var top := {}
	var sorted := true
	for i in rows.size():
		top[Vector2i(rows[i][0], rows[i][1])] = rows[i][2]
		if i > 0 and rows[i][3] < rows[i - 1][3]:
			sorted = false
	check(rows.size() == 16 and top[Vector2i(1, 1)] == 2.0 and top[Vector2i(2, 0)] == 1.0 and top[Vector2i(3, 3)] == 0.0, "칸마다 윗면 (기둥 꼭대기) 하나")
	check(sorted and near(rows[0][3], sqrt(0.5)) and near(rows.back()[3], sqrt(4.5)), "가운데에서 가까운 순서")
	var wet := EM.ice_cells(g, f, true, 0.4)
	check(wet.size() == 2, "액체 0.4: 바닥 칸 (높이 0) 은 잠겨 빠지고 단 둘만 (%d)" % wet.size())
	check(EM.ice_cells(g, f, true, 1.0).size() == 1 and EM.ice_cells(g, f, true, 2.0).is_empty(), "액체 1 → 높이 2 기둥만, 2 → 없음")
	check(EM.ice_cells(g, f, false, 5.0).size() == 16, "액체가 안 켜졌으면 높이 값은 안 봄")
	var bumped := EM.ice_cells(g, f, false, 0.0, func(cx: int, cy: int, t: int) -> float: return 0.1 if t == 2 else 0.0)
	var b_top := 0.0
	for r in bumped:
		if r[0] == 1 and r[1] == 1:
			b_top = r[2]
	check(near(b_top, 2.1), "윗면 들썩임을 따라감 (%s)" % b_top)
	check(EM.ice_cells(PackedByteArray(), f, false, 0.0).is_empty(), "격자가 아직 없으면 빈 목록")
	# 퍼짐: 0.5초에 가운데에서 바깥으로
	var far: float = rows.back()[3]
	check(EM.ice_shown(rows, EM.ice_radius(0.0, far, float(ic.spread))) == 0 and EM.ice_shown(rows, EM.ice_radius(0.25, far, float(ic.spread))) == 4 and EM.ice_shown(rows, EM.ice_radius(0.5, far, float(ic.spread))) == 16, "0초 0칸 → 0.25초 가운데 4칸 → 0.5초 전부")
	check(near(float(ic.spread), 0.5), "퍼지는 시간 0.5초")
	# 반짝 줄: 4칸 중 1칸꼴, 방향 두 가지
	var gl := 0
	var d0 := 0
	for y in 40:
		for x in 40:
			if EM.glint_at(x, y, int(ic.glint.every)):
				gl += 1
				if EM.glint_dir(x, y) == 0:
					d0 += 1
	check(gl > 300 and gl < 500 and d0 > gl * 0.35 and d0 < gl * 0.65, "반짝 줄 1600칸 중 %d칸 (4칸 중 1칸꼴), 방향 반반 (%d)" % [gl, d0])
	# 노드: 판 재질 순서·자리, 격자가 바뀌면 다시 깖
	var e = EFX.new()
	e.keep = true
	var w := FakeWorld.new()
	w.g = g
	e.world = w
	var st := {"phase": "playing", "field": {"w": 4, "d": 4, "h": 4}, "items": [], "lava": {"active": false, "z": -1.0}, "roundEvent": {"kind": "ice", "left": 5000.0, "dir": null}}
	e.update(0.0, null, st, false)
	check((e.layers.ice.material_override as StandardMaterial3D).render_priority == -2 and (e.layers.glint.material_override as StandardMaterial3D).render_priority == int(ic.glint.order), "판·반짝 줄 재질 순서")
	check(e.layers.ice.multimesh.visible_instance_count == 0, "시작 순간엔 아직 안 퍼짐")
	st.roundEvent.left = 4000.0
	e.update(1.0, null, st, false)
	var mm: MultiMesh = e.layers.ice.multimesh
	check(mm.visible_instance_count == 16, "다 퍼지면 16칸")
	var tall := false
	var sized := true
	for row in e.put.ice:
		var t: Transform3D = row[0]
		if near(t.origin.x, 1.5) and near(t.origin.z, -1.5) and near(t.origin.y, 2.0 + float(ic.lift)):
			tall = true
		if not near(t.basis.x.length(), 1.0 - float(ic.inset)) or not near(row[1].a, float(ic.alpha)):
			sized = false
	check(tall and sized and e.put.ice.size() == 16, "높이 2 기둥 위 판은 2 + 띄움, 크기 = 칸 − %s, 알파 %s" % [ic.inset, ic.alpha])
	check(near((e.layers.ice.material_override as StandardMaterial3D).albedo_color.a, 1.0), "다 들어오면 재질 알파 1")
	st.lava = {"active": true, "z": 0.5}
	e.update(0.1, null, st, false)
	check(mm.visible_instance_count == 2, "액체가 차오르면 잠긴 칸의 판이 빠짐 (%d)" % mm.visible_instance_count)
	st.lava = {"active": false, "z": -1.0}
	w.g[(2 * 4 + 1) * 4 + 1] = 1 # 블록이 쌓임 → 격자 버전이 오름
	w.built_version = 2
	e.update(0.1, null, st, false)
	var up := false
	for row in e.put.ice:
		if near(row[0].origin.y, 3.0 + float(ic.lift)):
			up = true
	check(mm.visible_instance_count == 16 and up, "격자가 바뀌면 다시 깖 (쌓인 칸 위로)")
	e.world = null
	e.update(0.1, null, st, false)
	check(_ev_shown(e).is_empty(), "판이 없으면 빙판은 안 그림")
	e.free()


# 보급: 이벤트 뒤 새로 나타난 아이템 자리만 빛 기둥, 먹히면 바로 지움, 수명이 다하면 사라짐
func test_c9_supply_new_cells() -> void:
	var s: Dictionary = EK.EVENT_FX.supply
	var old := [{"type": "bomb", "x": 1, "y": 1, "z": 0}]
	var prev := EM.item_cells(old)
	var now := old + [{"type": "speed", "x": 2, "y": 3, "z": 1}, {"type": "bomb", "x": 2, "y": 3, "z": 1}, {"type": "brick", "x": 4, "y": 0, "z": 0}]
	var fresh := EM.new_cells(prev, now)
	check(fresh.size() == 2 and fresh[0][0] == 2 and fresh[0][1] == 3 and fresh[0][2] == 1.0 and fresh[1][0] == 4 and fresh[1][1] == 0, "앞 스냅샷에 없던 자리만, 같은 자리는 한 번 (%s)" % [fresh])
	check(EM.new_cells(prev, old).is_empty() and EM.new_cells({}, null).is_empty() and EM.new_cells(prev, []).is_empty(), "새 자리가 없으면 빈 목록")
	check(near(EM.pillar_k(0.0, 4.0), 1.0) and near(EM.pillar_k(2.0, 4.0), 0.5) and EM.pillar_k(4.0, 4.0) == 0.0 and near(float(s.life), 4.0) and near(float(s.h), 6.0), "기둥 알파: 4초에 0, 높이 6칸")
	var r0: Array = EM.ring_at(0.0, s.ring)
	var r1: Array = EM.ring_at(float(s.ring.ms) / 1000.0, s.ring)
	check(near(r0[0], float(s.ring.r)) and near(r0[1], 1.0) and near(r1[0], float(s.ring.r) * float(s.ring.grow)) and r1[1] == 0.0, "고리 한 번: 커지며 사라짐")
	var e = EFX.new()
	e.keep = true
	e.update(0.1, null, _ev_state(null, 0.0, null, 19, old), false)
	e.update(0.1, null, _ev_state(null, 0.0, null, 19, now), false)
	check(_ev_shown(e).is_empty(), "보급 이벤트가 아니면 새 아이템에 기둥 없음")
	e.update(0.1, null, _ev_state(null, 0.0, null, 19, old), false)
	e.on_round_event({"type": "roundEvent", "kind": "supply", "ms": 0})
	e.update(0.0, null, _ev_state(null, 0.0, null, 19, now), false)
	check(_ev_shown(e) == {"pillar": 2, "ring": 2}, "새 자리 둘에 빛 기둥 + 고리 (%s)" % _ev_shown(e))
	var t: Transform3D = e.put.pillar[0][0]
	check(near(t.origin.x, 2.5) and near(t.origin.z, -3.5) and near(t.origin.y, 1.0 + float(s.h) * 0.5) and near(t.basis.x.length(), float(s.h)) and t.basis.x.normalized().dot(Vector3.UP) > 0.999, "기둥은 아이템 칸 가운데에서 위로 %s칸" % s.h)
	check(near(e.put.pillar[0][1].a, float(s.alpha)), "처음 알파 %s" % s.alpha)
	e.update(1.0, null, _ev_state(null, 0.0, null, 19, now), false)
	check(_ev_shown(e) == {"pillar": 2}, "고리는 한 번 (1초 뒤엔 기둥만): %s" % _ev_shown(e))
	check(near(e.put.pillar[0][1].a, float(s.alpha) * 0.75), "기둥이 흐려짐 (%s)" % e.put.pillar[0][1].a)
	e.update(0.1, null, _ev_state(null, 0.0, null, 19, old + [now[3]]), false)
	check(_ev_shown(e) == {"pillar": 1} and near(e.put.pillar[0][0].origin.x, 4.5), "먹힌 아이템의 기둥은 바로 지움")
	e.update(float(s.life), null, _ev_state(null, 0.0, null, 19, old + [now[3]]), false)
	check(_ev_shown(e).is_empty(), "수명 %s초가 지나면 사라짐" % s.life)
	# 이벤트 뒤 arm 초가 지나도록 새 아이템이 없으면 그 뒤 아이템은 보급품이 아님
	e.on_round_event({"type": "roundEvent", "kind": "supply", "ms": 0})
	e.update(float(s.arm) + 0.1, null, _ev_state(null, 0.0, null, 19, old + [now[3]]), false)
	e.update(0.1, null, _ev_state(null, 0.0, null, 19, now), false)
	check(_ev_shown(e).is_empty(), "기다리는 시간이 지난 뒤 나온 아이템엔 기둥 없음")
	e.free()


# 카메라에서 1.5 m 안의 줄·티끌·기둥은 알파 0 (눈앞을 가리지 않음)
func test_c9_near_cam_hidden() -> void:
	var c: Dictionary = EK.EVENT_FX.common
	check(near(float(c.near), 1.5), "가까운 거리 1.5")
	check(EM.near_k(0.0, c) == 0.0 and EM.near_k(1.49, c) == 0.0 and EM.near_k(1.5, c) == 0.0 and EM.near_k(1.5 + float(c.near_soft), c) == 1.0 and EM.near_k(30.0, c) == 1.0, "1.5 안은 0, 그 밖은 다시 진해짐")
	check(near(EM.seg_dist(Vector3(0, 1, 0), Vector3(-2, 0, 0), Vector3(2, 0, 0)), 1.0) and near(EM.seg_dist(Vector3(5, 0, 0), Vector3(-2, 0, 0), Vector3(2, 0, 0)), 3.0) and near(EM.seg_dist(Vector3(1, 1, 1), Vector3.ZERO, Vector3.ZERO), sqrt(3.0)), "선분까지 거리")
	check(near(EM.wide(0.05, 4.0, float(c.thin)), 0.05) and near(EM.wide(0.05, 30.0, float(c.thin)), 30.0 * float(c.thin)), "가까이선 표의 폭, 멀면 거리에 비례 (가늘어지지 않게)")
	var cam := Camera3D.new()
	for k in ["wind", "lowgrav", "rain"]:
		var e = EFX.new()
		e.keep = true
		var st := _ev_state(k, 3000.0, {"x": 1, "y": 0})
		e.on_round_event({"type": "roundEvent", "kind": k, "ms": 6000.0}) # 길이를 알려 줌 → 남은 3초는 다 들어온 뒤 (알파 1)
		e.update(1.0, null, st, false)
		var at: Vector3 = e.put[k][3][0].origin
		cam.transform = Transform3D(Basis(), at + Vector3(0.3, 0.2, 0.4))
		e.update(0.0, cam, st, false)
		var hidden := 0
		var shown := 0
		var wrong := 0
		for row in e.put[k]:
			var a: float = row[1].a
			var d := cam.transform.origin.distance_to(row[0].origin)
			if a == 0.0:
				hidden += 1
			else:
				shown += 1
				if d < float(c.near) - 1.4: # 줄은 선분 거리라 가운데는 길이 절반까지 더 멀 수 있음
					wrong += 1
		check(e.put[k][3][1].a == 0.0 and hidden >= 1 and shown > hidden and wrong == 0, "%s: 카메라 앞 인스턴스는 알파 0 (숨김 %d · 보임 %d)" % [k, hidden, shown])
		e.free()
	# 보급 빛 기둥도
	var e = EFX.new()
	e.keep = true
	var items := [{"type": "bomb", "x": 5, "y": 5, "z": 0}, {"type": "bomb", "x": 12, "y": 12, "z": 0}]
	e.update(0.1, null, _ev_state(null), false)
	e.on_round_event({"type": "roundEvent", "kind": "supply", "ms": 0})
	cam.transform = Transform3D(Basis(), Co.gxyz(5.5, 6.2, 1.4))
	e.update(0.0, cam, _ev_state(null, 0.0, null, 19, items), false)
	check(e.put.pillar.size() == 2 and e.put.pillar[0][1].a == 0.0 and e.put.pillar[1][1].a > 0.5, "눈앞의 빛 기둥은 알파 0, 먼 기둥은 그대로")
	e.free()
	cam.free()


# 그래픽 낮춤: 줄·티끌 수 × 0.4, 반짝 줄 끔. 빙판 판·빛 기둥은 그대로 (신호)
func test_c9_low_counts() -> void:
	var cfg: Dictionary = EK.EVENT_FX
	var f := Vector3i(19, 19, 4)
	check(near(float(cfg.common.low_k), 0.4), "낮춤 배율 0.4")
	check(EM.count("wind", f, true, cfg) == 29 and EM.count("lowgrav", f, true, cfg) == 32 and EM.count("rain", f, true, cfg) == 16, "낮춤 수: 돌풍 29 · 티끌 32 · 세로 줄 16")
	check(EM.count("wind", Vector3i(10, 10, 4), true, cfg) == 16 and EM.count("lowgrav", Vector3i(10, 10, 4), true, cfg) == 16, "판 10 낮춤: 돌풍 16 · 티끌 16")
	var e = EFX.new()
	e.keep = true
	e.world = _ev_world(19)
	for k in ["wind", "lowgrav", "rain"]:
		e.update(0.5, null, _ev_state(k, 3000.0, {"x": 0, "y": 1}), true)
		check(_ev_shown(e) == {k: EM.count(k, f, true, cfg)}, "낮춤 %s 인스턴스 %s" % [k, _ev_shown(e)])
	e.update(0.1, null, _ev_state("ice"), true)
	e.update(1.0, null, _ev_state("ice", 2000.0), true)
	check(_ev_shown(e) == {"ice": 361}, "낮춤 빙판: 판은 그대로, 반짝 줄 끔 (%s)" % _ev_shown(e))
	e.update(0.1, null, _ev_state("ice", 1900.0), false)
	check(_ev_shown(e).get("glint", 0) > 0, "화질을 올리면 반짝 줄이 다시 깔림")
	e.update(0.1, null, _ev_state(null), true)
	e.on_round_event({"type": "roundEvent", "kind": "supply", "ms": 0})
	e.update(0.0, null, _ev_state(null, 0.0, null, 19, [{"type": "bomb", "x": 3, "y": 3, "z": 0}]), true)
	check(_ev_shown(e) == {"pillar": 1, "ring": 1}, "낮춤 보급: 빛 기둥·고리 그대로")
	e.free()


# 재질 모양은 판 들어올 때 미리 그려 두는 표 (warm_scan.gd STD_KEYS) 안 — 이벤트가 처음 올 때 셰이더를 안 만듦
func test_c9_event_materials_std() -> void:
	var WS := preload("res://world/warm_scan.gd")
	var MF := preload("res://core/mat_first.gd")
	var have := []
	for k in WS.STD_KEYS:
		have.append(MF.mat_key(WS.std_material(k)))
	check(WS.STD_KEYS.has(EK.KEY) and EK.KEY == [0, 1, 0, 0, 0, 0, 1, 0, 0, 1, 0], "재질 열쇠가 표준 표의 줄 (정점 색 반투명)")
	var want := MF.mat_key(WS.std_material(EK.KEY))
	var e = EFX.new()
	e.keep = true
	check(e.layers.size() == 7, "겹 7개 (바람 줄·티끌·세로 줄·빙판 판·반짝 줄·빛 기둥·고리)")
	for id in e.layers:
		var n: MultiMeshInstance3D = e.layers[id]
		var m := n.material_override as StandardMaterial3D
		check(m != null and have.has(MF.mat_key(m)) and MF.mat_key(m) == want, "%s 재질 열쇠 %s 가 표준 표 안" % [id, MF.mat_key(m) if m != null else "없음"])
		check(m != null and m.next_pass == null and not m.vertex_color_is_srgb and m.distance_fade_mode == BaseMaterial3D.DISTANCE_FADE_DISABLED, "%s: 열쇠에 안 잡히는 갈래 (덧패스·정점 색 sRGB·거리 흐림) 없음" % id)
		check(n.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and not n.visible and n.multimesh.use_colors, "%s: 그림자 없음·처음엔 숨김·인스턴스 색" % id)
	# 줄 메시: 2단 (흰 심 + 바깥 색), 삼각형 수가 작음
	var w: Dictionary = EK.EVENT_FX.wind
	var wm: ArrayMesh = e.layers.wind.multimesh.mesh
	var sky := Co.color(w.color)
	check(_has_color(wm, Color(1, 1, 1, float(w.core_alpha))) and _has_color(wm, Color(sky.r, sky.g, sky.b, float(w.alpha))), "바람 줄 = 흰 심 + 연하늘")
	var r: Dictionary = EK.EVENT_FX.rain
	var G3C := preload("res://shaders/g3_config.gd")
	check(_has_color(e.layers.rain.multimesh.mesh, Color(1, 1, 1, float(r.core_alpha))) and _has_color(e.layers.rain.multimesh.mesh, Color(G3C.OUTLINE_COLOR.r, G3C.OUTLINE_COLOR.g, G3C.OUTLINE_COLOR.b, float(r.alpha))), "세로 줄 = 잉크 + 흰 심")
	check(e.layers.ring.multimesh.mesh == RL.mesh("aura", int(EK.EVENT_FX.supply.color)) and int(EK.EVENT_FX.supply.color) == int(C.GAME_LIGHT_ITEM), "보급 고리 = ring_look aura 메시 (아이템 빛 노랑)")
	var tris := 0
	for id in ["wind", "rain", "pillar", "lowgrav"]:
		tris = maxi(tris, (e.layers[id].multimesh.mesh as ArrayMesh).surface_get_array_len(0) / 3)
	check(tris <= 12, "줄·티끌 메시는 삼각형 12개 이하 (%d)" % tris)
	# 티끌 = 위 끝 마름모 (가로세로 같은 크기) + 아래로 흐려지는 꼬리
	var g: Dictionary = EK.EVENT_FX.lowgrav
	var mv: PackedVector3Array = (e.layers.lowgrav.multimesh.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var long := 1.0 + float(g.tail)
	check(mv.size() == 9 and near((mv[1].x - mv[5].x) * long, 1.0) and near(mv[0].y - mv[2].y, 1.0) and near(mv[8].x, -0.5) and near(mv[1].x, 0.5), "티끌 메시: 마름모 높이 × (1 + tail) = 폭, 꼬리 끝이 맨 아래")
	check(_has_color(e.layers.lowgrav.multimesh.mesh, Color(1, 1, 1, 0)) and _has_color(e.layers.lowgrav.multimesh.mesh, Color(1, 1, 1, float(g.tail_alpha))) and _has_color(e.layers.lowgrav.multimesh.mesh, Color.WHITE), "꼬리는 끝으로 갈수록 흐려짐")
	e.free()
