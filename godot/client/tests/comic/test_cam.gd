# 3인칭 카메라 (N1, world/cam_math.gd TP · cam_rig.gd third_person), 매치 판 끝 카메라 (world/victory.gd), 시점 설정 옮기기 (core/view.gd)
extends RefCounted

const C := preload("res://core/config.gd")
const Cam := preload("res://world/cam_math.gd")
const CamRig := preload("res://world/cam_rig.gd")
const Sim := preload("res://core/sim_move.gd")
const Vic := preload("res://world/victory.gd")
const ViewScript := preload("res://core/view.gd")

const N := 14
const H := 16
const DT := 1.0 / 60.0

var errors: Array = []


func check(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


static func root() -> Node:
	return (Engine.get_main_loop() as SceneTree).root


# 옥상 비슷한 판: 난간 두 칸 (가운데 두 칸 구멍), 계단실 2×2×2 + 디딤돌, 실외기, 쌓인 블록 (높이 1~4)
static func _roof() -> Dictionary:
	var f := Sim.Field.new()
	f.w = N
	f.d = N
	f.h = H
	f.grid.resize(N * N * H)
	var props: Array = [] # 그 옆에서 볼 칸들
	var rails := ""
	var ring: Array = []
	for i in N - 1:
		ring.append(Vector2i(i, 0))
	for i in N - 1:
		ring.append(Vector2i(N - 1, i))
	for i in N - 1:
		ring.append(Vector2i(N - 1 - i, N - 1))
	for i in N - 1:
		ring.append(Vector2i(0, N - 1 - i))
	for c in ring:
		var gap: bool = (c.x in [N / 2 - 1, N / 2]) or (c.y in [N / 2 - 1, N / 2])
		rails += "0" if gap else ("2" if (c.x + c.y) % 5 == 0 else "1")
		if not gap:
			_fill(f, c.x, c.y, 2)
			props.append(c)
	for c in [[3, 3, 2], [4, 3, 2], [3, 4, 2], [4, 4, 2], [5, 3, 1], [9, 4, 1], [10, 4, 1], [9, 9, 4], [10, 9, 3], [9, 10, 2], [4, 9, 1], [4, 10, 2], [5, 10, 3], [11, 7, 1], [7, 11, 2]]:
		_fill(f, c[0], c[1], c[2])
		props.append(Vector2i(c[0], c[1]))
	return {"f": f, "rails": rails, "props": props}


static func _fill(f: Sim.Field, x: int, y: int, h: int) -> void:
	for z in h:
		f.grid[(z * f.d + y) * f.w + x] = 1


# 난간·계단실·쌓인 블록 바로 옆 200자리: 걸으며 도는 동안 카메라가 단단한 칸 안에 안 들어가고 한 프레임에 0.6칸 넘게 안 튐
func test_cam_third_beside_walls() -> void:
	var m := _roof()
	var f: Sim.Field = m.f
	var solid := func(x: float, y: float, z: float) -> bool: return f.solid(floori(x), floori(y), floori(z))
	var wires := Cam.wire_cells(m.rails, N, N)
	check(wires.size() == m.rails.length() - m.rails.count("0") and wires.has(Vector3i(0, 0, 1)) and wires.has(Vector3i(0, 1, 1)) and not wires.has(Vector3i(N / 2, 0, 1)), "철망 칸 %d" % wires.size())
	for c in wires:
		check(f.solid(c.x, c.y, 0) and f.solid(c.x, c.y, 1), "철망 자리 %s" % c)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var rig = CamRig.new()
	var st := {"field": {"w": N, "d": N}, "roof": {"rails": m.rails}}
	var spots := 0
	var inside := 0
	var worst := 0.0
	var over := 0
	var frames := 0
	var near := 0
	while spots < 200:
		var c: Vector2i = m.props[rng.randi() % m.props.size()]
		var side: Vector2i = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)][rng.randi() % 4]
		var at := c + side
		if at.x < 0 or at.y < 0 or at.x >= N or at.y >= N or f.solid(at.x, at.y, 0):
			continue
		spots += 1
		var b := Sim.Body.new()
		b.x = at.x + 0.5 - side.x * 0.19 # 벽에 붙어 섬
		b.y = at.y + 0.5 - side.y * 0.19
		var yaw := rng.randf() * TAU
		var turn := rng.randf_range(-2.2, 2.2)
		var pitch := rng.randf_range(-0.6, 0.35)
		var go := {"fwd": rng.randi_range(-1, 1), "strafe": rng.randi_range(-1, 1), "jump": rng.randf() < 0.2, "yaw": yaw, "acts": []}
		rig.third_reset()
		var last = null
		for i in 50:
			yaw += turn * DT
			go.yaw = yaw
			Sim.step(b, go, DT * 1000.0, f)
			if b.z < -0.5:
				break # 구멍으로 떨어짐
			var look := {}
			rig.third_person(DT, b.pos(), yaw, pitch, Cam.blocker(solid, {}, rig.wires(st)), look)
			var e := Vector3(rig.eye.x, rig.eye.y, rig.eye.z)
			frames += 1
			near += 1 if rig.tp_dist < float(Cam.TP.dist) - 0.3 else 0
			if f.solid(floori(e.x), floori(e.y), floori(e.z)) and not wires.has(Vector3i(floori(e.x), floori(e.y), floori(e.z))):
				inside += 1
			if last != null:
				var d: float = e.distance_to(last)
				worst = maxf(worst, d)
				over += 1 if d > 0.6 else 0
			last = e
	print("   [카메라] 200자리 %d프레임: 칸 속 %d · 가장 큰 한 프레임 %.2f칸 · 0.6 넘음 %d · 당겨진 프레임 %d%%" % [frames, inside, worst, over, near * 100 / frames])
	check(inside == 0, "칸 속에 들어간 프레임 %d" % inside)
	check(over == 0, "0.6칸 넘게 튄 프레임 %d (최대 %.2f)" % [over, worst])
	rig.cam.free()
	rig.free()


