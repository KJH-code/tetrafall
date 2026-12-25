using System.Diagnostics;
using System.Net.WebSockets;
using System.Text;
using Tetrafall.Core;
using Tetrafall.Server;

// Tetrafall C# 서버 (server/index.js 자리): 정적 파일 (기존 JS 화면 client/·shared/·three.js) + WebSocket + 고정 틱 게임 루프.
// 실행: dotnet run --project godot/server/src/Tetrafall.Server   (포트: 환경 변수 PORT, 없으면 C.PORT = 3000)
//   --online (또는 TF_ONLINE=1): Cloudflare 터널도 켜서 친구용 https 주소 (Tunnel.cs, node 필요 없음)
// 배포 폴더 (tools/package.mjs zip): 서버 exe 옆 web/ 를 /play/ 로, / 는 /play/ 로 넘겨줌 (JS 화면 없음)
// 멈춘·밀린 접속 끊기: Ping 에 Pong 이 안 오거나 (C.NET_KEEPALIVE_MS + C.NET_KEEPALIVE_TIMEOUT_MS, 약 20~25초) 보내기 줄이 C.NET_SEND_QUEUE_MAX 를 넘으면
//   그 접속만 끊고 콘솔에 "접속 N 끊음: …" 한 줄 (서버를 끄는 중에 끊긴 접속은 안 찍음) → 예전 끊김 흐름 (자리 유지 + 봇 대리 + 토큰 복귀). 테스트용 환경 변수 TF_KEEPALIVE_MS·TF_KEEPALIVE_TIMEOUT_MS (양의 정수 ms)
// 스레드: WebSocket 받기·보내기는 비동기, 게임(Rooms·Game)은 루프 스레드 하나에서만 (받은 메시지는 inbox 로 넘김) → JS 처럼 잠금 없음
// 도배 막기 (ServerGuard.cs): 받는 순간 접속마다 개수·푼 크기를 세고 넘으면 그 접속만 끊음 (닫기 1008 "too many messages", 그 주소는 잠깐 새 접속도 503). 줄은 접속마다 하나, 한 바퀴에 처리하는 양에 상한
// 끄기 (SIGTERM·Ctrl+C): ApplicationStopping 이 inbox 로 Rooms.Shutdown (방 로그 '[서버 종료]' + 방 안 접속에 left '서버를 껐습니다 — …', 그 뒤 들어가기는 joinError)
//   + 접속마다 WsSocket.Bye (줄을 다 보내고 C.NET_SHUTDOWN_CLOSE_GAP_MS 뒤 닫기 1001 → 고도 클라 '서버가 꺼짐') 를 넘기고 최대 C.NET_SHUTDOWN_WAIT_MS 기다려 콘솔 '서버 끄는 중: …' 한 줄.
//   닫기에 답 없는 접속은 종료 대기 C.NET_SHUTDOWN_MS (Kestrel 기본 30초 대신 3초) 뒤 Abort → 약 3초 안에 꺼짐.
// 늘 켜진 서버 (deploy/, docs/remake/server.md) 환경 변수: TF_BIND (듣는 주소, 기본 0.0.0.0 — 설치판은 127.0.0.1 이고 앞의 Caddy 가 https),
//   TF_TRUST_PROXY=1 (이 PC 에서 온 X-Forwarded-For 만 믿음, --online 이면 저절로), TF_MAX_CONN=64·TF_MAX_CONN_IP=12 (넘으면 503 {"error":"full"}),
//   TF_MAX_ROOMS_IP=3 (주소 하나가 연 방 수, 연습까지 합치면 6 — Rooms.cs), TF_LOG_MAX_FILES=2000·TF_LOG_MAX_MB=200 (방 기록, 넘으면 오래된 것부터 지움 — RoomLog.cs),
//   TF_PUBLIC_URL (방 링크 앞머리 https://…), TF_VOICE_DIR (친구 목소리 폴더, VoiceDir.cs). GET /health = 살아 있나 + 켜진 판 (exe 옆 version.json)
//   --online 이면 터널 (cloudflared) 은 그 뒤 ApplicationStopped 에서 끔 — 터널로 붙은 사람도 left + 1001 을 받게 (StartTunnel). 끄기 시작 때는 다시 켜지 않음 표시만

