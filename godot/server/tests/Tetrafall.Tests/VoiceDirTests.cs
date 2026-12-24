using System.Buffers.Binary;
using System.Text;
using System.Text.Json;
using Tetrafall.Server;

namespace Tetrafall.Tests;

// 친구 목소리 폴더 (VoiceDir): 목록 모양, 크기·길이·개수 상한, 거슬러 올라가는 주소·이름·링크 거절, 지우면 사라짐
public sealed class VoiceDirTests : IDisposable
{
    readonly string dir = Path.Combine(Path.GetTempPath(), "tf-voice-" + Guid.NewGuid().ToString("N"));
    readonly List<string> log = [];

    public void Dispose()
    {
        try { Directory.Delete(dir, true); } catch { }
    }

    VoiceDir Make() => new(dir, log.Add, rescanMs: 0);

    // 16비트 한 채널 8000Hz wav
    static byte[] Wav(double sec)
    {
        int n = (int)(sec * 8000) * 2;
        var b = new byte[44 + n];
        Encoding.ASCII.GetBytes("RIFF").CopyTo(b, 0);
        BinaryPrimitives.WriteInt32LittleEndian(b.AsSpan(4), 36 + n);
        Encoding.ASCII.GetBytes("WAVEfmt ").CopyTo(b, 8);
        BinaryPrimitives.WriteInt32LittleEndian(b.AsSpan(16), 16);
        BinaryPrimitives.WriteInt16LittleEndian(b.AsSpan(20), 1);
        BinaryPrimitives.WriteInt16LittleEndian(b.AsSpan(22), 1);
        BinaryPrimitives.WriteInt32LittleEndian(b.AsSpan(24), 8000);
        BinaryPrimitives.WriteInt32LittleEndian(b.AsSpan(28), 16000);
        BinaryPrimitives.WriteInt16LittleEndian(b.AsSpan(32), 2);
        BinaryPrimitives.WriteInt16LittleEndian(b.AsSpan(34), 16);
        Encoding.ASCII.GetBytes("data").CopyTo(b, 36);
        BinaryPrimitives.WriteInt32LittleEndian(b.AsSpan(40), n);
        return b;
    }

    // 128kbps 44100Hz MPEG1 Layer III 프레임 (417바이트) n 개, 앞에 ID3 꼬리표
    static byte[] Mp3(int frames)
    {
        var ms = new MemoryStream();
        ms.Write([.. "ID3"u8, 3, 0, 0, 0, 0, 0, 20, .. new byte[20]]);
        for (int i = 0; i < frames; i++) ms.Write([0xFF, 0xFB, 0x90, 0x00, .. new byte[413]]);
        return ms.ToArray();
    }

    void Put(string rel, byte[] data)
    {
        var f = Path.Combine(dir, rel);
        Directory.CreateDirectory(Path.GetDirectoryName(f)!);
        File.WriteAllBytes(f, data);
    }

    static List<(string kind, string who, string file)> Voices(VoiceDir v) =>
        JsonDocument.Parse(v.ListJson()).RootElement.GetProperty("voices").EnumerateArray().Select(e => (e.GetProperty("kind").GetString()!, e.GetProperty("who").GetString()!, e.GetProperty("file").GetString()!)).ToList();

    [Fact]
    public void No_folder_is_an_empty_list()
    {
        var v = Make();
        Assert.Equal("{\"voices\":[]}", v.ListJson());
        Assert.Null(v.Find("/voice/hit/a.wav"));
        Assert.Empty(log);
    }

    [Fact]
    public void Lists_shared_and_per_nickname_files()
    {
        Put("hit/으악.wav", Wav(1));
        Put("fall/b.mp3", Mp3(100));
        Put("재혁/fall/으아아 1.wav", Wav(3));
        Put("readme.txt", [1]); // 맨 위에 둔 파일은 안 봄
        var v = Make();
        var got = Voices(v);
        Assert.Equal([("hit", ""), ("fall", ""), ("fall", "재혁")], got.Select(x => (x.kind, x.who)));
        Assert.All(got, x => Assert.Matches("^/voice/[A-Za-z0-9%./_-]+$", x.file)); // 한글·빈칸은 % 로
        // 목록에 적힌 주소를 서버가 받아 푼 것으로 찾음. 받는 쪽이 % 를 한 번 더 붙였어도 같은 파일
        foreach (var x in got)
        {
            var path = StaticFiles.StrictDecode(x.file)!;
            Assert.True(File.Exists(v.Find(path)));
            Assert.Equal(v.Find(path), v.Find(StaticFiles.StrictDecode(x.file.Replace("%", "%25"))!));
        }
        Assert.Equal("audio/mpeg", VoiceDir.Mime(v.Find("/voice/fall/b.mp3")!));
    }

