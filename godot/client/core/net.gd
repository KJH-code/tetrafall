# 서버 접속 (자동 로드 Net). client/main.js connect + client/net.js 재접속·핑 몫.
# 메시지는 JSON 글자 (JS·C# 서버 같은 프로토콜). 받은 메시지는 message 신호로 (Store 가 프로토콜을 처리), 보내기는 send(dict) 만.
# 끊기면 NET_RECONNECT_MS 마다 다시 붙어 보고 (NET_RECONNECT_TRIES 번), 붙으면 reconnected → Store 가 자리 토큰으로 rejoin
# 열려 있는데 SILENCE_MS 넘게 아무것도 안 오면 (멈춘 서버·죽은 길) 그 소켓을 버리고 같은 길로 다시 붙음. 붙어 보기가 CONNECT_MS 넘게 매달려도 버리고 다음 시도로.
# 다 써도 못 붙으면 gave_up (Store 가 방을 비우고 메뉴로), 그 뒤엔 retry() 로 다시 (붙어 보는 중이면 NET_RECONNECT_MS 넘게 매달린 것만 버리고 다시, 젊으면 횟수만)
# 붙을 주소 (default_url): --server > 설정 창 '서버 주소' (ui.json server) > 묶을 때 넣은 기본 주소 (build_info.gd SERVER) > 이 PC 서버 (ws://127.0.0.1:3000).
# DOWN_MS 안에 안 열리면 down() → 메뉴가 '서버가 꺼져 있어요' + '내 PC에서 열기' (open_here: 게임 옆의 서버 프로그램을 켜고 그리로)
# 약속 번호 (PROTO): 만화 판 방의 welcome.proto 와 다르면 접속을 멈추고 outdated ('새 판이 나왔어요')
# PC 판은 주소에 ?pack=gzip 을 붙여 접속 → C# 서버가 큰 메시지 (스냅샷) 를 gzip 바이너리로 보냄 (고도 WebSocketPeer 는 permessage-deflate 를 못 씀:
# 8명 판 13.9KB × 30Hz 가 그대로 옴). 웹 판은 브라우저가 압축을 풀어 주니 그대로, JS 서버는 쿼리를 무시하고 글자로 보냄 — 글자 패킷은 예전처럼 읽음
extends Node
const Opts := preload("res://core/opts.gd")

const Prof := preload("res://core/prof.gd")

const C := preload("res://core/config.gd")
const NetMeter := preload("res://core/net_meter.gd")
const Prefs := preload("res://ui/ui_prefs.gd")
const BuildInfo := preload("res://core/build_info.gd")

const PROTO := 2 # 서버와의 약속 번호 (C# Rooms.PROTO 와 같은 값 — tests/comic/test_net_addr.gd 가 서버 소스와 맞춰 봄)
const DOWN_MS := 3000.0 # 붙어 보기 시작해 (또는 끊겨) 이만큼 못 붙으면 '서버가 꺼져 있어요'
const SERVER_FILE := "Tetrafall.Server" # 배포 묶음에서 게임 옆에 있는 서버 프로그램