if (args.Length > 0 && args[0] == "load") Environment.Exit(LoadBench.Run(args)); // 서버 부하 재기 (tools/load.mjs 와 나란히)
var root = FindRepoRoot();
bool jsClient = StaticFiles.HasJsClient(root);
bool online = args.Contains("--online") || Environment.GetEnvironmentVariable("TF_ONLINE") == "1";
var envPort = Environment.GetEnvironmentVariable("PORT");
int port = int.TryParse(envPort, out var ep) && ep >= 0 ? ep : (int)C.PORT;
var logDir = Environment.GetEnvironmentVariable("TF_LOG_DIR") is { Length: > 0 } ld ? ld : Path.Combine(root, "logs");
var runDir = Path.Combine(logDir, FileRoomLog.FileStamp(DateTime.Now));
static string Stamp() => FileRoomLog.Stamp(DateTime.Now);

var inbox = new Inbox();
var logs = new LogKeeper(logDir, ServerEnv.Int("TF_LOG_MAX_FILES", Guard.LOG_MAX_FILES), ServerEnv.Int("TF_LOG_MAX_MB", Guard.LOG_MAX_MB) * 1024L * 1024, m => Console.WriteLine($"[{Stamp()}] {m}"));
logs.Kick();
bool comic = Environment.GetEnvironmentVariable("TF_CLASSIC") != "1"; // 만화 판 (매치 + 카드 + 날아가기). TF_CLASSIC=1 이면 예전 방
Console.WriteLine(comic ? "만화 판: 매치 + 카드 (TF_CLASSIC=1 이면 예전 판)" : "예전 판 (TF_CLASSIC=1)");
var rooms = new Rooms(
    openLog: code => { logs.Kick(); return new FileRoomLog(runDir, code); },
    serverLog: m => Console.WriteLine($"[{Stamp()}] {m}"),
    countdownMs: C.ROUND_COUNTDOWN_MS,
    tune: ServerBalance.FromEnv(Environment.GetEnvironmentVariable("TF_BALANCE"), m => Console.WriteLine(comic ? $"{m} — 튜토리얼 방만 (만화 판 대전·연습은 안 씀)" : m)),
    comic: comic,
    maxRoomsIp: ServerEnv.Int("TF_MAX_ROOMS_IP", Guard.MAX_ROOMS_IP));

if (Environment.GetEnvironmentVariable("TF_PUBLIC_URL") is { Length: > 0 } pub && !rooms.SetPublicUrl(pub)) Console.WriteLine($"TF_PUBLIC_URL 이 https 주소가 아니라 안 씀: {pub}");
bool trustProxy = online || Environment.GetEnvironmentVariable("TF_TRUST_PROXY") == "1"; // --online 의 cloudflared 도 이 PC 에서 붙음
var gate = new ConnGate(ServerEnv.Int("TF_MAX_CONN", ConnGate.MAX), ServerEnv.Int("TF_MAX_CONN_IP", ConnGate.MAX_IP));
var voices = new VoiceDir(Environment.GetEnvironmentVariable("TF_VOICE_DIR") is { Length: > 0 } vd ? vd : Path.Combine(root, "voice"), m => Console.WriteLine($"[{Stamp()}] {m}"));
var (tag, commit) = ServerEnv.Version(AppContext.BaseDirectory);
var up = Stopwatch.StartNew();

var builder = WebApplication.CreateSlimBuilder(args);
var bind = ServerEnv.Bind(Environment.GetEnvironmentVariable("TF_BIND"));
builder.WebHost.UseUrls($"http://{(bind.AddressFamily == System.Net.Sockets.AddressFamily.InterNetworkV6 ? $"[{bind}]" : bind)}:{port}");
builder.Logging.SetMinimumLevel(LogLevel.Warning);
builder.Services.Configure<HostOptions>(o => o.ShutdownTimeout = TimeSpan.FromMilliseconds(C.NET_SHUTDOWN_MS)); // 끄기 대기 (머리 주석)
var app = builder.Build();
var keepAlive = WsSocket.KeepAlive();
app.Use(next => ctx =>
{
    if (ctx.Features.Get<Microsoft.AspNetCore.Http.Features.IHttpUpgradeFeature>() is { IsUpgradableRequest: true } u) ctx.Features.Set<Microsoft.AspNetCore.Http.Features.IHttpUpgradeFeature>(new TapUpgrade(u, () => up.Elapsed.TotalMilliseconds));
    return next(ctx);
});
app.UseWebSockets(new WebSocketOptions { KeepAliveInterval = keepAlive.interval, KeepAliveTimeout = keepAlive.timeout });

