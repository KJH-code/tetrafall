# 넓은 판 (Y3): 부서지는 블록 (world/pile_view.gd — 금 번짐·떨림·바램·부서짐, 소리·글자는 아껴서) 과 판 크기 표·견본 배치가 서버와 같은지. 화면 확인은 tools/map_shot.gd --crack
extends RefCounted

const Co := preload("res://core/coords.gd")
const FXC := preload("res://fx/fx_config.gd")
const PR := preload("res://core/print_config.gd")
const GridView := preload("res://world/grid_view.gd")
const PileView := preload("res://world/pile_view.gd")
const Cells := preload("res://world/cells.gd")
const CardFx := preload("res://fx/card_fx.gd")
const LP := preload("res://world/lobby_preview.gd")
const G3 := preload("res://shaders/g3.gd")
const MapShot := preload("res://tools/map_shot.gd")

const DIM := Vector3i(12, 12, 6)
const T := [[4, 4, 0], [5, 4, 0], [6, 4, 0], [5, 5, 0]]
const PLAY := {"phase": "playing"}

var errors: Array = []


func check(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


# 부서짐 그림을 받아 적는 가짜 fx.gd
class FakeFx extends Node:
	var cards := FakeCards.new()
	var effects := {"lv": {"mult": 1.0}}


class FakeCards:
	var cracks := []
	var breaks := []

	func piece_crack(cells: Array, cols: Array) -> void:
		cracks.append([cells, cols])

	func piece_break(cells: Array, cols: Array, say: bool, mine: bool) -> void:
		breaks.append({"cells": cells, "cols": cols, "say": say, "mine": mine})


class FakeBlocks:
	var n := 0

	func spawn_shards(_p: Vector3, _d, k: int, _c: Array, _s: float) -> void:
		n += k


func _i(c: Array) -> int:
	return (c[2] * DIM.y + c[1]) * DIM.x + c[0]


func _grid(cells: Array, v := 12) -> PackedByteArray:
	var g := PackedByteArray()
	g.resize(DIM.x * DIM.y * DIM.z)
	for c in cells:
		g[_i(c)] = v
	return g


func _open(cells: Array) -> Node3D:
	var gv := GridView.new()
	gv._ready()
	gv.pile._ready()
	gv.set_piece_look(G3.print_piece_mesh(), G3.print_piece_material({"ink": PR.INK_PX.stack}), G3.PIECE_COLORS)
	gv.pile.fx_node = FakeFx.new()
	gv.pile.bblocks = FakeBlocks.new()
	gv.rebuild(_grid(cells), DIM.x, DIM.y, DIM.z)
	return gv


func _shut(gv: Node3D) -> void:
	gv.pile.fx_node.free()
	gv.free()


# 금 그림: 네 줄기가 네 변 가운데까지 (돌려 놓아도 이웃 칸·면과 이어짐), 칸 밖으로 안 나감, 가벼움
func test_crack_reaches_the_edges() -> void:
	var ends := {}
	for a in FXC.PILE.main:
		check(a[0] == FXC.PILE.main[0][0] and a.size() == FXC.PILE.main_w.size(), "줄기는 한 점에서")
		ends[a[-1]] = true
	for q in [Vector2(0, 0.5), Vector2(0, -0.5), Vector2(0.5, 0), Vector2(-0.5, 0)]:
		check(ends.has(q), "변 가운데 %s 까지" % q)
	for a in FXC.PILE.twig:
		check(a.size() == FXC.PILE.twig_w.size(), "잔가지 점 수")
	var m := PileView.crack_mesh()
	var bb := m.get_aabb()
	check(bb.size.x < 1.06 and bb.size.z < 1.06 and bb.size.y < 0.02, "칸 크기의 납작한 그림 %s" % bb)
	check(m.surface_get_array_index_len(0) / 3 < 100, "삼각형 %d" % (m.surface_get_array_index_len(0) / 3))
	var s := 0.0
	for u in [0.0, 0.1, 0.3, 0.5, 1.0]:
		check(PileView.grow(u) >= s, "금은 번지기만 함")
		s = PileView.grow(u)
	check(PileView.grow(0.0) > 0.4 and s == 1.0, "금이 가자마자 보이고 끝에는 칸을 다 가름")


# 드러난 면에만: 옆 칸·위에 얹힌 것과 맞닿은 면, 밑면은 뺌. 이미 없는 칸도 뺌
func test_faces() -> void:
	var cells := T.map(func(c): return Vector3i(c[0], c[1], c[2]))
	var all := PileView.faces_of(cells, _grid(T), DIM)
	check(all.size() == 4 * 5 - 6, "T 조각: 4칸 × 5면 − 맞닿은 6면 (%d)" % all.size())
	var on := PileView.faces_of(cells, _grid(T + [[4, 4, 1]]), DIM)
	check(on.size() == all.size() - 1, "위에 얹힌 칸 밑은 안 그림")
	check(PileView.faces_of(cells, _grid(T.slice(1)), DIM).all(func(f): return f[0] != 0), "뽑혀 간 칸은 안 그림")
	for q in 5:
		var n := Co.gpos(Vector3(PileView.DIRS[q]))
		for turn in 4:
			var xf := PileView.face_xf(q, turn, 1.0, 0.5)
			check(xf.origin.is_equal_approx(n * 0.5) and (xf.basis * Vector3.UP).is_equal_approx(n) and xf.basis.determinant() > 0.9, "면 %d 돌림 %d: 바깥을 봄, 안 뒤집힘" % [q, turn])


# 금이 감 → 그 칸만 조금씩 떨리고 바램 → 부서지면 판자·그림이 한 번
func test_crack_then_break() -> void:
	var gv := _open(T + [[9, 9, 0]])
	var p = gv.pile
	p.step(PLAY, 0.016)
	check(not p.marks.visible and p.list.is_empty(), "평소엔 아무것도 안 그림")
	p.on_event({"type": "pieceCrack", "id": 7, "cells": T, "ms": 1200})
	p.step(PLAY, 0.016)
	check(p.marks.visible and p.marks.multimesh.instance_count == 14, "드러난 면마다 금 하나 (%d)" % p.marks.multimesh.instance_count)
	check(p.fx_node.cards.cracks.size() == 1, "부스러기 한 번")
	var s: Dictionary = gv.slots({_i(T[0]): true, _i([9, 9, 0]): true, _i([1, 1, 0]): true})
	check(s.size() == 2 and s[_i(T[0])][0] == gv.piece_mmi.multimesh and s[_i(T[0])][2] == p.list[7].cols[0], "흔들 칸을 찾음 (빈 칸은 없음)")
	var seen := {}
	var most := 0.0
	for k in 60:
		p.step(PLAY, 1.1 / 60.0)
		var xf: Transform3D = p.list[7].xf[3]
		seen[xf.origin] = true
		most = maxf(most, xf.origin.distance_to(Co.gxyz(5.5, 5.5, 0.5)))
	check(seen.size() > 10 and most > 0.01 and most < 0.2, "살짝 떨림: 자리 %d가지, 가장 멀리 %.3f칸" % [seen.size(), most])
	p.on_event({"type": "pieceBreak", "id": 7, "cells": T})
	var b: Dictionary = p.fx_node.cards.breaks[0]
	check(p.list.is_empty() and p.fx_node.cards.breaks.size() == 1 and b.cells.size() == 4 and b.cols[0].is_equal_approx(gv.shape_color(12, gv.piece_colors)), "제 색으로 부서짐")
	check(p.bblocks.n == 4 * int(FXC.PILE.shards), "칸마다 판자 조각 %d" % p.bblocks.n)
	gv.rebuild(_grid([[9, 9, 0]]), DIM.x, DIM.y, DIM.z)
	p.step(PLAY, 0.016)
	check(not p.marks.visible, "금이 사라짐")
	# 일부만 남았으면 남은 칸만, 금을 못 본 조각 (막 들어옴) 도 부서짐
	p.on_event({"type": "pieceBreak", "id": 9, "cells": [[9, 9, 0]]})
	check(p.fx_node.cards.breaks[-1].cells == [Vector3i(9, 9, 0)], "금 없이 온 부서짐")
	_shut(gv)


# 금만 지움 (빈 cells) · 같은 번호로 다시 · 판이 끝남 · 말이 안 옴 · 판 크기가 바뀜
func test_crack_goes_away() -> void:
	var gv := _open(T)
	var p = gv.pile
	var crack := {"type": "pieceCrack", "id": 7, "cells": T, "ms": 1200}
	p.on_event(crack)
	p.step(PLAY, 0.5)
	p.on_event({"type": "pieceBreak", "id": 7, "cells": []})
	p.step(PLAY, 0.016)
	check(p.list.is_empty() and not p.marks.visible and p.fx_node.cards.breaks.is_empty() and p.bblocks.n == 0, "빈 부서짐은 금만 지움")
	p.on_event({"type": "pieceBreak", "id": 7, "cells": []})
	p.on_event(crack)
	p.step(PLAY, 0.5)
	p.on_event(crack)
	p.step(PLAY, 0.016)
	check(p.list.size() == 1 and p.clock - p.list[7].t0 < 100.0, "같은 번호로 다시 오면 처음부터")
	p.step({"phase": "over"}, 0.016)
	check(p.list.is_empty() and not p.marks.visible, "판이 끝나면 스스로 지움")
	p.on_event(crack)
	p.step(PLAY, 1.3)
	check(p.list.size() == 1, "조금 늦는 것은 기다림")
	p.step(PLAY, 1.0)
	check(p.list.is_empty(), "부서졌다는 말이 안 오면 지움")
	p.on_event(crack)
	var g := PackedByteArray()
	g.resize(14 * 14 * 6)
	gv.rebuild(g, 14, 14, 6)
	check(p.list.is_empty(), "판 크기가 바뀌면 지움")
	_shut(gv)


# 알아보기: 금이 가자마자 색이 바래고, 번쩍임은 1초에 세 번을 안 넘고 (눈부심), 떨어질 자리·전철의 빨강을 안 씀
func test_reads_as_breaking() -> void:
	check(PileView.pale(0.0, 1200.0) >= 0.2, "금이 가자마자 바램")
	check(float(FXC.PILE.blink[1]) >= 1000.0 / 3.0, "번쩍임 1초에 세 번까지")
	var on := 0
	var was := false
	for ms in 1200:
		var now: bool = PileView.pale(ms / 1200.0, 1200.0) > float(FXC.PILE.pale)
		on += int(now and not was)
		was = now
	check(on == 2, "부서지기 전에 두 번 번쩍 (%d)" % on)
	check(PileView.on_top({"alive": true, "x": 5.5, "y": 4.5, "z": 1.0}, [Vector3i(5, 4, 0)]), "위에 섬")
	for q in [{"alive": true, "x": 5.5, "y": 4.5, "z": 0.0}, {"alive": true, "x": 7.0, "y": 4.5, "z": 1.0}, {"alive": false, "x": 5.5, "y": 4.5, "z": 1.0}, {}]:
		check(not PileView.on_top(q, [Vector3i(5, 4, 0)]), "안 섬 %s" % q)


# 글자는 내가 밟고 있던 것, 아니면 가까운 데서 아주 드물게. 소리는 가까운 것만
func test_words_and_sound_are_sparse() -> void:
	var keep := [Store.state, Store._players_by_id, Store.my_id]
	var me := {"id": 1, "x": 5.5, "y": 4.5, "z": 1.0, "alive": true, "char": "ninja", "cards": []}
	Store.state = {"phase": "playing", "comic": true, "players": [me]}
	Store._players_by_id = {1: me}
	Store.my_id = 1
	var gv := _open(T)
	var p = gv.pile
	var brk := {"type": "pieceBreak", "id": 7, "cells": T}
	p.on_event(brk)
	check(p.fx_node.cards.breaks[0].say and p.fx_node.cards.breaks[0].mine, "내가 밟고 있었으면 늘")
	me.x = 8.0
	p.on_event(brk)
	check(not p.fx_node.cards.breaks[1].say, "바로 또는 안 띄움")
	p.step(PLAY, float(FXC.PILE.word_gap) / 1000.0 + 0.1)
	p.on_event(brk)
	check(p.fx_node.cards.breaks[2].say and not p.fx_node.cards.breaks[2].mine, "한참 만이면 가까운 것 하나")
	p.step(PLAY, float(FXC.PILE.word_gap) / 1000.0 + 0.1)
	me.x = 30.0
	p.on_event(brk)
	check(not p.fx_node.cards.breaks[3].say, "멀면 안 띄움")
	_shut(gv)
	check(FXC.WORDS.piece == "빠직!", "글자")
	var au = load("res://audio/audio.gd").new()
	au.sfx = load("res://audio/sfx.gd").new()
	au.table = preload("res://audio/sfx.gd").comic_table()
	au.sfx.comic = au.table
	for e in [{"type": "pieceCrack", "id": 7, "cells": T, "ms": 1200}, brk]:
		var key: String = au.table.events[e.type]
		check(au.table.sfx.has(key) and float(au.table.pile.vol[e.type]) < 0.7, "%s: 있는 소리로 작게" % e.type)
		me.x = 5.5
		au.sfx.recent.clear()
		au._on_event(e)
		check(au.sfx.recent == [key], "%s 가까우면 들림 %s" % [e.type, au.sfx.recent])
		me.x = 5.5 + float(au.table.pile.near) + 2.0
		au.sfx.recent.clear()
		au._on_event(e)
		au._on_event(e.merged({"cells": []}, true))
		check(au.sfx.recent.is_empty(), "%s 멀거나 빈 것은 조용 %s" % [e.type, au.sfx.recent])
	au.sfx.free()
	au.free()
	Store.state = keep[0]
	Store._players_by_id = keep[1]
	Store.my_id = keep[2]


func _server(name: String) -> String:
	return FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../server/src/Tetrafall.Core/" + name))


# 판 크기 표와 견본 배치 (tools/map_shot.gd) 가 서버와 같음
func test_sizes_and_layouts_match_server() -> void:
	var cfg := _server("ConfigMaps.cs")
	var at := cfg.find("COMIC_FIELD_SIZES")
	check(at >= 0, "서버 크기 표")
	var line := cfg.substr(at, cfg.find("}", at) - at)
	var re := RegEx.create_from_string("\\[\"?(\\d+)\"?\\]\\s*=\\s*(\\d+)")
	var got := {}
	for m in re.search_all(line):
		got[m.get_string(1)] = int(m.get_string(2))
	check(got == LP.COMIC_SIZES, "판 크기 %s" % got)
	check(LP.field_size_for(4, true) == 16 and LP.field_size_for(8, true) == 20 and LP.field_size_for(1, true) == 12, "인원 → 크기")
	var st := {"comic": true, "players": [{}, {}, {}, {}, {"spectator": true}]}
	check(LP.lobby_field_size(st) == 16 and LP.lobby_field_size(st.merged({"comic": false}, true)) == 14, "대기실: 만화 판은 새 표, 예전 판은 그대로")
	var roof := _server("ConfigRoof.cs")
	var plan := RegEx.create_from_string("\\[\"(\\d+)\"\\] = new\\(new\\[\\] \\{ ([\\d, ]+) \\}(?:, new\\[\\] \\{ ([\\d, ]+) \\})?(, true)?\\)")
	var n := 0
	for m in plan.search_all(roof):
		var size := int(m.get_string(1))
		var ints := func(s: String) -> Array: return Array(s.split(", ", false)).map(func(x): return int(x))
		check(MapShot.ROOF_PLANS.get(size) == [ints.call(m.get_string(2)), ints.call(m.get_string(3)), m.get_string(4) != ""], "옥상 %d칸 소품" % size)
		n += 1
	check(n == MapShot.ROOF_PLANS.size(), "옥상 표 %d줄" % n)
	var hill := RegEx.create_from_string("\\[\"(\\d+)\"\\] = new\\[\\] \\{ (\\d+), (\\d+) \\}")
	var maps := _server("ConfigMaps.cs")
	var k := maps.find("SITE_HILL")
	for m in hill.search_all(maps.substr(k, maps.find("\n", k) - k)):
		check(MapShot.site_top_w(int(m.get_string(1))) == int(m.get_string(2)) and MapShot.site_peak(0) == int(m.get_string(3)), "공사장 %s칸 꼭대기" % m.get_string(1))


# 옥상 견본: 소품이 가운데·난간과 안 겹치고, 난간 칸이 격자에 있음
func test_roof_example() -> void:
	for n: int in LP.COMIC_SIZES.values():
		var st := MapShot.snap("roof", n, "calm")
		var RV := preload("res://world/roof_view.gd")
		var f := Vector3i(n, n, int(st.field.h))
		var cells := RV.cells_of(st.roof, f)
		check(cells.keys().all(func(i): return st.grid[i] == Cells.TERRAIN), "%d칸: 난간·소품 칸이 격자에" % n)
		for q in st.roof.props:
			check(q.x >= 1 and q.y >= 1 and q.x + q.w <= n - 1 and q.y + q.d <= n - 1, "%d칸 %s 난간 안쪽" % [n, q.k])
		var run := MapShot.snap("roof", n, "run")
		check(run.roof.edge == 1 and not ("1" in run.roof.rails), "%d칸: 한 줄 무너진 뒤" % n)
