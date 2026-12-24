# 소리 (G5, audio/audio.tscn — main.gd 가 있으면 붙임). 서버 이벤트·상태 → 효과음·곡·앰비언트·위험 지속음.
# 어느 이벤트에 어느 소리가 나는지는 client/main.js (handleEvent·feelEvent·onState) 의 sound.play 줄 그대로.
# 인쇄 만화판 (A1, 2026-12-23): 타격 = 물건마다 세 겹 한 방 → (멈칫이 끝나면) 꼬리음 + 비명 (voice.gd). 만화판 이벤트 (docs/remake/interfaces.md 4절) → 소리 이름은 audio/comic/comic.json
# 화면 쪽 소리 (건축가 폭발·화살 박힘·위험 차오름·KO 스매시·마지막 킬·슬로모션) 는 View.sound_cue 신호로 받음
extends Node

const Prof := preload("res://core/prof.gd")

const C := preload("res://core/config.gd")
const SM := preload("res://audio/sound_math.gd")
const BM := preload("res://world/bolt_fx_math.gd") # 번개 '내 고리' 판정 (in_ring)
const Co := preload("res://core/coords.gd")
const Sfx := preload("res://audio/sfx.gd")
const MusicNode := preload("res://audio/music.gd")
const Voice := preload("res://audio/voice.gd")
const SAME_HIT_MS := 200 # 맞음과 날아감 이벤트가 한 묶음인지 (치명·표창이면 비명이 그만큼 늦음)

var sfx: Sfx
var music: MusicNode
var voice: Voice
var table := {} # comic.json
var last_hit := {} # 맞은 사람 id → {at ms, crit, star} (바로 앞 맞음)
var last_counter := {} # 맞은 사람 id → 카운터 맞은 ms (멈칫이 더 김)
var pots: Array = [] # 떨어지는 중인 화분 [{x, y, until ms}] — 그 칸에 블록이 내려앉으면 쨍그랑
var last_countdown := -1
var last_danger = null


func _ready() -> void:
	sfx = Sfx.new()
	sfx.name = "Sfx"
	add_child(sfx)
	var sp: Node = preload("res://audio/sfx_pack.gd").new() # W53: 웹 효과음 wav 묶음 따로 받기 (PC·쪼개지 않은 빌드면 아무 일 없음)
	sp.name = "SfxPack"
	sp.sfx = sfx
	sfx.pack = sp
	add_child(sp)
	music = MusicNode.new()
	music.name = "Music"
	music.sfx = sfx
	add_child(music)
	table = sfx.comic
	voice = Voice.new()
	voice.name = "Voice"
	voice.setup(sfx, table.voice)
	add_child(voice)
	Store.joined.connect(func(_room, _re): voice.scan())
	_apply_settings()
	View.changed.connect(func(k): if k == "sfx" or k == "music": _apply_settings())
	View.sound_cue.connect(_on_cue)
	Store.state_changed.connect(_on_state)
	Store.game_event.connect(_on_event)
	PlayerInput.action_sent.connect(_on_action)


func _apply_settings() -> void:
	sfx.set_volume(float(View.settings.get("sfx", 1.0)))
	music.set_volume(float(View.settings.get("music", 1.0)))


func _process(dt: float) -> void:
	var _pt := Prof.now() # 성능 구간 (--perf-log 만, core/prof.gd)
	_prof_process(dt)
	Prof.add("audio", _pt)


func _prof_process(dt: float) -> void:
	# 내 귀 = 지금 카메라 (G1 이 그림). 없으면 내 몸
	var cam := get_viewport().get_camera_3d()
	var ear_z = null
	if cam != null:
		var g := Co.game(cam.global_position)
		sfx.listener = Vector4(g.x, g.y, g.z, Co.yaw_of(cam))
		ear_z = g.z
	music.update(Store.state if Store.in_room() else {}, dt, ear_z)


# ---------- 도움 ----------
func _me() -> Dictionary:
	return Store.me()


# 내 몸에서 거리 (main.js distToMe). 나를 모르면 null
func _dist(x, y, z = 0.0):
	var p := _me()
	if p.is_empty() or x == null:
		return null
	return sqrt((float(x) - p.x) ** 2 + (float(y) - p.y) ** 2 + ((float(z) if z != null else 0.0) - p.z) ** 2)


