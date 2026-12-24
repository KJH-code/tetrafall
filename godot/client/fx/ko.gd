# KO (F1): 낙사 = 멀어지는 비명 글자 + 1.1초 뒤 하늘에 별 반짝 · 깔림 = '납작!' + 먼지·조각 · 마지막 킬 = 느린 화면 + 그 자리로 줌 + 집중선. 수치 fx/fx_config.gd KO, 줌은 config KO_FINAL_*
# 화면 시계를 느리게 하는 곳은 여기 (마지막 킬) 하나. 소리는 audio/ 가 서버 이벤트로 스스로 냄 (별 반짝 = comic.json starMs)
extends Node3D

const C := preload("res://core/config.gd")
const Co := preload("res://core/coords.gd")
const FM := preload("res://fx/fx_math.gd")
const FXC := preload("res://fx/fx_config.gd")
const Effects := preload("res://fx/effects.gd")

var fx # effects.gd
var post := func(_px: float, _ms: float) -> void: pass # 색 어긋남 (fx.gd 가 print_post 에 이음)
var slow := {} # 마지막 킬 느린 화면 {start, until, x, y, z}


# 서버 death 이벤트. big = 나와 상관있음 (죽은 사람·죽인 사람이 나)
func death(e: Dictionary, big: bool) -> void:
	var p := Vector3(float(e.get("x", 0)), float(e.get("y", 0)), float(e.get("z", 0)))
	if e.get("cause") == "crush":
		crush(p, big)
	elif e.get("cause") == "train":
		train(p, float(e.get("dir", 1)), big)
	elif e.get("cause") == "mud":
		mud(p, big)
	elif e.get("out") != null:
		fall(p, e.out, big)
	else:
		fx.star(p + Vector3(0, 0, 1.0), 1.4, 160.0, FXC.COL.yellow)
		fx.puffs(p, FXC.count(5, fx.lv), 0.7, 500.0)


# 떨어짐: 비명 글자가 바깥·아래로 멀어지고, 비명이 끝날 때쯤 떨어진 쪽 하늘에 별이 반짝
func fall(p: Vector3, out: Dictionary, big: bool) -> void:
	var K: Dictionary = FXC.KO
	var o := Vector3(float(out.get("x", 0)), float(out.get("y", 0)), 0.0)
	var at := Vector3(p.x, p.y, maxf(p.z, -0.5))
	if fx.text != null:
		fx.text.pop(FXC.WORDS.fall, at + Vector3(0, 0, 0.6), "ko" if big else "big", {"mine": big, "ms": K.fall_ms, "vel": o * 2.5 + Vector3(0, 0, -1.2), "fill": FXC.COL.paper, "tint": FXC.COL.sky})
		if big:
			fx.text.focus_at(at)
	fx.puffs(at, FXC.count(5, fx.lv), 0.6, 420.0, 1.6)
	var star := at + o * float(K.star_out)
	star.z = float(K.star_z)
	fx.stamp("twinkle", star, K.star[0], K.star[1], FXC.COL.yellow, {"delay": K.star_ms, "pop": true, "rot": 0.2, "spin": 1.6, "order": 2, "fade": 0.6, "to": float(K.star[0]) * 0.5})


func crush(p: Vector3, big: bool) -> void:
	var K: Dictionary = FXC.KO
	var base := p + Vector3(0, 0, 0.1)
	if fx.text != null:
		fx.text.pop(FXC.WORDS.crush, p + Vector3(0, 0, 1.2), "ko", {"mine": big})
		if big:
			fx.text.focus_at(p)
	fx.stamp("crack", base, 2.4, 900.0, FXC.COL.ink, {"mode": fx.FLAT, "order": 0, "fade": 0.7})
	fx.shock(base, K.crush_ring * 0.5, 320.0)
	fx.puffs(base, FXC.count(K.crush_puffs[0], fx.lv), K.crush_puffs[1], 560.0, 3.6, 0.6)
	fx.chunks(base + Vector3(0, 0, 0.4), null, FXC.COL.dust, FXC.count(K.crush_chunks[0], fx.lv), K.crush_chunks[1], K.crush_chunks[2])


