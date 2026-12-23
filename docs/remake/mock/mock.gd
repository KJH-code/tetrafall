extends Node3D
var st := 0
var shot := "a.png"
var scene := "fight"
var inkw := [3.2, 0.0, 2.4]
var F: Font
const P := {"I":Color("27b3d6"),"O":Color("f6c21c"),"T":Color("d6336c"),"S":Color("3fae5a"),"Z":Color("e5402f"),"L":Color("f28a1e"),"J":Color("2f5fd0")}
func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("st="): st = int(a.substr(3))
		if a.begins_with("shot="): shot = a.substr(5)
		if a.begins_with("scene="): scene = a.substr(6)
	var f1 := FontFile.new(); f1.data = FileAccess.get_file_as_bytes("../../../godot/client/assets/fonts/black-han-sans-korean.woff2")
	var f2 := FontFile.new(); f2.data = FileAccess.get_file_as_bytes("../../../godot/client/assets/fonts/black-han-sans-latin.woff2")
	f1.fallbacks = [f2]; F = f1
	_env(); _roof(); _city()
	if scene == "fight": _fight()
	else: _lineup()
	_cam()
	var cl := CanvasLayer.new(); add_child(cl)
	if st != 1:
		var r := ColorRect.new(); r.set_anchors_preset(Control.PRESET_FULL_RECT)
		var m := ShaderMaterial.new(); m.shader = load("res://post.gdshader")
		m.set_shader_parameter("mis", 2.6 if st == 0 else 0.0); m.set_shader_parameter("grain", 0.06 if st == 0 else 0.018)
		r.material = m; cl.add_child(r)
	var cl2 := CanvasLayer.new(); cl2.layer = 2; add_child(cl2)
	var ui: Control = load("res://ui.gd").new(); ui.set("st", st); ui.set("F", F); ui.set("sc", scene); ui.set("cam", get_viewport().get_camera_3d())
	ui.set_anchors_preset(Control.PRESET_FULL_RECT); cl2.add_child(ui)
	await get_tree().create_timer(0.6).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shot); print("saved ", shot); get_tree().quit()
func _env() -> void:
	var we := WorldEnvironment.new(); var e := Environment.new()
	e.background_mode = Environment.BG_SKY; var sk := Sky.new(); var sm := ShaderMaterial.new(); sm.shader = load("res://sky.gdshader")
	var pal: Array = [[Color("f2612c"),Color("ffd84a"),Color("ff8a2b")],[Color("6cc4e8"),Color("eaf6f2"),Color.WHITE],[Color("ffb52e"),Color("ffe27a"),Color("ffc23d")]][st]
	sm.set_shader_parameter("top",pal[0]); sm.set_shader_parameter("hor",pal[1]); sm.set_shader_parameter("dotc",pal[2]); sm.set_shader_parameter("mode",float(st))
	sk.sky_material = sm; e.sky = sk
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; e.ambient_light_color = shade(); e.ambient_light_energy = 1.0
	e.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	we.environment = e; add_child(we)
	var l := DirectionalLight3D.new(); l.rotation_degrees = Vector3(-46, -38, 0); l.shadow_enabled = true; l.light_energy = 1.0
	l.shadow_bias = 0.03; l.shadow_normal_bias = 1.2; l.directional_shadow_max_distance = 40.0; l.shadow_blur = 0.6 if st != 1 else 2.0
	l.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	add_child(l)
func shade() -> Color: return [Color("3b2f7a"),Color("8d9cc0"),Color("5a4f94")][st]
func mat(c: Color, o := {}) -> ShaderMaterial:
	var m := ShaderMaterial.new(); m.shader = load("res://surf.gdshader")
	m.set_shader_parameter("col", c); m.set_shader_parameter("shade", shade()); m.set_shader_parameter("mode", float(st))
	m.set_shader_parameter("dot_px", o.get("dot", 6.5 if st == 0 else 7.5)); m.set_shader_parameter("dots", o.get("dots",1.0))
	if o.has("grid"): m.set_shader_parameter("grid",1.0); m.set_shader_parameter("grid_col",o.grid)
	var w: float = o.get("ink", 1.0) * inkw[st]
	if w > 0.0:
		var k := ShaderMaterial.new(); k.shader = load("res://ink.gdshader"); k.set_shader_parameter("px", w); m.next_pass = k
	return m
