using System.Diagnostics;
using System.Net.Sockets;
using System.Net.WebSockets;
using System.Text;
using System.Text.Json;
using Tetrafall.Core;
using Tetrafall.Server;

namespace Tetrafall.Tests;

// 서버 지키기 (ServerGuard.cs·RoomLog.cs, 리뷰 2 의 2·8·9번): 도배 세기, 접속마다 줄, 주소마다 연 방 수, 방 기록 치우기
public class GuardTests
{
    // ---------- 보낸 양 ----------
    // 진짜 클라의 가장 바쁜 1초: 32개·4.3KB (ServerGuard.cs 머리 글)
    const int BUSY_FRAMES = 32, BUSY_BYTES = 4306;

    [Fact]
    public void Normal_client_never_hits_the_limit_even_after_a_long_stall()
    {
        double now = 0;
        var m = new InMeter(() => now);
        for (int s = 0; s < 600; s++, now += 1000) Assert.True(m.Frames(BUSY_FRAMES) && m.Bytes(BUSY_BYTES), $"{s}초");
        // 인터넷이 막혔다 풀려 1분 치가 한꺼번에 (응답 없는 접속은 25초면 끊기니 그 두 배가 넘음)
        now += 60000;
        Assert.True(m.Frames(BUSY_FRAMES * 60) && m.Bytes(BUSY_BYTES * 60));
        // 바쁜 클라의 다섯 배를 계속 보내도
        for (int s = 0; s < 60; s++, now += 1000) Assert.True(m.Frames(BUSY_FRAMES * 5) && m.Bytes(BUSY_BYTES * 5), $"다섯 배 {s}초");
    }

    [Fact]
    public void Flood_is_over_the_limit_by_count_or_by_bytes()
    {
        double now = 0;
        var m = new InMeter(() => now);
        Assert.True(m.Frames((int)Guard.IN_MSGS_BURST));
        Assert.False(m.Frames(1));
        now += 1000; // 1초 뒤 초당 몫만큼 다시
        Assert.True(m.Frames((int)Guard.IN_MSGS_PER_SEC - 1));
        Assert.False(m.Frames(3));
        var b = new InMeter(() => now);
        Assert.True(b.Bytes((int)Guard.IN_BYTES_BURST));
        Assert.False(b.Bytes(1));
        // 오래 가만히 있어도 한꺼번에 몫을 넘게 모이지 않음
        now += 3600_000;
        var c = new InMeter(() => now);
        now += 3600_000;
        Assert.False(c.Frames((int)Guard.IN_MSGS_BURST + 1));
    }

    static byte[] Frame(byte op, int len, bool mask = true)
    {
        var ms = new MemoryStream();
        ms.WriteByte(op);
        byte m = (byte)(mask ? 0x80 : 0);
        if (len < 126) ms.WriteByte((byte)(m | len));
        else if (len < 65536) ms.Write([(byte)(m | 126), (byte)(len >> 8), (byte)len]);
        else ms.Write([(byte)(m | 127), 0, 0, 0, 0, (byte)(len >> 24), (byte)(len >> 16), (byte)(len >> 8), (byte)len]);
        if (mask) ms.Write([1, 2, 3, 4]);
        ms.Write(Enumerable.Repeat((byte)0xff, len).ToArray()); // 알맹이가 머리로 읽히면 수가 틀어짐
        return ms.ToArray();
    }

    [Fact]
    public void Frame_tap_counts_every_frame_however_the_bytes_are_split()
    {
        // 글자·빈 조각·핑·2바이트 길이·8바이트 길이·가림 없는 것 = 7개
        var all = new[] { Frame(0x81, 5), Frame(0x01, 0), Frame(0x00, 0), Frame(0x89, 0), Frame(0x81, 300), Frame(0x82, 70000), Frame(0x8A, 125, mask: false) }.SelectMany(b => b).ToArray();
        foreach (int cut in new[] { 1, 2, 3, 7, 4096, all.Length })
        {
            var tap = new FrameTap(Stream.Null, new InMeter(() => 0));
            int n = 0;
            for (int i = 0; i < all.Length; i += cut) n += tap.Count(all.AsSpan(i, Math.Min(cut, all.Length - i)));
            Assert.Equal(7, n);
        }
    }

