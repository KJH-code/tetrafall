using Tetrafall.Core.Js;
using static Tetrafall.Core.GameUtil;

namespace Tetrafall.Core;

// 카드 효과에 쓰는 플레이어 상태 (만화 판만)
public sealed partial class Player
{
    public int balloons; // 매달린 풍선 (풍선 주먹에 맞음)
    public double balloonUntil, balloonAir = 1; // 풍선이 가는 때 · 공중 넉백 감쇠 배율
    public double stompReadyAt; // 스프링 신발: 다음 밟기
    public double plantReadyAt; // 화분 배달: 이 사람 머리 위로 다음 화분
    public bool hitAir; // 마지막으로 맞은 뒤 아직 발이 땅에 안 닿음
    public XY? duckIn; // 오리 튜브로 튀어 오르는 중: 안쪽 방향 (건물 벽에 막혀도 바닥 높이를 넘으면 다시 밈)
}

// 메아리 주먹 예약: 그 자리·그 방향·그 타를 at 에 한 번 더
public sealed class EchoHit
{
    public int by;
    public double at, x, y, z, yaw, k, n;
    public bool air, fixed_;
    public TAttack def = null!;
}

// 화분 배달 예약
public sealed class PlantDrop
{
    public int by, target;
    public double at;
}

// 카드 12장의 효과 (수치 ConfigRoof.cs CARD_*). 자리는 Game.CxWire.cs 가 이어 줌
public sealed partial class Game
{
    readonly List<EchoHit> echoes = new();
    readonly List<PlantDrop> plants = new();
    readonly HashSet<int> pots = new(); // 떨어지는 화분 (블록 id)

    // 화분인가: 유령 투하와 같은 모양이지만 자동 블록 수·간격에 안 끼어듦 (화분 카드가 판 전체의 블록을 줄이지 않게)
    bool IsPot(Piece piece) => pots.Contains(piece.id);

    static double Lv(double[] table, int lv) => table[Math.Min(lv, table.Length) - 1];

    static CardOwn? Own(Player? p, string id)
    {
        if (p != null) foreach (var c in p.cards) if (c.id == id) return c;
        return null;
    }

    static int LvCard(Player? p, string id) => Own(p, id)?.lv ?? 0;

    // 판마다 쓸 수 있는 횟수 (횟수 없는 카드는 null)
    static double[]? UsesOf(string id) => id switch { "duck" => C.CARD_DUCK_USES, "pot" => C.CARD_POT_USES, "swap" => C.CARD_SWAP_USES, _ => null };

    // 봇이 보는 자기 카드
    public static bool HasCard(Player p, string id) => LvCard(p, id) > 0;
    public static int UsesLeft(Player p, string id) => Own(p, id)?.left ?? 0;
    public static double FartRadius(Player p) => LvCard(p, "fart") is > 0 and var lv ? Lv(C.CARD_FART_R, lv) : 0;
    public static double StompRadius(Player p) => LvCard(p, "spring") is > 0 and var lv ? Lv(C.CARD_STOMP_R, lv) : 0;

