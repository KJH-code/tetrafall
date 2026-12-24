# 서버 주소와 약속 번호 (D1, core/net.gd): 네 단계 순서, 붙여 넣은 글 다듬기, 3초 안에 안 열리면 메뉴 글 + '내 PC에서 열기', 번호가 다르면 멈춤, 설정 창 칸
extends RefCounted

const NetScript := preload("res://core/net.gd")
const BuildInfo := preload("res://core/build_info.gd")
const Prefs := preload("res://ui/ui_prefs.gd")
const Opts := preload("res://core/opts.gd")
const Menu := preload("res://ui/menu.gd")
const Settings := preload("res://ui/settings.gd")

var errors: Array = []


func check(ok: bool, what: String) -> void:
	if not ok:
		errors.append(what)


# --server > 설정 창 > 묶을 때 넣은 주소 > 이 PC 서버
func test_address_order() -> void:
	var arg := {"server": "ws://a.test:1"}
	check(NetScript.pick_url(arg, "wss://b.test", "wss://c.test") == "ws://a.test:1", "① --server")
	check(NetScript.pick_url({}, "wss://b.test", "wss://c.test") == "wss://b.test", "② 설정 창")
	check(NetScript.pick_url({}, "", "wss://c.test") == "wss://c.test", "③ 묶을 때 넣은 주소")
	check(NetScript.pick_url({}, "", "") == "ws://127.0.0.1:3000", "④ 이 PC 서버")
	check(NetScript.pick_url({}, "이상한 글", "") == "ws://127.0.0.1:3000", "설정에 이상한 글이 남아 있으면 건너뜀")
	check(BuildInfo.SERVER == "", "레포의 기본 주소는 빈 값 (설정 창에 붙여 넣기로 정함)")
	# default_url 이 진짜 설정 파일 값 (ui.json server) 을 봄
	var keep = Prefs._data
	Prefs._data = {"server": "wss://203-0-113-7.sslip.io"}
	check(NetScript.default_url({}) == "wss://203-0-113-7.sslip.io", "ui.json server → %s" % NetScript.default_url({}))
	check(NetScript.default_url(arg) == "ws://a.test:1", "--server 가 이김")
	Prefs._data = {}
	check(NetScript.default_url({}) == "ws://127.0.0.1:3000", "아무것도 없으면 이 PC 서버")
	Prefs._data = keep


# 친구가 준 주소를 그대로 붙여도 됨 (브라우저 주소·앞머리 없음·빈칸)
func test_clean_url() -> void:
	for row in [
		["wss://203-0-113-7.sslip.io", "wss://203-0-113-7.sslip.io"],
		["  https://203-0-113-7.sslip.io/play/?room=ABCD ", "wss://203-0-113-7.sslip.io"],
		["203-0-113-7.sslip.io", "wss://203-0-113-7.sslip.io"],
		["203.0.113.7", "wss://203.0.113.7"],
		["https://Abc-Def.trycloudflare.com", "wss://abc-def.trycloudflare.com"],
		["192.168.0.5:3000", "ws://192.168.0.5:3000"],
		["http://192.168.0.5:3000", "ws://192.168.0.5:3000"],
		["localhost:3000", "ws://localhost:3000"],
		["", ""], ["   ", ""], ["안녕", ""], ["wss://", ""], ["wss://a b.com", ""], ["abcd", ""], ["https://a.com:99x", ""],
	]:
		check(NetScript.clean_url(row[0]) == row[1], "'%s' → '%s' (%s)" % [row[0], NetScript.clean_url(row[0]), row[1]])
	check(NetScript.server_name("ws://127.0.0.1:3000") == "내 PC 서버" and NetScript.server_name("wss://a.test") == "a.test", "화면에 적을 이름")


# 3초 (DOWN_MS) 넘게 못 붙었을 때만 down. 붙으면 풀리고, 끊기면 그때부터 다시 셈
func test_down_after_3s() -> void:
	var n = NetScript.new()
	check(NetScript.DOWN_MS == 3000.0 and not n.down(), "아직 시작 전")
	n.url = "wss://a.test"
	NetScript.virt = 10000.0
	n.off_since = 10000.0
	NetScript.virt = 12900.0
	check(not n.down(), "2.9초는 아직")
	NetScript.virt = 13000.0
	check(n.down(), "3초")
	n.off_since = null
	check(not n.down(), "붙어 있으면 아님")
	n._lost(20000.0, NetScript.LOST_CLOSED)
	n._lost(21000.0, NetScript.LOST_CLOSED)
	check(n.off_since == 20000.0, "끊긴 처음부터 셈")
	NetScript.virt = 23500.0
	check(n.down(), "끊긴 지 3.5초")
	n.stopped = "새 판"
	check(not n.down(), "번호가 달라 멈춘 것은 꺼진 게 아님")
	NetScript.virt = null
	n.free()