    // ---------- 줄 ----------
    [Fact]
    public void One_connection_with_a_thousand_messages_does_not_delay_another()
    {
        var box = new Inbox();
        Inbox.Lane bad = new(), good = new();
        var order = new List<string>();
        for (int i = 0; i < 1000; i++) Assert.True(box.Post(bad, 100, () => order.Add("도배")));
        Assert.True(box.Post(good, 100, () => order.Add("보통")));
        box.Post(good, () => order.Add("끊김"));
        box.Post(() => order.Add("서버 일"));
        box.Drain(max: 10, ms: 1000);
        Assert.Equal(new[] { "서버 일", "도배", "보통", "도배", "끊김", "도배" }, order.Take(6)); // 접속 안의 순서는 그대로, 접속끼리는 번갈아
        Assert.Equal(11, order.Count); // 한 바퀴에 접속 메시지 10개까지 + 서버 일
        // 끊은 접속이 쌓아 둔 것은 버림
        box.Clear(bad);
        order.Clear();
        box.Drain();
        Assert.Empty(order);
        Assert.Equal(0, box.Bytes);
    }

    [Fact]
    public void One_loop_stops_after_the_time_budget()
    {
        var box = new Inbox();
        var lane = new Inbox.Lane();
        int n = 0;
        for (int i = 0; i < 50; i++) box.Post(lane, 1, () => { n++; Thread.Sleep(3); });
        box.Drain();
        Assert.InRange(n, 1, (int)Guard.DRAIN_MS / 3 + 1);
    }

    [Fact]
    public void When_the_whole_queue_is_full_only_the_heavy_connections_are_refused()
    {
        var box = new Inbox();
        Inbox.Lane heavy = new(), light = new();
        int size = 60000, sent = 0;
        while (box.Post(heavy, size, () => { })) Assert.True(++sent < 1000, "상한이 없음");
        Assert.InRange(box.Bytes, Guard.QUEUE_BYTES_MAX - 2 * size, Guard.QUEUE_BYTES_MAX);
        for (int i = 0; i < 50; i++) Assert.True(box.Post(light, 150, () => { }), $"조금 보낸 접속 {i}");
        Assert.False(box.Post(heavy, size, () => { }));
    }

    // 도배로 끊은 주소만 잠깐 새 접속을 안 받음. 다른 주소와 이 PC (주소 null) 는 그대로
    [Fact]
    public void Kicked_address_cannot_come_back_right_away()
    {
        var gate = new ConnGate(64, 12);
        Assert.True(gate.Enter("8.8.8.8"));
        gate.Ban("8.8.8.8");
        gate.Ban(null);
        Assert.False(gate.Enter("8.8.8.8"));
        Assert.True(gate.Banned("8.8.8.8"));
        Assert.True(gate.Enter("9.9.9.9") && gate.Enter(null));
        Assert.Equal(3, gate.Total); // 이미 붙어 있던 같은 주소의 접속은 그대로
        Assert.InRange(Guard.KICK_BAN_MS, 1, C.RECONNECT_GRACE_MS - 1); // 혹시 잘못 끊겨도 자리가 남아 있을 때 다시 붙음
    }

    // ---------- 방 수 ----------
    sealed class Sock : ISocket
    {
        public readonly List<JsonElement> got = new();
        public bool Open => true;
        public void Send(string text) => got.Add(JsonDocument.Parse(text).RootElement);
        public string? Error => got.Where(m => m.GetProperty("type").GetString() == "joinError").Select(m => m.GetProperty("reason").GetString()).LastOrDefault();
    }

    static JsonElement J(string json) => JsonDocument.Parse(json).RootElement;

    static (Conn c, Sock s) Ask(Rooms rooms, string? ip, string msg)
    {
        var s = new Sock();
        var c = rooms.Connect(s, ip);
        rooms.Message(c, J(msg));
        return (c, s);
    }

