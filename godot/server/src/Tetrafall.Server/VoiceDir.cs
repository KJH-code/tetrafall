using System.Buffers.Binary;
using System.Text;
using Tetrafall.Core.Js;

namespace Tetrafall.Server;

// 친구 목소리 폴더 (TF_VOICE_DIR, 기본 서버 뿌리의 voice/): 녹음 파일을 넣어 두면 클라가 /voice/list.json 을 읽고 비명으로 씀.
//   voice/hit/*·voice/fall/*               누구나의 비명 (목록 who = "")
//   voice/<닉네임>/hit/*·<닉네임>/fall/*    그 닉네임이 맞거나 떨어질 때만 (who = 닉네임)
// wav·ogg·mp3, 하나 MAX_BYTES 이하·MAX_SEC 초까지, 모두 MAX_FILES 개까지. 넘치거나 못 읽는 것은 콘솔에 한 줄 쓰고 뺌.
// 내보내는 파일은 목록에 든 것뿐 (주소로 폴더를 뒤지지 않음) — 그래서 ../ 로 거슬러 올라갈 길이 없음. 링크 파일도 뺌.
// 목록은 물어볼 때 RESCAN_MS 마다 다시 훑음 (파일을 지우면 서버를 안 껐다 켜도 곧 사라짐), 파일 속은 크기·시각이 바뀔 때만 다시 읽음
public sealed class VoiceDir(string dir, Action<string> log, double rescanMs = VoiceDir.RESCAN_MS)
{
    public const int MAX_FILES = 60;
    public const long MAX_BYTES = 1 << 20;
    public const double MAX_SEC = 4;
    public const double RESCAN_MS = 5000;
    public const string PREFIX = "/voice/";
    static readonly string[] KINDS = ["hit", "fall"];
    static readonly Dictionary<string, string> EXT = new() { [".wav"] = "audio/wav", [".ogg"] = "audio/ogg", [".mp3"] = "audio/mpeg" };

    readonly object gate = new();
    readonly Dictionary<string, (long size, DateTime at, string? why)> checkedFiles = new(); // 파일 → 뺀 까닭 (null 이면 통과)
    readonly HashSet<string> told = new(); // 콘솔에 이미 쓴 것
    Dictionary<string, string> files = new(); // 푼 주소 → 디스크 경로
    string json = "{\"voices\":[]}";
    long scannedAt = -1;

    // {"voices":[{"kind","who","file"}]} — file 은 % 로 적은 주소 (한글 닉네임 폴더도 그대로 받을 수 있게)
    public string ListJson()
    {
        lock (gate) { Scan(); return json; }
    }

    // 주소 (% 를 푼 것) → 디스크 경로. 목록에 없으면 null. 받는 쪽이 % 를 한 번 더 붙였어도 찾음
    public string? Find(string urlPath)
    {
        lock (gate)
        {
            Scan();
            if (files.TryGetValue(urlPath, out var f)) return f;
            return urlPath.Contains('%') && StaticFiles.StrictDecode(urlPath) is { } again && files.TryGetValue(again, out f) ? f : null;
        }
    }

    public static string Mime(string file) => EXT.GetValueOrDefault(Path.GetExtension(file).ToLowerInvariant(), "application/octet-stream");

    void Scan()
    {
        if (scannedAt >= 0 && Environment.TickCount64 - scannedAt < rescanMs) return;
        scannedAt = Environment.TickCount64;
        var next = new Dictionary<string, string>();
        var o = new JsonOut();
        o.Obj().Key("voices").Arr();
        foreach (var (who, kind, file) in Candidates())
        {
            var rel = Path.GetRelativePath(dir, file).Replace('\\', '/');
            var why = next.Count >= MAX_FILES ? $"{MAX_FILES}개까지만" : Check(file);
            if (why != null) { Tell(rel, why); continue; }
            var parts = rel.Split('/');
            next[PREFIX + rel] = file;
            o.Obj().P("kind", kind).P("who", who).P("file", PREFIX + string.Join('/', parts.Select(Uri.EscapeDataString))).EndObj();
        }
        o.EndArr().EndObj();
        files = next;
        json = o.ToString();
    }