func _dist_p(p: Dictionary):
	return null if p.is_empty() else _dist(p.x, p.y, p.z)


func _pos(d: Dictionary, dz := 0.0) -> Vector3:
	return Vector3(d.x, d.y, float(d.get("z", 0.0)) + dz)


func _mine(e: Dictionary, key := "who") -> bool:
	return e.get(key) != null and Store.my_id != null and int(e[key]) == Store.my_id # 사람을 안 건 갈고리 이벤트는 target 이 null


func _pl(id) -> Dictionary:
	return Store.player(id) if id != null else {}


func _swing(chr) -> String:
	return "swing." + SM.comic_object(table, chr)


# 비명: 그 사람 자리에서, 캐릭터·카드 (콩알이면 높게) 높낮이로. wait 초 뒤
func _scream(kind: String, p: Dictionary, wait: float) -> void:
	if p.is_empty():
		return
	var mine: bool = Store.my_id != null and int(p.id) == Store.my_id
	var rate: float = float(table.voice.char.get(str(p.get("char")), 1.0)) * SM.card_rate(p.get("cards"), table.voice.card)
	voice.ask(kind, int(p.id), Time.get_ticks_msec() / 1000.0, wait, mine, 0.0 if mine else _dist_p(p), _pos(p, 0.8), rate)


# ---------- 내 행동 (서버 응답 전에 바로, main.js onLocalAction) ----------
func _on_action(a: Dictionary) -> void:
	var p := _me()
	if a.get("name") == "push" and Store.phase() == "playing" and not p.is_empty() and p.alive and not p.get("controlling", false) and not p.get("stunned", false):
		sfx.play(_swing(p.get("char")))


# ---------- 상태 (main.js onState·HUD) ----------
func _on_state(st: Dictionary, prev: Dictionary) -> void:
	var ph := str(st.get("phase", ""))
	var pph := str(prev.get("phase", ""))
	if ph == "countdown":
		var n := maxi(1, ceili(float(st.round.countdownLeft) / 1000.0))
		if n != last_countdown:
			last_countdown = n
			sfx.play("count")
	else:
		last_countdown = -1
	if pph != "countdown" and ph == "countdown": # 새 판: 앞 판에서 기다리던 것은 버림
		voice.clear()
		pots.clear()
		last_hit.clear()
		last_counter.clear()
	if pph == "countdown" and ph == "playing":
		sfx.play("go")
	if pph == "playing" and ph == "over" and st.get("practice") == null:
		sfx.play("win")
	# 압사 경고 (머리 위 블록이 곧 깜): 없다가 생기면 삑삑
	var p := _me()
	var danger = p.get("danger") if not p.is_empty() and p.alive and ph == "playing" else null
	if danger != null and last_danger == null:
		sfx.play("danger")
	last_danger = danger


