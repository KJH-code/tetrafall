# 맵 견본 (M0, 옥상·크기 여럿·부서짐은 Y3): 서버 없이 세 맵 스냅샷 (docs/remake/interfaces-2.md C) 을 식으로 만들어 판에 넣고 사진을 찍음. 장면 도구는 print_shot.gd 것을 씀
#   xvfb-run -a godot --path godot/client --audio-driver Dummy --rendering-driver opengl3 --resolution 1280x720 -s res://tools/map_shot.gd -- --map roof|subway|site --out <png> [--fixture tests/fixtures/map_<id>.json] [--at calm|warn|run|all] [--size 16] [--men 4] [--from top|eye|third|over|all] [--crack] [--low]
#   godot --headless --path godot/client -s res://tools/map_shot.gd -- --write     → tests/fixtures/map_subway.json·map_site.json 을 다시 씀
#   godot --headless --path godot/client -s res://tools/map_shot.gd -- --check     → 뷰 파일이 없는 맵이 와도 판이 한 바퀴를 다 도는지 (옥상 → 뷰 없는 지하철·공사장 → 옥상). 틀리면 종료 코드 1
# --at    calm 평소 · warn 예고 중 · run 전철이 지나가는·시멘트가 오르는 중·바깥 줄이 무너진 뒤 (기본) · all 셋 다 (<이름>-calm.png …)
# --size  판 크기 12·14·16·17·18·19·20 (기본 14). 쉼표로 여럿이면 <이름>-<크기>.png. --fixture 를 주면 그 파일의 14칸 스냅샷을 그대로 씀
# --from  top 위에서 · eye 눈높이 · third 3인칭 카메라 자리 (world/cam_math.gd TP) · over 구경하는 사람의 전체 보기 (world/cam_rig.gd 식) · all 앞 셋 (<이름>-top.png …)
# --crack 쌓인 조각 둘에 금이 가서 부서질 때까지 <이름>-crack-0.png … (판 시계가 고르게 가게 엔진 인자 --fixed-fps 30 과 같이)
# --men   사람 수 (기본 그 크기의 인원, 최대 8)
# 다른 단위의 테스트는 이 파일을 preload 해서 snap(맵, 크기, 순간, …) 을 바로 부르면 됨. 끝 줄 '화풍 사진: …', 스크립트 오류가 있으면 종료 코드 1
extends "res://tools/print_shot.gd"

const MOMENTS := ["calm", "warn", "run"]
const MAPS := ["subway", "site"] # 예시 파일이 있는 맵
const NAMES := {"roof": "옥상", "subway": "지하철", "site": "공사장"}
const RV := preload("res://world/roof_view.gd")
const LP := preload("res://world/lobby_preview.gd")
const Cam := preload("res://world/cam_math.gd")
const WC := preload("res://world/world_config.gd")
# 옥상 소품 (서버 ConfigRoof.cs ROOF_PLANS 와 같음 — 테스트): [실외기 x, y, w, d] · 계단실 x, y (없으면 []) · 물탱크. 나머지 하나씩은 반 바퀴 돌린 자리
const ROOF_PLANS := {12: [[3, 3, 1, 2], [], false], 14: [[4, 4, 1, 2], [], false], 16: [[4, 5, 2, 1], [11, 4], false], 17: [[4, 5, 2, 1], [12, 4], true], 18: [[5, 6, 2, 1], [13, 4], true], 19: [[5, 6, 2, 1], [14, 4], true], 20: [[6, 7, 2, 1], [15, 4], true]}
const CRACK_AT := [-60.0, 120.0, 420.0, 760.0, 1120.0, 1260.0, 1430.0, 2100.0] # 부서짐 사진: 금이 간 뒤 ms (1200 에 부서짐)
const FIRST := 200 # 첫 장면은 몸·배경을 나눠 짓는 입장 몫까지 기다림
const MEN := [["ninja", "봇 두부"], ["tank", "봇 김치"], ["ninja", "봇 만두"], ["tank", "봇 단무지"], ["ninja", "봇 두부 2"], ["tank", "봇 김치 2"], ["ninja", "봇 만두 2"], ["tank", "봇 단무지 2"]]
const LANE_V := 22.0 # 전철 빠르기 (칸/초) · 길이 (칸)
const LANE_LEN := 12.0
const DIP := 0.4 # k번째 시멘트 높이 = k − DIP