func add(par: Node3D, me: Mesh, c: Color, pos := Vector3.ZERO, rot := Vector3.ZERO, sc := Vector3.ONE, o := {}) -> MeshInstance3D:
	var n := MeshInstance3D.new(); n.mesh = me; n.material_override = mat(c, o); par.add_child(n)
	n.position = pos; n.rotation_degrees = rot; n.scale = sc; return n
func box(par, c, pos, size, rot := Vector3.ZERO, o := {}) -> MeshInstance3D:
	var m := BoxMesh.new(); m.size = size; return add(par, m, c, pos, rot, Vector3.ONE, o)
func ball(par, c, pos, r, sc := Vector3.ONE, seg := 9, o := {}) -> MeshInstance3D:
	var m := SphereMesh.new(); m.radius = r; m.height = r*2; m.radial_segments = seg; m.rings = 5; return add(par, m, c, pos, Vector3.ZERO, sc, o)
func limb(par: Node3D, c: Color, a: Vector3, b: Vector3, r0: float, r1: float, seg := 7, o := {}) -> MeshInstance3D:
	var m := CylinderMesh.new(); m.bottom_radius = r0; m.top_radius = r1; m.height = a.distance_to(b); m.radial_segments = seg; m.rings = 1
	var n := add(par, m, c, (a+b)*0.5, Vector3.ZERO, Vector3.ONE, o)
	var y := (b-a).normalized(); var x := y.cross(Vector3(0.13,0.2,1)).normalized(); n.basis = Basis(x, y, x.cross(y)); return n
func piece(par: Node3D, k: String, org: Vector3, cells: Array, o := {}) -> void:
	for c in cells:
		var v: Vector3 = org + Vector3(c[0],c[1],c[2])
		box(par, P[k], v, Vector3.ONE*0.985, Vector3.ZERO, o)
		if st != 1: # 위 면 안쪽 판
			box(par, P[k].lightened(0.16), v+Vector3(0,0.48,0), Vector3(0.7,0.06,0.7), Vector3.ZERO, {"ink":0.45})
			box(par, P[k].lightened(0.10), v+Vector3(0,0,0.48), Vector3(0.7,0.7,0.06), Vector3.ZERO, {"ink":0.45})
func _roof() -> void:
	var fc: Color = [Color("e8dcc0"),Color("f3f1ea"),Color("efe3c6")][st]
	box(self, fc, Vector3(0,-0.5,-1), Vector3(12,1,12), Vector3.ZERO, {"grid":Color("6b5a7a"),"dots":0.8})
	box(self, [Color("b5482f"),Color("d9d6cc"),Color("c9553a")][st], Vector3(0,-6,-1), Vector3(11.6,10,11.6))
	for x in [-6.15,6.15]: box(self, [Color("cbb98f"),Color("ffffff"),Color("d8c79c")][st], Vector3(x,-0.1,-1), Vector3(0.3,0.5,12.6))
	# 뒤쪽 소품: 물탱크·실외기·안테나·크레인
	var g := Node3D.new(); add_child(g); g.position = Vector3(-4.6,0,-5.4)
	limb(g, Color("7d6a55"), Vector3(-0.6,0,0), Vector3(-0.6,1.2,0), .09,.09); limb(g, Color("7d6a55"), Vector3(0.6,0,0), Vector3(0.6,1.2,0), .09,.09); limb(g, Color("7d6a55"), Vector3(0,0,-0.6), Vector3(0,1.2,-0.6), .09,.09)
	limb(g, [Color("2a8fa0"),Color("58b4c4"),Color("2f97a6")][st], Vector3(0,1.2,0), Vector3(0,3.1,0), 1.05,1.05, 11); limb(g, Color("3a3350") if st!=1 else Color("e7e4dc"), Vector3(0,3.1,0), Vector3(0,3.8,0), 1.2,0.08, 11)
	for i in 2: box(self, Color("d9dde0"), Vector3(4.2+i*1.15,0.5,-6.0), Vector3(1,1,0.8)); limb(self, Color("4a4560"), Vector3(4.2+i*1.15,0.5,-5.62), Vector3(4.2+i*1.15,0.5,-5.55), 0.36,0.36,10)
	# 쌓인 블록
	piece(self,"L",Vector3(-3.5,0.5,-3.5),[[0,0,0],[1,0,0],[2,0,0],[2,1,0]])
	piece(self,"J",Vector3(3.5,0.5,-3.5),[[0,0,0],[0,1,0],[1,0,0],[0,2,0]])
	piece(self,"S",Vector3(-4.5,0.5,-1.5),[[0,0,0],[0,0,1],[0,1,0]])
	piece(self,"I",Vector3(5.5,0.5,-2.5),[[0,0,0],[0,0,1],[0,0,2],[0,0,3]])