# ---------- 이벤트 (main.js handleEvent·feelEvent 의 sound.play 그대로) ----------
func _on_event(e: Dictionary) -> void:
	var me_id = Store.my_id
	var t := str(e.get("type", ""))
	match t:
		"swing":
			if _mine(e):
				return # 내 건 클릭할 때 이미 냄
			var a := _pl(e.get("who"))
			if not a.is_empty():
				sfx.play(_swing(a.get("char")), _dist_p(a), _pos(a))
		"hit":
			if e.get("ok", false) and e.get("target") != null and not e.get("late", false):
				last_hit[int(e.target)] = {"at": Time.get_ticks_msec(), "crit": e.get("crit", false), "star": e.get("star", false)}
			# 닌자 표창: 맞는 소리는 표창이 닿을 때 (main.js handleEvent 가 STAR_FLY_MS 뒤 다시 부름 — 화면 효과·몸짓과 같은 때, W18)
			if e.get("star", false) and not e.get("late", false) and is_inside_tree():
				var late := e.duplicate()
				late.late = true
				get_tree().create_timer(C.STAR_FLY_MS / 1000.0).timeout.connect(_on_event.bind(late))
				return
			_hit(e)
		"fire":
			var a := _pl(e.get("who"))
			if not a.is_empty():
				sfx.play("fire.none", 0.0 if _mine(e) else _dist_p(a))
		"melt":
			var c = e.get("cells", [null])[0]
			if c != null:
				sfx.play("sizzle", _dist(c[0] + 0.5, c[1] + 0.5, c[2]), Vector3(c[0] + 0.5, c[1] + 0.5, c[2]))
		"land":
			var cx := 0.0
			var cy := 0.0
			var cz := INF
			for c in e.cells:
				cx += c[0] + 0.5
				cy += c[1] + 0.5
				cz = minf(cz, c[2])
			cx /= e.cells.size()
			cy /= e.cells.size()
			if _pot_landed(e.cells):
				sfx.play("plant.crash", _dist(cx, cy, cz), Vector3(cx, cy, cz))
				return
			sfx.play("land", _dist(cx, cy, cz), Vector3(cx, cy, cz))
		"death":
			var tp := _pl(e.get("who"))
			if tp.is_empty():
				return
			var d = 0.0 if _mine(e) else _dist_p(tp)
			var pos := _pos(tp, 0.8)
			if _mine(e):
				sfx.play("lose", 0.0)
			match str(e.get("cause", "")):
				"crush":
					sfx.play("crush", d, pos)
					sfx.play("land", d, pos)
					_scream("hit", tp, 0.0)
				"lava":
					sfx.play("lavaDeath." + SM.hazard_style(Store.state), d, pos)
				"train": # 철썩 붙어 실려 가며 비명
					sfx.play("train.hit", d, pos)
					_scream("fall", tp, 0.0)
				"mud":
					sfx.play("mud.set", d, pos)
				"fall": # 멀어지는 비명 → 별 반짝
					_scream("fall", tp, 0.0)
					sfx.play("ko.star", d, pos, 1.0, float(table.starMs) / 1000.0)
		"airJump":
			var a := _pl(e.get("who"))
			if not a.is_empty():
				sfx.play("airJump", 0.0 if _mine(e) else _dist_p(a))
		"pickup":
			if _mine(e):
				sfx.play("pickup")
		"bombPlace":
			sfx.play("tick", 0.0 if _mine(e) else _dist(e.x + 0.5, e.y + 0.5, e.z))
		"boom":
			sfx.play("boom", _dist(e.x, e.y, e.z), _pos(e))
		"roundEvent": # 돌발 이벤트 시작 알림음 (보급 = 줍는 소리, 나머지 = 시작 신호 — sound_math.event_cue)
			var cue := SM.event_cue(e.get("kind"))
			if cue != "":
				sfx.play(cue)
		"boltWarn": # 번개 예고 고리: 째깍 (내가 그 고리 안이면 = 내 발밑이면 바로 곁 소리 — 살아서 필드에 있을 때만, 화면 신호 ui/bolt_alert.gd 와 같은 판정)
			var mine_ring: bool = BM.in_ring(_me(), float(e.x), float(e.y), float(e.get("z", 0.0)), float(e.get("r", 0.0)))
			sfx.play("tick", 0.0 if mine_ring else _dist(e.x, e.y, e.z))
		"bolt": # 번개가 떨어짐
			sfx.play("crit", _dist(e.x, e.y, e.z), _pos(e))
		"throw":
			var a := _pl(e.get("who"))
			if not a.is_empty():
				sfx.play("swing.none", 0.0 if _mine(e) else _dist_p(a))
		"lava":
			sfx.play("rise." + SM.hazard_style(Store.state))
		"clear":
			sfx.play("clear")
		"mark": # 사냥꾼 표식 +1: 쇠 '팅' (개수만큼 높게, 꽉 차면 두 번) — 붙인 사람·붙은 사람만 (sound.js mark)
			if _mine(e, "by") or _mine(e, "target"):
				sfx.play("mark.%d" % clampi(int(e.get("n", 1)), 1, int(C.HUNTER_MARK_MAX)), 0.0)
		"leap", "star", "rush":
			sfx.play("swing.none", 0.0 if _mine(e) else _dist(e.from.x, e.from.y, e.from.z))
		"aim":
			if me_id != null and e.get("targets", []).has(float(me_id)):
				sfx.play("tick", 0.0)
		"shot":
			var chr = _pl(e.get("who")).get("char")
			sfx.play("fire.hunter" if chr == "hunter" else "fire.none", 0.0 if _mine(e) else _dist(e.from.x, e.from.y, e.from.z), _pos(e.from))
		"ultRefund":
			if _mine(e):
				sfx.play("pickup", 0.0)
		"skill", "ult":
			var a := _pl(e.get("who"))
			if not a.is_empty():
				sfx.play("boom" if t == "ult" else "swing.none", 0.0 if _mine(e) else _dist_p(a))
		"wallKick":
			var d = 0.0 if _mine(e) else _dist(e.x, e.y, e.z)
			sfx.play("airJump", d)
			sfx.play("land", d)
		"armor":
			var a := _pl(e.get("who"))
			if not a.is_empty():
				sfx.play("crit", 0.0 if _mine(e) else _dist_p(a))
		"armorBreak":
			var a := _pl(e.get("who"))
			if not a.is_empty():
				sfx.play("crush", 0.0 if _mine(e) else _dist_p(a))
		"quakeRise":
			var c = e.get("cells", [null])[0]
			if c != null:
				var d = _dist(c[0] + 0.5, c[1] + 0.5, c[2])
				sfx.play("land", d)
				sfx.play("boom", (d if d != null else 0.0) + 3)
		"quakeFall":
			var cs: Array = e.get("gone", e.get("cells", []))
			if cs.is_empty():
				cs = e.get("cells", [])
			if not cs.is_empty():
				sfx.play("land", _dist(cs[0][0] + 0.5, cs[0][1] + 0.5, cs[0][2]))
		"ninjaTouch":
			var a := _pl(e.get("who"))
			if not a.is_empty():
				sfx.play("tap", 0.0 if _mine(e) else _dist_p(a))
		"bblock":
			var c = e.cells[0]
			sfx.play(("wall.up" if e.get("kind") == "wall" else "pad.up") if _comic() else "bbRise.big" if e.get("kind") == "big" else "bbRise", 0.0 if _mine(e) else _dist(c[0] + 0.5, c[1] + 0.5, c[2]))
		"bblockGone":
			var c = e.cells[0]
			sfx.play("wood.drop" if _comic() else "bbBreak", _dist(c[0] + 0.5, c[1] + 0.5, c[2]))
		"bigBombWarn":
			var c = e.cells[floori(e.cells.size() / 2.0)]
			var ticks := SM.big_ticks(float(e.get("ms", C.BUILDER_BIG_FUSE_MS)))
			for i in ticks.size():
				var last: bool = i == ticks.size() - 1
				get_tree().create_timer(ticks[i] / 1000.0).timeout.connect(func(): sfx.play("bbTick.strong" if last else "bbTick", _dist(c[0] + 0.5, c[1] + 0.5, c[2])))
		"skillWindup":
			var a := _pl(e.get("who"))
			sfx.play("tick", 0.0 if _mine(e) else _dist_p(a))
		"hookThrow":
			var a := _pl(e.get("who"))
			var d = 0.0 if _mine(e) else _dist_p(a)
			var pos = null if a.is_empty() else _pos(a)
			if _comic():
				sfx.play("hook.throw", d, pos)
				return
			sfx.play("swing.hook", d, pos)
			sfx.play("latch", d, pos)
		"hook":
			if _comic():
				var tp := _pl(e.get("target"))
				if not tp.is_empty():
					sfx.play("hook.stick", 0.0 if _mine(e) or _mine(e, "target") else _dist_p(tp), _pos(tp, 1.4))
				elif e.get("block") != null:
					var b: Array = e.block
					sfx.play("hook.stick", 0.0 if _mine(e) else _dist(b[0] + 0.5, b[1] + 0.5, b[2]), Vector3(b[0] + 0.5, b[1] + 0.5, b[2]))
				return
			if e.has("block") and e.block != null:
				var c := Vector3(e.block[0] + 0.5, e.block[1] + 0.5, e.block[2] + 0.5)
				sfx.play("land", 0.0 if _mine(e) else _dist(c.x, c.y, c.z))
		"bang":
			var d = 0.0 if _mine(e) else _dist(e.x, e.y, e.z)
			sfx.play("fire.none", d)
			sfx.play("boom", d)
		"noteFire":
			sfx.play("pickup", 0.0 if _mine(e) else _dist(e.x, e.y, e.z))
		"ghostDrop":
			sfx.play("tap", _dist(e.x + 0.5, e.y + 0.5, e.z))
		"headBonk":
			var d = 0.0 if _mine(e) else _dist(e.x, e.y, e.z)
			sfx.play("tap", d)
			sfx.play("land", d)
		"dive":
			sfx.play("swing.none", 0.0 if _mine(e) else _dist(e.x, e.y, e.z))
		"diveEnd":
			if e.get("what") == "land":
				sfx.play("land", 0.0 if _mine(e) else _dist(e.x, e.y, e.z))
		"glideRing":
			sfx.play("glideRing.strong" if e.get("hits", []).size() > 0 else "glideRing", 0.0 if _mine(e) else _dist(e.x, e.y, e.z), _pos(e))
		"form":
			var d = 0.0 if _mine(e) else (_dist(e.x, e.y, e.z) if e.has("x") else null)
			sfx.play("strum.metal" if e.get("form") == "metal" else "strum", d)
			if e.get("form") == "metal":
				sfx.play("boom", d)
		"song":
			sfx.play("strum", 0.0 if _mine(e) else _dist(e.x, e.y, e.z), _pos(e))
		"amp":
			var a := _pl(e.get("who"))
			sfx.play("boom", 0.0 if _mine(e) else _dist_p(a))
		"shellFire":
			sfx.play("boom", 0.0 if _mine(e) else _dist(e.x, e.y, e.z))
		"blockBreak":
			var cs: Array = e.get("cells", [])
			if not cs.is_empty():
				sfx.play("shatter", 0.0 if _mine(e) else _dist(cs[0][0] + 0.5, cs[0][1] + 0.5, cs[0][2]))
		"reload":
			if e.has("ammo"):
				if _mine(e):
					sfx.play("latch", 0.0)
			else:
				var a := _pl(e.get("who")) # 갈고리: 뚫어뻥이 부풂 (만화 판은 고무 부푸는 소리)
				var d = 0.0 if _mine(e) else _dist_p(a)
				var pos = null if a.is_empty() else _pos(a)
				if _comic():
					sfx.play("balloon", d, pos, 1.0, float(table.swell[0]) / 1000.0, false, table.swell[1])
				else:
					sfx.play("latch", d, pos)
		"blockGrab":
			sfx.play("tear", 0.0 if _mine(e) else _dist(e.from[0] + 0.5, e.from[1] + 0.5, e.from[2]))
		"respawn":
			if _mine(e) and Store.state.get("practice") == null:
				sfx.play("go")
		"counter":
			last_counter[int(e.target)] = Time.get_ticks_msec()
		"launch": # 같은 묶음의 맞음 이벤트 (치명·표창) 를 먼저 다 본 뒤
			_launch.call_deferred(e)
		"stomp", "fart", "echo":
			sfx.play(SM.comic_event(table, e), 0.0 if _mine(e) else _dist(e.x, e.y, e.z), _pos(e))
		"cardUse":
			if e.get("card") == "plant":
				pots.append({"x": floori(e.x), "y": floori(e.y), "until": Time.get_ticks_msec() + int(table.plantWaitMs)})
			sfx.play(SM.comic_event(table, e), 0.0 if _mine(e) else _dist(e.x, e.y, e.z), _pos(e))
		"cardPicked": # 내 것은 누를 때 화면 신호 (cardPick) 로 이미 냄
			if not _mine(e):
				sfx.play(SM.comic_event(table, e))
		"balloon":
			var a := _pl(e.get("who"))
			if not a.is_empty():
				sfx.play(SM.comic_event(table, e), 0.0 if _mine(e) else _dist_p(a), _pos(a), 1.0, 0.0, false, 1.0 + float(table.balloonPitch) * maxi(0, int(e.get("n", 1)) - 1))
		"railCrack", "railBreak":
			sfx.play(SM.comic_event(table, e), 0.0 if _mine(e) else _dist(e.x + 0.5, e.y + 0.5, 1.0), Vector3(e.x + 0.5, e.y + 0.5, 1.0))
		"bowl": # 날아온 사람에게 부딪힘 — 부딪힌 사람도 비명
			var a := _pl(e.get("target"))
			if not a.is_empty():
				sfx.play(SM.comic_event(table, e), 0.0 if _mine(e, "target") else _dist_p(a), _pos(a))
				_scream("hit", a, float(table.bowlVoiceMs) / 1000.0)
		"crumbleWarn", "crumble", "matchStart", "matchEnd":
			sfx.play(SM.comic_event(table, e))
		# 둘째 조각: 그 사람 자리에서 나는 소리 (내가 끼면 바로 곁)
		"slabCatch", "facade", "hookOver", "hookZip", "hookSwing", "hookSwingEnd", "trainSave", "mudIn", "mudOut", "mudSave":
			var a := _pl(e.get("who"))
			if a.is_empty():
				return
			var key := SM.comic_event(table, e)
			if t == "hookSwingEnd" and not e.get("ok", false): # 놓침: 휘파람 대신 김 빠지는 소리
				key = str(table.drop)
			sfx.play(key, 0.0 if _mine(e) or _mine(e, "target") else _dist_p(a), _pos(a, 1.0))
		"slab", "slabEnd": # 물건 자리에서
			var z := float(e.get("z", 1.0))
			sfx.play(SM.comic_event(table, e), 0.0 if _mine(e, "by") else _dist(e.x, e.y, z), Vector3(e.x, e.y, z))
		"pieceCrack", "pieceBreak": # 자주 나니 가까운 것만, 작게 (빈 cells = 금만 지움)
			var cs: Array = e.get("cells", [])
			if cs.is_empty():
				return
			var P: Dictionary = table.pile
			var mid := Vector3.ZERO
			for c in cs:
				mid += (Vector3(c[0], c[1], c[2]) + Vector3.ONE * 0.5) / cs.size()
			var d = _dist(mid.x, mid.y, mid.z)
			if d != null and d <= float(P.near):
				sfx.play(SM.comic_event(table, e), d, mid, float(P.vol[t]), 0.0, false, float(P.rate[t]))
		"facadeTurn", "facadeFall":
			var f := _fac(int(e.id))
			var pos = Vector3(f.x + 0.5, f.y + 0.5, float(f.z) + 1.0) if not f.is_empty() else null
			sfx.play(SM.comic_event(table, e), 0.0 if _mine(e, "by") or pos == null else _dist(pos.x, pos.y, pos.z), pos)
		"trainWarn", "trainGo", "trainEnd", "mudWarn", "mudRise", "crown", "nextMap": # 판 전체가 들음
			sfx.play(SM.comic_event(table, e))


