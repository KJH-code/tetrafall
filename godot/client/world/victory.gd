# 판 끝 연출 순서 (shared/victory.js 그대로) + 클로즈업할 승자 고르기 (client/main.js 판 끝). 순수 계산, 정답 자료 tests/fixtures/victory.json
# 판 끝 → 'slow' (마지막 킬 슬로모션) → 'closeup' (카메라가 승자 앞) → 'results' (RESULTS_HERO_MS) → 'lobby'
extends RefCounted

const C := preload("res://core/config.gd")

# 매치 (만화 판) 의 판 끝 카메라 — 단계는 서버 스냅샷 match.stage 를 따름
const MATCH := {
	"slow_grace_ms": 300.0, # 승자 클로즈업이 이만큼 이어졌으면 슬로모션으로 안 돌아감 (판 끝 첫 프레임엔 슬로모션 신호가 한 박자 늦음)
	# 마지막 KO 느린 화면 (내가 죽었으면): KO 자리 → 승자를 이은 줄의 이쪽, 승자에서 dist. look 발에서 바라볼 점, lift 드는 각 [적어도, 많아야], turn 승자가 KO 자리를 안 가리게 옆으로 (라디안), keep 승자가 화면 가운데에서 벗어나도 되는 만큼 (세로 시야 절반의 몇 배), fly 여기서 승자 앞으로 가는 초 (도장판이 떠 있는 1.4초 안에 승자를 오래 보게)
	"slow": {"dist": 5.0, "look": 1.0, "lift": [0.15, 0.7], "turn": 0.3, "keep": 0.45, "fly": 0.4},
	# 카드 고르기·공개: 판 전체를 천천히 돎
	"pick": {"yaw": 0.7, "turn": 0.1, "pitch": -0.5, "dist": 1.05, "min": 9.0, "look_z": 0.6}, # turn 라디안/초, dist = 판 긴 변의 배, min 칸
	# 표지: 우승자 앞을 천천히 좌우로
	"cover": {"dist": 2.6, "up": 1.15, "look": 0.95, "swing": 0.5, "speed": 0.35}, # swing 정면에서 벌어지는 각, speed 라디안/초
}


# star = 클로즈업할 승자가 있음, slow_left = 판 끝 순간 슬로모션 남은 ms. 반환 값은 판 끝부터 ms
static func plan(star: bool, slow_left := 0.0, reduced := false) -> Dictionary:
	if not star:
		return {"closeupAt": 0.0, "resultsAt": 0.0, "endAt": C.RESULTS_HERO_MS}
	var closeup := maxf(0.0, slow_left if is_finite(slow_left) else 0.0)
	var results: float = closeup + (C.VICTORY_CLOSEUP_REDUCED_MS if reduced else C.VICTORY_CLOSEUP_MS)
	return {"closeupAt": closeup, "resultsAt": results, "endAt": results + C.RESULTS_HERO_MS}


# t = 판 끝부터 ms
static func stage(p, t) -> String:
	if p == null or t == null or not (t >= 0):
		return "lobby"
	if t < p.closeupAt:
		return "slow"
	if t < p.resultsAt:
		return "closeup"
	if t < p.endAt:
		return "results"
	return "lobby"


# 승자 (모두의 카메라가 이 사람에게): 팀전이면 이긴 팀에서 살아 있는 사람 (없으면 아무 팀원), 아니면 winnerIds 중 살아 있는 사람 (없으면 첫째). 없으면 null
static func star_of(st: Dictionary):
	var rd = st.get("round", {})
	if typeof(rd) != TYPE_DICTIONARY:
		return null
	var players: Array = st.get("players", [])
	var wt = rd.get("winnerTeam")
	if wt != null:
		for p in players:
			if p.get("team") == wt and p.alive:
				return int(p.id)
		for p in players:
			if p.get("team") == wt:
				return int(p.id)
		return null
	var ws := []
	for id in rd.get("winnerIds", []) if rd.get("winnerIds") != null else []:
		for p in players:
			if int(p.id) == int(id):
				ws.append(p)
	for p in ws:
		if p.alive:
			return int(p.id)
	return int(ws[0].id) if not ws.is_empty() else null


# 매치의 판 끝 단계: show = 마지막 킬 슬로모션 (slow_now) → 승자 클로즈업, pick·reveal = 카드 고르기, cover = 표지.
# was = 지난 프레임 단계, held = 그 단계가 이어진 ms. 다른 값 (none·play) 은 lobby
static func match_stage(server: String, slow_now: bool, was := "lobby", held := 0.0) -> String:
	match server:
		"show":
			if was == "closeup" and held > float(MATCH.slow_grace_ms):
				return "closeup"
			return "slow" if slow_now else "closeup"
		"pick", "reveal":
			return "pick"
		"cover":
			return "cover"
	return "lobby"


# 표지에 설 사람: 매치 우승자 (팀전이면 이긴 팀에서 살아 있는 사람 먼저). 없으면 null
static func champion(st: Dictionary):
	var m = st.get("match")
	if typeof(m) != TYPE_DICTIONARY:
		return null
	var win = m.get("winner")
	var team = m.get("winnerTeam")
	return star_of({"players": st.get("players", []), "round": {"winnerTeam": team, "winnerIds": [win] if win != null else []}})


# 카드 고르기 카메라 (게임 좌표): t 초, 판 w × d → {"eye", "look"}
static func pick_shot(t: float, w: float, d: float) -> Dictionary:
	var P: Dictionary = MATCH.pick
	var yaw: float = float(P.yaw) + t * float(P.turn)
	var far := maxf(float(P.min), maxf(w, d) * float(P.dist))
	var look := Vector3(w / 2.0, d / 2.0, float(P.look_z))
	return {"eye": look + Vector3(cos(yaw) * cos(float(P.pitch)), sin(yaw) * cos(float(P.pitch)), -sin(float(P.pitch))) * far, "look": look}


# 표지 카메라: 우승자 자리 at·바라보는 쪽 yaw
static func cover_shot(t: float, at: Vector3, yaw: float) -> Dictionary:
	var K: Dictionary = MATCH.cover
	var a: float = yaw + sin(t * float(K.speed)) * float(K.swing)
	return {"eye": at + Vector3(cos(a) * float(K.dist), sin(a) * float(K.dist), float(K.up)), "look": at + Vector3(0, 0, float(K.look))}
