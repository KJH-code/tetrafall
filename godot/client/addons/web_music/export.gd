# 웹 내보내기만: 곡 녹음본을 pck 에서 빼고 (첫 받기 ~4MB 줄임) 내보내는 폴더의 music/ 에 원본 ogg 를 복사. PC 판은 그대로
# W53: 효과음 녹음본 (audio/baked/*.wav 전부) 도 첫 pck 에서 빼고 내보내는 폴더에 묶음 파일 (PCKPacker): 공통 sfx.pck + 테마마다 sfx_t_<테마>.pck (타이틀·앰비언트 핑).
# E1 (2026-12-24): 만화판 소리 (audio/comic) 도 같은 sfx.pck 로 (첫 화면에서 나는 셋 KEEP 만 남김), 옛 위험 지속음 (hazard.*.ogg) 도. 옛 외부 모델 스크립트는 웹에서만 빈 껍데기 (EXT_STUB) 로 바꿈
# 화면 (audio/sfx_pack.gd) 이 첫 화면 뒤 받아 ProjectSettings.load_resource_pack 으로 붙임 (웹 첫 받기 br ~3.6MB 줄임). PC·옛 웹 빌드는 pck 안 그대로
@tool
extends EditorExportPlugin

const SRC := "res://audio/baked/"
const COMIC := "res://audio/comic/"
const KEEP := ["paper_0.wav", "card_flip_0.wav", "stamp_0.wav"] # 첫 pck 에 남는 만화판 소리 (audio/sfx_pack.gd KEEP 과 같음 — 테스트가 봄)
const DIR := "music"
const EXT_PATH := "res://chars/external.gd"
const EXT_ONLY := ["res://chars/ext_clips.gd", "res://chars/ext_cloth.gd", "res://chars/ext_grip.gd", "res://chars/ext_shadow.gd"] # external.gd 만 부르는 것
# 옛 외부 모델 (chars/external.gd 와 거기 딸린 것, br 약 90KB): 모델 파일이 웹 묶음에 없어 쓰일 일이 없는데 body.gd·world.gd·portrait.gd 가 미리 읽어서 통째로 못 뺌
# → 웹에서만 '모델 없음' 이라고 답하는 껍데기. 밖에서 부르는 이름이 늘면 tests/test_web.gd 가 빨개짐
const EXT_STUB := """extends RefCounted
static var stage := false
static func has_char(_id: String) -> bool:
	return false
static func vm_code(_id: String) -> bool:
	return false
static func attach(_body: Node3D, _third: bool):
	return null
static func attach_job(_body: Node3D, _third: bool):
	return null
static func request_all() -> int:
	return 0
static func warm_step(_host: Node3D, _make_body: Callable) -> bool:
	return true
class WarmJob:
	extends RefCounted
	func _init(_id: String, _game := true, _stage := false, _make := true) -> void:
		pass
	func step(_host, _make_body: Callable):
		return true
class Ext:
	extends Node3D
	static var stage_ms := {}
	static func push_outline(_thickness: float, _push: float) -> ShaderMaterial:
		return null
	static func double_stencil(_m: ShaderMaterial) -> void:
		pass
	static func clear_look_static() -> void:
		pass
"""
var _web := false
var _out := ""


# 이름순으로 돎: 엔진의 'GDScript' (스크립트를 눌러 넣는 플러그인) 보다 앞이어야 스크립트를 바꿔 넣을 수 있음
func _get_name() -> String:
	return "AppWebPack"


static func is_song(path: String) -> bool:
	return path.begins_with(SRC + "music.") and path.ends_with(".ogg")


func _export_begin(features: PackedStringArray, _is_debug: bool, path: String, _flags: int) -> void:
	_web = features.has("web")
	_out = (path if path.is_absolute_path() else ProjectSettings.globalize_path("res://").path_join(path)).get_base_dir().path_join(DIR)


# 첫 pck 에서 빼 묶음으로 보낼 효과음 = audio/baked 의 wav 전부 + 위험 지속음 ogg (곡·앰비언트 ogg 는 아님) + audio/comic 의 wav·ogg (KEEP 셋만 남김)
static func is_lazy_sfx(path: String) -> bool:
	if path.begins_with(COMIC):
		return (path.ends_with(".wav") or path.ends_with(".ogg")) and not KEEP.has(path.get_file())
	return path.begins_with(SRC) and (path.ends_with(".wav") or (path.begins_with(SRC + "hazard.") and path.ends_with(".ogg")))


# 묶음 이름 (런타임 audio/sfx_pack.gd group_of 와 같은 규칙): 타이틀·앰비언트 핑은 테마마다 't_<테마>', 나머지 'sfx'
static func group_of(file: String) -> String:
	var p := file.split(".")
	if p.size() > 2 and (p[0] == "title" or p[0] == "ambientPing"):
		return "t_" + p[1]
	return "sfx"


static func pack_name(group: String) -> String:
	return "sfx.pck" if group == "sfx" else "sfx_%s.pck" % group


func _export_file(path: String, _type: String, _features: PackedStringArray) -> void:
	if not _web:
		return
	if path == EXT_PATH:
		add_file(EXT_PATH, EXT_STUB.to_utf8_buffer(), false)
	if is_song(path) or is_lazy_sfx(path) or path == EXT_PATH or EXT_ONLY.has(path):
		skip()


func _export_end() -> void:
	if not _web:
		return
	DirAccess.make_dir_recursive_absolute(_out)
	var n := 0
	for f in DirAccess.get_files_at(SRC):
		if is_song(SRC + f):
			DirAccess.copy_absolute(ProjectSettings.globalize_path(SRC + f), _out.path_join(f))
			n += 1
	print("웹 곡 따로: %d개 → %s" % [n, _out])
	_pack_sfx()


# W53: 뺀 효과음을 묶음마다 한 파일로 — 안에는 내보낸 pck 와 같은 모양 (가져온 .sample + 옛 파일 이름 자리의 .import 가 가져온 경로를 가리킴)
func _pack_sfx() -> void:
	var packs := {}
	var all: Array = Array(DirAccess.get_files_at(COMIC)).map(func(f): return COMIC + f) + Array(DirAccess.get_files_at(SRC)).map(func(f): return SRC + f)
	for src: String in all:
		if not is_lazy_sfx(src):
			continue
		var g := group_of(src.get_file())
		if g != "sfx": # 옛 타이틀·앰비언트 핑: 이제 아무도 안 틂 (Z1) — 묶음째 안 만듦
			continue
		if not packs.has(g):
			var pck := PCKPacker.new()
			var dest := _out.get_base_dir().path_join(pack_name(g))
			if pck.pck_start(dest) != OK:
				push_error("웹 효과음 묶음 시작 실패: %s" % dest)
				return
			packs[g] = [pck, 0, dest]
		var cfg := ConfigFile.new()
		if cfg.load(src + ".import") != OK:
			push_error("가져오기 파일 없음: %s" % src)
			continue
		var imported := str(cfg.get_value("remap", "path", ""))
		if imported == "" or not FileAccess.file_exists(imported):
			push_error("가져온 파일 없음: %s" % src)
			continue
		packs[g][0].add_file(imported, ProjectSettings.globalize_path(imported))
		packs[g][0].add_file(src + ".import", ProjectSettings.globalize_path(src + ".import"))
		packs[g][1] += 1
	var total := 0
	for g in packs:
		packs[g][0].flush()
		total += int(packs[g][1])
	print("웹 효과음 묶음: %d개 묶음 · 소리 %d개 → %s" % [packs.size(), total, _out.get_base_dir()])
