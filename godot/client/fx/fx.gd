# 효과 (F1, docs/remake/design.md 6절 타격 시간표): 서버 이벤트 → 별·글자·집중선·먼지·KO. world.gd 가 fx_root 에 붙이고 setup(rig) 을 부름.
# 타격 3단 (FXC.HIT): jab 잔타 = 흰 별 · smash 날리기·스킬 = 별판 글자 · crit 치명·카운터 = 큰 글자 + 집중선.
#   내가 낀 타격은 도착 즉시, 남끼리는 FXC.OTHERS_MS 늦게 (화면 보간·소리와 같은 때). 카메라는 내가 때리거나 맞았을 때만 움직임
#   맞은 몸 흰 번쩍·떨림·멈칫·날아가는 자세는 몸이 스스로 함 (chars/body.gd), 날아가는 꼬리 먼지·'철퍼덕!' 은 world/body_fx.gd
# 화면 전체 시계 (View.time_scale) 는 마지막 킬에만 느려짐 (fx/ko.gd)
extends Node3D
const Opts := preload("res://core/opts.gd")

const Prof := preload("res://core/prof.gd")

const C := preload("res://core/config.gd")
const Co := preload("res://core/coords.gd")
const FM := preload("res://fx/fx_math.gd")
const Effects := preload("res://fx/effects.gd")
const KO := preload("res://fx/ko.gd")
const Text := preload("res://fx/comic_text.gd")
const CardFx := preload("res://fx/card_fx.gd")
const EventFx := preload("res://fx/event_fx.gd")
const Bodies := preload("res://world/bodies.gd")
const FXC := preload("res://fx/fx_config.gd")
const SM := preload("res://audio/sound_math.gd")
const WC := preload("res://world/world_config.gd")

var effects: Node3D
var ko: Node3D
var text: CanvasLayer # 별판 글자·집중선
var cards: RefCounted # 옥상·카드 이벤트
var event_fx: Node3D # 돌발 이벤트 세계 연출 (만화 판에서는 안 옴)
var rig = null # world/cam_rig.gd
var last_scale := 1.0
var events := 0 # 효과를 낸 이벤트 수 (헤드리스 확인용)
var demo_next := -1.0 # 확인용 (명령줄 --fx-demo): 판 중 1.2초마다 가짜 맞음·낙사
var queue: Array = [] # 늦춰 낼 것 {at (ms), f}
var pend := {} # 같은 묶음의 launch (맞은 사람 → 이벤트) — 뒤따르는 hit 이 가져감
var counters := {} # 맞은 사람 → 카운터 시각
var _shown := false
var last_by := {} # 맞은 사람 → {by, at} 마지막으로 날린 사람


func _init() -> void:
	effects = Effects.new()
	ko = KO.new()
	text = Text.new()
	effects.text = text
	ko.fx = effects
	ko.post = post
	cards = CardFx.new()
	cards.fx = effects
	cards.host = self
	event_fx = EventFx.new()
	add_child(text)
	add_child(effects)
	add_child(ko)
	add_child(event_fx)


func _ready() -> void:
	add_to_group("fx")
	var w := get_parent().get_parent() if get_parent() != null else null
	if w != null and w.has_method("solid_at"):
		effects.solid = w.solid_at # 조각이 땅에 닿아 튐
		event_fx.world = w # 빙판이 칸 윗면을 찾음
	if Opts.args().has("--fx-demo"):
		demo_next = 0.0
	Store.game_event.connect(on_event)
	PlayerInput.action_sent.connect(_on_action)


func setup(cam_rig) -> void:
	rig = cam_rig
	rig.hook = _cam_hook


func _process(dt: float) -> void:
	var _pt := Prof.now() # 성능 구간 (--perf-log 만, core/prof.gd)
	_prof_process(dt)
	Prof.add("fx 효과", _pt)


func _prof_process(dt: float) -> void:
	read_settings()
	var s: float = ko.time_scale()
	View.time_scale = s
	if s != last_scale:
		last_scale = s
		View.sound_cue.emit("slowmo", {"scale": s})
	if demo_next >= 0.0 and Store.phase() == "playing" and Effects.now_ms() >= demo_next:
		demo_next = Effects.now_ms() + 1200.0
		_demo()
	if is_visible_in_tree() != _shown: # 판이 숨으면 (메뉴·대기실) 떠 있던 글자·그림을 비움 — 글자 층은 3D 가 숨어도 따로 보임
		_shown = not _shown
		if not _shown:
			clear()
	new_round(Store.phase())
	step(minf(0.1, dt) * s)


