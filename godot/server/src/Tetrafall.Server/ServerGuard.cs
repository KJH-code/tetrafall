using System.Buffers.Binary;
using System.Diagnostics;
using Microsoft.AspNetCore.Http.Features;

namespace Tetrafall.Server;

// 서버 지키기 (고도 전용): 접속 하나의 도배가 다른 방을 못 멈추게. 받는 순간 (줄에 넣기 전, 압축을 푼 뒤) 세고 넘으면 그 접속만 끊음
//   받기 (접속마다) → FrameTap·받기 루프가 InMeter 로 셈 → Inbox 의 그 접속 줄 → 게임 루프가 접속마다 하나씩 돌아가며 처리 (한 바퀴에 정해진 만큼만 → 틱은 늘 돎)
public static class Guard
{
    // 접속 하나가 보내도 되는 양. 재 보니 (2026-12-24, 진짜 고도 클라, 봇 7 매치·연습에서 평타·F·R 연타) 가장 바쁜 1초가 32개·4.3KB.
    // 초당 몫은 그 9배·15배, 한꺼번에 몰려도 되는 양은 인터넷이 1분 넘게 막혔다 풀려 밀린 입력이 한 번에 와도 안 걸리는 만큼 (응답 없는 접속은 NET_KEEPALIVE 가 25초면 끊음)
    public const double IN_MSGS_PER_SEC = 300, IN_MSGS_BURST = 3000;
    public const double IN_BYTES_PER_SEC = 64 * 1024, IN_BYTES_BURST = 512 * 1024;
    // 아직 처리 못 한 것의 상한 (서버 전체). 넘으면 평균보다 많이 쌓은 접속을 끊음 (조금 보낸 사람은 안 끊김)
    public const long QUEUE_BYTES_MAX = 8 * 1024 * 1024;
    public const int ITEM_BYTES = 256; // 메시지 하나가 줄에서 더 차지하는 몫 (빈 메시지도 공짜가 아니게)
    // 게임 루프 한 바퀴에 처리하는 접속 메시지: 이 개수나 이 시간까지 (틱 하나는 33ms). 남은 것은 다음 바퀴
    public const int DRAIN_MAX = 256;
    public const double DRAIN_MS = 8;
    // 도배로 끊을 때: 닫기 (1008 · 1009 와 짧은 까닭) 를 보내는 데 기다리는 시간, 그 글이 가 닿을 틈, 그 주소의 새 접속을 안 받는 시간
    public const double KICK_SEND_MS = 1000, KICK_GAP_MS = 300, KICK_BAN_MS = 30000;
    // 주소 하나가 연 방 수 (환경 변수 TF_MAX_ROOMS_IP). 들어간 방은 안 셈 — 같은 집 친구 여럿은 안 막힘
    public const int MAX_ROOMS_IP = 3;
    // 방 기록 파일: 개수 (TF_LOG_MAX_FILES)·전체 크기 (TF_LOG_MAX_MB) 상한, 파일 하나 상한, 훑는 가장 짧은 간격. 4분 매치가 73KB 라 200MB 면 180시간쯤
    public const int LOG_MAX_FILES = 2000, LOG_MAX_MB = 200;
    public const long LOG_FILE_MAX_BYTES = 20 * 1024 * 1024;
    public const double LOG_SWEEP_MS = 60000;
}

// 접속 하나가 보낸 양: 프레임 수 (FrameTap) 와 압축을 푼 바이트 (Program.cs Serve). 초마다 채워지고 가득 차면 멈추는 물통 둘
public sealed class InMeter(Func<double> nowMs)
{
    readonly object gate = new(); // keepalive 가 스스로 미리 읽을 때가 있어 두 곳이 겹칠 수 있음
    double frames = Guard.IN_MSGS_BURST, bytes = Guard.IN_BYTES_BURST, at = nowMs();

    // 쓴 만큼 뺌. 모자라면 거짓 = 너무 많이 보냄
    public bool Frames(int n) => Take(n, 0);
    public bool Bytes(int n) => Take(0, n);

