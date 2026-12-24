# 만화 타격 (F1, docs/remake/design.md 6절): 3단 (잔타 별 / 날리기 글자 / 치명 큰 글자)·글자 3개·화면 시계는 마지막 킬만·카메라는 내가 낀 것만·남끼리 50ms 늦게
# · 움직임 줄이기 · 난간·카드 글자 · 가산 재질 없음 · 누른 프레임에 내 몸 준비 자세
extends RefCounted

const C := preload("res://core/config.gd")
const FXC := preload("res://fx/fx_config.gd")
const FX := preload("res://fx/fx.gd")
const Effects := preload("res://fx/effects.gd")
const Text := preload("res://fx/comic_text.gd")
const Motion := preload("res://chars/ext_motion.gd")
const BodyFx := preload("res://world/body_fx.gd")
const Sheet := preload("res://tools/fx_sheet.gd")
const Marks := preload("res://world/marks.gd")

var errors: Array = []
var t := {"ms": 50000.0}
var keep := {}
var fx: Node3D


func check(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


func _man(id: int, x: float, ch := "ninja") -> Dictionary:
	return {"id": id, "x": x, "y": 5.0, "z": 0.0, "alive": true, "slot": id - 1, "color": id - 1, "char": ch, "stunned": false, "controlling": false}


# 8명 판 + 손으로 흘리는 시계. 나 = 1번
func _open(me = 1) -> void:
	keep = {"state": Store.state, "by": Store._players_by_id, "me": Store.my_id, "rm": View.settings.get("reducedMotion", false)}
	var ps := []
	var by := {}
	for i in 8:
		var p := _man(i + 1, 1.0 + i * 3.0, "tank" if i % 2 else "ninja")
		ps.append(p)
		by[i + 1] = p
	Store.state = {"phase": "playing", "field": {"w": 26, "d": 10}, "players": ps}
	Store._players_by_id = by
	Store.my_id = me
	View.settings.reducedMotion = false
	Effects.time_src = func(): return t.ms
	fx = FX.new()
	fx.read_settings()


func _close() -> void:
	fx.free()
	Effects.time_src = null
	Store.state = keep.state
	Store._players_by_id = keep.by
	Store.my_id = keep.me
	View.settings.reducedMotion = keep.rm
	View.time_scale = 1.0


func _step(ms: float) -> void: # 1/120 초씩
	var left := ms
	while left > 0.01:
		var h := minf(left, 1000.0 / 120.0)
		t.ms += h
		left -= h
		fx.step(h / 1000.0)


func _hit(by: int, target: int, o := {}) -> Dictionary:
	var e := {"type": "hit", "kind": "push", "by": by, "target": target, "ok": true, "crit": false, "n": 1}
	e.merge(o, true)
	return e


func _launch(by: int, who: int) -> Dictionary:
	return {"type": "launch", "who": who, "by": by, "power": 8.0, "dx": 1.0, "dy": 0.0}


func _words() -> Array:
	return fx.text.slots.filter(func(s): return s.on).map(func(s): return s.text)


func _still() -> bool: # 카메라가 가만히 있음
	return fx.effects.shake_offset() == Vector3.ZERO and fx.effects.kick_now() == Vector4.ZERO and fx.effects.vm_offset() == Vector3.ZERO


func test_jab_star_only() -> void:
	_open()
	fx.on_event(_hit(1, 2))
	check(fx.text.popped == 0 and not fx.text.focus.on, "잔타: 글자·집중선 없음 %s" % [_words()])
	check(fx.effects.live.filter(func(s): return s.order == 2).size() == 1, "잔타: 흰 별 하나")
	var star = fx.effects.live.filter(func(s): return s.order == 2)[0]
	check(is_equal_approx(star.life, 0.12) and star.tint.is_equal_approx(Color.hex((FXC.COL.paper << 8) | 0xff).srgb_to_linear()), "흰 별 120ms")
	_step(400.0)
	check(fx.effects.live.is_empty(), "0.4초 뒤 다 사라짐")
	_close()


func test_launch_word_once() -> void:
	_open()
	fx.on_event(_launch(1, 2)) # 서버는 launch 를 hit 보다 먼저 보냄
	fx.on_event(_hit(1, 2, {"n": 4, "finish": true}))
	check(_words() == ["퍽!"] and fx.text.popped == 1, "날리기: 글자 하나 %s" % [_words()])
	check(fx.pend.is_empty(), "launch 는 hit 이 가져감")
	check(fx.text.focus.on, "내가 날림: 집중선")
	_step(430.0)
	check(fx.text.alive() == 1 and not fx.text.focus.on, "집중선은 180ms, 글자는 450ms")
	_step(40.0)
	check(fx.text.alive() == 0, "450ms 뒤 글자 없음")
	fx.on_event(_launch(2, 1)) # hit 이 안 따라오는 날리기 (난간·카드): 이번 프레임 끝에 스스로
	fx._flush(1)
	check(_words() == ["쾅!"], "탱크가 날림 = 깡통 소리 %s" % [_words()])
	_close()


func test_grades() -> void:
	check(FX.grade(_hit(1, 2), false) == "jab" and FX.grade(_hit(1, 2), true) == "smash" and FX.grade(_hit(1, 2, {"crit": true}), false) == "crit", "잔타·날리기·치명")
	check(FX.grade(_hit(1, 2), false, true) == "crit", "카운터 = 치명 단계")
	check(FXC.HIT.jab.word == "" and not FXC.HIT.jab.focus, "표: 잔타엔 글자·집중선 없음")
	check(FXC.TEXT[FXC.HIT.crit.word].px > FXC.TEXT[FXC.HIT.smash.word].px, "치명 글자가 더 큼")
	_open()
	fx.on_event({"type": "counter", "target": 2, "who": 1})
	fx.on_event(_hit(1, 2))
	check(_words() == ["뻑!"] and fx.text.slots[0].kind == "ko", "카운터 = 큰 글자 %s" % [_words()])
	_close()


func test_text_three_max() -> void:
	_open()
	fx.on_event(_launch(1, 2))
	fx.on_event(_hit(1, 2))
	for i in range(3, 9): # 남들도 한꺼번에 여섯이 날아감
		fx.on_event(_launch(i % 6 + 3, i))
		fx.on_event(_hit(i % 6 + 3, i))
	_step(60.0)
	check(fx.text.alive() <= 3 and FXC.TEXT_MAX == 3 and fx.text.slots.size() == 3, "동시에 3개까지 (%d)" % fx.text.alive())
	var mine: Array = fx.text.slots.filter(func(s): return s.on and s.mine)
	check(mine.size() == 1 and mine[0].k == 1.0, "내 글자가 남음")
	for s in fx.text.slots:
		check(not s.on or s.mine or s.k < 1.0, "남의 글자는 내 것보다 작음")
	fx.text.clear()
	fx.text.pop("퍽!", Vector3(1, 1, 1), "big", {"mine": true})
	fx.text.pop("쾅!", Vector3(1.5, 1, 1), "big", {"mine": false})
	check(_words() == ["퍽!"], "내 글자 자리에 남의 글자가 안 겹침 %s" % [_words()])
	fx.text.pop("와장창!", Vector3(1.5, 1, 1), "ko", {"mine": true})
	check(_words() == ["와장창!"], "같은 자리면 더 큰 새 글자가 갈아치움 %s" % [_words()])
	fx.text.pop("콰직!", Vector3(9, 1, 1), "ko", {"mine": true})
	check(_words() == ["콰직!"], "멀리 떠도 내 글자는 하나씩 %s" % [_words()])
	_close()
	check(Text.behind_spot(Vector3(-1, 0, 2), Vector2(1280, 720)).x == 0.0 and Text.behind_spot(Vector3(1, 0, 2), Vector2(1280, 720)).x == 1280.0, "등 뒤에서 맞으면 그쪽 화면 끝")


# 화면 시계는 마지막 킬에만 느려짐
func test_time_scale_only_final_kill() -> void:
	_open()
	for e in [_launch(1, 2), _hit(1, 2, {"crit": true}), _hit(2, 1, {"crit": true}), {"type": "death", "who": 2, "by": 1, "cause": "crush", "x": 4.0, "y": 5.0, "z": 0.0},
			{"type": "death", "who": 3, "by": 1, "cause": "fall", "x": -1.0, "y": 5.0, "z": -2.0, "out": {"x": -1, "y": 0}}, {"type": "railBreak", "x": 0, "y": 5, "who": 3, "dx": -1.0, "dy": 0.0}]:
		fx.on_event(e)
		_step(20.0)
		check(fx.ko.time_scale() == 1.0, "%s: 화면 시계 1" % e.type)
	fx.on_event({"type": "finalKill", "who": 2, "by": 1, "x": 4.0, "y": 5.0, "z": 0.0})
	check(is_equal_approx(fx.ko.time_scale(), 0.25), "마지막 킬 = 0.25배 (%s)" % fx.ko.time_scale())
	t.ms += 1201.0
	check(fx.ko.time_scale() == 1.0, "1.2초 뒤 원래대로")
	_close()
	for f in ["effects.gd", "fx.gd", "card_fx.gd", "comic_text.gd"]:
		var src := FileAccess.get_file_as_string("res://fx/" + f)
		check(src.count("View.time_scale =") == (1 if f == "fx.gd" else 0), "화면 시계를 만지는 곳은 하나 (%s)" % f)


# 남끼리: 내 카메라는 그대로, 그림은 50ms 늦게 (화면 보간·소리와 같은 때). 내가 낀 것은 바로
func test_others_late_and_still() -> void:
	check(FXC.OTHERS_MS == C.INTERP_DELAY_MS, "늦추는 시간 = 남 몸 보간 지연")
	_open()
	fx.on_event(_launch(3, 4))
	fx.on_event(_hit(3, 4, {"crit": true}))
	check(fx.effects.made == 0 and fx.text.popped == 0, "아직 안 냄")
	_step(41.0)
	check(fx.effects.made == 0, "41ms: 아직")
	_step(10.0)
	check(fx.effects.made > 0 and fx.text.popped == 1, "50ms 뒤에 냄")
	check(_still() and not fx.text.focus.on, "남끼리: 카메라·집중선 없음")
	fx.on_event({"type": "death", "who": 5, "by": 6, "cause": "crush", "x": 13.0, "y": 5.0, "z": 0.0})
	fx.on_event({"type": "land", "cells": [[2, 2, 0], [3, 2, 0]]})
	fx.on_event({"type": "stomp", "who": 5, "x": 13.0, "y": 5.0, "z": 0.0, "r": 2.0})
	fx.on_event({"type": "slam", "who": 4, "x": 10.0, "y": 5.0, "z": 0.0, "r": 2.0})
	_step(80.0)
	check(_still() and not fx.text.focus.on, "남의 죽음·착지·쿵 찍기에도 가만히")
	var n: int = fx.effects.made
	fx.on_event(_hit(1, 2))
	check(fx.effects.made > n and not _still(), "내가 때림: 바로, 카메라도")
	_close()
	_open()
	fx.on_event(_hit(2, 1))
	check(not _still(), "내가 맞음: 바로, 카메라도")
	_close()


# 표창은 날아간 뒤에 맞는 그림
func test_star_lands_later() -> void:
	_open()
	fx.on_event(_hit(1, 2, {"star": true}))
	check(fx.effects.made == 0, "표창이 가는 동안엔 없음")
	_step(C.STAR_FLY_MS + 10.0)
	check(fx.effects.made > 0, "닿으면 별")
	_close()


func test_reduced_motion() -> void:
	_open()
	View.settings.reducedMotion = true
	fx.read_settings()
	fx.on_event(_launch(2, 1))
	fx.on_event(_hit(2, 1, {"crit": true}))
	fx.on_event({"type": "railBreak", "x": 0, "y": 5, "who": 1, "dx": -1.0, "dy": 0.0})
	fx.on_event({"type": "death", "who": 1, "by": 2, "cause": "crush", "x": 1.0, "y": 5.0, "z": 0.0})
	check(fx.effects.shake_offset() == Vector3.ZERO and fx.effects.sh.amp == 0.0 and fx.effects.kick_now() == Vector4.ZERO, "흔들림·반동 0")
	check(not fx.text.focus.on, "집중선 없음")
	check(fx.text.alive() > 0 and fx.effects.made > 0, "글자·별은 그대로")
	_close()


# 낙사: 비명 글자 → 소리 (comic.json starMs) 와 같은 때 별 반짝
func test_fall_star_with_sound() -> void:
	var js: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://audio/comic/comic.json"))
	var ms = _find(js, "starMs")
	check(ms != null and float(ms) == FXC.KO.star_ms, "별 반짝 때 = 소리 때 (%s · %s)" % [ms, FXC.KO.star_ms])
	_open()
	fx.on_event({"type": "death", "who": 2, "by": 1, "cause": "fall", "x": -1.0, "y": 5.0, "z": -2.0, "out": {"x": -1, "y": 0}})
	check(_words() == ["으아아~"], "비명 글자 %s" % [_words()])
	var star: Array = fx.effects.live.filter(func(s): return s.uv == FXC.uv("twinkle"))
	check(star.size() == 1 and is_equal_approx(star[0].age, -1.1) and star[0].pos.x < -5.0, "별은 1.1초 뒤 떨어진 쪽 하늘에")
	_step(1110.0)
	check(star[0].age > 0.0 and fx.effects.live.has(star[0]), "반짝")
	_close()


static func _find(d, key: String):
	if d is Dictionary:
		if d.has(key):
			return d[key]
		for v in d.values():
			var r = _find(v, key)
			if r != null:
				return r
	return null


# 옥상·카드 이벤트: 글자와 그림이 나옴
func test_rail_and_cards() -> void:
	_open()
	var want := [[{"type": "railBreak", "x": 0, "y": 5, "who": 1, "dx": -1.0, "dy": 0.0}, "와장창!"], [{"type": "bowl", "who": 1, "target": 2, "by": 1}, "뻑!"],
		[{"type": "fart", "who": 1, "x": 1.0, "y": 5.0, "z": 0.0, "r": 1.4}, "뿌웅!"], [{"type": "stomp", "who": 1, "x": 1.0, "y": 5.0, "z": 0.0, "r": 2.0}, "쿵!"],
		[{"type": "cardUse", "who": 1, "card": "duck", "x": 1.0, "y": 5.0, "z": 0.0}, "꽥!"], [{"type": "cardUse", "who": 1, "card": "pot", "x": 1.0, "y": 5.0, "z": 0.0}, "텅!"],
		[{"type": "cardUse", "who": 1, "card": "swap", "with": 2, "x": 1.0, "y": 5.0, "z": 0.0}, "바꿔!"]]
	for w in want:
		fx.clear()
		var n: int = fx.effects.made
		fx.on_event(w[0])
		check(_words() == [w[1]] and fx.effects.made > n, "%s → %s (%s)" % [w[0].get("card", w[0].type), w[1], _words()])
	fx.clear()
	fx.on_event({"type": "cardUse", "who": 1, "card": "plant", "x": 4.0, "y": 4.0, "z": 0.0})
	check(_words().is_empty(), "화분은 아직 떨어지는 중")
	fx.on_event({"type": "land", "cells": [[9, 9, 0]]})
	check(_words().is_empty(), "다른 칸 착지는 아님")
	fx.on_event({"type": "land", "cells": [[4, 4, 0]]})
	check(_words() == ["쨍그랑!"] and fx.cards.pots.is_empty(), "화분이 떨어진 칸에서 쨍그랑 %s" % [_words()])
	fx.clear()
	for e in [{"type": "railCrack", "x": 0, "y": 3}, {"type": "crumble", "ring": 0}, {"type": "echo", "who": 1, "x": 1.0, "y": 5.0, "z": 0.0, "yaw": 0.0, "n": 1, "air": false}]:
		var n: int = fx.effects.made
		fx.on_event(e)
		check(fx.effects.made > n and fx.text.alive() == 0, "%s: 그림만" % e.type)
	fx.on_event({"type": "balloon", "who": 2, "n": 2})
	check(fx.text.alive() == 0, "풍선이 붙을 땐 글자 없음")
	var made: int = fx.effects.made
	fx.on_event({"type": "balloon", "who": 2, "n": 0})
	check(_words() == ["펑!"] and fx.effects.made >= made + 8, "풍선이 터지면 펑! + 조각 %s %d" % [_words(), fx.effects.made - made])
	fx.clear()
	check(fx.effects.live.size() <= FXC.MAX_STAMPS, "그림 상한")
	_close()


# 화분이 난간·사람·판 밖에 떨어지면 착지가 안 옴 → 기다림이 남아 나중에 엉뚱한 블록이 '쨍그랑!' 하지 않게
func test_plant_wait_ends() -> void:
	_open()
	var plant := {"type": "cardUse", "who": 1, "card": "plant", "x": 4.0, "y": 4.0, "z": 0.0}
	var land := {"type": "land", "cells": [[4, 4, 0]]}
	fx.on_event(plant)
	fx.on_event({"type": "land", "cells": [[4, 4, 0], [5, 4, 0], [6, 4, 0], [7, 4, 0]]})
	check(_words().is_empty() and fx.cards.pots.size() == 1, "네 칸 블록은 화분이 아님 %s" % [_words()])
	fx.on_event(land)
	check(_words() == ["쨍그랑!"], "한 칸짜리는 화분")
	fx.clear()
	fx.on_event(plant)
	_step(FXC.POT_WAIT_MS + 50.0)
	fx.on_event(land)
	check(_words().is_empty(), "기다림이 지나면 버림 %s" % [_words()])
	fx.on_event(plant)
	fx.clear()
	check(fx.cards.pots.is_empty(), "판이 숨으면 비움")
	fx.new_round("playing")
	fx.on_event(plant)
	fx.new_round("countdown")
	check(fx.cards.pots.is_empty(), "새 판이면 비움")
	fx.on_event(plant)
	fx.new_round("countdown")
	check(fx.cards.pots.size() == 1, "카운트다운 동안 계속 비우지는 않음")
	var snd: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://audio/comic/comic.json"))
	check(str(snd).contains("\"plantWaitMs\": %.1f" % FXC.POT_WAIT_MS), "소리와 같은 시간")
	_close()


# 날아가는 몸 (world/body_fx.gd): 멈칫이 끝나면 먼지 → 꼬리 → 벽 '쿵!' → '철퍼덕!'
class FlyBody:
	var cfly = {"mode": "fly", "dir": Vector2(1, 0)}
	var chold := 0.15
	var cflat := -1.0


func test_fly_trail() -> void:
	_open()
	var bf = BodyFx.new()
	var b := FlyBody.new()
	bf.effects = fx.effects
	bf.bodies = {"nodes": {2: {"body": b}}, "shown": {}}
	var d := {}
	bf._fly(d, 2, Vector3(4, 5, 0), true, 0.016)
	check(fx.effects.made == 0, "멈칫 동안엔 없음")
	b.chold = 0.0
	bf._fly(d, 2, Vector3(4, 5, 0), true, 0.016)
	var n: int = fx.effects.made
	check(n > 0 and fx.text.alive() == 0, "튀어나간 자리 먼지")
	for i in 20:
		bf._fly(d, 2, Vector3(4 + i * 0.12, 5, 1), true, 0.016)
	check(fx.effects.made > n + 2, "꼬리 먼지 (%d)" % (fx.effects.made - n))
	b.cflat = 0.0
	bf._fly(d, 2, Vector3(6.4, 5, 1), true, 0.016)
	check(_words() == ["쿵!"], "벽에 박힘 %s" % [_words()])
	bf._fly(d, 2, Vector3(6.4, 5, 1), true, 0.016)
	check(fx.text.popped == 1, "한 번만")
	b.cflat = -1.0
	b.cfly.mode = "butt"
	fx.text.clear()
	bf._fly(d, 2, Vector3(6.4, 5, 0), true, 0.016)
	check(_words() == ["철퍼덕!"], "떨어짐 %s" % [_words()])
	b.cfly = null
	bf._fly(d, 2, Vector3(6.4, 5, 0), true, 0.016)
	check(not d.has("fly"), "일어나면 끝")
	bf.free()
	_close()


# 평소 화면에 빛을 더하는 (가산) 재질이 없음. 판 전체는 tools/fx_sheet.gd --what quiet 가 훑음 (트리가 있어야 지어짐)
func test_no_additive() -> void:
	var bad := MeshInstance3D.new()
	bad.mesh = BoxMesh.new()
	var m := StandardMaterial3D.new()
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	bad.material_override = m
	check(Sheet.additive(bad).size() == 1, "훑기가 가산 재질을 찾음")
	bad.visible = false
	check(Sheet.additive(bad).is_empty(), "안 보이면 안 셈")
	bad.free()
	_open()
	var bf = BodyFx.new()
	bf._ready()
	var lf = preload("res://world/light_fx.gd").new()
	var mk = preload("res://world/marks.gd").new()
	mk.mark_circle(3, 3, 0, 1.5, 0xff3020, 500.0)
	mk.mark_cells([[1, 1, 0]], 0xffd23a, 500.0)
	fx.on_event(_launch(1, 2))
	fx.on_event(_hit(1, 2, {"crit": true}))
	_step(10.0)
	for n in [fx, bf, lf, mk]:
		check(Sheet.additive(n).is_empty(), "%s: 가산 재질 %s" % [n, Sheet.additive(n)])
		if n != fx:
			n.free()
	_close()
	for f in ["fx/effects.gd", "fx/ko.gd", "fx/fx.gd", "fx/card_fx.gd", "fx/comic_text.gd", "fx/comic.gdshader", "world/body_fx.gd", "world/marks.gd", "world/light_fx.gd", "world/shots.gd"]:
		var src := FileAccess.get_file_as_string("res://" + f)
		check(src != "" and not src.contains("BLEND_MODE_ADD") and not src.contains("blend_add"), "%s 에 가산 섞기 없음" % f)


# ---------- 누른 프레임의 준비 자세 (chars/body.gd press_attack) ----------
func _body(ch := "ninja"):
	Motion.clock = func(): return t.ms / 1000.0
	var b = load("res://chars/chars.gd").make_body(ch, Color(0.9, 0.3, 0.3))
	b.pid = 1
	return b


func test_press_starts_now() -> void:
	_open()
	var bodies = preload("res://world/bodies.gd").new()
	var b = _body()
	bodies.nodes = {1: {"body": b, "root": b}}
	bodies._on_action({"name": "dash"})
	check(b.act == null, "대시는 아님")
	bodies._on_action({"name": "push"})
	check(b.act != null and b._act_for(0.0).phase == "wind", "누른 프레임에 준비 자세")
	if b.act == null:
		return
	var id: int = b.act.id
	var t0: float = b.act.t0
	var first: Dictionary = C.BASIC_ATTACKS.ninja.chain[0]
	t.ms += 60.0
	var u: float = b._act_for(0.0).u
	b.on_event({"type": "attack", "who": 1, "char": "ninja", "n": 1, "air": false, "name": first.name, "windup": first.windup, "finish": false})
	check(b.act.id == id and b.act.t0 == t0 and not b.act.local and b._act_for(0.0).u >= u, "늦게 온 attack 은 확인만 — 처음부터 다시 안 틂")
	t.ms += 180.0
	check(b._act_for(0.0) != null, "확인됐으면 200ms 가 지나도 안 풀림")
	b.on_event({"type": "swing", "who": 1, "char": "ninja", "n": 1})
	check(b._act_for(0.0).phase == "strike", "swing 에 타격")
	Store.state.phase = "over"
	b.act = null
	bodies._on_action({"name": "push"})
	check(b.act == null, "판 중이 아니면 안 함")
	b.free()
	bodies.nodes = {}
	bodies.free()
	Motion.clock = Callable()
	_close()


func test_press_rejected_and_queue() -> void:
	_open()
	var b = _body()
	var p := _man(1, 1.0)
	b.press_attack(p)
	t.ms += 190.0
	check(b._act_for(0.0) != null, "190ms: 아직 기다림")
	t.ms += 11.0
	check(b._act_for(0.0) == null and b.act == null, "서버가 안 받은 공격은 200ms 안에 풀림")
	for no in [{"stunned": true}, {"controlling": true}, {"alive": false}]:
		var q := p.duplicate()
		q.merge(no, true)
		b.press_attack(q)
		check(b.act == null, "못 때릴 때는 안 함 %s" % [no])
	# 이어치기: 1타 → 후딜 중에 누름 → 후딜이 끝나는 프레임에 2타
	var L: Array = C.BASIC_ATTACKS.ninja.chain
	b.press_attack(p)
	b.on_event({"type": "attack", "who": 1, "char": "ninja", "n": 1, "air": false, "name": L[0].name, "windup": L[0].windup})
	var t0: float = b.act.t0
	t.ms += L[0].windup
	b.on_event({"type": "swing", "who": 1})
	t.ms += 20.0
	b.press_attack(p)
	b.basic_step(p)
	check(b.act.t0 == t0 and b.basic.queued, "후딜 중에 누르면 기억만")
	t.ms += L[0].rec
	b.basic_step(p)
	check(b.act.local and b.act.move == L[1].name and not b.basic.queued, "후딜이 끝나면 다음 타 (%s)" % b.act.move)
	# 내 어림과 서버가 다르면: 동작만 서버 것으로, 시각은 그대로
	t0 = b.act.t0
	t.ms += 50.0
	b.on_event({"type": "attack", "who": 1, "char": "ninja", "n": 1, "air": false, "name": L[0].name, "windup": L[0].windup})
	check(b.act.move == L[0].name and b.act.t0 == t0 and not b.act.get("local", false), "다른 타였으면 동작만 바꿈")
	# 맞으면 미리 누른 것도 버림
	b.basic.queued = true
	b.on_event({"type": "interrupt", "who": 1, "kind": "attack"})
	check(not b.basic.queued, "끊기면 미리 누른 평타를 버림")
	# 남의 몸은 예전 그대로: attack 이 오면 시작
	b.act = null
	b.basic.ready = -1.0
	b.on_event({"type": "attack", "who": 1, "char": "ninja", "n": 1, "air": false, "name": L[0].name, "windup": L[0].windup})
	check(b.act != null and not b.act.get("local", false) and is_equal_approx(b.act.t0, t.ms / 1000.0), "누르지 않았으면 attack 에서 시작")
	b.free()
	Motion.clock = Callable()
	_close()


# 블록 출렁: 칸이 몇이든 그리기 하나 (탱크 R 34칸이 34번 그려져 8명 판이 160번을 넘었음)
func test_pulse_one_draw() -> void:
	var m := Marks.new()
	m._pulse_mesh = BoxMesh.new()
	var cells := []
	for i in 34:
		cells.append([i % 6, i / 6, 1])
	m.block_pulse(cells, 0xffffff, 300.0, 0.2)
	check(m.get_child_count() == 1 and m.pulses.size() == 1, "34칸 출렁 = 노드 %d" % m.get_child_count())
	check(m.pulses[0].node.multimesh.instance_count == 34, "칸 수")
	m.block_pulse([null, [1, 2]], 0xffffff)
	check(m.get_child_count() == 1, "칸이 없으면 안 만듦")
	m.step()
	m.free()


# ---------- 둘째 조각 (docs/remake/interfaces-2.md D): 새 이벤트마다 소리·글자·효과 ----------
const NEW_EVENTS := {
	"trainWarn": {"n": 1, "ms": 2500}, "trainGo": {"n": 1}, "trainEnd": {"n": 1}, "trainSave": {"who": 2},
	"mudWarn": {"step": 1, "z": 1.0, "ms": 2000}, "mudRise": {"step": 1, "z": 1.0, "ms": 1500}, "mudIn": {"who": 2}, "mudOut": {"who": 2}, "mudSave": {"who": 2},
	"lastStand": {"who": 2}, "slab": {"id": 1, "k": "wall", "by": 2, "x": 5.0, "y": 5.0, "z": 0.0, "dx": 1.0, "dy": 0.0, "w": 3, "h": 2}, "slabCatch": {"who": 2, "id": 1},
	"slabEnd": {"id": 1, "x": 5.0, "y": 5.0, "why": "rail"}, "facade": {"id": 1, "who": 2, "ms": 1600}, "facadeTurn": {"id": 1, "by": 2, "ax": 1, "ay": 0, "ms": 800},
	"facadeFall": {"id": 1, "by": 2, "ax": 1, "ay": 0, "hit": [3.0], "window": [4.0]}, "hookOver": {"who": 2, "target": 3}, "hookZip": {"who": 2, "k": "rail", "to": [5.0, 0.5, 1.5], "ms": 300},
	"hookSwing": {"who": 2, "target": 3, "k": "", "ms": 900}, "hookSwingEnd": {"who": 2, "target": 3, "ok": true}, "crown": {"from": 2, "to": 3}, "nextMap": {"id": "subway"},
}
const SOUND_ONLY := ["nextMap"] # 맵 소개는 화면 (ui/) 이 하고 여기선 소리만
const SlabView := preload("res://world/slab_view.gd")
const HookFx := preload("res://world/hook_fx.gd")
const Co := preload("res://core/coords.gd")
const BL := preload("res://world/bblock_look.gd")


# 서버가 보내는 새 이벤트 이름이 이 표에 다 있고, 저마다 소리 하나 + 글자나 그림 하나
func test_new_events_all_wired() -> void:
	var doc := FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../../docs/remake/interfaces-2.md"))
	if doc != "":
		for k in NEW_EVENTS:
			check(k + " {" in doc or k in doc, "약속 문서에 없는 이름 " + k)
	var table := preload("res://audio/sfx.gd").comic_table()
	var SMath := preload("res://audio/sound_math.gd")
	var heard := FileAccess.get_file_as_string("res://audio/audio.gd")
	for k in NEW_EVENTS:
		var e: Dictionary = {"type": k}.merged(NEW_EVENTS[k])
		check(table.sfx.has(SMath.comic_event(table, e)), "소리 없음 " + k)
		check('"%s"' % k in heard, "소리 처리기에 없음 " + k)
		if k in SOUND_ONLY:
			continue
		var got := _shown_by(e)
		check(got > 0, "글자·그림 없음 " + k)


# 이벤트 하나를 새 판에 흘려 나온 글자 + 그림 수
func _shown_by(e: Dictionary) -> int:
	_open(1)
	Store.state.merge({"comic": true, "time": 1.0, "map": {"id": "subway"}, "sub": {"lanes": [[8, 9], [16, 17]], "dir": [1, -1], "v": 22}, "fac": [], "slabs": []}, true)
	var tree := Engine.get_main_loop() as SceneTree
	var root := Node3D.new()
	tree.root.add_child(root)
	root.add_child(fx)
	var sv := SlabView.new()
	var hk := HookFx.new()
	root.add_child(sv)
	root.add_child(hk)
	sv._ready()
	hk._ready()
	sv.fx_node = fx
	hk.fx_node = fx
	hk.effects = fx.effects
	for p in Store.state.players:
		p.yaw = 0.0
	Store.state.fac = [{"id": 1.0, "x": 5.0, "y": 5.0, "z": 0.0, "ax": 1.0, "ay": 0.0, "in": 500.0, "of": 1600.0, "by": 2.0}]
	sv.update(Store.state, 0.016)
	fx.on_event(e)
	sv.on_event(e)
	hk.on_event(e)
	if e.type == "lastStand": # 마지막 킬 글자가 지나간 뒤에 뜸
		_step(FXC.LAST.after)
	_step(120.0)
	var n: int = _words().size() + int(fx.effects.stats().get("stamps", 0)) + int(fx.effects.stats().get("chunks", 0))
	root.remove_child(fx)
	root.free()
	_close()
	return n


# '버텼다!' 는 늘 마지막 킬과 같은 틱에 옴: 느린 그림에서도 그 킬 글자가 지나간 뒤에 뜸 (순위가 낮아 살아 있으면 버려짐)
func test_last_stand_waits_for_kill_word() -> void:
	check(float(FXC.LAST.after) >= float(FXC.OTHERS_MS) + float(FXC.TEXT.ko.ms), "킬 글자보다 뒤")
	_open(1)
	Store.state.comic = true
	var heard := []
	var on := func(kind: String, i: Dictionary): if kind == "lastStand": heard.append(i.who)
	View.sound_cue.connect(on)
	fx.on_event({"type": "death", "who": 3, "by": 2, "cause": "crush", "x": 6.0, "y": 5.0, "z": 0.0})
	fx.on_event({"type": "lastStand", "who": 2})
	for k in 100: # 네 배 느린 그림으로 1초
		t.ms += 10.0
		fx.step(0.0025)
	check(not FXC.WORDS.last in _words() and heard.is_empty(), "킬 글자 동안엔 안 뜸 %s" % [_words()])
	_step(600.0)
	check(_words() == [FXC.WORDS.last] and heard == [2], "뒤에 글자와 소리 %s" % [_words()])
	View.sound_cue.disconnect(on)
	_close()


# 맞힌 뚫어뻥이 부풂 (글자·소리가 같은 때) · 갈고리 공중 평타 = 초승달 하나가 돌다 사라짐
func test_cup_swells_and_air_spin() -> void:
	var snd: Array = preload("res://audio/sfx.gd").comic_table().swell
	check(is_equal_approx(float(snd[0]), float(FXC.ROPE.swell_wait)), "부푸는 소리와 글자가 같은 때")
	_open(1)
	Store.state.comic = true
	for p in Store.state.players:
		p.yaw = 0.0
	var hk := HookFx.new()
	hk._ready()
	hk.fx_node = fx
	hk.effects = fx.effects
	hk.bodies = {"nodes": {}, "shown": {2: Vector3(5, 5, 0)}}
	hk.on_event({"type": "reload", "who": 2, "ammo": 3})
	hk.on_event({"type": "reload", "who": 2})
	check(_words().is_empty(), "붙은 글자 뒤에 나옴")
	_step(float(FXC.ROPE.swell_wait) + float(FXC.OTHERS_MS) + 40.0)
	check(_words() == [FXC.WORDS.swell], "부푸는 글자 하나 %s" % [_words()])
	hk.on_event({"type": "attack", "who": 2, "name": "갈고리 스핀", "windup": 150.0})
	hk.on_event({"type": "swing", "who": 2})
	hk.step()
	check(hk.spins.size() == 1 and hk.spins[0].arc.mesh == hk._spin_mesh and not hk.spins[0].has("mat"), "만화 판은 먹선 초승달")
	hk.spins[0].t0 -= C.SPIN_ARC_MS + 60.0
	hk.step()
	check(hk.spins.is_empty(), "한 바퀴 뒤 사라짐")
	hk.free()
	_close()


# 화면이 앞질러 그리는 값이 서버와 같음 (godot/server ConfigCrew.cs) — 물건 빠르기·돌리기·집 크기
func test_crew_numbers_match_server() -> void:
	var cs := FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../server/src/Tetrafall.Core/ConfigCrew.cs"))
	if cs == "":
		return
	var num := func(key: String) -> float:
		var re := RegEx.create_from_string("\\b%s = ([0-9.]+)" % key)
		var m := re.search(cs)
		return float(m.get_string(1)) if m != null else NAN
	for q in [["SLAB_SPEED", FXC.SLAB.speed], ["SLAB_LEN", FXC.SLAB.len], ["SWING_MS", FXC.ROPE.swing_ms], ["SWING_TURNS", FXC.ROPE.turns], ["SWING_R", FXC.ROPE.radius], ["SWING_LIFT", FXC.ROPE.lift], ["FAC_H", float(FXC.HOUSE.h)], ["FAC_WINDOW", float(FXC.HOUSE.win)]]:
		check(is_equal_approx(num.call(q[0]), float(q[1])), "%s 서버 %s ≠ 화면 %s" % [q[0], num.call(q[0]), q[1]])
	check(int(C.BUILDER_WALL_WIDTH) == int(FXC.HOUSE.w), "집 폭")


# 집 앞면: 남은 시간이 0 일 때 딱 누움, 그전엔 서 있음, 되밀리면 이어서. 자리는 앞으로 다섯 칸 × 세 칸에 창문 하나
func test_house_falls_on_time() -> void:
	check(is_equal_approx(BL.house_tilt(0.0, 1600.0, false, 0.0), PI / 2), "0 에 누움")
	for ms in 60:
		check(BL.house_tilt(1500.0 - ms, 1600.0, false, float(ms * 7)) < 0.1, "세운 직후엔 곧게")
	var last := 0.0
	for left in range(int(FXC.HOUSE.drop_ms) - 60, -1, -20):
		var a := BL.house_tilt(left, 1600.0, false, 0.0)
		check(a >= last, "넘어갈 땐 되돌아오지 않음")
		last = a
	var cells := BL.house_cells(5, 5, 1, 0)
	check(cells.size() == 15 and cells.all(func(c): return c[0] >= 6 and c[0] <= 10 and absi(c[1] - 5) <= 1), "앞 5×3칸")
	check(cells.filter(func(c): return c[2]).map(func(c): return [c[0], c[1]]) == [[8, 5]], "창문은 가운데 줄 셋째 칸")
	# 넘어간 집의 창문 구멍이 그 칸 위에 옴 (구멍 가운데 = 바닥에서 셋째 칸)
	var hole: Vector3 = SlabView.house_xf(5, 5, 0.0, 1, 0, PI / 2) * Vector3(0, 0, float(FXC.HOUSE.win) - 0.5)
	check(Vector2(hole.x, hole.y).distance_to(Vector2(8.5, 5.5)) < 0.01, "창문 구멍 자리 %s" % hole)


# 소품·난간 위에 세운 집은 끝이 낮은 바닥에 닿게 더 기울고, 눈이 집·벽 속에 있으면 그동안 안 그림 (1인칭이 새까매지지 않게)
func test_house_sags_and_hides_around_the_eye() -> void:
	check(SlabView.sag_of([0.0, 0.0, 0.0, 0.0, 0.0]) == 0.0, "같은 높이면 그대로 누움")
	check(is_equal_approx(SlabView.sag_of([1.0, 1.0, 1.0, 1.0, 1.0]), atan2(1.0, 5.0)), "한 칸 높으면 끝이 바닥에 닿음")
	check(is_equal_approx(SlabView.sag_of([2.0, 0.0, 2.0, 2.0, null]), 0.0), "가운데가 받치면 안 기욺")
	check(is_equal_approx(SlabView.sag_of([1.0, null, null, null, null]), atan2(1.0, 1.0)) and SlabView.sag_of([null, null]) == 0.0, "판 밖은 안 셈")
	var K: Dictionary = FXC.HOUSE
	var up := SlabView.house_xf(4, 6, 0.0, 1, 0, 0.0)
	var lo := Vector3(-float(K.w) / 2.0, -float(K.t) / 2.0, 0)
	var hi := Vector3(float(K.w) / 2.0, float(K.t) / 2.0, K.h)
	check(SlabView.eye_in(Vector3(4.5, 6.5, 1.5), up, lo, hi) and not SlabView.eye_in(Vector3(5.6, 6.5, 1.5), up, lo, hi), "선 집: 그 칸 안에서만")
	var down := SlabView.house_xf(4, 6, 1.0, 1, 0, PI / 2)
	check(SlabView.eye_in(Vector3(7.5, 6.5, 1.1), down, lo, hi) and not SlabView.eye_in(Vector3(7.5, 6.5, 1.0 + C.EYE_HEIGHT), down, lo, hi), "누운 집은 바닥에 납작 — 그 위에 선 눈은 밖")
	check(not SlabView.eye_in(null, up, lo, hi), "카메라가 없으면 그림")


# 날아가는 물건: 스냅샷 사이를 서버 빠르기로 앞지르되 늦으면 멈춤, 넓은 면이 나는 쪽과 직각, 벽은 판자 부품으로
func test_slab_flies_between_snapshots() -> void:
	var s := {"id": 1, "k": "wall", "x": 4.0, "y": 5.0, "z": 0.0, "dx": 0.0, "dy": 1.0, "w": 3, "h": 2, "by": 1, "age": 0.0}
	check(is_equal_approx(SlabView.slab_at(s, 50.0).y, 5.0 + 11.0 * 0.05), "50ms 앞")
	check(is_equal_approx(SlabView.slab_at(s, 900.0).y, 5.0 + 11.0 * float(FXC.SLAB.lead_ms) / 1000.0), "스냅샷이 끊기면 멈춤")
	var xf := SlabView.slab_xf(Vector3.ZERO, 0.0, 1.0, 0.0)
	check(absf((xf.basis * Vector3(1, 0, 0)).dot(Vector3(0, 1, 0))) < 0.001, "넓은 면이 나는 쪽을 봄")
	check((SlabView.slab_xf(Vector3.ZERO, 0.0, 1.0, 0.2) * Vector3(0, 0, 2)).y > 0.1, "앞으로 누움")
	var v := SlabView.new()
	v._ready()
	v.bblocks = {"flying": []}
	v.update({"time": 1.0, "slabs": [s]}, 0.016)
	check(v.bblocks.flying.size() == 6 and v.bblocks.flying.filter(func(f): return f.kind == "lattice").size() == 3, "벽 여섯 칸 (윗줄은 격자)")
	v.update({"time": 2.0, "slabs": []}, 0.016)
	check(v.bblocks.flying.is_empty(), "끝나면 치움")
	# 뽑은 것 알아보기: 사라진 소품·사라진 블록 칸
	var ps := [{"x": 1, "y": 1, "k": "ac"}, {"x": 6, "y": 6, "k": "tank"}]
	check(SlabView.gone_prop(ps, [ps[0]], Vector2(5, 5)).k == "tank" and SlabView.gone_prop(ps, ps, Vector2(5, 5)).is_empty(), "사라진 소품")
	var a := PackedByteArray()
	a.resize(8 * 8 * 2)
	var b := a.duplicate()
	a[8 * 2 + 3] = 3
	a[8 * 2 + 4] = 3
	b[0] = 0
	var got := SlabView.gone_cells(a, b, Vector3i(8, 8, 2), Vector2(4, 3))
	check(got.size() == 2 and is_equal_approx(got[0][0], -0.5) and got[0][2] == 0, "사라진 블록 칸 %s" % str(got))
	v.free()


# 효과 수준·글자 수: 여덟 명이 한꺼번에 기술을 써도 글자는 여섯을 안 넘고 내 글자가 남음
func test_eight_skills_at_once_keep_words_few() -> void:
	_open(1)
	for p in Store.state.players:
		p.yaw = 0.0
	Store.state.comic = true
	for i in 8:
		fx.on_event(_launch(i + 1, (i + 1) % 8 + 1))
		fx.on_event(_hit(i + 1, (i + 1) % 8 + 1, {"kind": ["push", "slab", "hook", "swing", "zip", "facade", "swingBump", "push"][i], "finish": true}))
		fx.on_event({"type": "mudIn", "who": i + 1})
	var most := 0
	for k in 40:
		_step(16.0)
		most = maxi(most, _words().size())
	check(most > 0 and most <= 6, "동시에 뜬 글자 %d" % most)
	_close()


# 빙글빙글 그림: 뚫어뻥은 줄 끝에서 얼굴에 붙고 손에는 줄만 (하나가 둘로 안 보임), 줄이 몸 사이로 길게 보임. 1인칭으로 붙들리면 컵이 눈앞을 안 가림
func test_swing_rope_shows() -> void:
	var W: Dictionary = FXC.ROPE.whirl
	var hk = load("res://world/hook_fx.gd").new()
	var c: Dictionary = hk.make_chain(true)
	var h := Vector3(0.45, 0, 1.2)
	var face := Vector3(1.9, 0, 1.4) # 서버 반지름 1.5 + whirl.out 에서 고개가 안쪽으로 기운 만큼
	hk._turn_rope(c, h, face, 1000.0, 0.5)
	check(c.head.visible and Co.game(c.head.transform.origin).distance_to(face) < 0.15, "컵은 얼굴에")
	var box: AABB = c.mesh.mesh.get_aabb()
	check(box.size.x > 0.45 and box.size.z > 0.1, "줄이 보이고 뒤로 휨 %s" % box.size)
	hk._turn_rope(c, h, face, 1000.0, 0.5, true)
	check(not c.head.visible, "내 얼굴에 붙은 컵은 안 그림")
	check(float(W.out) > 0.4 and float(W.out) < 1.0, "화면에서만 바깥으로")
	hk.turns[3] = {}
	check(hk.cup_out(3) and not hk.cup_out(4), "컵이 나가 있음")
	hk.free()


# 무엇을 뽑았는지 못 찾아도 (스냅샷을 건너뜀) 맵마다 그 맵 물건으로 — 옥상·지하철에서 드럼통을 찾다 멈추던 것
func test_unknown_prop_in_every_map() -> void:
	var was: Dictionary = Store.state
	for map in ["roof", "subway", "site"]:
		Store.state = {"map": {"id": map}}
		var v = SlabView.new()
		v._mat = StandardMaterial3D.new()
		var n = v._make("prop", {"w": 1, "h": 1, "map": v._map_id()})
		check(n.mesh != null and n.mesh.get_surface_count() > 0, map)
		v.free()
	Store.state = was


# '땡땡땡!': 예고 내내, 굴마다. 싸움 글자를 밀어내지 않고, 전철이 들어오면 그침
func test_bell_words_all_through_warning() -> void:
	_open(1)
	Store.state.merge({"comic": true, "time": 1.0, "map": {"id": "subway"}, "sub": {"lanes": [[8, 9], [16, 17]], "dir": [1, -1], "v": 22, "in": 2500.0, "on": null}}, true)
	var bell: String = FXC.WORDS.train_warn
	fx.on_event({"type": "trainWarn", "n": 1, "ms": 2500})
	var rang := 0
	var was := 0
	var most := 0
	for i in 25:
		_step(100.0)
		var n := _words().count(bell)
		most = maxi(most, n)
		rang += int(n > 0 and was == 0)
		was = n
	check(most == 2, "굴마다 하나 (%d)" % most)
	check(rang >= 3, "예고 동안 되풀이 %d번" % rang)
	_step(1500.0)
	check(_words().is_empty(), "예고가 끝나면 그침")
	fx.on_event({"type": "trainWarn", "n": 2, "ms": 2500})
	_step(300.0)
	Store.state.sub.on = 0.0
	_step(700.0)
	check(not _words().has(bell), "전철이 들어오면 그침")
	Store.state.sub.on = null
	for i in FXC.TEXT_MAX:
		fx.text.pop("쾅!", Vector3(2.0 + i * 9.0, 5.0, 1.0), "big", {"ms": 5000.0})
	fx._bell_words()
	check(_words().count("쾅!") == FXC.TEXT_MAX and not _words().has(bell), "싸움 글자를 안 밀어냄 %s" % str(_words()))
	_close()


# 탱크 R: 만화 판에서는 지금 맵의 바닥이 들려 올라옴 (먹선 있는 인쇄 재질, 새 색 없음, 그리기 한 벌)
func test_quake_lifts_the_map_floor() -> void:
	var Marks := preload("res://world/marks.gd")
	var keep_state = Store.state
	var tops := {}
	for id in ["roof", "subway", "site", ""]:
		Store.state = {"comic": true, "map": {"id": id}}
		var m = Marks.new()
		m.quake_rise([[1, 1, 1], [2, 1, 1], [2, 2, 1]], 1000.0, 7)
		m.step()
		var L: Dictionary = Marks.floor_look(id)
		var node: MultiMeshInstance3D = m.quakes[0].node
		var mat: ShaderMaterial = node.material_override
		check(node.multimesh.instance_count == 3 and node.multimesh.mesh.get_surface_count() == 1 and m.quakes.size() == 1, "%s: 칸 셋이 한 벌" % id)
		check(mat.next_pass != null, "%s: 먹선" % id)
		var a: Array = node.multimesh.mesh.surface_get_arrays(0)
		var ok := {}
		for c in [L.a, L.edge, L.side[0], L.side[1], 0x0e0a1a] + ([L.line] if L.planks > 0 else []):
			ok[Co.color(c).to_html()] = true
		var used := {}
		var box: AABB = node.multimesh.mesh.get_aabb()
		for c in a[Mesh.ARRAY_COLOR]:
			used[c.to_html()] = true
		check(used.size() == ok.size() and used.keys().all(func(c): return ok.keys().any(func(o): return Color(o).is_equal_approx(Color(c)) or absf(Color(o).r - Color(c).r) + absf(Color(o).g - Color(c).g) + absf(Color(o).b - Color(c).b) < 0.02)), "%s: 맵 바닥 색만 %s" % [id, used.keys()])
		check(box.size.x <= 1.001 and box.size.z <= 1.001 and box.end.y >= 0.5 and box.end.y < 0.51 and absf(box.position.y + 0.5) < 0.01, "%s: 한 칸 크기 %s" % [id, box])
		tops[L.a] = true
		m.free()
	check(tops.size() == 3, "맵마다 다른 바닥")
	Store.state = keep_state


# 부서지는 블록 (Y3): 금은 부스러기만, 부서지면 조각이 튀고 글자는 부른 쪽이 말할 때만 (world/pile_view.gd 가 고름)
func test_piece_break_pictures() -> void:
	_open(1)
	Store.state.comic = true
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(fx)
	var cells := [Vector3i(4, 4, 0), Vector3i(5, 4, 0)]
	var cols := [Color.RED, Color.BLUE]
	fx.cards.piece_crack(cells, cols)
	_step(16.0)
	check(_words().is_empty(), "금에는 글자 없음")
	fx.cards.piece_break(cells, cols, false, false)
	_step(16.0)
	check(_words().is_empty() and int(fx.effects.stats().get("chunks", 0)) > 0, "조용히 부서짐: 조각만 %s" % fx.effects.stats())
	fx.cards.piece_break(cells, cols, true, true)
	_step(16.0)
	check(_words().size() == 1, "내가 밟고 있던 것은 글자 하나 (%d)" % _words().size())
	tree.root.remove_child(fx)
	_close()