# 전철에 치임: 앞유리에 철썩 붙어 실려 감. 글자도 전철을 따라감
func train(p: Vector3, dir: float, big: bool) -> void:
	var K: Dictionary = FXC.TRAIN
	var sub = Store.state.get("sub")
	if not sub is Dictionary:
		sub = {}
	var at := p + Vector3(0, 0, 1.2)
	var d := Vector3(0, dir, 0)
	fx.star(at, K.hit[0], 170.0)
	fx.lines(at, d, FXC.count(K.hit[1], fx.lv), 1.5, 220.0, 0.8, 0.5)
	fx.puffs(p + Vector3(0, 0, 0.2), FXC.count(5, fx.lv), 0.7, 480.0, 3.2)
	if fx.text != null:
		fx.text.pop(FXC.WORDS.train, at + Vector3(0, 0, K.word_up), "ko" if big else "big", {"mine": big, "vel": d * float(sub.get("v", 0.0)) * float(K.word_v), "ms": K.word_ms})
		if big:
			fx.text.focus_at(at)
	if big:
		fx.shake(FXC.HIT.crit.shake[1], FXC.HIT.crit.shake_ms)


# 시멘트에 굳음: 딱! 하고 금이 가고 가루가 떨어짐 (동상은 몸이 스스로 함)
func mud(p: Vector3, big: bool) -> void:
	var M: Dictionary = FXC.MUD
	var at := p + Vector3(0, 0, 0.9)
	fx.star(at, 1.4, 150.0)
	fx.stamp("crack", p + Vector3(0, 0, 0.75), M.set[0], 900.0, FXC.COL.ink, {"mode": fx.FLAT, "order": 0, "fade": 0.7})
	fx.bits("chip", at, null, FXC.count(M.set[1], fx.lv), 4.2, 0.26, M.col)
	fx.puffs(at, FXC.count(4, fx.lv), 0.6, 480.0, 2.0, 0.3, 0.0, M.col)
	if fx.text != null:
		fx.text.pop(FXC.WORDS.mud, p + Vector3(0, 0, 2.4), "ko" if big else "big", {"mine": big, "fill": FXC.COL.paper, "tint": FXC.COL.shade})
		if big:
			fx.text.focus_at(at)


# 서버 finalKill 이벤트: 판을 끝낸 킬 → 느린 화면 + 그 자리로 줌
func final(e: Dictionary) -> void:
	var now := Effects.now_ms()
	slow = {"start": now, "until": now + float(FXC.KO.final[0]), "x": float(e.get("x", 0)), "y": float(e.get("y", 0)), "z": float(e.get("z", 0))}
	var at := Vector3(slow.x, slow.y, maxf(slow.z, 0.0) + 0.8)
	if fx.text != null:
		fx.text.focus_at(at, FXC.FOCUS.ms * 1.5)
	post.call(FXC.HIT.crit.mis[0], FXC.HIT.crit.mis[1] * 2.0)


# 마지막 킬 느린 화면이 남은 ms
func slow_left() -> float:
	return maxf(0.0, slow["until"] - Effects.now_ms()) if not slow.is_empty() else 0.0


# 화면 시계 배율: 앞 60% 는 느리게, 뒤 40% 동안 원래대로
func time_scale(now := Effects.now_ms()) -> float:
	return FM.time_scale(now, slow, float(FXC.KO.final[1]))


# 카메라를 정한 뒤: 마지막 킬 줌 (시야를 좁히고 그 자리를 봄)
func cam_hook(cam: Camera3D, now := Effects.now_ms()) -> void:
	var k := FM.final_k(now, slow)
	if k <= 0.0:
		return
	var target := Co.gxyz(slow.x, slow.y, slow.z + 0.8)
	var look := cam.position - cam.basis.z # 카메라 자리는 rig 안 로컬 (rig 은 원점) — 트리 밖 (테스트) 에서도 됨
	look = look.lerp(target, k * C.KO_FINAL_LOOK)
	var dirv := (look - cam.position).normalized()
	cam.look_at_from_position(cam.position, look, Vector3.UP if absf(dirv.y) < 0.999 else Vector3.FORWARD)
	cam.fov *= 1.0 - k * (1.0 - C.KO_FINAL_ZOOM)