func _city() -> void:
	var r := RandomNumberGenerator.new(); r.seed = 11
	for i in 46:
		var z := -16.0 - r.randf()*42.0; var x := (r.randf()-0.5)*90.0; var h := 6.0 + r.randf()*16.0; var w := 3.0 + r.randf()*4.0
		var t: float = clamp((-z-16.0)/42.0,0,1)
		var c: Color = [Color("35408f").lerp(Color("f08a4a"),t*0.75),Color("b9cfd8").lerp(Color("e2f0ee"),t),Color("3f6f8f").lerp(Color("f3b35c"),t*0.8)][st]
		box(self, c, Vector3(x,-9+h*0.5,z), Vector3(w,h,w), Vector3.ZERO, {"dots":0.6,"ink":0.55*(1.0-t*0.6),"dot":8.0})
		if t < 0.6:
			for k in 7: box(self, c.lerp([Color("ffd84a"),Color.WHITE,Color("ffe27a")][st],0.65), Vector3(x+(r.randi()%3-1)*w*0.27,-9+h-1.0-(r.randi()%5)*1.1,z+w*0.5+0.02), Vector3(w*0.13,0.5,0.05), Vector3.ZERO, {"ink":0.0})
	# 크레인
	var y := Color("f6b91a"); var cx := Vector3(9,-6,-20)
	limb(self, y, cx, cx+Vector3(0,16.5,0), .45,.45,4,{"ink":0.7}); limb(self, y, cx+Vector3(4,15.5,0), cx+Vector3(-13,15.5,0), .35,.25,4,{"ink":0.7}); limb(self, y, cx+Vector3(0,18.5,0), cx+Vector3(-9,15.7,0), .08,.08,4,{"ink":0.6}); limb(self, y, cx+Vector3(0,18.5,0), cx+Vector3(4,15.7,0), .08,.08,4,{"ink":0.6}); limb(self,y,cx+Vector3(0,16.5,0),cx+Vector3(0,18.6,0),.35,.1,4,{"ink":0.7})
	limb(self, Color("2a2440"), cx+Vector3(-10,15.4,0), cx+Vector3(-10,11.6,0), .05,.05,4,{"ink":0.4})
	var n := Node3D.new(); add_child(n); n.position = cx+Vector3(-10,10.4,0); n.rotation_degrees = Vector3(0,20,8); n.scale = Vector3.ONE*1.3
	piece(n,"Z",Vector3(-0.5,0,0),[[0,0,0],[1,0,0],[0,1,0],[-1,1,0]],{"ink":0.8})
func eyes(par: Node3D, c: Vector3, fwd: Vector3, gap: float, r: float, look := Vector2.ZERO, uneven := 1.0) -> void:
	var right := fwd.cross(Vector3.UP).normalized(); var up := right.cross(fwd).normalized()
	for s in [-1,1]:
		var rr: float = r*(uneven if s>0 else 1.0); var p: Vector3 = c+right*gap*s
		ball(par, Color.WHITE, p, rr, Vector3.ONE, 10, {"ink":0.8,"dots":0.0}); ball(par, Color("15101f"), p+fwd*rr*0.78+right*look.x*rr*0.4+up*look.y*rr*0.4, rr*0.42, Vector3.ONE, 7, {"ink":0.0,"dots":0.0})