    bool Take(int f, int b)
    {
        lock (gate)
        {
            double now = nowMs(), sec = Math.Max(0, now - at) / 1000;
            at = now;
            frames = Math.Min(Guard.IN_MSGS_BURST, frames + sec * Guard.IN_MSGS_PER_SEC) - f;
            bytes = Math.Min(Guard.IN_BYTES_BURST, bytes + sec * Guard.IN_BYTES_PER_SEC) - b;
            return frames >= 0 && bytes >= 0;
        }
    }
}

// 웹소켓으로 바뀐 뒤 받는 길에 끼워 프레임 머리만 읽어 셈. 핑과 빈 조각은 .NET 이 안에서 처리해 받기 루프에 안 보이는데, 답 (Pong) 을 하나씩 보내느라
// 핑 도배 접속 하나가 코어 하나를 다 씀. 넘치면 Over 를 한 번 부르고 끊길 때까지 더 안 읽음
public sealed class FrameTap(Stream inner, InMeter meter) : Stream
{
    readonly TaskCompletionSource gone = new(TaskCreationOptions.RunContinuationsAsynchronously);
    readonly byte[] head = new byte[14]; // 프레임 머리는 가장 길어야 14바이트
    int have;
    long skip; // 지금 프레임에서 남은 알맹이

    public InMeter Meter => meter;
    public Action? Over;

    // 새로 온 바이트에서 머리가 끝난 프레임 수
    public int Count(ReadOnlySpan<byte> d)
    {
        int frames = 0;
        while (d.Length > 0)
        {
            if (skip > 0)
            {
                int n = (int)Math.Min(skip, d.Length);
                skip -= n;
                d = d[n..];
                continue;
            }
            head[have++] = d[0];
            d = d[1..];
            if (have < 2) continue;
            int len = head[1] & 0x7f, ext = len == 126 ? 2 : len == 127 ? 8 : 0;
            if (have < 2 + ext + ((head[1] & 0x80) != 0 ? 4 : 0)) continue;
            skip = ext == 0 ? len : ext == 2 ? BinaryPrimitives.ReadUInt16BigEndian(head.AsSpan(2)) : BinaryPrimitives.ReadInt64BigEndian(head.AsSpan(2)); // 음수 (틀린 길이) 는 웹소켓이 거절
            have = 0;
            frames++;
        }
        return frames;
    }

    public override async ValueTask<int> ReadAsync(Memory<byte> buffer, CancellationToken cancellationToken = default)
    {
        int n = await inner.ReadAsync(buffer, cancellationToken);
        if (n == 0 || meter.Frames(Count(buffer.Span[..n]))) return n;
        Over?.Invoke();
        await gone.Task;
        return 0;
    }

    public override Task<int> ReadAsync(byte[] buffer, int offset, int count, CancellationToken cancellationToken) => ReadAsync(buffer.AsMemory(offset, count), cancellationToken).AsTask();
    public override int Read(byte[] buffer, int offset, int count) => ReadAsync(buffer.AsMemory(offset, count)).AsTask().GetAwaiter().GetResult();
    public override ValueTask WriteAsync(ReadOnlyMemory<byte> buffer, CancellationToken cancellationToken = default) => inner.WriteAsync(buffer, cancellationToken);
    public override Task WriteAsync(byte[] buffer, int offset, int count, CancellationToken cancellationToken) => inner.WriteAsync(buffer, offset, count, cancellationToken);
    public override void Write(byte[] buffer, int offset, int count) => inner.Write(buffer, offset, count);
    public override Task FlushAsync(CancellationToken cancellationToken) => inner.FlushAsync(cancellationToken);
    public override void Flush() => inner.Flush();
    public override bool CanRead => true;
    public override bool CanWrite => true;
    public override bool CanSeek => false;
    public override long Length => throw new NotSupportedException();
    public override long Position { get => throw new NotSupportedException(); set => throw new NotSupportedException(); }
    public override long Seek(long offset, SeekOrigin origin) => throw new NotSupportedException();
    public override void SetLength(long value) => throw new NotSupportedException();