    [Fact]
    public void One_address_opens_three_rooms_plus_practice_up_to_six_and_joining_is_free()
    {
        var rooms = new Rooms(comic: true);
        Assert.Equal((3, 6), (Guard.MAX_ROOMS_IP, Rooms.MAX_ROOMS_IP_ALL));
        Assert.True(Rooms.MAX_ROOMS_IP_ALL < C.ROOM_MAX); // 한 집이 서버를 다 못 채움
        (Conn c, Sock s) Open(string type, string ip = "9.9.9.9") => Ask(rooms, ip, $"{{\"type\":\"{type}\"}}");
        var mine = new[] { "create", "create", "create" }.Select(t => Open(t).c).ToList();
        Assert.All(mine, c => Assert.NotNull(c.room));
        // 연습이 아닌 방은 셋까지. 연습·튜토리얼은 그 위에 셋 더
        var over = Open("create");
        Assert.Null(over.c.room);
        Assert.Contains("이미 3개입니다", over.s.Error);
        foreach (var t in new[] { "practice", "tutorial", "practice" }) Assert.NotNull(Open(t).c.room);
        Assert.Equal(6, rooms.Count);
        foreach (var (t, word) in new[] { ("practice", "6개라 연습을"), ("tutorial", "6개라 튜토리얼을") })
        {
            var (c, s) = Open(t);
            Assert.Null(c.room);
            Assert.Contains(word, s.Error);
            Assert.DoesNotContain("친구 방", s.Error); // 연습하려는 사람에게 안 맞는 말
        }
        // 같은 집 친구가 그 방에 들어가는 것, 다른 집이 여는 것은 그대로
        var code = mine[0].room!.code;
        for (int i = 0; i < 4; i++) Assert.NotNull(Ask(rooms, "9.9.9.9", $"{{\"type\":\"join\",\"code\":\"{code}\"}}").c.room);
        Assert.NotNull(Open("create", "8.8.8.8").c.room);
        Assert.NotNull(Open("practice", "8.8.8.8").c.room);
        // 하나를 닫으면 다시 열 수 있음
        rooms.Message(mine[1], J("{\"type\":\"leave\"}"));
        Assert.NotNull(Open("create").c.room);
    }

    // 같은 와이파이의 여섯이 저마다 연습을 엶. 일곱째는 거절, 그때 새 방도 (여섯이 다 찼으니) 거절. 다른 주소는 그대로 열림
    [Fact]
    public void Six_people_behind_one_address_can_each_open_practice()
    {
        var rooms = new Rooms(comic: true);
        (Conn c, Sock s) Open(string type, string ip = "9.9.9.9") => Ask(rooms, ip, $"{{\"type\":\"{type}\"}}");
        for (int i = 0; i < Rooms.MAX_ROOMS_IP_ALL; i++) Assert.NotNull(Open("practice").c.room);
        var (seventh, said) = Open("practice");
        Assert.Null(seventh.room);
        Assert.Contains("6개라 연습을 더 열 수 없습니다", said.Error);
        Assert.Contains("이미 6개입니다", Open("create").s.Error);
        Assert.NotNull(Open("practice", "8.8.8.8").c.room);
        Assert.NotNull(Open("create", "8.8.8.8").c.room);
    }

    // 서버를 연 사람이 TF_MAX_ROOMS_IP 를 여섯보다 크게 켜면 다 합친 수도 그만큼 (숫자 하나만 고치면 되게)
    [Fact]
    public void Raising_the_room_limit_raises_the_total_too()
    {
        var rooms = new Rooms(comic: true, maxRoomsIp: 8);
        for (int i = 0; i < C.ROOM_MAX; i++) Assert.NotNull(Ask(rooms, "9.9.9.9", "{\"type\":\"create\"}").c.room);
    }

    [Fact]
    public void Rooms_opened_on_the_server_pc_itself_are_only_limited_by_the_total()
    {
        var rooms = new Rooms(comic: true);
        for (int i = 0; i < C.ROOM_MAX; i++) Assert.NotNull(Ask(rooms, null, "{\"type\":\"practice\"}").c.room);
        Assert.Contains("방이 이미 8개", Ask(rooms, "1.2.3.4", "{\"type\":\"create\"}").s.Error);
    }