# 받는 패킷 크기 상한 (8명 스냅샷 + 격자): WebSocket 받는 버퍼 (누른 크기) 이자 gzip 을 푼 크기 상한 — 작은 패킷 하나가 수백 MB 로 풀리는 것 막기.
# config NET_MAX_PAYLOAD_BYTES (서버가 받는 메시지 상한 64KB) 와는 다른 값: 그걸 쓰면 큰 스냅샷이 잘림
const INBOUND_MAX_BYTES := 1 << 22
# 서버 침묵 상한: 서버는 내 핑마다 (NET_PING_MS = 1초) pong 을 보내므로 6초 침묵은 비정상 (서버가 멈췄거나 길이 죽음 — TCP 는 한참 뒤에야 끊긴 줄 앎).
# 메뉴·대기실·판 어디서든 이 pong 하나가 받침 — 방 목록은 바뀔 때만 와서 (C# Rooms.BroadcastList·JS rooms.js) 근거가 아님.
# NET_PING_MS 를 늘리거나 핑을 빼면 이 값도 같이 볼 것. 프레임이 멈췄던 시간 (meter.slack) 은 뺌
const SILENCE_MS := 6000
# 붙어 보기 상한: 한 번 붙어 보기 (TCP + 업그레이드 응답) 가 이보다 오래 CONNECTING 이면 그 소켓을 버리고 다음 시도로 (처음 접속도 같음).
# 멈춘 서버 (SIGSTOP·교착) 는 커널이 TCP 를 받아 줘도 업그레이드 응답이 안 와 CONNECTING 에 끝없이 머묾. 프레임이 멈췄던 시간 (meter.slack) 은 뺌.
# 시도마다 max(NET_RECONNECT_MS, CONNECT_MS) 라 다 막히면 포기 (gave_up) 까지 NET_RECONNECT_TRIES × 6초 = 약 3분 (거절되는 서버는 × 2초 = 1분)
const CONNECT_MS := 6000
const GZIP_ISIZE_BYTES := 4 # gzip 꼬리 ISIZE: 푼 크기 (리틀 엔디언 32비트, RFC 1952)
const LOST_CLOSED := "서버 연결 끊김" # 끊긴 까닭 글 (상태 글 앞머리)
const LOST_SILENT := "서버 응답 없음"
const PING_LOST := "끊김" # 성능 판 핑 자리 (ping_value): 다시 붙는 중
const LOST_SHUTDOWN := "서버 꺼짐" # 서버가 닫기 코드 1001 + 까닭 글 SHUTDOWN_CLOSE_REASON 로 닫음 (C# 서버를 끔 — Rooms.Shutdown 의 left 다음 WsSocket.Bye)
const CLOSE_GOING_AWAY := 1001 # WebSocket 닫기 코드 Going Away (서버 EndpointUnavailable)
# 서버를 끈 닫기의 까닭 글 (C# WsSocket.RunSendLoop CloseOutputAsync 와 같은 글 — tests/test_core.gd 가 서버 소스와 맞춰 봄).
# 1001 만으로는 안 가름: 프록시·터널도 1001 (Going Away) 로 닫을 수 있음 — 그걸로 방에서 내보내면 안 됨
const SHUTDOWN_CLOSE_REASON := "server shutdown"

signal opened(reconnect: bool) # 붙음 (reconnect: 끊겼다 다시 붙음)
signal closed # 끊김 (다시 붙어 보는 중이면 status 로)
signal message(msg: Dictionary) # 받은 메시지 하나 (msg.recvAt = 받은 로컬 시각 ms)
signal status_changed(text: String) # 접속 상태 글 (화면 아래 줄 등)
signal gave_up # 다시 붙기를 NET_RECONNECT_TRIES 번 다 씀 (Store: 방 안이면 방을 비우고 메뉴로). retry() 로 다시 시작
signal outdated(text: String) # 약속 번호가 달라 접속을 멈춤 (메뉴가 글을 보임)
signal server_shutdown # 서버를 끈 닫기 (is_shutdown) 로 끊김 — closed 다음. Store: 방 안이면 (left 를 못 읽음) 방을 비우고 메뉴로. 다시 붙기는 그대로

var url := ""
var ws := WebSocketPeer.new()
var meter := NetMeter.new()
var was_open := false
var ever_open := false
var reconnecting := false
var tries := 0
var retry_at := 0.0
var ping_at := 0.0
var last_recv_at = null # 이 연결에서 마지막으로 뭔가 받은 시각 ms (붙은 순간부터 잼, 안 붙어 있으면 null)
var connect_at = null # 지금 붙어 보기를 시작한 시각 ms (CONNECTING 동안만 뜻 있음, 붙거나 버리면 null)
var lost := LOST_CLOSED # 지금 다시 붙는 까닭 (상태 글)
var status := ""
var off_since = null # 못 붙어 있기 시작한 시각 ms (붙어 있으면 null)
var stopped := "" # 약속 번호가 달라 멈춘 까닭 글 (빈 글자면 평소)
var proto = null # 이 접속에서 마지막 welcome 의 proto (예전 방은 안 보냄 → null)
var local_pid := -1 # '내 PC에서 열기' 로 켠 서버 (게임을 끄면 같이 끔)
var recv_bytes := 0 # 받은 패킷 바이트 합 (누른 그대로 = 실제로 받은 양)
var recv_states := 0 # 받은 스냅샷 수
var recv_packed := 0 # 그중 gzip 바이너리로 온 패킷 수
var recv_from := -1.0 # 첫 패킷 받은 시각 ms
var recv_log := false # --auto (자동 확인) 일 때만 끝날 때 받은 양 한 줄
# 성능 재연 (W12, core/replay.gd): rec = 받은 글자를 파일에 (시각\t글자), replay = 파일의 글자를 가상 시계로 (서버 없이 같은 판을 다시)
var rec: FileAccess = null
var replay: Array = [] # [[ms, 글자], ...] (rec 파일)
var replay_i := 0
static var virt = null # 재연 가상 시계 (ms) — 있으면 now_ms 가 이것


