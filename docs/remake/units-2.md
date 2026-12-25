# 둘째 조각 작업 단위

묶음 순서: [M0, B1, D1, E1] → [S1, S2, W1, W2, D2] → [B2, F1, U1, C2] → [S3, S4] (중간 시험판) · K1 은 같이 시작하고 시험판 뒤에 합침 → [Z1]

중간 시험판: 묶음 4 (S3, S4) 뒤. 그때 되는 것: 네 캐릭터로 옥상·지하철·공사장이 판마다 바뀌는 매치를 처음부터 표지까지, 봇도 새 기술을 씀, 줄어든 웹 첫 화면과 만화 로딩, 윈도·리눅스 묶음과 오라클용 arm64 묶음 + 설치 안내, 목소리 폴더. 아직 없는 것: 모자·승리 자세·왕관 그림(왕관이 누구 것인지는 서버가 이미 셈). 두 새 맵과 캐릭터의 재미를 재혁이 먼저 보고, 고칠 말이 나오면 묶음 5 앞에 수치 고침으로 넣는다.

## M0 · 이음새와 약속 (M)
- 기댐: 없음

맵 규칙표, 빈 함수와 부르는 자리, 난간 부수기 한 함수, 클라 맵 뷰 찾기, 카메라 벽 칸 일반화, 해시 도구 인자, 약속 문서를 만든다. 게임은 하나도 안 바뀐다.

파일:
- docs/remake/interfaces.md
- godot/server/src/Tetrafall.Core/Game.MapRules.cs (새)
- godot/server/src/Tetrafall.Core/Game.Slab.cs (새)
- godot/server/src/Tetrafall.Core/Game.CxWire.cs
- godot/server/src/Tetrafall.Core/Game.Roof.cs
- godot/server/src/Tetrafall.Core/Game.Physics.cs
- godot/server/src/Tetrafall.Core/Game.Cmd.cs
- godot/server/src/Tetrafall.Trace/Program.cs
- godot/server/src/Tetrafall.Trace/Scenarios.cs
- godot/server/tests/Tetrafall.Tests/MapRuleTests.cs (새)
- godot/client/world/world.gd
- godot/client/world/cam_rig.gd
- godot/client/world/cam_math.gd
- godot/client/world/roof_view.gd
- godot/client/world/slab_view.gd (새, 빈 뷰)
- godot/client/tools/map_shot.gd (새)
- godot/client/tests/fixtures/map_subway.json (새)
- godot/client/tests/fixtures/map_site.json (새)
- godot/client/tests/comic/test_cam.gd
- godot/client/tests/comic/test_roof.gd

완료 기준:
- [ ] dotnet run --project src/Tetrafall.Trace -- hash / cshash / comichash 가 각각 bf2e2951… / 817aede5… / 4706b2712c046f4af4f80b09087da5292e4830adcb8de2fde1be899cc3422664 그대로
- [ ] comichash --map roof --chars ninja,tank 가 인자 없는 값과 같음
- [ ] dotnet test 와 godot --headless --path godot/client -s tests/run_tests.gd 실패 0
- [ ] 없는 맵 뷰를 만나도 화면이 안 멈춤을 보는 테스트(맵 id 가 subway 인 스냅샷 + 뷰 파일 없음 → 바닥·블록만 그림)
- [ ] 약속 문서 `interfaces-2.md` 에 이 설계 interfaces 의 A~I 가 글자 그대로 있음

## B1 · 건축가·갈고리 새 몸 (L)
- 기댐: 없음

두 몸을 코드로 만들고, 닌자/탱크 둘로만 갈라지는 표를 네 캐릭터 표로 바꾸고, 카드 소품·초상·모자 자리를 네 명 모두 채운다. 동작은 B2 전까지 닌자 동작을 빌려 씀.

파일:
- godot/client/chars/cast.gd
- godot/client/chars/cast_config.gd
- godot/client/chars/card_props.gd
- godot/client/chars/cast_moves.gd (없는 캐릭터면 닌자로 넘기기만)
- godot/client/chars/chars.gd
- godot/client/chars/chars_config.gd
- godot/client/ui/portrait.gd
- godot/client/ui/portrait_config.gd
- godot/client/tools/cast_sheet.gd
- godot/client/tools/portrait_sheet.gd
- godot/client/tests/comic/test_cast.gd
- godot/client/tests/test_chars.gd

완료 기준:
- [ ] run_tests.gd 실패 0. 새 테스트: 네 캐릭터 × 카드 12장 소품이 빠짐없이 붙음, refs.hat_at 있음, 삼각형 수가 탱크 이하, 메시가 닫혀 있음
- [ ] 네 명을 한 줄로 세운 그림(앞·옆·뒤)과 docs/remake/look-menu.jpg 를 나란히 놓은 스크린샷
- [ ] 네 명을 화면 높이 60px 로 줄인 먹 실루엣 그림에서 서로 구별됨(사진 첨부)
- [ ] 8명 판(두 명씩 넷) 그리기 160번 이하 — 재는 명령과 숫자를 보고에 적음

## D1 · 늘 켜진 서버와 접속 주소 (L)
- 기댐: 없음

arm64 묶음, 설치·올리기·점검 스크립트, /health·ETag·접속 상한·목소리 폴더 주소·약속 번호, PC 클라 주소 순서와 설정 창, 한국어 안내.

파일:
- godot/server/deploy/install.sh, tetrafall-update, tetrafall-doctor, tetrafall-voice, tetrafall-tunnel, tetrafall.service, Caddyfile (새)
- godot/server/src/Tetrafall.Server/Program.cs
- godot/server/src/Tetrafall.Server/StaticFiles.cs
- godot/server/src/Tetrafall.Server/Rooms.cs
- godot/server/src/Tetrafall.Server/VoiceDir.cs (새)
- godot/server/tools/package.mjs
- godot/server/tools/package.test.mjs
- .github/workflows/release.yml
- .gitignore
- godot/client/core/net.gd
- godot/client/core/opts.gd
- godot/client/core/build_info.gd
- godot/client/ui/settings.gd
- godot/client/ui/ui_prefs.gd
- godot/client/ui/menu.gd
- godot/server/tests/Tetrafall.Tests/ServerProcessTests.cs
- godot/server/tests/Tetrafall.Tests/NetGuardTests.cs
- godot/server/tests/Tetrafall.Tests/VoiceDirTests.cs (새)
- docs/remake/server.md (새)

완료 기준:
- [ ] dotnet test: /health 모양, 같은 ETag 로 다시 물으면 304, 65번째 접속 503, 한 IP 13번째 접속 503, 로컬이 아닌 곳의 X-Forwarded-For 는 무시, voice 목록이 ../ 와 1MB 초과를 거절
- [ ] node --test godot/server/tools/package.test.mjs 통과, node godot/server/tools/package.mjs --targets linux-arm64 --no-godot 가 zip 과 SHA256SUMS 를 만듦
- [ ] release.yml 의 ubuntu-24.04-arm 작업에서 arm64 묶음을 켜 /health ok 와 봇 매치 한 판 끝남이 로그에 보임
- [ ] bash -n 과 shellcheck 가 스크립트에 오류 0. 깨끗한 Ubuntu 24.04 컨테이너에서 install.sh 를 두 번 돌려 두 번째도 성공(systemd 가 없으면 그 단계만 건너뛰는 시험 스위치)
- [ ] 깨진 묶음으로 tetrafall-update 를 돌리면 앞 판으로 되돌아감을 보는 시험
- [ ] 주소 순서 네 단계를 보는 클라 테스트, 설정 창 새 칸을 지금 설정 창 사진과 나란히 놓은 스크린샷
- [ ] 예전 방(comic 꺼짐) 프로토콜 정답 자료 테스트 그대로 통과(proto 는 comic 방에만)

## D2 · 서버 설치를 진짜 리눅스 상자에서 돌려 보기 (S)
- 기댐: D1

D1 이 못 돌려 본 것 (systemd 가 도는 깨끗한 Ubuntu 24.04 에서 설치·두 번째 설치·올리기·되돌리기·점검) 을 도커 상자에서 끝까지 돌려 보고, 걸리는 것을 고친다. 재혁이 안내 글만 보고 따라 할 것이라 안내 글과 실제 화면이 같은지도 본다.

파일:
- godot/server/deploy/ (전부)
- godot/server/tools/deploy-check.sh (새, 도커로 아래를 한 번에 돌리는 스크립트)
- godot/server/tools/package.mjs, package.test.mjs
- docs/remake/server.md