    // ---------- 배율·횟수 ----------
    // p.cards → p.mods. 배율 카드가 없으면 null (곱셈 자체를 안 함)
    void CardsApply(Player p)
    {
        Mods? m = null;
        foreach (var c in p.cards)
        {
            if (UsesOf(c.id) is { } uses) c.left = (int)Lv(uses, c.lv);
            switch (c.id)
            {
                case "fist":
                    m ??= new Mods();
                    m.kbDealt *= Lv(C.CARD_FIST_KB, c.lv);
                    m.reach += Lv(C.CARD_FIST_REACH, c.lv);
                    m.rec *= Lv(C.CARD_FIST_REC, c.lv);
                    break;
                case "bean":
                    m ??= new Mods();
                    m.walk *= Lv(C.CARD_BEAN_WALK, c.lv);
                    m.dashCd *= Lv(C.CARD_BEAN_DASH_CD, c.lv);
                    m.reachTaken += Lv(C.CARD_BEAN_REACH_TAKEN, c.lv);
                    m.kbTaken *= Lv(C.CARD_BEAN_KB_TAKEN, c.lv);
                    break;
                case "spring":
                    m ??= new Mods();
                    m.jump *= Lv(C.CARD_SPRING_JUMP, c.lv) / C.JUMP_SPEED;
                    break;
                case "weight":
                    m ??= new Mods();
                    m.kbTaken *= Lv(C.CARD_WEIGHT_KB_TAKEN, c.lv);
                    m.walk *= Lv(C.CARD_WEIGHT_WALK, c.lv);
                    m.airJumps = 0;
                    break;
                case "fart":
                    m ??= new Mods();
                    m.dash *= Lv(C.CARD_FART_DASH, c.lv);
                    m.dashCd *= Lv(C.CARD_FART_CD_MS, c.lv) / C.DASH_COOLDOWN_MS;
                    m.airDashes = (int)Lv(C.CARD_FART_AIR, c.lv);
                    break;
                case "magnet":
                    m ??= new Mods();
                    m.kbDealt *= Lv(C.CARD_MAGNET_KB, c.lv);
                    break;
                case "balloon":
                    m ??= new Mods();
                    m.kbDealt *= Lv(C.CARD_BALLOON_KB, c.lv);
                    break;
            }
        }
        p.mods = m;
        p.airJumps = Math.Min(p.airJumps, AirJumpsMax(p)); // 10톤을 붙인 순간부터 2단 점프 없음 (연습)
    }

    void CardRoundStart()
    {
        echoes.Clear();
        plants.Clear();
        pots.Clear();
    }

    // 판 시작·연습 제자리: 횟수를 다시 채우고 붙은 것을 뗌
    void CardReset(Player p)
    {
        foreach (var c in p.cards) if (UsesOf(c.id) is { } uses) c.left = (int)Lv(uses, c.lv);
        p.balloons = 0;
        p.balloonUntil = p.stompReadyAt = p.plantReadyAt = 0;
        p.balloonAir = 1;
        p.duckIn = null;
        p.hitAir = false;
        p.hitAt = double.NegativeInfinity;
    }

    void CardKill(Player p)
    {
        p.balloons = 0;
        p.duckIn = null;
    }

    void UseCharge(CardOwn c, Player p, Player? with = null)
    {
        c.left--;
        double x = p.x, y = p.y, z = p.z;
        Emit(o =>
        {
            o.P("type", "cardUse").P("who", p.id).P("card", c.id).P("x", x).P("y", y).P("z", z);
            if (with != null) o.P("with", with.id);
        });
        Log($"  [카드] {p.name} {Cards.Get(c.id)!.name}{(with != null ? $" ↔ {with.name}" : "")} (남은 {c.left}번)");
    }

    // ---------- 때림·맞음 ----------
    // 볼링은 카드가 안 붙음 (부딪힌 것이지 때린 것이 아님)
    static bool CardHit(Player t, Player? by, Src? src) => by != null && by != t && src!.kind != "bowl";

    // 거꾸로 주먹: 옆 방향이 반대 → 맞은 사람이 내 등 뒤로
    void CardHitBefore(Player t, Player? by, Src? src, ref double dx, ref double dy)
    {
        if (!CardHit(t, by, src) || LvCard(by, "magnet") == 0) return;
        dx = -dx;
        dy = -dy;
    }

    void CardHitAfter(Player t, Player? by, Src? src, bool launch)
    {
        t.duckIn = null;
        if (by != null && by != t) (t.hitAt, t.hitAir) = (time, true);
        if (!CardHit(t, by, src)) return;
        int lv = LvCard(by, "balloon");
        if (lv > 0)
        {
            t.balloons = Math.Min(C.CARD_BALLOON_GRAV.Length, t.balloons + 1);
            t.balloonUntil = time + Lv(C.CARD_BALLOON_MS, lv);
            t.balloonAir = Lv(C.CARD_BALLOON_AIR, lv);
            Emit(o => o.P("type", "balloon").P("who", t.id).P("n", t.balloons));
        }
        lv = LvCard(by, "plant");
        if (lv > 0 && time >= t.plantReadyAt && (launch || C.CARD_PLANT_SKILLS.Contains(src!.kind)))
        {
            t.plantReadyAt = time + C.CARD_PLANT_CD_MS;
            for (int i = 0; i < Lv(C.CARD_PLANT_N, lv); i++) plants.Add(new PlantDrop { by = by!.id, target = t.id, at = time + C.CARD_PLANT_DELAY_MS + i * C.CARD_PLANT_GAP_MS });
        }
    }