static func now_ms() -> float:
	return virt if virt != null else Time.get_ticks_usec() / 1000.0


# 서버 주소: 웹이면 페이지 주소 (?server= 또는 같은 호스트), PC 는 네 단계 (pick_url)
static func default_url(args: Dictionary) -> String:
	if Opts.web() and not args.has("server"):
		var u = JavaScriptBridge.eval("new URLSearchParams(location.search).get('server') || ((location.protocol === 'https:' ? 'wss://' : 'ws://') + location.host)", true)
		return str(u)
	return pick_url(args, str(Prefs.get_value("server", "")), BuildInfo.SERVER)


# PC 주소 순서: ① 명령줄 --server (적은 그대로) ② 설정 창에 적은 주소 ③ 묶을 때 넣은 기본 주소 ④ 이 PC 서버
static func pick_url(args: Dictionary, saved: String, baked: String) -> String:
	if args.has("server"):
		return str(args.server)
	for u in [clean_url(saved), clean_url(baked)]:
		if u != "":
			return u
	return local_url()


static func local_url() -> String:
	return "ws://127.0.0.1:%d" % int(C.PORT)


# 사람이 붙여 넣은 주소 → ws(s)://주소[:포트]. 브라우저 주소 (https://…/play/?room=…) 를 그대로 붙여도 되게. 앞머리가 없으면 집 안 주소·포트가 있는 것은 ws, 나머지는 wss.
# 비었거나 주소 모양이 아니면 빈 글자
static func clean_url(raw: String) -> String:
	var t := raw.strip_edges().to_lower()
	var scheme := ""
	for it in [["wss://", "wss://"], ["https://", "wss://"], ["ws://", "ws://"], ["http://", "ws://"]]:
		if t.begins_with(it[0]):
			scheme = it[1]
			t = t.substr(it[0].length())
			break
	t = t.get_slice("/", 0).get_slice("?", 0).get_slice("#", 0)
	var re := RegEx.create_from_string("^[a-z0-9]([a-z0-9.-]*[a-z0-9])?(:[0-9]{1,5})?$")
	if re.search(t) == null or (scheme == "" and not t.contains(".") and not t.begins_with("localhost")):
		return ""
	if scheme == "":
		var home := RegEx.create_from_string("^(localhost|127\\.|10\\.|192\\.168\\.|172\\.(1[6-9]|2[0-9]|3[01])\\.)")
		scheme = "ws://" if home.search(t) != null or t.contains(":") else "wss://"
	return scheme + t


# 화면에 적을 서버 이름: 이 PC 서버면 그 말로, 아니면 앞머리 뺀 주소
static func server_name(u: String) -> String:
	return "내 PC 서버" if u == local_url() else u.get_slice("://", 1).get_slice("/", 0)


# 약속 번호가 다를 때 글 (같으면 빈 글자). 서버가 더 새 것이면 내 게임을, 서버가 옛것이면 서버를 새로
static func proto_text(server_proto: int, web: bool) -> String:
	if server_proto == PROTO:
		return ""
	if server_proto < PROTO:
		return "서버가 아직 옛 버전입니다. 서버를 연 사람이 새 버전으로 업데이트해야 합니다."
	return "새 버전이 나왔습니다. " + ("새로 고침(Ctrl+F5)하세요." if web else "게임을 새로 받으세요.")


# PC 판 접속 주소: 쿼리 pack=gzip 을 붙임 (경로가 없으면 / 부터)
static func packed_url(u: String) -> String:
	if u.contains("?"):
		return u + "&pack=gzip"
	var host_at := u.find("://")
	var has_path := u.find("/", host_at + 3 if host_at >= 0 else 0) >= 0
	return u + ("?pack=gzip" if has_path else "/?pack=gzip")


# gzip 꼬리에 적힌 푼 크기 (꼬리가 없을 만큼 짧으면 -1)
static func gzip_size(bytes: PackedByteArray) -> int:
	return bytes.decode_u32(bytes.size() - GZIP_ISIZE_BYTES) if bytes.size() >= GZIP_ISIZE_BYTES else -1


