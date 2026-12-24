# 만화 글자 (F1): 맞은 자리에 별판 + '퍽!' 을 도장처럼 찍고 (0.45초), 센 타엔 집중선을 0.18초. 화면에 그림 — 3D 바로 위, 인쇄 후처리·HUD 아래라 색 어긋남·종이 알갱이를 같이 먹음.
#   pop("퍽!", 자리 (게임 좌표), "small"|"big"|"ko"|"bell", {mine, tint, fill, ms, vel, shy = 다른 글자가 있는 자리면 안 띄움}) · focus_at(자리, 세기)
# 동시에 FXC.TEXT_MAX 개까지 (내 것·큰 것이 남음). 수치 FXC.TEXT·FOCUS. 시간은 step(dt) 로만 흐름 (부르는 쪽 fx.gd)
extends CanvasLayer

const Co := preload("res://core/coords.gd")
const FXC := preload("res://fx/fx_config.gd")
const PR := preload("res://core/print_config.gd")
const ATLAS := preload("res://assets/fx/comic.png")
const FONT := "res://assets/fonts/ui_font.tres"
const FONT_PX := 96 # 글자는 이 크기로 한 번만 굽고 늘여 씀

const PLATE := """
shader_type canvas_item;
uniform vec3 ink : source_color;
uniform vec3 paper : source_color;
uniform vec3 tint : source_color;
void fragment() {
	vec4 t = texture(TEXTURE, UV);
	COLOR = vec4(ink * (1.0 - t.r - t.g) + paper * t.r + tint * t.g, t.a);
}
"""
# 집중선: 맞은 자리를 비운 채 바깥으로 굵어지는 흰 쐐기 줄 + 얇은 먹 테. 두 겹 (굵은 줄·사이 가는 줄)
const LINES := """
shader_type canvas_item;
uniform vec2 at = vec2(0.5);
uniform float grow = 1.0;
uniform float seed = 0.0;
uniform float n = 44.0;
uniform vec2 inner = vec2(0.3, 0.56);
uniform vec2 len = vec2(0.22, 0.6);
uniform float w = 0.0085;
uniform float ink_w = 0.0016;
uniform vec4 ink : source_color;
uniform vec4 paper : source_color;
vec4 rnd(float i) {
	return fract(sin(vec4(i, i + 17.3, i + 41.7, i + 73.1) * 12.9898 + seed) * 43758.5453);
}
void fragment() {
	vec2 res = 1.0 / SCREEN_PIXEL_SIZE;
	vec2 p = (UV - at) * vec2(res.x / res.y, 1.0);
	float r = length(p);
	float turn = atan(p.y, p.x) / TAU + 0.5;
	float px = 1.0 / res.y;
	float fill = 0.0;
	float edge = 0.0;
	for (int j = 0; j < 2; j++) {
		float m = j == 0 ? n : floor(n * 0.45);
		float x = turn * m;
		float id = floor(x);
		vec4 h = rnd(id + float(j) * 131.0);
		float a0 = inner.x + (inner.y - inner.x) * h.x + (1.0 - grow) * 0.25;
		float a1 = a0 + mix(len.x, len.y, h.y);
		float u = (r - a0) / (a1 - a0);
		if (h.w < 0.25 || u < 0.0 || u > 1.0) continue;
		float side = abs(x - id - 0.5 - (h.z - 0.5) * 0.4) / m * TAU * r;
		float half_w = w * (j == 0 ? 0.45 : 1.0) * u * grow * (0.6 + 0.8 * h.z);
		fill = max(fill, 1.0 - smoothstep(half_w - px * 0.7, half_w + px * 0.7, side));
		edge = max(edge, 1.0 - smoothstep(half_w + ink_w - px * 0.7, half_w + ink_w + px * 0.7, side));
	}
	COLOR = vec4(mix(ink.rgb, paper.rgb, fill), max(fill, edge));
}
"""


# 글자만 그림: 글자마다 조금씩 다르게 기울고 들썩임. 먹 테 → 먹 그림자 → 속
class Letters extends Node2D:
	var font: Font
	var txt := ""
	var ink := 12.0
	var fill := Color.WHITE
	var tilt := PackedFloat32Array()

	func _draw() -> void:
		var w := 0.0
		var ws := PackedFloat32Array()
		for c in txt:
			var cw := font.get_string_size(c, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_PX).x
			ws.append(cw)
			w += cw * FXC.TEXT_GAP
		var base := font.get_ascent(FONT_PX) * 0.5 - font.get_descent(FONT_PX) * 0.35
		for pas in 3:
			var x := -w / 2.0
			for i in txt.length():
				var t: float = tilt[i]
				draw_set_transform(Vector2(x + ws[i] / 2.0, sin(t * 3.0) * 5.0) + (Vector2(ink * 0.35, ink * 0.55) if pas == 1 else Vector2.ZERO), deg_to_rad(t))
				var p := Vector2(-ws[i] / 2.0, base)
				if pas < 2:
					draw_string_outline(font, p, txt[i], HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_PX, roundi(ink * 2.0), PR.INK)
				else:
					draw_string(font, p, txt[i], HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_PX, fill)
				x += ws[i] * FXC.TEXT_GAP
		draw_set_transform(Vector2.ZERO)


