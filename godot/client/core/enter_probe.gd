# 대기실 → 판 들어가기 재기 (자동 조종 --lobby-frames · --enter-shots <폴더>).
#   대기실 프레임 간격: 대기실에 들어와 SKIP_MS 뒤부터 시작까지 평균·99%·최대·OVER 배 넘은 수 (대기실에서 미리 그리기가 끊기게 하는지)
#   들어가는 순간: 대기실을 떠난 프레임부터 SHOT_MS 동안 프레임마다 화면을 저장 (<순번>_<ms>.jpg) — 까만·엉뚱한 화면이 끼는지
extends Node

const SKIP_MS := 1500.0
const OVER := 1.8 # 중앙값의 이 배 넘으면 '끊김' 으로 셈
const SHOT_MS := 4500.0
const SHOT_MAX := 160
const JPG_Q := 0.8

var dir := "" # 비어 있으면 안 찍음
var frames_on := false
var _last := 0
var _since := -1.0
var _gaps := PackedFloat32Array()
var _left := -1.0 # 대기실을 떠난 때
var _n := 0
var _was := false


func _ready() -> void:
	process_priority = 1001
	if dir != "":
		DirAccess.make_dir_recursive_absolute(dir)


func _process(_d: float) -> void:
	var now := Time.get_ticks_usec()
	var gap := (now - _last) / 1000.0 if _last > 0 else 0.0
	_last = now
	var lobby: bool = Store.in_room() and Store.phase() == "lobby"
	if lobby:
		if _since < 0.0:
			_since = now / 1000.0
		elif now / 1000.0 - _since > SKIP_MS:
			_gaps.append(gap)
	elif _was:
		_left = now / 1000.0
		if frames_on:
			print("[대기실 프레임] %s" % line(_gaps))
	_was = lobby
	if dir != "" and _left >= 0.0 and now / 1000.0 - _left < SHOT_MS and _n < SHOT_MAX:
		var img := get_viewport().get_texture().get_image()
		img.save_jpg("%s/%03d_%04d.jpg" % [dir, _n, int(now / 1000.0 - _left)], JPG_Q)
		_n += 1
		_last = Time.get_ticks_usec()


static func line(gaps: PackedFloat32Array) -> String:
	if gaps.is_empty():
		return "없음"
	var s := Array(gaps)
	s.sort()
	var mid: float = s[s.size() / 2]
	var sum := 0.0
	for v in s:
		sum += v
	return "%d개 · 평균 %.1fms · 중앙 %.1f · 99%% %.1f · 최대 %.1f · 끊김 (중앙 ×%.1f 넘음) %d번 · 큰 것 %s" % [s.size(), sum / s.size(), mid, s[mini(s.size() - 1, int(s.size() * 0.99))], s[-1], OVER, s.filter(func(v): return v > mid * OVER).size(), str(s.slice(-8).map(func(v): return snappedf(v, 0.1)))]