# 새 판 카운트다운이 되는 순간: 앞 판에서 떨어지던 화분은 버림
var last_phase := ""

func new_round(phase: String) -> void:
	if phase == "countdown" and last_phase != "countdown":
		cards.pots.clear()
	last_phase = phase


func clear() -> void:
	effects.clear()
	text.clear()
	queue.clear()
	pend.clear()
	cards.pots.clear()


# 한 걸음 (dt = 느린 배율을 곱한 초). 늦춘 것을 내고 그림·글자를 흘림 — 견본 도구 (tools/fx_sheet.gd) 도 이것만 부름
func step(dt: float) -> void:
	var cam: Camera3D = rig.cam if rig != null else (get_viewport().get_camera_3d() if is_inside_tree() else null)
	text.cam = cam
	_run_queue()
	effects.update(dt, cam)
	text.step(dt)
	event_fx.update(dt, cam, Store.state, bool(View.settings.get("lowGfx", false)))


# 화질·움직임 줄이기 → 효과 수준 (프레임마다)
func read_settings() -> void:
	effects.lv = FXC.level_of(str(WC.level), bool(View.settings.get("lowGfx", false)))
	effects.reduced = bool(View.settings.get("reducedMotion", false))
	text.reduced = effects.reduced


func _cam_hook(cam: Camera3D) -> void:
	if rig != null and rig.sky_blend > 0.0:
		return
	var o: Vector3 = effects.shake_offset()
	if o != Vector3.ZERO:
		cam.position += Vector3(o.x, o.z, -o.y)
	ko.cam_hook(cam)
	# 카메라 반동·시야 조임 (흔들림 위에, 마지막 킬 줌 뒤)
	var k: Vector4 = effects.kick_now()
	if k != Vector4.ZERO:
		var m: float = 1.0 if View.mode == "first" else float(FXC.KICK.third)
		cam.rotate_object_local(Vector3.UP, deg_to_rad(k.y * m))
		cam.rotate_object_local(Vector3.RIGHT, deg_to_rad(k.x * m))
		cam.rotate_object_local(Vector3.FORWARD, deg_to_rad(k.z * m))
		cam.fov *= 1.0 - k.w


func _demo() -> void:
	var ps: Array = Store.state.get("players", [])
	if ps.size() < 2:
		return
	var a: Dictionary = ps[0]
	var b: Dictionary = ps[1]
	var f: Dictionary = Store.state.field
	if randf() < 0.6:
		on_event({"type": "launch", "who": b.id, "by": a.id, "power": 8.0, "dx": 1.0, "dy": 0.0})
	on_event({"type": "hit", "by": a.id, "target": b.id, "ok": true, "crit": randf() < 0.3})
	on_event({"type": "death", "who": b.id, "cause": "fall", "x": -1.0, "y": f.d / 2.0, "z": -2.0, "out": {"x": -1, "y": 0}})


# 내 밀치기는 서버를 기다리지 않고 바로 팔을 뻗음 (준비 자세는 world/bodies.gd → chars/body.gd local_attack)
func _on_action(a: Dictionary) -> void:
	var p := Store.me()
	if a.get("name") == "push" and Store.phase() == "playing" and not p.is_empty() and p.alive and not p.get("controlling", false) and not p.get("stunned", false):
		effects.start_punch(Store.my_id)


# ---------- 도움 ----------
func _pl(id) -> Dictionary:
	return Store.player(id) if id != null else {}


func _mine(e: Dictionary, key := "who") -> bool:
	return e.get(key) != null and Store.my_id != null and int(e[key]) == Store.my_id


static func _at(p: Dictionary, dz := 0.0) -> Vector3:
	return Vector3(float(p.x), float(p.y), float(p.get("z", 0.0)) + dz)


static func _cell(c: Array, dz := 0.0) -> Vector3:
	return Vector3(float(c[0]) + 0.5, float(c[1]) + 0.5, float(c[2]) + dz)


# ms 뒤에 냄 (0 이면 바로)
func _later(ms: float, f: Callable) -> void:
	if ms <= 0.0:
		f.call()
	else:
		queue.append({"at": Effects.now_ms() + ms, "f": f})