완료 기준:
- [ ] deploy-check.sh 한 번으로: 묶음을 로컬 주소에서 받아 install.sh → tetrafall 서비스가 켜지고 /health ok → install.sh 두 번째도 성공하고 서비스가 그대로 삶 → 새 태그로 tetrafall-update 성공 → 깨진 묶음 (안 켜지는 실행 파일, SHA 가 틀린 zip 각각) 은 앞 판으로 되돌아가고 /health 가 앞 태그 → tetrafall-doctor 가 정상일 때 0, 서비스를 멈추면 0 이 아님
- [ ] 상자를 껐다 켜도 (docker restart) 서비스가 저절로 켜짐
- [ ] tetrafall-voice 로 넣은 소리 파일이 /voice/list.json 에 나오고, 이름에 ../ 가 있거나 1MB 를 넘으면 거절
- [ ] Caddy 설정이 `caddy validate` 를 통과하고, 상자 안에서 Caddy 를 거친 WebSocket 이 봇 방 하나를 만들고 스냅샷을 받음 (인증서는 `tls internal` 로 바꿔 끼운 시험용)
- [ ] 서버가 일반 사용자 (root 아님) 로 돌고, 서비스 설정 밖의 폴더에 못 씀
- [ ] server.md 의 명령을 글자 그대로 돌려 안내에 적힌 화면과 같음. 여기서 못 보는 것 (오라클 화면·방화벽·arm64) 은 못 봤다고 문서 끝 '아직 안 해 본 것' 에 적음
- [ ] shellcheck 오류 0, node --test godot/server/tools/package.test.mjs 통과

## E1 · 웹 첫 화면과 목소리 받기 (M)
- 기댐: 없음

첫 화면을 8.2MB 이하로 줄이고 만화 말칸 로딩으로 바꾼다. 서버의 목소리 목록을 받아 사람별 비명을 튼다.

파일:
- godot/client/web/shell.html
- godot/client/export_presets.cfg
- godot/client/addons/web_music/export.gd
- godot/client/audio/sfx_pack.gd
- godot/client/audio/sfx.gd
- godot/client/audio/voice.gd
- godot/client/tools/build-web-template.sh
- godot/client/tools/web_first.cjs
- godot/client/tools/web_start.cjs
- godot/client/tests/test_w53.gd
- godot/client/tests/test_web.gd
- godot/client/tests/test_audio.gd

완료 기준:
- [ ] 직접 빌드 엔진으로 내보낸 뒤 첫 화면에 받는 br 크기 합이 8.2MB 이하(표로: 엔진·pck·나머지). 공식 엔진이면 9.4MB 이하
- [ ] 웹 빌드를 헤드리스 크롬으로 띄워 메뉴까지 가고, 그 뒤 첫 판에서 때리는 소리·비명 파일이 실제로 불림(콘솔 오류 0)
- [ ] sfx.pck 가 오기 전에 소리를 불러도 오류 줄 0(테스트)
- [ ] 진행 0%·50%·먹 마르는 중·실패 네 장을 docs/remake/look-menu.jpg 와 나란히 놓은 스크린샷, total 0 인 경우의 흐르는 막대 확인
- [ ] 목소리: 가짜 목록으로 닉네임 것 → 공용 → 내 폴더 → 구운 비명 순서, voiceOff 면 구운 것만, mp3 한 개 재생까지 테스트
- [ ] run_tests.gd 실패 0

## S1 · 지하철·공사장·맵 섞기 규칙 (L)
- 기댐: M0

두 맵의 배치·위험·끝나기·봇 맵 지식, 판마다 섞기, 마지막 한 명 규칙, 왕관, 시뮬 --map 과 원인별 표.

파일:
- godot/server/src/Tetrafall.Core/ConfigMaps.cs (새)
- godot/server/src/Tetrafall.Core/Game.Subway.cs (새)
- godot/server/src/Tetrafall.Core/Game.Site.cs (새)
- godot/server/src/Tetrafall.Core/Game.MapRules.cs
- godot/server/src/Tetrafall.Core/Game.cs
- godot/server/src/Tetrafall.Core/Game.Roof.cs
- godot/server/src/Tetrafall.Core/Game.Round.cs
- godot/server/src/Tetrafall.Core/Game.Match.cs
- godot/server/src/Tetrafall.Core/Game.Players.cs
- godot/server/src/Tetrafall.Core/Game.Practice.cs
- godot/server/src/Tetrafall.Core/Game.Pieces.cs
- godot/server/src/Tetrafall.Core/Game.Placement.cs
- godot/server/src/Tetrafall.Core/Game.CardFx.cs
- godot/server/src/Tetrafall.Core/Game.Snapshot.cs
- godot/server/src/Tetrafall.Core/Maps.cs
- godot/server/src/Tetrafall.Core/GameUtil.cs
- godot/server/src/Tetrafall.Core/Bot.Comic.cs
- godot/server/src/Tetrafall.Sim/MatchSim.cs
- godot/server/src/Tetrafall.Sim/Program.cs
- godot/server/tests/Tetrafall.Tests/SubwayTests.cs, SiteTests.cs, MapMixTests.cs (새)
- godot/server/tests/Tetrafall.Tests/MatchTests.cs
- godot/server/tests/Tetrafall.Tests/RoofTests.cs
- godot/server/tests/Tetrafall.Tests/ComicOffTests.cs

완료 기준:
- [ ] hash·cshash 그대로. comichash --map roof --chars ninja,tank 는 그대로이거나, 다르면 어느 장면이 '마지막 한 명' 규칙 때문인지 로그 줄로 보임
- [ ] 일곱 판 크기 배치 테스트: 선로 칸 표, 단 높이 표, 시작 자리 8곳이 모두 땅 위이고 선로 밖, 한 칸씩 걸어 오를 수 있음
- [ ] 전철: 예고 시각, 앞머리 순서로 한 틱에 한 명, 오리·바꿔치기 구조, 선로 블록 치움, 승강장 층이 안 지워짐, KickWall 을 부름
- [ ] 시멘트: 시각표·높이, 1.5초, 가장 낮은 사람부터 0.6초 간격, 빠져나오면 줄어듦, 벽이 자랄 때 안쪽으로 밀림, 벽 위에서 버티는 봇이 60초 안에 끝남
- [ ] 마지막 한 명: 2명 동시 압사·동시 전철·팀전 2:2 동시 모두 승자가 있음. 연습 모드는 예외
- [ ] 섞기: 첫 판 옥상, 세 판 안에 세 맵, 연달아 같은 맵 없음, rng 를 안 씀, match.next 가 판 끝 틱부터 나옴
- [ ] Tetrafall.Sim --match on --map subway --rounds 36 --players 2,4,8 --seed 1 과 777: 시간 초과 0, 무승부 0, 전철 45% 이상, 가장 긴 판 90초 이하
- [ ] 같은 명령 --map site: 시간 초과 0, 무승부 0, 굳음 35% 이상, 가장 긴 판 86초 이하
- [ ] 왕관: 우승자에게 가고 낙사시킨 사람에게 옮겨 감, 팀전 우승, 나간 사람이면 없어짐

## S2 · 건축가·갈고리 규칙과 예측 (L)
- 기댐: M0

여섯 기술, 날아가는 물건, 봇이 쓰기와 피하기, 줄 이동·붙들림 예측. comic 에서 고를 수 있는 캐릭터를 넷으로.

파일:
- godot/server/src/Tetrafall.Core/ConfigCrew.cs (새)
- godot/server/src/Tetrafall.Core/ConfigComic.cs
- godot/server/src/Tetrafall.Core/ConfigRoof.cs (COMIC_WEAPON_LOG 줄만)
- godot/server/src/Tetrafall.Core/Game.Slab.cs
- godot/server/src/Tetrafall.Core/Game.CharBuilder.cs
- godot/server/src/Tetrafall.Core/Game.CharHook.cs
- godot/server/src/Tetrafall.Core/Game.Combat.cs
- godot/server/src/Tetrafall.Core/Game.Physics.cs
- godot/server/src/Tetrafall.Core/Game.Cmd.cs
- godot/server/src/Tetrafall.Core/Player.Comic.cs
- godot/server/src/Tetrafall.Core/Bot.cs
- godot/server/src/Tetrafall.Core/Bot.Crew.cs (새)
- godot/server/src/Tetrafall.Trace/Program.cs (predict 장면)
- godot/server/tests/Tetrafall.Tests/CrewTests.cs (새)
- godot/server/tests/Tetrafall.Tests/CmdTests.cs
- godot/server/tests/Tetrafall.Tests/CardTests.cs
- godot/server/tests/Tetrafall.Tests/BotComicTests.cs
- godot/client/core/sim_move.gd
- godot/client/core/predict.gd
- godot/client/core/store.gd
- godot/client/tests/fixtures/predict.json
- godot/client/tests/comic/test_predict.gd

완료 기준:
- [ ] hash·cshash 그대로(comic 을 끈 건축가·갈고리는 예전 그대로). M0 만 합친 상태에서 comichash --map roof --chars ninja,tank 가 4706b271… 그대로
- [ ] 기술마다 수치 테스트: 벽 솟음·차기 방향·남이 뺏음·받아 주기 0.15·난간 3칸·이어 날리기, 집 시간표·되밀기·창문·2.5칸 위·냄비·팀, 넘기기 거리(피해 0·100%)·장전, 매달리기 네 가지, 빙글빙글 던지기·부딪힘·끊김·물건 넷·게이지 안 씀
- [ ] 붙들린 사람: 갈고리가 죽음·나감·판 끝·카운트다운 되면 반드시 풀림(각각 테스트)
- [ ] Trace -- predict --check 와 test_predict.gd: 매달리기 장면에서 서버와 클라 자리 차이 0.02칸 이하, 붙들림이 풀린 뒤 튐 0.25칸 이하
- [ ] Tetrafall.Sim --match on --rounds 36 --players 2,4,8 --seed 1: 봇이 네 기술을 모두 씀(판당 횟수 표), 시간 초과 0
- [ ] 잘못된 입력 섞기(FuzzTests)에 두 캐릭터를 넣어 예외 0