    // 맥에서 만든 폴더 이름 (자모가 풀린 한글) 도 게임 닉네임과 같은 글자로
    [Fact]
    public void Mac_folder_names_match_nicknames()
    {
        foreach (var n in new[] { "범준", "재혁 2", "갉wx", "ㅋㅋ", "" }) Assert.Equal(n, VoiceDir.Nfc(n.Normalize(NormalizationForm.FormD)));
        Put($"{"범준".Normalize(NormalizationForm.FormD)}/fall/b.wav", Wav(1));
        var v = Make();
        Assert.Equal(["범준"], Voices(v).Select(x => x.who));
        Assert.NotNull(v.Find(StaticFiles.StrictDecode(Voices(v)[0].file)!));
    }

    [Fact]
    public void Rejects_big_long_and_wrong_files()
    {
        Put("hit/ok.wav", Wav(4));
        Put("hit/big.wav", [.. Wav(1), .. new byte[VoiceDir.MAX_BYTES]]);
        Put("hit/long.wav", Wav(4.2));
        Put("hit/long.mp3", Mp3(200)); // 5.2초
        Put("hit/phone.m4a", new byte[100]);
        Put("hit/fake.wav", "<html>"u8.ToArray());
        Put("hit/fake.ogg", new byte[500]);
        Put("hit/fake.mp3", new byte[9000]);
        var v = Make();
        Assert.Equal(["/voice/hit/ok.wav"], Voices(v).Select(x => x.file));
        Assert.Null(v.Find("/voice/hit/big.wav"));
        Assert.Contains(log, l => l.Contains("hit/big.wav") && l.Contains("1MB 넘음"));
        Assert.Contains(log, l => l.Contains("hit/long.wav") && l.Contains("4초 넘음"));
        Assert.Contains(log, l => l.Contains("hit/long.mp3") && l.Contains("4초 넘음"));
        Assert.Contains(log, l => l.Contains("hit/phone.m4a") && l.Contains("tetrafall-voice"));
        Assert.Equal(7, log.Count);
        v.ListJson();
        Assert.Equal(7, log.Count); // 다시 훑어도 같은 말을 또 안 함
    }

    [Fact]
    public void Only_first_60_files()
    {
        for (int i = 0; i < VoiceDir.MAX_FILES + 3; i++) Put($"hit/{i:00}.wav", Wav(0.1));
        Assert.Equal(VoiceDir.MAX_FILES, Voices(Make()).Count);
        Assert.Equal(3, log.Count);
    }

    [Fact]
    public void No_way_out_of_the_folder()
    {
        Put("hit/a.wav", Wav(0.5));
        File.WriteAllBytes(dir + "-secret.wav", Wav(0.5));
        try
        {
            Put("재혁/hit/b..wav", Wav(0.5)); // 이름에 .. 이 든 것도 안 받음
            if (!OperatingSystem.IsWindows())
            {
                File.CreateSymbolicLink(Path.Combine(dir, "hit", "link.wav"), dir + "-secret.wav");
                Directory.CreateSymbolicLink(Path.Combine(dir, "밖"), Path.GetTempPath());
            }
            var v = Make();
            Assert.Equal(["/voice/hit/a.wav"], Voices(v).Select(x => x.file));
            var name = Path.GetFileName(dir) + "-secret.wav";
            foreach (var p in new[] { $"/voice/../{name}", $"/voice/hit/../../{name}", $"/voice/..%2f{name}", $"/voice/%2e%2e/{name}", $"/voice//{dir}-secret.wav", "/voice/hit/link.wav", "/voice/hit", "/voice/" })
                Assert.Null(v.Find(p));
            foreach (var bad in new[] { "..", ".", ".숨김", "a/b", "a\\b", "a\nb", "a%b", "" }) Assert.False(VoiceDir.SafeName(bad), bad);
            Assert.True(VoiceDir.SafeName("재혁 2"));
        }
        finally { File.Delete(dir + "-secret.wav"); }
    }

    [Fact]
    public void Deleted_file_disappears_without_restart()
    {
        Put("hit/a.wav", Wav(0.5));
        Put("hit/b.wav", Wav(0.5));
        var v = Make();
        Assert.Equal(2, Voices(v).Count);
        File.Delete(Path.Combine(dir, "hit", "a.wav"));
        Assert.Equal(["/voice/hit/b.wav"], Voices(v).Select(x => x.file));
        Assert.Null(v.Find("/voice/hit/a.wav"));
    }

    [Fact]
    public void Reads_length_of_real_ogg()
    {
        var root = AppContext.BaseDirectory;
        while (!File.Exists(Path.Combine(root, "shared", "config.js"))) root = Path.GetDirectoryName(root)!;
        var f = Path.Combine(root, "godot", "client", "audio", "comic", "voice_fall_0.ogg");
        Assert.InRange(VoiceDir.Seconds(File.ReadAllBytes(f), ".ogg") ?? -1, 0.2, 4);
    }
}