var font: Font
var slots: Array = [] # {node, plate, letters, on, text, kind, at, vel, mine, age, life, rot, k}
var rect := ColorRect.new()
var focus := {"on": false, "at": Vector3.ZERO, "age": 0.0, "ms": 180.0}
var reduced := false
var first := false # 1인칭 (fx.gd 가 넣음)
var cam: Camera3D = null
var _warm := 0
var popped := 0 # 지금까지 띄운 글자 수 (확인용)


func _init() -> void:
	name = "ComicText"
	layer = int(PR.POST.layer) - 1
	font = load(FONT)
	var lm := ShaderMaterial.new()
	lm.shader = Shader.new()
	lm.shader.code = LINES
	var F: Dictionary = FXC.FOCUS
	for pair in [["inner", Vector2(F.inner[0], F.inner[1])], ["len", Vector2(F.len[0], F.len[1])], ["n", F.n], ["w", F.w], ["ink_w", F.ink], ["ink", PR.INK], ["paper", PR.PAPER]]:
		lm.set_shader_parameter(pair[0], pair[1])
	rect.material = lm
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.visible = false
	add_child(rect)
	var ps := Shader.new()
	ps.code = PLATE
	for i in FXC.TEXT_MAX:
		var pm := ShaderMaterial.new() # 띠 색이 글자마다 달라 재질도 하나씩
		pm.shader = ps
		pm.set_shader_parameter("ink", PR.INK)
		pm.set_shader_parameter("paper", PR.PAPER)
		var n := Node2D.new()
		n.visible = false
		var pl := Sprite2D.new()
		pl.texture = ATLAS
		pl.region_enabled = true
		pl.material = pm
		n.add_child(pl)
		var le := Letters.new()
		le.font = font
		n.add_child(le)
		add_child(n)
		slots.append({"node": n, "plate": pl, "letters": le, "on": false, "text": "", "kind": "small", "at": Vector3.ZERO, "vel": Vector3.ZERO, "mine": false, "age": 0.0, "life": 0.4, "rot": 0.0, "k": 1.0})


# 자리다툼 값: 내 것 > 갈래 > 새것
static func rank(kind: String, mine: bool) -> int:
	return int(FXC.TEXT[kind].rank) + (10 if mine else 0)


func alive() -> int:
	var n := 0
	for s in slots:
		n += 1 if s.on else 0
	return n


# 띄움. 자리가 없으면 덜 중요한 것 (같으면 오래된 것) 을 밀어냄 — 새것이 가장 덜 중요하면 안 띄움
func pop(text: String, at: Vector3, kind: String, o := {}) -> void:
	if text == "" or not FXC.TEXT.has(kind):
		return
	if cam != null and cam.is_inside_tree() and cam.global_position.distance_to(Co.gpos(at)) > FXC.TEXT_FAR:
		return
	var mine: bool = o.get("mine", false)
	var best = null
	var box := _box(text, at, kind, 1.0 if mine else float(FXC.TEXT_OTHERS), mine)
	for s in slots: # 같은 자리 (판에서 가깝거나 화면에서 겹침) 면 앞 글자를 갈아치움. 여럿이면 가장 중요한 것과 다툼
		if s.on and (s.at.distance_to(at) < FXC.TEXT_NEAR or (box.has_area() and box.intersects(_box(s.text, s.at, s.kind, s.k, s.mine)))):
			if best == null or rank(s.kind, s.mine) > rank(best.kind, best.mine):
				best = s
	if o.get("shy", false) and (best != null or alive() >= slots.size()):
		return
	if best == null:
		for s in slots:
			if not s.on:
				best = s
				break
			if best == null or rank(s.kind, s.mine) < rank(best.kind, best.mine) or (rank(s.kind, s.mine) == rank(best.kind, best.mine) and s.age > best.age):
				best = s
	if best.on and rank(best.kind, best.mine) > rank(kind, mine):
		return
	if mine: # 내 글자는 한 번에 하나 (날리기 '퍽!' 뒤에 바로 '와장창!' 이 겹치지 않게)
		for s in slots:
			if s.on and s.mine and rank(s.kind, true) <= rank(kind, true):
				s.on = false
				s.node.visible = false
	var T: Dictionary = FXC.TEXT[kind]
	best.on = true
	best.text = text
	best.kind = kind
	best.at = at
	best.vel = o.get("vel", Vector3.ZERO)
	best.mine = mine
	best.age = 0.0
	best.life = float(o.get("ms", T.ms)) / 1000.0
	best.rot = deg_to_rad(randf_range(FXC.TEXT_TILT[0], FXC.TEXT_TILT[1]))
	best.k = 1.0 if mine else float(FXC.TEXT_OTHERS)
	best.node.z_index = 1 if mine else 0 # 내 글자가 남의 글자 위
	var le: Letters = best.letters
	le.txt = text
	le.ink = float(T.ink)
	le.fill = Co.color(int(o.get("fill", T.fill)))
	le.tilt.resize(text.length())
	for i in text.length():
		le.tilt[i] = (-1.0 if i % 2 else 1.0) * randf_range(1.5, 5.0)
	le.queue_redraw()
	(best.plate as Sprite2D).visible = T.plate > 0.0
	((best.plate as Sprite2D).material as ShaderMaterial).set_shader_parameter("tint", Co.color(int(o.get("tint", T.tint))))
	popped += 1
	_place(best)