## W1 · 지하철 화면 (M)
- 기댐: M0

승강장·스크린도어·터널·전철·예고를 인쇄 만화 화풍으로. 서버 없이 M0 의 예시 스냅샷만으로 만든다.

파일:
- godot/client/world/subway_view.gd (새)
- godot/client/world/subway_city.gd (새)
- godot/client/world/subway_config.gd (새)
- godot/client/world/train.gd (새)
- godot/client/tests/comic/test_subway.gd (새)

완료 기준:
- [ ] 10·12·14·16·17·18·19칸에서 선로·벽·섬 칸이 스냅샷 격자와 같음(테스트)
- [ ] 전철 앞머리 자리가 약속 식과 같음, 두 줄 방향 반대(테스트)
- [ ] 평소·예고·지나가는 중 세 장을 docs/remake/look-fight.jpg 와 나란히 놓은 스크린샷. 예고 장면은 흑백으로 바꿔도 선로가 구별됨
- [ ] 벽 바로 앞에 사람을 세우고 3인칭 카메라 네 방향 사진에서 내 몸이 가려지지 않음
- [ ] 맵 메시 묶음 6개 이하, 8명 그리기 160번 이하(프레임 99% 값) — 숫자를 적음
- [ ] run_tests.gd 실패 0

## W2 · 공사장 화면 (M)
- 기댐: M0

철골 단·거푸집 벽·차오르는 시멘트·크레인 하늘·예고 점선. M0 의 예시 스냅샷만으로 만든다.

파일:
- godot/client/world/site_view.gd (새)
- godot/client/world/site_city.gd (새)
- godot/client/world/site_config.gd (새)
- godot/client/shaders/cement.gdshader (새)
- godot/client/tests/comic/test_site.gd (새)

완료 기준:
- [ ] 일곱 판 크기에서 단 높이·벽 높이가 스냅샷 격자와 같음(테스트)
- [ ] 시멘트 표면 높이 = 스냅샷 site.z, 다음 높이 점선 = site.top (테스트)
- [ ] 평소·예고·반쯤 잠김 세 장을 docs/remake/look-fight.jpg 와 나란히 놓은 스크린샷
- [ ] 잠긴 몸이 시멘트 색에 묻히지 않고 머리와 이름표가 보임(사진)
- [ ] 셰이더가 GL Compatibility 웹 빌드에서 오류 없이 켜짐
- [ ] 맵 메시 묶음 6개 이하, 8명 그리기 160번 이하(프레임 99% 값), run_tests.gd 실패 0

## B2 · 동작·표정·누른 프레임 (L)
- 기댐: B1, S2

두 캐릭터의 걷기·평타·기술·날아가기·승리 동작과 표정, F·R 을 누른 순간의 준비 자세(네 명 모두), 1인칭 팔, 붙들림·동상·전철에 붙은 몸.

파일:
- godot/client/chars/cast_moves.gd
- godot/client/chars/cast_config.gd
- godot/client/chars/launch_pose.gd
- godot/client/chars/viewmodel.gd
- godot/client/chars/body.gd
- godot/client/chars/face.gd
- godot/client/world/bodies.gd
- godot/client/world/held_view.gd
- godot/client/world/world.gd
- godot/client/tests/comic/test_cast_motion.gd
- godot/client/tests/comic/test_first_person.gd

완료 기준:
- [ ] 네 캐릭터 모두 skill·ult 를 누른 다음 프레임에 준비 자세가 시작됨, 서버 확인이 200ms 안에 없으면 풀림, 쿨·게이지가 모자라면 안 나옴(테스트)
- [ ] 기술 여섯의 준비·맞음·끝 동작을 이어 붙인 그림과 docs/remake/look-fight.jpg 를 나란히 놓은 스크린샷
- [ ] 붙들린 몸이 갈고리 둘레를 돌고 풀리면 날아가는 자세로 이어짐, 굳은 동상·납작 붙은 몸 사진
- [ ] 발이 미끄러지는 양이 닌자·탱크 기준 안(tools/foot_slide.gd 숫자)
- [ ] run_tests.gd 실패 0, 8명 그리기 160번 이하(프레임 99% 값)

앞 묶음에서 넘어온 것:
- 새 몸의 무기 잡는 각도·물건 (안전모 쪽 뿅망치, 갈고리 쪽 뚫어뻥·종이 모자) 과 표정 부품이 동작 중에 몸을 뚫거나 뜨지 않는지. 생김새·색은 재혁이 확정해서 안 바꿈
- 1인칭 건축가: 찌르기 때 무기가 화면의 약 30% 를 덮음, 올려 차기 때 팔이 안 보임
- 서버 이벤트 이름은 interfaces-2 의 것 (hookSwing·hookSwingEnd, players[].heldBy). 예측은 붙들림이 풀리면 0.2초에 제자리로 옮겨 감 (S2)

## F1 · 효과·만화 글자·소리 (L)
- 기댐: S1, S2, W1, W2

날아가는 벽·집 앞면·줄·빙글빙글·전철·시멘트의 효과와 글자, CC0 소리, 맵별 음악, 셰이더 미리 데우기.

파일:
- godot/client/world/slab_view.gd
- godot/client/world/hook_fx.gd
- godot/client/world/bblocks.gd
- godot/client/world/bblock_look.gd
- godot/client/world/marks.gd
- godot/client/world/body_fx.gd
- godot/client/world/warm_comic.gd
- godot/client/fx/fx.gd
- godot/client/fx/fx_config.gd
- godot/client/fx/comic_text.gd
- godot/client/fx/ko.gd
- godot/client/audio/audio.gd
- godot/client/audio/music.gd
- godot/client/audio/comic/ (comic.json 과 새 소리)
- godot/client/tools/prep-comic-sfx.mjs
- godot/client/assets/CREDITS.md
- godot/client/tests/comic/test_fx_comic.gd
- godot/client/tests/test_complete.gd
- godot/client/tests/test_audio.gd
- godot/client/tests/test_bblocks.gd

완료 기준:
- [ ] 약속 D 의 새 이벤트마다 소리·글자·효과가 하나 이상 연결됨을 표로 보는 테스트(빠진 이벤트 0)
- [ ] tests/test_complete.gd 의 SOON 표를 비우고 지움 (서버 이벤트가 모두 화면 처리기에 있음)
- [ ] 새 소리 파일마다 CREDITS.md 에 출처와 CC0 표시, 새 소리 합 600KB 이하이고 첫 화면 pck 에 안 들어감
- [ ] 벽 날아감·집 쓰러짐(창문 칸 보임)·빙글빙글·전철 충돌·굳음 다섯 장을 docs/remake/look-fight.jpg 와 나란히 놓은 스크린샷
- [ ] 8명이 한꺼번에 기술을 쓰는 장면에서 만화 글자가 동시에 6개를 넘지 않고 내 캐릭터가 보임(사진)
- [ ] 첫 사용 때 셰이더 때문에 멈추는 일 없음(warm_comic 목록 테스트), 그리기 160번 이하(프레임 99% 값), run_tests.gd 실패 0

앞 묶음에서 넘어온 것:
- 벽이 차여 날아갈 때 서버는 bblockGone 을 안 보내고 slab 만 보냄. 집 앞면 칸은 bblocks 의 kind "fac"
- 전철 앞머리 자리는 화면 쪽 subway_view.gd train_front(i)
- 지금 두 새 맵에서 옛 곡 (volcano) 이 나옴 → 맵마다 만화 판 곡
- 시멘트가 차오를 때 튀는 것, 사람이 빠지고 나올 때 효과·글자가 아직 없음

## U1 · 대기실 네 칸·맵 알림·화면 글 (M)
- 기댐: B1, S1, S2

캐릭터 네 칸과 기술 설명, 다음 판 말칸과 한 줄 규칙, 새 죽음 원인 글, 메뉴 무대에 네 명, 연습 맵 고르기, 팀전 화면.

파일:
- godot/client/ui/lobby.gd
- godot/client/ui/paper_config.gd
- godot/client/ui/match_config.gd
- godot/client/ui/round_page.gd
- godot/client/ui/cards_ui.gd
- godot/client/ui/comic_ink.gd
- godot/client/ui/char_stage.gd
- godot/client/ui/hud.gd
- godot/client/ui/hud_extra.gd
- godot/client/ui/results.gd
- godot/client/ui/ui_calc.gd
- godot/client/ui/awards_calc.gd
- godot/client/ui/practice.gd
- godot/client/world/roof_stage.gd
- godot/client/world/world_config.gd
- godot/client/core/autopilot.gd
- godot/client/tests/comic/test_lobby_match.gd
- godot/client/tests/comic/test_hud.gd
- godot/client/tests/comic/test_cards_ui.gd

