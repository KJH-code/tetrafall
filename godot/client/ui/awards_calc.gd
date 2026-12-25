# 판 끝 칭호 (고도 판 전용 — JS 에 없음): 그 판에 실려 온 이벤트 (kill·combo·counter·hit) 를 사람마다 세어
# 결과 판 승리 글 아래에 최대 MAX_LINES 줄 ("<칭호> · <이름> <수치 글>"). 순수 계산 — 화면은 results.gd, 테스트 tests/test_ui.gd
extends RefCounted

# 칭호 기준 수치 (클라 전용이라 생성 파일 core/config.gd 에 못 넣음 → 여기 표). 이 값 미만이면 안 뜸
const AWARD_MIN := {
	"kills": 2, # 해결사: 킬 수
	"fall": 2, # 밀어내기 왕: 낙사 킬
	"crush": 1, # 압사 장인: 압사 킬
	"combo": 5, # 콤보 장인: 가장 긴 연타 수
	"counter": 2, # 받아치기: 카운터히트 수
	"endure": 120, # 버티기: 끝까지 산 사람의 피해 %
	"sandbag": 1, # 샌드백: 맞은 hit 수 (가장 많이 맞은 사람 — 한 대도 안 맞았으면 없음)
}
const MAX_LINES := 3
const NONE := {"kills": 0, "fall": 0, "crush": 0, "self": 0, "deaths": 0, "combo": 0, "counter": 0, "hits": 0} # 이벤트가 하나도 없던 사람의 줄
# 우선순위 (앞이 먼저). 칭호마다 값이 가장 큰 사람 한 명, 동률이면 st.players 순서가 앞인 사람
const ORDER := ["closer", "crusher", "pusher", "combo", "counter", "perfect", "endure", "sandbag", "slip"]
const TITLES := {
	"closer": "해결사", "crusher": "압사 장인", "pusher": "밀어내기 왕", "combo": "콤보 장인", "counter": "받아치기",
	"perfect": "완벽한 승리", "endure": "버티기", "sandbag": "샌드백", "slip": "발이 미끄러짐",
}
# 수치 글 (%d = 그 칭호의 값)
const STAT_TEXT := {
	"closer": "%d킬", "crusher": "압사 %d킬", "pusher": "낙사 %d킬", "combo": "%d연타", "counter": "카운터 %d번",
	"perfect": "피해 %d%%", "endure": "피해 %d%%", "sandbag": "%d대 맞음", "slip": "첫 탈락이 자멸",
}


