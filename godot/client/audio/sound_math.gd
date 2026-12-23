# 소리 순수 계산 (client/sound.js bus·falloff, hit-tier.js, music.js 분위기, shared/title.js lobbyTheme, bblock-look bigTicks).
# 노드 없음 → tests/test_audio.gd 가 JS 와 같은 값인지 봄
extends RefCounted

const C := preload("res://core/config.gd")


# 거리(칸)에 따라 작아지는 크기 (dist null = 1)
static func falloff(dist) -> float:
	if dist == null:
		return 1.0
	return maxf(0.2, 1.0 - float(dist) / C.SFX_HEAR_RANGE)


# 돌발 이벤트가 시작할 때 알림음 (서버 이벤트 roundEvent 의 kind → 효과음 키): 보급은 줍는 소리, 나머지 (폭우·돌풍·저중력·빙판·번개) 는 '시작' 신호 "go".
# 예전엔 "danger" 였는데 (c9 리뷰 F5) 압사 경고 (audio.gd — 머리 위 블록이 곧 깜) 와 같은 키·같은 파일이라 이벤트를 켠 판에선 25초마다 압사 경고와 똑같은 소리가 났음.
# "go" = 판 시작·내 부활 때만 나는 소리 (경고 뜻 없음, 판 중간엔 안 겹침) — 예고 째깍 "tick"·낙뢰 "crit"·보급 "pickup"·압사 "danger" 와도 다른 키. 새 파일은 안 구움 (audio/baked/manifest.json 에 있는 키).
# 종류가 비었으면 "" (안 냄)
static func event_cue(kind) -> String:
	var k := str(kind) if kind != null else ""
	if k == "":
		return ""
	return "pickup" if k == "supply" else "go"


# 소리 하나의 크기·좌우 (sound.js bus): pos (게임 좌표 Vector3) 가 있고 내 소리(dist 0)가 아니면 내 귀(listener: Vector4 x,y,z,yaw) 기준
# 돌려줌 Vector2(크기, 좌우 -1~1, 오른쪽 +)
static func listen(dist, pos, listener) -> Vector2:
	var d = dist
	var pan := 0.0
	if pos != null and listener != null and not (dist != null and float(dist) == 0.0):
		var L: Vector4 = listener
		var dx: float = pos.x - L.x
		var dy: float = pos.y - L.y
		d = sqrt(dx * dx + dy * dy + (pos.z - L.z) * (pos.z - L.z))
		var len := sqrt(dx * dx + dy * dy)
		if len > 0.3:
			pan = clampf((dx * sin(L.w) - dy * cos(L.w)) / len * C.SFX_PAN, -1.0, 1.0)
	return Vector2(falloff(d), pan)


# 타격 소리 세기 (hit-tier.js): crit > heavy (마무리·묵직한 kind) > light (표창·투사체) > medium
static func hit_tier(e: Dictionary) -> String:
	if e.get("crit", false):
		return "crit"
	if e.get("finish", false) or C.SFX_HEAVY_KINDS.has(e.get("kind", "")):
		return "heavy"
	if e.get("star", false) or C.SFX_LIGHT_KINDS.has(e.get("kind", "")):
		return "light"
	return "medium"


static func hit_step(e: Dictionary) -> int:
	var n = e.get("n")
	if n == null or float(n) == 0:
		n = e.get("streak")
	if n == null or float(n) == 0:
		n = 1
	return mini(C.SFX_HIT_COMBO.size(), maxi(1, int(n)))


# 구운 타격 소리 이름 (bake-audio: hit.<무기>.<1|2|3|heavy|crit>), 크기 배율 (약타 SFX_HIT_LIGHT)
static func hit_key(chr, form, tier: String, step: int) -> String:
	var w := "none"
	if chr != null and C.SFX_WEAPONS.has(chr):
		w = "bardMetal" if chr == "bard" and form == "metal" else str(chr)
	var t := tier if tier == "heavy" or tier == "crit" else str(step)
	return "hit.%s.%s" % [w, t]


static func hit_vol(tier: String) -> float:
	return C.SFX_HIT_LIGHT if tier == "light" else 1.0


# ---------- 인쇄 만화판 (A1, 표 = audio/comic/comic.json) ----------
# 앞에 튼 것 (last) 을 뺀 n 개 중 하나 (rnd = 난수 정수)
static func pick_other(n: int, last: int, rnd: int) -> int:
	if n <= 1:
		return 0
	if last < 0 or last >= n:
		return rnd % n
	return (last + 1 + rnd % (n - 1)) % n


# 그 캐릭터가 때리는 물건 (탱크 깡통·닌자 슬리퍼, 나머지 맨주먹)
static func comic_object(t: Dictionary, chr) -> String:
	return str(t.object.get(str(chr), t.objectDefault))


# 맞음 이벤트 → 타격음 이름 hit.<물건>.<약|중|강|치명>
static func comic_hit(t: Dictionary, chr, e: Dictionary) -> String:
	return "hit.%s.%s" % [comic_object(t, chr), t.tier[hit_tier(e)]]