완료 기준:
- [ ] 8명 판을 카드 고르기와 둘째 판까지 다시 그려 그리기 160번 이하 (프레임 99% 값), 앞뒤 사진이 같음
- [ ] 대기실에 네 칸, '준비 중' 도장 없음, 고르면 서버로 맞는 id 가 감. 기술 설명 여섯 줄이 이 설계의 규칙과 같음
- [ ] 맵 셋 모두 다음 판 말칸 → 카운트다운 한 줄이 나옴. 맵을 정해 둔 방에서는 말칸이 안 나옴
- [ ] 전철·굳음 죽음이 킬 알림·부활 자리 글·결과·상 계산에서 빈칸이나 영어 없이 나옴(네 자리 테스트)
- [ ] 팀전 2:2 에서 이긴 팀·카드·표지로 가는 길이 개인전과 같이 돌아감(테스트 + 사진)
- [ ] 메뉴·대기실·카드 쪽·카운트다운 네 장을 docs/remake/look-menu.jpg 와 나란히 놓은 스크린샷, 1280×720 과 960×540 에서 글자가 안 넘침
- [ ] run_tests.gd 실패 0

앞 묶음에서 넘어온 것:
- 그리기: 8명 판을 다시 그려 재면 판 도중은 두 새 맵 다 119번 아래인데, 카드 고르는 화면이 221번, 카드가 붙은 둘째 판이 151~177번. ui/comic_ink.gd 의 스티커와 카드 쪽 그림을 한꺼번에 그려 160번 아래로 (프레임 99% 값, 모습은 그대로)
- 대기실 큰 캐릭터에서 새 두 캐릭터의 무기 끝이 칸 밖으로 잘림 (ui/char_stage.gd SIDE_K)
- 맵 섞기가 방 기본값 (map.choice "mix"). 다음 맵은 match.next·nextMap

## C2 · 구경 카메라 (S)
- 기댐: 없음 (묶음 3 과 같이)

죽은 뒤 남을 구경할 때, 대상 뒤가 벽·쌓인 블록이면 카메라가 대상 머리 속까지 당겨져 화면이 모자 하나로 덮임. 공사장 8명 판 재연에서 실제로 나옴. 카메라가 가까이 붙는 대신 옆이나 위로 돌아 대상과 둘레가 보이게 한다.

파일:
- godot/client/world/cam_rig.gd
- godot/client/world/spec_cam.gd
- godot/client/world/cam_math.gd (구경 부분만. 내 3인칭 수치 TP 는 안 바꿈)
- godot/client/tests/comic/test_cam.gd
- godot/client/tests/test_feel.gd (test_c10_spec_* 만)

완료 기준:
- [ ] 녹화 두 개 (공사장·지하철 8명) 를 다시 그려, 구경하는 동안 대상 머리까지 1.6칸보다 가까운 프레임 0 (지금 몇 프레임인지도 적음)
- [ ] 대상이 지형·블록에 가려진 프레임 비율이 지금보다 안 늘어남, 카메라가 한 프레임에 튀는 거리도 지금보다 안 커짐 (전체 보기로 바꾸는 순간 빼고)
- [ ] 벽 앞·모퉁이·쌓인 블록 사이에 대상을 세운 테스트
- [ ] 같은 순간의 앞뒤 사진, 내 3인칭 카메라 테스트 그대로, run_tests.gd 실패 0

## S3 · 밸런스와 기준선 (L)
- 기댐: 앞 묶음 전부

네 캐릭터 × 세 맵을 많이 돌려 수치를 맞추고, 봇의 눈에 띄는 헛짓을 고치고, comichash 를 한 번에 다시 고정한다. (2026-12-24: 화면 쪽 마무리는 S4 로 나눔, 시험판 올리기는 메인이 함)

파일:
- godot/server/src/Tetrafall.Core/ConfigCrew.cs · ConfigMaps.cs · ConfigRoof.cs · ConfigComic.cs
- godot/server/src/Tetrafall.Core/Bot*.cs (새 두 캐릭터·새 맵 갈래만)
- godot/server/src/Tetrafall.Sim/ (재는 표가 모자라면)
- godot/server/tests/Tetrafall.Tests/fixtures/comic-hash.json
- godot/server/tests/Tetrafall.Tests/CrewBalanceTests.cs (새)
- godot/server/README.md
- 수치를 옮겨 적은 클라 파일 (fx_config.gd · match_config.gd · core/predict 자료처럼 서버 값과 같은지 테스트가 보는 곳만)

완료 기준:
- [ ] Tetrafall.Sim --match on --map mix --rounds 150 --players 2,4,8 을 시드 1 과 777 로: 시간 초과 0, 무승부 0, 네 캐릭터 ×기대가 두 시드 평균으로 0.85~1.15 (2명 판은 0.8~1.2)
- [ ] 맵마다 가장 많은 사망 원인이 다름: 옥상 낙사, 지하철 전철, 공사장 굳음. 어느 맵도 한 원인이 75% 를 넘지 않음
- [ ] 판 길이 가운데 값이 첫 조각의 옥상과 비슷함 (지하철·공사장 ±40%). 표를 README 에
- [ ] comichash 새 값 고정 + 바뀐 까닭 (캐릭터 넷, 맵 섞기, 마지막 한 명, 왕관, 새 스냅샷 필드, 깔린 사람 순서, 이번 수치) 을 README 에. hash·cshash 는 그대로
- [ ] dotnet test 실패 0, 봇 낀 새 테스트는 20번 되풀이해 모두 통과
- [ ] 8명 방 서버 CPU·접속당 전송량이 첫 조각 (코어 8~11%, 45~80KB/s) 의 1.3배 안. 세 맵 모두

앞 묶음에서 넘어온 것:
- 지금 만화 해시: 인자 없이 1e39d14e…, --map roof --chars ninja,tank 는 87525591… (4706b271… 에서 바뀐 까닭은 '한 블록에 여럿이 깔리면 피해 큰 사람부터' 순서 하나. 매치 8인 3624틱, 죽은 사람·원인·시각은 같음)
- 봇끼리 잰 값: 8인 건축가 ×기대 0.62 로 약함, 갈고리 1.18 (12매치라 표본 작음). 2인 공사장 굳음 약 41%. 봇이 전철 종을 놓치는 비율 25%
- 봇의 '머리 위로' 는 절반쯤 빗나감. 매달려 차기·물건 던지기는 드물게 씀. 봇이 못 쓰는 기술은 캐릭터가 약하게 재지니, 수치를 만지기 전에 봇이 기술을 얼마나 맞히는지 먼저 본다 (MatchSim 의 기술 횟수 표)
- 화분 배달 카드가 갈고리 기술에는 안 터짐 (ConfigRoof.cs CARD_PLANT_SKILLS 에 "hook" 이 없음) → 넣는다. 카드 글이 '세게 맞은 사람 머리 위로 화분' 이라 안 터지면 고장으로 보임
- godot/server/README.md 에 새 환경 변수 (TF_BIND·TF_PUBLIC_URL·TF_TRUST_PROXY·TF_MAX_CONN·TF_MAX_CONN_IP·TF_VOICE_DIR), 시뮬 --map, 테스트 수

## S4 · 합친 화면 마무리 (M)
- 기댐: 앞 묶음 전부

셋째 묶음을 합친 뒤 실제 판에서 아직 아무도 못 본 순간을 보고 고치고, 처음 들어갈 때 멈추는 것을 줄이고, 재혁이 받아서 해 볼 문서를 맞춘다.

파일:
- godot/client/world/ (site_*.gd · subway_*.gd · roof_*.gd · slab_view.gd · hook_fx.gd · bodies.gd · bblocks.gd)
- godot/client/chars/viewmodel.gd
- godot/client/fx/ · godot/client/audio/
- godot/client/ui/hud.gd · hud_extra.gd · ui_calc.gd · menu.gd
- godot/client/tests/comic/
- godot/client/README.md
- docs/remake/playtest.md

완료 기준:
- [ ] 실제 서버 + 클라로 섞기 매치를 우승 표지까지: 4명 한 번, 8명 한 번. 서버 예외 0, 스크립트 오류 0. 세 맵 판 사진 + 표지를 look-fight.jpg 와 나란히
- [ ] 실제 판 (자동 조종·녹화·연습 방) 에서 다음 순간의 사진: 굳은 동상, 앞유리에 붙은 몸이 지나감, 마지막 한 명 알림, 왕관을 빼앗을 때의 글자·소리 (쓴 모습은 K1), 1인칭으로 붙들려 돎, 1인칭으로 날아온 벽에 맞음. 이상한 것은 고침
- [ ] 갈고리 R '빙글빙글' 에서 분홍 줄이 보임: 붙들린 사람이 뚫어뻥 끝에 바로 붙어 돌아 줄이 안 보이는데, 줄이 늘어져 도는 것이 이 기술의 그림이다. 서버의 붙들린 자리 (반지름) 는 그대로 두고 뚫어뻥 컵과 손 자세·줄 그리기로 맞춤
- [ ] 킬 알림의 조사가 이름에 붙음: 지금 '봇 호떡 이 · P1 날려 버림' → '봇 호떡이 P1 날려 버림'. 하얀 이름 칸도 종이 위에서 보이게
- [ ] 새 두 맵에 처음 들어가는 프레임: 공사장 첫 update 가 헤드리스에서 50~65ms → 25ms 아래 (동네 메시를 미리 만들거나 나눠 만듦). 재는 방법을 테스트나 README 에
- [ ] 화면 SITE 예고 시간 (site_config.gd MARK.warn_ms) 이 서버 SITE_WARN_MS 와 같은지 보는 테스트
- [ ] 메뉴 딱지 '제 1 화 · 2~8명 · 옥상 대난투' 를 맵 셋에 맞게: '제 2 화 · 2~8명 · 옥상·지하철·공사장' (칸에 안 넘치게)
- [ ] 8명 판 그리기 수가 두 새 맵에서 160 이하 그대로 (지금 합친 값: 지하철 99% 124, 공사장 99% 131. 옥상도 잼)
- [ ] playtest.md 를 이번 판에 맞게: 새 두 캐릭터·두 맵, 해 볼 순서 10~15분, 물어볼 것 3개, 아직 안 된 것. 짧은 해요체 말고 지금 문서 말투 그대로
- [ ] godot/client/README.md 에 이번 기준선 (테스트 수, 그리기 수, 재연 도구)