const SKIN := Color("f0b48a")
func ninja(pose: Dictionary) -> Node3D: # 티셔츠 복면 + 츄리닝 + 삼선 슬리퍼
	var g := Node3D.new(); add_child(g); var c: Color = pose.get("col", Color("e5402f")); var j := Color("27305e")
	var hip: Vector3 = pose.hip; var chest: Vector3 = pose.chest; var head: Vector3 = pose.head; var fw: Vector3 = pose.fwd
	limb(g, j, hip, chest, 0.19, 0.25, 8); ball(g, j, hip, 0.2, Vector3(1,0.8,1)); ball(g, j, chest, 0.25, Vector3(1,0.7,1))
	limb(g, Color.WHITE, hip+(chest-hip)*0.98+fw*0.16, hip+(chest-hip)*0.1+fw*0.14, 0.035,0.035,4,{"ink":0.3})
	ball(g, c, head, 0.31, Vector3(1,1.08,1), 10); 
	var right := fw.cross(Vector3.UP).normalized()
	var band := ball(g, SKIN, head+fw*0.08+Vector3(0,0.03,0), 0.27, Vector3(1,0.42,1), 10, {"ink":0.6})
	eyes(g, head+fw*0.31+Vector3(0,0.04,0), fw, 0.11, 0.095, pose.get("look",Vector2(0,0)))
	# 묶은 소매 두 가닥
	var bk := head-fw*0.3; ball(g, c, bk, 0.1)
	for s in [-1,1]:
		var m: Vector3 = bk-fw*0.28+Vector3(0,0.14,0)+right*0.12*s; var e: Vector3 = m-fw*0.34+Vector3(0,0.02+0.1*s,0)+right*0.1*s
		limb(g, c, bk, m, 0.06,0.1,6); limb(g, c, m, e, 0.1,0.13,6)
	for s in ["l","r"]:
		var sg := -1.0 if s=="l" else 1.0; var sh := chest+right*0.25*sg+Vector3(0,0.05,0); var hp := hip+right*0.12*sg
		var el: Vector3 = pose["e"+s]; var ha: Vector3 = pose["h"+s]; var kn: Vector3 = pose["k"+s]; var ft: Vector3 = pose["f"+s]
		limb(g, j, sh, el, 0.1,0.085); limb(g, j, el, ha, 0.085,0.075); ball(g, j, el, 0.09); ball(g, SKIN, ha, pose.get("hs"+s,0.13), Vector3.ONE, 8)
		limb(g, j, hp, kn, 0.13,0.1); limb(g, j, kn, ft, 0.1,0.075); ball(g, j, kn, 0.1)
		var td: Vector3 = pose.get("t"+s, fw); ball(g, SKIN, ft+td*0.06, 0.1, Vector3(1,0.7,1), 7); limb(g, Color("2f5fd0"), ft-td*0.1+Vector3(0,-0.07,0), ft+td*0.24+Vector3(0,-0.07,0), 0.1,0.12,6); 
		limb(g, Color.WHITE, ft+td*0.12+right*0.1+Vector3(0,0.03,0), ft+td*0.12-right*0.1+Vector3(0,0.03,0), 0.06,0.06,6,{"ink":0.6})
	return g