# 만화판 이벤트 (interfaces 4절) → 소리 이름. 카드 쓰기는 카드마다, 풍선은 0 개면 터짐. 모르면 ""
static func comic_event(t: Dictionary, e: Dictionary) -> String:
	var kind := str(e.get("type", ""))
	if kind == "cardUse":
		return str(t.cards.get(str(e.get("card", "")), ""))
	if kind == "balloon" and int(e.get("n", 1)) <= 0:
		return "balloon.pop"
	return str(t.events.get(kind, ""))


# 둘만 멈칫하는 시간 (초). boosts = 곱하는 번수 (치명 1 + 카운터 1): 서버 ConfigComic.cs COMIC_STOP_MS·COMIC_STOP_MULT·COMIC_STOP_MAX_MS 와 같은 값 (표의 stop)
static func stop_sec(t: Dictionary, kind: String, boosts := 0) -> float:
	return minf(float(t.stop[kind]) * pow(float(t.stop.mult), boosts), float(t.stop.max)) / 1000.0


# 카드에 따른 높낮이 (스냅샷 players[].cards = [[id, 단, 남은 횟수]…], map = {카드: [1단, 2단]})
static func card_rate(cards, map: Dictionary) -> float:
	var r := 1.0
	if cards is Array:
		for c in cards:
			if c is Array and c.size() >= 2 and map.has(str(c[0])):
				var by: Array = map[str(c[0])]
				r *= float(by[clampi(int(c[1]) - 1, 0, by.size() - 1)])
	return r


# 만화판 곡: 메뉴·대기실·판 사이는 calm, 맵 표에 있으면 그 곡 (옥상이 무너지기 시작하면 긴장 버전), 그 밖은 예전 고르기
static func comic_song(t: Dictionary, state: Dictionary) -> String:
	var md := mood(state)
	if md == "calm":
		return str(t.music.calm)
	var id = state.map.get("id") if state.get("map") is Dictionary else null
	if not t.music.map.has(id):
		return song_key(state, md)
	var roof = state.get("roof")
	var falling: bool = roof is Dictionary and (float(roof.get("edge", 0)) > 0 or roof.get("warn") != null)
	return str(t.music.map[id]) + (".tense" if md == "lava" or falling else "")


# 메뉴·대기실 앰비언트 테마 (shared/title.js lobbyTheme): 대기실(연습 아님)이면 고른 맵 테마, 무작위면 fallback, 그 밖 null
static func lobby_theme(state: Dictionary, fallback = null):
	if state.is_empty() or state.get("phase") != "lobby" or state.get("practice") != null or not state.has("map"):
		return null
	var pick = state.map.get("choice")
	if pick == "random" and fallback != null and C.TITLE_THEMES.has(fallback):
		return fallback
	var m = pick if pick != null and pick != "random" else state.map.id
	var id = C.WORLD_MAP_THEME.get(m)
	return id if id != null and C.TITLE_THEMES.has(id) else null


# 앰비언트를 틀 테마 (music.js ambientTheme): 메뉴(state 없음) = 메뉴 테마, 대기실 = 방 맵 테마, 그 밖 = 없음 (곡)
static func ambient_theme(state: Dictionary, menu_theme):
	if state.is_empty():
		return menu_theme
	return lobby_theme(state, menu_theme)


# 곡 분위기 (main.js): 판 중 (카운트다운 포함) 위험이 차오르면 lava, 아니면 battle, 그 밖 calm
static func mood(state: Dictionary) -> String:
	if state.is_empty():
		return "calm"
	var ph = state.get("phase")
	if ph == "playing" or ph == "countdown":
		return "lava" if state.get("lava", {}).get("active", false) else "battle"
	return "calm"


# 구운 곡 이름 (music.js songKey + 긴장): lobby | <테마> | <테마>.tense
static func song_key(state: Dictionary, md: String) -> String:
	if md == "calm":
		return "lobby"
	var theme = null
	if not state.is_empty() and state.has("map"):
		theme = C.WORLD_MAP_THEME.get(state.map.id)
	var key: String = theme if theme != null and C.MUSIC_THEMES.has(theme) else C.MUSIC_THEME_DEFAULT
	return key + (".tense" if md == "lava" else "")


# 위험 액체 종류 (sound.js update): 맵 테마의 hazard.style, 없으면 fallback
static func hazard_style(state: Dictionary) -> String:
	if not state.is_empty() and state.has("map"):
		var theme = C.WORLD_MAP_THEME.get(state.map.id)
		if theme != null and C.WORLD_THEMES.has(theme):
			var hz = C.WORLD_THEMES[theme].get("hazard", {})
			if hz is Dictionary and hz.has("style"):
				return hz.style
	return C.SFX_HAZARD.fallback


# 위험 액체 지속음 크기 (sound.js hazard): 표면까지 높이 dist (null = 멀리)
static func hazard_level(style: String, live: bool, dist) -> float:
	if not live or dist == null:
		return 0.0
	var H: Dictionary = C.SFX_HAZARD
	var near := maxf(H.min, 1.0 - float(dist) / H.range)
	return float(H.vol.get(style, 0.3)) * near


# 건축가 대폭발 째깍 시각들 ms (shared/bblock-look.js bigTicks)
static func big_ticks(ms: float) -> Array:
	var out := []
	for f in C.BB_BIG_TICKS:
		out.append(roundi(f * ms))
	return out