    protected override void Dispose(bool disposing)
    {
        gone.TrySetResult();
        if (disposing) inner.Dispose();
        base.Dispose(disposing);
    }
}

// UseWebSockets 앞에 끼우면 AcceptWebSocketAsync 가 FrameTap 위에서 돎
public sealed class TapUpgrade(IHttpUpgradeFeature inner, Func<double> nowMs) : IHttpUpgradeFeature
{
    public FrameTap? tap;
    public bool IsUpgradableRequest => inner.IsUpgradableRequest;
    public async Task<Stream> UpgradeAsync() => tap = new FrameTap(await inner.UpgradeAsync(), new InMeter(nowMs));
}

// 게임 루프로 넘기는 일. 서버 일 (끄기·/health·터널 주소) 은 곧바로 다, 접속 일은 접속마다 줄 하나 — 한 접속이 천 개를 쌓아도 남은 하나씩 번갈아
public sealed class Inbox
{
    public sealed class Lane
    {
        internal readonly Queue<(int cost, Action run)> items = new();
        internal long bytes;
        internal bool waiting; // ready 에 들어 있음
    }

    readonly object gate = new();
    readonly Queue<Action> server = new();
    readonly Queue<Lane> ready = new();
    long bytes;

    public long Bytes { get { lock (gate) return bytes; } }

    public void Post(Action run) { lock (gate) server.Enqueue(run); }

    // 접속 일 (붙음·끊김): 늘 들어감
    public void Post(Lane lane, Action run) { lock (gate) Add(lane, 0, run); }

    // 받은 메시지. 서버 전체에 쌓인 것이 상한을 넘었고 이 접속이 평균보다 많이 쌓았으면 거짓 (안 넣음)
    public bool Post(Lane lane, int size, Action run)
    {
        int cost = size + Guard.ITEM_BYTES;
        lock (gate)
        {
            if (bytes + cost > Guard.QUEUE_BYTES_MAX && (lane.bytes + cost) * Math.Max(1, ready.Count) >= bytes + cost) return false;
            Add(lane, cost, run);
            return true;
        }
    }

    void Add(Lane lane, int cost, Action run)
    {
        lane.items.Enqueue((cost, run));
        lane.bytes += cost;
        bytes += cost;
        if (lane.waiting) return;
        lane.waiting = true;
        ready.Enqueue(lane);
    }

    // 끊은 접속이 쌓아 둔 것은 버림
    public void Clear(Lane lane)
    {
        lock (gate)
        {
            bytes -= lane.bytes;
            lane.bytes = 0;
            lane.items.Clear();
        }
    }

    // 게임 루프 한 바퀴 (그 스레드에서만)
    public void Drain(int max = Guard.DRAIN_MAX, double ms = Guard.DRAIN_MS)
    {
        int n;
        lock (gate) n = server.Count;
        for (; n > 0; n--)
        {
            Action a;
            lock (gate) a = server.Dequeue();
            a();
        }
        long t0 = Stopwatch.GetTimestamp();
        for (int i = 0; i < max && Next() is { } run; i++)
        {
            run();
            if (Stopwatch.GetElapsedTime(t0).TotalMilliseconds >= ms) break;
        }
    }

    // 차례가 온 접속의 맨 앞 하나. 더 남았으면 그 접속은 맨 뒤로
    Action? Next()
    {
        lock (gate)
        {
            while (ready.TryDequeue(out var lane))
            {
                lane.waiting = false;
                if (!lane.items.TryDequeue(out var it)) continue; // 비운 줄
                lane.bytes -= it.cost;
                bytes -= it.cost;
                if (lane.items.Count > 0)
                {
                    lane.waiting = true;
                    ready.Enqueue(lane);
                }
                return it.run;
            }
            return null;
        }
    }
}