func tank(xf: Transform3D, o := {}) -> Node3D: # 쓰레기통 몸 + 양동이 투구 + 뚜껑 방패 + 장화
	var g := Node3D.new(); add_child(g); g.transform = xf; var c: Color = o.get("col", Color("2f5fd0")); var tin := Color("a9b7bd")
	limb(g, tin, Vector3(0,0.5,0), Vector3(0,1.25,0), 0.46,0.56, 12)
	for y in [0.62,0.88,1.14]: limb(g, tin.darkened(0.12), Vector3(0,y,0), Vector3(0,y+0.06,0), 0.55+0.03*(y-0.6),0.55+0.03*(y-0.6), 12,{"ink":0.6})
	limb(g, c, Vector3(0,1.22,0), Vector3(0,1.36,0), 0.6,0.5, 12) # 목도리 = 플레이어 색
	limb(g, c, Vector3(0.2,1.28,-0.45), Vector3(0.55,1.0,-1.0), 0.1,0.17,6)
	var hd := Node3D.new(); g.add_child(hd); hd.position = Vector3(0,1.36,0); hd.rotation_degrees = o.get("head",Vector3.ZERO)
	ball(hd, SKIN, Vector3(0,0.16,0), 0.27)
	limb(hd, Color("e5402f") if c != Color("e5402f") else Color("f6c21c"), Vector3(0,0.12,0), Vector3(0,0.62,0), 0.4,0.3, 11); limb(hd, Color("8a2430"), Vector3(0,0.10,0), Vector3(0,0.16,0), 0.43,0.43,11,{"ink":0.8})
	limb(hd, Color("d9dde0"), Vector3(-0.42,0.2,0), Vector3(-0.2,-0.12,0.32), 0.02,0.02,5,{"ink":0.6}); limb(hd, Color("d9dde0"), Vector3(-0.2,-0.12,0.32), Vector3(0.2,-0.12,0.32), 0.02,0.02,5,{"ink":0.6}); limb(hd, Color("d9dde0"), Vector3(0.42,0.2,0), Vector3(0.2,-0.12,0.32), 0.02,0.02,5,{"ink":0.6})
	box(hd, Color("15101f"), Vector3(0,0.32,0.33), Vector3(0.5,0.2,0.1), Vector3(-10,0,0),{"ink":0.5,"dots":0.0}); eyes(hd, Vector3(0,0.33,0.385), Vector3(0,0,1), 0.115, 0.095, o.get("look",Vector2.ZERO), o.get("un",1.0))
	for s in ["l","r"]:
		var sg := 1.0 if s=="l" else -1.0; var sh := Vector3(0.54*sg,1.1,0); var el: Vector3 = o["e"+s]; var ha: Vector3 = o["h"+s]
		limb(g, SKIN, sh, el, 0.12,0.1); limb(g, SKIN, el, ha, 0.1,0.1); ball(g, SKIN, el, 0.105); ball(g, SKIN, ha, 0.17, Vector3.ONE, 8)
		var hp := Vector3(0.24*sg,0.52,0); var kn: Vector3 = o["k"+s]; var ft: Vector3 = o["f"+s]; var td: Vector3 = o.get("t"+s, Vector3(0,0,1))
		limb(g, Color("5a4a86"), hp, kn, 0.15,0.13); limb(g, Color("f6c21c"), kn, ft, 0.15,0.13); limb(g, Color("f6c21c"), ft-td*0.06, ft+td*0.24, 0.13,0.15, 7)
	var sp: Vector3 = o.hl+o.get("so",Vector3(0,0,0.14)); var d := Node3D.new(); g.add_child(d); d.position = sp; d.rotation_degrees = o.get("sr",Vector3(90,0,0))
	limb(d, tin.lightened(0.15), Vector3(0,-0.04,0), Vector3(0,0.05,0), 0.56,0.52, 14); limb(d, tin.lightened(0.05), Vector3(0,0.05,0), Vector3(0,0.13,0), 0.4,0.3, 12,{"ink":0.7}); ball(d, c, Vector3(0,0.17,0), 0.09)
	return g