# 메뉴: 꺼져 있으면 글 + '내 PC에서 열기', 붙으면 그 글만 지움 (방에서 나온 까닭 같은 다른 글은 둠)
func test_menu_down_message() -> void:
	var keep := [Net.url, Net.stopped]
	var m = Menu.new()
	m._ready()
	Net.url = "wss://a.test"
	m._show_down(true, false)
	check(m.msg.text == Menu.DOWN_TEXT and m.here_btn.visible and m.msg_box.visible and m.here_btn.text == "내 PC에서 열기", "'%s' + 버튼" % m.msg.text)
	m._show_down(false, true)
	check(m.msg.text == "" and not m.msg_box.visible and not m.here_btn.visible, "붙으면 지움")
	Net.url = Net.local_url()
	m._show_down(true, false)
	check(m.msg.text == Menu.DOWN_SELF and not m.here_btn.visible, "이 PC 서버인데 옆에 서버 프로그램이 없으면 (소스에서 돌림) 안내만: '%s'" % m.msg.text)
	m._msg("방이 닫혔습니다")
	m._show_down(false, true)
	check(m.msg.text == "방이 닫혔습니다", "다른 글은 안 지움")
	Net.stopped = "새 판이 나왔어요 — 시험"
	m.press("create")
	check(m.msg.text == Net.stopped, "번호가 달라 멈췄으면 누를 때도 그 글: '%s'" % m.msg.text)
	Net.url = keep[0]
	Net.stopped = keep[1]
	m.free()


# 약속 번호: 같으면 그대로, 다르거나 만화 판인데 없으면 멈춤 + 글, 예전 방 (번호 없음) 은 괜찮음. 서버 소스와 같은 값
func test_proto() -> void:
	var src := FileAccess.get_file_as_string("res://../server/src/Tetrafall.Server/Rooms.cs")
	check(src.contains("public const int PROTO = %d;" % NetScript.PROTO), "서버 Rooms.PROTO 와 같은 값")
	for row in [
		[[{"type": "welcome", "proto": 2.0}, {"type": "state", "comic": true}], "", 2],
		[[{"type": "welcome"}, {"type": "state"}], "", 2],
		[[{"type": "welcome", "proto": 3.0}, {"type": "state", "comic": true}], "새 버전이 나왔습니다. 게임을 새로 받으세요.", 0],
		[[{"type": "welcome", "proto": 1.0}], "새 버전으로 업데이트해야 합니다", 0],
		[[{"type": "welcome"}, {"type": "state", "comic": true}], "새 버전으로 업데이트해야 합니다", 1],
	]:
		var n = NetScript.new()
		n.url = "wss://a.test"
		var got := []
		var told := []
		n.message.connect(func(m): got.append(m.type))
		n.outdated.connect(func(t): told.append(t))
		var pending: Array = []
		for m in row[0]:
			if n.stopped == "":
				pending = n._take(JSON.stringify(m), 1000.0, pending)
		n._flush(pending)
		check((n.stopped == "" if row[1] == "" else n.stopped.contains(row[1])) and got.size() == row[2], "%s → '%s', 받은 %s" % [str(row[0]), n.stopped, str(got)])
		check(told.size() == (0 if row[1] == "" else 1), "알림 %d번" % told.size())
		if n.stopped != "":
			n.retry()
			check(not n.reconnecting, "멈춘 뒤엔 다시 안 붙음")
		n.free()
	check(NetScript.proto_text(3, true).contains("Ctrl+F5"), "웹은 새로 고침")


# 설정 창: 서버 주소 칸 (웹은 없음)·친구 목소리 켬/끔이 ui.json 에
func test_settings_server_and_voice() -> void:
	var keep = Prefs._load().duplicate()
	var s = Settings.new()
	s._ready()
	check(s.server_edit != null and s.voice_btn != null, "칸이 있음")
	s.voice_btn.set_pressed(true)
	s.voice_btn.set_pressed(false)
	check(Prefs.get_value("voiceOff") == true and s.voice_btn.text == "끔", "끔 → voiceOff 참")
	s.voice_btn.set_pressed(true)
	check(Prefs.get_value("voiceOff") == false, "켬 → voiceOff 거짓")
	var was = Prefs.get_value("server", "")
	s.server_edit.text = "이상한 글"
	s._save_server()
	check(Prefs.get_value("server", "") == was and s.server_note.text.contains("올바르지 않습니다"), "이상한 주소는 저장 안 함: '%s'" % s.server_note.text)
	s.free()
	Opts.web_override = true
	var w = Settings.new()
	w._ready()
	check(w.server_edit == null and w.voice_btn != null, "웹: 주소 칸 없음, 목소리는 있음")
	w._show_server()
	w.free()
	Opts.web_override = null
	Prefs._data = keep
	Prefs.set_value("voiceOff", keep.get("voiceOff", false))