# 판 동안 이벤트로 사람마다 셈. 판 중에 들어온 (재접속) 사람은 그 전 이벤트를 못 받아 집계가 모자람 — ui_calc.gd KillTally 와 같은 한계
class Tally:
	var rows := {} # id (int) → {kills, fall, crush, self, deaths (죽은 횟수 — 자멸도 남에게 죽은 것도), combo, counter, hits}
	var first = null # 첫 탈락자 id (없으면 null)
	var first_self := false # 그 첫 탈락이 스스로 떨어진 것인지 (낙사 + 킬 없음 — '발이 미끄러짐'. 자동 블록 압사·용암은 아님)
	var masters := {} # 블록 마스터 판 중에 마스터 편이던 id (note_state) — 판이 끝나면 서버가 master 를 false 로 되돌려 결과 스냅샷만으론 모름
	var chains := {} # 맞는 사람 id → 지금 콤보 사슬 {n 지난 연타 수, by 친 사람 id (여럿이 섞였으면 null)}
	var round_key = null # 세고 있는 판 (at_round)
	var rev := 0 # 바뀔 때마다 +1 (화면이 다시 그릴지 봄)

	func reset() -> void:
		rows = {}
		first = null
		first_self = false
		masters = {}
		chains = {}
		rev += 1

	# 판이 바뀌었으면 (key 가 지난번과 다르면) 먼저 비움. 이벤트를 넣기 전에 부름
	func at_round(key) -> void:
		if key != round_key:
			round_key = key
			reset()

	func row(id: int) -> Dictionary:
		if not rows.has(id):
			rows[id] = NONE.duplicate()
		return rows[id]

	# JSON 숫자 (float) → int id. 숫자가 아니면 (null — 자멸의 killer 등) null
	static func _id(v):
		return int(v) if (v is float or v is int) else null

	# 판 중 스냅샷 (results.gd 가 스냅샷마다 부름): 블록 마스터 판이면 마스터 편 (마스터 + 죽어서 넘어간 사람) id 를 기억.
	# 판 끝 스냅샷에선 마스터도 master 가 false 라 (서버 EndRound) 판 중에 봐 둬야 '완벽한 승리' 에서 뺄 수 있음.
	# 판이 끝난 뒤에 들어온 사람은 못 봄 — 이벤트 집계와 같은 한계
	func note_state(st: Dictionary) -> void:
		if st.get("phase") != "playing" or st.get("mode") != "master":
			return
		for p in st.get("players", []):
			var id = _id(p.get("id"))
			if id != null and p.get("master", false) and not masters.has(id):
				masters[id] = true
				rev += 1

	# 서버 이벤트 하나: kill {killer(자멸이면 null), victim, cause} · combo {by, target, n} · counter {by} · hit {target, ok}. 다른 건 흘림
	func feed(e: Dictionary) -> void:
		match str(e.get("type", "")):
			"kill":
				var victim = _id(e.get("victim"))
				if victim == null:
					return
				var killer = _id(e.get("killer"))
				var own: bool = killer == null or killer == victim
				var cause := str(e.get("cause", ""))
				if first == null:
					first = victim
					first_self = own and cause == "fall" # 킬 없는 압사 (자동 블록)·용암은 '미끄러짐' 이 아님. self 집계는 KillTally·서버 ScoreDeath 와 같이 그대로
				row(victim).deaths += 1
				if own:
					row(victim).self += 1
				else:
					var k := row(killer)
					k.kills += 1
					if cause == "fall" or cause == "crush":
						k[cause] += 1
			"combo":
				# 서버의 n 은 맞는 쪽이 이어 맞은 수 (누가 쳤든 +1) — 마지막 타를 친 사람에게 통째로 주면 남의 타까지 그 사람 연타가 됨.
				# 그래서 맞는 사람마다 사슬을 따로 봄: n 이 지난 n + 1 이면 같은 사슬, 아니면 새 사슬. 사슬 안에서 친 사람이 하나일 때만 그 사람에게 n 을 줌
				# (다른 사람이 끼면 그 사슬은 그 뒤로 아무에게도 안 줌 — 거짓 '장인' 보다 덜 주는 쪽).
				# 한계: 사슬의 첫 타는 combo 이벤트가 없어 (n 은 2 부터 옴) 누가 쳤는지 모름 → 첫 타만 남이 쳤으면 1타 많게 셈
				var by = _id(e.get("by"))
				var target = _id(e.get("target"))
				if by == null or target == null:
					return
				var n := int(e.get("n", 0))
				var ch = chains.get(target)
				if ch != null and n == int(ch.n) + 1:
					ch.n = n
					if ch.by != by:
						ch.by = null
				else:
					ch = {"n": n, "by": by}
					chains[target] = ch
				if ch.by != null:
					var r := row(by)
					r.combo = maxi(int(r.combo), n)
			"counter":
				var by = _id(e.get("by"))
				if by == null:
					return
				row(by).counter += 1
			"hit":
				var target = _id(e.get("target"))
				if target == null or not bool(e.get("ok", false)):
					return
				row(target).hits += 1
			_:
				return
		rev += 1


static func _name(p: Dictionary) -> String:
	return str(p.get("nick", "")) if str(p.get("nick", "")) != "" else str(p.get("name", "?"))