var args := {}


# ---- 배치 식 (docs/remake/design-2.md 맵). 서버 배치 (Game.Subway.cs·Game.Site.cs) 와 같아야 함
# 선로 [[x0, x1], …] (양 끝 칸 포함)
static func lanes(n: int) -> Array:
	var c := n / 2
	if n % 2 == 1:
		return [[c - 2, c - 1], [c + 1, c + 2]]
	return [[c - 1, c]] if n <= 12 else [[c - 2, c - 1], [c, c + 1]]


static func on_lane(n: int, x: int) -> bool:
	return lanes(n).any(func(l): return x >= l[0] and x <= l[1])


static func rim(n: int, x: int, y: int) -> int: # 바깥에서 몇 번째 줄 (0 = 맨 바깥)
	return mini(mini(x, y), mini(n - 1 - x, n - 1 - y))


# 지하철 칸 높이: 선로 0 · 승강장 1 · 바깥 줄 벽 3 (승강장 위로 2칸)
static func subway_h(n: int, x: int, y: int) -> int:
	return 0 if on_lane(n, x) else (3 if rim(n, x, y) == 0 else 1)


static func site_peak(_n: int) -> int:
	return 3


static func site_top_w(n: int) -> int: # 꼭대기 폭
	return 4 if n <= 14 else (7 if n % 2 == 1 else 6) # 서버 ConfigMaps.cs SITE_HILL


static func site_rim(step: int) -> int: # 거푸집 벽 높이. step = 지금까지 오르기 시작한 번수
	return maxi(2, step + 2)


static func site_h(n: int, x: int, y: int, step := 0) -> int:
	if rim(n, x, y) == 0:
		return site_rim(step)
	var c := (n - 1) / 2.0
	var r := maxf(absf(x - c), absf(y - c))
	return maxi(0, site_peak(n) - maxi(0, roundi(r - (site_top_w(n) - 1) / 2.0)))


# 소품 (14칸 이상). 옥상 소품과 같은 모양 {k, x, y, w, d, h}, 놓인 칸의 맵 지형 위에 섬
static func props(map: String, n: int, edge := 0) -> Array:
	if map == "roof":
		return roof_props(n).filter(func(p): return rim(n, p.x, p.y) >= edge and rim(n, p.x + p.w - 1, p.y + p.d - 1) >= edge)
	if n < 14:
		return []
	var out := [{"k": "bench", "x": 1, "y": n / 2 - 1, "w": 1, "d": 2, "h": 1}, {"k": "bench", "x": n - 2, "y": n / 2 - 1, "w": 1, "d": 2, "h": 1}, {"k": "vend", "x": n - 2, "y": 3, "w": 1, "d": 1, "h": 2}] if map == "subway" \
		else [{"k": "drum", "x": 1, "y": 4, "w": 1, "d": 1, "h": 1}, {"k": "drum", "x": n - 2, "y": n - 5, "w": 1, "d": 1, "h": 1}]
	return out.filter(func(p): return rim(n, p.x, p.y) >= edge and rim(n, p.x + p.w - 1, p.y + p.d - 1) >= edge)


# 옥상 소품: 실외기 둘, 16칸부터 계단실 + 디딤돌, 17칸부터 물탱크 + 디딤돌 (서버 Game.Roof.cs PropsFor)
static func roof_props(n: int) -> Array:
	var P: Array = ROOF_PLANS.get(n, ROOF_PLANS[12])
	var a: Array = P[0]
	var out := [{"k": "ac", "x": a[0], "y": a[1], "w": a[2], "d": a[3], "h": 1}, {"k": "ac", "x": n - a[0] - a[2], "y": n - a[1] - a[3], "w": a[2], "d": a[3], "h": 1}]
	if not P[1].is_empty():
		var s: Array = P[1]
		out.append_array([{"k": "stair", "x": s[0], "y": s[1], "w": 2, "d": 2, "h": 2}, {"k": "step", "x": s[0] - 1, "y": s[1], "w": 1, "d": 1, "h": 1}])
		if P[2]:
			out.append_array([{"k": "tank", "x": n - s[0] - 2, "y": n - s[1] - 2, "w": 2, "d": 2, "h": 2}, {"k": "step", "x": n - s[0], "y": n - s[1] - 1, "w": 1, "d": 1, "h": 1}])
	return out