    void Tell(string rel, string why)
    {
        if (told.Add($"{rel}\n{why}")) log($"목소리 뺌: {rel} — {why}");
    }

    // 공용 먼저, 그다음 닉네임 순서 (이름순 — 넘칠 때 무엇이 빠지는지 늘 같게)
    IEnumerable<(string who, string kind, string file)> Candidates()
    {
        if (!Directory.Exists(dir)) yield break;
        foreach (var k in KINDS)
            foreach (var f in Entries(Path.Combine(dir, k), Directory.GetFiles)) yield return ("", k, f);
        foreach (var d in Entries(dir, Directory.GetDirectories))
        {
            var who = Path.GetFileName(d);
            if (KINDS.Contains(who)) continue;
            foreach (var k in KINDS)
                foreach (var f in Entries(Path.Combine(d, k), Directory.GetFiles)) yield return (Nfc(who), k, f);
        }
    }

    // 맥에서 올린 한글 이름은 자모가 풀려 있음 (ㅂㅓㅁㅈㅜㄴ) → 게임 닉네임처럼 한 글자로. 배포판은 문화권 자료를 빼서 (InvariantGlobalization) string.Normalize 가
    // 한글을 안 합쳐 줌 → 유니코드 한글 식을 직접: 첫소리 (1100~) · 가운뎃소리 (1161~) · 끝소리 (11A8~)
    public static string Nfc(string s)
    {
        var o = new StringBuilder(s.Length);
        for (int i = 0; i < s.Length; i++)
        {
            if (s[i] is < '\u1100' or > '\u1112' || i + 1 >= s.Length || s[i + 1] is < '\u1161' or > '\u1175') { o.Append(s[i]); continue; }
            int code = 0xAC00 + ((s[i] - 0x1100) * 21 + (s[++i] - 0x1161)) * 28;
            if (i + 1 < s.Length && s[i + 1] is >= '\u11A8' and <= '\u11C2') code += s[++i] - 0x11A7;
            o.Append((char)code);
        }
        return o.ToString();
    }

    List<string> Entries(string path, Func<string, string[]> list)
    {
        var ok = new List<string>();
        if (!Directory.Exists(path)) return ok;
        try
        {
            if (new DirectoryInfo(path).LinkTarget != null) return ok;
            foreach (var e in list(path).OrderBy(x => x, StringComparer.Ordinal))
            {
                if (!SafeName(Path.GetFileName(e))) Tell(Path.GetRelativePath(dir, e), "이름에 쓸 수 없는 글자");
                else if (File.ResolveLinkTarget(e, false) != null) Tell(Path.GetRelativePath(dir, e), "다른 곳을 가리키는 링크");
                else ok.Add(e);
            }
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Tell(path, "못 읽음"); }
        return ok;
    }

    // 폴더·파일 이름 하나: 거슬러 올라가는 이름 (..)·경로 가르는 글자·숨은 파일은 안 됨
    public static bool SafeName(string name) => name.Length is > 0 and <= 100 && name[0] != '.' && !name.Contains("..") && !name.Any(c => c is '/' or '\\' or '%' || char.IsControl(c));

    // 뺄 까닭 (괜찮으면 null)
    string? Check(string file)
    {
        try
        {
            var fi = new FileInfo(file);
            if (checkedFiles.TryGetValue(file, out var c) && c.size == fi.Length && c.at == fi.LastWriteTimeUtc) return c.why;
            string? why = null;
            var ext = Path.GetExtension(file).ToLowerInvariant();
            if (!EXT.ContainsKey(ext)) why = "wav·ogg·mp3 만 (m4a 는 tetrafall-voice 가 바꿔 줌)";
            else if (fi.Length > MAX_BYTES) why = $"1MB 넘음 ({fi.Length / 1048576.0:0.0}MB)";
            else
            {
                var sec = Seconds(File.ReadAllBytes(file), ext);
                if (sec == null) why = $"{ext[1..]} 파일이 아니거나 못 읽는 형식";
                else if (sec > MAX_SEC + 0.05) why = $"{MAX_SEC:0}초 넘음 ({sec:0.0}초)";
            }
            checkedFiles[file] = (fi.Length, fi.LastWriteTimeUtc, why);
            return why;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return "못 읽음"; }
    }

