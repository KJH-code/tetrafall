# 재혁에게: 늘 켜진 서버 만들기

내 PC 를 켜 두지 않아도 친구들이 언제든 들어오는 서버를 만드는 법이다. 오라클이라는 회사가 공짜로 빌려주는 작은 컴퓨터(= 서버)에 게임을 깔아 둔다. 처음이면 한 시간쯤 잡는다. 한 번 해 두면 새 판 올리기는 명령 한 줄이다.

## 먼저: 열쇠는 아무에게도 안 보여 줌

3단계에서 받는 **열쇠 파일(`.key`)** 을 가진 사람은 누구나 내 서버를 마음대로 쓸 수 있다.

- 열쇠 파일과 오라클 비밀번호는 GitHub 에도, 채팅에도, AI 대화창에도 넣지 않는다. 화면 사진에도 안 나오게 한다.
- 레포는 누구나 볼 수 있다. 서버 IP(숫자 주소)도, 친구에게 주는 `https://…` 주소도 레포에 적지 않는다. 그 주소 안에 IP 숫자가 그대로 들어 있다(`https://203-0-113-7.sslip.io` = `203.0.113.7`). 친구에게만 준다.
- 그래도 **주소는 비밀이 아니다.** https 인증서를 받으면 그 주소가 누구나 보는 공개 기록에 남아서, 모르는 사람도 찾아올 수 있다. 주소만으로는 게임에 들어올 뿐이고 서버를 만지지는 못한다. 서버를 지키는 것은 열쇠다.
- 열쇠를 잃어버리면 그 서버에는 못 들어간다. 서버를 지우고 2단계부터 다시 하면 된다. 게임 기록 말고는 잃을 게 없다.

## 알아 둘 것