# 옥상 난간 글자열: 가운데 구멍 + 군데군데 금·부서진 칸
static func roof_rails(n: int) -> String:
	var s := ""
	var gaps := RV.start_gaps(n, n)
	for i in RV.rail_count(n, n):
		s += "0" if gaps.has(RV.rail_xy(i, n, n)) or i % 23 == 9 else ("2" if i % 13 == 4 else "1")
	return s


static func ground(map: String, n: int, x: int, y: int, step := 0) -> int:
	if map == "roof":
		return 0
	return subway_h(n, x, y) if map == "subway" else site_h(n, x, y, step)


# 시작 자리 8곳 [x, y, yaw] (서버 spawnPointsFor). 지하철 짝수 판의 5·6번째는 선로 위라 양쪽 승강장으로
static func spawns(map: String, n: int) -> Array:
	var a := 2.5
	var b := n - 2.5
	var m := n / 2.0
	var out := [[a, a, PI / 4], [b, b, -PI * 0.75], [b, a, PI * 0.75], [a, b, -PI / 4], [m, a, PI / 2], [m, b, -PI / 2], [a, m, 0.0], [b, m, PI]]
	if map == "subway" and n % 2 == 0:
		out[4][0] = lanes(n)[0][0] - 1.5
		out[5][0] = lanes(n)[-1][1] + 2.5
	return out


static func men_of(n: int) -> int: # 그 판 크기의 인원
	for k in LP.COMIC_SIZES:
		if int(LP.COMIC_SIZES[k]) == n:
			return int(k)
	return 4


