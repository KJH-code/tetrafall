using Tetrafall.Core.Js;
using static Tetrafall.Core.GameUtil;

namespace Tetrafall.Core;

public sealed partial class Player
{
    public double mud; // 시멘트에 잠긴 시간 ms (SITE_SET_MS 에 굳음)
    public bool inMud; // 지금 잠겨 있는지 (mudIn·mudOut 이벤트)
}

// 공사장 (만화 판): 가운데 철골 단, 자라는 거푸집 벽, 차오르는 시멘트. 바깥 줄은 안 무너짐
public sealed partial class Game
{
    public double siteZ = -1; // 시멘트 표면 (없으면 −1)
    int siteStep; // 지금까지 오르기 시작한 번수
    bool mudWarned;
    double mudKillAt; // 이때부터 다음 사람이 굳음 (MapClock)

    // ---------- 배치 ----------
    // 철골 단 높이: 꼭대기에서 바깥으로 한 칸마다 한 층 낮아짐 → 어디서든 한 칸씩 오름
    public static int SiteHill(int W, int x, int y)
    {
        var hill = ByCount(C.SITE_HILL, W);
        double c = (W - 1) / 2.0, r = Math.Max(Math.Abs(x - c), Math.Abs(y - c));
        return Math.Max(0, hill[1] - Math.Max(0, (int)Math.Round(r - (hill[0] - 1) / 2.0)));
    }

    // 거푸집 벽 높이: step 번 오르기 시작했을 때
    static int SiteRimH(int step) => Math.Max(C.SITE_RIM_H, step + C.SITE_RIM_H);

    void SiteBuild()
    {
        for (int x = 0; x < W; x++) for (int y = 0; y < D; y++) if (RailIndex(x, y) < 0) FillColumn(x, y, 0, SiteHill(W, x, y));
        siteStep = 0;
        siteZ = -1;
        mudWarned = false;
        mudKillAt = 0;
        SiteRim();
        if (W < C.MAP_PROPS_FROM) return;
        PutProp("drum", 1, C.SITE_DRUM_Y, 1, 1, 1);
        PutProp("drum", W - 2, D - 1 - C.SITE_DRUM_Y, 1, 1, 1);
    }

    void SiteRim()
    {
        foreach (var (x, y) in RimCells()) FillColumn(x, y, 0, SiteRimH(siteStep));
    }

    // 벽이 자랄 때 그 위 사람은 안쪽으로 밀림 (안 그러면 벽을 타고 끝없이 버팀). 벽 밖으로 나간 사람은 그냥 떨어짐
    void PushOffRim()
    {
        double lo = 1 + C.PLAYER_HALF + C.SITE_TOUCH;
        foreach (var p in Players())
        {
            if (!OnField(p) || p.x < 0 || p.y < 0 || p.x > W || p.y > D) continue;
            double x = Math.Clamp(p.x, lo, W - lo), y = Math.Clamp(p.y, lo, D - lo);
            if ((x == p.x && y == p.y) || p.z < SiteRimH(siteStep) - 1 - EPS) continue; // 벽 안쪽 바닥에 붙어 선 사람은 그대로
            (p.x, p.y) = (x, y);
            EjectFromBlocks(p);
            Log($"  [거푸집] {p.name} 벽에서 안쪽으로 밀림");
        }
    }

    // ---------- 시멘트 ----------
    // k 번째 (0부터) 오름이 시작하는 때 (MapClock)
    public static double SiteAt(int k) => C.SITE_FIRST_MS + Math.Min(k, C.SITE_FAST_FROM - 1) * C.SITE_EVERY_MS + Math.Max(0, k - (C.SITE_FAST_FROM - 1)) * C.SITE_FAST_MS;

    // step 번 오른 뒤의 표면
    static double SiteLevel(int step) => step - C.SITE_DIP;

    // 격자 천장까지 쌓인 기둥도 잠길 때까지. 연습은 철골 꼭대기가 남을 때까지만 오르고, 다음 오름 때 빠졌다가 처음부터
    int SiteSteps() => mode == "practice" ? ByCount(C.SITE_HILL, W)[1] : H + 1;

    bool SiteRising() => siteStep > 0 && MapClock() < SiteAt(siteStep - 1) + C.SITE_RISE_MS;