app.Run(async ctx =>
{
    if (ctx.WebSockets.IsWebSocketRequest)
    {
        // 스냅샷 압축 (permessage-deflate, 문맥 안 들고 있음 — index.js 와 같음). 작은 메시지는 안 누름 (WsSocket)
        // ?pack=gzip (고도 PC 클라): 고도 WebSocketPeer 는 permessage-deflate 를 못 써서 큰 메시지를 gzip 바이너리로 (WsSocket). 브라우저는 쿼리 없이 예전 그대로
        bool packed = ctx.Request.Query["pack"] == "gzip";
        var ip = ConnGate.ClientIp(ctx.Connection.RemoteIpAddress, ctx.Request.Headers["X-Forwarded-For"], trustProxy);
        if (!gate.Enter(ip))
        {
            if (!gate.Banned(ip)) Console.WriteLine($"[{Stamp()}] 접속 한도를 넘어 거절 (지금 {gate.Total}개)"); // 주소는 안 남김. 도배로 끊은 주소가 자꾸 두드리는 것은 안 적음
            await Json(ctx, 503, "{\"error\":\"full\"}");
            return;
        }
        try
        {
            using var ws = await ctx.WebSockets.AcceptWebSocketAsync(new WebSocketAcceptContext { DangerousEnableCompression = true, DisableServerContextTakeover = true });
            await Serve(ws, packed, ip, ((TapUpgrade)ctx.Features.Get<Microsoft.AspNetCore.Http.Features.IHttpUpgradeFeature>()!).tap!);
        }
        finally { gate.Leave(ip); }
        return;
    }
    // 잘못된 % 인코딩 주소는 400 (JS decodeURIComponent 처럼 엄격하게, Kestrel 이 풀기 전 주소로)
    var raw = ctx.Features.Get<Microsoft.AspNetCore.Http.Features.IHttpRequestFeature>()?.RawTarget ?? ctx.Request.Path.Value ?? "/";
    var path = StaticFiles.StrictDecode(raw.Split('?', 2)[0]);
    if (path == null) { ctx.Response.StatusCode = 400; await ctx.Response.WriteAsync("bad request"); return; }
    if (path == "/health")
    {
        var health = await AskLoop(() => rooms.Health(tag, commit, up.Elapsed.TotalSeconds));
        await Json(ctx, health != null ? 200 : 503, health ?? "{\"ok\":false}"); // 게임 루프가 답해야 ok (멈춘 서버를 알아챔)
        return;
    }
    if (path == VoiceDir.PREFIX + "list.json") { await Json(ctx, 200, voices.ListJson()); return; }
    if (path.StartsWith(VoiceDir.PREFIX))
    {
        if (voices.Find(path) is not { } vf) { ctx.Response.StatusCode = 404; await ctx.Response.WriteAsync("not found"); return; }
        ctx.Response.ContentType = VoiceDir.Mime(vf);
        ctx.Response.Headers.XContentTypeOptions = "nosniff";
        await SendTagged(ctx, vf);
        return;
    }
    if (StaticFiles.Redirect(path, raw, jsClient) is string to) { ctx.Response.StatusCode = path == "/play" ? 301 : 302; ctx.Response.Headers.Location = to; return; } // / → /play/ (배포 폴더) 는 302: 브라우저가 기억하지 않게
    var file = StaticFiles.Resolve(root, path);
    if (file == null) { ctx.Response.StatusCode = 403; await ctx.Response.WriteAsync("forbidden"); return; }
    if (!File.Exists(file)) { ctx.Response.StatusCode = 404; await ctx.Response.WriteAsync("not found"); return; }
    ctx.Response.ContentType = StaticFiles.Mime(file); // 형식은 날것 파일 이름으로 (.wasm.br 이어도 application/wasm)
    var (send, encoding) = StaticFiles.Precompressed(file, ctx.Request.Headers.AcceptEncoding);
    if (encoding != null || File.Exists(file + ".br") || File.Exists(file + ".gz")) ctx.Response.Headers.Vary = "Accept-Encoding";
    if (encoding != null) ctx.Response.Headers.ContentEncoding = encoding;
    await SendTagged(ctx, send);
});