# ---- 스냅샷 하나 (서버가 보내는 모양 그대로). men 0 이면 그 크기의 인원. edge = 무너진 줄 수 (지하철만)
static func snap(map: String, n: int, at := "calm", men := 0, edge := 0) -> Dictionary:
	var h := int(C.GRID_H)
	var step: int = {"calm": 0, "warn": 1, "run": 2}[at] if map == "site" else 0
	var rails := ""
	if map == "roof":
		edge = maxi(edge, 1 if at == "run" else 0)
		rails = roof_rails(n) if edge == 0 else "0".repeat(RV.rail_count(n, n))
	var g := []
	g.resize(n * n * h)
	g.fill(0)
	var put := func(x: int, y: int, z: int, v: int): g[(z * n + y) * n + x] = v
	for y in n:
		for x in n:
			if rim(n, x, y) >= edge:
				for z in ground(map, n, x, y, step):
					put.call(x, y, z, Cells.TERRAIN)
	var ps := props(map, n, edge)
	for p in ps:
		for y in range(p.y, p.y + p.d):
			for x in range(p.x, p.x + p.w):
				for z in p.h:
					put.call(x, y, ground(map, n, x, y, step) + z, Cells.TERRAIN)
	for i in rails.length():
		if rails[i] != "0":
			var c := RV.rail_xy(i, n, n)
			for z in 2:
				put.call(c.x, c.y, z, Cells.TERRAIN)
	var q := n / 2
	if edge <= 3:
		for y in range(q - 2, q + 2): # 쌓인 I 블록
			var x := 2 if map == "roof" else 3 # 옥상은 실외기 옆
			put.call(x, y, ground(map, n, x, y, step), SHAPE_V.I)
	var cells := [[q, q, 7], [q + 1, q, 7], [q - 1, q, 7], [q, q - 1, 7]]
	var land := 0
	for c in cells:
		land = maxi(land, ground(map, n, c[0], c[1], step))
	var st := {"type": "state", "time": 20000.0, "phase": "playing", "hostId": 1, "canStart": false,
		"round": {"n": 1, "elapsed": 20000.0, "countdownLeft": 0, "winnerId": null, "winnerTeam": null, "winnerIds": [], "left": null, "deaths": [], "totals": {"rounds": 0, "crush": 0, "fall": 0, "lava": 0}},
		"players": [], "pieces": [_fall(cells, land)], "nextSpawnIn": 900.0, "lava": {"active": false, "z": -1}, "itemTimers": {"control": null, "power": null}, "itemsEnabled": false, "botLevel": "normal",
		"teamMode": false, "practice": null, "tutorial": null, "skyStairs": false, "comic": true, "match": {"n": 2, "stage": "play", "left": null, "goal": 5, "winner": null, "winnerTeam": null, "offers": []},
		"roof": {"edge": edge, "warn": 1200.0 if map == "roof" and at == "warn" else null, "rails": rails, "props": ps}}
	if map == "roof":
		pass
	elif map == "subway":
		var ls := lanes(n)
		st.sub = {"lanes": ls, "dir": [1, -1].slice(0, ls.size()), "in": {"calm": 8000.0, "warn": 1500.0, "run": null}[at], "on": 400.0 if at == "run" else null, "n": 1 if at == "calm" else 2, "v": LANE_V, "len": LANE_LEN}
	else:
		st.site = {"z": {"calm": -1.0, "warn": 1 - DIP, "run": 1.1}[at], "step": step, "in": {"calm": 9000.0, "warn": 1200.0, "run": null}[at], "rim": site_rim(step), "top": {"calm": 1, "warn": 2, "run": 2}[at] - DIP}
	var sp := spawns(map, n)
	for i in clampi(men if men > 0 else men_of(n), 1, sp.size()):
		var x: float = sp[i][0]
		var y: float = sp[i][1]
		if map == "subway" and at != "calm" and i == 1: # 선로에 남은 사람 (오는 전철 앞)
			x = lanes(n)[0][1] + 0.1
			y = n - 3.6
		elif map == "site" and at == "run" and i in [1, 2]: # 꼭대기와 그 옆 단에 오른 사람. 나머지는 바닥에서 잠김
			x = (n - 1) / 2.0 + 0.6 + (site_top_w(n) / 2.0 if i == 2 else 0.0)
			y = n / 2.0
		var z := float(ground(map, n, floori(x), floori(y), step))
		var o := {}
		if map == "site" and z < float(st.site.z):
			o.mud = 700.0
		st.players.append(_who(i, x, y, z, sp[i][2], o))
	st.merge({"teamWins": {"red": 0, "blue": 0}, "mode": "survival", "teamScores": {"red": 0, "blue": 0}, "map": {"choice": map, "id": map, "name": NAMES[map]}, "items": [], "projectiles": [], "shells": [], "notes": [], "bombs": [],
		"bblocks": [], "gridVersion": 2, "field": {"w": n, "d": n, "h": h}, "grid": g, "events": []})
	return st


static func _fall(cells: Array, land: int) -> Dictionary:
	return {"id": 1, "shape": "T", "cells": cells, "phase": "falling", "controller": null, "thrown": false, "ghostBy": null, "sky": false, "landZ": land, "fits": true, "shadow": cells.map(func(c): return [c[0], c[1]]), "shadowVisible": true, "eta": 1500.0, "timeLeft": 0}


# 첫 사람 = 나 (id 1), 나머지는 봇 (id −1 …)
static func _who(i: int, x: float, y: float, z: float, yaw: float, o := {}) -> Dictionary:
	var p := {"id": 1 if i == 0 else -i, "slot": i, "away": false, "color": i, "name": "나" if i == 0 else MEN[i][1], "nick": "", "spectator": false, "team": "red" if i % 2 == 0 else "blue", "isBot": i > 0,
		"x": x, "y": y, "z": z, "yaw": yaw, "pitch": 0, "alive": true, "stunned": false, "hasControl": false, "ammo": 0, "dashCd": 0, "airDashes": 1, "dummy": false, "ghostCd": null, "pushCd": 0, "jumpLeft": 0, "danger": null, "ghostLeft": 0, "speedLeft": 0,
		"emote": -1, "emoteLeft": 0, "held": null, "bombs": 0, "bricks": 0, "brickSide": false, "aim": null, "damage": [37, 124, 12, 61, 0, 88, 45, 9][i], "wins": 0, "controlling": false, "cause": null, "master": false, "zombie": false, "char": MEN[i][0], "skillCd": 0, "ult": 0,
		"iframeLeft": 0, "combo": 0, "empower": 0, "ultMax": 100, "slowLeft": 0, "vulnLeft": 0, "marks": [], "respawnIn": null, "shieldLeft": 0, "score": 0, "cards": [], "dashMax": 1500}
	p.merge(o, true)
	return p