    // 다음 오름까지 ms · 그때 멈출 높이 (더 안 오르면 null). 봇이 봄
    public (double left, double z)? SiteNext() => Rule.id != "site" || phase != "playing" || siteStep >= SiteSteps() ? null : (Math.Max(0, SiteAt(siteStep) - MapClock()), SiteLevel(siteStep + 1));

    // 지금 (오르는 중이면 다 오른 뒤) 의 표면. 봇이 봄
    public double SiteTop() => siteStep > 0 ? SiteLevel(siteStep) : -1;

    public bool InMud(Player p) => p.z < siteZ - C.SITE_TOUCH && Rule.id == "site" && p.x >= 0 && p.y >= 0 && p.x <= W && p.y <= D;

    void SiteTick(double dtMs)
    {
        double left = SiteAt(siteStep) - MapClock();
        if (siteStep < SiteSteps())
        {
            if (!mudWarned && left <= C.SITE_WARN_MS)
            {
                mudWarned = true;
                Emit(o => o.P("type", "mudWarn").P("step", siteStep + 1).P("z", SiteLevel(siteStep + 1)).P("ms", Math.Max(0, left)));
            }
            if (left <= 0) SiteRise();
        }
        else if (mode == "practice" && left <= 0) SiteDrain();
        if (siteStep > 0)
        {
            double from = siteStep > 1 ? SiteLevel(siteStep - 1) : 0, k = Math.Clamp((MapClock() - SiteAt(siteStep - 1)) / C.SITE_RISE_MS, 0, 1);
            siteZ = from + (SiteLevel(siteStep) - from) * k;
        }
        foreach (var p in Players())
        {
            if (!OnField(p)) continue;
            bool on = InMud(p);
            p.mud = on ? Math.Min(C.SITE_SET_MS, p.mud + dtMs) : Math.Max(0, p.mud - dtMs * C.SITE_DRAIN);
            if (on == p.inMud) continue;
            p.inMud = on;
            Emit(o => o.P("type", on ? "mudIn" : "mudOut").P("who", p.id));
        }
        MudSet();
    }

    void SiteRise()
    {
        siteStep++;
        mudWarned = false;
        SiteRim();
        GridChanged();
        PushOffRim();
        Emit(o => o.P("type", "mudRise").P("step", siteStep).P("z", SiteLevel(siteStep)).P("ms", C.SITE_RISE_MS));
        Log($"  [시멘트] {siteStep}번째 오름 → {JsNumber.ToFixed(SiteLevel(siteStep), 1)}칸 @ {FmtTime(Elapsed())}");
    }

    // 연습: 시멘트가 빠지고 벽도 처음 높이로
    void SiteDrain()
    {
        mapFrom = Elapsed();
        siteStep = 0;
        siteZ = -1;
        mudKillAt = 0;
        foreach (var (x, y) in RimCells()) for (int z = C.SITE_RIM_H; z < H; z++) grid[Idx(x, y, z)] = 0;
        GridChanged();
    }

    // SITE_SET_MS 를 잠겨 있던 사람이 굳음: 가장 낮은 사람부터 한 번에 한 명, SITE_GAP_MS 간격
    void MudSet()
    {
        if (MapClock() < mudKillAt) return;
        var p = Players().Where(q => OnField(q) && q.inMud && q.mud >= C.SITE_SET_MS).OrderBy(q => q.z).ThenByDescending(q => q.damage).FirstOrDefault();
        if (p == null) return;
        if (SaveVoid(p, false))
        {
            p.mud = 0;
            Emit(o => o.P("type", "mudSave").P("who", p.id));
            return;
        }
        mudKillAt = MapClock() + C.SITE_GAP_MS;
        Kill(p, "mud");
    }

    // ---------- 스냅샷 ----------
    void WriteSite(JsonOut o)
    {
        bool rising = SiteRising(), last = siteStep >= SiteSteps();
        o.Key("site").Obj().P("z", siteZ).P("step", siteStep).P("in", rising || last ? null : Math.Max(0, SiteAt(siteStep) - MapClock()));
        o.P("rim", SiteRimH(siteStep)).P("top", SiteLevel(rising || last ? siteStep : siteStep + 1)).EndObj();
    }
}