# 받은 패킷 → JSON 글자: 글자 패킷은 그대로, 바이너리는 gzip 풀기 (못 풀면 빈 글자 → 그 패킷은 버려짐).
# 푼 크기는 INBOUND_MAX_BYTES 까지: 꼬리에 적힌 크기가 상한을 넘으면 풀어 보지 않고 버리고 (엔진 오류 줄 없음),
# 풀 때도 적힌 크기까지만 푼다 — 꼬리가 거짓말이어도 (실제로는 더 큼) 고도가 거기서 멈추고 빈 배열을 돌려줌 (오류 한 줄)
static func unpack(bytes: PackedByteArray, is_text: bool) -> String:
	if is_text:
		return bytes.get_string_from_utf8()
	var n := gzip_size(bytes)
	if n <= 0 or n > INBOUND_MAX_BYTES:
		return ""
	return bytes.decompress_dynamic(n, FileAccess.COMPRESSION_GZIP).get_string_from_utf8()


# 서버 침묵: 마지막으로 받은 뒤 SILENCE_MS 넘게 조용함 (slack = 프레임이 멈췄던 시간은 뺌 — 멈췄다 풀린 직후 잘못 끊지 않게). 받은 적 없으면 false
static func silent(now: float, last_recv_at, slack: float) -> bool:
	return last_recv_at != null and now - float(last_recv_at) - slack > SILENCE_MS


# 붙어 보기가 매달림: 시작한 뒤 CONNECT_MS 넘게 CONNECTING (slack = 프레임이 멈췄던 시간은 뺌 — 엔진이 poll 을 못 한 동안). 시작 시각이 없으면 false
static func connect_stuck(now: float, connect_at, slack: float) -> bool:
	return connect_at != null and now - float(connect_at) - slack > CONNECT_MS


# retry() 가 지금 붙어 보기를 버릴지: 시작한 뒤 NET_RECONNECT_MS (다시 붙기 간격) 넘게 CONNECTING 일 때만 (slack 은 connect_stuck 처럼 뺌).
# 그보다 젊은 붙어 보기는 느린 핸드셰이크 (터널 TLS 등) 일 수 있어 그대로 둠 — 누를 때마다 버리면 처음부터 다시 해 영영 못 붙음. 시작 시각이 없으면 false
static func retry_drops(now: float, connect_at, slack: float) -> bool:
	return connect_at != null and now - float(connect_at) - slack > C.NET_RECONNECT_MS


# 서버를 끈 닫기인지: 닫기 코드 1001 과 까닭 글 SHUTDOWN_CLOSE_REASON 둘 다 (WebSocketPeer get_close_code·get_close_reason)
static func is_shutdown(code: int, reason: String) -> bool:
	return code == CLOSE_GOING_AWAY and reason == SHUTDOWN_CLOSE_REASON


# 열려 있던 소켓이 닫힌 까닭 글: 서버를 끈 닫기 (is_shutdown) 면 '서버가 꺼짐', 그 밖 (1000·1006·-1·다른 까닭의 1001 등) 은 '서버 연결 끊김'. 다시 붙기는 어느 쪽이든 같음
static func lost_reason(code: int, reason: String) -> String:
	return LOST_SHUTDOWN if is_shutdown(code, reason) else LOST_CLOSED


# 실제로 붙을 주소 (url·상태 글은 원래 주소 그대로): 웹은 브라우저가 permessage-deflate 를 해 주니 그대로
func _connect_url() -> String:
	return url if OS.has_feature("web") else packed_url(url)


func start(server_url: String) -> void:
	url = server_url
	off_since = now_ms()
	recv_log = OS.get_cmdline_user_args().has("--auto")
	var err := _dial(now_ms())
	_set_status("연결 중… %s" % url if err == OK else "연결 실패 %s (%d)" % [url, err])


# 새 소켓으로 붙어 보기 시작 (처음 접속·다시 붙기 같은 길): 시작 시각을 기억해 CONNECT_MS 를 잼
func _dial(now: float) -> Error:
	ws = WebSocketPeer.new()
	ws.inbound_buffer_size = INBOUND_MAX_BYTES
	connect_at = now
	return ws.connect_to_url(_connect_url())


# 다른 서버로 (설정 창 '서버 주소'·'내 PC에서 열기'): 지금 접속을 버리고 처음 켤 때처럼. 방 안에서는 안 부름
func switch_to(server_url: String) -> void:
	ws.close()
	was_open = false
	ever_open = false
	reconnecting = false
	tries = 0
	last_recv_at = null
	stopped = ""
	proto = null
	lost = LOST_CLOSED
	start(server_url)