static func fixture_path(map: String) -> String:
	return "res://tests/fixtures/map_%s.json" % map


# 예시 파일 글: 순간마다 한 줄
static func fixture_text(map: String) -> String:
	return "{\n%s\n}\n" % ",\n".join(MOMENTS.map(func(m): return "\"%s\": %s" % [m, JSON.stringify(snap(map, 14, m, 4), "", false)]))


# ---- 사진
func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	for i in a.size():
		if a[i].begins_with("--"):
			args[a[i].substr(2)] = a[i + 1] if i + 1 < a.size() and not a[i + 1].begins_with("--") else ""
	if args.has("write"):
		for m in MAPS:
			var f := FileAccess.open(fixture_path(m), FileAccess.WRITE)
			f.store_string(fixture_text(m))
			print("견본 스냅샷 %s: %d 바이트" % [fixture_path(m), f.get_length()])
		cam.free()
		quit(0)
		return
	if args.has("check"):
		what = ["check"]
		OS.add_logger(errors)
		_run()
		return
	var out := str(args.get("out", ""))
	low = args.has("low")
	what = ["map"]
	out_dir = out.get_base_dir()
	if DisplayServer.get_name() == "headless" or not NAMES.has(str(args.get("map", ""))) or out.get_extension() != "png" or DirAccess.make_dir_recursive_absolute(out_dir) != OK:
		print("맵 사진: 화면 (xvfb-run) 과 --map roof|subway|site --out <png> 가 필요합니다")
		quit(2)
		return
	OS.add_logger(errors)
	_run()


# 뷰가 없는 맵: 화면 없이 판을 끝까지 돌림 (world.gd 는 화면이 없으면 한 바퀴를 건너뛰므로 그것만 끔)
func _do_check() -> void:
	world.headless = false
	for m: String in MAPS:
		if world.map_views.has(m):
			world.map_views[m].queue_free()
			world.map_views.erase(m)
	var n := 14
	var roof := func() -> Dictionary: # 한 줄 무너진 옥상
		var st := snap("subway", n, "calm", 0, 1)
		st.erase("sub")
		st.map = {"choice": "roof", "id": "roof", "name": "옥상"}
		st.roof.rails = "0".repeat(4 * (n - 1))
		st.roof.props = []
		return st
	var bad := []
	var ok := func(cond: bool, msg: String): if not cond: bad.append(msg)
	var width := func() -> float: return (world.grid_view.floor_mesh.mesh as BoxMesh).size.x
	await _put(roof.call())
	ok.call(world.map_view == world.roof_view and world.roof_view.visible and world.rig.map_view == world.roof_view, "옥상이면 옥상 화면")
	ok.call(width.call() == n - 2, "한 줄 무너진 바닥 %s" % width.call())
	for m: String in MAPS:
		for at: String in MOMENTS:
			var st := snap(m, n, at)
			st.events = [{"type": "trainGo", "n": 1}, {"type": "mudRise", "step": 1, "z": 0.6, "ms": 1500}, {"type": "railBreak", "x": 0, "y": 2, "who": 1, "dx": -1, "dy": 0}]
			await _put(st)
			ok.call(world.map_view == null and world.rig.map_view == null and not world.roof_view.visible, "%s %s: 맵 화면을 다 끔" % [m, at])
			ok.call(world.grid_view.is_visible_in_tree() and world.grid_view.floor_mesh.is_visible_in_tree() and width.call() == n, "%s %s: 바닥판은 판 전체" % [m, at])
			ok.call(world.built_version == ver and world.grid_view.skip.is_empty(), "%s %s: 격자 칸을 다 그림" % [m, at])
			ok.call(world.bodies.is_visible_in_tree() and world.bodies.nodes.size() == st.players.size(), "%s %s: 사람 %d명" % [m, at, world.bodies.nodes.size()])
			ok.call(view.world_ready and not world.hazard_view.visible, "%s %s: 한 바퀴를 끝까지 감, 용암 화면은 안 켬" % [m, at])
	await _put(roof.call())
	ok.call(world.map_view == world.roof_view and world.roof_view.is_visible_in_tree() and width.call() == n - 2, "옥상으로 돌아옴")
	for b in bad:
		errors.lines.append("맵 화면 확인: " + b)
	print("맵 화면 확인: %s" % ("통과" if errors.lines.is_empty() else "실패"))