func _fight() -> void:
	var N := Vector3(-1.05,0,0.5)
	ninja({"hip":N+Vector3(0.1,0.78,0),"chest":N+Vector3(0.38,1.2,0),"head":N+Vector3(0.52,1.62,0),"fwd":Vector3(1,0,0.75).normalized(),
		"er":N+Vector3(0.75,1.3,0.34),"hr":N+Vector3(1.28,1.52,0.2),"hsr":0.2,"el":N+Vector3(0.0,1.05,-0.45),"hl":N+Vector3(-0.25,1.35,-0.4),
		"kr":N+Vector3(-0.22,0.52,0.18),"fr":N+Vector3(-0.72,0.16,0.2),"kl":N+Vector3(0.52,0.6,-0.12),"fl":N+Vector3(0.55,0.13,-0.12),"look":Vector2(0.2,0)})
	var b := Basis.from_euler(Vector3(deg_to_rad(-12),deg_to_rad(-20),deg_to_rad(-52)))
	tank(Transform3D(b*1.08, Vector3(1.0,1.0,-0.2)), {"head":Vector3(-6,-8,-16),"look":Vector2(0.5,0.6),"un":1.35,
		"el":Vector3(0.95,1.35,0.25),"hl":Vector3(1.1,1.75,0.45),"er":Vector3(-0.95,1.3,0.3),"hr":Vector3(-1.2,1.7,0.5),
		"kl":Vector3(0.38,0.42,0.42),"fl":Vector3(0.52,0.2,0.85),"tl":Vector3(0,0.9,0.4),"kr":Vector3(-0.36,0.3,0.34),"fr":Vector3(-0.62,-0.1,0.6),"tr":Vector3(0,0.6,0.8),"so":Vector3(0.1,0.12,0.15),"sr":Vector3(60,0,-30)})
	piece(self,"T",Vector3(2.5,4.35,-3.5),[[0,0,0],[1,0,0],[-1,0,0],[0,0,1]])
	for c in [[0,0],[1,0],[-1,0],[0,1]]: box(self, Color("d6336c"), Vector3(2.5+c[0],0.01,-3.5+c[1]), Vector3(0.9,0.02,0.9), Vector3.ZERO, {"ink":0.0,"dots":1.0})
	# 멀리 다른 둘
	ninja({"col":Color("3fae5a"),"hip":Vector3(-3,1.75,-3.4),"chest":Vector3(-2.95,2.2,-3.4),"head":Vector3(-2.9,2.6,-3.35),"fwd":Vector3(0.6,0,1).normalized(),"er":Vector3(-2.6,2.5,-3.3),"hr":Vector3(-2.45,2.95,-3.2),"el":Vector3(-3.35,2.0,-3.3),"hl":Vector3(-3.2,1.75,-3.1),"kr":Vector3(-2.85,1.4,-3.25),"fr":Vector3(-2.85,1.13,-3.4),"kl":Vector3(-3.15,1.4,-3.25),"fl":Vector3(-3.2,1.13,-3.4)})
func _lineup() -> void:
	# 블록 단 위의 4명
	piece(self,"O",Vector3(-3.5,0.5,-1.5),[[0,0,0],[1,0,0],[0,1,0],[1,1,0]]); piece(self,"L",Vector3(2.5,0.5,-0.4),[[0,0,0],[1,0,0],[2,0,0],[2,1,0]])
	var N := Vector3(0.05,0,1.4); ninja({"hip":N+Vector3(0,0.62,0),"chest":N+Vector3(0.04,1.04,0.1),"head":N+Vector3(0.08,1.46,0.2),"fwd":Vector3(0.25,0,1).normalized(),
		"er":N+Vector3(0.42,0.86,0.25),"hr":N+Vector3(0.3,1.12,0.62),"el":N+Vector3(-0.42,0.98,0.1),"hl":N+Vector3(-0.62,1.4,0.25),"hsr":0.15,
		"kr":N+Vector3(0.36,0.42,0.32),"fr":N+Vector3(0.5,0.13,0.1),"kl":N+Vector3(-0.34,0.42,0.28),"fl":N+Vector3(-0.52,0.13,-0.05),"look":Vector2(0.2,0.1)})
	tank(Transform3D(Basis.from_euler(Vector3(0,deg_to_rad(18),0))*1.12, Vector3(-1.62,0,0.75)), {"head":Vector3(4,-6,-4),"look":Vector2(0.2,-0.2),"el":Vector3(0.85,0.85,0.15),"hl":Vector3(0.62,0.95,0.55),"er":Vector3(-0.9,1.0,0.1),"hr":Vector3(-0.72,1.5,0.3),
		"kl":Vector3(0.26,0.32,0.08),"fl":Vector3(0.28,0.1,0.05),"kr":Vector3(-0.27,0.32,0.08),"fr":Vector3(-0.3,0.1,0.05),"so":Vector3(0.02,-0.05,0.2),"sr":Vector3(84,0,8)})
	builder(Vector3(2.95,1.0,-0.3)); pirate(Vector3(1.6,0,1.15))
	piece(self,"T",Vector3(-4.5,5.6,-5),[[0,0,0],[1,0,0],[-1,0,0],[0,1,0]])