# 평지에 서 있는 나를 평소 각도로 볼 때: 내 키가 화면의 22~30% (V1: 카메라를 옆·위로 옮기며 아래 값 24 → 22), 지평선은 화면 위쪽, 발은 화면 안. 시점은 마우스에 안 늦음
func test_cam_third_framing() -> void:
	var rig = CamRig.new()
	root().add_child(rig)
	var flat := func(_x: float, _y: float, z: float) -> bool: return z < 0.0
	var me := Vector3(7.5, 7.5, 0.0)
	var look := {}
	for i in 30:
		look = {}
		rig.third_person(DT, me, 0.8, 0.0, flat, look)
	var e := Vector3(rig.eye.x, rig.eye.y, rig.eye.z)
	var dir := (Vector3(look.x, look.y, look.z) - e).normalized()
	var half := tan(deg_to_rad(75.0 * float(Cam.TP.fov_k)) / 2.0)
	var pitch := asin(dir.z)
	var at := func(z: float) -> float: # 화면 높이 (0 위 · 1 아래)
		var v := me + Vector3(0, 0, z) - e
		var a := atan2(v.z, Vector2(v.x, v.y).length()) - pitch
		return 0.5 - 0.5 * tan(a) / half
	var tall: float = at.call(0.0) - at.call(C.PLAYER_HEIGHT)
	var horizon := 0.5 - 0.5 * tan(-pitch) / half
	print("   [카메라] 내 키 화면의 %.1f%% · 머리 %.2f · 발 %.2f · 지평선 %.2f" % [tall * 100.0, at.call(C.PLAYER_HEIGHT), at.call(0.0), horizon])
	check(tall >= 0.22 and tall <= 0.30, "내 키 %.3f" % tall)
	check(at.call(0.0) < 0.95 and at.call(C.PLAYER_HEIGHT) > 0.2, "몸이 화면 안")
	check(horizon > 0.2 and horizon < 0.5, "지평선 %.2f" % horizon)
	# 휙 돌려도 (초당 20라디안) 그 프레임에 자리·방향이 다 옴
	look = {}
	rig.third_person(DT, me, 0.8 + 20.0 * DT, 0.0, flat, look)
	var e2 := Vector3(rig.eye.x, rig.eye.y, rig.eye.z)
	var want := Cam.orbit_dir(0.8 + 20.0 * DT, -float(Cam.TP.tilt)) * float(Cam.TP.dist)
	var right := Vector3(sin(0.8 + 20.0 * DT), -cos(0.8 + 20.0 * DT), 0.0)
	check(e2.distance_to(me + Vector3(0, 0, float(Cam.TP.up)) + right * float(Cam.TP.side) + want) < 0.02, "휙 돌린 프레임의 자리 %s" % e2)
	check(absf(angle_difference(atan2(look.y - e2.y, look.x - e2.x), 0.8 + 20.0 * DT)) < 0.001, "휙 돌린 프레임의 방향")
	rig.queue_free()


