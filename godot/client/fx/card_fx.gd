# 옥상·카드 이벤트 그림 (F1, docs/remake/interfaces.md 4절): 난간 금·깨짐, 바깥 줄 붕괴, 볼링, 방귀·쿵 찍기·메아리·풍선·오리·냄비·바꿔치기·화분.
# 난간 조각 상자·무너지는 타일은 world/roof_view.gd 가 이미 그림 — 여기선 그 위에 철망 쪼가리·먼지·글자. 소리는 audio/. 수치 fx/fx_config.gd RAIL·CRUMBLE·CARD
extends RefCounted

const FXC := preload("res://fx/fx_config.gd")
const Co := preload("res://core/coords.gd")
const Effects := preload("res://fx/effects.gd")

var fx # effects.gd
var host # fx.gd (_mine·_pl·_later·screen)
var pots := [] # 떨어지는 화분 {x, y, mine, until (ms)}: 난간·사람·판 밖에 떨어지면 착지가 안 오니 지나면 버림


func _pop(word: String, at: Vector3, kind: String, mine: bool, o := {}) -> void:
	if fx.text != null:
		var d := o.duplicate()
		d.mine = mine
		fx.text.pop(FXC.WORDS[word], at, kind, d)


static func _pos(e: Dictionary, up := 0.0) -> Vector3:
	return Vector3(float(e.get("x", 0)), float(e.get("y", 0)), float(e.get("z", 0)) + up)


func _n(v: float) -> int:
	return FXC.count(v, fx.lv)


