# 헤드리스 테스트 러너 (GUT 없이): godot --headless --path godot/client -s res://tests/run_tests.gd
# FILES 의 test_*.gd 에서 test_ 로 시작하는 함수를 전부 돌림. 실패 = check 실패 (errors) · 그 테스트 동안 난 엔진·스크립트 오류
# (없는 함수·null 접근·타입 오류 — GDScript 는 예외가 없어 그냥 넘어가므로 Logger 로 잡음) · 파일을 못 읽음 · test_ 함수가 하나도 없음.
# 하나라도 실패하면 종료 코드 1. 묶음마다 test_<묶음>.gd 를 만들고 FILES 에 한 줄 더함 (godot/PLAN.md 7절)
# 인쇄 만화 (docs/remake) 테스트는 tests/comic/test_*.gd 로 만들면 줄을 안 더해도 돌아감
extends SceneTree

const Body := preload("res://chars/body.gd")
const FILES := ["res://tests/test_core.gd", "res://tests/test_ui.gd", "res://tests/test_audio.gd", "res://tests/test_world.gd", "res://tests/test_shaders.gd", "res://tests/test_fx.gd", "res://tests/test_chars.gd", "res://tests/test_bblocks.gd", "res://tests/test_perf.gd", "res://tests/test_tutorial_ui.gd", "res://tests/test_block_style.gd", "res://tests/test_batch.gd", "res://tests/test_title.gd", "res://tests/test_sharp.gd", "res://tests/test_feel.gd", "res://tests/test_ui_js.gd", "res://tests/test_ui_nodes.gd", "res://tests/test_gfx.gd", "res://tests/test_ui_scale.gd", "res://tests/test_baked.gd", "res://tests/test_ui_bake.gd", "res://tests/test_external.gd", "res://tests/test_ext_clips.gd", "res://tests/test_web.gd", "res://tests/test_hitch.gd", "res://tests/test_adapt.gd", "res://tests/test_relod.gd", "res://tests/test_outline.gd", "res://tests/test_shadow.gd", "res://tests/test_dagger.gd", "res://tests/test_w34.gd", "res://tests/test_w37.gd", "res://tests/test_w39.gd", "res://tests/test_w42.gd", "res://tests/test_w41.gd", "res://tests/test_w40.gd", "res://tests/test_w43.gd", "res://tests/test_motion_qa.gd", "res://tests/test_w45.gd", "res://tests/test_w46.gd", "res://tests/test_w47.gd", "res://tests/test_w48.gd", "res://tests/test_w49.gd", "res://tests/test_w50.gd", "res://tests/test_w51.gd", "res://tests/test_w52.gd", "res://tests/test_round_events.gd", "res://tests/test_complete.gd", "res://tests/test_baked_look.gd", "res://tests/test_w53.gd", "res://tests/test_w54.gd"]
const COMIC := "res://tests/comic"


static func files() -> Array:
	var out := FILES.duplicate()
	for f in DirAccess.get_files_at(COMIC): # 이름 순
		if f.begins_with("test_") and f.ends_with(".gd"):
			out.append(COMIC.path_join(f))
	return out


# 테스트 동안 난 오류를 모음 (경고는 뺌). 다른 스레드에서도 불릴 수 있어 잠금
class ErrorLog extends Logger:
	var lines: Array = []
	var lock := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _backtraces: Array) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		lock.lock()
		lines.append("%s (%s:%d %s)" % [rationale if rationale != "" else code, file, line, function])
		lock.unlock()

	func _log_message(_message: String, _error: bool) -> void:
		pass

	func take() -> Array:
		lock.lock()
		var out := lines
		lines = []
		lock.unlock()
		return out


# B1: 옛 몸 (코드 조립·구운 몸·외부 모델) 의 속을 보는 파일 — 닌자·탱크도 옛 몸으로 만들어 봄. 나머지 파일은 새 몸 (chars/cast.gd), 새 몸 자체는 tests/comic/test_cast*.gd
const OLD_BODY := ["test_chars", "test_baked", "test_baked_look", "test_external", "test_ext_clips", "test_dagger", "test_motion_qa", "test_outline", "test_shadow", "test_w34", "test_w39", "test_w42", "test_w43", "test_w46", "test_w49", "test_w52"]


func _initialize() -> void:
	Body.use_ext = false # 기본 켬이지만 예전 몸 (구운·코드 조립) 테스트는 끈 채로 — 외부 몸 테스트 (test_external·test_ext_clips) 는 스스로 켬
	Body.use_look = false # c6-u1 화풍 맞추기도 끈 채로 (예전 구운 몸 테스트가 그대로 봄) — test_baked_look 은 스스로 켬
	var log := ErrorLog.new()
	OS.add_logger(log)
	var passed := 0
	var failed := 0
	var only := OS.get_environment("TF_TESTS") # 확인용: 이 글자가 든 파일만 (예: TF_TESTS=perf)
	var shard := OS.get_environment("TF_SHARD").split("/") # 나눠 돌리기: TF_SHARD=1/2 와 2/2 를 동시에 (파일을 번갈아 나눔)
	var at := 0
	for path in files():
		if only != "" and not path.contains(only):
			continue
		at += 1
		if shard.size() == 2 and at % maxi(1, int(shard[1])) != int(shard[0]) % maxi(1, int(shard[1])):
			continue
		Body.use_cast = not (path.get_file().get_basename() in OLD_BODY)
		Body.use_glb = not Body.use_cast
		log.take()
		var script = load(path) if ResourceLoader.exists(path) else null
		var load_errs := log.take()
		if script == null or not script.can_instantiate() or not load_errs.is_empty():
			failed += 1
			print("  FAIL %s (못 읽음)" % path)
			for e in load_errs:
				print("       %s" % e)
			continue
		var names := []
		for m in script.get_script_method_list():
			if str(m.name).begins_with("test_"):
				names.append(str(m.name))
		if names.is_empty():
			failed += 1
			print("  FAIL %s (test_ 함수 없음)" % path)
			continue
		for name in names:
			var t = script.new()
			t.call(name)
			var errs: Array = (t.get("errors") if t.get("errors") is Array else ["errors 배열이 없음 (테스트 파일 모양)"]).duplicate()
			for e in log.take():
				errs.append("오류: " + e)
			if errs.is_empty():
				passed += 1
				print("  ok   %s" % name)
			else:
				failed += 1
				print("  FAIL %s" % name)
				for e in errs:
					print("       %s" % e)
	OS.remove_logger(log)
	print("%d 통과, %d 실패" % [passed, failed])
	quit(1 if failed else 0)
