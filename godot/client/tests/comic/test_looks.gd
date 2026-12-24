# K1 꾸미기: 모자 10개가 몸 메시에 구워짐 (그리기 수 그대로) · 냄비·왕관이 덮음 · 출렁임 · 받기 규칙 · 저장 · 꾸미기 화면이 보내는 것.
extends RefCounted

const Body := preload("res://chars/body.gd")
const Cast := preload("res://chars/cast.gd")
const CK := preload("res://chars/cast_config.gd")
const Hats := preload("res://chars/hats.gd")
const CM := preload("res://chars/cast_moves.gd")
const Awards := preload("res://ui/awards_calc.gd")
const Prefs := preload("res://ui/ui_prefs.gd")

const HAT_TRIS := 1100 # 모자 하나의 삼각형 (8명이 다 써도 1만 아래)
const NO_ID := 1000000

var errors: Array = []


func check(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


static func make(look: String):
	var b = Body.new()
	b.build(look, Color(0.2, 0.4, 0.9))
	return b


static func drawn_meshes(b) -> Array: # [메시 수, 삼각형]
	var o := [0, 0]
	for mi in b.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh != null and mi.layers != 0 and mi.visible:
			o[0] += 1
			o[1] += mi.mesh.get_faces().size() / 3
	return o


# i 번째 프레임 (16 ms) 자세. more = 가짜 스냅샷에 더할 칸
static func step(b, i: int, more := {}) -> void:
	var p := {"id": NO_ID, "alive": true, "x": 0.0, "y": 0.0, "z": 0.0, "yaw": 0.0, "noIdle": true}
	p.merge(more, true)
	b.pose(p, i * 16.0)


func test_every_hat_is_baked_into_the_body_mesh() -> void:
	check(Hats.HATS.size() == 10 and Hats.POSES.size() == 4, "모자 10 · 자세 4")
	for ch in CK.CHARS:
		var bare = make(ch)
		var n: Array = drawn_meshes(bare)
		check(bare.chat.is_empty() and not bare.refs.has("hat"), "%s 맨머리" % ch)
		bare.free()
		for id in Hats.HATS:
			var b = make(ch + "+" + id)
			var m: Array = drawn_meshes(b)
			check(b.cast and b.char_id == ch and b.hat_id == id, "%s %s 이름 나누기" % [ch, id])
			check(m[0] == n[0], "%s %s 그리는 메시 %d (맨머리 %d)" % [ch, id, m[0], n[0]])
			check(m[1] > n[1] + 60 and m[1] <= n[1] + HAT_TRIS, "%s %s 삼각형 +%d" % [ch, id, m[1] - n[1]])
			b.free()
	check(Cast.table("tank").nodes.size() < Cast.table("tank", "cone").nodes.size() and not Cast.table("tank").refs.has("hat"), "맨몸 표는 안 바뀜")


# 모자마다 실루엣이 머리 위·옆으로 크게 나옴, 머리에서 안 뜸 (얹힌 자리에 닿음)
func test_hats_stick_out_and_sit_on_the_head() -> void:
	for ch in CK.CHARS:
		var S: Dictionary = Hats.SEAT[ch]
		for id in Hats.HATS:
			var box := AABB()
			for e in Hats.parts_of(id, S):
				var a: AABB = Transform3D(Basis(), e.p) * e.kit.mesh().get_aabb()
				box = a if box.size == Vector3.ZERO else box.merge(a)
			check(box.position.z < S.rise + 0.01, "%s %s 머리에 닿음 %.2f" % [ch, id, box.position.z])
			check(box.end.z > S.rise + 0.09 and (box.end.z > S.rise + 0.28 or box.size.y > 0.8), "%s %s 멀리서 보임 (위 %.2f 폭 %.2f)" % [ch, id, box.end.z, box.size.y])


# 이름표는 모자마다 그 꼭대기 바로 위 (풍선 다발은 높이, 중절모는 조금)
func test_label_sits_on_top_of_the_hat() -> void:
	for ch in CK.CHARS:
		var up := {}
		for id in ["", "throw", "stomp", "bowl", "squash"]:
			var b = make(Hats.look(ch, id))
			up[id] = b.hat_top()
			step(b, 0)
			b.set_crown(true)
			check(b.hat_top() > 0.0 and b.hat_top() < 0.7, "%s 왕관 위 %.2f" % [ch, b.hat_top()])
			b.free()
		check(up[""] == 0.0 and up.throw > up.bowl and up.bowl > up.squash and up.squash >= 0.0, "%s %s" % [ch, up])
		check(up.throw > 0.8 and up.throw < 1.5, "%s 풍선 위 %.2f" % [ch, up.throw])


func test_unknown_hats_fall_back_to_bare() -> void:
	check(Hats.look("ninja", "cone") == "ninja+cone", "모양 이름")
	for bad in [null, "", "crown", "nope", 3, ["cone"]]:
		check(Hats.look("ninja", bad) == "ninja", "모르는 모자 %s" % str(bad))
	check(Hats.look("dummy", "cone") == "dummy", "새 몸이 아니면 캐릭터만")
	check(preload("res://world/bodies.gd").look_of({"char": "hook", "hat": "bowl"}) == "hook+bowl" and preload("res://world/bodies.gd").look_of({"char": "hook"}) == "hook", "판 몸 모양 이름")


# 냄비 카드는 모자를 덮고, 왕관은 모자 대신 (메시 하나, 외곽선·그림자 그리기 없음)
func test_pot_and_crown_cover_the_hat() -> void:
	for ch in CK.CHARS:
		var b = make(ch + "+bowl")
		step(b, 0)
		check(b.chat.root.visible, "%s 모자 보임" % ch)
		var plain: int = drawn_meshes(b)[0]
		b.set_crown(true)
		check(not b.chat.root.visible and b.ccrown.visible, "%s 왕관이 모자 대신" % ch)
		check(drawn_meshes(b)[0] == plain + 1, "%s 왕관은 메시 하나" % ch)
		check(b.ccrown.material_override.next_pass == null and b.ccrown.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "%s 왕관 그리기 한 번" % ch)
		var low: float = b.ccrown.position.z
		b.set_cards([["pot", 1, 1]])
		check(b.ccrown.position.z > low + 0.1, "%s 냄비 위 왕관" % ch)
		b.set_crown(false)
		check(not b.chat.root.visible and not b.ccrown.visible, "%s 냄비가 모자를 덮음" % ch)
		check(b.hat_top() == 0.0, "이름표 높이 그대로")
		b.set_cards([])
		check(b.chat.root.visible and b.hat_top() > 0.0, "%s 냄비를 벗으면 다시" % ch)
		b.free()


# 용수철은 뛰면 눌리고 떨어지면 늘어남, 바나나 껍질은 떨어지면 뒤집힘
# 아래 사람 칸의 얼굴: 모자를 쓰면 턱은 제자리, 위로만 넓어짐 (모자를 뺀 머리로 재는 것은 사진으로 — 여기선 나무가 없어 크기를 못 잼)
func test_face_frame_keeps_the_chin() -> void:
	var f := {"at": Vector3(0.1, 1.5, -0.2), "half": 0.5}
	var g: Dictionary = load("res://ui/portrait.gd").hat_frame(f)
	check(is_equal_approx(g.at.y - g.half, f.at.y - f.half) and g.at.x == f.at.x and g.at.z == f.at.z, "턱 자리")
	check(g.half > f.half * 1.2 and g.half < f.half * 1.6, "모자 밑동은 보이고 얼굴이 너무 작지 않음")


func test_hats_wobble() -> void:
	var b = make("ninja+stomp")
	for i in 30:
		step(b, i)
	var coil: Node3D = b.chat.parts[1].n
	var top: Node3D = b.chat.parts[2].n
	check(absf(coil.scale.z - 1.0) < 0.12, "서 있으면 제 길이 %.2f" % coil.scale.z)
	var most := 0.0
	var least := 9.0
	var rest: float = top.position.z
	var high := 0.0
	var z := 0.0
	var v := 9.0
	for i in 50:
		z = maxf(0.0, z + v * 0.016)
		v -= 24.0 * 0.016
		step(b, 30 + i, {"z": z})
		most = maxf(most, coil.scale.z)
		least = minf(least, coil.scale.z)
		high = maxf(high, top.position.z)
	check(least < 0.85 and most > 1.25, "용수철 %.2f ~ %.2f" % [least, most])
	check(high > rest + 0.05, "끝도 같이 올라감")
	b.free()
	b = make("tank+selfie")
	step(b, 0)
	var peels: Array = b.chat.parts.filter(func(e): return e.tag == "flap")
	var up := func(e) -> float: return (e.n.basis * Vector3(e.p.x, e.p.y, 0).normalized()).z # 껍질 끝이 위를 보는 만큼
	check(peels.size() == 4 and peels.all(func(e): return absf(up.call(e)) < 0.2), "늘어진 껍질 넷")
	for i in 40:
		step(b, 1 + i, {"z": 20.0 - i * 0.18})
	check(peels.all(func(e): return up.call(e) > 0.5), "떨어지면 뒤집힘")
	check(peels.all(func(e): return e.n.basis.determinant() > 0.9), "거울처럼 뒤집지 않음 (안팎이 바뀌면 먹선 껍질만 보여 까매짐)")
	b.free()


# ---------- 받기 ----------
func test_gift_order() -> void:
	check(Hats.gift(["rail"], [], []) == ["hat", "rail"], "상에 묶인 모자가 먼저")
	check(Hats.gift(["mud", "rail", "bowl"], ["rail"], []) == ["hat", "bowl"], "이미 있으면 다음 상")
	check(Hats.gift(["rail"], ["rail"], []) == ["hat", "cone"], "상 모자가 다 있으면 차례로")
	check(Hats.gift([], ["cone"], []) == ["pose", "shake"] and Hats.gift([], ["cone"], ["shake"]) == ["hat", "gimbap"], "차례")
	var hats := []
	var poses := []
	for i in 13: # 상을 한 번도 못 받아도 13번이면 다 모음
		var g: Array = Hats.gift([], hats, poses)
		check(g.size() == 2 and not (hats if g[0] == "hat" else poses).has(g[1]), "%d번째 %s" % [i, str(g)])
		(hats if g[0] == "hat" else poses).append(g[1])
	check(hats.size() == 10 and poses.size() == 3 and Hats.gift(["rail"], hats, poses).is_empty(), "다 받으면 멈춤")
	for id in Hats.HATS:
		var a: String = Hats.HATS[id].get("award", "")
		check(a == "" or Awards.MATCH_AWARDS.any(func(x): return x[0] == a), "%s 의 상이 진짜 있음" % id)
		check(Hats.how_of("hat", id, [], []) != "", "%s 받는 법" % id)
	check(Hats.how_of("hat", "cone", [], []) == Hats.NEXT_HOW and Hats.how_of("pose", "kiss", [], []) == Hats.LATER_HOW, "차례 글")


func test_my_awards_and_when() -> void:
	var t := Awards.match_new()
	for e in [["railBreak", 1], ["railBreak", 1], ["railBreak", 2], ["fart", 2], ["fart", 2], ["fart", 2], ["fart", 1]]:
		Awards.match_add(t, {"type": e[0], "who": e[1]})
	var names := {1: "재혁", 2: "범준"}
	check(Awards.match_mine(t, names, 1) == ["rail"] and Awards.match_mine(t, names, 2) == ["fart"], "1등한 상만 %s" % str(Awards.match_mine(t, names, 1)))
	check(Awards.match_mine(t, {2: "범준"}, 1).is_empty(), "나간 사람")
	var st := {"mode": "survival", "match": {"stage": "cover"}, "players": [{"id": 1}, {"id": 2, "spectator": true}]}
	check(Awards.gift_due(st, 1) and not Awards.gift_due(st, 2) and not Awards.gift_due(st, 3), "그 매치 사람만")
	st.match.stage = "play"
	check(not Awards.gift_due(st, 1), "표지 전에 나가면 없음")
	st.match.stage = "cover"
	st.mode = "practice"
	check(not Awards.gift_due(st, 1) and not Awards.gift_due({"mode": "practice", "players": [{"id": 1}]}, 1), "연습은 안 줌")


# 표지: 한 매치에 하나, 새로고침해도 두 번 안 줌, 처음 것은 바로 씀, 파일에 남음
func test_cover_gives_one_and_it_stays() -> void:
	var keep := [Prefs._load().duplicate(true), Store.state, Store.my_id, Store.room]
	for key in ["hats", "poses", "hat", "pose", "lookFrom", "lookNew"]:
		Prefs._load().erase(key)
	Store.my_id = 1
	Store.room = {"code": "TEST"}
	var st := {"mode": "survival", "phase": "over", "hostId": 1, "round": {"n": 7}, "match": {"stage": "cover", "winner": 2, "goal": 3}, "players": [{"id": 1, "nick": "재혁", "char": "tank"}, {"id": 2, "nick": "범준", "char": "hook", "hat": "cone", "pose": "kiss"}]}
	Store.state = st
	var sent := []
	for again in 2: # 두 번째 = 표지에서 창을 새로 염
		var c = preload("res://ui/cover_page.gd").new()
		c._ready()
		c.send_room = func(m): sent.append(m)
		c.tally = {1: {"rail": 3}}
		c._read(st, st.match)
		check((c.gift == ["hat", "rail"]) == (again == 0), "표지 %d: %s" % [again, str(c.gift)])
		c.free()
	Prefs._data = null # 껐다 켬
	check(Prefs.owned("hat") == ["rail"] and Prefs.worn("hat") == "rail", "껐다 켜도 남고 처음 것은 바로 씀")
	check(sent == [{"type": "setLook", "hat": "rail", "pose": ""}], "서버에 한 번 %s" % str(sent))
	Prefs.set_value("hat", "") # 벗어 둔 사람에게 억지로 안 씌움
	Prefs.add_look("hat", "cone")
	check(Prefs.worn("hat") == "" and Prefs.owned("hat") == ["rail", "cone"], "벗어 두면 그대로")
	Prefs.set_value("hats", ["rail", "nope", 3, "crown"])
	Prefs.set_value("hat", "cone")
	check(Prefs.owned("hat") == ["rail"] and Prefs.worn("hat") == "", "모르는 것·안 받은 것은 없는 셈")
	Prefs._data = keep[0]
	Prefs.set_value("name", keep[0].get("name", ""))
	Store.state = keep[1]
	Store.my_id = keep[2]
	Store.room = keep[3]


# 꾸미기 종이: 받은 것만 눌리고, 모자는 다시 누르면 벗음, 고르면 setLook
func test_page_sends_set_look() -> void:
	var keep: Dictionary = Prefs._load().duplicate(true)
	Prefs._load().merge({"hats": ["bowl"], "poses": ["dance"], "hat": "", "pose": ""}, true)
	var page = preload("res://ui/look_page.gd").new()
	var sent := []
	page.changed.connect(func(m): sent.append(m))
	page.layout(Vector2(700, 20), 1.0)
	check(page.cells.size() == 14, "칸 %d" % page.cells.size())
	var full := Rect2(Vector2.ZERO, page.size)
	for i in page.cells.size():
		check(full.encloses(page.cells[i].r), "칸이 종이 안")
		check(page.cell_at((page.cells[i].r as Rect2).get_center()) == i, "누르는 자리 %d" % i)
	for id in ["cone", "bowl", "dance", "bowl"]:
		for i in page.cells.size():
			if page.cells[i].id == id:
				page.press(i)
	check(sent == [{"type": "setLook", "hat": "bowl", "pose": ""}, {"type": "setLook", "hat": "bowl", "pose": "dance"}, {"type": "setLook", "hat": "", "pose": "dance"}], "보낸 것 %s" % str(sent))
	page.free()
	Prefs._data = keep
	Prefs.set_value("name", keep.get("name", ""))


# ---------- 승리 자세 ----------
# 표지·판 끝에서 고른 자세가 나오고, 네 몸 모두 손이 몸통·머리에 안 박힘. 트로피는 그 자세에서만
func test_win_poses() -> void:
	check(CM.WINS.keys() == Hats.POSES.keys().filter(func(x): return x != ""), "자세 표 = 고르는 목록")
	for ch in CK.CHARS:
		var S: Dictionary = CK.SHAPE[ch]
		for id in CM.WINS:
			var b = make(ch)
			b.show_win = true
			var own := CM.base(ch).duplicate()
			CM.win(ch, "", own, 0.6)
			var mine := CM.base(ch).duplicate()
			check(CM.win(ch, id, mine, 0.6) != "" and mine != own, "%s %s 는 고유 자세와 다름" % [ch, id])
			var deep := 0.0
			var low := 0.0
			for i in 130:
				step(b, i, {"pose": id})
				if i > 20:
					for h in b.hands:
						var p: Vector3 = up(b, b.neck).affine_inverse() * (up(b, h) * Vector3.ZERO) - Vector3(0, 0, S.headZ)
						deep = maxf(deep, 1.0 - (p / Vector3(S.headR[0], S.headR[1], S.headR[2])).length())
					for f in b.feet:
						low = minf(low, (up(b, f) * Vector3.ZERO).y)
			check(deep < 0.25, "%s %s 손이 머리에 %.2f 박힘" % [ch, id, deep])
			check(low > -0.05, "%s %s 발이 바닥 밑 %.2f" % [ch, id, low])
			check((b.ccup != null and b.ccup.visible) == (id == "kiss"), "%s %s 트로피" % [ch, id])
			b.show_win = false
			step(b, 131, {"pose": id})
			check(b.ccup == null or not b.ccup.visible, "%s 끝나면 트로피 없음" % ch)
			b.free()


# 몸 노드 안 자리 (고도 좌표)
static func up(b, n: Node3D) -> Transform3D:
	var t := n.transform
	var k := n.get_parent() as Node3D
	while k != b and k != null:
		t = k.transform * t
		k = k.get_parent() as Node3D
	return t


# 저장 파일이 망가져도 (빈 파일·잘린 글·틀린 종류) 화면이 읽는 값은 늘 맞는 종류, 하나 전 저장이 살아남음
func test_broken_save_falls_back() -> void:
	var keep := [Prefs._data, Prefs.path]
	Prefs.path = "user://test_ui_broken.json"
	var wipe := func() -> void:
		for x in ["", ".bak", ".tmp"]:
			if FileAccess.file_exists(Prefs.path + x):
				DirAccess.remove_absolute(Prefs.path + x)
	var write := func(ext: String, text: String) -> void:
		var f := FileAccess.open(Prefs.path + ext, FileAccess.WRITE)
		f.store_string(text)
		f.close()
	var good := {"name": "재혁", "color": 3.0, "hats": ["cone"], "hat": "cone", "seenMaps": ["roof"]}
	var bad := {
		"빈 파일": "", "잘린 글": JSON.stringify(good).left(40), "배열": "[1, 2]", "글자 하나": "\"재혁\"", "null": "null", "이상한 글": "\u0001{{{",
	}
	for why in bad:
		wipe.call()
		Prefs._data = null
		for k in good:
			Prefs.set_value(k, good[k])
		Prefs.set_value("char", "tank") # 마지막 저장 — 이것만 잃음
		write.call("", bad[why])
		Prefs._data = null
		check(Prefs.get_value("name") == "재혁" and Prefs.owned("hat") == ["cone"] and Prefs.worn("hat") == "cone" and Prefs.get_value("seenMaps") == ["roof"], "%s: 하나 전 저장 %s" % [why, Prefs._data])
		Prefs.set_value("color", 5) # 깨진 것이 하나 전 자리를 덮지 않음
		var bak = Prefs.read(Prefs.path + ".bak")
		check(bak != null and bak.get("name") == "재혁", "%s: 다음 저장 뒤에도 하나 전 것이 온전" % why)
		Prefs._data = null
		check(int(Prefs.get_value("color")) == 5 and Prefs.get_value("name") == "재혁", "%s: 다시 저장됨" % why)
		wipe.call() # 하나 전 것도 없으면 처음처럼
		write.call("", bad[why])
		Prefs._data = null
		check(Prefs._load().is_empty() and Prefs.owned("hat").is_empty() and Prefs.worn("pose") == "", "%s: 둘 다 없으면 처음부터" % why)
	# 글은 맞는데 칸마다 틀린 종류: 그 칸만 없는 셈
	wipe.call()
	write.call("", JSON.stringify({"name": 7, "color": "빨강", "char": ["x"], "hats": "cone", "poses": {"a": 1}, "hat": 3, "pose": [], "seenMaps": "roof", "lookNew": "네", "lookFrom": 1, "server": {}, "voiceOff": "x", "tutorial": "done", "남": 1}))
	Prefs._data = null
	check(Prefs._load() == {"tutorial": "done", "남": 1.0}, "틀린 종류는 뺌 %s" % str(Prefs._data))
	check(Prefs.owned("hat").is_empty() and Prefs.owned("pose").is_empty() and Prefs.worn("hat") == "" and int(Prefs.get_value("color", 0)) == 0 and Prefs.get_value("seenMaps", []) == [], "읽는 쪽은 처음 값")
	# 쓰다 꺼짐 (.tmp 만 반쯤): 있던 것 그대로
	wipe.call()
	Prefs._data = null
	Prefs.set_value("name", "재혁")
	write.call(".tmp", "{\"name\": \"재")
	Prefs._data = null
	check(Prefs.get_value("name") == "재혁", "반쯤 쓴 임시 파일은 안 봄")
	wipe.call()
	Prefs._data = keep[0]
	Prefs.path = keep[1]
