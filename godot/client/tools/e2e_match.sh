#!/usr/bin/env bash
# 매치 끝까지 두 클라 (Z1): 방장 + 손님 + 봇 4 (6명 = 3승). 화면 없이 약 5~9분.
#   1판 고르기에서 손님 연결 끊김 → 같은 자리로 · 2판 고르기에서 방장이 나갔다가 코드로 다시 → 손님이 방장 · 표지에서 새 방장이 '한 매치 더' → 새 매치 1판에서 끝
# 성공 = 둘 다 스크립트 오류 0, 손님은 같은 자리 복귀 + 방장 됨 + 매치를 두 번 시작함. 서버 기록에 '매치 끝' 한 번.
# 쓰는 법: GODOT=… PORT=<이미 켠 서버 포트> LOG=<기록 폴더> bash godot/client/tools/e2e_match.sh
set -u
CLIENT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT=${GODOT:-godot}; PORT=${PORT:-3302}; LOG=${LOG:?기록 폴더}; MAX=${MAX:-900}; BOTS=${BOTS:-4}
mkdir -p "$LOG"; rm -f "$LOG/host.txt" "$LOG/guest.txt"
run() { timeout "$MAX" "$GODOT" --headless --path "$CLIENT" -- --server "ws://127.0.0.1:$PORT" --profile "$1" --auto "$@" > "$LOG/$1.txt" 2>&1; }
run host --bots "$BOTS" --wait-players $((BOTS + 2)) --name 방장 --at-stage "pick:2=return,play:1=none" --quit-after "$MAX" & H=$!
for _ in $(seq 1 60); do CODE=$(grep -oE "방 [A-Z]{4} 들어옴" "$LOG/host.txt" 2>/dev/null | head -1 | cut -d' ' -f2); [ -n "$CODE" ] && break; sleep 0.3; done
run guest --room "$CODE" --name 손님 --drop-at "$MAX" --at-stage "pick:1=drop,cover=start" --quit-after "$MAX" & G=$!
n=0
while kill -0 $G 2>/dev/null; do # 손님이 새 매치 1판에 들어가면 끝
  n=$(grep -c "매치 판 1 단계 play" "$LOG/guest.txt"); [ "$n" -ge 2 ] && break; sleep 1
done
sleep 4; kill $(pgrep -P $H) $(pgrep -P $G) 2>/dev/null; wait $H $G 2>/dev/null
err=$(cat "$LOG/host.txt" "$LOG/guest.txt" | grep -cE "SCRIPT ERROR|USER ERROR")
grep -hE "방장 됨|같은 자리|에서 (return|drop|start)|방 밖|cover" "$LOG/host.txt" "$LOG/guest.txt"
echo "스크립트 오류 $err · 새 매치 $([ "$n" -ge 2 ] && echo 시작함 || echo 못 시작) · 방장 넘김 $(grep -c '방장 됨' "$LOG/guest.txt") · 복귀 $(grep -c '같은 자리' "$LOG/guest.txt")"
[ "$err" -eq 0 ] && [ "$n" -ge 2 ] && grep -q "방장 됨" "$LOG/guest.txt" && grep -q "같은 자리" "$LOG/guest.txt"