# 그렸으면 참
func on_event(e: Dictionary) -> bool:
	var me: bool = host._mine(e)
	match str(e.get("type", "")):
		"railCrack":
			var p := Vector3(float(e.x) + 0.5, float(e.y) + 0.5, 0.7)
			fx.star(p + Vector3(0, 0, 0.5), 0.8, FXC.RAIL.crack_ms * 0.5)
			fx.puffs(p, _n(3), 0.4, FXC.RAIL.crack_ms, 1.2)
		"railBreak":
			var mine: bool = me or host.hit_by_me(e.get("who"))
			host._later(0.0 if mine else FXC.OTHERS_MS, rail_break.bind(Vector3(float(e.x) + 0.5, float(e.y) + 0.5, 1.0), Vector2(float(e.get("dx", 0)), float(e.get("dy", 0))), mine))
		"crumble":
			crumble(int(e.get("ring", 0)))
		"bowl": # 날아온 사람이 볼링공: 부딪힌 자리 별 + 작은 글자
			var t: Dictionary = host._pl(e.get("target"))
			if t.is_empty():
				return false
			var mine: bool = host._mine(e, "target") or host._mine(e, "by") or me
			var at: Vector3 = host._at(t, 1.0)
			host._later(0.0 if mine else FXC.OTHERS_MS, func():
				fx.star(at, 1.1, 140.0, FXC.COL.yellow)
				fx.lines(at, Vector3.ZERO, _n(6), 0.6, 150.0, 1.0, 0.5)
				_pop("bowl", at + Vector3(0, 0, 0.6), "big", mine))
		"fart": # 노란 망점 구름이 뒤로 뭉게뭉게
			var F: Array = FXC.CARD.fart
			var p := _pos(e, 0.7)
			for i in _n(F[0]):
				var a := randf() * TAU
				var r := randf() * float(e.get("r", 1.4)) * 0.6
				fx.stamp("dots" if i % 3 else "puff_a", p + Vector3(cos(a) * r, sin(a) * r, randf_range(-0.3, 0.4)), F[1] * 0.6, F[2] * randf_range(0.8, 1.2), FXC.COL.fart, {"to": F[1] * randf_range(1.0, 1.5), "vel": Vector3(cos(a), sin(a), 0.8) * 0.8, "drag": 3.0, "order": 0, "delay": i * 10.0, "rot": randf_range(-0.3, 0.3)})
			_pop("fart", p + Vector3(0, 0, 0.5), "small", me, {"fill": FXC.COL.yellow})
		"stomp":
			var p := _pos(e)
			var r := float(e.get("r", 1.6))
			fx.shock(p, r, 300.0)
			fx.stamp("crack", p + Vector3(0, 0, 0.05), r * 1.4, 700.0, FXC.COL.ink, {"mode": fx.FLAT, "order": 0, "fade": 0.6})
			fx.puffs(p + Vector3(0, 0, 0.1), _n(FXC.CARD.stomp[0]), FXC.CARD.stomp[1], 480.0, r * 2.2)
			_pop("stomp", p + Vector3(0, 0, 1.0), "big" if me else "small", me)
		"echo": # 먹 그림자는 몸이 (chars/body.gd) — 주먹 끝에 짧은 줄만
			var p := _pos(e, 1.0)
			var f := Vector3(cos(float(e.get("yaw", 0))), sin(float(e.get("yaw", 0))), 0.0)
			fx.stamp("dots", _pos(e, 0.8) - f * 0.2, FXC.CARD.echo[0], FXC.CARD.echo[1], FXC.COL.ink, {"to": FXC.CARD.echo[0] * 1.5, "order": 0})
			fx.lines(p + f * 0.6, f, _n(4), 0.5, 130.0, 0.4)
		"balloon": # 터질 때만 (붙는 것은 몸에 달린 풍선으로 보임)
			var t: Dictionary = host._pl(e.get("who"))
			if t.is_empty() or int(e.get("n", 0)) > 0:
				return false
			var P: Array = FXC.CARD.pop
			var p: Vector3 = host._at(t, 1.5)
			fx.star(p, P[0], P[1])
			for i in FXC.POP_COLORS.size(): # 찢어진 풍선 조각: 먹 + 풍선 색
				fx.bits("chip", p, null, _n(P[2]), P[3], P[4], FXC.POP_COLORS[i])
			fx.lines(p, Vector3.ZERO, _n(P[5]), P[6], P[7], 1.0, 0.5)
			_pop("pop", p + Vector3(0, 0, 0.4), "big", me, {"tint": FXC.COL.sky})
		"cardUse":
			card(e, me)
		"land": # 기다리던 화분이 떨어짐 (화분은 한 칸짜리 — 블록이 내려앉은 것은 아님)
			pots = pots.filter(func(p): return p.until > Effects.now_ms())
			if (e.get("cells", []) as Array).size() != 1:
				return false
			for c in e.cells:
				for i in pots.size():
					if int(c[0]) == pots[i].x and int(c[1]) == pots[i].y:
						var at := Vector3(c[0] + 0.5, c[1] + 0.5, float(c[2]) + 0.3)
						fx.chunks(at, null, 0xc4572e, _n(6), 5.0, 0.2)
						fx.bits("chip", at, null, _n(3), 4.0, 0.3, FXC.COL.green)
						_pop("plant", at + Vector3(0, 0, 0.9), "small", pots[i].mine)
						pots.remove_at(i)
						return true
			return false
		_:
			return false
	return true


func rail_break(p: Vector3, dir: Vector2, mine: bool) -> void:
	var R: Dictionary = FXC.RAIL
	var d := {"x": dir.x, "y": dir.y}
	fx.lines(p, Vector3(dir.x, dir.y, 0.3), _n(9), 1.0, 200.0, 0.8, 0.6)
	fx.chunks(p - Vector3(0, 0, 0.4), d, FXC.COL.brick, _n(R.bricks[0]), R.bricks[1], R.bricks[2])
	fx.bits("wire", p + Vector3(0, 0, 0.3), d, _n(R.wires[0]), R.wires[1], R.wires[2], FXC.COL.green, 800.0)
	fx.puffs(p - Vector3(0, 0, 0.6), _n(R.puffs[0]), R.puffs[1], 560.0, 2.4)
	_pop("rail", p + Vector3(0, 0, 0.9), "ko", mine)
	if mine:
		if fx.text != null:
			fx.text.focus_at(p)
		host.screen("crit", false, null)