func _comic() -> bool:
	return bool(Store.state.get("comic", false))


# 집 앞면 (스냅샷 fac) 하나. 막 쓰러졌으면 지난 스냅샷에서
func _fac(id: int) -> Dictionary:
	for st in [Store.state, Store.prev_state]:
		if st is Dictionary:
			for f in st.get("fac", []):
				if int(f.id) == id:
					return f
	return {}


# 그 칸에서 기다리던 화분인가 (맞으면 하나 지움)
func _pot_landed(cells: Array) -> bool:
	var now := Time.get_ticks_msec()
	pots = pots.filter(func(p): return p.until > now)
	for i in pots.size():
		for c in cells:
			if int(c[0]) == pots[i].x and int(c[1]) == pots[i].y:
				pots.remove_at(i)
				return true
	return false


# 맞음·날아감이 화면에 보이는 때까지 (초): 내가 끼면 바로, 남끼리는 보간만큼 늦춤
func _others_wait(e: Dictionary, target_key: String) -> float:
	return 0.0 if _mine(e, "by") or _mine(e, target_key) else C.INTERP_DELAY_MS / 1000.0


# 날아감 (interfaces 4절 launch): 둘만 멈칫한 뒤 꼬리음 + 비명
func _launch(e: Dictionary) -> void:
	var p := _pl(e.get("who"))
	if p.is_empty():
		return
	var h: Dictionary = last_hit.get(int(e.who), {})
	if not h.is_empty() and Time.get_ticks_msec() - h.at > SAME_HIT_MS:
		h = {}
	var boosts := int(h.get("crit", false)) + int(Time.get_ticks_msec() - int(last_counter.get(int(e.who), -SAME_HIT_MS)) < SAME_HIT_MS)
	var wait := SM.stop_sec(table, "launch", boosts) + _others_wait(e, "who") + (C.STAR_FLY_MS / 1000.0 if h.get("star", false) else 0.0)
	sfx.play(SM.comic_event(table, e) + (".crit" if boosts > 0 else ""), 0.0 if _mine(e) else _dist_p(p), _pos(p), 1.0, wait)
	_scream("hit", p, wait)


