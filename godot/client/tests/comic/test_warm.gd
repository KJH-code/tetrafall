# R2: 판 전에 재질을 미리 그려 두기 (world/warm_comic.gd) 와 대기실 → 판 넘어가기 (title.gd hold · ui/wipe.gd)
extends RefCounted

const WC := preload("res://world/warm_comic.gd")
const World := preload("res://world/world.gd")
const Title := preload("res://title/title.gd")
const Wipe := preload("res://ui/wipe.gd")
const PSched := preload("res://world/prewarm_sched.gd")
const MF := preload("res://core/mat_first.gd")
const G3 := preload("res://shaders/g3.gd")

var errors: Array = []


func check(ok: bool, what: String) -> void:
	if not ok:
		errors.append(what)


# 고치기 전 --mat-first 로 봇 3명 매치에서 '판에서 처음' 나온 모양들 (번호 = 코드로 만든 셰이더 글 지문이라 앞부분만)
const SEEN_IN_GAME := [
	"canvas|S:inline", "skin|S:inline", "label3d", "mesh|B:sh0,tr1,bl0,cu2,dt1,bb1,vc1,tx0,em0,fog1,dd0", "multi+col+cd|S:comic.gdshader",
	"skin|B:sh0,tr1,bl0,cu2,dt0,bb0,vc0,tx0,em0,fog1,dd0", "skin|S:ghost_depth.gdshader>S:toon_alpha.gdshader", "multi+col|B:sh0,tr0,bl0,cu0,dt0,bb0,vc1,tx0,em0,fog0,dd0",
	"multi+col|B:sh0,tr1,bl0,cu0,dt0,bb0,vc1,tx0,em0,fog0,dd0", "multi+col+cd|S:print_land.gdshader", "mesh|B:sh0,tr1,bl0,cu0,dt0,bb0,vc0,tx0,em0,fog0,dd0",
	"mesh|B:sh0,tr1,bl0,cu0,dt1,bb0,vc0,tx0,em0,fog0,dd0", "mesh|B:sh0,tr0,bl0,cu2,dt0,bb0,vc0,tx0,em0,fog0,dd0", "mesh|B:sh0,tr1,bl0,cu2,dt0,bb0,vc0,tx0,em0,fog1,dd0",
	"mesh|S:inline", "mesh|B:sh0,tr1,bl0,cu2,dt1,bb1,vc0,tx0,em0,fog0,dd0", "multi+col|S:piece_alpha.gdshader",
	"multi|B:sh0,tr1,bl0,cu2,dt0,bb0,vc0,tx0,em0,fog1,dd0", # 둘째 조각: 지하철·공사장 8명 판 (블록 출렁)
]


# 판에 붙는 노드들 (world.gd _ready 와 같은 묶음)
func _parts() -> Node3D:
	var root := Node3D.new()
	var pv = preload("res://world/pieces_view.gd").new()
	root.add_child(pv)
	root.add_child(preload("res://world/ghost_aim.gd").new())
	root.add_child(preload("res://world/bblocks.gd").new())
	root.add_child(preload("res://world/hazard_view.gd").new())
	root.add_child(preload("res://world/sky_aids.gd").new())
	root.add_child(preload("res://fx/effects.gd").new())
	root.add_child(preload("res://fx/comic_text.gd").new())
	for n in root.get_children():
		if n.has_method("_ready") and n is Node3D:
			n._ready()
	return root


func test_warm_list_covers_what_a_match_draws_first() -> void:
	var root := _parts()
	var list := WC.entries(root, G3)
	var keys := list.map(func(e): return str(e.key))
	for want in SEEN_IN_GAME:
		check(keys.any(func(k): return k.begins_with(want)), "미리 그릴 목록에 %s" % want)
	var seen := {}
	for k in keys:
		check(not seen.has(k), "같은 모양은 한 번만: %s" % k)
		seen[k] = true
	for old in ["bblock", "hazard", "terrain", "halo", "vignette", "flat.gdshader"]:
		check(not keys.any(func(k): return old in k), "만화 판이 안 쓰는 %s 는 안 데움" % old)
	check(list.size() < 40, "목록 길이 %d" % list.size())
	var host := Node.new() # 하나씩 그림: 재질·노드 종류가 목록 그대로
	for e in list:
		var n := WC.spawn(host, e, null, G3)
		var got := []
		for q in [n] + n.find_children("*", "", true, false):
			got.append_array(MF.keys_of(q))
		check(got.any(func(k): return str(e.key).begins_with(k)), "%s 를 그림 (%s)" % [e.key, got])
	host.free()
	root.free()


