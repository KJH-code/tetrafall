# 인쇄 만화판 소리 (A1, 2026-12-23): audio/comic/comic.json 의 sfx 를 먼저 찾고 없으면 구운 녹음본 — 같은 이름 (go 등) 이면 만화판이 이김
# 효과음 재생 (client/sound.js 자리): 구운 녹음본 (audio/baked, tools/bake-audio.cjs) 을 재생기 묶음으로 틈.
# 버스: SFX (슬로모션 저역 필터·크기) · SFXDirect (마지막 킬 소리, 필터 안 거침) · 좌우가 있는 소리는 좌우 칸 (PAN_STEPS, 0.1 단위) 버스 (패너) → SFX.
# 재생은 버스마다 AudioStreamPolyphonic 하나 (play_stream 이 AudioStreamPlayer.play() 보다 ~14배 가벼움 — 웹 프레임 비용, 2026-10-31)
# 크기 = 녹음 gain (굽기 전 원래 크기) × 거리 감쇠 × vol, 버스 = SFX_VOLUME × 설정 sfx. 높낮이는 녹음본 여러 개 + ±SFX_DETUNE/2 흔들기
extends Node

const C := preload("res://core/config.gd")
const Opts := preload("res://core/opts.gd")
const SM := preload("res://audio/sound_math.gd")

const PAN_STEPS := 10 # 좌우 칸: -1 ~ 1 을 0.1 씩 (21 버스)
const VOICES := 32 # 버스마다 동시에
const LIMIT_DB := -1.0 # 다 섞은 소리의 최고값 (Master)
const BAKED := "res://audio/baked/"
const COMIC := "comic/" # res://audio/comic/ (파일 이름 앞에 붙여 구분)

var pack = null # sfx_pack.gd (웹: 효과음 wav 를 따로 받음, 없으면 null)
var manifest := {}
var comic := {} # comic.json (sfx 의 file 앞에 COMIC 을 붙여 둠)
var last_pick := {} # 키 → 앞에 튼 녹음 번호 (같은 것이 잇달아 안 나게)
var recent: Array = [] # 최근에 튼 키 (확인용, 32개)
var warm: Array = [] # 미리 읽을 만화판 파일 (프레임마다 하나 — 첫 타격 때 읽으면 끊김). 웹은 묶음이 붙은 뒤 (pack_ready)
var log_on := false # 실행 인자 --sfx-log (웹 ?sfx-log): 파일마다 처음 튼 때 한 줄 (tools/web_start.cjs 가 봄)
var logged := {}
var streams := {} # 파일 이름 -> AudioStream (처음 쓸 때 부름)
var pan_players: Array = [] # 좌우 칸마다 폴리포닉 재생기 (가운데 = PAN_STEPS 번)
var direct_player: AudioStreamPlayer
var listener = null # Vector4(x, y, z, yaw) 내 귀 (카메라, 게임 좌표)
var slow_rate := 1.0
var slow_on := false
var lowpass: AudioEffectLowPassFilter
var sfx_bus := -1
var played := 0 # 튼 소리 수 (헤드리스 확인용)


func _ready() -> void:
	manifest = JSON.parse_string(FileAccess.get_file_as_string(BAKED + "manifest.json"))
	comic = comic_table()
	log_on = Opts.has("sfx-log")
	_warm_comic()
	sfx_bus = _bus("SFX", "Master")
	lowpass = AudioEffectLowPassFilter.new()
	lowpass.cutoff_hz = 20000
	AudioServer.add_bus_effect(sfx_bus, lowpass)
	_bus("SFXDirect", "Master")
	if not _has_limiter(): # 한 방 + 꼬리음 + 비명이 여럿 겹쳐도 안 깨지게 마지막에 최고값만 누름
		var lim := AudioEffectHardLimiter.new()
		lim.ceiling_db = LIMIT_DB
		AudioServer.add_bus_effect(0, lim)
	for i in PAN_STEPS * 2 + 1:
		var pan := float(i - PAN_STEPS) / PAN_STEPS
		if i == PAN_STEPS:
			pan_players.append(_poly("SFX")) # 가운데는 패너 없이
			continue
		var b := _bus("SFXPan%d" % i, "SFX")
		if AudioServer.get_bus_effect_count(b) == 0:
			var pe := AudioEffectPanner.new()
			pe.pan = pan
			AudioServer.add_bus_effect(b, pe)
		pan_players.append(_poly("SFXPan%d" % i))
	direct_player = _poly("SFXDirect")
	set_volume(1.0)


# 만화판 소리 표 (테스트·music.gd·voice.gd 도 읽음)
static func comic_table() -> Dictionary:
	var t: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://audio/comic/comic.json"))
	for list in t.sfx.values():
		for rec in list:
			rec.file = COMIC + str(rec.file)
	return t


# 지금 읽을 수 있는 만화판 소리를 미리 읽을 줄에
func _warm_comic() -> void:
	warm.clear()
	for list in comic.sfx.values():
		for rec in list:
			if ready_file(rec.file):
				warm.append(rec.file)
	set_process(not warm.is_empty())


func _process(_dt: float) -> void:
	if warm.is_empty():
		set_process(false)
		return
	stream(warm.pop_back())


static func _has_limiter() -> bool:
	for i in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0, i) is AudioEffectHardLimiter:
			return true
	return false


func _poly(bus: String) -> AudioStreamPlayer:
	var p := _player(bus)
	var ps := AudioStreamPolyphonic.new()
	ps.polyphony = VOICES
	p.stream = ps
	return p


