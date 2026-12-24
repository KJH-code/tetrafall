# 비명 (A1, 2026-12-23): 날아가는 사람 '우왁' (hit)·떨어지는 사람 '우와아악…' (fall). 소리 파일·규칙은 audio/comic/comic.json 의 voice 칸
# 규칙: 멈칫이 끝난 뒤 시작 (ask 의 delay) · 한꺼번에 max 개까지 (다 찼으면 내 것만 남의 것 하나를 끊고 들어감) · 같은 비명이 잇달아 안 나옴 · 한 사람은 한 번에 하나 (새 비명이 앞 것을 끊음)
# 녹음 끼우기: user://voice/hit/ · user://voice/fall/ 에 wav·ogg·mp3 를 넣으면 그것부터 씀 (하나뿐이면 구운 것과 번갈아). 켤 때와 방에 들어갈 때 다시 읽음.
#   PC 폴더 = 고도 user:// (윈도 %APPDATA%\Godot\app_userdata\<게임 이름>\voice)
# 서버 목소리 (E1, 2026-12-24): 방에 들어갈 때 서버의 /voice/list.json 을 한 번 읽고 (docs/remake/interfaces-2.md B) 그 방 사람 닉네임 것과 누구나의 것 (who "") 만 뒤에서 하나씩 받음.
#   고르는 순서: 그 사람 닉네임 것 → 누구나의 것 → 내 PC 폴더 → 구운 비명. 아직 못 받았거나 못 읽는 것은 조용히 다음 것. 설정 voiceOff (user://ui.json) 면 받지도 않고 구운 비명만
# 고르기·자리 계산 (ask·step) 은 시각을 받아서만 돌아 → tests/test_audio.gd 가 소리 없이 봄
extends Node

const SM := preload("res://audio/sound_math.gd")
const Prefs := preload("res://ui/ui_prefs.gd")
const EXT := ["wav", "ogg", "mp3"]
const LIST_PATH := "/voice/list.json"
const DIR_PATH := "/voice/" # 목록의 파일은 이 아래 것만
const FILE_MAX_BYTES := 1 << 20 # 하나 1MB (서버 상한과 같음)
const FILES_MAX := 60 # 목록에서 이만큼만 (서버 상한과 같음)
const GET_TIMEOUT_S := 15.0
const NAMES_EVERY_MS := 1000 # 방 사람이 바뀌었는지 보는 간격

var sfx # sfx.gd (버스·구운 비명·거리)
var table := {} # comic.json 의 voice
var waiting: Array = [] # 멈칫이 끝나길 기다리는 비명 [{at, who, kind, mine, dist, pos, pitch}]
var slots: Array = [] # 지금 나는 비명 [{who, mine, from, until, player}] (빈 자리 = {})
var last_file := "" # 앞에 난 비명 (잇달아 안 나오게)
var recorded := {} # kind → [{file, stream}] 녹음
var started: Array = [] # 시작한 비명 기록 [{who, kind, file, at}] (확인용, 최근 32)
var players: Array = []
var listed: Array = [] # 서버 목록 [{kind, who, file}]
var remote := {} # 받은 서버 목소리: 파일 → AudioStream (못 읽으면 null — 다시 안 받음)
var queue: Array = [] # 받을 파일 (앞이 먼저)
var busy := "" # 지금 받는 것 (LIST_PATH 면 목록)
var http: HTTPRequest
var names := [] # 지금 방 사람 닉네임
var names_at := 0 # 다음에 볼 시각 ms
var skipped := false # 꺼 둔 채 방에 들어와 목록을 안 읽음 (켜면 그때 읽음)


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
	http = HTTPRequest.new()
	http.use_threads = false
	http.download_chunk_size = FILE_MAX_BYTES # 한 프레임에 다 읽게
	http.accept_gzip = false # 웹은 브라우저가 이미 풀어 줌 (고도가 또 풀면 깨짐)
	http.timeout = GET_TIMEOUT_S
	http.body_size_limit = FILE_MAX_BYTES
	add_child(http)
	http.request_completed.connect(_on_got)
	Store.joined.connect(func(_room, _re): fetch_list())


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