static async Task Json(HttpContext ctx, int status, string body)
{
    ctx.Response.StatusCode = status;
    ctx.Response.ContentType = "application/json; charset=utf-8";
    ctx.Response.Headers.CacheControl = "no-store";
    await ctx.Response.WriteAsync(body);
}

// 파일 하나: ETag 를 붙이고, 브라우저가 가진 것과 같으면 304 (본문 없음). no-cache = 가지고 있되 쓸 때마다 물어봄
static async Task SendTagged(HttpContext ctx, string file)
{
    var etag = StaticFiles.ETag(file);
    ctx.Response.Headers.ETag = etag;
    ctx.Response.Headers.CacheControl = "no-cache";
    if (StaticFiles.Matches(ctx.Request.Headers.IfNoneMatch, etag))
    {
        ctx.Response.StatusCode = 304;
        ctx.Response.ContentType = null;
        ctx.Response.Headers.ContentEncoding = default;
        return;
    }
    await ctx.Response.SendFileAsync(file);
}

// 게임 루프 스레드에서 f 를 돌린 답. ServerEnv.LOOP_ANSWER_MS 안에 답이 없으면 null
async Task<string?> AskLoop(Func<string> f)
{
    var done = new TaskCompletionSource<string?>(TaskCreationOptions.RunContinuationsAsynchronously);
    inbox.Post(() => { try { done.SetResult(f()); } catch (Exception e) { done.SetResult(null); Console.Error.WriteLine($"[{Stamp()}] /health 오류: {e.Message}"); } });
    return await Task.WhenAny(done.Task, Task.Delay(ServerEnv.LOOP_ANSWER_MS)) == done.Task ? await done.Task : null;
}

async Task Serve(WebSocket ws, bool packed, string? ip, FrameTap tap)
{
    var sock = new WsSocket(ws, packed);
    var lane = new Inbox.Lane();
    var ready = new TaskCompletionSource<Conn>(TaskCreationOptions.RunContinuationsAsynchronously); // 이어지는 받기 루프가 게임 루프 스레드에서 돌지 않게
    inbox.Post(lane, () => ready.SetResult(sock.Join(rooms, ip))); // 끄기 시작 뒤 붙은 접속은 방 목록만 보내고 닫기 1001 (WsSocket.Join)
    var conn = await ready.Task;
    var sendLoop = sock.RunSendLoop();
    var buf = new byte[8192];
    var msg = new MemoryStream();
    string? dropped = null; // 서버가 먼저 끊은 이유 (있을 때만 콘솔 한 줄)
    Task? kick = null;
    void Kick(WebSocketCloseStatus code, string why)
    {
        sock.Kick(code, why);
        kick ??= sock.KickEnd(sendLoop);
    }
    void Flood()
    {
        dropped = "너무 많이 보냄";
        gate.Ban(ip);
        Kick(WebSocketCloseStatus.PolicyViolation, "too many messages");
    }
    tap.Over = Flood; // 프레임 수 (핑·빈 조각까지)
    try
    {
        while (ws.State == WebSocketState.Open)
        {
            var r = await ws.ReceiveAsync(buf, CancellationToken.None);
            if (r.MessageType == WebSocketMessageType.Close) break;
            if (!tap.Meter.Bytes(r.Count)) { Flood(); break; } // 줄에 넣기 전, 압축을 푼 크기로
            msg.Write(buf, 0, r.Count);
            if (msg.Length > C.NET_MAX_PAYLOAD_BYTES)
            {
                Console.WriteLine($"[{Stamp()}] 접속 {conn.id} 소켓 오류: 메시지가 너무 큼");
                Kick(WebSocketCloseStatus.MessageTooBig, "too big");
                break;
            }
            if (!r.EndOfMessage) continue;
            int size = (int)msg.Length;
            var text = r.MessageType == WebSocketMessageType.Text ? Encoding.UTF8.GetString(msg.GetBuffer(), 0, size) : null;
            msg.SetLength(0);
            if (text != null && !inbox.Post(lane, size, () => rooms.MessageText(conn, text))) { Flood(); break; }
        }
    }
    catch (WebSocketException) { } // 보통 닫힘 (상대가 끊음): 조용히
    catch (OperationCanceledException) { dropped ??= WsSocket.CanceledReason(app.Lifetime.ApplicationStopping.IsCancellationRequested); } // keepalive 시간 초과로 Abort 된 소켓 (ConnectionAbortedException 도 이 계열). 서버를 끄는 중이면 안 찍음
    catch (IOException) { }
    finally
    {
        sock.Closed();
        dropped = sock.DropReason ?? dropped; // 보내기 줄 상한으로 끊은 것이면 그 이유
        if (dropped != null) Console.WriteLine($"[{Stamp()}] 접속 {conn.id} 끊음: {dropped}");
        if (kick != null) inbox.Clear(lane);
        inbox.Post(lane, () => rooms.Disconnect(conn));
        if (kick != null) await kick;
        await sendLoop;
    }
}