# 부활·순간 베기처럼 멀리 옮겨지면 카메라도 바로 (옛 자리에서 끌려오지 않음)
func test_cam_third_cut() -> void:
	var rig = CamRig.new()
	var flat := func(_x: float, _y: float, z: float) -> bool: return z < 0.0
	rig.third_person(DT, Vector3(2, 2, 0), 0.0, 0.0, flat, {})
	rig.third_person(DT, Vector3(11, 11, 0), 0.0, 0.0, flat, {})
	check(Vector3(rig.tp_at).distance_to(Vector3(11, 11, 0)) < 0.001, "바로 따라옴 %s" % rig.tp_at)
	check(absf(rig.eye.x - (11 - cos(float(Cam.TP.tilt)) * float(Cam.TP.dist))) < 0.02, "카메라도 바로 %.2f" % rig.eye.x)
	rig.cam.free()
	rig.free()


# 매치 판 끝 단계 (서버 match.stage → View.victory_stage) 와 표지에 설 사람
func test_match_stage() -> void:
	check(Vic.match_stage("show", true) == "slow", "show + 슬로모션 = slow")
	check(Vic.match_stage("show", false) == "closeup", "show = closeup")
	check(Vic.match_stage("show", true, "closeup", 50.0) == "slow", "첫 프레임 뒤에 온 슬로모션은 받음")
	check(Vic.match_stage("show", true, "closeup", 900.0) == "closeup", "클로즈업이 자리 잡으면 안 돌아감")
	check(Vic.match_stage("pick", false) == "pick" and Vic.match_stage("reveal", false) == "pick", "pick·reveal = pick")
	check(Vic.match_stage("cover", false) == "cover", "cover")
	check(Vic.match_stage("play", false) == "lobby" and Vic.match_stage("", true) == "lobby", "그 밖 = lobby")
	var ps := [{"id": 1, "alive": false, "team": "red"}, {"id": 2, "alive": true, "team": "red"}, {"id": 3, "alive": true, "team": "blue"}]
	check(Vic.champion({"players": ps, "match": {"winner": 3, "winnerTeam": null}}) == 3, "우승자")
	check(Vic.champion({"players": ps, "match": {"winner": null, "winnerTeam": "red"}}) == 2, "이긴 팀의 산 사람")
	check(Vic.champion({"players": ps, "match": {"winner": null, "winnerTeam": null}}) == null and Vic.champion({"players": ps}) == null, "없으면 null")


