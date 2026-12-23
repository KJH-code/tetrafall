# V1 판 화면 읽힘: 어느 쪽을 보든 도시는 점 없는 2단 색, 역광 그늘에서도 제 색, 3인칭에서 앞 상대를 덜 가림. 화면으로 재는 것은 tools/read_shot.gd (기준 PR.READ 를 못 넘으면 종료 코드 1), 여기는 같은 식의 계산과 그 도구의 재기 함수
extends RefCounted

const C := preload("res://core/config.gd")
const Co := preload("res://core/coords.gd")
const PR := preload("res://core/print_config.gd")
const WC := preload("res://world/world_config.gd")
const G3 := preload("res://shaders/g3.gd")
const Cam := preload("res://world/cam_math.gd")
const CamRig := preload("res://world/cam_rig.gd")
const City := preload("res://world/roof_city.gd")
const RoofView := preload("res://world/roof_view.gd")
const World := preload("res://world/world.gd")

const COLORS := 8 # 한 판에 나오는 플레이어 색 (팔레트 앞 여덟)

var errors: Array = []


func check(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


static func _src(f: String) -> String:
	return FileAccess.get_file_as_string("res://shaders/" + f)


# ---- 셰이더와 같은 식 (sRGB)
static func dark() -> Vector3: # print_dots.gdshaderinc pr_dark
	return (Vector3(PR.SHADE.r, PR.SHADE.g, PR.SHADE.b) * float(PR.READ.shade.x)).lerp(Vector3.ONE, PR.READ.shade.y)


static func area() -> float: # 가장 어두운 면에서 밝은 점이 덮는 넓이 (pr_light)
	var r: float = PR.globals().pr_dot.y * sqrt(maxf(PR.globals().pr_tone.w, PR.READ.v_min))
	return PI * r * r


static func mul(c: Color, k: Vector3) -> Color:
	return Color(minf(c.r * k.x, 1.0), minf(c.g * k.y, 1.0), minf(c.b * k.z, 1.0))


static func shade(c: Color) -> Array: # 그늘 면: [점 사이 색, 밝은 점 색, 눈에 보이는 평균]
	var a := mul(c, dark())
	var b := mul(c, dark().lerp(PR.globals().pr_lit, PR.DOT.soft))
	return [a, b, a.lerp(b, area())]


static func city(c: Color, lit: bool) -> Color: # 도시 2단 색 (toon_common light() flat_two)
	var f: Vector2 = WC.CITY.flat
	return mul(c, Vector3.ONE * f.x if lit else dark().lerp(Vector3.ONE, 0.5) * f.y)


static func luma(c: Color) -> float:
	return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b


static func rgb(c: Color) -> Vector3:
	return Vector3(c.r, c.g, c.b)


func test_shader_constants() -> void:
	var s := _src("print_dots.gdshaderinc")
	var R: Dictionary = PR.READ
	for w in [["vec2 PR_SHADE = vec2(%s, %s);", [R.shade.x, R.shade.y]], ["float PR_V_MIN = %s;", [R.v_min]], ["vec2 PR_GRAZE = vec2(%s, %s);", [R.graze.x, R.graze.y]]]:
		var line: String = "const " + w[0] % w[1].map(func(v): return String.num(snappedf(v, 0.0001)))
		check(s.contains(line), "print_dots.gdshaderinc 에 '%s' (print_config.gd READ 와 같은 값)" % line)
	for f in ["toon_common.gdshaderinc", "floor.gdshader", "piece_common.gdshaderinc", "terrain.gdshader"]:
		check(_src(f).contains("pr_graze(dot("), f + ": 비스듬한 면은 평평한 색")


# 도시·우리 건물·먼 배경은 점 없는 2단 색, 그늘 면도 한 톤만 어둡게. 판 안 물건은 그대로 망점
func test_city_is_flat() -> void:
	var rv = RoofView.new()
	rv._build()
	for m in [rv.city, rv.body]:
		check((m.material_override as ShaderMaterial).get_shader_parameter("flat_two") == WC.CITY.flat, "%s = 2단 색" % m)
	check((rv.prop_mesh.material_override as ShaderMaterial).get_shader_parameter("flat_two") == null, "소품은 망점")
	rv.free()
	var lo := 1.0
	var hi := 0.0
	for t in [0.0, 0.1, 0.25, 0.4]: # 사람 바로 뒤에 오는 가까운·가운데 줄
		var a := luma(city(City.tone(t), true))
		var b := luma(city(City.tone(t), false))
		check(b / a > 0.6 and b / a < 0.92, "그늘 면은 한 톤만 (%.2f)" % (b / a))
		lo = minf(lo, b)
		hi = maxf(hi, a)
		for k in [true, false]: # 먹선·종이색 테 중 하나는 늘 도시와 크게 갈라짐
			var v := luma(city(City.tone(t), k))
			check(maxf(absf(v - luma(PR.INK)), absf(v - luma(PR.PAPER))) >= float(PR.READ.min_edge) * 1.5, "도시 %.2f 앞의 사람 둘레" % v)
	check(hi - lo < 0.25, "도시 밝기 폭 %.2f" % (hi - lo))


# 역광: 가장 어두운 면의 평균색도 제 색에 가장 가까움 (밝기를 맞춰서 비교), 점 사이 색도 먹빛으로 안 가라앉음
func test_colors_survive_backlight() -> void:
	check(area() >= 0.38, "그늘에서 어두운 점이 덮는 넓이 %.0f%% ≤ 62%%" % ((1.0 - area()) * 100.0))
	var base := []
	for i in COLORS:
		base.append(Co.color(C.PLAYER_PALETTE[i]))
	for i in COLORS:
		var s := shade(base[i])
		var near := -1
		var best := INF
		for j in COLORS:
			var want := shade(base[j]) # 흰색처럼 밝은 색은 밝기로, 나머지는 색으로 갈림
			var d := rgb(s[2]).distance_to(rgb(base[j]) * (luma(want[2]) / luma(base[j])))
			if d < best:
				best = d
				near = j
		check(near == i, "%d번 색 #%s 의 그늘 #%s 이 %d번 색처럼 보임" % [i + 1, base[i].to_html(false), (s[2] as Color).to_html(false), near + 1])
		if (base[i] as Color).s > 0.3:
			var dh := absf(fposmod((s[2] as Color).h - (base[i] as Color).h + 0.5, 1.0) - 0.5) * 360.0
			check(dh < 35.0, "%d번 색: 그늘에서 색상이 %.0f도 돌아감" % [i + 1, dh])
			check((s[2] as Color).s > 0.3, "%d번 색: 그늘 채도 %.2f" % [i + 1, (s[2] as Color).s])
		check(luma(s[2]) / luma(base[i]) > 0.55, "%d번 색: 그늘 밝기 %.2f배" % [i + 1, luma(s[2]) / luma(base[i])])


# 종이색 테: 먹선보다 먼저 (아래에), 먹선보다 굵게, 몸 뒤로 밀림. 끄면 없음
func test_paper_rim() -> void:
	var ink: ShaderMaterial = G3.far_outline(G3.shared_ink(PR.INK_PX.person))
	World.paper_rim(G3, true)
	var rim := ink.next_pass as ShaderMaterial
	check(rim != null and rim.get_shader_parameter("line_color") == PR.PAPER and rim.render_priority < ink.render_priority, "먹선 아래 종이색 한 겹")
	if rim != null:
		check(rim.get_shader_parameter("ink_px") > ink.get_shader_parameter("ink_px") and rim.get_shader_parameter("ink_min") > ink.get_shader_parameter("ink_min"), "먹선 밖으로 나옴")
		check(rim.get_shader_parameter("push") > 0.0 and rim.get_shader_parameter("near_cut") == ink.get_shader_parameter("near_cut"), "몸 뒤로 밀고, 가까운 몸 깎기는 먹선과 같이")
	World.paper_rim(G3, true)
	check(ink.next_pass == rim, "두 번 켜도 한 겹")
	World.paper_rim(G3, false)
	check(ink.next_pass == null and G3.far_outline(G3.shared_ink(PR.INK_PX.person), false).next_pass == null, "그래픽 낮춤이면 없음")


# 평지에서 바로 앞 1.5칸에 마주 선 상대: 화면에서 내 몸 네모가 상대 네모를 절반 넘게 안 덮음. 내 키는 화면의 22~30%
func test_third_person_shows_the_foe() -> void:
	var rig = CamRig.new()
	var flat := func(_x: float, _y: float, z: float) -> bool: return z < 0.0
	for yaw in [0.0, 0.8, -PI / 2.0]:
		var me := Vector3(7.5, 7.5, 0.0)
		var f := Vector3(cos(yaw), sin(yaw), 0.0)
		var look := {}
		rig.third_reset()
		for i in 30:
			look = {}
			rig.third_person(1.0 / 60.0, me, yaw, 0.0, flat, look)
		var a := _box(rig, look, me, f)
		var b := _box(rig, look, me + f * 1.5, f)
		var k := a.intersection(b).get_area() / b.get_area()
		check(k <= 0.5, "가림 %.0f%%" % (k * 100.0))
		check(a.size.y >= 0.22 and a.size.y <= 0.30, "내 키 화면의 %.0f%%" % (a.size.y * 100.0))
		check(a.end.y < 0.95, "발이 화면 안 %.2f" % a.end.y)
	rig.cam.free()
	rig.free()


# 쌓인 블록 (3칸 높이) 을 등져 카메라가 올라가도 내 머리·가슴은 화면 아래 칸 (HUD) 위에 있음
func test_third_person_back_to_wall() -> void:
	var rig = CamRig.new()
	for gap in [0.6, 1.5, 2.5]:
		var wall := func(x: float, _y: float, z: float) -> bool: return z < 0.0 or (x < 7.0 and z < 3.0)
		var look := {}
		rig.third_reset()
		for i in 90:
			look = {}
			rig.third_person(1.0 / 60.0, Vector3(7.0 + gap, 7.5, 0.0), 0.0, 0.0, wall, look)
		var a := _box(rig, look, Vector3(7.0 + gap, 7.5, 0.0), Vector3(1, 0, 0))
		print("   [카메라] 벽까지 %.1f칸: 카메라 %.1f칸 · 머리 %.2f" % [gap, rig.tp_dist, a.position.y])
		check(a.position.y < 0.7, "벽까지 %.1f칸 (카메라 %.1f칸): 머리 %.2f" % [gap, rig.tp_dist, a.position.y])
	rig.cam.free()
	rig.free()


# 몸 (폭 PLAYER_HALF × 2, 키 PLAYER_HEIGHT) 이 화면에서 차지하는 네모 (화면 높이 = 1)
static func _box(rig, look: Dictionary, at: Vector3, f: Vector3) -> Rect2:
	var e := Vector3(rig.eye.x, rig.eye.y, rig.eye.z)
	var d := (Vector3(look.x, look.y, look.z) - e).normalized()
	var r := Vector3(f.y, -f.x, 0.0)
	var u := r.cross(d)
	var t := 2.0 * tan(deg_to_rad(C.FOV_DEFAULT * float(Cam.TP.fov_k)) / 2.0)
	var out := Rect2()
	for i in 4:
		var v := at + r * (C.PLAYER_HALF if i & 1 else -C.PLAYER_HALF) + Vector3(0, 0, C.PLAYER_HEIGHT if i & 2 else 0.0) - e
		var p := Vector2(v.dot(r), -v.dot(u)) / v.dot(d) / t + Vector2(0.5, 0.5)
		out = Rect2(p, Vector2.ZERO) if i == 0 else out.expand(p)
	return out


# tools/read_shot.gd 의 재기: 가짜 그림 (보라 바탕 + 먹선·종이 테를 두른 빨간 네모, 오른쪽 아래는 점 찍힌 물건)
func test_read_shot_measures() -> void:
	var RS := load("res://tools/read_shot.gd")
	var img := Image.create(160, 120, false, Image.FORMAT_RGB8)
	var mask := Image.create(160, 120, false, Image.FORMAT_RGB8)
	img.fill(Color("5a4a9a"))
	mask.fill(Color8(0, 0, 255))
	var thing := Rect2i(96, 0, 64, 120)
	mask.fill_rect(thing, Color8(0, 255, 0))
	for y in 120:
		for x in range(96, 160):
			img.set_pixel(x, y, Color.WHITE if (x / 3 + y / 3) % 2 else Color.BLACK)
	for e in [[5, PR.PAPER], [3, PR.INK], [0, PR.RED]]:
		img.fill_rect(Rect2i(30, 30, 40, 60).grow(e[0]), e[1])
	mask.fill_rect(Rect2i(30, 30, 40, 60), Color8(255, 40, 0))
	var k: PackedByteArray = RS.kinds(mask)
	check(RS.count(k, 2) == 40 * 60 and RS.count(k, 20) == 96 * 120 - 40 * 60 and RS.count(k, 21) == 64 * 120, "화소 종류")
	var p: Dictionary = RS.people(img, k)
	check(p.keys() == [2] and absf(p[2].edge - (luma(PR.PAPER) - luma(Color("5a4a9a")))) < 0.02 and absf(p[2].city - p[2].edge) < 0.02, "둘레 차 %s" % [p])
	check(absf(p[2].hue - rgb(PR.RED).distance_to(rgb(Color("5a4a9a")))) < 0.02, "몸색 차 %s" % [p])
	check(RS.dots(img, k, 20).mid < 0.01 and RS.dots(img, k, 21).mid > 0.45, "점 대비: 평평한 곳 0 · 점 찍힌 곳 0.5")
	var good := {"edge": 0.4, "hue": 0.5, "city": {"mid": 0.02}, "thing": {"mid": 0.1}, "cover": 0.4, "tall": 0.29}
	check(RS.short_of(good) == [] and RS.short_of(good.merged({"edge": 0.1}, true)).size() == 1 and RS.short_of(good.merged({"city": {"mid": 0.06}}, true)).size() == 1 and RS.short_of(good.merged({"tall": 0.304}, true)).size() == 1 and RS.short_of(good.merged({"tall": 0.21}, true)).size() == 1, "기준에 못 미치면 알림")
