extends Control
var st := 0; var F: Font; var sc := "fight"; var cam: Camera3D
const INK := Color("0e0a1a")
func _draw() -> void:
	var W := size.x; var H := size.y
	if sc == "fight":
		var hit := cam.unproject_position(Vector3(0.25,1.75,0.7))
		if st != 1: _burst(hit)
		else:
			for i in 9: draw_circle(hit+Vector2.from_angle(i*0.7)*(26+(i%3)*14), 5+(i%3)*2, Color.WHITE)
	if sc != "fight": _menu(); return
	var ps := [["재혁",37,Color("e5402f"),true],["범준",124,Color("2f5fd0"),false],["봇 두부",12,Color("3fae5a"),false],["봇 만두",68,Color("f28a1e"),false]]
	for i in 4: _card(Vector2(W*0.5-430+i*220, H-104), ps[i], i)
	if st == 1:
		txt("2 : 1", Vector2(W/2,46), 34, Color("2b2f3a"), Color.TRANSPARENT, 0)
	else:
		var c := Vector2(W/2,40); poly([c+Vector2(-86,-26),c+Vector2(90,-30),c+Vector2(82,24),c+Vector2(-92,28)], Color.WHITE, 5)
		txt("2 : 1", c+Vector2(0,2), 38, INK, Color.TRANSPARENT, 0)
	# 내 스킬
	var a := Vector2(W-168,H-168)
	for k in 2:
		var q := a+Vector2(k*84,0 if k==0 else -8); var on := k==0
		if st == 1: draw_circle(q, 34, Color.WHITE); draw_circle(q, 29, Color("e5402f") if on else Color("c9ced6")); txt("F" if k==0 else "R", q, 30, Color.WHITE, Color.TRANSPARENT,0)
		else:
			poly([q+Vector2(-34,-32),q+Vector2(36,-36),q+Vector2(33,34),q+Vector2(-37,31)], Color("ffd400") if on else Color.WHITE, 5); txt("F" if k==0 else "R", q, 36, INK, Color.TRANSPARENT,0)
			if not on: _dots(Rect2(q+Vector2(-32,2),Vector2(64,28)), Color("e5402f"), 7, 2.6)
func logo(o: Vector2, fs: int) -> void:
	var cs := [Color("e5402f"),Color("f28a1e"),Color("f6c21c"),Color("3fae5a"),Color("27b3d6"),Color("2f5fd0"),Color("d6336c"),Color("e5402f"),Color("f28a1e")]
	var x := 0.0; var s := "TETRAFALL"
	for i in 9:
		var ch := s[i]; var w := F.get_string_size(ch,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x; var r: float = [-0.05,0.04,-0.03,0.05,-0.04,0.03,-0.05,0.02,0.09][i]; var dy: float = [0,-6,4,-4,5,-5,2,6,22][i]
		var c := o+Vector2(x+w*0.5,dy)
		if st != 1: txt(ch, c+Vector2(8,9), fs, INK, INK, 26, r); txt(ch, c, fs, cs[i], INK, 26, r); txt(ch, c, fs, cs[i], Color.WHITE, 9, r)
		else: txt(ch, c, fs, cs[i], Color.TRANSPARENT, 0, r)
		x += w+fs*0.035
func _menu() -> void:
	logo(Vector2(62,118), 138)
	var bs := ["방 만들기","코드로 들어가기","공개 방","연습","설정"]
	for i in 5:
		var big := i == 0; var o := Vector2(70+i*7,236+i*76.0+(16 if i>0 else 0)); var w := 330.0 if big else 290.0-(i%2)*24; var h := 74.0 if big else 58.0; var t: float = [-4,3,-2,3,-3][i]
		if st == 1:
			var sb := StyleBoxFlat.new(); sb.set_corner_radius_all(16); sb.bg_color = Color("e5402f") if big else Color.WHITE; draw_style_box(sb, Rect2(o,Vector2(w,h))); txt(bs[i], o+Vector2(w*0.5,h*0.5), 34 if big else 26, Color.WHITE if big else Color("2b2f3a")); continue
		poly([o+Vector2(8,9+t),o+Vector2(w+8,9-t),o+Vector2(w+4,h+9+t),o+Vector2(10,h+9-t)], INK, 0)
		poly([o+Vector2(0,t),o+Vector2(w,-t),o+Vector2(w-4,h+t),o+Vector2(2,h-t)], Color("ffd400") if big else Color.WHITE, 5)
		txt(bs[i], o+Vector2(w*0.5,h*0.5), 40 if big else 28, INK)
	if st != 1:
		var W := size.x; poly([Vector2(W-186,20),Vector2(W-26,14),Vector2(W-22,96),Vector2(W-182,102)], Color.WHITE, 5); txt("제 1 화", Vector2(W-104,42), 26, INK); txt("2~8명 · 옥상 대난투", Vector2(W-104,76), 16, Color("e5402f"))
func poly(p: Array, fill: Color, w := 4.0, ink := INK) -> void:
	var a := PackedVector2Array(p); draw_colored_polygon(a, fill); a.append(a[0]); a.append(a[1])
	if w > 0: draw_polyline(a, ink, w, true)
func _dots(r: Rect2, c: Color, step := 8.0, rad := 2.5) -> void:
	var y := 0
	while y*step*0.5 < r.size.y:
		var x := 0
		while (x+0.5*(y%2))*step < r.size.x: draw_circle(r.position+Vector2((x+0.5*(y%2))*step,y*step*0.5), rad*(0.3+0.7*(y*step*0.5/r.size.y)), c); x += 1
		y += 1
func txt(s: String, c: Vector2, fs: int, col: Color, out := Color.TRANSPARENT, ow := 0, rot := 0.0) -> void:
	var z := F.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs); draw_set_transform(c, rot, Vector2.ONE)
	var p := Vector2(-z.x/2, fs*0.36)
	if ow > 0: draw_string_outline(F, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ow, out)
	draw_string(F, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col); draw_set_transform(Vector2.ZERO)
