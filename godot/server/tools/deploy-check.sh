#!/bin/bash
# 늘 켜진 서버 설치를 깨끗한 우분투 24.04 (systemd 가 도는 도커 상자) 에서 처음부터 끝까지 돌려 봄. 명령과 '이렇게 나오면 됨' 은 docs/remake/server.md 에서 그대로 읽어 씀.
#   godot/server/tools/deploy-check.sh [--bundle <묶음 zip>] [--log <화면을 남길 폴더>] [--keep]
#     --bundle : 이미 만든 tetrafall-linux-x64.zip (ARM 이면 linux-arm64). 없으면 package.mjs 로 만듦 (dotnet 필요)
#     --keep   : 끝나도 상자를 안 지움 (들여다볼 때)
# 필요한 것: 리눅스 (도커 데스크톱은 상자 주소로 바로 못 들어감), 도커 (--privileged 상자), node 22, unzip, curl. 4분쯤 걸림.
# 상자 둘을 바깥과 끊긴 도커 네트워크에 켬: ① 서버 (오라클 우분투처럼 22 말고 다 막힌 1GB 컴퓨터) ② 가짜 인터넷 (GitHub 릴리스·인증 기관·IP 알려 주는 곳·Caddy 저장소 흉내).
# 밖에서 받는 것은 상자 그림을 만들 때 한 번뿐. 회사·클라우드 프록시 뒤면 HTTPS_PROXY 와 CURL_CA_BUNDLE 을 그대로 씀 (상자 그림에는 안 남김).
set -Eeuo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../../.." && pwd)
DEPLOY=$ROOT/godot/server/deploy
DOC=$ROOT/docs/remake/server.md
REPO=KJH-code/tetrafall
IMAGE=tf-deploy-check
NAME=tf-d2-$$
BOX=$NAME-server
NET=$NAME-internet
PUBLIC_NET=203.0.113 # server.md 에 적힌 보기 주소. 상자 안에서만 붙임 (도커 네트워크 대역으로 쓰면 이 컴퓨터의 길을 가로챌 수 있음)
PUBLIC_IP=$PUBLIC_NET.7
HOST=${PUBLIC_IP//./-}.sslip.io
NEW_IP=$PUBLIC_NET.8 # 서버 IP 가 바뀌었을 때
NEW_HOST=${NEW_IP//./-}.nip.io # 그때는 sslip.io 가 안 되는 날로
MEM=1g
CPUS=1
V1=v9.9.1-check V2=v9.9.2-check BAD_EXE=v9.9.3-check BAD_SHA=v9.9.4-check
PASS=0 FAILS=()
BUNDLE='' LOG_DIR='' KEEP=0 HOLD_PID=''
WORK=$(mktemp -d)

case $(uname -m) in
  aarch64 | arm64) PLAT=linux-arm64 ;;
  *) PLAT=linux-x64 ;;
esac

title() { printf '\n== %s\n' "$*"; }
die() { printf '멈춤: %s\n' "$*" >&2; exit 1; }
cleanup() {
  [ -z "$HOLD_PID" ] || kill "$HOLD_PID" 2> /dev/null || true
  if [ $KEEP = 1 ]; then
    echo "상자를 남겨 둠: docker exec -it $BOX bash   (지우기: docker rm -f $BOX $NET; docker network rm $NAME)"
    return
  fi
  docker rm -f -v "$BOX" "$NET" > /dev/null 2>&1 || true
  docker network rm "$NAME" > /dev/null 2>&1 || true
  rm -rf -- "${WORK:?}"
}
trap cleanup EXIT
trap 'exit 130' INT TERM
trap 'echo "멈춤: $LINENO 번째 줄 ($BASH_COMMAND)" >&2' ERR

