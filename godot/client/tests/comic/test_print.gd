# P1 인쇄 만화 화풍: 전역 값 = core/print_config.gd · 망점이 면에 붙어 있음 · 착지 채움 · 블록 칸 · 먹선 · 해 · 후처리. 화면 확인은 tools/print_shot.gd
extends RefCounted

const C := preload("res://core/config.gd")
const Co := preload("res://core/coords.gd")
const PR := preload("res://core/print_config.gd")
const G3 := preload("res://shaders/g3.gd")
const LR := preload("res://world/landing_rim.gd")
const PV := preload("res://world/pieces_view.gd")
const Post := preload("res://world/print_post.gd")

const VIEW := Vector2(1280, 720)
const SLIP_MAX := 1.5 # 연속 사진 한 장에 바닥 점이 어긋나도 되는 px

var errors: Array = []


func check(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


func _flat(v) -> Array:
	match typeof(v):
		TYPE_VECTOR3: return [v.x, v.y, v.z]
		TYPE_VECTOR4: return [v.x, v.y, v.z, v.w]
	return [v]


func test_globals_match_project() -> void:
	var want: Dictionary = PR.globals()
	var names := []
	for p in ProjectSettings.get_property_list():
		if str(p.name).begins_with("shader_globals/pr_"):
			names.append(str(p.name).get_slice("/", 1))
	names.sort()
	var keys := want.keys()
	keys.sort()
	check(names == keys, "project.godot pr_* %s = globals() %s" % [names, keys])
	for k in want:
		var have := _flat(ProjectSettings.get_setting("shader_globals/%s" % k, {}).get("value"))
		var w := _flat(want[k])
		for i in w.size():
			check(have.size() == w.size() and absf(have[i] - w[i]) < 1e-3, "%s[%d] = %s (globals() 는 %s)" % [k, i, have, w])


# ---- 망점: shaders/print_dots.gdshaderinc pr_world_rho 와 같은 식
# 화면 간격 묶음: 축마다 [2^k, f] (굵은 격자 = 정수 ÷ 2^k 는 늘 있는 점, 사이 점은 넓이 f − 1 배)
func _lattice(dx: Vector2, dy: Vector2, s: float) -> Array:
	var out := []
	for a in 2:
		var e := -0.5 * log(maxf(dx[a] * dx[a] + dy[a] * dy[a], 1e-16) * s * s) / log(2.0)
		out.append([pow(2.0, floorf(e)), pow(2.0, e - floorf(e))])
	return out


func _rho(q: Vector2, L: Array) -> float:
	var a := Vector2.ZERO
	var b := Vector2.ZERO
	for i in 2:
		var p: float = q[i] * L[i][0]
		a[i] = pow((fposmod(p + 0.5, 1.0) - 0.5) * L[i][1], 2.0)
		b[i] = pow((fposmod(p, 1.0) - 0.5) * L[i][1], 2.0)
	var g := Vector2(maxf(L[0][1] - 1.0, 1e-4), maxf(L[1][1] - 1.0, 1e-4))
	return sqrt(minf(minf(a.x + a.y, (b.x + a.y) / g.x), minf((a.x + b.y) / g.y, (b.x + b.y) / (g.x * g.y))))


func _ray(cam: Transform3D, fpx: float, px: Vector2) -> Vector2: # 화면 화소 → 바닥 (고도 x·z)
	var d := cam.basis * Vector3((px.x - VIEW.x / 2.0) / fpx, -(px.y - VIEW.y / 2.0) / fpx, -1.0)
	var p := cam.origin - d * (cam.origin.y / d.y)
	return Vector2(p.x, p.z)


func _screen(cam: Transform3D, fpx: float, q: Vector2) -> Vector2:
	var v := cam.basis.inverse() * (Vector3(q.x, 0.0, q.y) - cam.origin)
	return Vector2(VIEW.x / 2.0 - v.x / v.z * fpx, VIEW.y / 2.0 + v.y / v.z * fpx)


func _at(cam: Transform3D, fpx: float, px: Vector2) -> Array: # [바닥 자리, 그 화소의 점 격자]
	var q := _ray(cam, fpx, px)
	return [q, _lattice(_ray(cam, fpx, px + Vector2(1, 0)) - q, _ray(cam, fpx, px + Vector2(0, 1)) - q, PR.DOT.px * PR.DOT.surf)]


# 카메라를 장마다 0.5도 돌리고 0.15칸 옮긴 8장: 앞 장에서 보이던 점이 다음 장에서 그 바닥 자리 둘레 1.5px 안에 (반 넘게 자란) 점으로 있음
func test_floor_dots_stay_on_floor() -> void:
	var src := FileAccess.get_file_as_string("res://shaders/print_dots.gdshaderinc")
	for line in ["vec2 e = -0.5 * log2(max(dx * dx + dy * dy, 1e-16) * s * s);", "vec2 a = (fract(p + 0.5) - 0.5) * f;", "vec2 b = (fract(p) - 0.5) * f;", "vec2 g = max(f - 1.0, 1e-4);"]:
		check(src.contains(line), "셰이더 식이 이 테스트와 같음: " + line)
	check(FileAccess.get_file_as_string("res://shaders/floor.gdshader").contains("pr_world_rho(") and FileAccess.get_file_as_string("res://shaders/piece_common.gdshaderinc").contains("pr_world_rho("), "바닥·블록은 면에 붙은 점")
	var fpx := VIEW.y / 2.0 / tan(deg_to_rad(65.0 / 2.0))
	for start in [90.0, 47.0]: # 판 줄과 나란히 · 비스듬히
		var cams: Array[Transform3D] = []
		for i in 8:
			var yaw := deg_to_rad(start + 0.5 * i)
			var d := Vector3(cos(yaw), sin(yaw), 0.0)
			var from := Vector3(6.6, 1.2, 2.5) + (d * 0.6 + Vector3(d.y, -d.x, 0.0) * 0.8) * 0.15 * i
			cams.append(Transform3D(Basis.looking_at(Co.gpos(from + d * 6.0 - Vector3(0, 0, 2.2)) - Co.gpos(from), Vector3.UP), Co.gpos(from)))
		var worst := 0.0
		var n := 0
		var split := 0 # 격자가 한 단계 바뀐 점 (사이 점이 새 굵은 점이 되거나 그 반대)
		for i in 7:
			for py in range(330, 700, 23):
				for px in range(40, 1240, 61):
					var here := _at(cams[i], fpx, Vector2(px, py))
					var L: Array = here[1]
					var dot := Vector2(roundf(here[0].x * L[0][0]) / L[0][0], roundf(here[0].y * L[1][0]) / L[1][0])
					var want := _screen(cams[i + 1], fpx, dot)
					if not Rect2(Vector2.ZERO, VIEW).has_point(want):
						continue
					var next: Array = _at(cams[i + 1], fpx, want)[1]
					split += 1 if next[0][0] != L[0][0] or next[1][0] != L[1][0] else 0
					var best := INF
					for sx in 2: # 굵은 점 · 반 넘게 자란 사이 점 가운데 가장 가까운 것
						for sy in 2:
							if (1.0 if sx == 0 else next[0][1] - 1.0) * (1.0 if sy == 0 else next[1][1] - 1.0) < 0.5:
								continue
							var c := Vector2((roundf(dot.x * next[0][0] - sx * 0.5) + sx * 0.5) / next[0][0], (roundf(dot.y * next[1][0] - sy * 0.5) + sy * 0.5) / next[1][0])
							best = minf(best, _screen(cams[i + 1], fpx, c).distance_to(want))
					worst = maxf(worst, best)
					n += 1
		check(n > 1000 and split > 10, "잰 점 %d개 (단계가 바뀐 점 %d)" % [n, split])
		check(worst <= SLIP_MAX, "카메라 %.0f도: 바닥 점 어긋남 최대 %.2fpx ≤ %.1f" % [start, worst, SLIP_MAX])


# 점이 덮는 넓이가 격자 단계와 상관없이 같음 (멀어지며 그늘이 밝아졌다 어두워졌다 하지 않음)
func test_dot_area_steady() -> void:
	var r := 0.3
	for fx in [1.0, 1.3, 1.7, 1.99]:
		for fy in [1.0, 1.5]:
			var L := [[4.0, fx], [8.0, fy]]
			var hit := 0
			for i in 60:
				for j in 60:
					hit += 1 if _rho(Vector2((i + 0.5) / 60.0 / 4.0, (j + 0.5) / 60.0 / 8.0), L) < r else 0
			check(absf(hit / 3600.0 - PI * r * r) < 0.02, "f %.2f·%.2f 덮는 넓이 %.3f = %.3f" % [fx, fy, hit / 3600.0, PI * r * r])


func test_far_is_flat() -> void:
	var fl := func(d: float) -> float: return smoothstep(PR.DOT.fade[0], PR.DOT.fade[1], d)
	check(fl.call(22.0) == 1.0 and fl.call(8.0) == 0.0, "22칸 = 다 평평한 색, 8칸 = 다 망점 (시야각 65°)")
	for f in ["toon_common.gdshaderinc", "floor.gdshader", "piece_common.gdshaderinc", "terrain.gdshader"]:
		check(FileAccess.get_file_as_string("res://shaders/" + f).contains("pr_flat(-VERTEX.z, PROJECTION_MATRIX[1][1])"), f + ": 멀면 평평해짐")


# ---- 착지 신호
func test_landing_fill() -> void:
	for w in [[2000.0, 0.3], [1000.0, 0.6], [300.0, 0.95], [0.0, 1.0], [9000.0, 0.15], [null, 0.15]]:
		check(is_equal_approx(LR.fill(w[0]), w[1]), "남은 %s ms → 채움 %.2f (얻음 %.2f)" % [w[0], w[1], LR.fill(w[0])])
	var last := 0.0
	for t in range(4000, -1, -50):
		check(LR.fill(t) >= last, "떨어질수록 안 줄어듦 (%d ms)" % t)
		last = LR.fill(t)
	for k in [0.15, 0.3, 0.6, 0.78, 0.95]: # 반지름 → 실제로 덮는 넓이를 세어 봄
		var r := LR.radius(k)
		var hit := 0
		for i in 100:
			for j in 100:
				hit += 1 if Vector2((i + 0.5) / 100.0 - 0.5, (j + 0.5) / 100.0 - 0.5).length() < r else 0
		check(absf(hit / 10000.0 - k) < 0.01, "점 반지름 %.3f 이 덮는 넓이 %.3f = %.2f" % [r, hit / 10000.0, k])
	check(LR.radius(1.0) > sqrt(0.5), "다 차면 칸을 빈틈없이 덮음")
	check(LR.rim_width(2000.0) == PR.LAND.rim_w and LR.rim_width(null) == PR.LAND.rim_w, "멀었으면 가는 테")
	var seen := {}
	for t in range(0, int(PR.LAND.blink), 10):
		seen[LR.rim_width(t)] = true
	check(seen.size() == 2, "마지막 %d ms 는 두 굵기를 오감" % int(PR.LAND.blink))
	for k in ["a", "b"]:
		check(Co.color(PR.FLOOR[k]).get_luminance() - PR.INK.get_luminance() >= 0.25, "먹 테가 바닥 %s 에서 읽힘" % k)


func test_over_my_head() -> void:
	var sh := [[1, 1], [2, 1]]
	check(PV.warned({"alive": true, "danger": 500}) and not PV.warned({"alive": true}) and not PV.warned({"alive": false, "danger": 500}), "살아 있고 서버가 위험하다고 할 때만")
	check(PV.over_me([2, 1], {"x": 2.5, "y": 1.5}) and not PV.over_me([1, 1], {"x": 2.5, "y": 1.5}), "내가 선 칸 (%s)" % [sh])


# ---- 블록·먹선·해
func test_piece_cell() -> void:
	var m := G3.print_piece_mesh()
	var a := m.surface_get_arrays(0)
	var pos: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var nrm: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	check(m.get_surface_count() == 1 and a[Mesh.ARRAY_INDEX].size() == 36, "칸 하나 = 표면 1 · 삼각형 12")
	for i in pos.size():
		check(nrm[i].dot(pos[i].normalized()) > 0.99, "법선은 가운데에서 바깥 (먹선 껍질이 모서리에서 안 벌어짐)")
	check(G3.print_piece_mesh(true) == m, "그래픽 낮춤도 같은 칸")
	for k in PR.PIECE:
		check(G3.PIECE_COLORS[k] == PR.PIECE[k] and C.SHAPE_COLORS.has(k), "조각 %s 색" % k)
	check(PR.PIECE.size() == 7, "조각 일곱")


func test_ink_px() -> void:
	var I: Dictionary = PR.INK_PX
	check(I.person > I.piece and I.piece > I.stack and I.stack > I.prop and I.prop > I.city, "사람 > 떨어지는 블록 > 쌓인 블록 > 소품 > 도시")
	check(PR.INK_MIN.person >= 2.0, "사람은 멀어도 2px 아래로 안 가늘어짐")
	var o := G3.ink_material(I.piece)
	check(o.get_shader_parameter("ink_px") == I.piece and o.get_shader_parameter("line_color") == PR.INK, "먹선 재질 값")
	check(G3.shared_ink(I.prop) == G3.shared_ink(I.prop) and G3.shared_ink(I.prop) != G3.shared_ink(I.city), "굵기마다 하나를 나눠 씀")
	check((G3.far_outline(o) as ShaderMaterial).get_shader_parameter("ink_px") == I.person, "몸 사본은 사람 굵기")
	check((G3.toon_material(Color.RED, {"ink": I.city}).next_pass as ShaderMaterial).get_shader_parameter("ink_px") == I.city, "toon_material 의 ink")


# 앞면 (−y) 은 또렷하게 다 밝고, 왼면은 망점, 나머지 두 면은 가장 어두운 망점
func test_sun_sides() -> void:
	var s := Vector3(PR.SUN_DIR[0], PR.SUN_DIR[1], PR.SUN_DIR[2]).normalized()
	check(s.dot(Vector3(0, -1, 0)) >= PR.DOT.hard[1] and s.dot(Vector3(0, 0, 1)) >= PR.DOT.hard[1], "앞면·윗면은 다 밝음")
	var left := s.dot(Vector3(-1, 0, 0))
	check(left > PR.DOT.v_min and left < PR.DOT.hard[0], "왼면은 중간 망점 (%.2f)" % left)
	check(s.dot(Vector3(1, 0, 0)) < 0.0 and s.dot(Vector3(0, 1, 0)) < 0.0, "오른면·뒷면은 그늘")


func test_post() -> void:
	var none := PackedStringArray()
	check(Post.wanted(false, false, none) and not Post.wanted(true, false, none), "그래픽 낮춤이면 끔")
	check(Post.wanted(false, true, none) == bool(PR.POST.web), "웹은 PR.POST.web 대로")
	check(not Post.wanted(false, false, PackedStringArray(["--no-post"])), "--no-post")
	var p = Post.new()
	var now := float(Time.get_ticks_msec())
	check(p.layer < 0 and p.mis_at(now) == PR.POST.mis, "HUD 아래 · 평소 어긋남")
	p.kick(4.0, 1000.0)
	check(p.mis_at(now) > PR.POST.mis + 3.5 and is_equal_approx(p.mis_at(now + 5000.0), PR.POST.mis), "때리면 벌어졌다 돌아옴")
	p.kick(1.0, 1000.0)
	check(p.mis_at(now) > PR.POST.mis + 3.5, "작은 것이 큰 것을 안 덮음")
	p.set_on(false)
	check(not p.visible, "끄기")
	p.free()
