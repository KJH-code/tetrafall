using Tetrafall.Core.Js;

namespace Tetrafall.Core;

// 게임 상태 (server/game.js). JS 처럼 생성자·Emit·Tick 만 여기, 메서드는 묶음 파일 Game.<묶음>.cs 에 partial 로
// (game-grid.js → Game.Grid.cs, char-ninja.js → Game.CharNinja.cs …). 같은 이름 메서드가 두 곳이면 컴파일 에러 (JS 의 시작 때 에러와 같음).
// 아직 안 옮긴 메서드는 Game.Todo.cs 에 NotImplementedException 으로 (옮기면 거기서 지움)
public sealed partial class Game
{
    readonly Action<string> logOut;
    readonly List<string> pendingLogs = new(); // 콤보 마무리 줄은 다음 로그 줄 뒤에
    public double countdownMs;
    public bool characters;
    public bool skyStairs; // 호스트 옵션 (판 사이에만 바꿈)
    public bool hpMode; // 체력전
    public bool roundEvents; // 돌발 이벤트 (고도 판 전용 옵션, 기본 끔 — Game.Events.cs)
    public bool fieldItems; // 필드 아이템 (고도 판 전용 방 옵션, 기본 끔 — Game.Items.cs)
    public double killsTarget; // 킬 점수전 목표 (판 시작 때)
    public double masterStallUntil; // 블록 마스터: 반격 아이템으로 마스터 편 다음 블록이 이때까지 안 나옴
    public double counterItemAt; // 블록 마스터: 다음 반격 아이템 시각
    public double masterDropStep; // 블록 마스터 하드드롭 빠르기 (판 시작 때, JS 는 startRound 전엔 undefined)
    public bool sky; // 이번 판에 하늘 계단이 도는지
    public int H = (int)C.GRID_H;
    public List<int> skyTops = new(); // 하늘 계단 사슬마다 맨 위 블록 id
    public double skyChains = 1;
    public double skyLavaMs = GameUtil.ByCount(C.SKY_LAVA_TRIGGER_BY_COUNT, C.MIN_PLAYERS); // 판 시작 때 인원별로 다시 정함
    public Func<double> rng = Random.Shared.NextDouble; // 서버 난수는 전부 여기 (해시·sim 은 Mulberry32)
    public double time; // 게임 시간 (ms)
    public string phase = "lobby"; // lobby | countdown | playing | over
    public readonly OrderedDictionary<int, Player> players = new(); // id → player (JS Map: 넣은 순서, 지우고 넣으면 끝으로)
    public int? hostId;
    public int W = (int)C.GRID_W, D = (int)C.GRID_D; // 판 크기 (판 시작 때 인원으로, FIELD_SIZES)
    public C.SpawnPt[] spawnPoints = C.SPAWN_POINTS;
    public byte[] grid;
    public int[] gridPiece; // 칸마다 착지한 블록 id (갈고리 R 덩어리)
    public double gridVersion;
    public List<Piece> pieces = new(); // 떨어지는·조종 중인 블록들
    public int pieceCounter;
    public Dictionary<long, int> pieceCells = new(); // 칸 키 → 블록 id (충돌용, 돌지 않으니 순서 상관없음)
    public Lava lava = new();
    public string botLevel = C.BOT_LEVEL_DEFAULT;
    public bool teamMode;
    public string mode = C.MODE_DEFAULT; // survival | master | kills | practice
    public int masterTurn;
    public double roundEndsAt;
    public OrderedDictionary<int, double> scores = new(); // 킬 점수전: 플레이어 id → 점수
    public Dictionary<string, double> teamScores = new() { ["red"] = 0, ["blue"] = 0 };
    public List<int> winnerIds = new();
    public readonly Dictionary<string, double> teamWins = new() { ["red"] = 0, ["blue"] = 0 };
    public string? winnerTeam;
    public string mapChoice = "flat";
    public string mapId = "flat";
    public double baseAvgHeight;
    public List<Item> items = new();
    public List<Projectile> projectiles = new();
    public List<Bomb> bombs = new();
    public OrderedDictionary<long, BBlock> bblocks = new(); // 건축가 블록: 칸 키 → 블록 (JS Map 순서)
    public List<BigBomb> bigBombs = new();
    public List<Hole> holes = new();
    public List<Quake> quakes = new();
    public Profiler? prof; // 틱 구간 재기 (LoadBench, 보통 null)
    public List<Shell> shells = new();
    public List<Note> notes = new();
    public int shellCounter;
    public int bgroup;
    public int bombCounter;
    public double roundNumber;
    public double roundStartTime;
    public double roundEndTime;
    public double countdownEndsAt;
    public int? winnerId;
    public List<Death> deaths = new(); // 이번 판 사망 기록
    public LastDeath? lastDeath;
    public Dictionary<string, double> landed = GameUtil.EmptyLanded();
    public readonly Dictionary<string, double> totals = new() { ["rounds"] = 0, ["crush"] = 0, ["fall"] = 0, ["lava"] = 0 };
    public readonly OrderedDictionary<string, Dictionary<string, double>> totalsByCount = new(); // 인원수별 누적 (JS 객체 키 순서 — 숫자 모양 키는 없음: '2인' 등)
    public double roundPlayerCount;
    public double roundBotCount;
    public readonly OrderedDictionary<int, BotBrain> bots = new(); // 봇 id (음수) → 머리
    public readonly OrderedDictionary<int, BotBrain> proxies = new(); // 끊긴 사람 id → 대신 조종하는 머리
    public int botCounter;
    public double nextSpawnAt;
    public double controlItemNextAt;
    public double powerItemNextAt;
    public bool gridDirty = true;
    List<string> events = new(); // 이벤트는 만들 때 JSON 글자로 (스냅샷에 그대로 붙임)
    public readonly Tune? tuneBase; // 방·sim 이 준 캐릭터별 조정 (Tune.cs, 모드 덮기 포함). null 이면 곱하지 않음 — 예전과 비트까지 같음
    public Tune? tune; // 지금 모드의 표 = tuneBase.For(mode): 모드가 바뀌는 곳 (SetMode·StartPractice) 과 StartRound 가 고름 — 판 밖 대기실 HpMax 도
                       // 고른 모드 표 (사이클 5 리뷰 F6). 판 중엔 모드를 못 바꿔 안 바뀜. 덮기 없는 모드면 tuneBase 그대로

