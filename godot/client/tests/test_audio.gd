# 소리 계산이 JS (client/sound.js·hit-tier.js·music.js·shared/title.js·bblock-look.js) 와 같은지 + 구운 녹음 목록이 빠짐없는지
extends RefCounted

const C := preload("res://core/config.gd")
const SM := preload("res://audio/sound_math.gd")

var errors: Array = []


func check(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


func fx():
	return JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/audio.json"))


func test_listen_matches_js() -> void:
	var bad := 0
	for row in fx().listens:
		var L = null
		if row[0] != null:
			L = Vector4(row[0].x, row[0].y, row[0].z, row[0].yaw)
		var pos = null
		if row[2] != null:
			pos = Vector3(row[2].x, row[2].y, row[2].z)
		var got := SM.listen(row[1], pos, L)
		if absf(got.x - row[3]) > 1e-6 or absf(got.y - row[4]) > 1e-5:
			if bad < 3:
				errors.append("거리·좌우 %s / JS (%s, %s) — %s" % [got, row[3], row[4], str(row)])
			bad += 1
	check(bad == 0, "다른 것 %d개" % bad)


func test_hit_tier_matches_js() -> void:
	for row in fx().hits:
		check(SM.hit_tier(row[0]) == row[1], "세기 %s / JS %s (%s)" % [SM.hit_tier(row[0]), row[1], str(row[0])])
		check(SM.hit_step(row[0]) == int(row[2]), "콤보 순번 %d / JS %d (%s)" % [SM.hit_step(row[0]), int(row[2]), str(row[0])])


func test_themes_match_js() -> void:
	for row in fx().themes:
		var st: Dictionary = row[0] if row[0] != null else {}
		for a in row[1]:
			check(SM.ambient_theme(st, a[0]) == a[1], "앰비언트 %s / JS %s (메뉴 %s, %s)" % [SM.ambient_theme(st, a[0]), a[1], a[0], str(st)])
			check(SM.lobby_theme(st, a[0]) == a[2], "대기실 테마 %s / JS %s" % [SM.lobby_theme(st, a[0]), a[2]])
		check(SM.mood(st) == row[2], "분위기 %s / JS %s" % [SM.mood(st), row[2]])
		check(SM.song_key(st, SM.mood(st)) == row[3], "곡 %s / JS %s" % [SM.song_key(st, SM.mood(st)), row[3]])
		check(SM.hazard_style(st) == row[4], "위험 종류 %s / JS %s" % [SM.hazard_style(st), row[4]])


func test_hazard_level_and_ticks_match_js() -> void:
	var f = fx()
	for row in f.levels:
		var got := SM.hazard_level(row[0], true, row[1])
		check(absf(got - row[2]) < 1e-9, "지속음 크기 %s / JS %s (%s)" % [got, row[2], str(row)])
	for row in f.ticks:
		check(SM.big_ticks(row[0]) == row[1].map(func(v): return int(v)), "째깍 %s / JS %s" % [str(SM.big_ticks(row[0])), str(row[1])])


# 이벤트가 찾는 녹음이 manifest 에 다 있음 (무기 9 × 세기 5, 위험 5종, 곡, 앰비언트)
func test_baked_manifest_complete() -> void:
	var m = JSON.parse_string(FileAccess.get_file_as_string("res://audio/baked/manifest.json"))
	check(m != null, "manifest.json")
	var keys := ["tick", "go", "win", "lose", "danger", "land", "crush", "fall", "boom", "pickup", "latch", "tap", "tear", "shatter", "airJump", "crit", "hurt", "clear", "sizzle", "bbRise", "bbRise.big", "bbBreak", "bbTick", "bbTick.strong", "bbBlast", "bbBlast.strong", "smash", "smash.strong", "koCrush", "koCrush.strong", "final", "glideRing", "glideRing.strong", "strum", "strum.metal", "fire.none", "fire.hunter", "mark.1", "mark.2", "mark.3"]
	for w in ["none"] + C.SFX_WEAPONS.keys():
		keys.append("swing." + w)
		for t in ["1", "2", "3", "heavy", "crit"]:
			keys.append("hit.%s.%s" % [w, t])
	for t in ["1", "2", "3", "heavy", "crit"]:
		keys.append("hit.bardMetal." + t)
	for st in C.SFX_HAZARD.vol:
		keys.append("lavaDeath." + st)
		keys.append("rise." + st)
		check(m.hazard.has(st), "위험 지속음 " + st)
	for k in keys:
		check(m.sfx.has(k) and m.sfx[k].size() > 0, "녹음 없음: " + k)
	for theme in C.MUSIC_THEMES:
		check(m.music.has(theme), "곡 " + theme)
		if theme != "lobby":
			check(m.music.has(theme + ".tense"), "긴장 곡 " + theme)
	for theme in C.TITLE_THEMES:
		check(m.ambient.has(theme), "앰비언트 " + theme)
	for k in m.sfx:
		for rec in m.sfx[k]:
			check(ResourceLoader.exists("res://audio/baked/" + rec.file), "파일 " + rec.file)
	# 곡 고리 길이 = 16마디 (music.js 한 바퀴)
	for k in m.music:
		var song: Dictionary = C.MUSIC_THEMES[k.split(".")[0]]
		var bpm: float = song.bpm * (C.MUSIC_TENSION.bpm if k.ends_with(".tense") else 1.0)
		check(absf(m.music[k].length - 16 * 16 * 60 / bpm / 4) < 1e-6, "곡 길이 " + k)


# 타이틀 효과 녹음: 테마 7개마다 착지 3·빛 터짐·빠져나가기 (tools/bake-audio.cjs --only title)
func test_title_fx_baked() -> void:
	var m = JSON.parse_string(FileAccess.get_file_as_string("res://audio/baked/manifest.json"))
	for th in C.TITLE_THEMES:
		var t = m.get("title", {}).get(th)
		check(t != null and t.land.size() == 3 and t.burst != null and t.exit != null, "타이틀 소리 %s" % th)
		if t != null:
			for rec in t.land + [t.burst, t.exit]:
				check(ResourceLoader.exists("res://audio/baked/" + rec.file), "파일 %s" % rec.file)


# 웹 곡 따로 받기 (audio/music_fetch.gd · addons/web_music): 받는 순서, 못 받은 곡은 조용히 넘어감, 내보내기에서 빼는 파일
func test_web_music_fetch() -> void:
	const Fetch := preload("res://audio/music_fetch.gd")
	const Export := preload("res://addons/web_music/export.gd")
	var m = JSON.parse_string(FileAccess.get_file_as_string("res://audio/baked/manifest.json"))
	var st := {"phase": "lobby", "map": {"id": "volcano"}}
	var o: Array = Fetch.order(m.music, st)
	check(o.size() == m.music.size(), "순서에 곡 전부 (%d / %d)" % [o.size(), m.music.size()])
	var th = C.WORLD_MAP_THEME.get("volcano")
	var key: String = th if th != null and C.MUSIC_THEMES.has(th) else C.MUSIC_THEME_DEFAULT
	check(o.slice(0, 3) == ["lobby", key, key + ".tense"], "대기실 → 맵 곡 → 긴장 곡 먼저: %s" % [o.slice(0, 3)])
	var few: Dictionary = preload("res://audio/music.gd").comic_songs(m.music, JSON.parse_string(FileAccess.get_file_as_string("res://audio/comic/comic.json")))
	check(few.size() == 3 and few.has("lobby") and few.has("mushroom.tense") and Fetch.order(few, {"map": {"id": "roof"}}).size() == 3, "만화판 방: 나올 곡 셋만 미리 받음 %s" % [few.keys()])
	# 웹 (remote) 인데 주소가 없어 못 받음 → null, 다시 물어도 줄은 하나
	var f := Fetch.new()
	f.remote = true
	check(f.stream("music.lobby.ogg") == null, "못 받은 곡 null")
	f.stream("music.lobby.ogg")
	check(f.queue.count("music.lobby.ogg") == 1, "같은 곡 줄에 하나")
	f.free()
	# 음악: 곡이 없으면 틀지 않고 넘어감 (에러 없음)
	const Sfx := preload("res://audio/sfx.gd")
	const MusicNode := preload("res://audio/music.gd")
	var sfx := Sfx.new()
	sfx.manifest = m
	var mu := MusicNode.new()
	mu.sfx = sfx
	mu.fetch = Fetch.new()
	mu.fetch.remote = true
	mu.song_a = AudioStreamPlayer.new()
	mu.song_b = AudioStreamPlayer.new()
	mu._song("lobby")
	check(mu.song_key == "" and mu.song_a.stream == null, "못 받은 곡은 안 틂")
	for n in [mu.song_a, mu.song_b, mu.fetch, mu, sfx]:
		n.free()
	check(Export.is_song("res://audio/baked/music.lobby.ogg") and Export.is_song("res://audio/baked/music.volcano.tense.ogg"), "곡은 웹 pck 에서 뺌")
	check(not Export.is_song("res://audio/baked/ambient.volcano.ogg") and not Export.is_song("res://audio/baked/hit.0.wav") and not Export.is_song("res://audio/baked/manifest.json"), "곡 말고는 그대로")


# ---------- 인쇄 만화판 (A1, 2026-12-23) ----------
const SfxNode := preload("res://audio/sfx.gd")
const VoiceNode := preload("res://audio/voice.gd")
const COMIC_DIR := "res://audio/comic/"
const COMIC_MAX_BYTES := 2621440 # 새 소리 합계 2.5MB
# docs/remake/interfaces.md 4절 이벤트 (화분은 떨어질 때) · 6절 화면 소리 이름
const COMIC_EVENTS := [
	{"type": "launch", "who": 2, "by": 1, "power": 9.0, "dx": 1.0, "dy": 0.0},
	{"type": "cardPicked", "who": 2, "card": "fist", "lv": 1},
	{"type": "cardUse", "who": 2, "card": "duck", "x": 3.0, "y": 2.0, "z": -1.5},
	{"type": "cardUse", "who": 2, "card": "pot", "x": 3.0, "y": 2.0, "z": 0.0},
	{"type": "cardUse", "who": 2, "card": "swap", "x": 3.0, "y": 2.0, "z": -1.5, "with": 1},
	{"type": "cardUse", "who": 1, "card": "plant", "x": 3.2, "y": 2.7, "z": 5.0},
	{"type": "stomp", "who": 2, "x": 3.0, "y": 2.0, "z": 0.0, "r": 1.6},
	{"type": "fart", "who": 2, "x": 3.0, "y": 2.0, "z": 0.0, "r": 1.4},
	{"type": "echo", "who": 2, "x": 3.0, "y": 2.0, "z": 0.0, "yaw": 0.0, "n": 1, "air": false},
	{"type": "balloon", "who": 2, "n": 2},
	{"type": "railCrack", "x": 0, "y": 4},
	{"type": "railBreak", "x": 0, "y": 4, "who": 2, "dx": -1.0, "dy": 0.0},
	{"type": "bowl", "who": 2, "target": 1, "by": 1},
	{"type": "crumbleWarn", "ring": 0, "ms": 3000},
	{"type": "crumble", "ring": 0},
	{"type": "matchStart"},
	{"type": "matchEnd", "winner": 1, "winnerTeam": null},
]
const COMIC_CUES := ["stamp", "cardFlip", "cardPick", "cover", "paper"]


# 이벤트·화면 신호마다 소리가 있고, 표의 파일이 다 있고, 파일마다 출처 주소 + CC0 (CREDITS.md 에도), 합계 크기
func test_comic_table_complete() -> void:
	var t := SfxNode.comic_table()
	for e in COMIC_EVENTS:
		var key := SM.comic_event(t, e)
		check(t.sfx.has(key), "이벤트 소리 없음: %s → '%s'" % [str(e), key])
	for cue in COMIC_CUES:
		check(t.sfx.has(t.cues.get(cue, "")), "화면 소리 없음: " + cue)
	for key in ["balloon.pop", "plant.crash", "ko.star", "tail.crit", "count", "go"]:
		check(t.sfx.has(key), "소리 없음: " + key)
	for obj in ["fist", "can", "slip"]:
		check(t.sfx.has("swing." + obj), "휘두름 없음: " + obj)
		for tier in ["light", "mid", "heavy", "crit"]:
			check(t.sfx.has("hit.%s.%s" % [obj, tier]), "타격음 없음: %s %s" % [obj, tier])
	var credits := FileAccess.get_file_as_string("res://assets/CREDITS.md")
	var bytes := 0
	var files := {}
	for key in t.sfx:
		for rec in t.sfx[key]:
			files[str(rec.file).get_file()] = true
			check(ResourceLoader.exists("res://audio/" + rec.file), "파일 " + rec.file)
			check(rec.gain > 0 and rec.gain <= 1.0, "크기 %s %s" % [rec.file, rec.gain])
			check(rec.src.size() > 0, "출처 없음 " + rec.file)
			for s in rec.src:
				var src: Dictionary = t.sources.get(s, {})
				check(str(src.get("url", "")).begins_with("https://") and str(src.get("license", "")).begins_with("CC0") and str(src.get("by", "")) != "", "출처 칸 %s (%s)" % [s, rec.file])
				check(credits.contains(str(src.get("url", "?"))), "CREDITS.md 에 없음 " + s)
			var f := FileAccess.open(COMIC_DIR + str(rec.file).get_file(), FileAccess.READ)
			bytes += f.get_length() if f != null else 0
	check(bytes > 0 and bytes <= COMIC_MAX_BYTES, "합계 %d바이트" % bytes)
	for f in DirAccess.get_files_at(COMIC_DIR):
		if f.ends_with(".wav") or f.ends_with(".ogg"):
			check(files.has(f), "표에 없는 파일 " + f)
	check(t.sfx["voice.hit"].size() >= 6 and t.sfx["voice.fall"].size() >= 3, "비명 수")


func test_comic_hit_keys() -> void:
	var t := SfxNode.comic_table()
	check(SM.comic_hit(t, "tank", {"finish": true}) == "hit.can.heavy", "탱크 마무리 = 깡통 강")
	check(SM.comic_hit(t, "ninja", {"star": true}) == "hit.slip.light", "닌자 표창 = 슬리퍼 약")
	check(SM.comic_hit(t, "ninja", {"crit": true, "finish": true}) == "hit.slip.crit", "치명이 먼저")
	check(SM.comic_hit(t, "hunter", {"kind": "melee"}) == "hit.fist.mid", "표에 없는 캐릭터 = 맨주먹")
	check(SM.comic_hit(t, null, {}) == "hit.fist.mid", "때린 사람 모름")
	check(is_equal_approx(SM.stop_sec(t, "launch"), 0.15) and is_equal_approx(SM.stop_sec(t, "launch", 1), 0.225) and is_equal_approx(SM.stop_sec(t, "launch", 2), 0.24), "날리기 멈칫 150 / 치명 225 / 치명 + 카운터 240ms (상한)")
	check(is_equal_approx(SM.card_rate([["bean", 1.0, -1.0]], t.voice.card), 1.3) and is_equal_approx(SM.card_rate([["bean", 2.0, -1.0], ["fist", 1.0, -1.0]], t.voice.card), 1.45), "콩알 비명 높이")
	check(SM.card_rate(null, t.voice.card) == 1.0, "카드 없음")
	for last in [-1, 0, 1, 2]:
		for rnd in 9:
			var i := SM.pick_other(3, last, rnd)
			check(i >= 0 and i < 3 and i != last, "앞에 튼 것 %d → %d" % [last, i])
	check(SM.pick_other(1, 0, 5) == 0, "하나뿐이면 그것")


# 신스 앰비언트 끔, 메뉴·대기실은 대기실 곡, 옥상은 밝은 곡 (무너지기 시작하면 긴장 버전), 옛 맵은 예전 그대로
func test_comic_music() -> void:
	var t := SfxNode.comic_table()
	var m = JSON.parse_string(FileAccess.get_file_as_string("res://audio/baked/manifest.json"))
	check(not t.music.ambient, "앰비언트 끔")
	var st := {"phase": "playing", "map": {"id": "roof"}, "roof": {"edge": 0.0, "warn": null}}
	var bright := SM.comic_song(t, st)
	check(m.music.has(bright) and bright == t.music.map.roof, "옥상 곡 " + bright)
	st.roof.warn = 2500.0
	check(SM.comic_song(t, st) == bright + ".tense" and m.music.has(bright + ".tense"), "무너지기 3초 전부터 긴장 버전")
	st.roof = {"edge": 1.0, "warn": null}
	check(SM.comic_song(t, st) == bright + ".tense", "무너진 뒤 긴장 버전")
	check(m.music.has(SM.comic_song(t, {})) and SM.comic_song(t, {}) == t.music.calm, "메뉴 곡")
	check(SM.comic_song(t, {"phase": "over", "map": {"id": "roof"}}) == t.music.calm, "판 사이 곡")
	var old := {"phase": "playing", "map": {"id": "pyramid"}}
	check(SM.comic_song(t, old) == SM.song_key(old, "battle"), "옛 맵은 그대로")


# 비명 규칙용: 소리 없이 고르기·자리만
func _voice(dir := "") -> Array:
	var sfx := SfxNode.new()
	sfx.comic = SfxNode.comic_table()
	sfx.manifest = JSON.parse_string(FileAccess.get_file_as_string("res://audio/baked/manifest.json"))
	var v := VoiceNode.new()
	var tb: Dictionary = sfx.comic.voice.duplicate()
	if dir != "":
		tb.dir = dir
	v.setup(sfx, tb)
	return [v, sfx]


func _free_all(a: Array) -> void:
	for n in a:
		n.free()


# 멈칫이 끝난 뒤 시작 · 동시에 3개까지 (내 것은 남의 것 하나를 끊음) · 한 사람 하나 · 같은 비명이 잇달아 안 나옴
func test_voice_rules() -> void:
	var a := _voice()
	var v: VoiceNode = a[0]
	check(v.slots.size() == 3, "자리 3개")
	v.ask("hit", 1, 10.0, 0.15)
	check(v.step(10.0).is_empty() and v.step(10.149).is_empty(), "멈칫 동안엔 안 지름")
	check(v.step(10.151).size() == 1 and v.waiting.is_empty(), "멈칫이 끝나면 지름")
	v.ask("hit", 2, 10.2)
	v.ask("hit", 3, 10.2)
	v.ask("hit", 4, 10.2)
	check(v.step(10.2).size() == 2 and v.active(10.2) == 3, "셋까지만 (%d)" % v.active(10.2))
	v.ask("hit", 9, 10.21, 0.0, true)
	var mine := v.step(10.21)
	check(mine.size() == 1 and mine[0].slot == 0 and v.active(10.21) == 3, "내 비명은 가장 오래된 남의 것을 끊음 %s" % str(mine))
	v.ask("fall", 9, 10.22, 0.0, true)
	var again := v.step(10.22)
	check(again.size() == 1 and again[0].slot == 0 and again[0].file.contains("voice_fall"), "같은 사람은 앞 비명을 끊고 새로")
	v.ask("hit", 5, 10.3, 0.1)
	v.ask("fall", 5, 10.3, 0.0)
	check(v.waiting.size() == 1 and v.waiting[0].kind == "fall", "기다리던 것은 새 것으로 바뀜")
	v.clear()
	var prev := ""
	var used := {}
	for i in 200:
		v.ask("hit", 1, 100.0 + i * 5)
		var s := v.step(100.0 + i * 5)
		check(s.size() == 1 and s[0].file != prev, "잇달아 같은 비명 %s" % prev)
		prev = s[0].file if s.size() == 1 else ""
		used[prev] = true
	check(used.size() >= 6, "비명 %d가지" % used.size())
	_free_all(a)


# 녹음 폴더 (user://voice/hit/) 에 wav 를 넣으면 그것부터 — 시험은 진짜 녹음을 안 건드리게 다른 폴더에서
func test_voice_recording_first() -> void:
	check(SfxNode.comic_table().voice.dir == "user://voice/" and SfxNode.comic_table().voice.kinds.has("hit"), "녹음 폴더 자리")
	var dir := "user://voice_test/"
	var a := _voice(dir)
	var v: VoiceNode = a[0]
	v.scan(true)
	check(DirAccess.dir_exists_absolute(dir + "hit/") and DirAccess.dir_exists_absolute(dir + "fall/"), "폴더를 만들어 둠")
	check(v.recorded.is_empty(), "녹음 없음")
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = 22050
	var pcm := PackedByteArray()
	pcm.resize(22050) # 0.5초
	w.data = pcm
	for n in ["a", "b"]:
		check(w.save_to_wav(dir + "hit/%s.wav" % n) == OK, "시험 녹음 저장")
	FileAccess.open(dir + "hit/note.txt", FileAccess.WRITE).store_string("소리 아님")
	v.scan()
	check(v.recorded.get("hit", []).size() == 2, "녹음 2개 읽음 (%s)" % str(v.recorded))
	for i in 20:
		v.ask("hit", 1, i * 5.0)
		var s := v.step(i * 5.0)
		check(s.size() == 1 and s[0].file.begins_with(dir), "녹음이 먼저: %s" % str(s))
	v.ask("fall", 1, 200.0)
	check(v.step(200.0)[0].file.contains("voice_fall"), "녹음이 없는 종류는 구운 것")
	DirAccess.remove_absolute(dir + "hit/b.wav")
	v.scan()
	var hits := 0
	for i in 20:
		v.ask("hit", 1, 300.0 + i * 5)
		hits += 1 if v.step(300.0 + i * 5)[0].file.begins_with(dir) else 0
	check(hits == 10, "녹음 하나뿐이면 구운 것과 번갈아 (%d/20)" % hits)
	for f in ["hit/a.wav", "hit/note.txt", "hit", "fall", ""]:
		DirAccess.remove_absolute(dir + f)
	_free_all(a)


# 소리 묶음에 이벤트를 흘림 (소리 없이 무엇을 트는지만): 이벤트마다 그 소리를 틂, 날아감은 멈칫 (치명이면 1.5배) 뒤 꼬리음 + 비명, 화분은 내려앉을 때 쨍그랑
func test_comic_events_play() -> void:
	var keep := [Store.state, Store._players_by_id, Store.my_id]
	var me := {"id": 1, "x": 2.0, "y": 2.0, "z": 0.0, "alive": true, "char": "tank", "cards": []}
	var foe := {"id": 2, "x": 3.0, "y": 2.0, "z": 0.0, "alive": true, "char": "ninja", "cards": [["bean", 1.0, -1.0]]}
	Store.state = {"phase": "playing", "comic": true, "map": {"id": "roof"}, "players": [me, foe]}
	Store._players_by_id = {1: me, 2: foe}
	Store.my_id = 1
	var au = load("res://audio/audio.gd").new() # 러너에선 트리가 안 돌아 직접 조립 (audio.gd _ready 와 같은 짝)
	var parts := _voice()
	au.sfx = parts[1]
	au.voice = parts[0]
	au.table = au.sfx.comic
	var t: Dictionary = au.table
	for e in COMIC_EVENTS:
		au.sfx.recent.clear()
		if e.type == "launch":
			au._launch(e) # 이벤트 신호에선 같은 묶음을 다 본 뒤 (call_deferred)
		else:
			au._on_event(e)
		check(au.sfx.recent.has(SM.comic_event(t, e)), "%s 소리 안 남 (%s)" % [str(e), str(au.sfx.recent)])
	for cue in COMIC_CUES:
		au.sfx.recent.clear()
		au._on_cue(cue, {})
		check(au.sfx.recent == [t.cues[cue]], "화면 소리 %s (%s)" % [cue, str(au.sfx.recent)])
	au.sfx.recent.clear()
	au._on_event({"type": "cardPicked", "who": 1, "card": "fist", "lv": 1})
	check(au.sfx.recent.is_empty(), "내가 고른 카드는 화면 신호로만")
	# 화분: 그 칸 → 쨍그랑, 다른 칸·두 번째 → 보통 착지
	var land := {"type": "land", "cells": [[3, 2, 0]]}
	au.sfx.recent.clear()
	au._on_event({"type": "land", "cells": [[7, 7, 0]]})
	au._on_event(land)
	au._on_event(land)
	check(au.sfx.recent == ["land", "plant.crash", "land"], "화분 %s" % str(au.sfx.recent))
	# 내가 친 보통 날리기 150ms, 치명 225ms, 남끼리는 보간만큼 더
	for row in [[1, false, 0.15], [1, true, 0.225], [7, false, 0.15 + C.INTERP_DELAY_MS / 1000.0]]:
		au.last_hit.clear()
		au.voice.clear()
		au.sfx.recent.clear()
		au._on_event({"type": "hit", "by": row[0], "target": 2, "ok": true, "finish": true, "crit": row[1]})
		var now := Time.get_ticks_msec() / 1000.0
		au._launch({"type": "launch", "who": 2, "by": row[0], "power": 9.0, "dx": 1.0, "dy": 0.0})
		check(au.voice.waiting.size() == 1 and absf(au.voice.waiting[0].at - now - row[2]) < 0.03, "비명 시각 %s (%s)" % [str(row), str(au.voice.waiting)])
		var want := "hit.%s.%s" % ["can" if row[0] == 1 else "fist", "crit" if row[1] else "heavy"]
		check(au.sfx.recent == [want, "tail.crit" if row[1] else "tail"], "한 방 %s" % str(au.sfx.recent))
	check(au.voice.waiting[0].pitch > 1.3, "콩알 카드면 비명이 높음 %s" % au.voice.waiting[0].pitch)
	au.last_hit.clear()
	au.last_counter.clear()
	au._on_event({"type": "counter", "by": 1, "target": 2})
	var at := Time.get_ticks_msec() / 1000.0
	au._launch({"type": "launch", "who": 2, "by": 1, "power": 9.0, "dx": 1.0, "dy": 0.0})
	check(absf(au.voice.waiting[0].at - at - 0.225) < 0.03 and au.sfx.recent[-1] == "tail.crit", "카운터도 멈칫 1.5배 %s" % str(au.voice.waiting))
	# 낙사 = 긴 비명, 새 판이면 기다리던 것 버림
	au._on_event({"type": "death", "who": 2, "cause": "fall"})
	check(au.voice.waiting.size() == 1 and au.voice.waiting[0].kind == "fall", "낙사 비명")
	au._on_state({"phase": "countdown", "round": {"countdownLeft": 1600.0}, "players": []}, {"phase": "over"})
	check(au.voice.waiting.is_empty() and au.pots.is_empty(), "새 판이면 비움")
	_free_all([au] + parts)
	Store.state = keep[0]
	Store._players_by_id = keep[1]
	Store.my_id = keep[2]