// godot/server/tools/online-cs.mjs (npm run online 의 C# 판) 이 터널 주소를 찾으면 표준 입력 한 줄로 알려 줌: {"type":"publicUrl","url":"https://…"}
// (JS 서버는 node IPC 로 받음 — C# 은 표준 입력) → 대기실 "링크 복사" 가 터널 주소로
if (Environment.GetEnvironmentVariable("TF_STDIN_CONTROL") == "1")
{
    new Thread(() =>
    {
        for (string? line; (line = Console.In.ReadLine()) != null;)
        {
            try
            {
                using var d = System.Text.Json.JsonDocument.Parse(line);
                var m = d.RootElement;
                if (m.ValueKind == System.Text.Json.JsonValueKind.Object && Tetrafall.Core.Js.JsValue.AsString(Tetrafall.Core.Js.JsValue.Field(m, "type")) == "publicUrl")
                {
                    var url = Tetrafall.Core.Js.JsValue.AsString(Tetrafall.Core.Js.JsValue.Field(m, "url"));
                    inbox.Post(() => { if (rooms.SetPublicUrl(url)) Console.WriteLine($"친구용 주소: {url}"); });
                }
            }
            catch (System.Text.Json.JsonException) { }
        }
    }) { IsBackground = true, Name = "stdin-control" }.Start();
}

// 서버 끄기 (머리 주석): 게임 상태는 루프 스레드만 만지니 inbox 로 넘기고, 신호 받은 스레드는 최대 C.NET_SHUTDOWN_WAIT_MS 기다림
app.Lifetime.ApplicationStopping.Register(() =>
{
    var done = new ManualResetEventSlim();
    (int rooms, int conns) shut = (0, 0);
    inbox.Post(() =>
    {
        try
        {
            int n = rooms.Shutdown();
            foreach (var c in rooms.conns) (c.ws as WsSocket)?.Bye();
            shut = (n, rooms.conns.Count);
        }
        finally { done.Set(); }
    });
    if (done.Wait(TimeSpan.FromMilliseconds(C.NET_SHUTDOWN_WAIT_MS))) Console.WriteLine($"[{Stamp()}] 서버 끄는 중: 방 {shut.rooms}개 닫음 · 접속 {shut.conns}개");
    else Console.WriteLine($"[{Stamp()}] 서버 끄는 중: 게임 루프가 {C.NET_SHUTDOWN_WAIT_MS}ms 안에 답이 없어 그대로 끔 (남은 접속은 {C.NET_SHUTDOWN_MS}ms 뒤 끊김)");
});