# 스냅샷을 판에 넣고 입장이 끝날 때까지 (첫 장면) 또는 몇 프레임 기다림
func _put(st: Dictionary) -> void:
	ver += 1
	time += 1000.0
	st.gridVersion = ver
	st.time = time
	st.recvAt = float(Time.get_ticks_msec())
	view.world_ready = false
	store.my_id = 1
	store._on_state(st)
	for i in 600:
		cam.make_current()
		await process_frame
		if i > 5 and view.world_ready and world._entered:
			return


func _do_map() -> void:
	var map := str(args.map)
	var at := str(args.get("at", "run"))
	var name := str(args.out).get_file().get_basename()
	var file := {}
	if str(args.get("fixture", "")) != "":
		var path := str(args.fixture)
		file = JSON.parse_string(FileAccess.get_file_as_string(path if path.is_absolute_path() else "res://" + path))
	var sizes := Array(str(args.get("size", "14")).split(",", false)).map(func(s): return int(s)) if file.is_empty() else [14]
	var from := str(args.get("from", "top"))
	if args.has("crack"):
		await _do_crack(map, sizes[0], name)
		return
	var wait := FIRST
	var views := ["top", "eye", "third"] if from == "all" else Array(from.split(",", false))
	for size: int in sizes:
		for m: String in (MOMENTS if at == "all" else [at]):
			var st: Dictionary = file[m].duplicate(true) if not file.is_empty() else snap(map, size, m, int(args.get("men", "0")))
			var n := float(st.field.w)
			var me: Dictionary = st.players[0]
			if "third" in views: # 앞사람 (나) 을 판 앞쪽 가운데로
				me.merge({"x": n * 0.5 - 1.4 if map != "subway" else float(lanes(size)[0][0]) - 1.5, "y": 6.0, "yaw": PI / 2 - 0.12}, true)
				me.z = float(ground(map, size, floori(me.x), 6, int(st.site.step) if st.has("site") else 0))
			await _put(st)
			for i in wait + WARM:
				cam.make_current()
				await process_frame
			wait = 0
			for f: String in views:
				match f:
					"eye":
						_aim(Vector3(n * 0.5 - 1.2, 1.4, 3.4), Vector3(n * 0.5 + 0.2, n * 0.7, 1.0), 68.0)
					"third":
						_third(me)
					"over":
						_over(map, n)
					_:
						_aim(Vector3(n * 0.5, -n * 0.42, n * 1.02), Vector3(n * 0.5, n * 0.46, 0), 55.0)
				await _shot(name + ("-%d" % size if sizes.size() > 1 else "") + ("-" + m if at == "all" else "") + ("-" + f if views.size() > 1 else "") + ".png")
				print("맵 사진 %s %d칸 %s %s: 맵 화면 %s · %s" % [map, int(n), m, f, "있음" if world.map_view != null else "없음 (바닥·블록만)", _info()])


# 3인칭 카메라 자리 (막힘·따라감 없이 TP 식 그대로)
func _third(p: Dictionary) -> void:
	var T: Dictionary = Cam.TP
	var f := Vector3(cos(p.yaw), sin(p.yaw), 0)
	var pivot := Vector3(p.x, p.y, p.z + float(T.up)) + Vector3(f.y, -f.x, 0) * float(T.side)
	var from := pivot - f * float(T.dist) * cos(float(T.tilt)) + Vector3(0, 0, float(T.dist) * sin(float(T.tilt)))
	_aim(from, from + f * cos(float(T.look)) - Vector3(0, 0, sin(float(T.look))), 75.0 * float(T.fov_k))