    [Fact]
    public void Practice_room_without_anyone_closes_soon()
    {
        var rooms = new Rooms(comic: true);
        var (c, _) = Ask(rooms, "9.9.9.9", "{\"type\":\"practice\"}");
        var code = c.room!.code;
        void Run(double ms) { for (double t = 0; t < ms; t += 1000 / C.TICK_RATE) rooms.Tick(1000 / C.TICK_RATE); }
        Run(C.ROOM_EMPTY_LOBBY_GRACE_MS * 2);
        Assert.NotNull(rooms.Get(code)); // 사람이 있으면 계속
        rooms.Disconnect(c);
        Run(C.ROOM_EMPTY_LOBBY_GRACE_MS - 1000);
        Assert.NotNull(rooms.Get(code)); // 새로고침하는 동안은 버팀
        Run(2000);
        Assert.Null(rooms.Get(code));
    }

    // ---------- 방 기록 ----------
    sealed class Temp : IDisposable
    {
        public readonly string dir = Directory.CreateDirectory(Path.Combine(Path.GetTempPath(), "tf-guard-" + Guid.NewGuid().ToString("N"))).FullName;
        public string At(params string[] p) => Path.Combine([dir, .. p]);

        // min 분 전에 마지막으로 쓴 파일
        public string Put(int size, double min, params string[] p)
        {
            var f = At(p);
            Directory.CreateDirectory(Path.GetDirectoryName(f)!);
            File.WriteAllText(f, new string('x', size));
            File.SetLastWriteTimeUtc(f, DateTime.UtcNow.AddMinutes(-min));
            return f;
        }

        public void Dispose() { try { Directory.Delete(dir, true); } catch { } }
    }

    const string RUN = "2026-12-01_10-00-00", RUN2 = "2026-12-02_10-00-00";
    static string Log(int i) => $"2026-12-01_10-00-{i:00}_ABCD.txt";

    [Fact]
    public void Old_room_logs_go_first_until_count_and_size_fit()
    {
        using var t = new Temp();
        var old = t.Put(100, 100, "logs", RUN, Log(1));
        var files = Enumerable.Range(2, 5).Select(i => t.Put(100, 50 - i, "logs", RUN2, Log(i))).ToList();
        Assert.Equal(0, new LogKeeper(t.At("logs"), 6, 600).Sweep()); // 딱 맞으면 그대로
        Assert.Equal(2, new LogKeeper(t.At("logs"), 4, 10000).Sweep()); // 개수
        Assert.False(File.Exists(old));
        Assert.False(Directory.Exists(t.At("logs", RUN))); // 빈 폴더도
        Assert.Equal(new[] { false, true, true, true, true }, files.Select(File.Exists));
        Assert.Equal(2, new LogKeeper(t.At("logs"), 100, 250).Sweep()); // 크기
        Assert.Equal(new[] { false, false, false, true, true }, files.Select(File.Exists));
        Assert.Equal(0, new LogKeeper(t.At("없는 폴더"), 1, 1).Sweep());
    }

    [Fact]
    public void Nothing_but_room_logs_inside_the_log_folder_is_ever_deleted()
    {
        using var t = new Temp();
        var keep = new List<string>
        {
            t.Put(9999, 999, "중요한 것.txt"), // 기록 폴더 밖
            t.Put(9999, 999, RUN, Log(1)), // 모양은 같지만 밖
            t.Put(9999, 999, "logs", Log(1)), // 기록 폴더 바로 아래
            t.Put(9999, 999, "logs", RUN, "일기.txt"),
            t.Put(9999, 999, "logs", RUN, Log(2) + ".bak"),
            t.Put(9999, 999, "logs", RUN, "a" + Log(2)),
            t.Put(9999, 999, "logs", "playtest", Log(3)),
            t.Put(9999, 999, "logs", RUN + "-copy", Log(3)),
            t.Put(9999, 999, "logs", RUN, RUN, Log(4)), // 한 단계 더 깊이
        };
        if (!OperatingSystem.IsWindows())
        {
            // 심볼릭 링크: 밖의 폴더를 가리키는 '시각' 폴더, 밖의 파일을 가리키는 기록 이름
            t.Put(9999, 999, "outside", Log(5));
            Directory.CreateSymbolicLink(t.At("logs", RUN2), t.At("outside"));
            File.CreateSymbolicLink(t.At("logs", RUN, Log(6)), t.At("outside", Log(5)));
            keep.Add(t.At("outside", Log(5)));
            keep.Add(t.At("logs", RUN, Log(6)));
        }
        var gone = t.Put(10, 5, "logs", RUN, Log(7));
        Assert.Equal(1, new LogKeeper(t.At("logs"), 0, 0).Sweep());
        Assert.False(File.Exists(gone));
        Assert.All(keep, f => Assert.True(File.Exists(f), f));
    }