## K1 · 꾸미기 (L)
- 기댐: 셋째 묶음까지 (S3·S4 와 같이 돌고, 합치기는 중간 시험판 뒤)

모자 10·승리 자세 4·말풍선 6·종이왕관, 매치 끝에 하나 받기, 꾸미기 화면, 서버 setLook.

파일:
- godot/client/chars/hats.gd (새)
- godot/client/chars/cast.gd
- godot/client/chars/cast_moves.gd
- godot/client/chars/body.gd
- godot/client/world/bodies.gd
- godot/client/ui/look_page.gd (새)
- godot/client/ui/lobby.gd
- godot/client/ui/cover_page.gd
- godot/client/ui/awards_calc.gd
- godot/client/ui/ui_prefs.gd
- godot/client/ui/portrait.gd
- godot/client/tests/comic/test_looks.gd (새)
- godot/server/src/Tetrafall.Core/Looks.cs (새)
- godot/server/src/Tetrafall.Core/Player.Comic.cs
- godot/server/src/Tetrafall.Core/Game.Snapshot.cs
- godot/server/src/Tetrafall.Server/Rooms.cs
- godot/server/tests/Tetrafall.Tests/LookTests.cs (새)

완료 기준:
- [ ] 받기 규칙 테스트: 상에 묶인 모자 우선, 있으면 다음 순서, 연습은 안 줌, 중간에 나가면 안 줌, 다 받으면 멈춤, 껐다 켜도 남음
- [ ] 서버: 모르는 id·긴 글자·숫자·매치 중 변경은 무시. 모자를 쓴 봇 판과 안 쓴 봇 판의 결과가 같음(능력치 영향 없음)
- [ ] 서버의 모자·자세 목록과 클라 목록이 같음을 보는 테스트
- [ ] 모자를 다 쓴 8명 판의 그리기 수가 안 쓴 판보다 1번 이하로만 많음(왕관)
- [ ] 네 캐릭터 × 모자 10 그림표, 꾸미기 화면, 표지 자세 사진을 look-menu.jpg 와 나란히 놓은 스크린샷. 냄비 카드가 모자를 덮음
- [ ] comichash 그대로(꾸민 사람이 없으면 필드가 안 실림)

## Z1 · 통합 리뷰와 마지막 시험판 (M)
- 기댐: K1

처음부터 끝까지 여러 눈으로 살피고, 확인된 문제만 고치고, 문서와 해 볼 순서를 맞추고, 마지막 시험판을 올린다. main 병합은 재혁이 말할 때만.

파일:
- docs/remake/README.md
- docs/remake/design.md
- docs/remake/playtest.md
- docs/remake/server.md
- CLAUDE.md (다시 만들기 절만)
- godot/client/README.md
- godot/server/README.md
- 확인된 지적을 고치는 파일

완료 기준:
- [ ] dotnet test·run_tests.gd 실패 0, 해시 셋이 README 의 값과 같음
- [ ] 섞기 매치를 4명·8명·팀전 2:2·중간 재접속 네 가지로 표지까지 끝냄(서버 예외 0, 클라 오류 줄 0)
- [ ] 웹 빌드에서 첫 화면 크기 기준과 8명 한 매치 끝까지, 느린 회선(150ms·손실) 흉내에서 내 갈고리 줄 이동의 튐 0.25칸 이하
- [ ] 두 캐릭터·두 맵·꾸미기·로딩 화면을 기준 그림과 나란히 놓은 마지막 사진 묶음
- [ ] 지적마다 재현 명령이나 테스트가 있고 고친 뒤 통과
- [ ] playtest.md 에 재혁이 해 볼 순서(10분짜리), 릴리스 묶음 네 가지가 켜짐

# 리뷰 고치기 (review-2.md)

네 단위가 동시에 돈다. 번호는 `review-2.md` 의 지적 번호, M 은 메인이 찾은 것. 지적마다 **먼저 재현하고** (테스트나 명령), 고치고, 같은 것으로 다시 확인한다. 까닭이 지적과 다르면 지적 말고 사실을 따르고 assumptions 에 적는다. 새 기능은 넣지 않는다.

## X1 · 서버 규칙 고치기 (M)
맡은 것: 1, 3, 5 (서버 쪽), 6, 7, M5.

- 1번은 두 줄만 고치고 끝내지 않는다: `Tetrafall.Core` 에서 만화 판이 지나는 길의 격자 직접 읽기·쓰기 (`grid[Idx(…)]`·`gridPiece[Idx(…)]` 들) 를 모두 훑어, 몸·물건 높이가 격자 위 (z ≥ H) 나 판 밖일 때 터질 수 있는 곳을 같이 막는다. 공중 F 는 격자 위에서도 기둥 없이 튀어 오른다 (돌아오는 기술이 안 먹으면 억울함).
- 마구 누르기 시험을 테스트로 남긴다: 시드 고정, 네 캐릭터·세 맵·풍선 카드 2단 섞음, 사람 대신 F·R·점프·대시를 마구 누름, 예외 0. 전체 테스트 시간이 크게 안 늘게 짧게 (10초 안쪽), 긴 것은 한 번 손으로 돌려 checks 에 적는다.
- 3·6번은 한 번에: 소품의 바닥 높이 `q.z` 를 모든 소품 높이 계산에서 본다 (PropAt·PullThing 말고 다른 곳도 grep). 벤치·자판기·드럼통·옥상 소품을 R 로 뽑기, 위에 건축가 블록이 얹힌 채 뽑기.
- 5번: 만화 판에서만 `castDrop {who, kind: "skill", why: "room"}`. `interfaces-2.md` 에 한 줄 (`why` 는 새 필드, 없으면 예전 뜻). F 쿨은 지금처럼 안 잃는다.
- 7번: 만화 판의 층 지우기가 건축가 블록 기록·창문 구멍도 같이 내린다.
- M5: 만화 판에서 봇이 들어올 때 방에 가장 적은 캐릭터 가운데서 무작위 하나 (`rng()` 는 예전처럼 한 번만). 사람이 고른 것도 센다. 예전 판·시뮬이 캐릭터를 정해 주는 길은 그대로.
- 15번 상자는 그대로 둔다 (재혁이 정할 것).

파일: `godot/server/src/Tetrafall.Core/` (Game.CharBuilder·Game.CharHook·Game.Pieces·Game.Combat·Game.Players·Game.Roof·Game.Slab·Game.CardFx·Game.Cmd·ConfigCrew 등 규칙 파일), `godot/server/tests/`, 만화 판 해시 기준 자료, `godot/server/README.md` 와 `godot/client/README.md` 의 해시 값, `docs/remake/interfaces-2.md`

완료 기준:
- [ ] 지적마다 이름 붙은 테스트: 높이 17.2 에서 공중 F, 16칸 위에서 땅 F (방 메시지로 보내 방이 안 닫힘), 벤치 R, 얹힌 자판기·벤치 R 뒤 바닥 그대로, 벽에 붙은 F 의 castDrop, 층 지운 뒤 25초에 주인 없는 상자 0
- [ ] 봇 7명 방을 시드 50개로 만들어 네 캐릭터가 늘 1명 이상, 가장 많은 캐릭터와 적은 캐릭터 차이 1 이하
- [ ] 마구 누르기 손으로 160매치 넘게: 예외 0
- [ ] hash·cshash 그대로. comichash 가 바뀌면 까닭을 README 에 적고 다시 고정
- [ ] `check.sh a` 통과

## X2 · 서버 지키기·설치·웹 로딩·문서 (M)
맡은 것: 2, 8, 9, 10, 11, 12, 13, 15 (playtest 한 줄), 16, M7.

