# W29 웹 성능: 웹 주소 ?키=값 → 인자 변환 (core/opts.gd), 웹 기본 몸 (외부 모델 끔, ?ext=1 로 켬), 웹 기본 화질 (낮음 + 3D 0.75), 먼 몸 자세 간격
extends RefCounted

const Opts := preload("res://core/opts.gd")
const WC := preload("res://world/world_config.gd")
const GC := preload("res://world/gfx_calc.gd")
const Lod := preload("res://world/pose_lod.gd")
const CK := preload("res://chars/chars_config.gd")

var errors: Array = []


func check(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


func test_opts_override_and_web_flag() -> void:
	Opts.override = PackedStringArray(["--ext", "1", "--gfx", "high"])
	check(Opts.has("ext") and Opts.has("gfx") and not Opts.has("no-ext"), "Opts.has")
	Opts.override = null
	Opts.web_override = true
	check(Opts.web(), "web 강제 켬")
	Opts.web_override = false
	check(not Opts.web(), "web 강제 끔")
	Opts.web_override = null
	check(Opts.web() == OS.has_feature("web"), "web 기본 = 실행 환경")


func test_web_default_gfx_is_low() -> void:
	var sz := Vector2i(1280, 720)
	check(GC.effective("auto", "ANGLE (NVIDIA GeForce RTX 4070)", "NVIDIA", sz, true) == "low", "웹 자동 = 낮음 (GPU 가 좋아도)")
	check(GC.effective("auto", "ANGLE (NVIDIA GeForce RTX 4070)", "NVIDIA", sz, false) == "high", "PC 자동은 그대로")
	check(GC.effective("high", "x", "", sz, true) == "high" and GC.effective("medium", "x", "", sz, true) == "medium", "웹도 설정에서 올리면 그대로")
	var p := GC.plan("low", sz, true)
	check(p.low and p.scale == WC.WEB_LOW_SCALE and p.msaa == Viewport.MSAA_DISABLED, "웹 낮음: 3D 0.75·MSAA 끔: %s" % str(p))
	check(GC.plan("low", sz, false).scale == 1.0, "PC 낮음은 720p 에서 1")
	check(GC.plan("high", sz, true).scale == 1.0, "웹 높음은 1")


func test_web_pose_lod_sparser() -> void:
	var w: Dictionary = WC.POSE_LOD_WEB
	var d: Dictionary = WC.POSE_LOD
	check(w.far_hz < d.far_hz and w.far2_hz < d.far2_hz and w.off_hz < d.off_hz and w.near == d.near, "웹 먼 몸 자세 간격이 더 김")
	check(Lod.interval_ms(5.0, true, false, w) > Lod.interval_ms(5.0, true, false, d), "중간 거리 간격")
	check(Lod.interval_ms(1.0, true, false, w) == 0.0 and Lod.interval_ms(50.0, true, true, w) == 0.0, "가까운 몸·내 몸은 매 프레임")


func test_export_excludes_ext() -> void:
	var f := FileAccess.open("res://export_presets.cfg", FileAccess.READ)
	var txt := f.get_as_text() if f != null else ""
	var parts := txt.split("[preset.")
	var web := ""
	var other := ""
	for s in parts:
		if s.contains('platform="Web"'):
			web = s
		elif s.contains("exclude_filter"):
			other += s
	for dbg in ["core/motion_qa.gd", "core/replay.gd", "addons/*"]:
		check(web.contains(dbg) and not other.contains(dbg), "확인 도구·편집기 것은 웹에서만 뺌: " + dbg)
	check(web.contains("assets/models/*"), "웹 묶음은 옛 모델 (외부 모델·구운 몸) 제외")
	check(other.count("assets/models/*") == 2 and not CK.GLB and not CK.EXT, "PC·리눅스 묶음도 옛 모델 제외 (닌자·탱크는 코드로 만든 새 몸, 숨긴 캐릭터는 bodies.bin 조립 — chars_config GLB·EXT 를 켜면 되돌릴 것)")
	for g in ["audio/baked/title.*", "audio/baked/ambient*", "title/title_*"]:
		check(txt.count(g) == 3, "아무도 안 부르는 옛 타이틀·앰비언트 제외: " + g)


# 웹에서 옛 외부 모델 스크립트를 대신하는 껍데기 (addons/web_music/export.gd EXT_STUB, E1): 밖에서 부르는 이름이 다 있고, 진짜와 '모델 없음' 답이 같음
func test_ext_stub_covers_callers() -> void:
	var P = load("res://addons/web_music/export.gd")
	var stub := GDScript.new()
	stub.source_code = P.EXT_STUB
	check(stub.reload() == OK, "껍데기가 읽힘")
	var top := {}
	var inner := {}
	for d in ["res://chars/", "res://world/", "res://ui/", "res://core/", "res://fx/", "res://shaders/", "res://title/"]:
		for f in DirAccess.get_files_at(d):
			if not f.ends_with(".gd") or P.EXT_PATH == d + f or P.EXT_ONLY.has(d + f):
				continue
			var name := ""
			for line in FileAccess.get_file_as_string(d + f).split("\n"):
				for lone in P.EXT_ONLY:
					check(not line.contains('"%s"' % lone) or line.strip_edges().begins_with("#") or f == "motion_qa.gd", "%s 를 external.gd 밖에서 부름: %s" % [lone, f])
				if line.strip_edges().begins_with("#") or line.contains("://chars/external.gd") == false and name == "":
					continue
				if line.contains('load("res://chars/external.gd")') or line.contains('"res://chars/external.gd"'):
					name = line.strip_edges().trim_prefix("static ").get_slice(" ", 1).trim_suffix(":") # const X := preload(…) · var X = load(…)
				var code := line.get_slice(" # ", 0)
				_names(code, "(?:\\b%s|load\\(%s\\))\\.Ext\\.(\\w+)" % [name, name], inner, f)
				_names(code, "\\b%s\\.(\\w+)" % name, top, f)
	check(top.has("has_char") and top.has("WarmJob") and inner.has("clear_look_static") and inner.has("push_outline"), "찾는 법이 맞음 (%s / %s)" % [top.keys(), inner.keys()])
	for k in top:
		check(_has_name(P.EXT_STUB.get_slice("class Ext:", 0) + "class Ext:", k), "껍데기에 없음: %s (%s)" % [k, top[k]])
	for k in inner:
		check(_has_name(P.EXT_STUB.get_slice("class Ext:", 1), k), "껍데기 Ext 에 없음: %s (%s)" % [k, inner[k]])
	check(stub.has_char("ninja") == false and stub.warm_step(null, Callable()) == true and stub.WarmJob.new("ninja", true, true, false).step(null, Callable()) == true, "모델 없음 답")


func _names(code: String, pat: String, into: Dictionary, f: String) -> void:
	var re := RegEx.create_from_string(pat)
	for m in re.search_all(code):
		into[m.get_string(1)] = f


func _has_name(src: String, k: String) -> bool:
	return RegEx.create_from_string("(?:func|var|class) %s\\b" % k).search(src) != null


# ---------- 웹 로딩 화면 (web/shell.html, E1) ----------
const SHELL_ART_MAX := 20480 # 인라인 SVG 합계


func _shell() -> String:
	return FileAccess.get_file_as_string("res://web/shell.html")


func test_shell_parts() -> void:
	var h := _shell()
	for k in ["$GODOT_CONFIG", "$GODOT_URL", "$GODOT_HEAD_INCLUDE", "$GODOT_THREADS_ENABLED", 'id="status"', 'id="canvas"', "prefers-reduced-motion"]:
		check(h.contains(k), "로딩 화면에 없음: " + k)
	for t in ["난간을 부수고 상대를 밖으로 날리세요!", "종소리가 나면 상대를 선로로 밀어내세요!", "꼭대기에서 상대를 아래로 밀어내세요!", "먹 마르는 중", "다시 받기", "불러오지 못했습니다", "게임을 열 수 없습니다", "최신 크롬이나 엣지로 여세요", "https 주소로 열어야 합니다.\\n방을 연 사람에게 start-online 주소를\\u00a0받으세요."]:
		check(h.contains(t), "글이 없음: " + t)
	check(h.contains("window.isSecureContext === false ?"), "http 주소로 열었으면 브라우저가 아니라 주소 탓이라고 말함")
	var art := 0
	for m in RegEx.create_from_string("(?s)<svg.*?</svg>").search_all(h):
		art += m.get_string().to_utf8_buffer().size()
	check(art > 1000 and art <= SHELL_ART_MAX, "그림 크기 %d바이트" % art)


# 안에 넣은 부분 글꼴에 화면 글의 한글이 다 있음 (글을 고치면 shell.html 의 pyftsubset 줄로 다시 만듦)
func test_shell_font_has_glyphs() -> void:
	var h := _shell()
	var b64 := h.get_slice("base64,", 1).get_slice(")", 0)
	var font := FontFile.new()
	font.data = Marshalls.base64_to_raw(b64)
	var text := h.replace(b64, "")
	for pat in ["(?s)/\\*.*?\\*/", "(?s)<!--.*?-->", "(?m)(^|\\s)//.*$"]:
		text = RegEx.create_from_string(pat).sub(text, "", true)
	var miss := {}
	for ch in text:
		var c := ch.unicode_at(0)
		if c > 0x7F and not font.has_char(c):
			miss[ch] = true
	for ch in "T%0" + "https start-online":
		check(font.has_char(ch.unicode_at(0)), "글자·숫자·주소 글: '%s'" % ch)
	check(miss.is_empty(), "글꼴에 없는 글자: %s" % str(miss.keys()))