# 집중선 (움직임 줄이기면 없음)
func focus_at(at: Vector3, ms: float = FXC.FOCUS.ms) -> void:
	if reduced:
		return
	focus = {"on": true, "at": at, "age": 0.0, "ms": ms}
	(rect.material as ShaderMaterial).set_shader_parameter("seed", randf() * 100.0)
	_place_focus()


func clear() -> void:
	for s in slots:
		s.on = false
		s.node.visible = false
	focus.on = false
	rect.visible = false


# 셰이더 미리 짓기: 켜고 처음 세 프레임 동안 점만 한 크기로 그려 둠 (첫 '퍽!' 에서 멈칫하지 않게)
func _warm_step() -> void:
	_warm += 1
	var n: Node2D = slots[0].node
	if _warm == 1 and not slots[0].on:
		slots[0].letters.txt = "!"
		slots[0].letters.tilt.resize(1)
		slots[0].letters.queue_redraw()
		slots[0].plate.region_rect = Rect2(0, 0, 8, 8)
		n.position = Vector2(2, 2)
		n.scale = Vector2.ONE * 0.01
		n.visible = true
		(rect.material as ShaderMaterial).set_shader_parameter("grow", 0.0)
		rect.visible = true
	elif _warm == 4:
		n.visible = n.visible and slots[0].on
		rect.visible = focus.on


func step(dt: float) -> void:
	if _warm < 4 and is_inside_tree():
		_warm_step()
	for s in slots:
		if not s.on:
			continue
		s.age += dt
		s.at += s.vel * dt
		if s.age >= s.life:
			s.on = false
			s.node.visible = false
			continue
		_place(s)
	if focus.on:
		focus.age += dt * 1000.0
		if focus.age >= focus.ms or reduced:
			focus.on = false
			rect.visible = false
		else:
			_place_focus()


func _screen() -> Vector2:
	return get_viewport().get_visible_rect().size if is_inside_tree() else Vector2(1280, 720)


# 찍히는 크기: over 배로 나타나 in_ms 에 1 로 내려앉고 (살짝 눌림), 끝 out_ms 에 조금 줄다가 뚝 사라짐 (작아진 찌꺼기가 안 남게)
static func scale_at(age_ms: float, life_ms: float, T: Dictionary) -> float:
	var k := 1.0
	if age_ms < T.in_ms:
		k = lerpf(T.over, 0.94, age_ms / T.in_ms)
	elif age_ms < T.in_ms * 2.0:
		k = lerpf(0.94, 1.0, age_ms / T.in_ms - 1.0)
	var left := life_ms - age_ms
	return k * (lerpf(0.72, 1.0, clampf(left / T.out_ms, 0.0, 1.0)) if left > 0.0 else 0.0)


# 카메라 뒤에 있는 것의 화면 자리: 왼쪽·오른쪽 끝 (자르기는 _place)
static func behind_spot(local: Vector3, vs: Vector2) -> Vector2:
	return Vector2(vs.x if local.x >= 0.0 else 0.0, vs.y * 0.42)