# 못 붙은 지 DOWN_MS 넘었나 (메뉴 '서버가 꺼져 있어요'). 약속 번호 때문에 멈춘 것은 아님
func down() -> bool:
	return url != "" and stopped == "" and off_since != null and not is_open() and now_ms() - float(off_since) >= DOWN_MS


# 게임 옆의 서버 프로그램 (배포 묶음). 소스에서 돌리거나 웹이면 없음 → 빈 글자
static func server_file() -> String:
	if Opts.web():
		return ""
	var f := OS.get_executable_path().get_base_dir().path_join(SERVER_FILE + (".exe" if OS.has_feature("windows") else ""))
	return f if FileAccess.file_exists(f) else ""


# '내 PC에서 열기': 서버 프로그램을 켜고 (이미 켜져 있으면 새로 켠 것은 포트가 겹쳐 스스로 꺼짐) 이 PC 서버로 붙음. 설정에 적은 주소는 그대로 둠
func open_here() -> void:
	var f := server_file()
	if f != "" and not (local_pid > 0 and OS.is_process_running(local_pid)):
		local_pid = OS.create_process(f, [], true)
	switch_to(local_url())


# 약속 번호가 다름 → 접속을 멈춤 (다시 안 붙음, 다른 서버로 바꾸면 풀림). 방 안이면 gave_up 으로 방도 비움
func _stop_outdated(server_proto: int) -> void:
	stopped = proto_text(server_proto, Opts.web())
	ws.close()
	was_open = false
	reconnecting = false
	_set_status(stopped)
	gave_up.emit()
	outdated.emit(stopped)


func is_open() -> bool:
	return not replay.is_empty() or ws.get_ready_state() == WebSocketPeer.STATE_OPEN


func send(obj: Dictionary) -> void:
	if replay.is_empty() and is_open():
		ws.send_text(JSON.stringify(obj))


func _set_status(t: String) -> void:
	status = t
	status_changed.emit(t)


func _process(_delta: float) -> void:
	var _pt := Prof.now() # 성능 구간 (--perf-log 만, core/prof.gd)
	_prof_process(_delta)
	Prof.add("net (스냅샷 받기·JSON·state 신호)", _pt)


func _prof_process(_delta: float) -> void:
	var now := now_ms()
	meter.on_frame(now)
	if not replay.is_empty(): # 재연: 가상 시계까지의 글자를 받은 것처럼 (보내기는 버림)
		var pending: Array = []
		while replay_i < replay.size() and float(replay[replay_i][0]) <= now:
			pending = _take(str(replay[replay_i][1]), now, pending)
			replay_i += 1
		_flush(pending)
		return
	if url == "" or stopped != "":
		return
	ws.poll()
	var st := ws.get_ready_state()
	if st == WebSocketPeer.STATE_OPEN:
		if not was_open:
			was_open = true
			var again := ever_open
			ever_open = true
			reconnecting = false
			tries = 0
			connect_at = null
			off_since = null
			proto = null
			ping_at = now
			last_recv_at = now # 붙은 순간부터 잼 (붙었는데 아무 말도 없는 서버도 잡음 — 첫 핑의 pong 이 바로 옴)
			_set_status("연결됨")
			opened.emit(again)
		# 프레임 사이 쌓인 스냅샷 (웹 프레임이 느리면 여럿): 앞의 것은 가볍게 (store 가 보간·격자·이벤트만), 무거운 처리·state 신호는 마지막 것 하나만.
		# 다른 메시지는 순서 그대로 — 그 앞에 쌓인 스냅샷은 먼저 내보냄
		var pending: Array = []
		while ws.get_available_packet_count() > 0:
			var pkt := ws.get_packet()
			var is_text := ws.was_string_packet()
			last_recv_at = now
			if recv_from < 0.0:
				recv_from = now
			recv_bytes += pkt.size()
			if not is_text:
				recv_packed += 1
			var text := unpack(pkt, is_text)
			if rec != null:
				rec.store_line("%.1f\t%s" % [now, text])
			pending = _take(text, now, pending)
			if stopped != "":
				return
		_flush(pending)
		if now >= ping_at:
			send(meter.ping(now))
			ping_at = now + C.NET_PING_MS
		# 쌓인 패킷을 다 읽은 뒤에 봄 (프레임이 멈췄다 풀리면 밀린 패킷이 먼저 읽혀 침묵이 아님)
		if silent(now, last_recv_at, meter.slack(now)):
			_drop_silent(now)
	elif st == WebSocketPeer.STATE_CONNECTING:
		if connect_stuck(now, connect_at, meter.slack(now)):
			_drop_stuck(now)
	elif st == WebSocketPeer.STATE_CLOSED:
		if was_open:
			var code := ws.get_close_code()
			var why := ws.get_close_reason()
			_lost(now, lost_reason(code, why))
			# 서버 틈 (NET_SHUTDOWN_CLOSE_GAP_MS) 동안 한 번도 poll 못 하면 (창 끌기·로딩·백그라운드 탭) left 와 닫기가 한 poll 에 와서
			# 소켓이 바로 CLOSED — left 는 못 읽음. 그래도 방은 비우게 Store 에 알림 (사이클 5 리뷰 F2)
			if is_shutdown(code, why):
				server_shutdown.emit()
		elif not ever_open and tries == 0 and not reconnecting:
			_lost(now, LOST_CLOSED)
		if reconnecting and now >= retry_at:
			if tries >= C.NET_RECONNECT_TRIES:
				reconnecting = false
				_set_status("다시 연결하지 못했습니다. 방을 연 친구에게 새 링크를 받아 들어오세요.")
				gave_up.emit()
				return
			tries += 1
			retry_at = now + C.NET_RECONNECT_MS
			_set_status("%s — 다시 연결 중 (%d/%d)" % [lost, tries, int(C.NET_RECONNECT_TRIES)])
			_dial(now)