# ---------- 서버 목소리 ----------
static func off() -> bool:
	return bool(Prefs.get_value("voiceOff", false))


# 그 사람 이름표에 뜨는 이름: 적은 닉네임 (nick), 안 적었거나 봇이면 name ('P2'·'봇 두부')
static func nick_of(p: Dictionary) -> String:
	var nick := str(p.get("nick", "")).strip_edges()
	return nick if nick != "" else str(p.get("name", "")).strip_edges()


# 순수 계산: 서버 접속 주소 (ws·wss) → 파일 받는 앞머리 (http·https, 길·쿼리는 뗌)
static func http_base(ws_url: String) -> String:
	var at := ws_url.find("://")
	if at < 0:
		return ""
	var host := ws_url.substr(at + 3).get_slice("/", 0).get_slice("?", 0)
	return "" if host == "" else ("https://" if ws_url.begins_with("wss") or ws_url.begins_with("https") else "http://") + host


# 순수 계산: 목록 글 → [{kind, who, file}]. 모양이 틀린 것·/voice/ 밖을 가리키는 것·모르는 형식은 뺌
static func read_list(text: String, kinds: Array) -> Array:
	var js := JSON.new() # parse_string 과 달리 틀린 글이어도 오류 줄이 없음
	if js.parse(text) != OK or typeof(js.data) != TYPE_DICTIONARY or typeof(js.data.get("voices")) != TYPE_ARRAY:
		return []
	var out: Array = []
	for v in js.data.voices:
		if typeof(v) != TYPE_DICTIONARY:
			continue
		var file := str(v.get("file", ""))
		var plain := file.uri_decode()
		if not kinds.has(v.get("kind")) or not file.begins_with(DIR_PATH) or plain.contains("..") or file.to_lower().contains("%2e") or plain.contains("\\") or not EXT.has(plain.get_extension().to_lower()):
			continue
		out.append({"kind": str(v.kind), "who": str(v.get("who", "")).strip_edges(), "file": file})
		if out.size() >= FILES_MAX:
			break
	return out


# 순수 계산: 목록 중 받을 파일 — 방 사람 (who_list) 것 먼저, 그다음 누구나의 것
static func wanted(list: Array, who_list: Array) -> Array:
	var mine: Array = []
	var shared: Array = []
	for v in list:
		var to: Array = shared if v.who == "" else mine
		if (v.who == "" or who_list.has(v.who)) and not to.has(v.file):
			to.append(v.file)
	return mine + shared


# 주소에 못 쓰는 글자 (한글·빈칸) 가 든 칸만 바꿈 — 서버가 이미 바꿔 준 칸은 그대로
static func safe_path(file: String) -> String:
	var parts := file.split("/")
	for i in parts.size():
		if parts[i].uri_encode() != parts[i] and not parts[i].contains("%"):
			parts[i] = parts[i].uri_encode()
	return "/".join(parts)


func fetch_list() -> void:
	queue.clear()
	if busy != "" and http != null:
		http.cancel_request()
	busy = ""
	listed.clear()
	names = []
	skipped = off()
	if not skipped:
		_get_file(LIST_PATH)


func _get_file(path: String) -> void:
	var base := http_base(Net.url)
	if http == null or base == "":
		return
	busy = path
	if http.request(base + safe_path(path)) != OK:
		busy = ""