- 2번: 줄에 넣기 전에 접속마다 개수와 푼 크기를 세고 넘으면 끊는다 (WebSocket 닫기 코드와 짧은 까닭). 정상 클라가 절대 안 걸리게: 지금 클라가 보내는 가장 바쁜 때를 재서 그 몇 배로 잡고 숫자는 설정에 둔다. 서버 전체에 쌓인 양에도 상한. 한 바퀴에 처리하는 메시지 수에 상한을 둬서 틱이 늘 돌게 한다. 압축 폭탄 (작은 바이트 → 큰 글) 도 푼 크기로 센다.
- 8번: 주소 하나가 동시에 여는 방 수 상한 (기본 3, 설정·환경 변수). 같은 집 친구 여럿이 막히지 않게 '만든 방' 만 센다. 빈 연습 방도 짧은 유지 시간. 거절 글은 사람이 알아듣게.
- 9번: 기록 파일 총량·개수 상한, 넘으면 오래된 것부터 지움 (지금 쓰는 것은 안 지움). 판을 한 번도 안 한 방의 기록은 닫을 때 지움. tetrafall-doctor 가 남은 파일 개수도 봄. 지우는 폴더는 서버가 만든 기록 폴더 안으로만 — 다른 파일은 절대 안 지운다.
- 10번: 실패하면 바로 멈추고, 있는 Caddy 가 옛 판이면 공식 저장소에서 새로 올림. 우리 설정이 필요로 하는 가장 낮은 버전은 Caddy 문서로 확인. 도커가 되면 `deploy-check.sh` 에 '받기 실패 → 다시 돌리면 고쳐짐' 을 넣는다.
- 11번: 로딩 중 잡히지 않은 거절을 fail 로. 로딩이 끝난 뒤의 거절은 건드리지 않는다.
- 12·13번: `server.md` 를 윈도 PowerShell 5.1 에서 되는 명령으로. 못 돌려 본 것은 못 돌려 봤다고 적는다. 주소는 비밀이 아니고 그 안에 IP 가 들어 있다는 것, 녹음 목소리는 주소를 찾은 누구나 들을 수 있다는 것을 분명히.
- 15·16번: `playtest.md` 에 한 줄씩 (콤보 끝 상자, 연습 창에서 'R 항상 가득'·'F 쿨 없음' 켜기 — 실제 화면 글과 같게).
- M7: `package.mjs` 가 쓰는 README.txt 글을 네 캐릭터·세 맵·꾸미기로.

파일: `godot/server/src/Tetrafall.Server/`, `godot/server/deploy/`, `godot/server/tools/` (package.mjs 와 그 테스트), `godot/server/tests/` 의 서버 프로그램 테스트, `godot/client/web/shell.html`, `docs/remake/server.md`, `docs/remake/playtest.md`

완료 기준:
- [ ] 도배 시험: 접속 1개가 100KB/s 와 전속력으로 보내도 다른 방 스냅샷이 초당 25개 이상, 서버 메모리 200MB 이하, 보낸 쪽은 끊김. 같은 시험을 진짜 Caddy 뒤에서도 (받을 수 있으면)
- [ ] 정상 놀이 (사람 클라 + 봇 7, 연타) 5분에 끊김 0
- [ ] 방 상한·빈 연습 방·기록 지우기 테스트, 기록 폴더 밖 파일이 안 지워지는 테스트
- [ ] 설치 스크립트: 받기 실패를 흉내 낸 첫 실행은 멈추고, 다시 돌리면 새 Caddy (흉내든 도커든 돌린 방법을 적음)
- [ ] 웹: wasm 도중 끊김·pck 도중 끊김·404 세 경우 5초 안에 '앗, 끊겼어요!' 와 버튼, 정상 로딩은 그대로
- [ ] `check.sh a` 와 묶음 테스트 통과

## X3 · 3인칭 카메라가 가려지는 문제 (M)
맡은 것: M1, M2, M3, 4번의 시계 한 줄.

- M1: 카메라와 내 몸 사이 (카메라 바로 앞 포함) 에 든 남의 몸을 비치게 한다. 구경 카메라의 `set_see_thru` 를 되도록 그대로 쓴다. 나를 치려는 상대가 누구인지·무엇을 하는지는 계속 읽혀야 한다: 화면 가운데를 넓게 덮을 때만, 부드럽게 들고 난다. 카메라 가까이의 몸은 더 많이 비침. 그 몸의 먹선도 같이 옅어진다. 그리기 수는 안 늘린다. 모자·카드 소품·들고 있는 물건도 같이.
- M2: 재현은 팀전 녹화 (107초쯤, 아래 '더하는 말'). 까닭을 먼저 찾는다 (난간 기둥 속인지, 시멘트 면 아래인지, 거푸집 속인지).
- M3: 승자가 블록 속·좁은 데 갇힌 채 이긴 느린 그림. 1인칭과 클로즈업은 앞에서 고쳤고 3인칭 쪽이 남았다.
- 카메라가 단단한 것 속이나 까만 뒷면 속에 있는 프레임을 세는 작은 도구를 만들어 (녹화 여러 개, 화면 없이) 고치기 전·뒤를 잰다: 세 맵 × 2·4·8명.
- 4번: `update_victory` 가 재연 시계를 쓰게.

파일: `godot/client/world/cam_rig.gd`, `cam_math.gd`, `spec_cam.gd`, `world.gd`·`bodies.gd` 의 카메라·비침 부분, `godot/client/chars/body.gd` 의 비침 부분, `godot/client/core/config*.gd` 가운데 손으로 쓰는 카메라 설정, `godot/client/tests/`, `godot/client/tools/`

완료 기준:
- [ ] 고치기 전·뒤 같은 장면 사진: M1 (탱크·건축가가 눈앞), M2, M3
- [ ] 위 녹화들에서 카메라가 막힌 것 속에 있는 프레임 0, 남의 몸이 화면의 35% 넘게 불투명하게 덮는 프레임이 고치기 전의 1/5 이하 (재는 법을 적음)
- [ ] 평소 (아무도 안 가릴 때) 카메라 자리는 고치기 전과 같음 (녹화 하나로 자리 차이 0.01칸 이하)
- [ ] `check.sh a` 통과, 스크립트 오류 0

## X4 · 화면·효과 고치기 (M)
맡은 것: 5 (글), 14, 15 (대기실 설명 글), 17, 18, 19, 20, M4, M6.

- 14번: 예고하는 동안 승강장 안쪽에서도 눈으로 '지금 밀 때' 를 안다. 안전선이나 선로 옆벽이 선로 전체 길이로 빨간 빗금으로 깜빡, '땡땡땡!' 은 굴마다·예고 내내 되풀이. 전철이 실제로 지나가면 끝. 다른 글자와 안 겹치게.
- M4: 솟는 땅을 그 맵 바닥 그림 (옥상 바닥·승강장 타일·공사장 판자) 의 인쇄 만화 재질 + 먹선으로. 바닥이 통째로 들려 올라온 것처럼 옆면에 깨진 단면. 그리기는 지금처럼 한 벌, 색은 새로 만들지 말고 맵 색을 쓴다.
- 5번: `castDrop` 의 `why: "room"` 이면 F 칸 옆에 짧은 글 '자리 없음' (R 의 ultFail 과 같은 모양). 필드가 없으면 지금처럼 움찔만.
- 15번: 건축가 기술 설명에 '콤보 끝 타: 상자 한 칸이 솟고, 다시 치면 날아감' 을 대기실 자리에 맞게.
- 17번: 고른 캐릭터가 가장 잘 보여야 한다. 1280x720·960x540·1920x1080.
- 18번: 카드를 여러 장 단 네 캐릭터 × 승리 자세 전부 (기본 포함) 를 표지로 찍어 얼굴·모자·팔이 읽히는지 보고, 표지에서만 자세 카메라·소품 크기·보이는 소품 수를 맞춘다.
- M6: 표지·카드·판 사이 화면에서 핑·접속 딱지가 다른 종이를 안 덮는다.
- 19·20번: 저장 파일이 망가져도 오류 0. 저장은 임시 파일에 쓴 뒤 바꾸기 + 하나 전 것 남기기, 깨졌으면 하나 전 것으로. 웹에서도 되는지 확인.

파일: `godot/client/ui/`, `godot/client/fx/`, `godot/client/world/subway_view.gd`·`subway_config.gd`·`marks.gd`, 필요하면 `godot/client/audio/`, `godot/client/tests/`, 본문 글꼴

완료 기준:
- [ ] 고치기 전·뒤 같은 장면 사진: 14 (승강장 안쪽 눈높이 3인칭), M4 (세 맵), 17 (세 화면 크기), 18, M6
- [ ] 망가진 ui.json (빈 파일·잘린 글·틀린 종류 여섯 가지) 로 켜서 스크립트 오류 0, 하나 전 저장이 살아남는 테스트
- [ ] 8명 지하철 녹화의 그리기 수가 고치기 전보다 3 넘게 안 늘어남
- [ ] `check.sh a` 통과, 스크립트 오류 0

# 넓은 판 (재혁, 2026-12-24 시험판을 해 보고)

재혁 말: "맵이 약간 답답한 느낌이 있음 작게 느껴져서". 되물어 정한 것:
- 4명 옥상에서 느낌. 판 크기는 사진 셋 (14·16·18칸) 을 보고 **16칸**. 다른 인원도 한 단계씩.
- 벽·블록을 등지면 카메라가 뒤통수에 붙음 → **가리는 것을 만화 점무늬로 비치게** 하고 카메라 거리는 거의 그대로.
- "넓을 땐 너무 멀리 있어서 작아 보임" 은 **게임 후반**. 재 보니 카메라는 후반에도 5.4칸 (구경 4.7칸) 그대로이고, 바닥이 4×4 까지 줄어 큰 배경 속 작은 섬이 되는 것 → 남는 섬을 키우고 카메라가 다가감.
- 거슬린 물건은 소품이 아니라 **떨어져 쌓인 블록**.
- "1인칭도 좋을듯 꽤" → 기본은 3인칭 그대로, 1인칭을 다듬고 바꾸는 키 (V) 를 눈에 띄게.