# 끊김 → 다시 붙기 시작 (why: 끊긴 까닭 글 LOST_*)
func _lost(now: float, why: String) -> void:
	was_open = false
	if off_since == null:
		off_since = now
	reconnecting = true
	retry_at = now + C.NET_RECONNECT_MS
	last_recv_at = null
	lost = why
	closed.emit()
	_set_status("%s — 다시 연결 중" % why)


# 지금 소켓을 인사 없이 바로 버림 (음수 코드 = 닫기 프레임 안 보냄 — 받을 서버가 멈춰 있음). 그래도 CLOSED 가 아니면 새 소켓으로 바꿈
func _discard() -> void:
	ws.close(-1)
	if ws.get_ready_state() != WebSocketPeer.STATE_CLOSED:
		ws = WebSocketPeer.new() # 새 소켓은 STATE_CLOSED → 다음 프레임부터 CLOSED 갈래
	connect_at = null


# 열려 있는데 조용한 소켓: 버리고 끊긴 것과 같은 길로 다시 붙음
func _drop_silent(now: float) -> void:
	_discard()
	_lost(now, LOST_SILENT)


# 붙어 보기가 CONNECT_MS 넘게 매달린 소켓: 버리고 다음 시도로. 다시 붙는 중이면 다음 프레임의 CLOSED 갈래가 횟수를 올려 다음 시도
# (다 쓰면 gave_up), 처음 접속이면 끊긴 것과 같은 길로 다시 붙기 시작. 상태 글은 '서버 응답 없음'
func _drop_stuck(now: float) -> void:
	_discard()
	if reconnecting:
		lost = LOST_SILENT
	else:
		_lost(now, LOST_SILENT)


# 다시 붙어 보기를 처음부터 (메뉴에서 눌렀는데 연결이 없을 때): 횟수를 되돌리고, 포기한 뒤거나 붙어 보기가 매달려 있으면
# (NET_RECONNECT_MS 넘게 CONNECTING — retry_drops, 그 소켓은 버림) 바로 다시 시작. 그보다 젊은 붙어 보기는 그대로 두고 횟수만
# (CONNECT_MS 넘게 매달리면 어차피 프레임의 connect_stuck 이 버림)
func retry() -> void:
	if url == "" or stopped != "" or is_open():
		return
	tries = 0
	var now := now_ms()
	var hung := ws.get_ready_state() == WebSocketPeer.STATE_CONNECTING and retry_drops(now, connect_at, meter.slack(now))
	if hung:
		_discard()
	if hung or (not reconnecting and ws.get_ready_state() == WebSocketPeer.STATE_CLOSED):
		reconnecting = true
		retry_at = now
		_set_status("%s — 다시 연결 중" % lost)


