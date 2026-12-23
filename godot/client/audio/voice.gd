# 비명 (A1, 2026-12-23): 날아가는 사람 '우왁' (hit)·떨어지는 사람 '우와아악…' (fall). 소리 파일·규칙은 audio/comic/comic.json 의 voice 칸
# 규칙: 멈칫이 끝난 뒤 시작 (ask 의 delay) · 한꺼번에 max 개까지 (다 찼으면 내 것만 남의 것 하나를 끊고 들어감) · 같은 비명이 잇달아 안 나옴 · 한 사람은 한 번에 하나 (새 비명이 앞 것을 끊음)
# 녹음 끼우기: user://voice/hit/ · user://voice/fall/ 에 wav·ogg·mp3 를 넣으면 그것부터 씀 (하나뿐이면 구운 것과 번갈아). 켤 때와 방에 들어갈 때 다시 읽음.
#   PC 폴더 = 고도 user:// (윈도 %APPDATA%\Godot\app_userdata\<게임 이름>\voice)
# 고르기·자리 계산 (ask·step) 은 시각을 받아서만 돌아 → tests/test_audio.gd 가 소리 없이 봄
extends Node

const SM := preload("res://audio/sound_math.gd")
const EXT := ["wav", "ogg", "mp3"]

var sfx # sfx.gd (버스·구운 비명·거리)
var table := {} # comic.json 의 voice
var waiting: Array = [] # 멈칫이 끝나길 기다리는 비명 [{at, who, kind, mine, dist, pos, pitch}]
var slots: Array = [] # 지금 나는 비명 [{who, mine, from, until, player}] (빈 자리 = {})
var last_file := "" # 앞에 난 비명 (잇달아 안 나오게)
var recorded := {} # kind → [{file, stream}] 녹음
var started: Array = [] # 시작한 비명 기록 [{who, kind, file, at}] (확인용, 최근 32)
var players: Array = []


func setup(s, t: Dictionary) -> void:
	sfx = s
	table = t
	slots.clear()
	for i in int(t.max):
		slots.append({})


func _ready() -> void:
	for i in slots.size():
		players.append(sfx._player("SFX"))
	scan(true)


# 녹음 폴더 다시 읽기. make = 폴더가 없으면 만들어 둠 (어디에 넣는지 보이게)
func scan(make := false) -> void:
	recorded.clear()
	for kind in table.kinds:
		var dir: String = str(table.dir) + str(kind) + "/"
		if not DirAccess.dir_exists_absolute(dir):
			if make:
				DirAccess.make_dir_recursive_absolute(dir)
			continue
		var list: Array = []
		for f in DirAccess.get_files_at(dir):
			if EXT.has(f.get_extension().to_lower()):
				var st := read_audio(dir + f)
				if st != null and st.get_length() > 0:
					list.append({"file": dir + f, "stream": st, "gain": 1.0})
		if not list.is_empty():
			recorded[kind] = list


static func read_audio(path: String) -> AudioStream:
	match path.get_extension().to_lower():
		"wav":
			return AudioStreamWAV.load_from_file(path)
		"ogg":
			return AudioStreamOggVorbis.load_from_file(path)
		"mp3":
			return AudioStreamMP3.load_from_file(path)
	return null


# 비명 하나 부탁: who 가 delay 초 뒤 (멈칫이 끝나면) 지름. 같은 사람이 기다리던 것은 새 것으로 바뀜
func ask(kind: String, who: int, now: float, delay := 0.0, mine := false, dist = null, pos = null, pitch := 1.0) -> void:
	waiting = waiting.filter(func(w): return w.who != who)
	waiting.append({"at": now + delay, "who": who, "kind": kind, "mine": mine, "dist": dist, "pos": pos, "pitch": pitch})


func clear() -> void:
	waiting.clear()


func _process(_dt: float) -> void:
	step(Time.get_ticks_msec() / 1000.0)


# 때가 된 비명을 시작. 돌려줌 = 이번에 시작한 것 [{who, kind, file, slot}]
func step(now: float) -> Array:
	var out: Array = []
	if waiting.is_empty():
		return out
	for w in waiting.filter(func(q): return q.at <= now):
		waiting.erase(w)
		var i := free_slot(int(w.who), w.mine, now)
		if i < 0:
			continue # 자리가 없으면 안 지름
		var rec := pick(w.kind)
		if rec.is_empty():
			continue
		var pitch: float = w.pitch * (1.0 + randf_range(-1.0, 1.0) * float(table.detune))
		last_file = rec.file
		var st: AudioStream = rec.stream if rec.has("stream") else sfx.stream(rec.file)
		if st == null:
			continue
		slots[i] = {"who": int(w.who), "mine": w.mine, "from": now, "until": now + st.get_length() / pitch}
		var info := {"who": int(w.who), "kind": w.kind, "file": rec.file, "slot": i, "at": now}
		out.append(info)
		started.append(info)
		if started.size() > 32:
			started.pop_front()
		_play(i, st, float(rec.gain), w, pitch)
	return out


# 쓸 자리: 그 사람이 지르던 자리 → 빈 자리 → (내 것이면) 가장 오래된 남의 자리 → 없음 -1
func free_slot(who: int, mine: bool, now: float) -> int:
	var empty := -1
	var oldest := -1
	for i in slots.size():
		var s: Dictionary = slots[i]
		var busy: bool = not s.is_empty() and s.until > now
		if busy and s.who == who:
			return i
		if not busy:
			empty = i if empty < 0 else empty
		elif not s.mine and (oldest < 0 or s.from < slots[oldest].from):
			oldest = i
	return empty if empty >= 0 or not mine else oldest


func active(now: float) -> int:
	return slots.filter(func(s): return not s.is_empty() and s.until > now).size()


# 녹음이 있으면 녹음 중에서, 없거나 앞에 난 그것뿐이면 구운 것 중에서 — 앞에 난 것은 뺌
func pick(kind: String) -> Dictionary:
	for list in [recorded.get(kind, []), sfx.recs("voice." + kind)]:
		var rest: Array = list.filter(func(r): return r.file != last_file)
		if not rest.is_empty():
			return rest[randi() % rest.size()]
	return {}


func _play(i: int, st: AudioStream, gain: float, w: Dictionary, pitch: float) -> void:
	if i >= players.size():
		return
	var p: AudioStreamPlayer = players[i]
	var lp := SM.listen(w.dist, w.pos, sfx.listener)
	p.stop()
	p.bus = sfx.pan_bus(lp.y)
	p.stream = st
	p.volume_db = linear_to_db(maxf(0.00001, gain * lp.x))
	p.pitch_scale = pitch * sfx.slow_rate
	p.play()