    // 둘레의 상대를 바깥으로 (밟기·방귀·냄비). 겹쳐 서 있으면 fx·fy 쪽으로
    int CardBurst(Player p, string kind, double x, double y, double r, double dmg, double kb, double up, double fx, double fy)
    {
        int n = 0;
        foreach (var t in Players())
        {
            if (!Foe(p, t) || Math.Abs(t.z - p.z) > C.PLAYER_HEIGHT || JsMath.Hypot(t.x - x, t.y - y) > r) continue;
            double dx = t.x - p.x, dy = t.y - p.y;
            bool near = JsMath.Hypot(dx, dy) <= 0.05;
            bool hit = ApplyKnockback(t, near ? fx : dx, near ? fy : dy, kb, up, C.STUN_MS, dmg, new Src(p.id, kind));
            if (hit) n++;
            Emit(o => o.P("type", "hit").P("kind", kind).P("by", p.id).P("target", t.id).P("ok", hit));
        }
        return n;
    }

    // ---------- 스프링 신발: 세게 착지하면 둘레가 튕겨 나감 ----------
    void SpringLand(Player p, double fall)
    {
        if (fall < C.CARD_STOMP_FALL || time < p.stompReadyAt) return;
        int lv = LvCard(p, "spring");
        if (lv == 0 || phase != "playing") return;
        p.stompReadyAt = time + C.CARD_STOMP_CD_MS;
        double r = Lv(C.CARD_STOMP_R, lv);
        Emit(o => o.P("type", "stomp").P("who", p.id).P("x", p.x).P("y", p.y).P("z", p.z).P("r", r));
        int n = CardBurst(p, "stomp", p.x, p.y, r, Lv(C.CARD_STOMP_DMG, lv), Lv(C.CARD_STOMP_KB, lv), C.CARD_STOMP_UP, JsMath.Cos(p.yaw), JsMath.Sin(p.yaw));
        if (n > 0) Log($"  [카드] {p.name} 스프링 착지 ({n}명)");
    }

    // ---------- 방귀 대시: 대시하는 뒤쪽이 날아감 ----------
    void FartDash(Player p)
    {
        int lv = LvCard(p, "fart");
        if (lv == 0) return;
        double v = JsMath.Hypot(p.kbx, p.kby), ux = p.kbx / v, uy = p.kby / v; // 방금 넣은 대시 방향
        double r = Lv(C.CARD_FART_R, lv), x = p.x - ux * C.CARD_FART_BACK, y = p.y - uy * C.CARD_FART_BACK;
        Emit(o => o.P("type", "fart").P("who", p.id).P("x", x).P("y", y).P("z", p.z).P("r", r));
        int n = CardBurst(p, "fart", x, y, r, Lv(C.CARD_FART_DMG, lv), Lv(C.CARD_FART_KB, lv), C.CARD_FART_UP, -ux, -uy);
        if (n > 0) Log($"  [카드] {p.name} 방귀 ({n}명)");
    }

    // ---------- 떨어질 때: 바꿔치기 · 오리 튜브 (z < COMIC_VOID_Z 인 틱마다) ----------
    static void Refill(Player p)
    {
        p.airJumps = AirJumpsMax(p);
        p.airDashes = AirDashesMax(p);
    }