# 맞음: 때린 사람의 물건 (깡통·슬리퍼·맨주먹) × 세기 한 방 — '딱'·'쿵'·물건 소리 세 겹이 파일 하나. 연타는 갈수록 높게, 왕주먹 카드면 낮게
func _hit(e: Dictionary) -> void:
	var tp := _pl(e.get("target"))
	var a := _pl(e.get("by"))
	if tp.is_empty() or not e.get("ok", false):
		return
	var key := SM.comic_hit(table, a.get("char"), e)
	var thing := str(table.kindObject.get(str(e.get("kind", "")), "")) # 날아간 벽·발차기 같은 것은 때린 사람의 물건이 아님
	if thing != "":
		key = "hit.%s.%s" % [thing, key.get_slice(".", 2)]
	var rate: float = SM.card_rate(a.get("cards"), table.hitCard)
	if SM.hit_tier(e) == "medium":
		rate *= float(table.comboPitch[mini(SM.hit_step(e), table.comboPitch.size()) - 1])
	var wait := _others_wait(e, "target")
	if wait > 0:
		sfx.play(key, _dist_p(tp), _pos(tp), 1.0, wait, false, rate)
	else:
		sfx.play(key, 0.0, null, 1.0, 0.0, false, rate)


# ---------- 화면 쪽 소리 (View.sound_cue) ----------
var title_land_at := -1.0


