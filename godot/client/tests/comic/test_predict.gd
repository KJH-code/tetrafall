# 내 조작 즉시 반응 (N1): 이동 규칙이 서버와 같은가 (sim_move.gd ↔ fixtures/predict.json), 다시 돌리기·고침·바로 맞춤 (predict.gd), 입력 묶음 (player_input.gd)
extends RefCounted

const C := preload("res://core/config.gd")
const Sim := preload("res://core/sim_move.gd")

const FIX := "res://tests/fixtures/predict.json"
const MAX_DIFF := 0.005 # 칸

var errors: Array = []


func check(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


static func fixture() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(FIX))


static func field_of(w: int, d: int, h: int, cells: Array, edge := 0) -> Sim.Field:
	var f := Sim.Field.new()
	f.w = w
	f.d = d
	f.h = h
	f.edge = edge
	f.grid.resize(w * d * h)
	for c in cells:
		f.grid[(int(c[2]) * d + int(c[1])) * w + int(c[0])] = 1
	return f


static func dist(b: Sim.Body, s: Dictionary) -> float:
	return sqrt(pow(b.x - float(s.x), 2) + pow(b.y - float(s.y), 2) + pow(b.z - float(s.z), 2))


# 처음 상태 + 입력만으로 끝까지: 틱마다 서버와 같은 자리·속도·남은 공중 점프·대시
func test_predict_moves_like_server() -> void:
	var fx := fixture()
	check(fx.scenes.size() == 9, "장면 9개 (%d)" % fx.scenes.size())
	for sc in fx.scenes:
		var f := field_of(int(sc.w), int(sc.d), int(sc.h), sc.cells, int(sc.edge))
		var b := Sim.Body.new()
		b.from_snapshot(sc.start, 0.0)
		var worst := 0.0
		for i in sc.steps.size():
			var s: Dictionary = sc.steps[i]
			Sim.step(b, s["in"], fx.tick, f)
			worst = maxf(worst, dist(b, s))
			var pr: Dictionary = s.pr
			if absf(b.vz - pr.vz) > 0.01 or absf(b.kx - pr.kx) > 0.01 or absf(b.ky - pr.ky) > 0.01 or b.g != pr.g or int(b.aj) != int(pr.aj) or int(b.ad) != int(pr.ad) or b.wb != pr.wb or b.hb != pr.hb or absf(maxf(0.0, b.dash_at - b.t) - pr.dc) > 0.01:
				check(false, "%s %d틱: 상태가 다름 vz %.3f/%.3f k (%.3f, %.3f)/(%.3f, %.3f) 땅 %s/%s" % [sc.name, i, b.vz, pr.vz, b.kx, b.ky, pr.kx, pr.ky, b.g, pr.g])
				break
		check(worst <= MAX_DIFF, "%s: 가장 큰 차이 %.4f칸 > %.3f" % [sc.name, worst, MAX_DIFF])


# 어느 틱의 스냅샷에서 시작해도 그 뒤가 같음 (pr 만으로 이어짐)
func test_predict_from_any_snapshot() -> void:
	var fx := fixture()
	for sc in fx.scenes:
		var f := field_of(int(sc.w), int(sc.d), int(sc.h), sc.cells, int(sc.edge))
		var worst := 0.0
		var n: int = sc.steps.size()
		for from in range(0, n - 1, 3):
			var b := Sim.Body.new()
			b.from_snapshot(sc.steps[from], 0.0)
			for i in range(from + 1, mini(from + 9, n)):
				Sim.step(b, sc.steps[i]["in"], fx.tick, f)
				worst = maxf(worst, dist(b, sc.steps[i]))
		check(worst <= MAX_DIFF, "%s: 중간 스냅샷에서 이어 돌린 차이 %.4f칸" % [sc.name, worst])