func _run_queue() -> void:
	var now := Effects.now_ms()
	for q in queue.duplicate():
		if now >= q.at:
			queue.erase(q)
			q.f.call()


# 이 사람을 방금 (2초 안) 날린 사람이 나인가 (난간 깨짐·낙사가 내 덕인지)
func hit_by_me(who) -> bool:
	var l: Dictionary = last_by.get(int(who), {}) if who != null else {}
	return not l.is_empty() and Store.my_id != null and int(l.by) == Store.my_id and Effects.now_ms() - l.at < 2000.0


func post(px: float, ms: float) -> void:
	if effects.reduced or not is_inside_tree():
		return
	var n := get_tree().get_first_node_in_group("print_post")
	if n != null:
		n.kick(px, ms)


# ---------- 이벤트 ----------
func on_event(e: Dictionary) -> void:
	var t := str(e.get("type", ""))
	var done := true
	match t:
		"roundEvent": # 돌발 이벤트 시작 (길이 ms·보급) → 세계 연출
			event_fx.on_round_event(e)
		"counter":
			counters[int(e.target)] = Effects.now_ms()
		"launch": # 같은 묶음에서 hit 보다 먼저 옴 → hit 이 가져가서 한 번에 냄 (hit 이 없는 기술이면 이번 프레임 끝에 스스로)
			pend[int(e.who)] = e
			if e.get("by") != null:
				last_by[int(e.who)] = {"by": int(e.by), "at": Effects.now_ms()}
			_flush.call_deferred(int(e.who))
		"hit":
			_hit(e)
		_:
			done = _feel(e, t)
			done = cards.on_event(e) or done
			done = _skill(e, t) or done
	if done:
		events += 1


func _flush(who: int) -> void:
	if pend.has(who):
		var l: Dictionary = pend[who]
		_hit({"type": "hit", "by": l.get("by"), "target": who, "ok": true})


# 맞음: 단계·자리·때를 정함
func _hit(e: Dictionary) -> void:
	var tp := _pl(e.get("target"))
	if tp.is_empty():
		return
	if not e.get("ok", false):
		effects.puffs(_at(tp, 1.0), 1, 0.35, 180.0, 0.6) # 무적이라 무시: 작은 먼지만
		return
	var id := int(e.target)
	var l: Dictionary = pend.get(id, {})
	pend.erase(id)
	var a := _pl(e.get("by"))
	var dir = null
	if not l.is_empty():
		dir = {"x": float(l.get("dx", 1)), "y": float(l.get("dy", 0))}
	elif not a.is_empty():
		var v := Vector2(tp.x - a.x, tp.y - a.y)
		v = v.normalized() if v.length() > 0.0 else Vector2(1, 0)
		dir = {"x": v.x, "y": v.y}
	var g := grade(e, not l.is_empty(), Effects.now_ms() - float(counters.get(id, -1e9)) < FXC.OTHERS_MS)
	var mine := _mine(e, "target") or _mine(e, "by")
	var wait := 0.0 if mine else float(FXC.OTHERS_MS)
	if e.get("star", false): # 닌자 표창: 판정은 즉시지만 맞는 그림은 표창이 닿을 때
		wait += C.STAR_FLY_MS
	_later(wait, smack.bind(id, _at(tp, 1.0), dir, g, word_of(e, a, g), mine, _mine(e, "target")))


# 타격 단계: 치명·카운터 crit > 날리기·센 기술 smash > 잔타 jab
static func grade(e: Dictionary, launch: bool, counter := false) -> String:
	if e.get("crit", false) or counter:
		return "crit"
	return "smash" if launch or SM.hit_tier(e) == "heavy" else "jab"


static func word_of(e: Dictionary, by: Dictionary, g: String) -> String:
	if FXC.HIT[g].word == "":
		return ""
	var k := str(e.get("kind", ""))
	if g != "crit" and FXC.WORDS.skill.has(k):
		return FXC.WORDS.skill[k]
	return FXC.WORDS.get(str(by.get("char", "")), FXC.WORDS.other)[1 if g == "crit" else 0]


