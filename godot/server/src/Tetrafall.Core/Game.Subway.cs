using Tetrafall.Core.Js;
using static Tetrafall.Core.GameUtil;

namespace Tetrafall.Core;

public sealed partial class Player
{
    public double trainSafe; // 이때까지 전철에 안 치임 (카드로 살아난 뒤)
}

// 지하철 (만화 판): 종이 울리고 SUB_WARN_MS 뒤 모든 선로에 전철이 지나감. 바깥 줄 무너짐은 옥상과 같음 (Game.Roof.cs)
public sealed partial class Game
{
    public List<int[]> lanes = new(); // 선로마다 {x0, x1} (양 끝 칸 포함). i 번째 전철은 짝수면 +y, 홀수면 −y 로 감
    public int trainN = 1; // 몇 번째 전철 (다음 또는 지금 달리는 것)
    bool trainOn, trainWarned;
    double trainAt; // 다음 전철이 오는 때 (MapClock)
    double trainGoAt; // 달리기 시작한 때 (게임 시각 — 판이 끝나도 화면에서는 마저 지나감)
    int trainLane; // 지금 사람을 친 선로 (사망 이벤트의 lane·dir)
    readonly HashSet<int> trainKicked = new(); // 이번 전철이 이미 찬 건축가 묶음

    static int LaneDir(int lane) => lane % 2 == 0 ? 1 : -1;

    // ---------- 배치 ----------
    // 짝수 판은 가운데에 붙은 두 줄 (좁으면 한 줄), 홀수 판은 가운데 한 칸 섬을 사이에 둔 두 줄
    public static List<int[]> SubLanes(int W)
    {
        int c = W / 2;
        if (W % 2 != 0) return new() { new[] { c - 2, c - 1 }, new[] { c + 1, c + 2 } };
        return W <= C.SUB_ONE_LANE_MAX ? new() { new[] { c - 1, c } } : new() { new[] { c - 2, c - 1 }, new[] { c, c + 1 } };
    }

    public bool OnTrack(int x) => lanes.Any(l => x >= l[0] && x <= l[1]);

    void SubBuild()
    {
        lanes = SubLanes(W);
        for (int x = 0; x < W; x++)
            for (int y = 0; y < D; y++)
                if (!OnTrack(x)) FillColumn(x, y, 0, RailIndex(x, y) >= 0 ? C.SUB_FLOOR_H + C.SUB_WALL_H : C.SUB_FLOOR_H);
        if (W % 2 == 0) // 홀수 판의 가운데는 승강장 섬이라 그대로
        {
            double side = W < C.MAP_PROPS_FROM ? C.SUB_SPAWN_SIDE : 0;
            var (a, b) = (spawnPoints[4], spawnPoints[5]);
            spawnPoints[4] = a with { x = lanes[0][0] - C.SUB_SPAWN_OUT, y = a.y + side };
            spawnPoints[5] = b with { x = lanes[^1][1] + 1 + C.SUB_SPAWN_OUT, y = b.y - side };
        }
        if (W >= C.MAP_PROPS_FROM)
        {
            int mid = D / 2 - 1;
            PutProp("bench", 1, mid, 1, C.SUB_BENCH_D, 1);
            PutProp("bench", W - 2, mid, 1, C.SUB_BENCH_D, 1);
            PutProp("vend", W - 2, C.SUB_VEND_Y, 1, 1, C.SUB_VEND_H);
        }
        trainN = 1;
        trainOn = trainWarned = false;
        trainAt = C.SUB_FIRST_MS;
    }

    // ---------- 전철 ----------
    double SubGapMs() => edge >= CrumbleMax() - 1 ? C.SUB_LAST_EVERY_MS : edge > 0 ? C.SUB_CRUMBLE_EVERY_MS : C.SUB_EVERY_MS;

    // 한 번 지나가는 동안 앞머리가 가는 거리
    double TrainPath() => D + 2 * C.SUB_OUT + C.SUB_LEN;

    // 다음 전철까지 ms (지나가는 중이면 0, 지하철이 아니면 null)
    public double? TrainLeft() => Rule.id != "subway" || phase != "playing" ? null : trainOn ? 0 : Math.Max(0, trainAt - MapClock());

    void SubTick()
    {
        if (!trainOn)
        {
            double left = trainAt - MapClock();
            if (!trainWarned && left <= C.SUB_WARN_MS)
            {
                trainWarned = true;
                Emit(o => o.P("type", "trainWarn").P("n", trainN).P("ms", Math.Max(0, left)));
            }
            if (left > 0) return;
            trainOn = true;
            trainGoAt = time;
            trainKicked.Clear();
            Emit(o => o.P("type", "trainGo").P("n", trainN));
            Log($"  [전철] {trainN}번째 @ {FmtTime(Elapsed())}");
        }
        double run = (time - trainGoAt) / 1000 * C.SUB_SPEED;
        TrainClear(run);
        TrainHit(run);
        if (run < TrainPath()) return;
        Emit(o => o.P("type", "trainEnd").P("n", trainN));
        trainOn = trainWarned = false;
        trainN++;
        trainAt = MapClock() + SubGapMs();
    }