    public readonly bool comic; // 만화 판 (매치 + 카드 + 날아가기, 고도 판 전용 — ConfigComic.cs). false 면 계산·난수·스냅샷·로그가 예전과 글자까지 같음

    // countdownMs: 판 시작 전 카운트다운 (서버 C.ROUND_COUNTDOWN_MS, 테스트 기본 0). characters·skyStairs·hpMode: JS 옵션과 같음. tune·comic: 고도 판 전용
    public Game(Action<string>? log = null, bool characters = false, bool skyStairs = false, double countdownMs = 0, bool hpMode = false, Tune? tune = null, bool comic = false)
    {
        logOut = log ?? (_ => { });
        this.countdownMs = countdownMs;
        this.characters = characters;
        this.skyStairs = skyStairs;
        this.hpMode = hpMode;
        this.comic = comic;
        if (comic)
        {
            this.skyStairs = this.hpMode = false; // 만화 판은 하늘 계단·체력전 없음
            mapChoice = C.COMIC_MAP_DEFAULT; // 판마다 바뀜 (Game.MapRules.cs PickMap)
            mapId = C.COMIC_MAP;
        }
        tuneBase = tune;
        this.tune = tune?.For(mode); // 처음 모드 (MODE_DEFAULT) 의 표
        grid = new byte[W * D * H];
        gridPiece = new int[grid.Length];
    }

    public void Log(string m)
    {
        logOut(m);
        FlushLogs();
    }

    public void FlushLogs()
    {
        while (pendingLogs.Count > 0)
        {
            var l = pendingLogs[0];
            pendingLogs.RemoveAt(0);
            logOut(l);
        }
    }

    // 다음 로그 줄 뒤에 찍을 줄 (콤보 마무리)
    public void LogLater(string m) => pendingLogs.Add(m);

    // 이벤트 하나 = JSON 객체 글자. 예: Emit(o => o.P("type", "land").P("who", id))
    public void Emit(Action<JsonOut> write)
    {
        var o = new JsonOut();
        o.Obj();
        write(o);
        o.EndObj();
        string json = o.ToString();
        events.Add(json);
        if (tutorial != null) tutorial.OnEvent(System.Text.Json.JsonDocument.Parse(json).RootElement); // 튜토리얼 완료 판정 (치명타·스킬·낙사 등)
    }

    public List<string> DrainEvents()
    {
        var out_ = events;
        events = new List<string>();
        return out_;
    }

    // JS this.players.values() (넣은 순서)
    public IEnumerable<Player> Players() => players.Values;

    public Player? GetPlayer(int? id) => id.HasValue && players.TryGetValue(id.Value, out var p) ? p : null;