# check <설명> <명령…>: 명령이 0 으로 끝나면 됨
check() {
  local what=$1
  shift
  if "$@" > "$WORK/check.out" 2>&1; then
    PASS=$((PASS + 1))
    echo "[됨]    $what"
  else
    FAILS+=("$what")
    echo "[안 됨] $what"
    tail -5 "$WORK/check.out" | sed 's/^/        | /'
  fi
}
root() { docker exec -e LANG=C.UTF-8 "$BOX" "$@"; }
# screen <이름> <글>: 재혁이 치는 것처럼 (ubuntu 사용자, 집 폴더) 돌리고 나온 화면을 남김. 종료 코드는 RC
screen() {
  RC=0
  { printf '$ %s\n' "$2"; docker exec -u ubuntu -w /home/ubuntu -e HOME=/home/ubuntu -e LANG=C.UTF-8 "$BOX" timeout 600 bash -c "$2" 2>&1; } > "$LOG_DIR/$1.txt" || RC=$?
  sed 's/^/    /' "$LOG_DIR/$1.txt"
}
rc_is() { [ "$RC" = "$1" ] || { echo "종료 코드 $RC (바란 것 $1)"; return 1; }; }
rc_bad() { [ "$RC" != 0 ] || { echo "종료 코드가 0"; return 1; }; }
said() { grep -qF -- "$2" "$LOG_DIR/$1.txt" || { echo "화면에 없는 줄: $2"; return 1; }; }
# server.md 의 '## <제목>' 절에서 n 번째 ``` 토막
doc_block() { awk -v h="## $1" -v n="$2" '/^## / { on = index($0, h) == 1; next } on && /^[ ]*```/ { if (open) { open = 0 } else { open = 1; k++ } next } on && open && k == n' "$DOC"; }
# 그 토막의 줄이 모두 화면에 있나 (빈 줄 빼고, 글자 그대로)
said_block() {
  local line n=0
  while IFS= read -r line; do
    [ -n "${line// /}" ] || continue
    n=$((n + 1))
    said "$1" "$line" || return 1
  done <<< "$2"
  [ $n -gt 0 ] || { echo "server.md 에서 토막을 못 찾음"; return 1; }
}
# 판 이름·숫자만 다른 것은 같게 보고 견줌
said_like() {
  local norm='s/v[0-9]+\.[0-9]+\.[0-9]+[A-Za-z0-9.-]*/TAG/g; s/linux-(arm|x)64/PLAT/g; s/[0-9]+/N/g; s/^ +//'
  sed -E "$norm" "$LOG_DIR/$1.txt" > "$LOG_DIR/.like.txt"
  said_block .like "$(sed -E "$norm" <<< "$2")"
}
health() { root curl -fsS --noproxy '*' -m 3 http://127.0.0.1:3000/health; }
alive_as() { [ "$(health | jq_ .tag)" = "$1" ] || { health; return 1; }; }
jq_() { root_in jq -r "$1"; }
root_in() { docker exec -i "$BOX" "$@"; }
main_pid() { root systemctl show tetrafall -p MainPID --value; }
wait_for() { # wait_for <초> <명령…>
  local end=$((SECONDS + $1))
  shift
  until "$@" > /dev/null 2>&1; do
    [ $SECONDS -lt $end ] || return 1
    sleep 1
  done
}

# ---------- 준비 ----------

build_image() {
  local args=(--network host) ctx=$WORK/image
  mkdir -p "$ctx"
  cp "$DEPLOY/install.sh" "$ctx/"
  # 프록시가 있으면 (그 프록시의 인증서도) 그림을 만드는 동안만 빌려 줌
  local proxy=${HTTPS_PROXY:-${https_proxy:-}} ca=${CURL_CA_BUNDLE:-}
  if [ -n "$proxy" ]; then args+=(--build-arg "https_proxy=$proxy"); fi
  if [ -n "$ca" ]; then args+=(--secret "id=ca,src=$ca"); fi
  cat > "$ctx/net.sh" << 'EOF'
# 프록시 뒤에서 apt·curl 쓰기 (그림에는 안 남는 자리에만 적음)
: > /tmp/apt.conf
if [ -n "${https_proxy:-}" ]; then
  sed -i 's#http://#https://#g' /etc/apt/sources.list.d/ubuntu.sources
  echo "Acquire::https::Proxy \"$https_proxy\";" >> /tmp/apt.conf
fi
if [ -s /run/secrets/ca ]; then
  echo 'Acquire::https::CAInfo "/run/secrets/ca";' >> /tmp/apt.conf
  export CURL_CA_BUNDLE=/run/secrets/ca
fi
export APT_CONFIG=/tmp/apt.conf DEBIAN_FRONTEND=noninteractive
EOF
  cat > "$ctx/mirror.sh" << 'EOF'
# Caddy 저장소 가운데 apt 가 이 컴퓨터에서 읽는 것만 /srv/repo 에 (주소 모양 그대로)
arch=$(dpkg --print-architecture) dist=deb/debian/dists/any-version to=/srv/repo/public/caddy/stable
fetch() { mkdir -p "$(dirname "$to/$1")"; get "$CADDY_REPO/$1" "$to/$1"; }
fetch gpg.key
fetch debian.deb.txt
fetch $dist/InRelease
awk -v a="main/binary-$arch/" '/^[A-Z0-9a-z]+:$/ { sec = substr($1, 1, length($1) - 1); next } index($3, a) == 1 { print sec, $1, $3 }' "$to/$dist/InRelease" > /tmp/files
for f in $(awk '{ print $3 }' /tmp/files | sort -u); do fetch "$dist/$f"; done
while read -r sec sum f; do # Acquire-By-Hash
  mkdir -p "$to/$dist/$(dirname "$f")/by-hash/$sec"
  cp "$to/$dist/$f" "$to/$dist/$(dirname "$f")/by-hash/$sec/$sum"
done < /tmp/files
fetch "deb/debian/$(apt-cache show --no-all-versions caddy | sed -n 's/^Filename: //p')"
mkdir -p /srv/bin
cp /usr/bin/caddy /srv/bin/caddy
apt-get purge -y -qq caddy > /dev/null
rm -rf /etc/caddy /usr/share/keyrings/caddy-stable-archive-keyring.gpg
EOF
  cat > "$ctx/Dockerfile" << 'EOF'
FROM ubuntu:24.04
# 오라클 우분투에 처음부터 있는 것
RUN --mount=type=bind,source=net.sh,target=/mnt/net.sh --mount=type=secret,id=ca,mode=0444 --mount=type=tmpfs,target=/tmp \
  set -e; . /mnt/net.sh; apt-get update -qq; \
  apt-get install -y -qq --no-install-recommends systemd systemd-sysv dbus sudo curl ca-certificates openssl gnupg iproute2 iptables iptables-persistent procps > /dev/null; \
  rm -f /usr/sbin/policy-rc.d
# install.sh 가 apt 로 까는 것 (jq·unzip·ffmpeg) 은 받아만 둠 → 상자가 바깥 없이도 진짜 apt 로 깔게. 우분투에 든 옛 caddy 도 (진짜 서버에서 apt 가 고를 수 있는 것)
RUN --mount=type=bind,source=net.sh,target=/mnt/net.sh --mount=type=secret,id=ca,mode=0444 --mount=type=tmpfs,target=/tmp \
  set -e; . /mnt/net.sh; mkdir -p /srv/apt/partial; \
  apt-get install -y -qq --no-install-recommends --download-only -o Dir::Cache::archives=/srv/apt jq unzip ffmpeg caddy > /dev/null; \
  cd /srv/apt; rm -rf partial lock; \
  for f in *.deb; do dpkg-deb -f "$f"; echo "Filename: ./$f"; echo "Size: $(stat -c %s "$f")"; echo "SHA256: $(sha256sum "$f" | cut -d' ' -f1)"; echo; done > Packages
# Caddy 공식 저장소: install.sh 의 caddy_install 을 진짜 저장소에 대고 한 번 돌려 보고, 그 저장소를 그대로 베껴 둠 (서명까지 — 가짜 인터넷이 내줌).
# 그 실행 파일은 가짜 인터넷이 쓰고, 서버 상자에서는 지움 (install.sh 가 처음부터 깔게)
RUN --mount=type=bind,source=net.sh,target=/mnt/net.sh --mount=type=bind,source=mirror.sh,target=/mnt/mirror.sh --mount=type=bind,source=install.sh,target=/mnt/install.sh --mount=type=secret,id=ca,mode=0444 --mount=type=tmpfs,target=/tmp \
  bash -c 'set -e; . /mnt/net.sh; . <(grep -vx "main \"\$@\"" /mnt/install.sh); caddy_install || { cat "$LOG"; exit 1; }; rm -f "$LOG"; caddy version; . /mnt/mirror.sh'
# 이 뒤로 apt 는 받아 둔 것만
RUN cd /etc/apt/sources.list.d && rm -f ubuntu.sources caddy-stable.list && rm -rf /var/lib/apt/lists/* \
  && printf 'Types: deb\nURIs: file:/srv/apt\nSuites: ./\nTrusted: yes\n' > check.sources \
  && echo 'ubuntu ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/90-ubuntu
# 오라클 우분투의 방화벽: 22 말고 다 막음
RUN printf '%s\n' '*filter' ':INPUT ACCEPT [0:0]' ':FORWARD ACCEPT [0:0]' ':OUTPUT ACCEPT [0:0]' \
  '-A INPUT -m state --state RELATED,ESTABLISHED -j ACCEPT' '-A INPUT -p icmp -j ACCEPT' '-A INPUT -i lo -j ACCEPT' \
  '-A INPUT -p tcp -m state --state NEW -m tcp --dport 22 -j ACCEPT' '-A INPUT -j REJECT --reject-with icmp-host-prohibited' \
  '-A FORWARD -j REJECT --reject-with icmp-host-prohibited' COMMIT > /etc/iptables/rules.v4
STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
EOF
  docker build -q "${args[@]}" -t "$IMAGE" "$ctx" > /dev/null
}

# 시험 릴리스 넷: 처음 판·새 판·안 켜지는 판·받다가 깨진 판
make_releases() {
  if [ -z "$BUNDLE" ]; then
    node "$HERE/package.mjs" --targets "$PLAT" --no-godot --out "$WORK/dist" > "$LOG_DIR/package.txt" 2>&1 || { tail -20 "$LOG_DIR/package.txt"; die "묶음을 못 만듦"; }
    BUNDLE=$WORK/dist/tetrafall-$PLAT.zip
  fi
  mkdir -p "$WORK/x" "$WORK/net/www"
  unzip -q "$BUNDLE" -d "$WORK/x"
  [ -f "$WORK/x/tetrafall-$PLAT/Tetrafall.Server" ] || die "묶음 안에 tetrafall-$PLAT/ 이 없음: $BUNDLE"
  rm -rf "$WORK/x/tetrafall-$PLAT/deploy"
  cp -R "$DEPLOY" "$WORK/x/tetrafall-$PLAT/deploy" # 묶음이 옛것이어도 지금 스크립트로
  cat > "$WORK/releases.mjs" << 'EOF'
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
const [tool, box, www, installer, v1, v2, badExe, badSha] = process.argv.slice(2);
const { writeZip, sha256Sums } = await import(pathToFileURL(tool));
const exe = path.join(box, 'Tetrafall.Server');
const good = fs.readFileSync(exe);
for (const tag of [v1, v2, badExe, badSha]) {
  const dir = path.join(www, tag);
  fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(path.join(box, 'version.json'), `${JSON.stringify({ tag, commit: '' })}\n`);
  fs.writeFileSync(exe, tag === badExe ? good.subarray(0, 1 << 20) : good, { mode: 0o755 }); // 앞 1MB 만 = 안 켜짐
  const zip = path.join(dir, `${path.basename(box)}.zip`);
  writeZip(box, zip);
  fs.copyFileSync(installer, path.join(dir, 'install.sh'));
  fs.writeFileSync(path.join(dir, 'SHA256SUMS'), sha256Sums([zip, path.join(dir, 'install.sh')]));
  if (tag === badSha) {
    const b = fs.readFileSync(zip);
    b[b.length >> 1] ^= 1;
    fs.writeFileSync(zip, b);
  }
}
EOF
  node "$WORK/releases.mjs" "$HERE/package.mjs" "$WORK/x/tetrafall-$PLAT" "$WORK/net/www/$REPO/releases/download" "$DEPLOY/install.sh" "$V1" "$V2" "$BAD_EXE" "$BAD_SHA"
}

# publish <태그…>: 가짜 GitHub 의 릴리스 목록 (맨 앞이 가장 새 것). 진짜 API 처럼 여러 줄로
publish() {
  local tag f sep='' s2
  {
    echo '['
    for tag in "$@" v0.{29..1}.0-old; do
      printf '%s  {\n    "tag_name": "%s",\n    "draft": false,\n    "prerelease": true,\n    "assets": [\n' "$sep" "$tag"
      sep=$',\n' s2=''
      [[ $tag != *-old ]] || { printf '    ],\n    "body": "%05000d"\n  }' 0; continue; } # 서버 묶음이 없던 판들 (진짜 목록은 150KB 쯤)
      for f in "tetrafall-$PLAT.zip" SHA256SUMS install.sh; do
        printf '%s      {\n        "name": "%s",\n        "browser_download_url": "https://github.com/%s/releases/download/%s/%s"\n      }' "$s2" "$f" "$REPO" "$tag" "$f"
        s2=$',\n'
      done
      printf '\n    ]\n  }'
    done
    printf '\n]\n'
  } > "$WORK/net/api.json"
}

start_boxes() {
  local ip
  docker network create --internal "$NAME" > /dev/null
  echo "$PUBLIC_IP" > "$WORK/net/ip.txt"
  cat > "$WORK/net/Caddyfile" << EOF
{
	skip_install_trust
	auto_https disable_redirects
}
api.github.com {
	tls internal
	root * /srv/net
	rewrite /repos/$REPO/releases /api.json
	file_server
}
github.com {
	tls internal
	root * /srv/net/www
	file_server
}
api.ipify.org {
	tls internal
	root * /srv/net
	rewrite * /ip.txt
	file_server
}
dl.cloudsmith.io {
	tls internal
	@off file {
		root /srv/net
		try_files /caddy-off
	}
	respond @off 503
	@index {
		path */dists/*
		file {
			root /srv/net
			try_files /caddy-index-off
		}
	}
	respond @index 503
	root * /srv/repo
	file_server
}
acme-v02.api.letsencrypt.org {
	tls internal
	rewrite /directory /acme/local/directory
	acme_server
}
EOF
  docker run -d --name "$NET" --network "$NAME" --cap-add NET_ADMIN --add-host "$HOST:$PUBLIC_IP" --add-host "$NEW_HOST:$NEW_IP" -v "$WORK/net:/srv/net:ro" "$IMAGE" \
    /srv/bin/caddy run --config /srv/net/Caddyfile > /dev/null
  ip=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$NET")
  docker run -d --name "$BOX" --hostname tetrafall --network "$NAME" --privileged --cgroupns=host -v /sys/fs/cgroup:/sys/fs/cgroup:rw --tmpfs /run \
    -m "$MEM" --cpus "$CPUS" \
    --add-host "api.github.com:$ip" --add-host "github.com:$ip" --add-host "api.ipify.org:$ip" --add-host "dl.cloudsmith.io:$ip" --add-host "acme-v02.api.letsencrypt.org:$ip" "$IMAGE" > /dev/null
  booted # 다 뜨기 전에 넣으면 켜질 때 /tmp 를 치우는 것과 겹쳐 가끔 실패함
  # 가짜 인증 기관을 서버 상자만 믿게
  wait_for 30 docker exec "$NET" test -s /root/.local/share/caddy/pki/authorities/local/root.crt || { docker logs --tail 20 "$NET"; die "가짜 인터넷이 안 켜짐"; }
  docker exec "$NET" cat /root/.local/share/caddy/pki/authorities/local/root.crt > "$WORK/ca.crt"
  docker cp -q "$WORK/ca.crt" "$BOX:/usr/local/share/ca-certificates/check.crt"
  root update-ca-certificates > "$WORK/check.out" 2>&1 || { cat "$WORK/check.out"; die "시험용 인증 기관을 못 넣음"; }
}

# 켠 뒤 (다시 켤 때마다): systemd 가 다 뜰 때까지, 공용 IP 붙이기
booted() {
  wait_for 60 is_up || { root systemctl --failed --no-pager || true; die "상자의 systemd 가 안 떴어요"; }
  root ip addr add "$PUBLIC_IP/32" dev eth0
  BOX_IP=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$BOX")
}
is_up() { case $(root systemctl is-system-running 2> /dev/null) in running | degraded) return 0 ;; *) return 1 ;; esac; }

# 오라클 화면의 80·443 (가짜 인터넷 → 서버 길). 닫힘 = 답 없이 버려짐, 열림 = 공용 IP 가 상자 주소로 바뀌어 들어감 (오라클의 1:1 주소 바꾸기처럼)
close_cloud_ports() { docker exec "$NET" sh -c "ip route add $PUBLIC_NET.0/24 dev eth0 && iptables -A OUTPUT -d $PUBLIC_NET.0/24 -j DROP"; }
open_cloud_ports() { docker exec "$NET" sh -c "iptables -D OUTPUT -d $PUBLIC_NET.0/24 -j DROP && iptables -t nat -A OUTPUT -d $PUBLIC_NET.0/24 -j DNAT --to-destination $BOX_IP"; }
shut_cloud_ports() { docker exec "$NET" sh -c "iptables -t nat -D OUTPUT -d $PUBLIC_NET.0/24 -j DNAT --to-destination $BOX_IP && iptables -A OUTPUT -d $PUBLIC_NET.0/24 -j DROP"; }

# ---------- 바깥 손님 ----------

# guest <초> [hold]: 상자 밖에서 https 주소로 들어가 봇 방을 만들고 판이 시작돼 스냅샷이 올 때까지. hold 면 그대로 붙어 있음
guest() {
  cat > "$WORK/guest.mjs" << 'EOF'
import dns from 'node:dns';
const [url, ip, sec, hold] = process.argv.slice(2);
dns.lookup = (h, o, cb) => { // 주소 이름은 그대로 두고 상자로 감 (인증서 이름까지 확인됨)
  if (typeof o === 'function') cb = o;
  if (o?.all) cb(null, [{ address: ip, family: 4 }]);
  else cb(null, ip, 4);
};
const no = (m) => { console.error(m); process.exit(1); };
const late = setTimeout(() => no(`${sec}초 안에 스냅샷이 안 옴`), sec * 1000);
const h = await (await fetch(`https://${url}/health`)).json().catch((e) => no(`https 안 됨: ${e.cause ?? e}`));
const ws = new WebSocket(`wss://${url}`);
let n = 0;
ws.onerror = (e) => no(`웹소켓 안 됨: ${e.message ?? ''} ${e.error?.cause ?? ''}`);
ws.onopen = () => ws.send(JSON.stringify({ type: 'create', nick: '손님' }));
ws.onmessage = (e) => {
  const m = JSON.parse(e.data);
  if (m.type === 'welcome') {
    if (m.proto !== h.proto) no(`welcome proto ${m.proto} ≠ /health ${h.proto}`);
    ws.send(JSON.stringify({ type: 'start' }));
  }
  if (m.type !== 'state' || m.phase !== 'playing' || ++n !== 30) return;
  clearTimeout(late);
  console.log(`봇 방에서 스냅샷 ${n}개, 사람 ${m.players.length}명 (봇 ${m.players.filter((p) => p.bot).length}), 판 ${h.tag}`);
  if (m.players.length < 2) no('봇이 없음');
  if (!hold) process.exit(0);
};
EOF
  env -u NODE_OPTIONS -u NODE_USE_ENV_PROXY NODE_EXTRA_CA_CERTS="$WORK/ca.crt" node "$WORK/guest.mjs" "$HOST" "$BOX_IP" "$@"
}
port_open() { timeout 5 bash -c "exec 3<>/dev/tcp/$BOX_IP/$1" 2> /dev/null; }
port_shut() { ! port_open "$1"; }

# ---------- 차례 ----------

t_caddy_retry() {
  title "Caddy 받는 곳이 안 되는 날의 설치 → 다시 돌리면 고쳐짐 (server.md 7단계 글자 그대로)"
  publish "$V1"
  close_cloud_ports
  touch "$WORK/net/caddy-off" # 저장소 전체가 안 됨
  screen install-no-caddy "$(doc_block '7단계' 1)"
  check "바로 멈춤 (0 이 아님)" rc_bad
  check "까닭과 다시 할 명령을 알려 줌" said install-no-caddy "몇 분 뒤 다시: sudo bash install.sh"
  check "80·443 탓을 안 함" bash -c "! grep -q '80·443 을 아직 안 연' '$LOG_DIR/install-no-caddy.txt'"
  check "그래도 게임 서버는 켜짐 ($V1)" alive_as "$V1"
  check "우분투의 옛 Caddy 를 안 깖" no_caddy
  rm "$WORK/net/caddy-off"
  touch "$WORK/net/caddy-index-off" # 열쇠·주소는 받아지고 목록만 안 됨 (apt 는 이걸 넘어가고 우분투의 옛 판을 고름)
  screen install-no-index "sudo bash install.sh"
  check "목록만 안 될 때도 멈춤" rc_bad
  # apt 가 목록을 못 받고도 됐다고 하는 경우 (전에 한 번 받아 둔 저장소): 깔기 전에 판을 보고 멈춤
  docker exec "$BOX" bash -c "source <(grep -vx 'main \"\$@\"' /home/ubuntu/install.sh); get() { : > \"\$2\"; }; gpg() { :; }; install() { :; }; apt_get() { [ \$1 = update ] || echo 깔아 버림; }; if caddy_install; then echo 종료 0; else echo 종료 1; fi" > "$LOG_DIR/caddy-candidate.txt" 2>&1 || true
  check "우분투의 옛 판뿐이면 깔기 전에 멈춤" bash -c "grep -q '새 판을 못 받음 (지금 받을 수 있는 것: 2\.6' '$LOG_DIR/caddy-candidate.txt' && grep -qx '종료 1' '$LOG_DIR/caddy-candidate.txt' && ! grep -q 깔아 '$LOG_DIR/caddy-candidate.txt'"
  check "이때도 옛 Caddy 를 안 깖" no_caddy
  rm "$WORK/net/caddy-index-off"
  # 예전 install.sh 가 남긴 서버: 옛 판 + 우리가 쓴 설정
  root bash -c 'mv /etc/apt/sources.list.d/caddy-stable.list /root/ && apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq caddy && mv /root/caddy-stable.list /etc/apt/sources.list.d/ && echo "# tetrafall" > /etc/caddy/Caddyfile' > "$WORK/check.out" 2>&1 || { tail -5 "$WORK/check.out"; die "옛 Caddy 를 못 깖"; }
  root caddy version | sed 's/^/    옛 판: /'
  check "옛 판이 깔린 서버가 됨" bash -c "docker exec $BOX caddy version | grep -q '2\.6\.'"
  open_cloud_ports
  screen install-caddy-fixed "sudo bash install.sh"
  check "다시 돌리니 성공" rc_is 0
  check "옛 판을 새 판으로 올림" said install-caddy-fixed "옛 Caddy (2.6"
  root caddy version | sed 's/^/    지금: /'
  check "Caddy 2.10 이상" root bash -c 'dpkg --compare-versions "$(dpkg-query -W -f "\${Version}" caddy)" ge 2.10'
  check "https 주소가 나옴" said install-caddy-fixed "https://$HOST"
  # 다음 차례 (80·443 을 안 연 첫 설치) 를 위해 https 만 처음으로
  root bash -c 'systemctl disable --now --quiet caddy; apt-get purge -y -qq caddy; rm -rf /etc/caddy /var/lib/caddy; sed -i "/^TF_PUBLIC_URL=/d" /etc/tetrafall.env; systemctl restart tetrafall' > /dev/null 2>&1
  shut_cloud_ports
}
no_caddy() { ! root bash -c 'command -v caddy'; }

t_install() {
  title "오라클에서 80·443 을 아직 안 열고 설치 (server.md 4단계를 빠뜨림)"
  # 갓 켠 우분투처럼 apt 목록을 20초 동안 잠가 둠
  docker exec -d "$BOX" perl -e 'use Fcntl; open(F, ">", "/var/lib/apt/lists/lock"); my $l = pack("s s l! l! i", F_WRLCK, 0, 0, 0, 0); fcntl(F, F_SETLK, $l) or die; sleep 20'
  sleep 1
  screen install-closed "export TF_HTTPS_WAIT=12; $(doc_block '7단계' 1 | sed 's/sudo bash/sudo -E bash/')"
  check "apt 목록이 잠겨 있으면 기다림" said install-closed "업데이트하는 중이라 기다려요"
  check "설치가 끝까지 감" rc_is 0
  check "게임 서버는 켜짐 ($V1)" alive_as "$V1"
  check "무엇을 할지 알려 줌" said install-closed "오라클 화면에서 80·443 을 연 뒤"
  screen doctor-closed "sudo tetrafall-doctor"
  check "doctor 가 나쁨으로 알려 줌" rc_is 1

  title "80·443 을 열고 다시 (server.md 7단계 글자 그대로)"
  open_cloud_ports
  screen install "$(doc_block '7단계' 1)"
  check "install.sh 성공" rc_is 0
  check "화면이 server.md 와 같음" said_block install "$(doc_block '7단계' 2)"
  check "/health ok, 판 $V1" alive_as "$V1"
  check "curl 오류가 안 섞임" bash -c "! grep '^curl: ' '$LOG_DIR/install.txt'"
  check "https 로 밖에서 들어와 봇 방·스냅샷" guest 60

  title "누가 놀고 있을 때 한 번 더 설치해도 그대로"
  local pid
  : > "$WORK/hold.txt"
  guest 60 hold > "$WORK/hold.txt" 2>&1 &
  HOLD_PID=$!
  check "손님이 놀고 있음" wait_for 60 test -s "$WORK/hold.txt"
  pid=$(main_pid)
  screen install-again "sudo bash install.sh"
  check "두 번째 install.sh 성공" rc_is 0
  check "같은 주소" said_block install-again "$(doc_block '7단계' 2)"
  check "서비스가 안 끊기고 그대로 (같은 프로세스)" test "$pid" = "$(main_pid)"
  sleep 3
  check "놀던 손님이 안 끊김" kill -0 "$HOLD_PID"
  check "80·443 허용 줄은 하나씩" bash -c "docker exec $BOX iptables -S INPUT | grep -cE -- '--dport (80|443) ' | grep -qx 2"
}

t_doctor() {
  title "점검 (server.md 8단계)"
  screen doctor "$(doc_block '8단계' 1)" # 설치가 끝나자마자
  check "정상일 때 0" rc_is 0
  check "나쁨·주의 없음 (메모리 회수 줄 빼고)" bash -c "! grep -v '무료 서버 회수' '$LOG_DIR/doctor.txt' | grep -E '^\[(나쁨|주의)\]'"
  check "server.md 의 보기와 같은 줄" said_like doctor "$(doc_block '8단계' 2)"

  title "누가 놀고 있을 때 새 판"
  publish "$V2" "$V1"
  screen update-busy "$(doc_block '새 판 올리기' 1)"
  check "안 올리고 알려 줌" said update-busy "1명이 놀고 있어서 안 올렸어요"
  check "그대로 $V1" alive_as "$V1"
  check "놀던 손님이 안 끊김" kill -0 "$HOLD_PID"
  kill "$HOLD_PID" 2> /dev/null || true
  wait "$HOLD_PID" 2> /dev/null || true
  HOLD_PID=''

  title "서비스를 멈췄을 때"
  screen stop "sudo systemctl stop tetrafall"
  screen doctor-stopped "sudo tetrafall-doctor"
  check "서비스를 멈추면 0 이 아님" rc_bad
  check "나쁨은 게임 서버 한 줄뿐" bash -c "[ \$(grep -c '^\[나쁨\]' '$LOG_DIR/doctor-stopped.txt') = 1 ]"
  screen start "sudo systemctl start tetrafall"
  check "다시 켜짐" wait_for 20 alive_as "$V1"
}

t_update() {
  title "새 판 올리기"
  screen update "$(doc_block '새 판 올리기' 1)"
  check "tetrafall-update 성공" rc_is 0
  check "화면이 server.md 와 같음" said_like update "$(doc_block '새 판 올리기' 2)"
  check "/health 가 새 태그 $V2" alive_as "$V2"

  title "깨진 묶음은 앞 판으로"
  publish "$BAD_EXE" "$V2" "$V1"
  screen update-bad-exe "sudo tetrafall-update"
  check "안 켜지는 실행 파일: 실패로 끝남" rc_bad
  check "앞 판 $V2 로 되돌아감" alive_as "$V2"
  check "깨진 판을 안 남김" root test ! -e "/opt/tetrafall/releases/$BAD_EXE"
  publish "$BAD_SHA" "$V2" "$V1"
  local pid
  pid=$(main_pid)
  screen update-bad-sha "sudo tetrafall-update"
  check "SHA 가 틀린 zip: 실패로 끝남" rc_bad
  check "앞 판 $V2 그대로 (안 끊김)" test "$pid" = "$(main_pid)"
  check "/health 가 앞 태그 $V2" alive_as "$V2"
  check "임시 폴더를 안 남김" bash -c "! docker exec $BOX sh -c 'ls -d /opt/tetrafall/tmp.*' 2> /dev/null"

  title "앞 판으로 직접 되돌리기, 다시 새 판"
  publish "$V2" "$V1"
  screen releases "ls /opt/tetrafall/releases"
  check "남아 있는 판 이름이 보임" said releases "$V1"
  screen update-back "sudo tetrafall-update $V1"
  check "되돌리기 성공" rc_is 0
  check "/health 가 $V1" alive_as "$V1"
  screen update-forward "sudo tetrafall-update --now"
  check "다시 $V2" alive_as "$V2"
  screen doctor-after "sudo tetrafall-doctor"
  check "점검 0" rc_is 0
}

t_voice() {
  title "친구 목소리 (server.md '친구 목소리 넣기')"
  # 재혁이 scp 로 보낸 것 같은 폴더: 1초·6초 삐 소리, 이름에 점 둘, 소리가 아닌 것
  cat > "$WORK/beep.mjs" << 'EOF'
import fs from 'node:fs';
import path from 'node:path';
const wav = (sec, hz = 44100) => {
  const n = Math.round(sec * hz), b = Buffer.alloc(44 + n * 2);
  b.write('RIFF', 0); b.writeUInt32LE(36 + n * 2, 4); b.write('WAVEfmt ', 8); b.writeUInt32LE(16, 16); b.writeUInt16LE(1, 20); b.writeUInt16LE(1, 22);
  b.writeUInt32LE(hz, 24); b.writeUInt32LE(hz * 2, 28); b.writeUInt16LE(2, 32); b.writeUInt16LE(16, 34); b.write('data', 36); b.writeUInt32LE(n * 2, 40);
  for (let i = 0; i < n; i++) b.writeInt16LE(Math.round(9000 * Math.sin(i / 16)), 44 + i * 2);
  return b;
};
const put = (f, b) => { fs.mkdirSync(path.dirname(f), { recursive: true }); fs.writeFileSync(f, b); };
const [dir] = process.argv.slice(2);
put(`${dir}/voice/두부/hit/새 녹음 1.wav`, wav(1));
put(`${dir}/voice/두부/fall/으아아.wav`, wav(6));
put(`${dir}/voice/hit/야..호.wav`, wav(1));
put(`${dir}/voice/hit/메모.wav`, Buffer.from('소리가 아님'));
put(`${dir}/big.wav`, wav(13));
put(`${dir}/dots.wav`, wav(1));
EOF
  node "$WORK/beep.mjs" "$WORK/sounds"
  docker cp -q "$WORK/sounds/voice" "$BOX:/home/ubuntu/voice"
  root chown -R ubuntu:ubuntu /home/ubuntu/voice
  screen voice "$(doc_block '친구 목소리 넣기' 3)"
  check "성공" rc_is 0
  check "server.md 처럼 '넣음: 두부/hit/….wav'" said voice "넣음: 두부/hit/새 녹음 1.wav"
  check "이름의 .. 은 빼고 넣음" said voice "넣음: hit/야.호.wav"
  check "소리가 아닌 파일은 알려 줌" said voice "못 읽음"
  voices > "$LOG_DIR/voice-list.json"
  check "/voice/list.json 에 셋 (두부 맞을 때·떨어질 때, 누구나)" listed '[.voices[] | "\(.who)/\(.kind)"] | sort == ["/hit", "두부/fall", "두부/hit"]'
  check "그 파일을 밖에서 받을 수 있음 (4초로 잘림)" voice_download

  # 도구를 안 거치고 폴더에 바로 넣은 것: 서버가 거절
  local dir=/var/lib/tetrafall/voice
  docker cp -q "$WORK/sounds/big.wav" "$BOX:$dir/hit/big.wav"
  docker cp -q "$WORK/sounds/dots.wav" "$BOX:$dir/hit/up..up.wav"
  docker cp -q "$WORK/sounds/dots.wav" "$BOX:/home/ubuntu/memo.wav"
  root bash -c "chown -R tetrafall: $dir && mkdir -p '$dir/a..b/hit' && cp $dir/hit/up..up.wav '$dir/a..b/hit/x.wav' && ffmpeg -v error -y -i /home/ubuntu/memo.wav '$dir/두부/hit/메모.m4a'"
  screen voice-again "sudo tetrafall-voice"
  check "폴더에 넣은 아이폰 m4a 를 바꿔 줌" said voice-again "바꿈: 두부/hit/메모.m4a → wav"
  voices > "$LOG_DIR/voice-list-2.json"
  check "1MB 넘는 파일은 목록에 없음" bash -c "! grep -q big '$LOG_DIR/voice-list-2.json'"
  check "이름에 .. 이 있으면 목록에 없음" bash -c "! grep -qF '..' '$LOG_DIR/voice-list-2.json'"
  screen voice-log "sudo journalctl -u tetrafall | grep '목소리 뺌'"
  check "뺀 까닭이 기록에 남음 (1MB·이름)" bash -c "grep -q '1MB 넘음' '$LOG_DIR/voice-log.txt' && grep -q '이름에 쓸 수 없는 글자' '$LOG_DIR/voice-log.txt'"
  local p
  for p in '../../../../etc/tetrafall.env' '..%2f..%2f..%2f..%2fetc/tetrafall.env' 'hit/../../../../../etc/passwd' 'hit/up..up.wav' 'hit/big.wav'; do
    check "주소로 거슬러 올라가기 거절: /voice/$p" refused "/voice/$p"
  done
  screen voice-remove "$(grep -o 'sudo rm -rf /var/lib/tetrafall/voice/[^`]*' "$DOC")"
  check "지우는 명령 성공" rc_is 0
  screen voice-readd "$(doc_block '친구 목소리 넣기' 3)" # 다른 목소리를 다시 넣어도
  voices > "$LOG_DIR/voice-list.json"
  check "지운 두부는 도로 안 들어감" listed '[.voices[] | select(.who == "두부")] == []'
}
listed() { root_in jq -e "$1" < "$LOG_DIR/voice-list.json"; }
voices() { root curl -fsS --noproxy '*' -m 5 http://127.0.0.1:3000/voice/list.json; }
refused() {
  local code
  code=$(curl -sS --noproxy '*' --path-as-is -m 10 -o "$WORK/refused" -w '%{http_code}' --cacert "$WORK/ca.crt" --connect-to "$HOST:443:$BOX_IP:443" "https://$HOST$1") || return 1
  [[ $code == 4* ]] || { echo "HTTP $code"; head -c 200 "$WORK/refused"; return 1; }
}
voice_download() {
  local file size
  file=$(root_in jq -r 'first(.voices[] | select(.who == "두부" and .kind == "fall")).file' < "$LOG_DIR/voice-list.json")
  size=$(curl -fsS --noproxy '*' -m 10 --cacert "$WORK/ca.crt" --connect-to "$HOST:443:$BOX_IP:443" "https://$HOST$file" | wc -c)
  [ "$size" -gt 200000 ] && [ "$size" -lt 300000 ] || { echo "크기 $size (4초 = 256KB 여야 함)"; return 1; }
}

t_guard() {
  title "서버 프로그램이 할 수 있는 일"
  local pid d
  pid=$(main_pid)
  check "일반 사용자 tetrafall 로 돎" test "$(root ps -o user= -p "$pid" | tr -d ' ')" = tetrafall
  check "권한 (capability) 0 개, 더 못 얻음" root bash -c "grep -qE '^CapEff:\s0+$' /proc/$pid/status && grep -qE '^NoNewPrivs:\s1$' /proc/$pid/status"
  check "쓸 수 있음: /var/lib/tetrafall" can_write "$pid" tetrafall /var/lib/tetrafall/logs
  for d in / /etc /opt/tetrafall/current /opt/tetrafall/releases /usr/local/bin /var/lib /var/log /etc/caddy /home /root; do
    check "못 씀: $d" cant_write "$pid" tetrafall "$d"
  done
  for d in /etc /usr/local/bin /opt/tetrafall /var/lib; do
    check "서비스 안에서는 root 여도 못 씀: $d" cant_write "$pid" root "$d"
  done
  check "3000 은 이 컴퓨터 안에서만" bash -c "docker exec $BOX ss -ltnH | grep ':3000 ' | grep -q '127.0.0.1:3000' && ! docker exec $BOX ss -ltnH | grep ':3000 ' | grep -qv '127.0.0.1:3000'"
  check "밖에서 80 열림" port_open 80
  check "밖에서 443 열림" port_open 443
  check "밖에서 3000 막힘" port_shut 3000
  check "밖에서 2019 (Caddy 관리) 막힘" port_shut 2019
}
# 서비스가 보는 파일 세상 (마운트 이름칸) 에 들어가 그 사용자로 써 봄
can_write() { root nsenter -t "$1" -m setpriv --reuid "$2" --regid "$2" --clear-groups sh -c "touch '$3/.check' && rm '$3/.check'"; }
cant_write() {
  if can_write "$@"; then echo "써짐"; return 1; fi
}

t_restart() {
  title "컴퓨터를 껐다 켬"
  docker restart -t 30 "$BOX" > /dev/null
  booted
  check "서비스가 저절로 켜짐 ($V2)" wait_for 40 alive_as "$V2"
  check "Caddy 도 켜짐" wait_for 20 root systemctl is-active --quiet caddy
  check "방화벽 규칙이 남아 있음 (밖에서 443 열림, 3000 막힘)" bash -c "timeout 5 bash -c 'exec 3<>/dev/tcp/$BOX_IP/443' && ! timeout 5 bash -c 'exec 3<>/dev/tcp/$BOX_IP/3000'"
  check "밖에서 들어와 봇 방·스냅샷" guest 60
  screen doctor-restart "sudo tetrafall-doctor"
  check "점검 0" rc_is 0
}

t_moved() {
  title "서버 IP 가 바뀜 (server.md '안 될 때'), 마침 sslip.io 가 안 되는 날"
  echo "$NEW_IP" > "$WORK/net/ip.txt"
  root ip addr add "$NEW_IP/32" dev eth0
  screen doctor-moved "sudo tetrafall-doctor"
  check "doctor 가 알려 줌" said doctor-moved "공용 IP 가 바뀜"
  screen install-moved "sudo TF_HTTPS_WAIT=15 bash install.sh"
  check "새 주소를 받음 (nip.io 로)" said install-moved "https://$NEW_HOST"
  screen doctor-moved-2 "sudo tetrafall-doctor"
  check "점검 0" rc_is 0
  screen journal "sudo journalctl -u tetrafall -n 50"
  check "server.md 의 기록 보기 명령에 글이 나옴" said journal "실행 중"
}

t_caddy() {
  title "Caddy 설정"
  docker exec "$BOX" cat /etc/caddy/Caddyfile > "$LOG_DIR/Caddyfile"
  check "지금 설정: caddy validate" caddy_valid /etc/caddy/Caddyfile
  # install.sh 의 caddy_text 가 만드는 두 모양 (이름·IP), 시험 기관을 정했을 때, tls internal 로 바꿔 끼운 시험용
  local lib="source <(grep -vx 'main \"\$@\"' /home/ubuntu/install.sh)"
  check "caddy validate: 이름 주소" caddy_made "$lib; caddy_text $HOST $PUBLIC_IP"
  check "caddy validate: IP 주소" caddy_made "$lib; caddy_text $PUBLIC_IP $PUBLIC_IP"
  check "caddy validate: 시험 인증 기관" caddy_made "$lib; TF_ACME_CA=https://acme.invalid/directory caddy_text $HOST $PUBLIC_IP"
  check "caddy validate: tls internal" caddy_made "$lib; caddy_text $HOST $PUBLIC_IP | sed '/^$HOST {/a tls internal'"
}
caddy_made() { root bash -c "$1 > /tmp/check.caddy" && caddy_valid /tmp/check.caddy; }
caddy_valid() { root caddy validate --config "$1" --adapter caddyfile; }

main() {
  while [ $# -gt 0 ]; do
    case $1 in
      --bundle) BUNDLE=$(realpath "$2"); shift ;;
      --log) mkdir -p "$2"; LOG_DIR=$(realpath "$2"); shift ;;
      --keep) KEEP=1 ;;
      *) die "모르는 옵션: $1" ;;
    esac
    shift
  done
  [ -n "$LOG_DIR" ] || { LOG_DIR=$WORK/log; mkdir -p "$LOG_DIR"; }
  local t
  for t in docker node unzip curl; do command -v $t > /dev/null || die "$t 이 필요함"; done
  docker info > /dev/null 2>&1 || die "도커가 안 켜져 있음"

  title "준비: 상자 그림 ($IMAGE), 시험 묶음 ($PLAT)"
  build_image
  make_releases
  start_boxes
  t_caddy_retry
  t_install
  t_doctor
  t_update
  t_voice
  t_guard
  t_caddy
  t_restart
  t_moved

  title "끝: 됨 $PASS, 안 됨 ${#FAILS[@]} (${SECONDS}초)"
  [ ${#FAILS[@]} = 0 ] || { printf '  안 됨: %s\n' "${FAILS[@]}"; exit 1; }
}

main "$@"