    // 소리 길이 (초). 그 형식이 아니면 null
    public static double? Seconds(byte[] b, string ext) => ext switch { ".wav" => WavSeconds(b), ".ogg" => OggSeconds(b), ".mp3" => Mp3Seconds(b), _ => null };

    static bool At(byte[] b, int i, string s) => i >= 0 && i + s.Length <= b.Length && Encoding.Latin1.GetString(b, i, s.Length) == s;

    // RIFF 묶음을 차례로: 'fmt ' 의 초당 바이트, 'data' 의 크기. PCM (1)·실수 (3)·확장 (0xFFFE) 만 — 고도가 읽는 것
    static double? WavSeconds(byte[] b)
    {
        if (!At(b, 0, "RIFF") || !At(b, 8, "WAVE")) return null;
        uint rate = 0;
        for (long i = 12; i + 8 <= b.Length;)
        {
            uint size = BinaryPrimitives.ReadUInt32LittleEndian(b.AsSpan((int)i + 4));
            if (At(b, (int)i, "fmt ") && i + 24 <= b.Length)
            {
                if (BinaryPrimitives.ReadUInt16LittleEndian(b.AsSpan((int)i + 8)) is not (1 or 3 or 0xFFFE)) return null;
                rate = BinaryPrimitives.ReadUInt32LittleEndian(b.AsSpan((int)i + 16));
            }
            else if (At(b, (int)i, "data")) return rate > 0 ? Math.Min(size, b.Length - i - 8) / (double)rate : null;
            i += 8 + size + (size & 1);
        }
        return null;
    }

    // 첫 쪽의 vorbis 머리에서 표본 수/초, 마지막 쪽의 위치 (표본 번호)
    static double? OggSeconds(byte[] b)
    {
        int head = b.AsSpan(0, Math.Min(b.Length, 200)).IndexOf("\u0001vorbis"u8);
        int last = b.AsSpan().LastIndexOf("OggS"u8);
        if (!At(b, 0, "OggS") || head < 0 || head + 16 > b.Length || last + 14 > b.Length) return null;
        uint rate = BinaryPrimitives.ReadUInt32LittleEndian(b.AsSpan(head + 12));
        long at = BinaryPrimitives.ReadInt64LittleEndian(b.AsSpan(last + 6));
        return rate > 0 && at > 0 ? at / (double)rate : null;
    }

    static readonly int[] MP3_KBPS_1 = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320];
    static readonly int[] MP3_KBPS_2 = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160];
    static readonly int[] MP3_HZ = [44100, 48000, 32000];

    // 앞의 ID3 꼬리표를 건너뛰고 프레임을 하나씩 셈 (Layer III). 첫 프레임이 앞 4KB 안에 없으면 mp3 가 아님
    static double? Mp3Seconds(byte[] b)
    {
        int i = At(b, 0, "ID3") && b.Length > 10 ? 10 + ((b[6] & 127) << 21 | (b[7] & 127) << 14 | (b[8] & 127) << 7 | (b[9] & 127)) : 0;
        double sec = 0;
        int frames = 0, skipped = 0;
        while (i + 4 <= b.Length)
        {
            int ver = (b[i + 1] >> 3) & 3, br = b[i + 2] >> 4, sr = (b[i + 2] >> 2) & 3;
            if (b[i] != 0xFF || (b[i + 1] & 0xE0) != 0xE0 || ((b[i + 1] >> 1) & 3) != 1 || ver == 1 || br is 0 or 15 || sr == 3)
            {
                if (frames == 0 && ++skipped > 4096) return null;
                i++;
                continue;
            }
            int hz = MP3_HZ[sr] / (ver == 3 ? 1 : ver == 2 ? 2 : 4), kbps = (ver == 3 ? MP3_KBPS_1 : MP3_KBPS_2)[br], per = ver == 3 ? 1152 : 576;
            i += per / 8 * kbps * 1000 / hz + ((b[i + 2] >> 1) & 1);
            sec += per / (double)hz;
            frames++;
        }
        return frames >= 2 ? sec : null;
    }
}
