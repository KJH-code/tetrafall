#!/bin/bash
# Tetrafall 늘 켜진 서버 설치 (Ubuntu 24.04, 오라클 클라우드 무료 VM 기준 — 안내 docs/remake/server.md).
#   sudo bash install.sh [--tag <태그>] [--ip <공용 IP>]      다시 돌려도 됨 (이미 된 것은 그대로 두고 빠진 것만)
# 하는 일: 게임 전용 사용자 → 묶음 받기 (SHA256 확인) → 서버를 이 컴퓨터 안에서만 (127.0.0.1:3000) 켬 → 80·443 열기 → Caddy 가 https 주소를 받음
#   주소는 <IP>.sslip.io → <IP>.nip.io → IP 인증서 차례로 해 보고, 다 안 되면 임시 터널.
# 시험용 환경 변수: TF_NO_SYSTEMD=1 (systemd 가 없는 컨테이너: 켜기·스왑·방화벽·https 건너뜀), TF_UPDATE_API·TF_UPDATE_DL (받는 곳), TF_ACME_CA (시험 인증 기관), TF_HTTPS_WAIT (초)
set -euo pipefail

REPO=${TF_REPO:-KJH-code/tetrafall}
API=${TF_UPDATE_API:-https://api.github.com/repos/$REPO/releases?per_page=30}
DL=${TF_UPDATE_DL:-https://github.com/$REPO/releases/download}
BASE=/opt/tetrafall
VAR=/var/lib/tetrafall
ENV_FILE=/etc/tetrafall.env
LOG=/var/log/tetrafall-install.log
HTTPS_WAIT=${TF_HTTPS_WAIT:-75}
SWAP_MB=1024
CADDY_MIN=2.10.0 # 우리 설정이 필요로 하는 가장 낮은 판: IP 인증서의 profile 이 2.10 부터 (stream_close_delay 는 2.7 부터)
CADDY_REPO=https://dl.cloudsmith.io/public/caddy/stable
STEP=0
URL=''
TUNNEL=0
TMP_DIR=$(mktemp -d)
trap 'rm -rf -- "${TMP_DIR:?}"' EXIT

step() { STEP=$((STEP + 1)); printf '\n[%d/7] %s\n' "$STEP" "$*"; }
say() { printf '  %s\n' "$*"; }
die() { printf '\n안 됨: %s\n' "$*" >&2; exit 1; }
no_systemd() { [ "${TF_NO_SYSTEMD:-}" = 1 ]; }
get() { curl -fsSL --retry 3 --retry-all-errors --connect-timeout 15 -o "$2" "$1"; }
# 까는 동안의 영어 말은 기록 파일로 (실패하면 끝 몇 줄을 보여 줌).
# 갓 켠 우분투는 스스로 업데이트하느라 목록을 잠가 둘 때가 있음 → 풀릴 때까지 5분 (DPkg::Lock::Timeout 은 그 잠금은 안 기다림)
apt_get() {
  local end=$((SECONDS + 300)) told=0
  until DEBIAN_FRONTEND=noninteractive apt-get -y -qq -o Dpkg::Use-Pty=0 -o DPkg::Lock::Timeout=300 "$@" < /dev/null >> "$LOG" 2>&1; do
    if [ $SECONDS -ge $end ] || ! grep -q 'lock /var/lib/apt/lists' <<< "$(tail -3 "$LOG")"; then
      tail -4 "$LOG" | sed 's/^/  | /'
      return 1
    fi
    [ $told = 1 ] || say "우분투가 스스로 업데이트하는 중이라 기다려요 (길면 5분)"
    told=1
    sleep 3
  done
}

# /etc/tetrafall.env 한 줄: env_set 은 바꾸고, env_default 는 없을 때만 (손으로 고친 값은 둠)
env_get() { sed -n "s/^$1=//p" "$ENV_FILE" 2>/dev/null | tail -1; }
env_set() {
  sed -i "/^$1=/d" "$ENV_FILE"
  [ -z "$2" ] || echo "$1=$2" >> "$ENV_FILE"
}
env_default() { grep -q "^$1=" "$ENV_FILE" || echo "$1=$2" >> "$ENV_FILE"; }

packages() {
  local need=() p
  for p in curl jq unzip gnupg openssl ca-certificates; do dpkg -s "$p" > /dev/null 2>&1 || need+=("$p"); done
  [ ${#need[@]} -gt 0 ] || { say "이미 있음"; return 0; }
  apt_get update || die "프로그램 목록을 못 받았어요 (인터넷 확인)"
  apt_get install "${need[@]}" || die "필요한 프로그램을 못 깔았어요: ${need[*]}"
  say "깔음: ${need[*]}"
}

user_and_folders() {
  id tetrafall > /dev/null 2>&1 || useradd --system --home-dir "$VAR" --no-create-home --shell /usr/sbin/nologin tetrafall
  install -d -m 755 "$BASE" "$BASE/releases"
  install -d -m 755 -o tetrafall -g tetrafall "$VAR" "$VAR/logs" "$VAR/voice" "$VAR/voice/hit" "$VAR/voice/fall"
  [ -f "$ENV_FILE" ] || echo '# Tetrafall 서버 설정. 고친 뒤: sudo systemctl restart tetrafall' > "$ENV_FILE"
  chmod 644 "$ENV_FILE"
  env_default PORT 3000
  env_set TF_BIND 127.0.0.1 # 밖에는 https (Caddy) 로만
  env_default TF_TRUST_PROXY 1
  env_default TF_MAX_CONN 64
  env_default TF_MAX_CONN_IP 12
  env_default TF_MAX_ROOMS_IP 3
  env_default TF_VOICE_DIR "$VAR/voice"
  env_default TF_LOG_DIR "$VAR/logs"
  say "됨: 사용자 tetrafall, 설정 $ENV_FILE"
}

# 메모리가 1GB 라 모자랄 때를 위한 디스크 메모리
swap() {
  if no_systemd; then say "시험 모드: 건너뜀"; return 0; fi
  if [ -n "$(swapon --show --noheadings)" ]; then say "이미 있음"; return 0; fi
  if [ ! -f /swapfile ]; then
    fallocate -l "${SWAP_MB}M" /swapfile || dd if=/dev/zero of=/swapfile bs=1M count=$SWAP_MB status=none
  fi
  chmod 600 /swapfile
  if mkswap /swapfile > /dev/null 2>&1 && swapon /swapfile 2> /dev/null; then
    grep -q '^/swapfile ' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
    say "됨: ${SWAP_MB}MB"
  else
    mv /swapfile "$TMP_DIR/swapfile" # 못 쓰는 1GB 파일을 안 남김
    say "못 만듦 — 없어도 게임은 돼요"
  fi
}

# 묶음 풀기·켜기는 묶음 안의 tetrafall-update 가 함 (새 판 올리기와 같은 길). 여기서는 그 도구를 꺼내려고 묶음을 한 번 받음
game() {
  local tag=$1 plat file json sum tool args rc=0 t
  case $(uname -m) in
    aarch64 | arm64) plat=linux-arm64 ;;
    x86_64) plat=linux-x64 ;;
    *) die "이 컴퓨터 종류 ($(uname -m)) 의 묶음은 없어요" ;;
  esac
  file=tetrafall-$plat.zip
  if [ -z "$tag" ]; then
    json=$(curl -fsSL --retry 3 --retry-all-errors --connect-timeout 15 "$API") || die "릴리스 목록을 못 받았어요"
    tag=$(jq -r --arg f "$file" 'first(.[] | select(.draft | not) | select(any(.assets[]; .name == $f)) | .tag_name) // empty' <<< "$json")
    [ -n "$tag" ] || die "$file 이 든 릴리스가 없어요"
  fi
  [[ $tag =~ ^[A-Za-z0-9][A-Za-z0-9._+-]{0,63}$ ]] || die "이상한 태그 이름: $tag"
  get "$DL/$tag/SHA256SUMS" "$TMP_DIR/SHA256SUMS" || die "$tag 의 SHA256SUMS 를 못 받았어요 (태그 이름 확인)"
  sum=$(awk -v f="$file" '$2 == f || $2 == "*" f { print $1; exit }' "$TMP_DIR/SHA256SUMS")
  [[ $sum =~ ^[0-9a-f]{64}$ ]] || die "SHA256SUMS 에 $file 줄이 없어요"
  args=(--sums "$TMP_DIR/SHA256SUMS" "$tag")
  if [ "$(cat "$BASE/current/.sha256" 2>/dev/null)" = "$sum" ]; then
    say "묶음은 이미 받아 둠: $tag"
    tool=$BASE/current/deploy/tetrafall-update
  else
    say "받는 중: $tag"
    get "$DL/$tag/$file" "$TMP_DIR/$file" || die "묶음을 못 받았어요"
    echo "$sum  $TMP_DIR/$file" | sha256sum -c --status || die "받은 묶음이 깨졌어요 (SHA256 이 다름). 다시 돌려 주세요"
    unzip -q -j "$TMP_DIR/$file" "tetrafall-$plat/deploy/tetrafall-update" -d "$TMP_DIR" || die "묶음 안에 설치 도구가 없어요 (너무 옛 판)"
    tool=$TMP_DIR/tetrafall-update
    args=(--zip "$TMP_DIR/$file" "${args[@]}")
  fi
  bash "$tool" "${args[@]}" 2>&1 | sed 's/^/  /' || rc=${PIPESTATUS[0]}
  [ "$rc" = 0 ] || [ "$rc" = 3 ] || die "게임 서버가 안 켜졌어요 (위 글)"
  for t in update doctor voice tunnel; do ln -sfn "$BASE/current/deploy/tetrafall-$t" "/usr/local/bin/tetrafall-$t"; done
  no_systemd || systemctl enable --quiet tetrafall
}

# 오라클 우분투는 22 (SSH) 말고 다 막혀 있음 (맨 끝 REJECT 줄) → 80·443 을 그 줄보다 앞에. 여러 번 돌려도 한 줄씩만
ports() {
  if no_systemd; then say "시험 모드: 건너뜀"; return 0; fi
  if command -v ufw > /dev/null && [[ $(ufw status) == *'Status: active'* ]]; then
    ufw allow 80/tcp > /dev/null
    ufw allow 443/tcp > /dev/null
    say "됨 (ufw)"
    return 0
  fi
  command -v iptables > /dev/null || { say "막는 규칙이 없음"; return 0; }
  local port at
  for port in 443 80; do
    while iptables -D INPUT -p tcp -m tcp --dport $port -j ACCEPT 2> /dev/null; do :; done
    at=$(iptables -L INPUT -n --line-numbers | awk '$2 == "REJECT" || $2 == "DROP" { print $1; exit }')
    if [ -n "$at" ]; then iptables -I INPUT "$at" -p tcp -m tcp --dport $port -j ACCEPT
    else iptables -A INPUT -p tcp -m tcp --dport $port -j ACCEPT; fi
  done
  # 껐다 켜도 남게 (오라클 우분투에는 이미 있음)
  if ! command -v netfilter-persistent > /dev/null && ! command -v ufw > /dev/null; then
    apt_get update && apt_get install iptables-persistent || true
  fi
  if command -v netfilter-persistent > /dev/null; then netfilter-persistent save > /dev/null 2>&1; fi
  say "됨: 이 컴퓨터의 80·443. 오라클 화면에서도 따로 열어야 해요 (server.md 4단계)"
}

# 깔린 (또는 apt 가 깔려는) Caddy 가 우리 설정을 읽을 만큼 새 판인가
caddy_new() { [ -n "$1" ] && dpkg --compare-versions "$1" ge "$CADDY_MIN"; }
caddy_now() { ! command -v caddy > /dev/null || caddy version 2> /dev/null | sed -n '1s/^v\{0,1\}\([0-9][^ ]*\).*/\1/p'; }

# 우분투에 든 caddy 는 옛 판이라 공식 저장소에서. 받다가 하나라도 실패하면 아무것도 안 깔고 멈춤 → 다시 돌리면 처음부터.
# 옛 판이 이미 깔려 있으면 (예전 설치가 남긴 것) 새 판으로 올림
caddy_install() {
  local old key=/usr/share/keyrings/caddy-stable-archive-keyring.gpg list=/etc/apt/sources.list.d/caddy-stable.list next
  old=$(caddy_now)
  if caddy_new "$old"; then return 0; fi
  [ -z "$old" ] || say "옛 Caddy ($old) 를 새 판으로 올림"
  get "$CADDY_REPO/gpg.key" "$TMP_DIR/caddy.key" 2>> "$LOG" || return 1
  gpg --batch --yes --dearmor -o "$TMP_DIR/caddy.gpg" "$TMP_DIR/caddy.key" 2>> "$LOG" || return 1
  get "$CADDY_REPO/debian.deb.txt" "$TMP_DIR/caddy.list" 2>> "$LOG" || return 1
  install -m 644 "$TMP_DIR/caddy.gpg" "$key" || return 1
  install -m 644 "$TMP_DIR/caddy.list" "$list" || return 1
  apt_get update || return 1
  # apt 는 저장소 하나를 못 받아도 넘어가고, 그러면 우분투의 옛 판을 고름 → 깔기 전에 확인
  next=$(LC_ALL=C apt-cache policy caddy | awk '/Candidate:/ { print $2 }')
  caddy_new "$next" || { say "Caddy 공식 저장소에서 새 판을 못 받음 (지금 받을 수 있는 것: ${next:-없음})"; return 1; }
  apt_get install -o Dpkg::Options::=--force-confold caddy || return 1 # 우리가 쓴 Caddyfile 을 두고 올림 (안 그러면 물어보다가 멈춤)
  caddy_new "$(caddy_now)"
}

public_ip() {
  local u ip
  for u in https://api.ipify.org https://checkip.amazonaws.com https://ifconfig.me/ip; do
    ip=$(curl -4 -fsS -m 10 "$u" 2> /dev/null | tr -d '[:space:]' || true)
    if [[ $ip =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then echo "$ip"; return 0; fi
  done
  return 1
}

# caddy_text <주소> <공용 IP>: 그 주소로 켤 Caddy 설정 글
caddy_text() {
  local host=$1 ip=$2 text global='' tls=''
  text=$(cat "$BASE/current/deploy/Caddyfile")
  if [ "$host" = "$ip" ]; then # IP 주소로 온 손님은 이름을 안 알려 줌 → 기본 인증서를 정해 둠. IP 인증서는 'shortlived' (약 6일, Caddy 가 알아서 갱신) 만 됨
    global="default_sni $ip"
    tls=$'tls {\n\t\tissuer acme {\n\t\t\tprofile shortlived\n\t\t}\n\t}'
  fi
  [ -z "${TF_ACME_CA:-}" ] || global+=$'\n\t'"acme_ca $TF_ACME_CA"
  text=${text//__SITE__/$host}
  text=${text//__GLOBAL__/$global}
  text=${text//__TLS__/$tls}
  printf '%s\n' "$text"
}

# 그 주소로 Caddy 를 켜고 인증서가 나올 때까지 기다림. 인증서는 밖에서 80 으로 들어와 확인한 뒤에만 나오므로, 나왔으면 밖에서도 열린 것
https_try() {
  local host=$1 ip=$2 end
  if [ -f /etc/caddy/Caddyfile ] && ! grep -q tetrafall /etc/caddy/Caddyfile; then cp /etc/caddy/Caddyfile /etc/caddy/Caddyfile.bak; fi
  caddy_text "$host" "$ip" > /etc/caddy/Caddyfile
  caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile > /dev/null 2>&1 || { say "Caddy 설정이 안 맞음 ($host)"; return 1; }
  systemctl enable --quiet caddy
  systemctl reload-or-restart caddy || systemctl restart caddy || return 1
  end=$((SECONDS + HTTPS_WAIT))
  while [ $SECONDS -lt $end ]; do
    if [[ $(curl -fsS -m 5 --noproxy '*' --connect-to "$host:443:127.0.0.1:443" "https://$host/health" 2> /dev/null) == *'"ok":true'* ]]; then return 0; fi
    sleep 2
  done
  return 1
}

# 설정을 바꾼 뒤 다시 켜고, 답할 때까지 기다림 (안 기다리면 '끝' 이 나온 바로 뒤의 점검·접속이 꺼진 줄 앎)
restart_game() {
  local end=$((SECONDS + 20))
  systemctl restart tetrafall
  until curl -fsS --noproxy '*' -m 3 "http://127.0.0.1:$(env_get PORT)/health" > /dev/null 2>&1; do
    [ $SECONDS -lt $end ] || return 1
    sleep 0.5
  done
}

https() {
  local ip=$1 dash host now
  if no_systemd; then say "시험 모드: 건너뜀"; return 0; fi
  caddy_install || die "https 를 맡는 프로그램 (Caddy) 을 못 받았어요. 게임 서버는 켜져 있어요. 받는 곳이 잠깐 안 되는 것일 수 있으니 몇 분 뒤 다시: sudo bash install.sh"
  [ -n "$ip" ] || ip=$(public_ip) || die "공용 IP 를 못 알아냈어요. 오라클 화면의 공용 IP 로: sudo bash install.sh --ip <공용 IP>"
  dash=${ip//./-}
  now=$(env_get TF_PUBLIC_URL)
  now=${now#https://}
  # 지난번에 된 주소 (IP 가 그대로면) 를 먼저 → 친구에게 준 주소가 안 바뀜
  for host in $(printf '%s\n' "$now" "$dash.sslip.io" "$dash.nip.io" "$ip" | grep -F -e "$dash" -e "$ip" | awk '!seen[$0]++'); do
    say "해 보는 중: https://$host (최대 ${HTTPS_WAIT}초)"
    if https_try "$host" "$ip"; then URL=https://$host; break; fi
    say "안 됨"
  done
  if [ -n "$URL" ]; then
    if [ "$(env_get TF_PUBLIC_URL)" != "$URL" ] || [ -n "$(env_get TF_ONLINE)" ]; then
      env_set TF_PUBLIC_URL "$URL"
      env_set TF_ONLINE ''
      restart_game || die "게임 서버가 다시 안 켜졌어요. 까닭 보기: sudo journalctl -u tetrafall -n 30"
    fi
    say "됨: $URL"
    return 0
  fi
  say "https 인증서를 못 받았어요. 가장 흔한 까닭은 오라클 화면에서 80·443 을 아직 안 연 것 (server.md 4단계)."
  journalctl -u caddy -n 200 --no-pager -o cat 2> /dev/null | grep -o '"detail":"[^"]*"' | tail -1 | sed 's/^/  Caddy 의 말: /' || true
  say "그동안 쓸 임시 주소 (터널) 를 켭니다. 서버를 껐다 켜면 주소가 바뀌어요."
  if "$BASE/current/deploy/tetrafall-tunnel" on 2>&1 | sed 's/^/  /'; then
    URL=$("$BASE/current/deploy/tetrafall-tunnel" url || true)
    TUNNEL=1
  fi
}

main() {
  local tag='' ip=''
  while [ $# -gt 0 ]; do
    case $1 in
      --tag) tag=${2:-}; shift ;;
      --ip) ip=${2:-}; shift ;;
      *) die "모르는 옵션: $1 (--tag <태그>, --ip <공용 IP>)" ;;
    esac
    shift || true
  done
  [ "$(id -u)" = 0 ] || die "앞에 sudo 를 붙여 주세요: sudo bash install.sh"
  command -v apt-get > /dev/null || die "우분투에서만 돼요 (Ubuntu 24.04)"
  [ -z "$ip" ] || [[ $ip =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || die "IP 모양이 이상해요: $ip"
  if ! no_systemd && [ ! -d /run/systemd/system ]; then die "systemd 가 없는 컴퓨터예요 (시험이면 TF_NO_SYSTEMD=1)"; fi

  step "필요한 프로그램"
  packages
  step "사용자와 폴더"
  user_and_folders
  step "디스크 메모리 (스왑)"
  swap
  step "게임 서버"
  game "$tag"
  step "이 컴퓨터의 80·443 열기"
  ports
  step "https 주소"
  https "$ip"
  step "끝"
  if [ -n "$URL" ]; then
    printf '\n  친구에게 줄 주소 (브라우저로 열면 바로 됨):   %s\n' "$URL"
    printf '  PC 판 설정 창 [서버 주소] 칸에 넣을 글:       wss://%s\n\n' "${URL#https://}"
    [ $TUNNEL = 0 ] || printf '  ※ 임시 주소예요. 오라클 화면에서 80·443 을 연 뒤 이 명령을 한 번 더 돌려 주세요: sudo bash install.sh\n\n'
  elif ! no_systemd; then
    printf '\n  서버는 켜졌지만 밖에서 들어올 주소를 아직 못 받았어요. 오라클 화면에서 80·443 을 연 뒤 한 번 더: sudo bash install.sh\n\n'
  fi
  printf '  새 판 올리기: sudo tetrafall-update     잘 도는지 보기: sudo tetrafall-doctor\n'
}

main "$@"