func _burst(h: Vector2) -> void:
	var r := RandomNumberGenerator.new(); r.seed = 5
	for i in 40:
		var a := i*TAU/40.0+r.randf()*0.08; var d := Vector2.from_angle(a); var r0 := 190.0+r.randf()*90.0; var r1 := r0+120+r.randf()*260
		if st == 0 or i%2 == 0: draw_colored_polygon(PackedVector2Array([h+d*r0, h+d*r1+d.orthogonal()*(3+r.randf()*4), h+d*r1-d.orthogonal()*(3+r.randf()*4)]), Color(1,1,1,0.9) if st==0 else Color(1,1,1,0.75))
	for L in [[1.0,INK],[0.93,Color("ffd400") if st==0 else Color("ffffff")],[0.66,Color.WHITE if st==0 else Color("ffd400")]]:
		var p := PackedVector2Array(); r.seed = 9
		for i in 26:
			var k: float = (118.0 if i%2==0 else 66.0)*(0.85+r.randf()*0.35)*L[0]; p.append(h+Vector2(10,-92)+Vector2.from_angle(i*TAU/26.0)*Vector2(k*1.1,k*0.8))
		draw_colored_polygon(p, L[1])
	txt("퍽!", h+Vector2(14,-86), 104, Color("e5402f"), INK, 18, -0.16)
func _card(o: Vector2, d: Array, i: int) -> void:
	var pc := int(d[1]); var nc: Color = INK.lerp(Color("e5402f"), clampf(pc/110.0,0,1))
	if st == 1:
		draw_style_box(_sb(d[2]), Rect2(o,Vector2(200,72))); txt(str(pc)+"%", o+Vector2(130,40), 44, Color("2b2f3a"), Color.TRANSPARENT,0); txt(d[0], o+Vector2(48,54), 17, Color("2b2f3a")); draw_circle(o+Vector2(48,26), 17, d[2])
		return
	var t: float = [-3.0,2.0,-1.0,3.0][i]
	poly([o+Vector2(7,8+t),o+Vector2(207,8-t),o+Vector2(205,84+t),o+Vector2(9,84-t)], INK, 0)
	poly([o+Vector2(0,t),o+Vector2(200,-t),o+Vector2(198,76+t),o+Vector2(2,76-t)], Color.WHITE if not d[3] else Color("fff3b0"), 5)
	poly([o+Vector2(2,t+1),o+Vector2(74,t*0.3+1),o+Vector2(60,75-t*0.4),o+Vector2(3,75-t)], d[2], 4)
	if st == 0: _dots(Rect2(o+Vector2(8,38),Vector2(48,34)), INK, 7, 2.4)
	# 초상 자리: 눈
	for s in [0,1]: draw_circle(o+Vector2(22+s*21,34), 10 if (s==0 or pc<100) else 13, INK); draw_circle(o+Vector2(22+s*21,34), 8 if (s==0 or pc<100) else 11, Color.WHITE); draw_circle(o+Vector2(25+s*21,35), 3.5, INK)
	txt(d[0], o+Vector2(132,16), 17, INK); txt(str(pc)+"%", o+Vector2(132,48), 50, nc, Color.TRANSPARENT, 0, -0.03)
func _sb(c: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new(); s.bg_color = Color(1,1,1,0.92); s.set_corner_radius_all(18); s.border_width_bottom = 6; s.border_color = c; return s