메인이 미리 잰 것 (봇 24매치씩, 옥상 4명): 14칸 한 판 47.1초·매치 11분 18초 / 16칸 (물탱크 없이) 53.5초·12분 24초 / 18칸 54.0초·12분 42초. 압사 비율 38~40% 로 거의 같음.

## Y1 · 넓은 판과 덜 쌓이는 블록 — 서버 (L)
- 기댐: X1
- 파일: `godot/server/src/Tetrafall.Core/` 의 손으로 쓰는 파일 (Config.g.cs·Maps.g.cs 빼고), `godot/server/tests/`, 만화 판 해시·예측 기준 자료 (`comic-hash.json`, 클라 `tests/fixtures/predict.json` 은 도구로 다시 뽑기만), `godot/server/README.md`·`godot/client/README.md` 의 '지금 값' 표, `docs/remake/interfaces-2.md` 의 H
- 만화 판 크기 `COMIC_FIELD_SIZES`: 2명 12 · 3명 14 · 4명 16 · 5명 17 · 6명 18 · 7명 19 · 8명 20. 예전 판은 그대로. 20칸 배치를 세 맵에 새로. 연습 방은 16칸.
- 소품은 인원이 같으면 지금과 같은 수: 4명 16칸 옥상 = 실외기 2 + 계단실 1 + 디딤돌 1 (물탱크 없음). 지하철·공사장도 인원 기준으로 맞춘다. 선로 두 줄·한 줄은 '밀 곳이 얼마나 자주 있나' 로 정한다.
- 무너짐: 빠른 무너짐이 멈추는 크기 (`CRUMBLE_MIN`, 지금 4×4) 를 4명부터 6×6 (홀수 판 7×7), 2~3명은 5×5 안팎으로. 그 뒤 느린 무너짐 (`CRUMBLE_LATE_*`) 은 판이 꼭 끝나게 하는 장치라 남겨 두고, 큰 섬에서 버티는 판이 길어지지 않게 끝 크기와 간격을 다시 잡는다. 시작 시각과 간격을 다시 맞춰 판 길이 가운데값 45~60초, 90% 90초 이하, 끝나지 않는 판 0. 공사장 꼭대기 넓이도 같은 뜻으로.
- 쌓인 블록에 상한: 착지한 블록이 덮은 칸이 남은 바닥의 일정 비율 (시작값 25%, 재서 정함) 을 넘으면 가장 오래된 조각 (되도록 위에 아무것도 안 얹힌 것) 부터 금이 가고 잠시 뒤 부서져 사라진다. 위에 선 사람은 그냥 떨어진다 (피해 없음). 얹힌 조각이 공중에 남으면 안 됨. 건축가 블록·소품·지형은 셈에서 뺀다. 갈고리가 뽑을 블록이 판마다 남아 있게 0 으로 만들지는 않는다. 고치기 전·뒤 덮인 비율을 5초마다 잰 표를 남긴다.
- 이벤트는 interfaces-2.md 'H'.
- 봇이 넓은 판에서도 서로 찾아가 싸우는지 (아무도 안 맞는 5초 넘는 틈의 비율을 전·뒤로), 캐릭터 판 승 ×기대 0.85~1.15 (2·4·8명, 맵마다도 봄), 압사 비율 25~45%.
- 완료 기준: 위 숫자들을 `--match on` 시뮬 (인원당 50매치 넘게, 시드 둘) 로, 새 규칙 테스트, 스냅샷 크기 (8명 20칸) 가 전보다 10% 넘게 안 커짐, hash·cshash 그대로, comichash 다시 고정하고 까닭을 README 에, `check.sh a`.

## Y2 · 카메라와 1인칭 — 클라 (L)
- 기댐: X3
- 파일: `godot/client/world/` 의 cam_rig·cam_math·spec_cam 과 world.gd·bodies.gd 의 카메라·비침 부분, `godot/client/shaders/` 와 `world/*.gdshader` (구멍은 여기 한 곳에서), 1인칭 팔·무기 (`chars/` 의 뷰모델), `fx/comic_text.gd`·`fx/effects.gd`·`fx/fx_config.gd` 의 1인칭 갈래, `ui/hud_extra.gd`·`ui/lobby.gd` 의 V 안내, `core/view.gd`, `godot/client/tests/`, `godot/client/tools/`
- 안 만짐: Y3 의 맵 뷰 (`roof_view`·`roof_city`·`subway_view`·`site_view`·`lobby_preview`). 거기 재질에 한 줄이 꼭 필요하면 패치로 남긴다
- 비치기: 카메라와 내 몸 사이 (카메라가 칸 속에 든 때도) 의 칸 — 쌓인 블록·떨어지는 블록·건축가 벽·난간·소품·맵 바깥 벽 — 을 셰이더에서 둥근 구멍으로 뚫는다. 가장자리는 인쇄 망점으로 옅어지고, 먹선도 같이. 내 발밑 바닥과 내가 딛고 선 칸은 안 뚫는다. 상대가 그 칸 뒤에 숨은 것까지 다 보이면 안 되니 구멍은 내 몸 둘레만. 3인칭 거리는 평소 5.1, 막혀도 3.5 아래로 잘 안 내려간다. 배경 (역 벽·건물) 밖으로 나가 까만 화면이 되지 않게. 구경 카메라도 같은 구멍을 쓴다.
- 후반: 남은 땅이 작아지면 (폭 8칸 아래부터) 내 카메라 5.1 → 4.2, 구경 4.7 → 3.8 로 천천히 다가가고, 우클릭 전체 보기는 처음 판 크기가 아니라 남은 땅 크기에 맞춘다. 판이 새로 시작하면 처음 거리로.
- 1인칭: 코앞의 상대가 맞아 하얗게 번쩍할 때 화면이 하얘지는 것을 막고 (면은 작게, 테두리는 남김), 타격 글자·먹선이 조준을 안 가리게, 네 캐릭터 × (서기·달리기·평타·F·R·맞음·붙들려 돎·시멘트·떨어짐) 에서 손과 무기가 화면을 다 덮거나 뚫고 나가지 않게, 붙들려 돌 때 어지럽지 않게 (화면은 덜 돎).
- 바꾸는 키: 첫 판에 한 번 'V: 1인칭 ↔ 3인칭' 말칸, 대기실 조작법에도. 고른 시점은 다음에 켤 때도 그대로 (이미 되면 확인만). 하늘 시점·튜토리얼은 그대로.
- 완료 기준: 등 뒤가 벽·블록·난간·역 벽·거푸집인 다섯 장면의 전·뒤 사진, 녹화들에서 3인칭 거리 5% 값 3.5 이상, 까만 프레임 0, 그리기 수 그대로, 프레임 스크립트 시간 5% 넘게 안 늘어남, 1인칭 사진 네 캐릭터 × 위 상황, 1인칭에서 하얀 화소가 화면의 25% 를 넘는 프레임 0, `check.sh a`.

## Y3 · 넓은 판의 화면과 부서지는 블록 — 클라 (M)
- 기댐: X4, 20칸 판을 실제로 띄우는 확인은 Y1
- 파일: `godot/client/world/` 의 roof_view·roof_city·roof_stage·roof_config·subway_view·subway_config·site_view·site_config·lobby_preview 와 떨어진 블록을 그리는 파일, `godot/client/fx/` 의 card_fx·effects 가운데 부서짐, `audio/` 의 소리 표, `tools/map_shot.gd`, `godot/client/tests/`, `docs/remake/playtest.md`·`README.md`
- 안 만짐: Y2 의 카메라·셰이더 파일. 금은 셰이더를 새로 만들기보다 덧그리는 메시나 있는 칸 속성으로
- 12~20칸 세 맵의 배경: 옥상 난간·이웃 건물·전선, 역 기둥·벽·굴, 공사장 비계·단이 새 크기에서 겹치거나 뜨거나 판을 안 가린다. 대기실·메뉴에서 판 크기를 미리 까는 곳이 있으면 같은 표로.
- 부서지는 블록: `pieceCrack` 이 오면 그 칸들에 먹선 금이 번지고 살짝 떨림, `pieceBreak` 면 판자 조각이 튀고 짧은 '빠직!' (작게, 자주 나니 화면 글자는 드물게). 소리는 있는 소리 재료로. 화질 낮음에서도 금은 보임.
- `playtest.md` 와 README 의 판 크기·바뀐 것, 대기실 설명 글.
- 완료 기준: 세 맵 × 12·16·20칸 사진 (3인칭·위에서), 8명 20칸 녹화의 그리기 수 99% 160 이하, 부서지는 블록 전·중·뒤 사진, `check.sh a`.

# 말투

## T1 — 화면 글 (말투·용어·칭호)

규칙은 `docs/remake/text.md`. 글 180줄은 첫 커밋에서 이미 바꿨고, 이 단위는 그 글이 화면에서 제대로 나오게 만드는 일이다. **이름 (기술·카드·모자·자세·타격 글자·카드 그림 속 소리) 은 재혁이 아직 안 정했으니 건드리지 않는다.**