    // ---------- 틱 ----------
    public void Tick(double dtMs)
    {
        FlushLogs();
        time += dtMs;
        if (phase == "countdown" && time >= countdownEndsAt) BeginPlay();
        if (comic) UseCmds(); // 만화 판: 사람마다 입력 하나
        if (match != null && phase == "over") UpdateMatch(); // 만화 판: 판 사이 (보여주기·카드 고르기·표지)
        if (phase != "playing") return;
        prof?.Begin();
        double dt = dtMs / 1000;
        foreach (var (id, brain) in bots.ToList())
        {
            var p = GetPlayer(id);
            if (p != null && p.alive) brain.Update(this, p);
            else if (p != null && C.GHOST_DROP_BOTS && GhostCd(p) == 0) brain.GhostDrop(this, p);
        }
        foreach (var (id, brain) in proxies.ToList())
        {
            var p = GetPlayer(id);
            if (p != null && p.alive && OnField(p)) brain.Update(this, p);
        }
        prof?.Lap("bots");
        UpdatePieces();
        prof?.Lap("pieces");
        double remaining = dt;
        while (remaining > 0)
        {
            double h = Math.Min(remaining, C.MAX_STEP_DT);
            foreach (var p in Players()) if (OnField(p)) IntegratePlayer(p, h);
            remaining -= h;
        }
        foreach (var p in Players()) if (p.grounded && p.alive && OnField(p)) p.lastGround = GroundKind(p);
        prof?.Lap("physics");
        UpdateCombat();
        if (comic) CxTick(dtMs);
        prof?.Lap("combat");
        if (hpMode) HpKnockouts();
        foreach (var p in comic ? Players().OrderBy(q => q.z).ToList() : Players().ToList()) // 만화 판: 같은 틱에 떨어지면 더 낮은 사람부터 (마지막 한 명은 남음)
        {
            if (comic && OnField(p) && p.z < C.COMIC_VOID_Z)
            {
                bool saved = false;
                CxVoid(p, ref saved);
                if (saved) continue;
            }
            if (OnField(p) && p.z < C.FALL_DEATH_Z) Kill(p, "fall");
        }
        if (mode == "kills")
        {
            foreach (var p in Participants()) if (!p.alive && p.respawnAt != 0 && time >= p.respawnAt) Respawn(p);
        }
        if (mode == "practice") UpdatePractice();
        TutorialUpdate(dtMs);
        UpdateLava(dtMs);
        UpdateItems();
        if (roundEvents) UpdateRoundEvents(dtMs);
        UpdateProjectiles(dt);
        if (shells.Count > 0) UpdateShells(dt);
        if (notes.Count > 0) UpdateNotes(dt);
        UpdateBombs();
        if (comic) RecordTrack(); // 이 틱 끝 자리 = 스냅샷에 실리는 자리 (되감기)
        prof?.Lap("rest");
        if (C.ROUND_TIME_LIMIT_MS > 0 && time - roundStartTime >= C.ROUND_TIME_LIMIT_MS)
        {
            Log("  시간 초과 → 무승부");
            EndRound(null);
            return;
        }
        CheckRoundEnd();
        prof?.Lap("rest");
    }

    // ---------- 만화 판 (comic) 연결점 ----------
    // 부르는 자리는 여기저기 심어 두고 본문은 Game.CxWire.cs 하나에서 구현 (docs/remake/interfaces.md 1절). 구현이 없으면 컴파일러가 부르는 줄까지 지움.
    // 부르는 줄은 모두 comic 일 때만 지나감 → 끈 판은 예전과 비트까지 같음
    public int edge; // 무너진 바깥 줄 수 (0 = 없음). InXY 가 씀 → 바닥·블록·봇이 한꺼번에 따라옴

    partial void CxRoundStart(); // StartRound 끝, 카운트다운 전
    partial void CxResetPlayer(Player p); // 판 시작마다 사람별 (연습에서 제자리로 돌아갈 때도)
    partial void CxCardsChanged(Player p); // p.cards 가 바뀐 뒤 → p.mods 다시 계산
    partial void CxTick(double dtMs); // UpdateCombat 뒤, 낙사 검사 앞 (playing)
    partial void CxHitBefore(Player t, Player? by, Src? src, ref double dx, ref double dy, ref double speed, ref double up, ref double gain);
    partial void CxHitAfter(Player t, Player? by, Src? src, double power, bool launch);
    partial void CxBasic(Player p, Atk atk, bool landed);
    partial void CxDash(Player p);
    partial void CxLand(Player p, double fallSpeed); // vz 를 0 으로 만들기 전 값 (양수)
    partial void CxWall(Player p, int axis, List<int[]> hits, double speed, ref bool pass); // pass = true 면 막지 않고 지나감
    partial void CxVoid(Player p, ref bool saved); // z < COMIC_VOID_Z 인 틱마다
    partial void CxCrush(Player p, Piece piece, ref bool saved);
    partial void CxKill(Player p, string cause);
    partial void CxGravity(Player p, ref double grav, ref double airDamp);
    partial void CxSnapshot(Js.JsonOut o); // roof 객체
    partial void CxSnapshotPlayer(Js.JsonOut o, Player p); // bal

    // ---------- 카드 배율 (mods 가 null 이면 원래 값 그대로) ----------
    public static double AirJumpsMax(Player p) => p.mods != null ? p.mods.airJumps : C.AIR_JUMPS;
    public static double AirDashesMax(Player p) => p.mods != null ? p.mods.airDashes : C.AIR_DASHES;
    public static double DashCdMs(Player p) => p.mods != null ? C.DASH_COOLDOWN_MS * p.mods.dashCd : C.DASH_COOLDOWN_MS;
    public static double DashSpeed(Player p) => p.mods != null ? C.DASH_SPEED * p.mods.dash : C.DASH_SPEED;
}