func _on_got(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var path := busy
	busy = ""
	if path == "":
		return
	got(path, body if result == HTTPRequest.RESULT_SUCCESS and code == 200 else PackedByteArray())
	_next_file()


# 받은 것 하나 넣기 (빈 것 = 못 받음)
func got(path: String, body: PackedByteArray) -> void:
	if path == LIST_PATH:
		listed = read_list(body.get_string_from_utf8(), table.kinds)
		var files := listed.map(func(v): return v.file)
		for f in remote.keys(): # 서버에서 지운 것은 버리고, 못 받았던 것은 다시 받음
			if remote[f] == null or not files.has(f):
				remote.erase(f)
		names_at = 0
		_plan(Time.get_ticks_msec())
		return
	var st := read_bytes(path.uri_decode().get_extension(), body) if not body.is_empty() else null
	remote[path] = st if st != null and st.get_length() > 0 else null
	if sfx.log_on:
		print("[목소리] %s %s" % [path, "받음" if remote[path] != null else "실패"])


# 방 사람이 바뀌었으면 받을 것을 다시 정함
func _plan(now_ms: int) -> void:
	if now_ms < names_at or (listed.is_empty() and not skipped):
		return
	names_at = now_ms + NAMES_EVERY_MS
	if skipped:
		if not off() and Store.in_room():
			fetch_list()
		return
	var now_names: Array = Store.state.get("players", []).map(nick_of)
	if now_names == names and not names.is_empty():
		return
	names = now_names
	queue = wanted(listed, names).filter(func(f): return not remote.has(f) and f != busy)


func _next_file() -> void:
	if busy == "" and not queue.is_empty() and not off():
		_get_file(str(queue.pop_front()))


static func read_bytes(ext: String, body: PackedByteArray) -> AudioStream:
	match ext.to_lower():
		"wav":
			if body.slice(0, 4).get_string_from_ascii() != "RIFF":
				return null
			if body.size() % 2 == 1: # 홀수 길이 녹음은 끝 맞춤 바이트가 없을 때가 있음 (없으면 고도가 오류 줄을 냄)
				body.append(0)
			return AudioStreamWAV.load_from_buffer(body)
		"ogg":
			return AudioStreamOggVorbis.load_from_buffer(body) if body.slice(0, 4).get_string_from_ascii() == "OggS" else null
		"mp3": # 꼬리표 (ID3) 나 프레임 머리 (11비트 1) 로 시작
			return AudioStreamMP3.load_from_buffer(body) if body.slice(0, 3).get_string_from_ascii() == "ID3" or (body.size() > 1 and body[0] == 0xFF and body[1] & 0xE0 == 0xE0) else null
	return null


# 받아 둔 서버 목소리 중 kind·who 것
func from_server(kind: String, who: String) -> Array:
	var out: Array = []
	for v in listed:
		if v.kind == kind and v.who == who and remote.get(v.file) != null:
			out.append({"file": v.file, "stream": remote[v.file], "gain": 1.0})
	return out


# 비명 하나 부탁: who 가 delay 초 뒤 (멈칫이 끝나면) 지름. 같은 사람이 기다리던 것은 새 것으로 바뀜
func ask(kind: String, who: int, now: float, delay := 0.0, mine := false, dist = null, pos = null, pitch := 1.0) -> void:
	waiting = waiting.filter(func(w): return w.who != who)
	waiting.append({"at": now + delay, "who": who, "kind": kind, "mine": mine, "dist": dist, "pos": pos, "pitch": pitch})


func clear() -> void:
	waiting.clear()


func _process(_dt: float) -> void:
	var ms := Time.get_ticks_msec()
	_plan(ms)
	_next_file()
	step(ms / 1000.0)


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
		var rec := pick(w.kind, nick_of(Store.player(int(w.who))))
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
		sfx.note(rec.file)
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


# 그 사람 닉네임 것 → 누구나의 것 → 내 폴더 녹음 → 구운 것. 앞에 난 것은 빼고, 남는 게 없으면 다음 칸으로. 꺼 두었으면 구운 것만
func pick(kind: String, who := "") -> Dictionary:
	var baked: Array = sfx.recs("voice." + kind)
	var lists: Array = [baked] if off() else [from_server(kind, who) if who != "" else [], from_server(kind, ""), recorded.get(kind, []), baked]
	for list in lists:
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