// 고정 틱 루프 (index.js 와 같음: 누적 시간으로 보정, 한 번에 최대 5틱, 너무 밀리면 버림)
var loop = new Thread(() =>
{
    double TICK_MS = 1000 / C.TICK_RATE;
    var sw = Stopwatch.StartNew();
    double last = sw.Elapsed.TotalMilliseconds, acc = 0, nextList = 0;
    for (; ; )
    {
        try
        {
            inbox.Drain();
            double now = sw.Elapsed.TotalMilliseconds;
            acc += now - last;
            last = now;
            int steps = 0;
            double behind = Math.Max(0, acc - TICK_MS);
            while (acc >= TICK_MS && steps < 5)
            {
                rooms.Tick(TICK_MS);
                acc -= TICK_MS;
                steps++;
            }
            if (acc > TICK_MS * 5) acc = 0;
            rooms.NoteTick(sw.Elapsed.TotalMilliseconds - now, behind);
            if (steps > 0) rooms.Broadcast();
            if (now >= nextList)
            {
                rooms.BroadcastList();
                nextList = now + C.ROOM_LIST_MS;
            }
        }
        catch (Exception err)
        {
            Console.Error.WriteLine($"[{Stamp()}] 틱 루프 오류 (서버는 계속): {err}");
        }
        Thread.Sleep(1); // 1ms 마다 inbox·시계 확인 (틱은 위 누적 시간으로)
    }
}) { IsBackground = true, Name = "game-loop" };
loop.Start();

app.Start(); // 포트 0 이면 운영체제가 빈 포트를 고름 (테스트) → 실제 포트를 시작 줄에
port = new Uri(app.Urls.First()).Port;
Console.WriteLine($"Tetrafall C# 서버 실행 중 (포트 {port}, 틱 {C.TICK_RATE}Hz, 방 최대 {C.ROOM_MAX}개)");
Console.WriteLine($"이 PC에서:        http://localhost:{port}");
if (System.Net.IPAddress.IsLoopback(bind)) Console.WriteLine($"듣는 주소: {bind} (이 PC 안에서만 — 밖에서는 앞의 https 를 거쳐서)");
else
{
    // 브라우저는 https 나 자기 PC (localhost) 에서만 고도 웹을 켬 → 이 주소를 http 로 알려 줘도 친구 브라우저에서는 안 열리니 PC 판이 붙을 ws 주소로
    foreach (var ni in System.Net.NetworkInformation.NetworkInterface.GetAllNetworkInterfaces())
    {
        if (ni.OperationalStatus != System.Net.NetworkInformation.OperationalStatus.Up) continue;
        foreach (var a in ni.GetIPProperties().UnicastAddresses)
            if (a.Address.AddressFamily == System.Net.Sockets.AddressFamily.InterNetwork && !System.Net.IPAddress.IsLoopback(a.Address)) Console.WriteLine($"PC 판으로 붙을 주소 ({ni.Name}): ws://{a.Address}:{port}");
    }
    // 옆에 그 파일이 있을 때만 (묶음 win·linux-x64). 레포의 online-cs.mjs 는 터널을 바깥에서 켜고 arm64 묶음엔 start.sh 뿐이라 이 줄이 틀림
    if (!online && new[] { "bat", "sh" }.Any(x => File.Exists(Path.Combine(AppContext.BaseDirectory, "start-online." + x)))) Console.WriteLine("브라우저로 들어올 친구가 있으면 (같은 와이파이여도) 이 창을 닫고 start-online 을 켜세요. https 주소가 나옵니다");
}
Console.WriteLine($"화면 파일: {root}{(jsClient ? "" : " (고도 웹 빌드만: / → /play/)")}");
if (!Directory.Exists(StaticFiles.WebDir(root))) Console.WriteLine($"고도 웹 빌드가 없음 ({StaticFiles.WebDir(root)}) — /play/ 는 404, PC 클라는 그대로 붙음");
Console.WriteLine($"로그: {Path.GetRelativePath(root, runDir)}/ 에 방마다 파일{(jsClient ? " (요약: npm run stats)" : "")}");
if (jsClient && !Directory.Exists(Path.Combine(root, "node_modules", "cannon-es"))) Console.WriteLine("⚠ cannon-es 가 없음 → 몸 래그돌이 꺼짐. 레포 폴더에서 npm install 을 한 번 해 주세요 (Windows PowerShell 은 npm.cmd install)"); // index.js 와 같은 경고
if (online) StartTunnel();
app.WaitForShutdown();