func _voice(p: AudioStreamPlayer) -> AudioStreamPlaybackPolyphonic:
	if not p.playing:
		p.play()
	return p.get_stream_playback() as AudioStreamPlaybackPolyphonic


static func _bus(name: String, send: String) -> int:
	var i := AudioServer.get_bus_index(name)
	if i < 0:
		AudioServer.add_bus()
		i = AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, name)
	AudioServer.set_bus_send(i, send)
	return i


func _player(bus: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = bus
	add_child(p)
	return p


func stream(file: String) -> AudioStream:
	if not streams.has(file):
		if not ready_file(file): # 웹 효과음 묶음 (sfx_pack.gd) 이 아직 안 왔음 — 조용히 넘어감 (null 은 캐시 안 함)
			return null
		streams[file] = load(("res://audio/" if file.begins_with(COMIC) else BAKED) + file)
	return streams[file]


# 이 파일을 지금 읽을 수 있나 (웹에서 묶음이 오기 전이면 거짓)
func ready_file(file: String) -> bool:
	return pack == null or pack.has_file(file)


# 효과음 묶음이 붙여졌을 때 (sfx_pack.gd): 만화판 소리를 미리 읽음 (null 은 캐시 안 해서 다음 소리부터 바로 읽힘)
func pack_ready() -> void:
	_warm_comic()


# 확인용 한 줄 (--sfx-log): 이 파일을 처음 틂
func note(file: String) -> void:
	if log_on and not logged.has(file):
		logged[file] = true
		print("[소리] ", file)


# 설정의 효과음 크기 (0~1)
func set_volume(v: float) -> void:
	var db := linear_to_db(maxf(0.0001, C.SFX_VOLUME * v))
	AudioServer.set_bus_volume_db(sfx_bus, db + (linear_to_db(C.SFX_KO.slowGain) if slow_on else 0.0))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("SFXDirect"), db)


func has(key: String) -> bool:
	return not recs(key).is_empty()


# 소리 key 의 녹음 목록 (만화판 먼저)
func recs(key: String) -> Array:
	return comic.get("sfx", {}).get(key, manifest.get("sfx", {}).get(key, []))


# 좌우 (-1~1) → 버스 이름
func pan_bus(pan: float) -> StringName:
	return pan_players[clampi(roundi(pan * PAN_STEPS), -PAN_STEPS, PAN_STEPS) + PAN_STEPS].bus


# 소리 key 를 틈. dist = 내 몸에서 거리 (0 = 내 소리, null = 모름), pos = 소리 난 곳 (게임 좌표 Vector3), vol 배율, delay 초, rate = 높낮이 배율
func play(key: String, dist = null, pos = null, vol := 1.0, delay := 0.0, direct := false, rate := 1.0) -> void:
	var list := recs(key)
	if pack != null and pack.split: # 묶음이 오기 전이면 이미 있는 녹음 중에서만 (카드 넘김 0번처럼 첫 pck 에 남은 것)
		list = list.filter(func(r): return pack.has_file(r.file))
	if list.is_empty():
		return
	var i := SM.pick_other(list.size(), int(last_pick.get(key, -1)), randi())
	last_pick[key] = i
	recent.append(key)
	if recent.size() > 32:
		recent.pop_front()
	play_list([list[i]], dist, pos, vol, delay, direct, rate)


# 녹음 목록 [{file, gain}] 중 하나 (manifest 의 sfx 밖 묶음 — 타이틀 효과 등)
func play_list(list: Array, dist = null, pos = null, vol := 1.0, delay := 0.0, direct := false, rate := 1.0) -> void:
	if list.is_empty() or not is_inside_tree(): # 트리 밖 (테스트 러너) 이면 고르기까지만
		return
	var rec: Dictionary = list[randi() % list.size()]
	var lp := SM.listen(dist, pos, listener)
	var p: AudioStreamPlayer = direct_player if direct else pan_players[clampi(roundi(lp.y * PAN_STEPS), -PAN_STEPS, PAN_STEPS) + PAN_STEPS]
	var st := stream(rec.file)
	if st == null: # 웹 효과음 묶음이 아직 안 옴 (W53)
		return
	var db := linear_to_db(maxf(0.00001, float(rec.gain) * lp.x * vol))
	note(rec.file)
	var pitch := (1.0 + randf_range(-1, 1) * C.SFX_DETUNE * 0.5) * rate * (1.0 if direct else slow_rate)
	played += 1
	if delay > 0:
		get_tree().create_timer(delay).timeout.connect(func(): _voice(p).play_stream(st, 0.0, db, pitch))
	else:
		_voice(p).play_stream(st, 0.0, db, pitch)


# 화면 시간 배율 (KO 슬로모션): 슬로모션이면 효과음 먹먹하고 낮게 (sound.js slowmo)
func slowmo(scale: float) -> void:
	var K: Dictionary = C.SFX_KO
	var slow: bool = scale < 1 and scale > K.slowAbove
	if slow == slow_on:
		return
	slow_on = slow
	slow_rate = K.slowRate if slow else 1.0
	var tw := create_tween()
	tw.tween_property(lowpass, "cutoff_hz", float(K.slowLowpass) if slow else 20000.0, K.ease * 3)
	set_volume(_sfx_setting())


func _sfx_setting() -> float:
	return float(View.settings.get("sfx", 1.0))