    // run 칸을 달린 i 번째 전철의 앞머리와 몸이 걸친 y 범위
    (double head, double y0, double y1) TrainSpan(int lane, double run)
    {
        double head = LaneDir(lane) > 0 ? run - C.SUB_OUT : D + C.SUB_OUT - run;
        return LaneDir(lane) > 0 ? (head, head - C.SUB_LEN, head) : (head, head, head + C.SUB_LEN);
    }

    // 선로에 쌓인 것을 치움. 건축가 벽·집은 전철 가는 쪽으로 날아가고 (KickWall), 안 날아가면 같이 부서짐
    void TrainClear(double run)
    {
        bool changed = false;
        for (int i = 0; i < lanes.Count; i++)
        {
            var (_, y0, y1) = TrainSpan(i, run);
            for (int x = lanes[i][0]; x <= lanes[i][1]; x++)
            {
                for (int y = Math.Max(0, (int)Math.Floor(y0)); y < Math.Min(D, y1); y++)
                {
                    for (int z = 0; z < H; z++)
                    {
                        if (GridAt(x, y, z) == 0) continue;
                        if (bblocks.TryGetValue(CellKey(x, y, z), out var b))
                        {
                            if (trainKicked.Contains(b.group)) continue; // 쓰러지는 중인 집 앞면
                            if (KickWall(b, 0, LaneDir(i), 0))
                            {
                                trainKicked.Add(b.group);
                                continue;
                            }
                            bblocks.Remove(CellKey(x, y, z));
                        }
                        grid[Idx(x, y, z)] = 0;
                        gridPiece[Idx(x, y, z)] = 0;
                        changed = true;
                    }
                }
            }
        }
        if (changed) GridChanged();
    }

    // 한 틱에 한 명, 앞머리에 먼저 닿은 (앞머리에서 가장 뒤로 들어온) 사람부터. 같으면 피해 % 가 높은 사람 → 같이 치여도 마지막 한 명은 남음 (LastSide)
    void TrainHit(double run)
    {
        Player? who = null;
        double best = 0;
        foreach (var p in Players())
        {
            if (!OnField(p) || time < p.trainSafe || p.z > C.SUB_HIT_H || p.z <= -C.PLAYER_HEIGHT) continue;
            for (int i = 0; i < lanes.Count; i++)
            {
                double inX = Math.Min(p.x + C.PLAYER_HALF - lanes[i][0], lanes[i][1] + 1 - (p.x - C.PLAYER_HALF));
                var (head, y0, y1) = TrainSpan(i, run);
                if (inX <= C.SUB_EDGE_OK || p.y + C.PLAYER_HALF <= y0 || p.y - C.PLAYER_HALF >= y1) continue;
                double deep = (head - p.y) * LaneDir(i);
                if (who != null && (deep < best - EPS || (deep <= best + EPS && p.damage <= who.damage))) continue;
                (who, best, trainLane) = (p, deep, i);
            }
        }
        if (who == null) return;
        if (SaveVoid(who, false))
        {
            who.trainSafe = time + C.SUB_SAFE_MS;
            Emit(o => o.P("type", "trainSave").P("who", who.id));
            return;
        }
        Kill(who, "train");
    }

    // 사망·킬 이벤트: 어느 선로에서 어느 쪽으로 실려 갔는지
    void WriteTrainHit(JsonOut o, string cause)
    {
        if (cause == "train") o.P("dir", LaneDir(trainLane)).P("lane", trainLane);
    }

    // ---------- 스냅샷 ----------
    void WriteSub(JsonOut o)
    {
        double on = time - trainGoAt;
        bool run = trainOn && on / 1000 * C.SUB_SPEED < TrainPath(); // 판이 끝나면 틱이 멈추니 마저 지나간 뒤엔 다음 것까지 (멈춘 시계)
        o.Key("sub").Obj().Key("lanes").Arr();
        foreach (var l in lanes) o.Arr().Num(l[0]).Num(l[1]).EndArr();
        o.EndArr().Key("dir").Arr();
        for (int i = 0; i < lanes.Count; i++) o.Num(LaneDir(i));
        o.EndArr().P("in", run ? null : trainOn ? SubGapMs() : Math.Max(0, trainAt - MapClock())).P("on", run ? on : null);
        o.P("n", trainOn && !run ? trainN + 1 : trainN).P("v", C.SUB_SPEED).P("len", C.SUB_LEN).EndObj();
    }
}