    // 자리를 옮긴 뒤 하던 것을 멈춤
    void StopMoves(Player p)
    {
        p.vz = p.kbx = p.kby = 0;
        p.kbHit = p.grounded = false;
        p.stunUntil = p.freezeUntil = p.chargeUntil = p.slamAt = p.zipUntil = 0;
        p.atk = null;
        p.star2 = null;
        p.windup = null;
        p.castQueued = null;
        p.atkQueued = false;
        p.duckIn = null;
        Refill(p);
        FlightReset(p);
        p.track.Clear(); // 되감기가 옮기기 전 자리와 섞이지 않게
    }

    // 지붕 밖에서 떨어지는 중 (바닥보다 아래): 자리를 바꿔 봐야 둘 다 죽음
    static bool Falling(Player p) => !p.grounded && p.z < 0;

    // pull = false 면 상대는 바꾼 자리 그대로 (전철 앞·시멘트 속)
    bool SwapVoid(Player p, bool pull)
    {
        if (Own(p, "swap") is not { left: > 0 } c || (!p.hitAir && time - p.hitAt > C.CARD_SWAP_HIT_MS)) return false;
        if (GetPlayer(p.lastHit?.by) is not { } a || a == p || !OnField(a) || Falling(a)) return false;
        UseCharge(c, p, a);
        (p.x, a.x) = (a.x, p.x);
        (p.y, a.y) = (a.y, p.y);
        (p.z, a.z) = (a.z, p.z);
        StopMoves(p);
        StopMoves(a);
        if (p.comboHits > 0) EndCombo(p); // 돌아온 자리에서 바로 또 맞지 않게 (콤보 뒤 무적)
        p.stunUntil = time + C.CARD_SWAP_DIZZY_MS;
        p.damage += C.CARD_SWAP_DMG;
        if (pull) PullToEdge(a);
        a.lastHit = new LastHit { by = p.id, kind = "swap", name = p.name };
        a.hitAt = p.hitAt = time;
        a.hitAir = p.hitAir = true; // 둘 다 카드가 있으면 다시 바뀌지만 각자 횟수까지
        return true;
    }

    // 바뀐 상대를 판 바로 밖 위로 당겨 놓음 (벽이 높은 맵은 그만큼 위). 거기가 막혔으면 바꾼 자리 그대로
    void PullToEdge(Player a)
    {
        var (x, y, z) = (a.x, a.y, a.z);
        a.x = Math.Clamp(x, edge - C.CARD_SWAP_OUT, W - edge + C.CARD_SWAP_OUT);
        a.y = Math.Clamp(y, edge - C.CARD_SWAP_OUT, D - edge + C.CARD_SWAP_OUT);
        a.z = C.CARD_SWAP_Z + SwapRise();
        if (InXY((int)Math.Floor(a.x), (int)Math.Floor(a.y)) || OverlappingSolid(Aabb(a)).Count > 0) (a.x, a.y, a.z) = (x, y, z);
    }

    bool DuckVoid(Player p)
    {
        if (Own(p, "duck") is not { left: > 0 } c) return false;
        UseCharge(c, p);
        StopMoves(p);
        double cx = Math.Max(edge + 0.5, Math.Min(W - edge - 0.5, p.x)), cy = Math.Max(edge + 0.5, Math.Min(D - edge - 0.5, p.y));
        double dx = cx - p.x, dy = cy - p.y, len = JsMath.Hypot(dx, dy);
        if (len < EPS) (dx, dy, len) = (W / 2.0 - p.x, D / 2.0 - p.y, Math.Max(EPS, JsMath.Hypot(W / 2.0 - p.x, D / 2.0 - p.y)));
        p.vz = C.CARD_DUCK_UP;
        p.duckIn = new XY(dx / len, dy / len);
        p.kbx = p.duckIn.x * C.CARD_DUCK_IN;
        p.kby = p.duckIn.y * C.CARD_DUCK_IN;
        return true;
    }