// --online: cloudflared 를 서버가 직접 켜고 지킴 (tools/online.js TunnelKeeper 와 같은 흐름). 서버가 꺼지면 cloudflared 도 끔
void StartTunnel()
{
    var exe = CloudflaredProc.Find();
    var page = jsClient ? "/" : "/play/";
    TunnelKeeper? keeper = null;
    keeper = new TunnelKeeper
    {
        SpawnTunnel = () =>
        {
            var c = CloudflaredProc.Start(exe, port);
            if (c == null) Console.WriteLine($"\n{TunnelProbe.INSTALL}");
            return c;
        },
        Probe = url => TunnelProbe.Check(url, page),
        OnStatus = (kind, text, output) =>
        {
            Console.WriteLine($"[터널] {text}");
            if (kind == "give-up" && output != null) Console.WriteLine(output.Length > 800 ? output[^800..] : output);
        },
        OnReady = url =>
        {
            inbox.Post(() => rooms.SetPublicUrl(url));
            Console.WriteLine(TunnelProbe.Banner(url, TunnelProbe.Copy(url)));
        },
    };
    // 터널은 맨 나중에 끔 (ApplicationStopped = Kestrel 이 접속을 다 닫았거나 종료 대기 C.NET_SHUTDOWN_MS 가 지난 뒤): 터널로 붙은 사람도
    // left + 닫기 1001 (Bye 의 틈 C.NET_SHUTDOWN_CLOSE_GAP_MS 뒤) 을 받고 끊김. ApplicationStopping 에서 끄면 (등록 반대 순서라 끄기 콜백보다 먼저 돎)
    // 터널이 바로 죽어 그 사람들은 1006 으로 끊겼음 (사이클 5 리뷰 F1, ShutdownTests). ProcessExit 는 그 뒤 (Main 이 끝날 때) — 두 번 불려도 됨.
    // 다만 끄는 동안 (최대 약 C.NET_SHUTDOWN_MS) cloudflared 가 먼저 꺼지면 (터미널 Ctrl+C 는 cloudflared 에도 감) 지키기가 '다시 켭니다' 로 새로 켰음
    // → ApplicationStopping 에서 다시 켜지 않음 표시만 (NoRestart, 프로세스는 안 죽임 — 사이클 5 수정 리뷰 2). 이 등록이 끄기 콜백보다 나중이라 먼저 돎
    app.Lifetime.ApplicationStopping.Register(() => keeper.NoRestart());
    app.Lifetime.ApplicationStopped.Register(() => keeper.Stop());
    AppDomain.CurrentDomain.ProcessExit += (_, _) => keeper.Stop();
    _ = Task.Run(keeper.Run);
}

static string FindRepoRoot()
{
    var env = Environment.GetEnvironmentVariable("TF_ROOT");
    if (!string.IsNullOrEmpty(env)) return Path.GetFullPath(env);
    var exeDir = Path.TrimEndingDirectorySeparator(Path.GetFullPath(AppContext.BaseDirectory));
    if (File.Exists(Path.Combine(exeDir, "web", "index.html"))) return exeDir; // 배포 폴더 먼저
    foreach (var start in new[] { Directory.GetCurrentDirectory(), AppContext.BaseDirectory })
    {
        for (var d = new DirectoryInfo(start); d != null; d = d.Parent)
            if (File.Exists(Path.Combine(d.FullName, "client", "index.html")) && File.Exists(Path.Combine(d.FullName, "shared", "config.js"))) return d.FullName;
    }
    // 배포 폴더: 서버 exe 옆 (web/ 고도 웹 빌드). 없어도 웹소켓 서버는 뜸 (PC 클라용)
    return exeDir;
}

namespace Tetrafall.Server
{
    // 환경 변수 읽기 (늘 켜진 서버 설정은 /etc/tetrafall.env)
    public static class ServerEnv
    {
        public const int LOOP_ANSWER_MS = 2000; // /health 가 게임 루프의 답을 기다리는 시간

        // 양의 정수가 아니면 기본값
        public static int Int(string name, int fallback) => int.TryParse(Environment.GetEnvironmentVariable(name), out var n) && n > 0 ? n : fallback;