- **돈**: 'Always Free'(늘 무료)라고 적힌 것만 쓰면 0원이다. 화면에 `Upgrade` 나 `Pay As You Go`(쓴 만큼 냄) 가 나와도 누르지 않는다.
- **버튼 이름**: 오라클 공식 안내에 나온 이름을 적었다(2026-12-24 확인). 직접 눌러 보고 쓴 것은 아니라 화면이 조금 다를 수 있다. 한국어 화면이면 괄호 안 영어와 견줘 본다.
- **자리가 없을 수 있음**: 무료 서버는 인기가 많아 2단계에서 막히는 일이 흔하다. 며칠 동안 다시 눌러 보고, 그동안은 내 PC 에서 연다([안 될 때](#안-될-때) 첫 줄).
- **해 본 것**: 같은 우분투 24.04 를 흉내 낸 컴퓨터에서 7단계부터의 명령을 글자 그대로 돌려 봤다. 진짜 오라클 서버에서는 아직이다. 안 해 본 것은 [맨 끝](#아직-안-해-본-것)에 있다.

낱말 셋만 알면 된다.

| 낱말 | 뜻 |
|---|---|
| 인스턴스 (Instance) | 오라클이 빌려주는 컴퓨터 한 대. 내 서버 |
| 공용 IP (Public IP) | 그 컴퓨터의 인터넷 주소. `203.0.113.7` 같은 숫자 |
| 포트 (Port) | 컴퓨터에 달린 문 번호. 게임은 80 과 443 번 문을 쓴다 |

## 1단계. 오라클 가입

1. 브라우저로 `https://www.oracle.com/cloud/free/` 를 연다.
2. `Start for free` 를 누른다.
3. 나라·이름·이메일을 넣고 메일로 온 확인 링크를 누른다.
4. **Home Region**(내 서버가 놓일 곳)은 `South Korea Central (Seoul)` 이나 `South Korea North (Chuncheon)` 을 고른다. **나중에 못 바꾼다.** 무료 서버는 여기서 고른 곳에만 만들 수 있다.
5. 카드 번호를 넣는다. 본인 확인용이다. 신용카드나 신용카드처럼 쓰는 체크카드만 되고 선불·일회용 카드는 안 된다. 내 카드가 없으면 부모님께 먼저 여쭤본다.
6. 계정은 한 사람에 하나만 된다. 여러 개 만들면 막힐 수 있다.

**이렇게 나오면 됨**: 로그인하면 왼쪽 위에 줄 세 개(☰) 메뉴가 있는 오라클 화면이 나온다. 계정 준비에 몇 분에서 몇 시간 걸릴 수 있다.

## 2단계. 서버 만들기

1. 왼쪽 위 ☰ → `Compute` → `Instances` 를 누른다.
2. `Create instance` 를 누른다.
3. 이름 칸에 `tetrafall` 을 적는다.
4. 이미지(깔려 있을 운영체제) 칸에서 `Change image` → `Ubuntu` → **Canonical Ubuntu 24.04** → `Select image`. 이름에 `Minimal` 이 붙은 것은 고르지 않는다.
5. 모양(컴퓨터 크기) 칸에서 `Change shape` → `Virtual machine` → `Ampere` → **VM.Standard.A1.Flex** 를 고른다. 옆에 `Always Free-eligible` 이 붙어 있어야 한다.
6. 크기를 **OCPU 1개, 메모리 1GB** 로 줄이고 `Select shape`. 작아 보여도 이 게임에는 넉넉하다. 일부러 작게 한다: 메모리를 크게 잡고 거의 안 쓰면 오라클이 '노는 서버' 로 보고 멈출 수 있다.
7. 다음 칸들로 넘어가 `Networking`(인터넷 연결)에서 `Create new virtual cloud network` 와 `Create new public subnet` 을 고른다. 공용 IPv4 주소를 준다는 칸(`public IPv4 address`)이 켜져 있는지 본다.
8. SSH 키(서버에 들어갈 열쇠) 칸에서 `Generate a key pair for me` 를 고르고 **`Save Private Key`** 를 누른다. 다운로드 폴더에 `ssh-key-날짜.key` 가 생긴다. **지금 안 받으면 다시 못 받는다.**
9. 저장 공간(`Storage`)은 그대로 둔다.
10. `Create` 를 누른다.

**이렇게 나오면 됨**: 1~2분 뒤 상태가 초록색 `Running` 이 된다. 그 화면의 `Public IP address` 숫자를 메모장에 적어 둔다. 아래에서 `서버IP` 라고 쓴 자리에 이 숫자를 넣는다.

**`Out of host capacity` 가 나오면**: 지금 빈 무료 서버가 없다는 뜻이고 내 잘못이 아니다. 다른 `Availability domain` 이 있으면 바꿔 보고, 없으면 몇 시간 뒤나 다음 날 다시 만든다. 며칠 걸리기도 한다. 유료로 바꾸면 된다는 안내가 나와도 따라 하지 않는다.

**실패할 때마다 그때 받은 열쇠를 지운다.** 다시 만들면 열쇠도 새로 받게 되는데, 서버에는 **그 서버가 만들어진 때 받은 열쇠 하나만** 맞는다. 다운로드 폴더에서 `ssh-key-….key` 를 지우고 다시 만든다.

## 3단계. 열쇠를 제자리에

1. 윈도 시작 버튼 → `powershell` 을 치고 `Windows PowerShell` 을 연다.
2. 아래 두 줄을 한 줄씩 붙여 넣고 Enter. (붙여 넣기는 마우스 오른쪽 버튼)

```powershell
mkdir $HOME\.ssh -Force
dir $HOME\Downloads\ssh-key-*.key | sort LastWriteTime | select -Last 1 | move -Destination $HOME\.ssh\tetrafall.key -Force
```

둘째 줄은 다운로드 폴더에서 **가장 나중에 받은 열쇠 하나**를 옮긴다. 전에 옮긴 것이 있으면 바꿔 놓는다. 둘째 줄에서 빨간 글로 '액세스가 거부되었습니다' (`Access to the path … is denied`) 가 나오면 `icacls $HOME\.ssh\tetrafall.key /reset` 을 치고 둘째 줄을 다시 친다.

**이렇게 나오면 됨**: `dir $HOME\.ssh` 를 치면 목록에 `tetrafall.key` 가 있고, 그 줄의 날짜와 시각이 서버를 만든 때(열쇠를 받은 때)다.

## 4단계. 오라클에서 80·443 열기

문이 두 겹이다. 컴퓨터 안쪽 문은 설치 명령이 열고, 바깥쪽 문은 오라클 화면에서 직접 연다. **가장 많이 빠뜨리는 단계다.**

1. ☰ → `Networking` → `Virtual cloud networks` 를 누른다.
2. 2단계에서 생긴 네트워크(`vcn-…`)를 누른다.
3. `Security` 탭을 누른다. 옛 화면이면 왼쪽 `Resources` 아래 `Security Lists` 를 누른다.
4. `Default Security List for …` 를 누른다.
5. `Security rules` 탭이 있으면 누르고, `Add Ingress Rules`(들어오는 길 더하기)를 누른다.
6. 이렇게 채운다. 나머지는 그대로 둔다.

| 칸 | 넣을 것 |
|---|---|
| Source Type | CIDR |
| Source CIDR | `0.0.0.0/0` |
| IP Protocol | TCP |
| Destination Port Range | `80,443` |

7. 아래쪽 `Add Ingress Rules` 를 눌러 저장한다.

**이렇게 나오면 됨**: 목록에 Destination Port 가 `80` 인 줄과 `443` 인 줄이 생긴다. 원래 있던 `22` 줄은 지우지 않는다. 내가 서버에 들어가는 문이다.

## 5단계. 주소 고정하기 (예약 IP)

처음 받은 IP 는 서버를 껐다 켜도 그대로지만, 서버를 지우고 다시 만들면 바뀐다. 예약 IP(`Reserved public IP`)로 바꿔 두면 새 서버에도 같은 주소를 붙일 수 있다. 어려우면 건너뛰고 나중에 해도 된다.

1. ☰ → `Networking` → `IP management` 아래 `Reserved public IPs` → `Reserve public IP address` 를 누른다.
2. 이름에 `tetrafall` 을 적고 저장한다. 새 숫자 주소가 하나 생긴다.
3. ☰ → `Compute` → `Instances` → `tetrafall` → `Networking` 탭 → `Attached VNICs` 의 이름을 누른다.
4. `IP administration` 탭에서 한 줄 있는 주소의 점 세 개(⋯) → `Edit`.
5. 먼저 `No public IP` 를 골라 저장한다. 옛 주소를 떼는 것이다.
6. 다시 ⋯ → `Edit` → `Reserved public IP` → `Select Existing Reserved IP Address` 에서 `tetrafall` 을 고르고 저장한다.

**이렇게 나오면 됨**: 서버 화면의 `Public IP address` 가 새 숫자로 바뀐다. 메모장의 `서버IP` 도 고친다.

## 6단계. 서버에 들어가기

PowerShell 에 친다. `서버IP` 자리에는 적어 둔 숫자를 넣는다.

```powershell
ssh -i $HOME\.ssh\tetrafall.key ubuntu@서버IP
```

처음 한 번은 `Are you sure you want to continue connecting` 이라고 묻는다. `yes` 를 치고 Enter.

**이렇게 나오면 됨**: 줄 앞이 `ubuntu@tetrafall:~$` 로 바뀐다. 이제부터 치는 글은 내 PC 가 아니라 서버에서 움직인다. 나올 때는 `exit`.

## 7단계. 설치: 명령 한 줄

서버에 들어간 채로 아래를 통째로 붙여 넣고 Enter. 5~10분 걸린다.

```bash
url=$(curl -fsSL https://api.github.com/repos/KJH-code/tetrafall/releases | grep -o 'https://[^"]*/install\.sh' | head -1 | grep .) && curl -fsSLo install.sh "$url" && sudo bash install.sh
```

`[1/7]` 부터 `[7/7]` 까지 차례로 나온다. 받은 게임 묶음이 GitHub 에 올린 것과 같은지는 스스로 확인한다.

**이렇게 나오면 됨**:

```
[7/7] 끝

  친구에게 줄 주소 (브라우저로 열면 바로 됨):   https://203-0-113-7.sslip.io
  PC 판 설정 창 [서버 주소] 칸에 넣을 글:       wss://203-0-113-7.sslip.io
```

- 숫자는 내 서버 IP 로 나온다. `sslip.io` 는 IP 를 주소 이름으로 바꿔 주는 공짜 서비스다.
- 주소가 `trycloudflare.com` 으로 끝나고 '임시 주소' 라고 나오면 4단계가 안 된 것이다. 4단계를 보고 `sudo bash install.sh` 를 한 번 더 친다. 몇 번을 다시 돌려도 괜찮다.
- 명령을 붙여 넣었는데 아무 말 없이 끝나면 아직 서버용 묶음이 든 릴리스가 없는 것이다. 다음 시험판이 올라온 뒤에 한다.

## 8단계. 잘 되는지 보기

```bash
sudo tetrafall-doctor
```

한 줄에 하나씩 알려 준다. 문제가 있는 줄에는 고치는 명령이 같이 적혀 있다.

**이렇게 나오면 됨** (숫자는 다르다. 맨 아래 줄은 `[주의]` 여도 괜찮다):

```
[좋음] 게임 서버: 켜짐 — 판 v0.3.0 · 방 0개 · 사람 0명 · 켜진 지 0시간
[좋음] 컴퓨터를 껐다 켜도 저절로 켜짐
[좋음] https 인증서: https://203-0-113-7.sslip.io (앞으로 89일, 저절로 갱신됨)
[좋음] 이 컴퓨터의 80·443: 열림
[좋음] 밖에서 80·443: 열림
[좋음] 메모리: 330MB / 954MB 씀 (35%)
[좋음] 디스크: 6% 씀 (파일 개수는 3%)
[좋음] 게임 기록: 파일 0개, 1MB (넘치면 오래된 것부터 저절로 지움)
```

그다음 휴대폰의 와이파이를 끄고(데이터로) 친구에게 줄 `https://…` 주소를 연다.

**이렇게 나오면 됨**: 휴대폰에 게임 첫 화면이 뜬다. 놀기는 PC 에서 한다.

## 9단계. 게임에 주소 넣기

1. PC 판 `tetrafall.exe` 를 켠다.
2. `설정` → `서버 주소` 칸에 `wss://…` 를 붙여 넣는다. `https://…` 를 넣어도 알아서 바꾼다.
3. `접속` 을 누른다.

**이렇게 나오면 됨**: 칸 아래에 `지금: … · 연결됨` 이라고 나온다. 한 번 넣으면 기억한다. 칸을 비우고 `접속` 을 누르면 다시 내 PC 서버로 돌아간다.

브라우저로 노는 친구는 `https://…` 주소만 열면 된다. 방을 만들고 `링크 복사` 를 눌러 보내면 바로 그 방으로 들어온다.

## 새 판 올리기

GitHub 에 새 릴리스가 올라온 뒤, 서버에 들어가(6단계) 친다.

```bash
sudo tetrafall-update
```

**이렇게 나오면 됨**:

```
받는 중: v0.3.0 (tetrafall-linux-arm64.zip)
됨: 지금 켜진 판은 v0.3.0
```

- 누가 놀고 있으면 멈추고 알려 준다. 그래도 하려면 `sudo tetrafall-update --now`.
- 새 판이 20초 안에 제대로 안 켜지면 **저절로 앞 판으로 돌아간다.**
- 앞 판으로 직접 되돌리기: `ls /opt/tetrafall/releases` 로 서버에 남아 있는 판 이름을 보고 `sudo tetrafall-update 판이름`. 앞 판은 3개까지 남아 있다.
- 메뉴에 버전 글이 뜨면 서버와 게임의 버전이 다른 것이다. '새 버전이 나왔습니다. 게임을 새로 받으세요.' 면 PC 판을 새로 받고, '서버가 아직 옛 버전입니다…' 면 서버를 올린다. 브라우저에서 '새로 고침(Ctrl+F5)하세요.' 가 나오면 그대로 누른다.

## 친구 목소리 넣기

맞을 때와 떨어질 때 친구의 진짜 비명을 튼다. **녹음한 친구에게 먼저 물어본다.** 서버 주소는 비밀이 아니라서([맨 위](#먼저-열쇠는-아무에게도-안-보여-줌)), 주소를 찾은 사람은 모르는 사람이라도 폴더에 적은 닉네임과 녹음을 듣고 받아 갈 수 있다. 이 말을 그대로 전하고, 그래도 괜찮다는 친구 것만 넣는다.

1. 한 사람마다 이만큼 녹음한다. 윈도는 `녹음기`(Sound Recorder), 아이폰은 `음성 메모` 면 된다. 파일 형식은 뭐든 괜찮다.
   - 맞을 때: '으악!' 1초쯤, 3개
   - 떨어질 때: '으아아아—' 3초쯤, 2개 (4초를 넘으면 뒤를 자른다)
2. 바탕 화면에 `voice` 폴더를 만들고 이렇게 넣는다. 폴더 이름은 게임에서 쓰는 닉네임과 똑같이 짓는다.

```
voice
├─ 두부            ← 닉네임이 '두부' 인 사람만
│  ├─ hit          ← 맞을 때
│  └─ fall         ← 떨어질 때
├─ hit             ← 누구나 (자기 녹음이 없는 사람)
└─ fall
```

3. PowerShell 에서 서버로 보낸다. 바탕 화면이 OneDrive 안에 있으면 `$HOME\OneDrive\바탕 화면\voice` 처럼 고친다.

```powershell
scp -i $HOME\.ssh\tetrafall.key -r $HOME\Desktop\voice ubuntu@서버IP:
```

4. 서버에 들어가(6단계) 친다.

```bash
sudo tetrafall-voice voice
```

**이렇게 나오면 됨**: 파일마다 `넣음: 두부/hit/….wav` 가 나온다. 서버를 다시 켤 필요는 없다.

- 지금 들어 있는 것 보기: `sudo tetrafall-voice`
- 두부 목소리 지우기: `sudo rm -rf /var/lib/tetrafall/voice/두부 ~/voice/두부`. 5초 뒤 게임에서 사라진다. 뒤쪽 `~/voice` 는 3번에서 보낸 원본이라, 같이 안 지우면 다음에 4번을 칠 때 도로 들어간다. 지워 달라고 하면 바로 지운다.
- 내 귀에만 안 들리게: 게임 `설정` → `친구 목소리` 를 끔으로.

## 안 될 때

먼저 서버에서 `sudo tetrafall-doctor` 를 친다. 대개 거기에 고치는 법이 나온다.

| 이런 일이 | 이렇게 |
|---|---|
| `Out of host capacity` (자리 없음) | 며칠 동안 하루 몇 번 다시 만든다. 그동안은 PC 에서 `start-online.bat` 을 켜고 나오는 `https://….trycloudflare.com` 주소를 친구에게 준다. 내 PC 가 켜져 있는 동안만 되고 켤 때마다 주소가 바뀐다 |
| 주소를 열어도 아무것도 안 뜸 | 4단계(80·443)를 다시 본 뒤 `sudo bash install.sh`. 휴대폰 데이터로도 열어 본다. 학교·회사 와이파이가 막는 일도 있다 |
| 임시 주소(`trycloudflare.com`)가 나옴 | 4단계를 한 뒤 `sudo bash install.sh` 를 한 번 더 |
| `Connection timed out` (ssh 가 안 됨) | 서버IP 숫자를 다시 본다. 오라클 화면에서 서버가 `Running` 인지, 보안 목록에 `22` 줄이 있는지 본다 |
| `Permission denied (publickey)` | `ubuntu@` 를 빠뜨리지 않았는지 먼저 본다. 맞게 쳤으면 다른 열쇠다. 다운로드 폴더에 남은 `ssh-key-….key` 가운데 **서버가 만들어진 때 받은 것** 하나만 두고 나머지를 지운 뒤 3단계를 다시 한다. 전에 `icacls` 를 친 적이 있으면 3단계 앞에 `icacls $HOME\.ssh\tetrafall.key /reset` 을 먼저 친다 (옛 열쇠 파일이 잠겨 있으면 새 열쇠로 안 바뀐다). 그 열쇠가 없으면 서버를 지우고 2단계부터 |
| 설치가 `(Caddy) 을 못 받았어요` 로 멈춤 | https 를 맡는 프로그램을 주는 곳이 잠깐 안 되는 것이다. 내 잘못이 아니고 4단계와도 상관없다. 몇 분 뒤 `sudo bash install.sh` 를 다시 |
| 방을 만들 때 '같은 와이파이에서 연 방이 이미 3개입니다' (연습은 '6개라 연습을 더 열 수 없습니다') | 한 집이 방 8개를 다 차지하지 못하게 막아 둔 것이다. 같은 와이파이에서는 방 3개까지, 연습까지 합쳐 6개까지 열린다. 안 쓰는 방은 메뉴로 나가면 닫힌다. 창을 그냥 껐으면 늦어도 1분쯤 뒤 저절로 닫힌다. 더 필요하면 서버에서 `sudo nano /etc/tetrafall.env` 로 `TF_MAX_ROOMS_IP=3` 의 숫자를 바꾸고 `sudo systemctl restart tetrafall` (6보다 크게 적으면 연습까지 합친 수도 그만큼 된다) |
| `UNPROTECTED PRIVATE KEY FILE` | PowerShell 에서 `icacls $HOME\.ssh\tetrafall.key /inheritance:r /grant:r "${env:USERNAME}:F"` 을 치고 다시 |
| 게임 메뉴에 '서버에 연결할 수 없습니다' | `설정` 의 서버 주소를 다시 본다. 급하면 `내 PC에서 열기` 를 누른다. 그때는 내 PC 서버라 친구에게는 안 보인다 |
| 어제까지 되다가 서버가 멈춤 | 오라클은 7일 동안 CPU·네트워크·메모리를 모두 20%보다 적게 쓴 무료 서버를 멈출 수 있다. `Compute` → `Instances` 에서 `Start` 를 누르면 게임은 저절로 켜진다. 메모리를 1GB 로 잡은 까닭이 이것이다 |
| 서버 IP 가 바뀜 | `sudo bash install.sh` 를 다시. 새 주소를 친구에게 알려 준다 |
| 그래도 안 됨 | `sudo journalctl -u tetrafall -n 50` 에 나온 글을 보여 준다. 열쇠 파일은 보내지 않는다 |

## 그만 쓰고 싶을 때

- 잠깐 끄기: 서버에서 `sudo systemctl stop tetrafall`. 다시 켜기는 `stop` 을 `start` 로.
- 아주 없애기: 오라클 화면 `Compute` → `Instances` → `tetrafall` → `Terminate`. `Permanently delete the attached boot volume` 도 켠다. 5단계를 했으면 예약 IP 도 지운다.

## 아직 안 해 본 것

7단계 (설치)·Caddy 를 못 받았을 때 다시 하기·8단계 (점검)·새 판 올리기·되돌리기·목소리 넣기·껐다 켜기·IP 바뀜은 `godot/server/tools/deploy-check.sh` 가 도커 안의 우분투 24.04 에서 이 글의 명령 그대로 돌려 본다 (2026-12-24 통과). 아래는 거기서 못 보는 것이라 재혁이 처음 해 보는 셈이다. 안 되면 나온 글을 그대로 보내면 된다.

- **오라클 화면** (1·2·4·5단계): 가입, 서버 만들기, 80·443 열기, 예약 IP. 공식 안내 글만 보고 적었다.
- **진짜 오라클의 방화벽** (4단계에서 말한 문 두 겹): 상자에 비슷한 규칙을 흉내 내 넣고 봤다. 안쪽 문은 설치 명령이 열었고, 바깥쪽 문이 닫혀 있으면 `sudo tetrafall-doctor` 가 알려 줬다. 진짜 오라클 서버의 규칙도 똑같은지는 못 봤다.
- **내 PC 에서 서버로** (3·6단계와 목소리 보내기): PowerShell 의 `ssh`·`scp`·`icacls`. 3단계의 열쇠 옮기기는 리눅스용 PowerShell 7 에서만 돌려 봤다 (열쇠 셋 가운데 가장 나중 것이 옮겨지고, 있던 것은 바뀜). 윈도에 든 PowerShell 5.1 에서는 못 돌려 봤다. `icacls` 두 줄 (`:F` 로 나만 열게 하기, `/reset` 으로 풀기) 도 윈도에서 못 쳐 봤다. 옛 열쇠가 잠겨 있으면 안 바뀐다는 것도 PowerShell 소스와 권한 규칙을 읽고 짐작한 것이다.
- **ARM 컴퓨터**: 오라클 무료 서버는 ARM 인데 위 확인은 보통 PC 와 같은 x64 로 했다. ARM 용 묶음은 시험판을 올릴 때 GitHub 의 ARM 컴퓨터가 켜 보고 봇 한 판을 돌리게 해 뒀지만, 그 묶음이 든 시험판은 아직 없다.
- **진짜 인증서**: 상자 안의 가짜 인증 기관에서 받았다. 진짜 Let's Encrypt 와 `sslip.io`·`nip.io` 는 안 불러 봤고, IP 숫자로 받는 인증서는 설정 모양만 봤다.
- **임시 주소** (`trycloudflare.com`): 상자에 바깥 인터넷이 없어 못 켜 봤다. 못 켰을 때 게임 서버가 그대로 도는 것까지만 봤다.
- **디스크 메모리 (스왑)**: 도커 상자에서는 만들 수 없다. 없는 채로 메모리 1GB 에서 설치와 봇 판은 됐다.
- **휴대폰·PC 게임으로 들어가기** (8단계 끝·9단계): 화면 없이 접속만 하는 프로그램으로 봇 방을 만들고 판이 도는 것까지 봤다.
- 오라클이 노는 서버를 정말 언제 멈추는지.