# 매치 한 판 끝: 클로즈업 → 판 전체 → 표지. 단계가 바뀔 때 카메라가 한 번에 안 튀고, 다음 판이 시작되면 내 3인칭으로
func test_match_camera() -> void:
	var keep := [Store.state, Store._players_by_id, Store.my_id, View.victory_stage, View.victory_id, View.time_scale, View.settings.duplicate()]
	View.settings.reducedMotion = false
	View.settings.lowGfx = false
	View.settings.third = true
	View.time_scale = 1.0
	View.victory_stage = "lobby"
	var ps := [{"id": 1, "alive": true, "team": null, "yaw": 0.0, "damage": 0.0}, {"id": 2, "alive": true, "team": null, "yaw": 1.2, "damage": 0.0}]
	var shown := {1: Vector3(3.5, 3.5, 0), 2: Vector3(9.5, 8.5, 0)}
	Store.my_id = 1
	Store._players_by_id = {1: ps[0], 2: ps[1]}
	var rig = CamRig.new()
	root().add_child(rig)
	var none := func(_x: float, _y: float, z: float) -> bool: return z < 0.0
	var put := func(phase: String, stage: String) -> void:
		Store.state = {"phase": phase, "players": ps, "pieces": [], "field": {"w": 14, "d": 14}, "round": {"winnerIds": [2]}, "match": {"stage": stage, "winner": 2, "winnerTeam": null}}
	var last = null
	var worst := 0.0
	var spots := {}
	for step in [["playing", "play"], ["over", "show"], ["over", "pick"], ["over", "reveal"], ["over", "cover"]]:
		put.call(step[0], step[1])
		for i in 90:
			rig.update_victory()
			rig.place(DT, shown, none)
			var e := Vector3(rig.eye.x, rig.eye.y, rig.eye.z)
			if last != null:
				worst = maxf(worst, e.distance_to(last))
			last = e
		spots[step[1]] = [last, str(View.victory_stage), View.victory_id, rig._last_shot[1]]
	check(spots.show[1] == "closeup" and spots.show[2] == 2, "show = 승자 클로즈업 %s" % [spots.show])
	check(spots.pick[1] == "pick" and spots.reveal[1] == "pick" and spots.cover[1] == "cover" and spots.cover[2] == 2, "단계 %s" % [spots])
	check(spots.pick[0].distance_to(Vector3(7, 7, 0)) > 9.0 and spots.pick[3].distance_to(Vector3(7, 7, float(Vic.MATCH.pick.look_z))) < 0.01, "카드 고르기 = 판 전체 %s" % [spots.pick])
	check(spots.pick[0].distance_to(spots.reveal[0]) > 0.5, "천천히 돎")
	check(absf(spots.cover[0].distance_to(shown[2] + Vector3(0, 0, float(Vic.MATCH.cover.up))) - float(Vic.MATCH.cover.dist)) < 0.01, "표지 = 우승자 앞 %s" % [spots.cover])
	check(worst < 1.2, "장면이 바뀔 때 한 프레임 %.2f칸" % worst)
	check(not rig.hide_me(), "판 끝엔 내 몸을 안 숨김")
	put.call("countdown", "none")
	rig.update_victory()
	rig.place(DT, shown, none)
	check(View.victory_stage == "lobby" and Vector3(rig.eye.x, rig.eye.y, rig.eye.z).distance_to(shown[1]) < 6.0, "다음 판 = 내 3인칭 %s" % [rig.eye])
	# 우승자가 판에 없으면 (떨어진 뒤) 판 전체, 움직임 줄이기면 바로 그 자리
	View.settings.reducedMotion = true
	put.call("over", "cover")
	rig.update_victory()
	rig.place(DT, {1: shown[1]}, none)
	check(rig._vic_shot == "pick" and Vector3(rig.eye.x, rig.eye.y, rig.eye.z).distance_to(Vic.pick_shot(DT, 14, 14).eye) < 0.01, "우승자가 없으면 판 전체, 바로 %s" % [rig.eye])
	# 매치가 없는 방 (예전 규칙) 은 예전 순서
	Store.state = {"phase": "playing", "players": ps, "pieces": [], "field": {"w": 14, "d": 14}, "round": {"winnerIds": [2]}}
	rig.update_victory()
	Store.state = Store.state.duplicate()
	Store.state.phase = "over"
	rig.update_victory()
	check(View.victory_stage == "closeup" and rig.vic_plan != null, "예전 규칙 판 끝 %s" % View.victory_stage)
	rig.queue_free()
	Store.state = keep[0]
	Store._players_by_id = keep[1]
	Store.my_id = keep[2]
	View.victory_stage = keep[3]
	View.victory_id = keep[4]
	View.time_scale = keep[5]
	View.settings = keep[6]


# 예전 설정 파일의 third=false 는 처음 한 번 3인칭으로 바뀌고, 그 뒤 고른 값은 남음
func test_third_setting_moves_once() -> void:
	check(ViewScript.migrate_third({"third": false}) and ViewScript.migrate_third({}) and ViewScript.migrate_third({"third": false, "settings_version": "x"}), "예전 파일 = 3인칭")
	check(not ViewScript.migrate_third({"third": false, "settings_version": 2.0}) and ViewScript.migrate_third({"third": true, "settings_version": 2.0}), "새 파일 = 고른 값")
	check(ViewScript.migrate_outline({"outline": false}) and not ViewScript.migrate_outline({"outline": false, "settings_version": 2.0}), "먹선: 예전 웹 기본값 (끔) 은 한 번 켜고, 새 파일에서 끈 것은 그대로")
	var path := "user://test_settings_n1.json"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"third": false, "sens": 1.7}))
	f.close()
	var a = ViewScript.new()
	check(a.settings.third, "새 설치 = 3인칭")
	a.load_settings(path)
	check(a.settings.third and a.settings.sens == 1.7, "처음 켤 때 3인칭, 다른 값은 그대로")
	a.settings.third = false # 설정 창에서 1인칭을 고름
	a.save_settings(path)
	var b = ViewScript.new()
	b.load_settings(path)
	check(not b.settings.third and b.settings.sens == 1.7, "그 뒤엔 고른 값 유지")
	# 설정 창을 안 열고 껐다 켜도 두 번 안 옮김
	f = FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"third": false}))
	f.close()
	b.load_settings(path)
	check(int(JSON.parse_string(FileAccess.get_file_as_string(path)).get("settings_version", 0)) == ViewScript.SETTINGS_VERSION, "옮긴 것을 바로 적음")
	DirAccess.remove_absolute(path)
	a.free()
	b.free()