        // 듣는 주소. 안 적으면 어디서나 (0.0.0.0, 같은 Wi-Fi 친구), 잘못 적었으면 좁은 쪽 (이 PC 만)
        public static System.Net.IPAddress Bind(string? v) =>
            string.IsNullOrWhiteSpace(v) ? System.Net.IPAddress.Any : System.Net.IPAddress.TryParse(v.Trim(), out var ip) ? ip : System.Net.IPAddress.Loopback;

        // 묶을 때 (tools/package.mjs) exe 옆에 둔 version.json {"tag","commit"}. 없으면 소스에서 돌린 것 ('dev')
        public static (string tag, string commit) Version(string exeDir)
        {
            try
            {
                using var d = System.Text.Json.JsonDocument.Parse(File.ReadAllText(Path.Combine(exeDir, "version.json")));
                return (d.RootElement.GetProperty("tag").GetString() ?? "dev", d.RootElement.GetProperty("commit").GetString() ?? "");
            }
            catch (Exception) { return ("dev", ""); }
        }
    }

    // 웹소켓 접속 수 상한: 모두 max, 한 주소 (IP) maxIp. 받기 전에 Enter, 끊기면 Leave
    public sealed class ConnGate(int max, int maxIp)
    {
        public const int MAX = 64, MAX_IP = 12;
        readonly Dictionary<string, int> byIp = new();
        readonly Dictionary<string, long> banned = new(); // 도배로 끊은 주소 → 다시 받는 때 (ms)
        int total;

        public int Total { get { lock (byIp) return total; } }

        // ip 가 null 이면 (이 PC 에서 직접) 전체 수만 셈
        public bool Enter(string? ip)
        {
            lock (byIp)
            {
                int n = ip == null ? 0 : byIp.GetValueOrDefault(ip);
                if (total >= max || n >= maxIp || Banned(ip)) return false;
                total++;
                if (ip != null) byIp[ip] = n + 1;
                return true;
            }
        }

        public void Leave(string? ip)
        {
            lock (byIp)
            {
                total--;
                if (ip != null && --byIp[ip] <= 0) byIp.Remove(ip);
            }
        }

        // 도배로 끊은 주소는 KICK_BAN_MS 동안 새 접속을 안 받음 (끊고 붙기를 되풀이해 또 도배하는 것 막기. 이미 붙어 있는 같은 집 사람은 그대로)
        public void Ban(string? ip)
        {
            if (ip != null) lock (byIp) banned[ip] = Environment.TickCount64 + (long)Guard.KICK_BAN_MS;
        }

        public bool Banned(string? ip)
        {
            lock (byIp)
            {
                long now = Environment.TickCount64;
                foreach (var old in banned.Where(b => b.Value <= now).Select(b => b.Key).ToList()) banned.Remove(old);
                return ip != null && banned.ContainsKey(ip);
            }
        }

        // 접속한 사람의 주소. X-Forwarded-For 는 이 PC (127.0.0.1 — Caddy·cloudflared) 에서 왔고 trustProxy 일 때만 믿고, 맨 뒤 것 (바로 앞 프록시가 붙인 것) 을 씀.
        // 이 PC 에서 직접 붙은 것은 null (주소별로 안 셈). IPv6 는 한 집이 /64 를 통째로 써서 앞 64비트만
        public static string? ClientIp(System.Net.IPAddress? remote, string? forwardedFor, bool trustProxy)
        {
            var ip = Plain(remote);
            if (ip != null && !System.Net.IPAddress.IsLoopback(ip)) return Key(ip);
            var last = (forwardedFor ?? "").Split(',')[^1].Trim();
            return trustProxy && System.Net.IPAddress.TryParse(last, out var f) && Plain(f) is { } real && !System.Net.IPAddress.IsLoopback(real) ? Key(real) : null;
        }

        static System.Net.IPAddress? Plain(System.Net.IPAddress? ip) => ip is { IsIPv4MappedToIPv6: true } ? ip.MapToIPv4() : ip;
        static string Key(System.Net.IPAddress ip) => ip.AddressFamily == System.Net.Sockets.AddressFamily.InterNetworkV6 ? Convert.ToHexString(ip.GetAddressBytes()[..8]) + "/64" : ip.ToString();
    }
}