# 판이 숨어 있어도 그려지는 자리: 숨김을 물려주는 Node3D 사슬이 끊겨 있음
func test_warm_spot_is_not_under_the_hidden_world() -> void:
	var w := World.new()
	w.visible = false
	var spot := w.warm_spot()
	check(not (spot.get_parent() is Node3D) and w.is_ancestor_of(spot), "맨 Node 로 끊긴 자리")
	check(w.warm_spot() == spot, "자리는 하나")
	check(typeof(w._warm_comic_step()) == TYPE_INT and w._warm_comic_step() == PSched.WAIT, "카메라가 없으면 기다림 (끝난 것으로 안 침)")
	check(typeof(w._warm_scan_step()) == TYPE_INT and w._warm_scan_step() == PSched.WAIT, "예전 목록도 기다림이 살아 있음")
	check(World.comic_room({}) and World.comic_room({"comic": true}) and not World.comic_room({"phase": "lobby"}), "만화 판 방 알아보기")
	w.sun.free()
	w.free()


# 대기실에서 못 다 데운 재질: 내가 뛰는 동안만 쉬고 나머지 시간에 마저
func test_leftover_warm_runs_only_when_i_am_not_fighting() -> void:
	check(not World.warm_in_game("playing", false, {"alive": true}), "뛰는 중엔 안 함")
	check(World.warm_in_game("playing", true, {"alive": true}), "화면 전환이 덮는 동안")
	check(World.warm_in_game("countdown", false, {"alive": true}) and World.warm_in_game("over", false, {"alive": true}), "카운트다운·판 사이")
	check(World.warm_in_game("playing", false, {"alive": false}) and World.warm_in_game("playing", false, {}), "관전 중·매치 중에 들어옴")


# 대기실 → 판: 판이 다 지어지고 화면이 다 덮일 때까지 무대를 붙듦
func test_stage_is_held_until_the_game_is_ready() -> void:
	var t := Title.new()
	t.screen = "lobby"
	t.stage = Node3D.new()
	View.world_ready = true # 지난 판에서 남은 값
	View.covering = false
	check(t.hold("", 16.0) and View.opening and not View.world_ready, "붙들기 시작: 판을 깨우고 지난 값은 지움")
	check(t.hold("", 16.0), "판이 아직이면 붙듦")
	View.world_ready = true
	View.covering = true
	check(t.hold("", 16.0), "전환이 아직 덮는 중이면 붙듦")
	View.covering = false
	check(not t.hold("", 16.0) and not View.opening, "다 됐으면 놓음")
	t.hold("", 16.0)
	View.world_ready = true
	View.warming = true
	check(t.hold("", 16.0), "재질을 덜 데웠으면 조금 더 붙듦")
	check(not t.hold("", Title.WARM_HOLD_MS), "그래도 카운트다운을 오래 가리지는 않음")
	View.warming = false
	View.world_ready = false
	t.hold("", 16.0)
	check(not t.hold("", Title.HOLD_MAX_MS) and not View.opening, "너무 오래 걸리면 놓음")
	t.hold("", 16.0)
	check(not t.hold("menu", 16.0) and not View.opening, "그 사이 방을 나가면 그만둠")
	check(not t.hold("lobby", 16.0), "대기실이면 안 붙듦")
	t.stage.free()
	t.free()


func test_wipe_waits_covered_while_the_game_builds() -> void:
	var w := Wipe.new()
	var hit := [0]
	w.covered.connect(func(): hit[0] += 1)
	w.play("big", false)
	check(View.covering, "덮는 중")
	w.t0 -= w.plan.coverMs + 1.0
	View.opening = true
	w._process(0.016)
	check(not View.covering and hit[0] == 1, "다 덮음 → 뒤 화면을 바꿈")
	w.t0 -= 5000.0
	w._process(0.016)
	check(w.busy() and absf(w._t() - w.plan.coverMs) < 50.0, "판이 지어지는 동안 덮은 채 (%.0f)" % w._t())
	View.opening = false
	w.t0 -= 5000.0
	w._process(0.016)
	check(not w.busy() and hit[0] == 1, "다 지어지면 빠짐")
	w.play("big", false) # 느린 화면: 엔진이 준 dt 는 50ms 로 잘려 있음 → 기다리는 상한은 실제 시계로
	View.opening = true
	w.t0 -= w.plan.coverMs + 1.0
	w._process(0.05)
	w.last_ms -= int(Wipe.P.WIPE_WAIT_MS) + 1
	w._process(0.05)
	w.t0 -= 5000.0
	w._process(0.05)
	check(not w.busy(), "오래 걸리면 실제 시간 상한에서 걷힘 (기다린 %.0f)" % w.waited)
	View.opening = false
	w.free()