    // ---------- 냄비 모자: 깔릴 블록이 산산조각 ----------
    bool PotCrush(Player p, Piece piece)
    {
        if (piece.ghostBy == p.id) // 내 화분은 내 머리에선 깨지기만 (맞은 사람을 따라가며 때리다 제 화분에 깔려 죽지 않게)
        {
            DiscardPiece(piece, "제 화분");
            return true;
        }
        if (Own(p, "pot") is not { left: > 0 } c) return false;
        UseCharge(c, p);
        DiscardPiece(piece, "냄비 모자");
        p.ult = Math.Min(UltMax(p), p.ult + C.CARD_POT_ULT);
        CardBurst(p, "pot", p.x, p.y, Lv(C.CARD_POT_R, c.lv), C.CARD_POT_DMG, Lv(C.CARD_POT_KB, c.lv), C.CARD_POT_UP, JsMath.Cos(p.yaw), JsMath.Sin(p.yaw));
        return true;
    }

    // ---------- 풍선 ----------
    void BalloonGravity(Player p, ref double grav, ref double airDamp)
    {
        if (p.balloons == 0 || Truthy(p.slamAt)) return; // 탱크 R 내려찍기 준비 중엔 평소 중력 (시각에 터져서 공중에 떠 있으면 안 됨)
        grav *= C.CARD_BALLOON_GRAV[p.balloons - 1];
        airDamp *= p.balloonAir;
    }

    // 풍선에 매달려 떠 있으면 버둥거려 방향을 잘 못 틂 (물리와 스냅샷 pr.sp 가 같이 씀)
    static double BalloonSteer(Player p) => p.balloons > 0 && !p.grounded ? C.CARD_BALLOON_STEER : 1;

    void PopBalloons(Player p)
    {
        p.balloons = 0;
        Emit(o => o.P("type", "balloon").P("who", p.id).P("n", 0));
    }

    // ---------- 틱마다 ----------
    void UpdateCards()
    {
        foreach (var p in Players())
        {
            if (!OnField(p)) continue;
            if (p.balloons > 0)
            {
                var head = Aabb(p);
                head.z0 = head.z1;
                head.z1 += C.CARD_BALLOON_HEAD;
                if (time >= p.balloonUntil || p.z < C.CARD_BALLOON_POP_Z || OverlappingSolid(head).Count > 0) PopBalloons(p);
            }
            if (p.duckIn != null)
            {
                if (p.grounded || p.vz <= 0) p.duckIn = null;
                else if (p.z >= 0)
                {
                    p.kbx = p.duckIn.x * C.CARD_DUCK_IN;
                    p.kby = p.duckIn.y * C.CARD_DUCK_IN;
                    p.duckIn = null;
                }
            }
        }
        for (int i = 0; i < echoes.Count; i++)
        {
            if (time < echoes[i].at) continue;
            var e = echoes[i];
            echoes.RemoveAt(i--);
            EchoStrike(e);
        }
        for (int i = 0; i < plants.Count; i++)
        {
            var d = plants[i];
            if (time < d.at || (time < d.at + C.CARD_PLANT_WAIT_MS && GetPlayer(d.target) is { } t && time < t.stunUntil)) continue; // 경직이 풀리길 기다림: 보고 피할 수 있게
            plants.RemoveAt(i--);
            foreach (var q in plants) if (q.by == d.by && q.target == d.target && q.at >= d.at) q.at += time - d.at; // 늦어진 만큼 뒤 화분도 밀어 사이를 지킴 (겹치면 자리가 없어 사라짐)
            DropPlant(d);
        }
    }

    // ---------- 메아리 주먹 ----------
    // 평타를 낸 자리·방향·타를 예약. 메아리가 낸 타는 여기로 안 와서 메아리를 또 못 만듦
    void EchoBasic(Player p, Atk atk)
    {
        int lv = LvCard(p, "echo");
        var def = atk.def;
        if (lv == 0 || def.shell || def.note || def.glide || def.dive) return;
        bool single = atk.air && BasicSet(p.@char, p.form).air.Length == 1; // BasicHit 과 같은 기준: 공중 한 타짜리만 % 배율
        foreach (var ms in C.CARD_ECHO_MS[lv - 1])
            echoes.Add(new EchoHit { by = p.id, at = time + ms, x = p.x, y = p.y, z = p.z, yaw = p.yaw, k = Lv(C.CARD_ECHO_K, lv), n = atk.n, air = atk.air, fixed_ = def.star || (!single && !def.finish), def = def });
    }