    [Fact]
    public void A_log_being_written_is_kept_even_if_it_is_the_oldest()
    {
        using var t = new Temp();
        var log = new FileRoomLog(t.At("logs", RUN), "WXYZ");
        log.Log("판 중");
        var live = Directory.GetFiles(t.At("logs", RUN)).Single();
        File.SetLastWriteTimeUtc(live, DateTime.UtcNow.AddDays(-9));
        var newer = t.Put(10, 1, "logs", RUN, Log(1));
        Assert.Equal(1, new LogKeeper(t.At("logs"), 0, 0).Sweep());
        Assert.False(File.Exists(newer));
        Assert.True(File.Exists(live));
        log.Log("계속");
        log.Close();
        Assert.Equal(2, File.ReadAllLines(live).Length);
        Assert.Equal(1, new LogKeeper(t.At("logs"), 0, 0).Sweep()); // 다 쓴 뒤에는
        Assert.False(File.Exists(live));
    }

    [Fact]
    public void Room_that_never_played_leaves_no_file_and_a_played_one_does()
    {
        using var t = new Temp();
        var rooms = new Rooms(openLog: c => new FileRoomLog(t.At("logs", RUN), c), comic: true);
        int Files() => Directory.Exists(t.At("logs", RUN)) ? Directory.GetFiles(t.At("logs", RUN)).Length : 0;
        for (int i = 0; i < 20; i++)
        {
            var (c, _) = Ask(rooms, "9.9.9.9", "{\"type\":\"create\"}");
            Assert.Equal(1, Files());
            rooms.Message(c, J("{\"type\":\"leave\"}"));
            Assert.Equal(0, Files());
        }
        var (p, _) = Ask(rooms, "9.9.9.9", "{\"type\":\"create\"}");
        rooms.Message(p, J("{\"type\":\"start\"}"));
        for (int i = 0; i < 30; i++) rooms.Tick(1000 / C.TICK_RATE);
        rooms.Message(p, J("{\"type\":\"leave\"}")); // 첫 판이 끝나기 전에 나가도 남음
        Assert.Equal(0, rooms.Count);
        Assert.Equal(1, Files());
    }

    [Fact]
    public void One_log_file_stops_at_its_own_limit()
    {
        using var t = new Temp();
        var log = new FileRoomLog(t.At("logs", RUN), "WXYZ", maxBytes: 2000);
        for (int i = 0; i < 1000; i++) log.Log("모자를 바꿈");
        log.Close();
        var f = new FileInfo(Directory.GetFiles(t.At("logs", RUN)).Single());
        Assert.InRange(f.Length, 2000, 2300);
        Assert.Contains("[기록 끝]", File.ReadLines(f.FullName).Last());
    }
}

// 진짜 서버 프로세스에 도배 (시간을 재서 다른 테스트와 같이 안 돎)
[Collection(nameof(NetGuardCollection))]
public class FloodTests
{
    static async Task<ClientWebSocket> Open(int port, string ip, bool deflate = false)
    {
        var ws = new ClientWebSocket();
        ws.Options.SetRequestHeader("X-Forwarded-For", ip);
        if (deflate) ws.Options.DangerousDeflateOptions = new WebSocketDeflateOptions();
        await ws.ConnectAsync(new Uri($"ws://127.0.0.1:{port}"), CancellationToken.None);
        return ws;
    }

    static Task Text(ClientWebSocket ws, string s) => ws.SendAsync(Encoding.UTF8.GetBytes(s), WebSocketMessageType.Text, true, CancellationToken.None);