# 이 칭호에서 그 사람의 값. 기준 미달·해당 없음이면 -1
static func _value(award: String, p: Dictionary, r: Dictionary, tally: Tally, winner: bool) -> int:
	match award:
		"closer":
			return int(r.kills) if int(r.kills) >= int(AWARD_MIN.kills) else -1
		"crusher":
			return int(r.crush) if int(r.crush) >= int(AWARD_MIN.crush) else -1
		"pusher":
			return int(r.fall) if int(r.fall) >= int(AWARD_MIN.fall) else -1
		"combo":
			return int(r.combo) if int(r.combo) >= int(AWARD_MIN.combo) else -1
		"counter":
			return int(r.counter) if int(r.counter) >= int(AWARD_MIN.counter) else -1
		"perfect": # 승자가 판 중 죽은 적 없고 (부활하면 피해가 0 으로 돌아오니 deaths 로 봄) 한 대도 안 맞고 피해 0.
			# 블록 마스터의 마스터 편은 필드에 없어 맞을 수 없으니 뺌 — 판 끝 스냅샷은 master 가 이미 false 라 판 중에 기억한 tally.masters 로
			var was_master: bool = p.get("master", false) or tally.masters.has(int(p.id))
			var clean: bool = winner and not was_master and int(r.deaths) == 0 and float(p.get("damage", 0)) == 0.0 and int(r.hits) == 0
			return 0 if clean else -1
		"endure":
			var dmg := int(p.get("damage", 0))
			return dmg if p.get("alive", false) and dmg >= int(AWARD_MIN.endure) else -1
		"sandbag":
			return int(r.hits) if int(r.hits) >= int(AWARD_MIN.sandbag) else -1
		"slip":
			return 1 if tally.first != null and tally.first_self and tally.first == int(p.id) else -1
	return -1