# 바깥 한 줄이 무너짐: 줄을 따라 먼지가 주르륵
func crumble(ring: int) -> void:
	var f: Dictionary = Store.state.get("field", {})
	var w := float(f.get("w", 10))
	var d := float(f.get("d", 10))
	var a := ring + 0.5
	var step: float = FXC.CRUMBLE.every / float(fx.lv.get("mult", 1.0))
	var n := 0
	for side in 4:
		var l := (w if side % 2 == 0 else d) - 2.0 * a
		var t := 0.0
		while t < l:
			var p: Vector2 = [Vector2(a + t, a), Vector2(w - a, a + t), Vector2(w - a - t, d - a), Vector2(a, d - a - t)][side]
			fx.puffs(Vector3(p.x, p.y, FXC.CRUMBLE.z), 1, FXC.CRUMBLE.size, FXC.CRUMBLE.ms, 0.8, 1.0, (n % 5) * 45.0)
			t += step
			n += 1


func card(e: Dictionary, me: bool) -> void:
	var p := _pos(e)
	match str(e.get("card", "")):
		"duck":
			fx.puffs(p, _n(FXC.CARD.duck[0]), 0.6, 460.0, 2.6, 1.0, 0.0, FXC.COL.sky)
			fx.bits("chip", p + Vector3(0, 0, 0.6), null, _n(5), FXC.CARD.duck[1], FXC.CARD.duck[2], FXC.COL.yellow)
			_pop("duck", p + Vector3(0, 0, 1.4), "big", me, {"fill": FXC.COL.orange})
		"pot":
			var P: Array = FXC.CARD.pot
			fx.chunks(p + Vector3(0, 0, 1.6), null, FXC.COL.orange, _n(P[0]), P[1], P[2])
			fx.puffs(p + Vector3(0, 0, 1.4), _n(5), 0.7, 420.0, 3.0)
			fx.lines(p + Vector3(0, 0, 1.6), Vector3.ZERO, _n(7), 0.8, 170.0, 1.0, 0.5)
			_pop("pot", p + Vector3(0, 0, 2.0), "big", me)
		"swap":
			for id in [e.get("who"), e.get("with")]:
				var t: Dictionary = host._pl(id)
				if not t.is_empty():
					fx.puffs(host._at(t, 0.6), _n(FXC.CARD.swap[0]), FXC.CARD.swap[1], 480.0, 2.0)
			_pop("swap", p + Vector3(0, 0, 1.4), "big", me or host._mine(e, "with"), {"fill": FXC.COL.green})
		"plant":
			pots.append({"x": floori(p.x), "y": floori(p.y), "mine": me, "until": Effects.now_ms() + float(FXC.POT_WAIT_MS)})
			if pots.size() > 12:
				pots.pop_front()
			fx.puffs(p, 2, 0.5, 320.0, 1.0)


# 쌓인 조각에 금이 감 (world/pile_view.gd 가 부름): 칸 위로 제 색 부스러기만 — 금·떨림은 거기서
func piece_crack(cells: Array, cols: Array) -> void:
	var K: Array = FXC.PILE.crumb
	for i in _n(K[0]):
		var j := i * maxi(1, cells.size() / 2) % cells.size()
		fx.bits("chip", Vector3(cells[j]) + Vector3(0.5, 0.5, 1.0), null, 1, K[1], K[2], _hex(cols[j]), 460.0)


# 부서져 사라짐: 칸마다 먼지, 가운데서 줄 (판자 조각은 bblocks). say = 글자를 띄울지, mine = 내가 그 위에 있었음
func piece_break(cells: Array, cols: Array, say: bool, mine: bool) -> void:
	var K: Dictionary = FXC.PILE
	var mid := Vector3.ZERO
	for i in cells.size():
		var c := Vector3(cells[i]) + Vector3.ONE * 0.5
		mid += c / cells.size()
		fx.puffs(c, _n(K.puff[0]), K.puff[1], 420.0, 1.6, 0.4)
		fx.chunks(c, null, _hex((cols[i] as Color).lightened(K.light * 0.5)), _n(K.chunk[0]), K.chunk[1], K.chunk[2], 0.8)
	fx.lines(mid, Vector3.ZERO, _n(K.line[0]), K.line[1], K.line[2], 1.0, 0.5)
	if say:
		_pop("piece", mid + Vector3(0, 0, 0.9), "small", mine)


static func _hex(c: Color) -> int:
	return c.to_html(false).hex_to_int()