# 글자 (별판까지) 가 덮는 화면 네모 (화면 안으로 자른 자리). 카메라가 없거나 등 뒤의 남의 글자면 빈 네모
func _box(text: String, at: Vector3, kind: String, k: float, mine: bool) -> Rect2:
	if cam == null or not cam.is_inside_tree():
		return Rect2()
	var gp := Co.gpos(at)
	var behind := cam.is_position_behind(gp)
	if behind and not mine:
		return Rect2()
	var T: Dictionary = FXC.TEXT[kind]
	var vs := _screen()
	var px := _px(T, k, cam.global_position.distance_to(gp))
	var plate: float = float(T.plate) * FXC.TEXT_BOX
	var size := Vector2(maxf(text.length() * FXC.TEXT_GAP * 0.9, plate * maxf(1.0, text.length() * 0.36)), maxf(1.0, plate)) * px
	var mid := cam.unproject_position(gp) - Vector2(0, px * float(T.up)) if not behind else behind_spot(cam.global_transform.affine_inverse() * gp, vs)
	var pad := (size * 0.5 + Vector2.ONE * vs.y * FXC.TEXT_EDGE).min(vs * 0.5)
	mid = mid.clamp(pad, vs - pad)
	return Rect2((aside(mid, size, vs) if first else mid) - size * 0.5, size)


# 조준점 둘레를 덮는 글자는 덜 움직이는 쪽 (위 또는 제 쪽 옆) 으로 비킴
static func aside(mid: Vector2, size: Vector2, vs: Vector2) -> Vector2:
	var need := size * 0.5 + Vector2.ONE * vs.y * float(FXC.TEXT_FIRST.clear)
	var d := mid - vs * 0.5
	if absf(d.x) >= need.x or absf(d.y) >= need.y:
		return mid
	if need.y + size.y * 0.5 <= vs.y * 0.5 and d.y + need.y <= need.x - absf(d.x):
		d.y = -need.y
	else:
		d.x = need.x if d.x >= 0.0 else -need.x
	return vs * 0.5 + d


# 화면에 찍히는 글자 높이 (화면 px): 거리 (칸) 배율까지
func _px(T: Dictionary, k: float, dist: float) -> float:
	var D: Dictionary = FXC.TEXT_DIST
	return float(T.px) * _screen().y / 720.0 * k * clampf(float(D.ref) / maxf(dist, 0.1), D.min, D.max) * (float(FXC.TEXT_FIRST.k) if first else 1.0)


func _place(s: Dictionary) -> void:
	var n: Node2D = s.node
	if cam == null or not cam.is_inside_tree():
		return
	var gp := Co.gpos(s.at)
	var behind := cam.is_position_behind(gp)
	n.visible = not behind or s.mine # 내 것은 등 뒤에서 맞아도 화면 끝에 보임 (맞은 쪽)
	if not n.visible:
		return
	var T: Dictionary = FXC.TEXT[s.kind]
	var box := _box(s.text, s.at, s.kind, s.k, s.mine)
	var k := _px(T, s.k, cam.global_position.distance_to(gp)) / FONT_PX
	n.position = box.get_center()
	n.rotation = s.rot
	n.scale = Vector2.ONE * k * scale_at(s.age * 1000.0, s.life * 1000.0, T)
	if T.plate > 0.0:
		var pl: Sprite2D = s.plate
		var c: Array = FXC.CELLS["plate_a" if int(s.age * 1000.0 / FXC.TEXT_BOIL_MS) % 2 == 0 else "plate_b"]
		var u := ATLAS.get_width() / 8.0
		pl.region_rect = Rect2(c[0] * u, c[1] * u, c[2] * u, c[2] * u)
		var wide := maxf(1.0, s.text.length() * 0.36) # 긴 낱말이면 별판을 옆으로 늘임
		pl.scale = Vector2(wide, 1.0) * FONT_PX * float(T.plate) / (c[2] * u)


func _place_focus() -> void:
	if cam == null or not cam.is_inside_tree():
		return
	var gp := Co.gpos(focus.at)
	rect.visible = true
	var vs := _screen()
	var t: float = focus.age / focus.ms
	var m := rect.material as ShaderMaterial
	var at := cam.unproject_position(gp) / vs if not cam.is_position_behind(gp) else Vector2(0.5, 0.5)
	m.set_shader_parameter("at", at.clamp(Vector2(0.15, 0.15), Vector2(0.85, 0.85)))
	var inner: Array = FXC.TEXT_FIRST.inner if first else FXC.FOCUS.inner
	m.set_shader_parameter("inner", Vector2(inner[0], inner[1]))
	m.set_shader_parameter("grow", 1.0 - t * t * t)