func person(g: Node3D, o: Dictionary) -> void:
	var fw: Vector3 = o.fwd; var right := fw.cross(Vector3.UP).normalized(); var tr: Color = o.pants; var top: Color = o.top
	limb(g, top, o.hip, o.chest, o.get("w0",0.24), o.get("w1",0.3), 9); ball(g, tr, o.hip, o.get("w0",0.24)*1.05, Vector3(1,0.7,1)); ball(g, top, o.chest, o.get("w1",0.3), Vector3(1,0.6,1))
	ball(g, SKIN, o.head, 0.3, Vector3(1,1.05,1), 10); eyes(g, o.head+fw*0.26+Vector3(0,0.05,0), fw, 0.115, 0.1, o.get("look",Vector2.ZERO), o.get("un",1.0))
	for s in ["l","r"]:
		var sg := -1.0 if s=="l" else 1.0; var sh: Vector3 = o.chest+right*o.get("w1",0.3)*sg; var hp: Vector3 = o.hip+right*0.14*sg
		limb(g, o.get("slv",top), sh, o["e"+s], 0.11,0.1); limb(g, SKIN, o["e"+s], o["h"+s], 0.095,0.09); ball(g, o.get("slv",top), o["e"+s], 0.105); ball(g, o.get("hand",SKIN), o["h"+s], 0.15, Vector3.ONE, 8)
		limb(g, tr, hp, o["k"+s], 0.14,0.12); limb(g, tr, o["k"+s], o["f"+s], 0.12,0.11); limb(g, o.shoe, o["f"+s]-fw*0.08+Vector3(0,-0.03,0), o["f"+s]+fw*0.24+Vector3(0,-0.03,0), 0.11,0.13,7)
func builder(b: Vector3) -> void: # 안전모 + 형광 조끼 + 큰 망치
	var g := Node3D.new(); add_child(g); var o := {"fwd":Vector3(-0.35,0,1).normalized(),"hip":b+Vector3(0,0.66,0),"chest":b+Vector3(0,1.1,0.02),"head":b+Vector3(-0.02,1.52,0.06),"w0":0.27,"w1":0.32,"top":Color("f28a1e"),"slv":Color("f3efe2"),"pants":Color("35408f"),"shoe":Color("7a4a2b"),"hand":Color("f6c21c"),"look":Vector2(-0.3,-0.1),
		"el":b+Vector3(-0.55,1.0,0.18),"hl":b+Vector3(-0.3,0.95,0.5),"er":b+Vector3(0.6,1.05,0.05),"hr":b+Vector3(0.62,1.42,0.2),"kl":b+Vector3(-0.2,0.36,0.05),"fl":b+Vector3(-0.24,0.12,0),"kr":b+Vector3(0.2,0.36,0.05),"fr":b+Vector3(0.26,0.12,0)}
	person(g,o); var h: Vector3 = o.head
	limb(g, Color("3fae5a"), h+Vector3(0,0.12,0), h+Vector3(0,0.2,0), 0.42,0.38,12); ball(g, Color("3fae5a"), h+Vector3(0,0.17,0), 0.33, Vector3(1,0.85,1),10); limb(g, Color("3fae5a").lightened(0.2), h+Vector3(0,0.42,-0.24), h+Vector3(0,0.44,0.24), 0.05,0.05,5,{"ink":0.6})
	limb(g, Color.WHITE, b+Vector3(-0.28,0.86,0.0), b+Vector3(0.28,0.86,0.02), 0.02,0.02,4,{"ink":0.0}); limb(g, Color("ffe95a"), b+Vector3(0,0.84,0.0), b+Vector3(0,0.92,0.0), 0.325,0.33,9,{"ink":0.5})
	var a := b+Vector3(0.45,0.75,0.42); var z := b+Vector3(0.8,1.95,0.05); limb(g, Color("a8703a"), a, z, 0.045,0.055,6); var d := (z-a).normalized().cross(Vector3(0.1,0,1)).normalized(); limb(g, Color("e5402f"), z-d*0.42, z+d*0.42, 0.24,0.24,8); limb(g, Color("ffd84a"), z-d*0.3, z-d*0.24, 0.255,0.255,8,{"ink":0.4}); limb(g, Color("ffd84a"), z+d*0.24, z+d*0.3, 0.255,0.255,8,{"ink":0.4})
	limb(g, Color("5a3a2a"), h+Vector3(-0.2,-0.08,0.26), h+Vector3(0.02,-0.05,0.31), 0.03,0.06,5,{"ink":0.6}); limb(g, Color("5a3a2a"), h+Vector3(0.02,-0.05,0.31), h+Vector3(0.18,-0.09,0.24), 0.06,0.03,5,{"ink":0.6})