# 결과 판에 띄울 칭호 줄 (최대 MAX_LINES). 우선순위 순으로 칭호마다 값이 가장 큰 사람 한 명 — 동률이면 st.players 순서가 앞인 사람.
# 한 사람은 한 줄만: 값이 가장 큰 사람(들)이 이미 위 칭호를 받았으면 그 칭호는 건너뜀 (2등에게 넘기지 않음 — '왕'·'장인' 이 거짓이 안 되게)
static func pick(tally: Tally, st: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var ps: Array = st.get("players", []).filter(func(p): return not p.get("spectator", false) and not p.get("dummy", false))
	var rnd: Dictionary = st.get("round", {})
	var ids: Array = rnd.get("winnerIds", [])
	if ids.is_empty() and rnd.get("winnerId") != null:
		ids = [rnd.winnerId]
	var winners := {}
	for id in ids:
		winners[int(id)] = true
	var wt = rnd.get("winnerTeam") # 팀전: 서버가 winnerIds 는 비우고 winnerTeam 만 실음 → 그 팀 사람이 승자
	if wt != null:
		for p in ps:
			if p.get("team") != null and str(p.get("team")) == str(wt):
				winners[int(p.id)] = true
	var used := {}
	for award in ORDER:
		if out.size() >= MAX_LINES:
			break
		var best := -1
		var vals: Array = []
		for p in ps:
			var id := int(p.id)
			var v := _value(award, p, tally.rows.get(id, NONE), tally, winners.has(id))
			vals.append(v)
			best = maxi(best, v)
		if best < 0:
			continue
		for i in ps.size():
			if vals[i] == best and not used.has(int(ps[i].id)):
				used[int(ps[i].id)] = true
				var stat: String = STAT_TEXT[award]
				out.append("%s · %s %s" % [TITLES[award], _name(ps[i]), (stat % best) if stat.contains("%d") else stat])
				break
	return out


# ---------- 매치 전체 웃긴 상 (우승 표지 cover_page.gd) ----------
# 상마다 [열쇠, 이 값 이상이면, 글 (%s 이름·%d 값)]. 앞의 것이 먼저, 한 사람은 되도록 한 번만
const MATCH_AWARDS := [
	["selfie", 2, "추락왕 · %s (혼자 %d번)"],
	["rail", 2, "난간 파괴왕 · %s (%d개)"],
	["squash", 2, "인간 쥐포 · %s (%d번 깔림)"],
	["bowl", 2, "인간 볼링공 · %s (%d번 들이받음)"],
	["train", 2, "전철 단골 · %s (%d번 치임)"],
	["mud", 2, "시멘트 동상 · %s (%d번 굳음)"],
	["fart", 3, "방귀 대장 · %s (%d번 뀜)"],
	["flown", 3, "프로 비행사 · %s (%d번 날아감)"],
	["throw", 3, "떠밀기 달인 · %s (%d번 성공)"],
	["stomp", 3, "쿵쿵왕 · %s (스프링 착지 %d번)"],
	["flown", 1, "초보 비행사 · %s (%d번 날아감)"],
	["selfie", 1, "미끄럼 주의 · %s (혼자 떨어짐)"],
	["train", 1, "무임승차 · %s (전철에 치임)"],
	["mud", 1, "시멘트 동상 · %s (1번 굳음)"],
	["squash", 1, "종이 인간 · %s (1번 깔림)"],
]


# 난간은 날려 보낸 사람 몫: 남에게 맞은 지 이만큼 (서버 ms) 안에 그 몸이 뚫은 난간은 때린 사람 것으로 셈
const RAIL_BY_MS := 1500.0


# 사람 id → {열쇠: 수}. 글자 열쇠는 난간 몫을 가리는 데 쓰는 것: "hit" 맞은 사람 → [때린 사람, 언제] · "slab" 날아가는 벽 id → [누구 것, dx, dy, 언제] · "gave" 방금 남의 몫으로 센 난간 [부순 사람, 때린 사람, 언제]
static func match_new() -> Dictionary:
	return {}


# 이벤트 하나를 셈. matchStart 면 처음부터. now = 그 스냅샷의 서버 시각 (ms)
static func match_add(t: Dictionary, e: Dictionary, now := 0.0) -> void:
	var bump := func(id, k: String) -> void:
		if id == null:
			return
		if not t.has(id):
			t[id] = {}
		t[id][k] = int(t[id].get(k, 0)) + 1
	match str(e.get("type", "")):
		"matchStart":
			t.clear()
		"death":
			if str(e.get("cause", "")) == "crush":
				bump.call(e.get("who"), "squash")
			elif str(e.get("cause", "")) in ["train", "mud"]: # 새 맵의 죽음. 민 사람이 있으면 그 사람이 날려 보낸 것으로도
				bump.call(e.get("who"), str(e.cause))
				if e.get("by") != null and e.get("by") != e.get("who"):
					bump.call(e.get("by"), "throw")
			elif str(e.get("cause", "")) == "fall":
				if e.get("by") == null or e.get("by") == e.get("who"):
					bump.call(e.get("who"), "selfie")
				else:
					bump.call(e.get("by"), "throw")
		"launch":
			bump.call(e.get("who"), "flown")
			_hit_by(t, e.get("who"), e.get("by"), now)
		"hit":
			if e.get("ok", false):
				_hit_by(t, e.get("target"), e.get("by"), now)
		"slab":
			t.get_or_add("slab", {})[e.get("id")] = [e.get("by"), e.get("dx"), e.get("dy"), now]
		"slabEnd":
			t.get("slab", {}).erase(e.get("id"))
		"railBreak":
			var by = _railer(t, e, now)
			bump.call(by, "rail")
			if by != e.get("who"):
				t.get_or_add("gave", []).append([e.get("who"), by, now])
		"hookSwing": # 갈고리로 뽑은 난간·집에 깔린 난간: 까닭이 railBreak 바로 뒤에 옴 → 제 몫으로 되돌림
			if str(e.get("k", "")) == "rail":
				_take_back(t, e.get("who"), now)
		"facadeFall":
			_take_back(t, e.get("by"), now)
		"bowl":
			bump.call(e.get("who"), "bowl")
			_hit_by(t, e.get("target"), e.get("by"), now)
		"fart":
			bump.call(e.get("who"), "fart")
		"stomp":
			bump.call(e.get("who"), "stomp")


static func _hit_by(t: Dictionary, who, by, now: float) -> void:
	if by == null or by == who:
		t.get("hit", {}).erase(who)
	else:
		t.get_or_add("hit", {})[who] = [by, now]


# 난간 한 칸은 누구 몫인가: 방금 남에게 맞은 사람이 제 몸으로 뚫었으면 때린 사람, 그 밖 (혼자 부딪힘·제가 날린 벽) 은 부순 사람
static func _railer(t: Dictionary, e: Dictionary, now: float):
	var who = e.get("who")
	var h = t.get("hit", {}).get(who)
	if h == null or now - float(h[1]) > RAIL_BY_MS:
		return who
	for s in t.get("slab", {}).values():
		if s[0] == who and s[1] == e.get("dx") and s[2] == e.get("dy") and now - float(s[3]) <= RAIL_BY_MS:
			return who
	return h[0]


# 같은 스냅샷에서 남의 몫으로 센 난간을 부순 사람에게 되돌림
static func _take_back(t: Dictionary, who, now: float) -> void:
	for g in t.get("gave", []):
		if g[0] == who and g[2] == now:
			t[g[1]].rail -= 1
			t.get_or_add(who, {})["rail"] = int(t[who].get("rail", 0)) + 1
	t.erase("gave")


# 표지 문구 최대 3줄. 칭호는 모든 사람 가운데 진짜 1등에게만 ('난간 파괴왕' 이 2등에게 가면 거짓말). names = id → 이름 (나간 사람은 빠짐)
# 첫 바퀴: 1등 (같으면 그중 아직 안 받은 사람) 이 다 이미 받았으면 그 상은 건너뜀 → 되도록 서로 다른 사람. 줄이 모자라면 둘째 바퀴에서 같은 1등의 다른 일도
static func match_lines(t: Dictionary, names: Dictionary, _winner = null) -> Array:
	var out := []
	var used := {}
	var keys := {}
	for again in [false, true]:
		for a in MATCH_AWARDS:
			if out.size() >= MAX_LINES or keys.has(a[0]):
				continue
			var top := 0
			for id in names:
				top = maxi(top, int(t.get(id, {}).get(a[0], 0)))
			if top < int(a[1]):
				continue
			var firsts: Array = names.keys().filter(func(id): return int(t.get(id, {}).get(a[0], 0)) == top)
			var fresh: Array = firsts.filter(func(id): return not used.has(id))
			if fresh.is_empty() and not again:
				continue
			var who = (firsts if fresh.is_empty() else fresh)[0]
			used[who] = true
			keys[a[0]] = true
			var text := str(a[2])
			out.append(text % ([names[who], top] if text.contains("%d") else [names[who]]))
	return out


# ---------- 꾸미기 받기 (cover_page.gd, chars/hats.gd gift) ----------
# 이 사람이 1등 (같으면 다 같이) 한 상의 열쇠, 표지에 뜬 것이 먼저. names = 표지까지 남은 사람들
static func match_mine(t: Dictionary, names: Dictionary, me) -> Array:
	var out := []
	for a in MATCH_AWARDS:
		var n := int(t.get(me, {}).get(a[0], 0))
		if not names.has(me) or n < int(a[1]) or out.has(a[0]):
			continue
		if names.keys().all(func(id): return int(t.get(id, {}).get(a[0], 0)) <= n):
			out.append(a[0])
	return out


# 이 스냅샷에서 선물을 받을 수 있나: 매치가 표지까지 왔고 내가 그 매치의 사람 (구경꾼·연습·먼저 나간 사람은 아님)
static func gift_due(st: Dictionary, me) -> bool:
	var m = st.get("match")
	if not (m is Dictionary) or str(m.get("stage", "")) != "cover" or str(st.get("mode", "")) == "practice":
		return false
	return st.get("players", []).any(func(p): return p.get("id") == me and not p.get("spectator", false))