# 전체 보기: 판 가운데를 판 크기만큼 멀리서 (큰 판이면 지하철 천장 위까지 올라감)
func _over(map: String, n: float) -> void:
	var at := Vector3(n / 2.0, n / 2.0, C.SPECTATE_LOOK_UP + (1.0 if map == "site" else 0.0))
	var e := Cam.orbit_eye({"x": at.x, "y": at.y, "z": at.z}, WC.OVER_POSE[0], WC.OVER_POSE[1], C.SPECTATE_OVERVIEW_DIST * Cam.overview_scale(n, C.GRID_W))
	_aim(Vector3(e.x, e.y, e.z), at, float(C.FOV_DEFAULT))


# 쌓인 조각들 가운데 둘에 금이 가서 부서짐: 내가 하나 위에 서 있고, 옆에 멀쩡한 조각들과 떨어질 자리 그림자가 같이 보임
func _do_crack(map: String, n: int, name: String) -> void:
	var st := snap(map, n, "calm", 3)
	var q := n / 2
	var z := int(ground(map, n, q - 2, 6))
	var pile := {"T": [[q - 3, 7], [q - 2, 7], [q - 1, 7], [q - 2, 8]], "J": [[q + 2, 9], [q + 2, 8], [q + 2, 7], [q + 1, 7]], "S": [[q + 4, 8], [q + 5, 8], [q + 5, 9], [q + 6, 9]], "O": [[q - 5, 9], [q - 4, 9], [q - 5, 10], [q - 4, 10]]}
	st.grid = st.grid.map(func(v): return 0 if v == SHAPE_V.I else v) # 평소 견본의 I 는 치움
	var zs := {} # 조각마다 가장 높은 바닥에 얹힘 (지하철 승강장·선로)
	for s in pile:
		zs[s] = pile[s].map(func(c): return ground(map, n, c[0], c[1])).max()
		for c in pile[s]:
			st.grid[(int(zs[s]) * n + c[1]) * n + c[0]] = SHAPE_V[s]
	st.pieces = [_fall([[q, 11, z + 5], [q + 1, 11, z + 5], [q - 1, 11, z + 5], [q, 10, z + 5]], z)]
	st.pieces[0].eta = 900.0
	st.players[0].merge({"x": q - 1.5, "y": 7.5, "z": zs.T + 1.0, "yaw": PI / 2 - 0.2}, true)
	st.players[1].merge({"x": q + 1.6, "y": 10.6, "z": float(ground(map, n, q + 1, 10)), "yaw": -2.2}, true)
	st.players[2].merge({"x": q - 4.0, "y": 8.0, "z": float(ground(map, n, q - 4, 8)), "yaw": 0.2}, true)
	var at3 := func(s: String) -> Array: return pile[s].map(func(c): return [c[0], c[1], int(zs[s])])
	await _put(st.duplicate(true))
	for i in FIRST + WARM:
		cam.make_current()
		await process_frame
	var clock := float(CRACK_AT[0])
	var said := 0
	for k in CRACK_AT.size():
		while clock < float(CRACK_AT[k]) or (k == 0 and said == 0):
			if said == 0 or (said == 1 and clock >= 1200.0 - 1000.0 / 30.0):
				var s2: Dictionary = st.duplicate(true)
				s2.events = [{"type": "pieceCrack", "id": 7, "cells": at3.call("T"), "ms": 1200.0}, {"type": "pieceCrack", "id": 8, "cells": at3.call("J"), "ms": 1200.0}] if said == 0 else [{"type": "pieceBreak", "id": 7, "cells": at3.call("T")}, {"type": "pieceBreak", "id": 8, "cells": at3.call("J")}]
				if said == 0:
					_third(st.players[0])
					await _shot("%s-crack-0.png" % name)
					clock = 0.0
				else:
					for c in at3.call("T") + at3.call("J"):
						st.grid[(c[2] * n + c[1]) * n + c[0]] = 0
					s2.grid = st.grid.duplicate()
					st.players[0].z = float(z)
				said += 1
				ver += 1
				time += 1.0
				s2.gridVersion = ver
				s2.time = time
				s2.recvAt = float(Time.get_ticks_msec())
				store._on_state(s2)
				if k == 0:
					break
			cam.make_current()
			await process_frame
			clock += 1000.0 / 30.0
		if k == 0:
			continue
		_third(st.players[0])
		await _shot("%s-crack-%d.png" % [name, k], 1)
		clock += 1000.0 / 30.0
		print("부서짐 사진 %d: %d ms · %s" % [k, int(clock), _info()])