func _on_cue(kind: String, i: Dictionary) -> void:
	var pos = Vector3(i.x, i.y, i.get("z", 0.0)) if i.has("x") else null
	var d = _dist(i.x, i.y, i.get("z", 0.0)) if i.has("x") else null
	if table.cues.has(kind): # 만화판 화면 소리 (interfaces 6절: stamp·cardFlip·cardPick·cover·paper)
		sfx.play(str(table.cues[kind]))
		return
	match kind:
		"titleLand", "titleBurst", "titleExit": # 타이틀 (title-sound.js land·burst·exit, 메아리 포함 구운 소리) — 테마 = 메뉴 테마
			var tt: Dictionary = sfx.manifest.get("title", {}).get(str(View.menu_theme), {})
			if kind == "titleLand":
				var now := Time.get_ticks_msec() / 1000.0
				if now - title_land_at < C.TITLE_SOUND.landGap:
					return
				title_land_at = now
				sfx.play_list(tt.get("land", []), null, null, minf(1.6, 0.8 + float(i.get("n", 1)) * 0.2)) # 구울 땐 n = 1 (크기 1)
			else:
				var rec = tt.get("burst" if kind == "titleBurst" else "exit")
				if rec != null:
					sfx.play_list([rec])
		"ui":
			sfx.play(str(i.get("key", "")))
		"blast":
			sfx.play("boom", d, pos)
			if i.get("wood", false):
				sfx.play("bbBlast.strong" if i.get("big", false) else "bbBlast", d, pos)
		"arrowStuck":
			sfx.play("land", d)
		"hazardRise":
			sfx.play("rise." + str(i.get("style", SM.hazard_style(Store.state))), null, pos)
		"smash", "koCrush":
			var strong: bool = i.get("me", false) or i.get("near", false)
			sfx.play(kind + (".strong" if strong else ""), 0.0 if i.get("me", false) else null, pos)
		"final":
			sfx.play("final", null, pos, 1.0, 0.0, true)
			music.duck(C.KO_FINAL_MS / 1000.0)
		"lastStand": # 혼자 남음: 글자 ('버텼다!') 가 뜰 때 (fx/fx.gd)
			var a := _pl(i.get("who"))
			if not a.is_empty():
				sfx.play(SM.comic_event(table, {"type": kind}), 0.0 if _mine(i) else _dist_p(a), _pos(a, 1.0))
		"slowmo":
			sfx.slowmo(float(i.get("scale", 1.0)))