# 자동 확인 (--auto) 이 끝날 때 받은 양 한 줄: 스냅샷 묶음이 실제로 줄였는지 헤드리스 로그로 봄
func recv_line() -> String:
	var secs := maxf((now_ms() - recv_from) / 1000.0, 0.001) if recv_from >= 0.0 else 0.0
	var rate := recv_bytes / 1024.0 / secs if secs > 0.0 else 0.0
	return "[net] 받은 %.0fKB/s (스냅샷 %d개, gzip %s)" % [rate, recv_states, "켬" if recv_packed > 0 else "끔"]


func _exit_tree() -> void:
	if local_pid > 0 and OS.is_process_running(local_pid): # '내 PC에서 열기' 로 켠 서버는 게임과 같이 끔
		OS.kill(local_pid)
	if recv_log:
		print(recv_line())


# 받은 글자 하나: 스냅샷은 pending 에 모으고 (프레임 끝에 _flush), 다른 메시지는 그 앞 스냅샷을 먼저 내보낸 뒤 바로. 돌려주는 값 = 새 pending
func _take(text: String, now: float, pending: Array) -> Array:
	var _pj := Prof.now()
	var m = JSON.parse_string(text)
	Prof.add("net ·JSON 파싱", _pj)
	if typeof(m) != TYPE_DICTIONARY:
		return pending
	m["recvAt"] = now
	if replay.is_empty(): # 약속 번호: welcome 에 적힌 번호가 다르거나, 만화 판인데 번호가 없으면 (번호가 생기기 전 서버) 멈춤
		if m.get("type") == "welcome":
			proto = m.get("proto")
		if (proto != null and int(proto) != PROTO) or (proto == null and m.get("type") == "state" and m.get("comic", false) == true):
			_stop_outdated(int(proto) if proto != null else 0)
			return []
	if m.get("type") == "pong":
		meter.on_pong(m, now)
		_emit(m)
	elif m.get("type") == "state":
		if Store.in_room(): # 나간 직후 늦게 온 스냅샷은 안 셈 (세면 메뉴에서 '끊김' 이 계속 늘어남)
			meter.on_state(now)
		recv_states += 1
		pending.append(m)
	else:
		_flush(pending)
		pending = []
		_emit(m)
	return pending


func _emit(m: Dictionary) -> void:
	var _pe := Prof.now()
	message.emit(m)
	Prof.add("net ·메시지 처리 (store·신호 받는 쪽 전부)", _pe)


# 쌓인 스냅샷: 마지막 것 말고는 light (store 가 state 신호 없이 보간 버퍼·격자·이벤트만)
func _flush(list: Array) -> void:
	for i in list.size():
		if i < list.size() - 1:
			list[i]["_light"] = true
		_emit(list[i])
	if Prof.on and not list.is_empty():
		Prof.add_us("net ·받은 스냅샷 수", 1000 * list.size()) # ms 자리에 '개' (1000µs = 1)


# 접속 상태 표시 (client/net.js draw 글자 그대로): "핑 12ms" (+ 서버 느림), 알림 글. 다시 붙는 중이면 지난 핑 대신 "연결 끊김 · 다시 연결 중 3" (시도 횟수).
# 첫 시도 전 (tries 0 — 끊긴 직후 NET_RECONNECT_MS 동안·처음 접속 실패) 엔 숫자 없이 (상태 글 '… — 다시 연결 중' 과 같게, '… 0' 이 안 보이게)
func ping_text() -> String:
	if reconnecting:
		return "연결 끊김 · 다시 연결 중" + (" %d" % tries if tries > 0 else "")
	return "핑 " + ping_value()


# 핑 값만 ('핑 ' 앞머리 없이 — 성능 판 perf.gd 가 '핑 …' 을 다시 붙임): "12ms" (+ 서버 느림), 다시 붙는 중이면 PING_LOST
# (예전엔 perf 가 ping_text 에서 '핑 ' 을 지워 '핑 연결 끊김 · 다시 연결 중 3' 이 됐음)
func ping_value() -> String:
	if reconnecting:
		return PING_LOST
	var v := meter.view(now_ms())
	return "%s%s" % [v.ping, (" · 서버 %dms" % v.server) if v.server >= C.NET_SERVER_SLOW_MS else ""]


func warn_text() -> String:
	var v := meter.view(now_ms())
	return v.warn if v.warn != null else ""


# 시험용: 연결을 일부러 끊음 (재접속 확인)
func drop_for_test() -> void:
	ws.close()