    void EchoStrike(EchoHit e)
    {
        var p = GetPlayer(e.by);
        if (p == null || !OnField(p)) return;
        var S = C.NINJA_STAR;
        var def = e.def;
        double range = def.star ? S["range"] : Truthy(def.range) ? def.range!.Value : C.PUSH_RANGE;
        double cosHalf = JsMath.Cos((def.star ? S["angle"] : def.angle ?? C.PUSH_HALF_ANGLE_DEG) * Math.PI / 180);
        double fx = JsMath.Cos(e.yaw), fy = JsMath.Sin(e.yaw);
        Emit(o => o.P("type", "echo").P("who", p.id).P("x", e.x).P("y", e.y).P("z", e.z).P("yaw", e.yaw).P("n", e.n).P("air", e.air));
        double dmg = JsMath.Round((def.star ? S["dmg"] : U(def.dmg)) * e.k), kb = (def.star ? S["kb"] : U(def.kb)) * e.k, up = def.star ? S["up"] : U(def.up), stun = def.star ? S["stun"] : def.stun ?? C.STUN_MS;
        bool finish = def.finish && !def.star;
        int hits = 0;
        foreach (var t in Players())
        {
            if (!Foe(p, t)) continue;
            double dx = t.x - e.x, dy = t.y - e.y, dist = JsMath.Hypot(dx, dy);
            if (dist > ReachOf(p, t, range) || Math.Abs(t.z - e.z) > C.PLAYER_HEIGHT) continue;
            if (dist > C.BASIC_STEP_GAP && (dx * fx + dy * fy) / dist < cosHalf) continue;
            bool hit = ApplyKnockback(t, fx, fy, kb, up, stun, dmg, new Src(p.id, "echo"), finish, new KbOpts(e.fixed_, finish, true));
            if (hit) hits++;
            Emit(o => o.P("type", "hit").P("kind", "push").P("by", p.id).P("target", t.id).P("ok", hit).P("crit", false).P("n", e.n).P("air", e.air).P("finish", finish).P("echo", true));
        }
        if (hits > 0) Log($"  [카드] {p.name} 메아리 ({hits}명)");
    }

    // ---------- 화분 배달 ----------
    // 맞은 사람이 지금 있는 칸 위에서 1칸 블록. 유령 투하와 같은 블록이라 착지 신호·킬 판정이 따라옴 (ghostBy = 카드 주인)
    void DropPlant(PlantDrop d)
    {
        var by = GetPlayer(d.by);
        var t = GetPlayer(d.target);
        if (by == null || t == null || !OnField(t)) return;
        int x = (int)Math.Floor(t.x), y = (int)Math.Floor(t.y);
        if (!InXY(x, y)) return; // 판 밖으로 날아감
        int top = ColumnTop(x, y);
        if (top >= H) return;
        int pz = (int)Math.Min(Math.Max(top, Math.Floor(t.z)) + C.CARD_PLANT_UP, H - 1);
        if (pieces.Any(pc => pc.pz >= pz && pc.cells.Any(c => pc.px + c[0] == x && pc.py + c[1] == y))) return; // 바로 위에 다른 블록이 오는 중
        AddPiece(new Piece { shape = "ghost", cells = new[] { new[] { 0, 0 } }, px = x, py = y, pz = pz, landZ = top, fits = true }, pc =>
        {
            pots.Add(pc.id);
            pc.phase = "falling";
            pc.ghostBy = by.id;
            pc.ghostSlot = by.slot;
            pc.ghostColor = by.color;
            pc.stepMs = C.CARD_PLANT_STEP_MS;
            pc.nextStepAt = time + C.CARD_PLANT_STEP_MS;
        });
        Emit(o => o.P("type", "cardUse").P("who", by.id).P("card", "plant").P("x", x + 0.5).P("y", y + 0.5).P("z", pz).P("with", t.id));
        Log($"  [카드] {by.name} 화분 → {t.name} ({x},{y})");
    }
}