파일: `godot/client/ui/{hud,hud_extra,round_page,cover_page,awards_calc,lobby,look_page,match_config,settings,results,practice,comic_ink}.gd`, `godot/client/web/shell.html`, 본문 글꼴 `assets/fonts/noto-sans-kr-body.woff2`, `docs/remake/text.md`, `docs/remake/playtest.md`, 글을 그대로 견주는 테스트 (클라 `tests/`, 서버 `tests/`).

1. **칭호가 거짓이 안 되게** — `awards_calc.gd match_lines` 가 첫 바퀴에서 이미 상을 받은 1등을 빼고 2등에게 칭호를 준다 ('난간 파괴왕' 이 2등에게 감). 상마다 모든 사람 가운데 최댓값을 먼저 구하고, 1등(동률이면 그중 아직 안 받은 사람)이 모두 이미 받았으면 첫 바퀴에서는 그 상을 건너뛴다. 줄이 모자라면 둘째 바퀴에서 진짜 1등에게만 준다. 1번짜리 상 ('미끄럼 주의' 등) 도 같은 규칙. 테스트로 고정: A(혼자 떨어짐 3, 난간 6)·B(난간 2) → B 에게 '난간 파괴왕' 이 가지 않는다.
2. **안 쓰게 된 것 정리** — `lobby.gd phase_status` 의 안 쓰는 인자, `hud.gd` 킬 말칸에서 안 쓰게 된 조사 계산. `round_page.gd` 의 '%s 승리!' 에서 남은 조사 코드.
3. **받는 화면 글꼴** — `web/shell.html` 안의 base64 글꼴 `TFLoad` 는 쓰는 글자만 있다. 파일 앞 주석의 방법으로 새 글자까지 넣어 다시 만든다. 실패 화면의 큰 글이 360×640 에서도 말칸 안에 든다. 헤드리스 크롬으로 360×640·844×390·960×540·1280×720 을 찍어 확인.
4. **본문 글꼴** — `node godot/client/tools/subset-body-font.mjs <noto-kr.ttf>` 뒤 `--import`.
5. **테스트** — 옛 글을 그대로 견주는 테스트를 새 글로. 그리고 새 테스트 하나: 화면 글이 든 표 (카드 설명·기술 설명·맵 한 줄·칭호·모자 얻는 법) 에 `docs/remake/text.md` 의 '안 쓸 말' (먼저 N승·구경·평타·쿨·판마다·~부터) 이나 음슴체 끝이 다시 안 들어오게 막는다.
6. **넘침** — 960×540 과 1280×720 에서 대기실 (방장·손님, 기술 설명 종이가 스크롤 없이 네 캐릭터 다), 꾸미기 쪽 (모자 얻는 법이 칸 안), 판 중 위 띠, 맵 한 줄 (가장 긴 것), 킬 말칸, 관전 띠, 카드 고르기 (설명 두 줄 이하·제목 두 가지), 우승 표지 (이름 8자 + 가장 긴 칭호 셋, 권수 딱지, 받은 것 도장), 설정 창. 넘치면 자리나 글자 크기를 먼저 고치고, 그래도 안 되면 글을 줄이되 뜻은 그대로 두고 assumptions 에 옛 글·새 글을 적는다. 대가 ('대신 …') 를 빼지 않는다.

완료 기준
- [ ] `check.sh a`: 서버·클라 테스트 실패는 Y3 이 넣을 `pieceCrack`·`pieceBreak` 때문에 원래 떨어지던 클라 2건 (`test_complete.gd`) 말고 0, hash·cshash·comichash 그대로, cards·predict 같음.
- [ ] 1 의 테스트가 옛 코드에서 떨어지고 새 코드에서 통과.
- [ ] 6 의 사진 (화면마다 960×540 과 1280×720) 이 `$OUT` 에 있고 글이 잘리거나 겹치지 않음.
- [ ] 받는 화면 네 크기 사진에서 모든 글자가 같은 글꼴, 말칸 밖으로 안 나감.
- [ ] `grep` 으로 화면 글에 '먼저 %d승'·'해먹'·'구경'·'이거!' 가 없음 (주석·옛 문서 빼고).

# 마지막 리뷰 고치기

`review-3.md` 의 16개를 고친다. 까닭과 재현은 거기 있다. 번호는 `review-3.md` 의 것. 심각도와 상관없이 다 고친다 (재혁: "전부 고치고 시험판"). 화면 글은 `text.md` 규칙.

## V1

화면. 파일: `chars/body.gd` · `chars/cast_config.gd` · `ui/awards_calc.gd` · `core/net_meter.gd` · `core/net.gd` · `core/store.gd` · `world/cam_rig.gd` · `world/world.gd` · `ui/practice.gd` · `ui/hud.gd` · `ui/hud_extra.gd` · `ui/match_config.gd` · `ui/cover_page.gd` · 이들의 테스트.

- 3: 방을 나가면 접속 계산기를 비움 (`leave_room()`), 방 밖에서 온 스냅샷은 안 셈.
- 4: 판이 아니면 카메라 구멍을 닫음 (`hole_off()`). 방을 나간 뒤와 판이 끝나 대기실로 간 뒤 둘 다.
- 1·13: 1인칭에서 메아리 그림자와 무적 반투명 몸도 가까우면 깎음. 메아리는 다른 몸보다 넓게 (0.9~1.6칸쯤). 메뉴 실루엣은 그대로.
- 2: 난간은 날아간 사람이 아니라 날린 사람 몫. 최근 1.5초 안에 남에게 날려진 사람이 부순 난간만 옮김. 혼자 부딪힌 것, 갈고리·벽으로 부순 것은 지금처럼. 서버 이벤트는 안 바꿈 (해시).
- 12: 느린 장면에서 카메라가 승자를 잡으면 승자 자리에 구멍.
- 8: 연습 창 '블록·용암 없음' → '떨어지는 블록 없음'.
- 11: 연습 창이 열려도 핑이 보임.
- 15: 맵 한 줄 종이와 F 칸이 안 닿음. 16: 표지에서 스프링 모자·풍선 카드가 안 잘림 (잘리면 고침).

완료 기준
- [ ] `check.sh a`: 실패 0, 해시 셋·cards·predict 같음.
- [ ] 2·3·4·1·13 은 테스트로 고정하고, 옛 코드에서 떨어지는 것을 확인.
- [ ] 1: `sub4.rec` 를 1인칭으로 다시 그려 68.4 · 68.6 · 69.7초의 까만 화소가 10% 아래. 13: 68.95 · 69.0 · 70.15초에 노란 막이 화면의 0.35 넘게 덮지 않음.
- [ ] 사진 (전·뒤 나란히): 1인칭 메아리, 승자 느린 장면, 나간 뒤 메뉴, 연습 창의 핑, 960×540 세 맵 한 줄, 표지 스프링 모자·풍선.

## V2

서버와 안내 글. 파일: `godot/server/tools/package.mjs` · `godot/server/src/Tetrafall.Server/{Program,Rooms}.cs` · `godot/client/web/shell.html` · `godot/client/ui/lobby.gd` (링크 복사만) · `docs/remake/{server,playtest}.md` · 이들의 테스트.

- 5: 브라우저로 오는 친구는 같은 와이파이라도 `start-online` 의 https 주소. `start-lan` 은 혼자 하거나 PC 판을 받은 친구용. ① 묶음 README.txt ② 서버 창의 '다른 PC에서: http://…' → PC 판으로 붙을 `ws://` 주소 ③ 받는 화면은 '보안 연결이 아님' 일 때 따로 말함 (https 주소로 열어야 한다, 방을 연 사람에게 start-online 주소를 받는다) ④ 대기실 '링크 복사' 는 https 가 아니면 이 PC 에서만 열린다고 알림 (친구는 start-online).
- 10: README.txt 에 V 키. 하는 김에 README.txt 의 게임 설명을 지금 말로 (라운드·N승 하면 우승·때리기).
- 6: 주소 하나가 열 수 있는 방은 모두 합쳐 6개, 그 가운데 연습·튜토리얼이 아닌 방은 지금처럼 3개. 전체 8개를 한 주소가 다 채우지는 못함. 연습이 거절될 때의 글은 따로.
- 7·14: `server.md` 의 게임 글과 열쇠 권한 (`:F`, 먼저 `/reset`). 윈도에서 확인 못 한 것은 못 했다고 적음.
- 9: `playtest.md` 의 숫자를 `godot/server/README.md` 의 넓은 판 표로. '옥상만 보면 갈고리가 조금 세다' 는 넓은 판에서 옥상만 다시 돌려 (봇 매치, 2·4·8명, 시드 1 · 777) 맞는 말로 바꾸거나 뺌.

완료 기준
- [ ] `check.sh a`: 실패 0, 해시 셋·cards·predict 같음, 묶음 테스트 통과.
- [ ] 6 은 테스트로 고정: 연습 6개까지 열리고 7번째는 거절, 방 3개 + 연습 3개까지, 다른 주소는 그대로 열림.
- [ ] 받는 화면을 헤드리스 크롬으로 `http://localhost` (켜짐) 와 `http://<이 기계 주소>` (새 글이 나옴) 에서 열어 봄. 글이 말칸 안 (360×640 · 960×540), 빠진 글자 없음.
- [ ] README.txt 를 만들어 읽어 봄: `start-lan` 줄과 `start-online` 줄이 서로 안 어긋남.
