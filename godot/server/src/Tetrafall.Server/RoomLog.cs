using System.Text.RegularExpressions;

namespace Tetrafall.Server;

// 방마다 로그 파일: logs/<서버를 켠 시각>/<방을 연 시각>_<코드>.txt, 줄마다 "[시각] 내용" (JS 서버와 같은 모양 → npm run stats 가 그대로 읽음).
// 콘솔에는 같은 줄을 [코드] 를 붙여 찍음. 파일 하나가 maxBytes 를 넘으면 그 파일은 거기까지 (콘솔에는 계속)
public sealed class FileRoomLog : IRoomLog
{
    // JS new Date().toLocaleTimeString('ko-KR', { hour12: false }) 와 같은 글자: "13시 5분 7초"
    public static string Stamp(DateTime d) => $"{d.Hour}시 {d.Minute}분 {d.Second}초";

    // 폴더·파일 이름 시각 (index.js fileStamp): 2026-10-31_13-05-07
    public static string FileStamp(DateTime d) => d.ToString("yyyy-MM-dd_HH-mm-ss", System.Globalization.CultureInfo.InvariantCulture);

    readonly string code;
    readonly long maxBytes;
    readonly string? path; // 이 방이 새로 만든 파일일 때만 (Discard 가 지워도 되는 것)
    StreamWriter? w;

    public FileRoomLog(string runDir, string code, long maxBytes = Guard.LOG_FILE_MAX_BYTES)
    {
        this.code = code;
        this.maxBytes = maxBytes;
        try
        {
            Directory.CreateDirectory(runDir);
            var file = Path.Combine(runDir, $"{FileStamp(DateTime.Now)}_{code}.txt");
            w = new StreamWriter(file, append: true, new System.Text.UTF8Encoding(false)) { AutoFlush = true, NewLine = "\n" }; // 바로 씀: Ctrl+C 로 꺼도 마지막 줄까지
            if (w.BaseStream.Length == 0) path = file;
        }
        catch (Exception e)
        {
            Console.Error.WriteLine($"[{code}] 로그 파일을 못 엶 (콘솔에만 남김): {e.Message}");
        }
    }

    public void Log(string msg)
    {
        var st = Stamp(DateTime.Now);
        Console.WriteLine($"[{st}] [{code}] {msg}");
        try
        {
            w?.WriteLine($"[{st}] {msg}");
            if (w == null || w.BaseStream.Position < maxBytes) return;
            w.WriteLine($"[{st}] [기록 끝] 파일이 너무 커서 여기까지만 적음");
            Close();
        }
        catch { w = null; }
    }

    public void Close()
    {
        w?.Dispose();
        w = null;
    }

    // 판을 한 번도 안 한 방: 남길 것이 없으니 파일째 지움
    public void Discard()
    {
        Close();
        if (path == null) return;
        try { File.Delete(path); } catch (Exception e) { Console.Error.WriteLine($"[{code}] 빈 방의 기록을 못 지움: {e.Message}"); }
    }
}

// 쌓인 방 기록 치우기: 개수나 크기가 상한을 넘으면 오래된 것부터 (서버를 켤 때와 방을 열 때, 뒤쪽 스레드에서).
// 보는 것은 <기록 폴더>/<시각>/<시각>_<코드>.txt 모양뿐 — 다른 이름·다른 깊이·심볼릭 링크는 세지도 지우지도 않음. 지금 쓰는 파일 (다른 서버가 연 것도) 은 안 지움
public sealed partial class LogKeeper(string root, int maxFiles, long maxBytes, Action<string>? log = null)
{
    [GeneratedRegex(@"\A[0-9]{4}(-[0-9]{2}){2}_[0-9]{2}(-[0-9]{2}){2}\z")]
    private static partial Regex RunName();

    [GeneratedRegex(@"\A[0-9]{4}(-[0-9]{2}){2}_[0-9]{2}(-[0-9]{2}){2}_[A-Z0-9]{1,8}\.txt\z")]
    private static partial Regex LogName();

    readonly string root = Path.TrimEndingDirectorySeparator(Path.GetFullPath(root));
    int busy;
    long nextAt = long.MinValue; // 다음에 훑어도 되는 때 (Environment.TickCount64)

    // 방을 열 때마다 불러도 됨: 돌고 있거나 훑은 지 LOG_SWEEP_MS 가 안 지났으면 아무 일 없음
    public void Kick()
    {
        if (Environment.TickCount64 < Interlocked.Read(ref nextAt) || Interlocked.Exchange(ref busy, 1) != 0) return;
        Interlocked.Exchange(ref nextAt, Environment.TickCount64 + (long)Guard.LOG_SWEEP_MS);
        Task.Run(() =>
        {
            try { Sweep(); }
            catch (Exception e) { log?.Invoke($"오래된 기록을 못 치움: {e.Message}"); }
            finally { Interlocked.Exchange(ref busy, 0); }
        });
    }

    // 지운 파일 수
    public int Sweep()
    {
        var files = Files();
        long bytes = files.Sum(f => f.size);
        int count = files.Count, gone = 0;
        foreach (var f in files.OrderBy(f => f.at).ThenBy(f => f.path, StringComparer.Ordinal))
        {
            if (count <= maxFiles && bytes <= maxBytes) break;
            if (!Remove(f.path)) continue;
            count--;
            bytes -= f.size;
            gone++;
        }
        if (gone > 0)
        {
            foreach (var d in Runs()) try { d.Delete(false); } catch { } // 빈 폴더만 지워짐 (안에 무엇이든 있으면 예외)
            log?.Invoke($"오래된 방 기록 {gone}개를 지움 (남은 것 {count}개 · {bytes / (1024 * 1024)}MB)");
        }
        return gone;
    }

    static bool Link(FileSystemInfo f) => (f.Attributes & FileAttributes.ReparsePoint) != 0;

    IEnumerable<DirectoryInfo> Runs() => !Directory.Exists(root) ? [] : new DirectoryInfo(root).EnumerateDirectories().Where(d => RunName().IsMatch(d.Name) && !Link(d)).ToList();

    List<(string path, long size, DateTime at)> Files() =>
        Runs().SelectMany(d => d.EnumerateFiles().Where(f => LogName().IsMatch(f.Name) && !Link(f)).Select(f => (f.FullName, f.Length, f.LastWriteTimeUtc))).ToList();

    // 지우기 바로 앞에서 처음부터 다시 확인: 이름 모양·자리 (기록 폴더 바로 아래 폴더 안)·링크가 아님·아무도 안 씀
    bool Remove(string path)
    {
        try
        {
            var file = new FileInfo(Path.GetFullPath(path));
            var run = file.Directory;
            if (!file.Exists || run?.Parent == null || Path.TrimEndingDirectorySeparator(run.Parent.FullName) != root) return false;
            if (!RunName().IsMatch(run.Name) || !LogName().IsMatch(file.Name) || Link(run) || Link(file)) return false;
            using (new FileStream(file.FullName, FileMode.Open, FileAccess.ReadWrite, FileShare.None)) { } // 쓰는 중이면 예외
            file.Delete();
            return true;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return false; }
    }
}