# 맞은 순간: 별·줄 + 글자 + (내가 낌) 집중선·화면
func smack(id: int, pos: Vector3, dir, g: String, word: String, mine: bool, me_t: bool) -> void:
	var H: Dictionary = FXC.HIT[g]
	effects.impact(pos, dir, g)
	effects.hit_squash(id)
	if word != "":
		var at := pos
		if dir != null:
			at -= Vector3(float(dir.x), float(dir.y), 0.0) * (FXC.HIT_NEAR if me_t and View.mode == "first" else FXC.HIT_PUSH) # 1인칭으로 맞으면 때린 사람 쪽 눈앞에
		text.pop(word, at + Vector3(0, 0, 0.35), H.word, {"mine": mine})
	if mine:
		if H.focus:
			text.focus_at(pos)
		screen(g, me_t, dir)


# 내가 낀 타격의 화면: 흔들림 · 반동·시야 조임 · 1인칭 팔 반동 · 색 어긋남. dir = 밀린 쪽 (null = 모름)
func screen(g: String, me_t: bool, dir) -> void:
	var H: Dictionary = FXC.HIT[g]
	var K: Dictionary = FXC.KICK
	effects.shake(H.shake[1 if me_t else 0], H.shake_ms)
	if me_t:
		var side := 0.0 # 밀린 쪽이 화면 오른쪽이면 +
		var c: Camera3D = rig.cam if rig != null else null
		if dir != null and c != null and c.is_inside_tree():
			side = Co.gxyz(float(dir.x), float(dir.y), 0.0).dot(c.global_basis.x)
		effects.cam_kick(float(H.kick) * K.hurt_pitch, 0.0, -side * float(H.kick) * K.hurt_roll, float(H.fov))
		effects.vm_kick(Vector3(side, -0.8, 0.6) * float(H.vm))
	else:
		effects.cam_kick(float(H.kick) * K.hit_pitch, randf_range(-1.0, 1.0) * float(H.kick) * K.hit_yaw, 0.0, float(H.fov))
		effects.vm_kick(Vector3(0.0, 0.25, 1.0) * float(H.vm)) # 주먹이 몸 쪽으로 튕겨 돌아옴
	post(H.mis[0], H.mis[1])


# 착지·죽음 등 공통
func _feel(e: Dictionary, t: String) -> bool:
	var fx = effects
	match t:
		"swing":
			if not _mine(e) and not _pl(e.get("who")).is_empty():
				fx.start_punch(e.who)
				return true
		"land": # 블록이 내려앉음: 바닥 가장자리로 먼지 몇 뭉치
			var cells: Array = e.get("cells", [])
			if cells.is_empty():
				return false
			var cz := INF
			for c in cells:
				cz = minf(cz, c[2])
			var n := 0
			for c in cells:
				if c[2] == cz and n < 4:
					n += 1
					fx.puffs(Vector3(c[0] + (0.0 if n % 2 else 1.0), c[1] + (0.0 if n < 3 else 1.0), cz + 0.08), 1, 0.45, 340.0, 1.4, 0.3)
			return true
		"finalKill":
			ko.final(e)
			return true
		"death":
			var tp := _pl(e.get("who"))
			if tp.is_empty():
				return false
			var big := _mine(e) or _mine(e, "by") or hit_by_me(e.get("who"))
			_later(0.0 if big else float(FXC.OTHERS_MS), ko.death.bind(e, big))
			return true
		"airJump":
			var a := _pl(e.get("who"))
			if not a.is_empty():
				fx.puffs(_at(a, 0.05), 2, 0.35, 220.0, 1.2, -0.5)
				return true
		"boom":
			fx.explode(_at(e), FXC.BOOM_K.boom)
			return true
		"throw":
			if _mine(e):
				fx.start_punch(Store.my_id)
				return true
	return false


# 사냥꾼 표식 +1 불꽃 색 (main.js mark: 꽉 차면 HUNT_MARK_UI.full 금빛, 아니면 빨강)
static func mark_color(n) -> int:
	return int(C.HUNT_MARK_UI.full) if float(n) >= C.HUNTER_MARK_MAX else 0xff3a2a