    [Fact]
    public async Task Flooding_connection_is_closed_and_other_rooms_keep_their_rate()
    {
        using var srv = new ServerProcessTests.Server(new Dictionary<string, string> { ["TF_CLASSIC"] = "0", ["TF_TRUST_PROXY"] = "1" });
        using var victim = await Open(srv.port, "7.7.7.7");
        int states = 0;
        var reading = Task.Run(async () =>
        {
            var buf = new byte[1 << 20];
            try
            {
                while (true)
                {
                    var r = await victim.ReceiveAsync(buf, CancellationToken.None);
                    if (r.MessageType == WebSocketMessageType.Close) return;
                    if (r.EndOfMessage) Interlocked.Increment(ref states);
                }
            }
            catch (Exception e) when (e is WebSocketException or OperationCanceledException) { }
        });
        await Text(victim, "{\"type\":\"create\",\"nick\":\"남\"}");
        await Text(victim, "{\"type\":\"start\"}");
        for (int i = 0; i < 200 && states < 30; i++) await Task.Delay(50);
        int from = states;
        var sw = Stopwatch.StartNew();
        // 작은 글을 전속력으로 · 눌러서 작아진 64KB 를 전속력으로 · 핑을 전속력으로 (.NET 이 안에서 답해 받기 루프에 안 보임)
        await Task.WhenAll(Flood("8.8.8.1", "{\"type\":\"ping\",\"t\":1}", false), Flood("8.8.8.2", "[" + string.Concat(Enumerable.Repeat("1,", 32000)) + "1]", true), PingFlood("8.8.8.3"));
        while (sw.ElapsedMilliseconds < 2000) await Task.Delay(20);
        double rate = (states - from) / sw.Elapsed.TotalSeconds;
        Assert.True(rate >= 25, $"남의 방 스냅샷 초당 {rate:0.0}개");
        Assert.True(await srv.Sees("끊음: 너무 많이 보냄"));
        Assert.Equal(3, srv.Count("끊음: 너무 많이 보냄"));
        // 도배한 주소는 잠깐 새 접속도 503, 다른 주소는 그대로
        var no = await Assert.ThrowsAsync<WebSocketException>(() => Open(srv.port, "8.8.8.1"));
        Assert.Contains("503", no.Message);
        (await Open(srv.port, "6.6.6.6")).Dispose();
        Assert.Equal(WebSocketState.Open, victim.State);
        victim.Abort();
        await reading;

        async Task Flood(string ip, string text, bool deflate)
        {
            using var ws = await Open(srv.port, ip, deflate);
            var bytes = Encoding.UTF8.GetBytes(text);
            using var stop = new CancellationTokenSource(10000);
            var send = Task.Run(async () =>
            {
                try { while (ws.State == WebSocketState.Open) await ws.SendAsync(bytes, WebSocketMessageType.Text, true, stop.Token); }
                catch (Exception e) when (e is WebSocketException or OperationCanceledException or ObjectDisposedException) { }
            });
            var buf = new byte[1 << 16];
            WebSocketReceiveResult r;
            do r = await ws.ReceiveAsync(buf, stop.Token); while (r.MessageType != WebSocketMessageType.Close);
            Assert.Equal(WebSocketCloseStatus.PolicyViolation, r.CloseStatus);
            Assert.Equal("too many messages", r.CloseStatusDescription);
            await send;
        }

        async Task PingFlood(string ip)
        {
            using var tcp = new TcpClient();
            await tcp.ConnectAsync("127.0.0.1", srv.port);
            var s = tcp.GetStream();
            await s.WriteAsync(Encoding.ASCII.GetBytes($"GET / HTTP/1.1\r\nHost: x\r\nX-Forwarded-For: {ip}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n"));
            var pings = Enumerable.Repeat(new byte[] { 0x89, 0x80, 1, 2, 3, 4 }, 10000).SelectMany(b => b).ToArray();
            using var stop = new CancellationTokenSource(10000);
            var drain = Task.Run(async () => { var b = new byte[1 << 16]; try { while (await s.ReadAsync(b, stop.Token) > 0) { } } catch (Exception e) when (e is IOException or OperationCanceledException) { } });
            try { while (!stop.IsCancellationRequested) await s.WriteAsync(pings, stop.Token); }
            catch (IOException) { } // 서버가 끊음
            Assert.False(stop.IsCancellationRequested, "핑 도배가 10초 동안 안 끊김");
            await drain;
        }
    }
}