func pirate(b: Vector3) -> void: # 신문지 해적모자 + 뚫어뻥 갈고리 + 목욕 가운
	var g := Node3D.new(); add_child(g); var o := {"fwd":Vector3(0.05,0,1).normalized(),"hip":b+Vector3(0,0.64,0),"chest":b+Vector3(-0.03,1.08,0.02),"head":b+Vector3(-0.04,1.48,0.08),"w0":0.23,"w1":0.27,"top":Color("d6336c"),"pants":Color("f3efe2"),"shoe":Color("3fae5a"),"look":Vector2(0.3,0.2),"un":1.0,
		"el":b+Vector3(-0.52,0.98,0.0),"hl":b+Vector3(-0.42,0.66,0.3),"er":b+Vector3(0.5,1.12,0.25),"hr":b+Vector3(0.62,1.42,0.62),"kl":b+Vector3(-0.2,0.38,0.1),"fl":b+Vector3(-0.24,0.12,0.02),"kr":b+Vector3(0.2,0.36,0.12),"fr":b+Vector3(0.3,0.12,0.12)}
	person(g,o); var h: Vector3 = o.head
	limb(g, Color("d6336c"), b+Vector3(0,0.3,0), b+Vector3(0,0.72,0), 0.4,0.25,9); limb(g, Color("ffe95a"), b+Vector3(0,0.7,0.0), b+Vector3(0,0.78,0.0), 0.27,0.27,9,{"ink":0.6})
	var m := PrismMesh.new(); m.size = Vector3(0.95,0.5,0.4); add(g, m, Color("ece6d6"), h+Vector3(0,0.42,0.0), Vector3(-6,0,5)); limb(g, Color("ece6d6").darkened(0.1), h+Vector3(-0.5,0.2,0), h+Vector3(0.5,0.26,0), 0.07,0.07,5,{"ink":0.8})
	for i in 3: limb(g, Color("6b6478"), h+Vector3(-0.2+i*0.03,0.32+i*0.07,0.2-i*0.03), h+Vector3(0.2-i*0.03,0.33+i*0.07,0.2-i*0.03), 0.012,0.012,4,{"ink":0.0})
	ball(g, Color("15101f"), h+Vector3(-0.115,0.05,0.34), 0.115, Vector3(1,1,0.5), 8, {"ink":0.4}); limb(g, Color("15101f"), h+Vector3(-0.3,0.14,0.14), h+Vector3(-0.1,0.07,0.32), 0.02,0.02,4,{"ink":0.0}); limb(g, Color("15101f"), h+Vector3(-0.1,0.07,0.32), h+Vector3(0.28,0.24,0.14), 0.02,0.02,4,{"ink":0.0})
	var q: Vector3 = o.hr; limb(g, Color("c98f4a"), q+Vector3(-0.1,-0.2,-0.1), q+Vector3(0.22,0.5,0.12), 0.035,0.035,6); limb(g, Color("e5402f"), q+Vector3(0.2,0.46,0.11), q+Vector3(0.3,0.68,0.17), 0.09,0.23,10); 
	var pr := q+Vector3(-0.1,-0.2,-0.1)
	for i in 9:
		var t := (i+1)/9.0; var nx: Vector3 = (q+Vector3(-0.1,-0.2,-0.1)).lerp(o.hl,t)+Vector3(0,-0.42*sin(t*PI),0.1*sin(t*PI)); limb(g, Color("2f5fd0") if i%2==0 else Color.WHITE, pr, nx, 0.03,0.03,5,{"ink":0.6}); pr = nx
func _cam() -> void:
	var c := Camera3D.new(); add_child(c); c.fov = 50; c.current = true
	if scene == "fight": c.position = Vector3(-0.6,1.3,5.4); c.look_at(Vector3(0.5,1.75,0))
	else: c.fov = 42; c.position = Vector3(-0.75,1.0,7.6); c.look_at(Vector3(-0.8,1.72,0))