# main.js handleEvent: 캐릭터 스킬·아이템 등 이벤트별 파편·고리·흔들림
func _skill(e: Dictionary, t: String) -> bool:
	var fx = effects
	match t:
		"markGone":
			var tp := _pl(e.get("target"))
			if tp.is_empty():
				return false
			fx.puffs(_at(tp, C.PLAYER_HEIGHT + 0.3), 2, 0.35, 260.0)
		"mark":
			var tp := _pl(e.get("target"))
			if tp.is_empty():
				return false
			fx.star(_at(tp, C.PLAYER_HEIGHT + 0.3), 0.6, 140.0, mark_color(e.get("n", 0)))
		"leap", "rush": # 뛰어오른 자리·내린 자리 먼지
			fx.puffs(_at(e.from, 0.1), FXC.count(4, fx.lv), 0.55, 380.0)
			if e.get("to") != null and e.to is Dictionary and t == "leap":
				_later(float(e.get("ms", 0)), fx.puffs.bind(_at(e.to, 0.1), FXC.count(4, fx.lv), 0.55, 380.0))
		"ult": # 필살기: 몸에서 뻗는 줄 한 번
			var a := _pl(e.get("who"))
			if a.is_empty():
				return false
			fx.lines(_at(a, 0.9), Vector3.ZERO, FXC.count(10, fx.lv), 0.7, 220.0, 1.0, 0.7)
		"blink": # 순간 베기: 떠난 자리 먼지 + 나온 자리 별
			fx.puffs(Vector3(e.from.x, e.from.y, e.to.z + 0.3), FXC.count(4, fx.lv), 0.6, 320.0)
			fx.star(_at(e.to, 0.9), 0.8, 110.0)
		"wallKick":
			var wall := Vector3(e.x + e.dir.x * 0.5, e.y + e.dir.y * 0.5, e.z + 0.6)
			fx.puffs(wall, FXC.count(4, fx.lv), 0.45, 300.0)
			fx.lines(wall, Vector3(-e.dir.x, -e.dir.y, 0.6), 4, 0.6, 150.0, 0.5)
		"armorBreak":
			var a := _pl(e.get("who"))
			if a.is_empty():
				return false
			fx.star(_at(a, 1.0), 1.4, 160.0, FXC.COL.sky)
			fx.bits("chip", _at(a, 1.0), null, FXC.count(8, fx.lv), 6.0, 0.22, FXC.COL.sky)
		"quakeRise":
			var cells: Array = e.get("cells", [])
			if cells.is_empty():
				return false
			for c in cells:
				fx.puffs(_cell(c, 0.15), 1, 0.6, 420.0, 1.6, 1.4)
				fx.chunks(_cell(c, 0.5), null, FXC.COL.dust, FXC.count(1, fx.lv), 5.0, 0.16)
		"charge": # 방패 돌진: 지나는 길에 먼지가 줄줄이
			var f := Vector3(cos(float(e.get("yaw", 0))), sin(float(e.get("yaw", 0))), 0.0)
			for i in 4:
				fx.puffs(_at(e, 0.1) + f * (i * 0.8), 1, 0.5, 340.0, 0.8, 0.4, i * 45.0)
		"slam":
			fx.quake(_at(e), float(e.r))
			fx.stamp("crack", _at(e, 0.05), float(e.r) * 1.5, 800.0, FXC.COL.ink, {"mode": fx.FLAT, "order": 0, "fade": 0.65})
		"hook":
			if e.get("target") != null or e.get("block") == null:
				return false
			fx.puffs(_cell(e.block, 0.5), 3, 0.4, 300.0) # 블록에 걸림
		"bang":
			var f := Vector2(cos(e.yaw), sin(e.yaw))
			fx.star(Vector3(e.x + f.x * 0.75, e.y + f.y * 0.75, e.z + 1.15), 1.1, 110.0, FXC.COL.orange)
			fx.lines(Vector3(e.x + f.x * 0.75, e.y + f.y * 0.75, e.z + 1.15), Vector3(f.x, f.y, 0), 6, 0.8, 150.0, 0.4)
		"noteEnd":
			fx.star(_at(e), 0.5, 100.0, int(C.BARD_NOTE_COLOR))
		"empower": # 닌자 강화: 손끝에서 줄이 뻗음
			var a := _pl(e.get("who"))
			if a.is_empty():
				return false
			fx.lines(_at(a, 1.0), Vector3.ZERO, FXC.count(8, fx.lv), 0.6, 220.0, 1.0, 0.6)
		"spin", "ninjaTouch", "practiceReset", "charChange", "padBoost":
			var a := _pl(e.get("who"))
			if a.is_empty():
				return false
			fx.puffs(_at(a, 0.1), 3, 0.45, 300.0)
		_:
			return false
	return true
