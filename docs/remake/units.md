# 작업 단위와 순서

> 메인이 확인한 것 (판정의 추측보다 이쪽이 맞음): 시험판은 이 환경에서 직접 묶지 않는다. 작업 브랜치에 커밋 메시지 `[release <태그>]` 로 push 하면 `.github/workflows/release.yml` 이 win·linux 묶음을 만들어 사전 배포로 올린다. 내보내기 템플릿(1.28GB)도 이 환경에서 받아지고, `gh api` 는 동작한다.

경로 `$G`·`$D` 는 `design.md` 의 약어.

순서: S1·P1·U1·A1 → S2·B1·W1·N1 → F1·U2·V1 → Z1·Z2 → R1·R2 (리뷰 고침)

## S1 서버 토대: 매치 흐름·날아가기·입력 줄·연결점 (L)

comic 스위치와 연결점(Cx…)을 심고, 매치 진행(2~5명 5승·6명 이상 3승·보여주기·고르기·표지), 카드 표와 뽑기, 날아가기·멈칫·되감기 규칙, 입력 줄과 예측용 pr, 새 메시지·스냅샷, 봇 3명 자동 채우기, 매치 시뮬(--match on)을 만든다. comic 이 꺼지면 아무것도 안 바뀐다. 카드 효과와 옥상 규칙은 S2 몫(여기선 빈 연결점).

기다릴 단위: 없음

파일
- `godot/server/src/Tetrafall.Core/Game.cs`
- `godot/server/src/Tetrafall.Core/Game.Round.cs`
- `godot/server/src/Tetrafall.Core/Game.Combat.cs`
- `godot/server/src/Tetrafall.Core/Game.Physics.cs`
- `godot/server/src/Tetrafall.Core/Game.Input.cs`
- `godot/server/src/Tetrafall.Core/Game.Pieces.cs`
- `godot/server/src/Tetrafall.Core/Game.Placement.cs`
- `godot/server/src/Tetrafall.Core/Game.Grid.cs`
- `godot/server/src/Tetrafall.Core/Game.Snapshot.cs`
- `godot/server/src/Tetrafall.Core/Game.Players.cs`
- `godot/server/src/Tetrafall.Core/Game.Practice.cs`
- `godot/server/src/Tetrafall.Core/Game.CharNinja.cs`
- `godot/server/src/Tetrafall.Core/Game.CharTank.cs`
- `godot/server/src/Tetrafall.Core/Maps.cs`
- `godot/server/src/Tetrafall.Core/ConfigComic.cs (새)`
- `godot/server/src/Tetrafall.Core/Player.Comic.cs (새)`
- `godot/server/src/Tetrafall.Core/Cards.cs (새)`
- `godot/server/src/Tetrafall.Core/Game.Match.cs (새)`
- `godot/server/src/Tetrafall.Core/Game.Cmd.cs (새)`
- `godot/server/src/Tetrafall.Server/Rooms.cs`
- `godot/server/src/Tetrafall.Server/Program.cs`
- `godot/server/src/Tetrafall.Sim/Sim.cs`
- `godot/server/src/Tetrafall.Sim/Program.cs`
- `godot/server/src/Tetrafall.Sim/MatchSim.cs (새)`
- `godot/server/src/Tetrafall.Trace/Program.cs`
- `godot/server/tests/Tetrafall.Tests/ (새: ComicOffTests.cs · MatchTests.cs · ComicCombatTests.cs · CmdTests.cs)`
- `godot/client/core/cards.gd (만들어지는 파일)`
- `godot/client/tests/fixtures/predict.json (만들어지는 파일)`

완료 기준
- cd $SV && $D test → 기존 364개 + 새 테스트 전부 통과
- $D run -c Release --project src/Tetrafall.Trace -- hash → bf2e2951…, -- cshash → 817aede5… 그대로
- $D test --filter ComicOffTests: comic 끈 스냅샷에 comic·match·roof·pr·cards 키가 없음, seq 없는 입력은 예전과 같은 결과
- $D test --filter MatchTests: 2~5명은 5승·6명 이상은 3승에서 끝남 · 진 사람만 고름 · 12초 넘으면 무작위 · 무승부면 모두 고르고 승 없음 · 팀전 · 고르는 중 나감·끊김·난입 · 판 사이 캐릭터·봇 변경 거절 · 표지 중 시작 = 새 매치 · 잘못된 cardPick 이 방을 안 닫음 · 새 방 봇 3명이고 사람이 들어오면 2명
- $D test --filter ComicCombatTests: 닌자 공중 마무리 비행 거리가 피해 0·50·100·150%에서 2.0·4.7·7.8·10.7칸의 ±10%, 연타 중간 타는 예전과 같음, 탱크 돌진에 0.6 이 안 곱해짐, 되감기 150ms 상한·봇 제외
- $D test --filter CmdTests: 틱마다 하나, 옛·중복 번호 무시, 100개를 한꺼번에 보내도 걷는 거리가 정상과 같음, 대시 방향이 같은 메시지의 방향
- $D run -c Release --project src/Tetrafall.Sim -- --match on --rounds 50 --players 2,4 가 매치당 판 수·매치 길이·두 승 뒤진 사람 역전률을 표로 내고 시간 초과 0
- predict.json 에 걷기·점프·2단 점프·대시·벽·블록 위·넉백 중 조작·점프 배율·중력 배율 9가지가 틱마다 들어 있음

## P1 화풍: 망점 재질·먹선·하늘·후처리·블록·착지 신호 (L)

toon_common 의 빛 함수를 인쇄 식으로 바꾸고 px 먹선, 망점 하늘, 색 어긋남 후처리, 원색 상자 블록, 차오르는 착지 신호를 만든다. 판 빛·안개는 끈다. 점 붙이기 두 방식을 재 보고 고른다. 사본 실험 /tmp/claude-0/s/755172663517/scratchpad/design-look/client 의 바뀐 줄에서 시작한다.

기다릴 단위: 없음

파일
- `godot/client/shaders/ (toon_common.gdshaderinc · outline · sky · floor · terrain · piece_common.gdshaderinc · basic_common.gdshaderinc · hazard.gdshaderinc · g3.gd · g3_config.gd · game_light.gd · print_post.gdshader 새)`
- `godot/client/core/print_config.gd (새)`
- `godot/client/world/world.gd`
- `godot/client/world/print_post.gd (새)`
- `godot/client/world/bblock.gdshader`
- `godot/client/world/pieces_view.gd`
- `godot/client/world/grid_view.gd`
- `godot/client/world/landing_rim.gd`
- `godot/client/project.godot`
- `godot/client/tools/print_shot.gd (새)`
- `godot/client/tests/run_tests.gd`
- `godot/client/tests/ (test_shaders.gd · test_outline.gd · test_block_style.gd · test_shadow.gd · test_perf.gd · test_w45.gd · test_bblocks.gd · comic/test_print.gd 새)`

완료 기준
- xvfb-run -a $G --path $CL --rendering-driver opengl3 -s tools/shader_check.gd → 오류 0
- tools/print_shot.gd 가 가짜 스냅샷으로 fight2·fight8 장면을 1280×720·1920×1080 PNG 로 저장하고 그리기 수·삼각형 수를 한 줄로 찍음, 종료 코드 0
- fight2.png 를 docs/remake/look-fight.jpg 와 montage 로 나란히 붙인 사진: 그늘이 전부 망점, 블록 안쪽 판·먹선·원색이 같은 말투, 보라 네온·빛 무리 0
- 카메라를 0.5도씩 돌리고 0.15칸씩 옮긴 연속 사진 8장에서 바닥 점의 어긋남이 장당 1.5px 이하(테스트가 점 자리를 계산해 고정). 두 방식의 비교 사진과 고른 까닭을 보고
- 착지 2000·1000·300ms 사진에서 채움이 30·60·95% (±10%p), 블록 10칸과 150칸의 그리기 수가 같음
- 22칸 떨어진 몸 사진에서 점 대신 평평한 색
- 같은 장면 소프트웨어 렌더 프레임이 바꾸기 전의 120% 이하(5번 중앙값)
- $G --headless --path $CL -s res://tests/run_tests.gd 실패 0. 값을 바꾼 옛 테스트는 이름과 까닭을 보고

## U1 말칸 UI 키트와 메뉴·대기실·설정 (L)

종이 말칸 StyleBox 를 만들고 ui_style 의 공용 함수가 그것을 내주게 해 모든 창을 한 번에 바꾼다. 타이틀을 없애고 바로 메뉴, 대기실에서 모드·맵·체크 4개를 없애고 캐릭터 4칸으로, 설정·연습·플레이어 관리 창과 화면 전환(만화 칸 가르기)도 맞춘다. 방 만들 때 자동으로 옵션을 켜던 길과 튜토리얼 묻기·버튼을 없앤다.

기다릴 단위: 없음

파일
- `godot/client/ui/paper_box.gd (새)`
- `godot/client/ui/paper_kit.gd (새)`
- `godot/client/ui/paper_config.gd (새)`
- `godot/client/ui/paper_sky.gdshader (새)`
- `godot/client/ui/ (ui_style.gd · ui.gd · ui_calc.gd · menu.gd · lobby.gd · host_players.gd · settings.gd · practice.gd · tutorial_ui.gd · char_stage.gd · wipe.gd · baked_panel.gd)`
- `godot/client/title/title.gd`
- `godot/client/main.gd`
- `godot/client/core/autopilot.gd`
- `godot/client/core/ui_check.gd`
- `godot/client/assets/fonts/ (글자가 빠지면 다시 만듦)`
- `godot/client/tools/paper_sheet.gd (새)`
- `godot/client/tests/ (test_ui.gd · test_ui_nodes.gd · test_ui_js.gd · test_ui_bake.gd · test_ui_scale.gd · test_title.gd · test_tutorial_ui.gd · test_complete.gd)`

완료 기준
- tools/paper_sheet.gd 가 부품 견본(버튼 5종·말칸 3크기·도장·입력 칸)을 한 장으로 저장
- 서버를 켜고 -- --auto host --bots 3 --shot menu.png --shot-at menu 사진을 docs/remake/look-menu.jpg 와 montage 로 나란히: 로고·버튼 모양·색·기울기가 같은 말투 (3D 배경은 W1 뒤)
- --shot-at lobby·settings 사진에 체크박스 0, 모드·맵 고르기 0, 건축가·갈고리는 '준비 중'이고 눌러도 setChar 를 안 보냄(테스트)
- 켠 뒤 메뉴가 눌리기까지 키 입력 0번, 방 만들기까지 클릭 1번
- 방을 만들어도 roundEvents·fieldItems 를 안 보냄(테스트)
- 960×540·1280×720·1920×1080 에서 글자가 말칸 밖으로 안 나가고 시작 버튼이 스크롤 없이 보임(테스트)
- grep 테스트: ui/ 에서 새로 만드는 판에 반투명·글자 빛·skew 호출 0 (남겨 둔 hud 파일은 U2 가 처리, 예외 목록을 테스트에 적음)
- run_tests.gd 전체 실패 0

## A1 소리: 두꺼운 타격음·비명·새 이벤트 소리 (M)

레포의 CC0 타격음을 세 겹으로 겹쳐 새 타격음을 만들고, OpenGameArt 의 CC0 사람 비명을 골라 넣는다. 난간·붕괴·볼링·카드·도장 소리와 녹음 끼우는 폴더를 만든다. 신스 앰비언트를 끄고 옥상 곡은 지금 있는 밝은 곡으로 임시 연결한다.

기다릴 단위: 없음

파일
- `godot/client/audio/audio.gd`
- `godot/client/audio/sfx.gd`
- `godot/client/audio/sound_math.gd`
- `godot/client/audio/music.gd`
- `godot/client/audio/voice.gd (새)`
- `godot/client/audio/comic/ (새: 소리 파일 + comic.json 표)`
- `godot/client/tools/prep-comic-sfx.mjs (새)`
- `godot/client/assets/CREDITS.md`
- `godot/client/tests/test_audio.gd`

완료 기준
- TF_TESTS=audio 로 run_tests.gd 통과: interfaces 4절 이벤트와 sound_cue 이름마다 소리가 있음, 표의 파일이 다 있음, 파일마다 출처 주소와 CC0 표시
- node tools/prep-comic-sfx.mjs --report: 200Hz 아래 에너지가 약→중→강으로 커지고 강타가 약타보다 6dB 이상 큼, 최고값 −1dB 이하
- 비명 6개 이상, 같은 비명이 잇달아 안 나옴, 동시에 3개까지, 멈칫이 끝난 뒤 시작(테스트)
- user://voice/hit/ 에 wav 를 넣으면 그 소리가 먼저 쓰임(테스트)
- 새 소리 합계 2.5MB 이하
- 들어 볼 묶음을 한 파일(mp3)로 만들어 경로를 보고

## S2 서버 규칙: 옥상·카드 12장·봇·밸런스 (L)

연결점을 채운다. 난간(금·부서짐)·소품·볼링·붕괴, 카드 12장 효과와 상한, 봇이 구멍·경고 줄·카드를 알고 움직이게 한다. S1 의 매치 시뮬로 수치를 맞추고 comic 판 해시 기준선을 새로 만든다.

기다릴 단위: S1

파일
- `godot/server/src/Tetrafall.Core/Game.CxWire.cs (새)`
- `godot/server/src/Tetrafall.Core/Game.Roof.cs (새)`
- `godot/server/src/Tetrafall.Core/ConfigRoof.cs (새)`
- `godot/server/src/Tetrafall.Core/Game.CardFx.cs (새)`
- `godot/server/src/Tetrafall.Core/Cards.cs`
- `godot/server/src/Tetrafall.Core/ConfigComic.cs (숫자만)`
- `godot/server/src/Tetrafall.Core/Bot.cs`
- `godot/server/src/Tetrafall.Core/Bot.Comic.cs (새)`
- `godot/server/src/Tetrafall.Trace/Scenarios.cs`
- `godot/server/src/Tetrafall.Trace/Program.cs`
- `godot/server/tests/Tetrafall.Tests/ (새: RoofTests.cs · CardTests.cs · BotComicTests.cs · fixtures/comic-hash.json)`
- `godot/server/README.md`
- `godot/client/core/cards.gd (다시 만듦)`

완료 기준
- $D test 전체 통과, -- hash·-- cshash 값 그대로
- $D test --filter RoofTests: 크기 7가지에서 시작 자리·소품·구멍 폭이 규칙대로, 속도 2.9 는 그대로·4.0 은 금·금 간 칸은 4.0 에 부서짐·5.1 은 바로 부서지고 70% 남음, 걷기·대시로 안 부서짐, 무너진 줄에 블록이 안 생김, 볼링 킬이 처음 때린 사람 것
- $D test --filter CardTests: 카드마다 '있으면 달라짐·없으면 그대로'와 2단 값, 횟수 제한, 6번째 종류를 안 줌, 메아리·볼링·바꿔치기가 끝없이 이어지지 않음, 무작위 카드 조합 1000판(2·4·8명)에서 예외·NaN 0
- $D test --filter BotComicTests 를 5번 연속 통과: 봇 4명 매치 20번이 표지까지 감, 거꾸로 주먹 봇이 카드 없는 봇보다 많이 이김
- Sim --match on --rounds 200 --players 2,4,8: 판 길이 중앙값 2인 22~38초 · 4인 35~55초 · 8인 45~70초, 낙사 75% 이상, 4인 판당 난간 파손 1.0회 이상, 시간 초과 0
- 같은 시뮬에서 닌자·탱크 승률이 인원마다 기대의 0.8~1.25배, 카드별 다음 판 승률 0.8~1.5배, 2인에서 두 승 뒤진 사람 역전 22~40%
- -- comichash 가 두 번 돌려 같은 값이고 comic-hash.json 으로 고정

## B1 닌자·탱크 새 몸·동작·표정·카드 소품 (L)

기준 그림의 두 캐릭터를 코드 몸 표로 만들어 지금 자세·래그돌·묶기에 끼운다. 공격·F·R·도발·승리 동작, 표정 6개, 우스운 날아가기와 착지, 카드 12장의 몸 변화(1·2단)를 만든다. 외부 모델과 구운 몸은 끈다. 건축가·갈고리는 먹 실루엣용 옛 몸으로만 쓴다.

기다릴 단위: P1

파일
- `godot/client/chars/cast.gd (새)`
- `godot/client/chars/cast_config.gd (새)`
- `godot/client/chars/cast_moves.gd (새)`
- `godot/client/chars/launch_pose.gd (새)`
- `godot/client/chars/face.gd (새)`
- `godot/client/chars/card_props.gd (새)`
- `godot/client/chars/body.gd`
- `godot/client/chars/chars_config.gd`
- `godot/client/chars/figure_motion.gd`
- `godot/client/chars/figure_pose.gd`
- `godot/client/chars/ragdoll.gd`
- `godot/client/chars/viewmodel.gd`
- `godot/client/shaders/batch.gd`
- `godot/client/world/bodies.gd`
- `godot/client/tools/cast_sheet.gd (새)`
- `godot/client/tests/comic/ (test_cast.gd · test_cast_motion.gd 새)`
- `godot/client/tests/ (test_chars.gd · test_batch.gd · test_relod.gd 고칠 것만)`

완료 기준
- tools/cast_sheet.gd --what turn: 닌자·탱크 앞·옆·뒤 사진을 docs/remake/look-menu.jpg 와 montage 로 나란히 — 복면·묶은 소매·츄리닝 줄·삼선 슬리퍼 / 양동이·쓰레기통·뚜껑 방패·노란 장화가 다 읽힘
- --what silhouette: 먹 실루엣만으로 둘이 구별됨
- --what moves: 공격마다 준비·타격·후딜 3장, 타격 장면의 주먹이나 발이 몸 윤곽 밖으로 나옴
- --what fly: 피해 20·70·120%의 날아가기와 착지·납작 사진이 서로 다름. look-fight.jpg 의 탱크와 나란히 붙인 사진 1장
- --what cards: 닌자·탱크 × 12장 × 1·2단 표와 5장을 다 단 몸
- 테스트: 관절 refs 전부 있음, 삼각형 2500 이하(카드 5장이면 5000 이하), 몸 하나 메시 1개(카드 포함 3개 이하), 타격 자세가 서버 windup 과 1프레임 안에서 맞고 83ms 유지, 600프레임 동안 NaN 0, 래그돌이 5초 안에 일어남
- 1인칭 사진에서 팔이 화면의 35% 이하
- run_tests.gd 전체 실패 0

## W1 옥상 모습과 메뉴·대기실 3D 무대 (L)

스냅샷 roof 로 타일 바닥·벽돌 난간·철망·금·부서진 조각·소품·무너지는 줄을 그리고, 도시·크레인 배경을 메시 하나로 만든다. 같은 부품으로 메뉴와 대기실 뒤 3D 무대를 만든다. 발밑 고리·떠 있는 섬·어두운 대기실을 끄고 이름표를 말칸 모양으로 바꾼다.

기다릴 단위: P1

파일
- `godot/client/world/roof_view.gd (새)`
- `godot/client/world/roof_city.gd (새)`
- `godot/client/world/roof_stage.gd (새)`
- `godot/client/world/world.gd`
- `godot/client/world/world_config.gd`
- `godot/client/world/scenery.gd`
- `godot/client/world/foot_rings.gd`
- `godot/client/world/labels.gd`
- `godot/client/world/lobby_dark.gd`
- `godot/client/world/lobby_preview.gd`
- `godot/client/world/hazard_view.gd`
- `godot/client/tools/roof_shot.gd (새)`
- `godot/client/tests/comic/test_roof.gd (새)`
- `godot/client/tests/test_world.gd`

완료 기준
- tools/roof_shot.gd 가 interfaces 3절 모양의 가짜 스냅샷으로 크기 10·14·19 를 위·눈높이에서 찍음: 멀쩡·금·구멍이 구별되고 철망 너머가 비침
- 무너지기 3초 전·무너지는 중·무너진 뒤 사진 3장: 어느 줄이 떨어질지 한눈에 보임
- 메뉴 무대 사진을 docs/remake/look-menu.jpg 와, 판 사진을 look-fight.jpg 와 montage 로 나란히(몸은 합친 뒤 Z1 에서 다시)
- 테스트: rails 글자열의 칸 순서·props 자리·edge 뒤 사라진 타일 수가 약속과 같음
- 도시 + 크레인 그리기 4번 이하, 사람을 뺀 판 전체 60번 이하
- 옛 맵 id 로도 오류 없이 켜짐, run_tests.gd 전체 실패 0

## N1 내 조작 즉시 반응과 3인칭 카메라 (L)

서버 이동 규칙을 GDScript 로 옮겨 내 몸을 먼저 움직이고 pr 로 고친다. 입력을 번호·행동 묶음으로 보낸다. 3인칭을 기본으로 하고 거리·시야·가림을 다시 잡고, 매치 단계에 맞춰 판 끝 카메라를 움직인다. 지연을 흉내 내 재는 도구를 만든다.

기다릴 단위: S1, P1

파일
- `godot/client/core/sim_move.gd (새)`
- `godot/client/core/predict.gd (새)`
- `godot/client/core/store.gd`
- `godot/client/core/player_input.gd`
- `godot/client/core/view.gd`
- `godot/client/world/cam_rig.gd`
- `godot/client/world/cam_math.gd`
- `godot/client/world/spec_cam.gd`
- `godot/client/world/victory.gd`
- `godot/client/tools/feel_probe.gd (새)`
- `godot/server/tools/lag-proxy.mjs (새)`
- `godot/client/tests/comic/ (test_predict.gd · test_cam.gd 새)`
- `godot/client/tests/ (test_core.gd · test_feel.gd)`

완료 기준
- TF_TESTS=predict: predict.json 9가지를 다시 돌려 틱마다 위치 차이 0.005칸 이하
- lag-proxy.mjs 로 왕복 120ms·흔들림 20ms 를 걸고 feel_probe.gd 실행: 앞 키·점프·대시 뒤 화면 위치가 1프레임 안에 움직임, 넉백 없이 30초 뛰어다닐 때 고침 크기 95%가 0.1칸 이하·바로 맞춤 0번
- 맞은 뒤 0.1초 안에 서버 자리로 붙고, 부활·순간 베기 때 옛 자리로 되돌아가 보이지 않음(테스트)
- 왕복 0·40·120ms 에서 누름→소리·자세·맞음 도착 시각을 표 한 장으로 냄
- user:// 설정에 third=false 가 있어도 처음 한 번 3인칭, 그 뒤 고른 값 유지(테스트)
- 테스트: 난간·계단실·쌓인 블록 옆 200자리에서 카메라가 단단한 칸 안에 안 들어감, 1프레임에 0.6칸 넘게 안 튐. 평지에서 내 키가 화면의 24~30%
- 판 화면 사진을 look-fight.jpg 와 montage 로 나란히(구도·사람 크기 비교)
- --no-predict 면 옛 동작, run_tests.gd 전체 실패 0

## F1 타격 연출·만화 글자·KO·카드 효과 (M)

타격 시간표대로 별 자국·글자·집중선·색 어긋남·카메라 흔들림·난간 파괴·붕괴 먼지·낙사 별을 만들고, 가산 빛·연기 입자를 먹과 망점 모양으로 바꾼다. 화면 전체 멈춤은 마지막 KO 만 남긴다.

기다릴 단위: P1, S2, B1, N1

파일
- `godot/client/fx/ (fx.gd · effects.gd · ko.gd · fx_config.gd · event_fx.gd · comic_text.gd 새 · comic.gdshader 새 · card_fx.gd 새)`
- `godot/client/world/body_fx.gd`
- `godot/client/world/marks.gd`
- `godot/client/world/light_fx.gd`
- `godot/client/world/shots.gd`
- `godot/client/shaders/ (fx_glow.gdshader · fx_smoke.gdshader)`
- `godot/client/tools/comic_atlas.gd (새)`
- `godot/client/tools/fx_sheet.gd`
- `godot/client/assets/fx/comic.png (새)`
- `godot/client/tests/test_fx.gd`
- `godot/client/tests/comic/test_fx_comic.gd (새)`
- `godot/client/chars/body.gd` · `godot/client/world/bodies.gd` (누른 프레임에 내 몸 준비 자세를 시작하는 길만)

완료 기준
- tools/fx_sheet.gd: 잔타·날리기·치명·난간 파괴·낙사·깔림 6장, 날리기의 0·50·150·250·400ms 연속 사진
- 날리기 사진을 docs/remake/look-fight.jpg 와 montage 로 나란히: 별판·'퍽!'·집중선이 같은 말투
- 공격 키를 누른 프레임에 내 몸이 준비 자세를 시작하고 (서버 attack 이벤트를 안 기다림), 뒤늦게 온 attack 이벤트가 동작을 처음부터 다시 틀지 않음. 서버가 거절한 공격은 200ms 안에 풀림 (테스트)
- 테스트: 잔타엔 글자 없음, 글자 동시 3개 이하, View.time_scale 은 마지막 KO 말고 늘 1, 남의 타격에 내 카메라가 안 움직임, 남끼리의 타격은 50ms 늦게
- 8명 난투 사진에서 사람 8명이 다 보임
- 아무도 안 때리는 판 화면에 가산 혼합 재질 0개(테스트가 보이는 노드를 훑음)
- 움직임 줄이기면 흔들림 0·집중선 없음, run_tests.gd 전체 실패 0

## U2 판 HUD·카드 고르기·우승 표지·연습 카드 표 (L)

판 HUD 를 기준 그림의 칸으로 바꾸고, 판 끝 도장 → 카드 고르기 → 공개 → 다음 판 → 우승 표지로 이어지는 화면을 만든다. 카드 그림은 그 카드를 단 내 몸 초상. 연습 창에 카드 12장 표를 넣는다. 자동 조종이 새 화면을 찍게 한다.

기다릴 단위: S1, S2, U1, B1, N1

파일
- `godot/client/ui/cards_ui.gd (새)`
- `godot/client/ui/round_page.gd (새)`
- `godot/client/ui/cover_page.gd (새)`
- `godot/client/ui/ (ui.gd · ui_calc.gd · hud.gd · hud_extra.gd · results.gd · practice.gd · portrait.gd · portrait_config.gd · awards_calc.gd · screen_edge.gd · bolt_alert.gd · bomb_alert.gd)`
- `godot/client/core/autopilot.gd`
- `godot/client/assets/fonts/ (글자가 빠지면 다시 만듦)`
- `godot/client/tests/comic/ (test_hud.gd · test_cards_ui.gd 새)`
- `godot/client/tests/ (test_ui.gd · test_ui_nodes.gd)`

완료 기준
- -- --auto host --bots 1·3·7 --shot-at game 사진 3장을 docs/remake/look-fight.jpg 와 montage 로 나란히: 아래 칸·점수 칸·F·R 모양이 같은 말투, 8명이 한 줄
- --shot-at card(진 사람 화면·이긴 사람 화면)·between·cover 사진
- 테스트: 1·2·3 키와 마우스가 같은 cardPick 을 한 번만 보냄, 남은 시간이 서버 값과 0.1초 안, 서버가 대신 고르면 그 카드로 바뀜, 12장 그림이 다 있음
- 카드 고르는 동안 마우스가 풀리고 다음 카운트다운에 다시 잡힘(PC). 웹에서 다시 안 잡히면 '클릭하면 계속' 말칸이 뜨고 키보드는 바로 됨
- 대시 쿨 표시가 방귀 카드에서도 정확히 0 에 끝남(dashMax)
- 연습 방 표에서 왕주먹을 누르면 다음 스냅샷에서 손이 커짐(자동 조종 --cards 로 사진)
- 봇 3명 매치에서 판 끝 → 다음 카운트다운이 사람이 바로 고르면 7초 이하
- 960×540 에서 글자 안 잘림, run_tests.gd 전체 실패 0

## V1 판 화면 읽힘: 역광 그늘·도시·3인칭 가림 (M)

둘째 묶음을 합쳐 실제 서버에서 찍어 보니, 해를 마주 보는 쪽에서는 도시·소품·블록의 보이는 면이 전부 그늘이라 화면의 절반이 어두운 보라 망점이 되고 사람이 그 안에 묻힌다. 기준 그림 look-fight.jpg 는 도시가 거의 평평한 보라라서 사람과 블록만 눈에 띈다. 어느 쪽을 보든 기준 그림처럼 읽히게 한다.

기다릴 단위: P1, B1, W1, N1

파일
- `godot/client/core/print_config.gd`
- `godot/client/shaders/` (toon_common.gdshaderinc · print_dots.gdshaderinc · piece_common.gdshaderinc · floor.gdshader · terrain.gdshader · basic_common.gdshaderinc)
- `godot/client/world/roof_city.gd`
- `godot/client/world/roof_view.gd`
- `godot/client/world/world.gd`
- `godot/client/world/world_config.gd`
- `godot/client/world/cam_math.gd`
- `godot/client/world/cam_rig.gd`
- `godot/client/tools/read_shot.gd (새)`
- `godot/client/tests/comic/test_read.gd (새)`

완료 기준
- tools/read_shot.gd 가 같은 장면(4명·8명)을 네 방향(해를 등짐·해를 마주 봄·왼쪽·오른쪽) × 실제 3인칭 카메라로 찍어 한 장으로 붙임. 고치기 전·뒤 두 장
- 네 방향 모두 도시는 점이 거의 없는 평평한 2단 색(그늘 면도 한 톤만 어둡게)이고, 사람·블록·난간이 도시보다 또렷함
- 테스트: 사진에서 사람 둘레와 배경의 밝기(휘도) 차가 네 방향 모두 기준값 이상, 도시 자리의 점 대비가 판 안 물건의 절반 이하
- 역광에서 사람 몸의 가장 어두운 큰 면도 플레이어 색을 알아볼 수 있음 (8색 사진)
- 3인칭에서 내 몸이 바로 앞 1.5칸의 상대를 절반 넘게 가리지 않음 (테스트: 화면 사각형 겹침), 내 키는 화면의 22~30%, 난간·소품 옆 200자리 시험 그대로 통과
- 소프트웨어 렌더 프레임이 바꾸기 전의 110% 이하, run_tests.gd 전체 실패 0

## Z2 합친 화면 다듬기 (S)

셋째 묶음을 합쳐 실제 서버에서 찍어 보고 눈에 걸린 것을 고친다. 새 기능은 넣지 않는다.

기다릴 단위: F1, U2, V1

파일
- `godot/client/world/cam_rig.gd` · `cam_math.gd` · `victory.gd` · `spec_cam.gd`
- `godot/client/chars/viewmodel.gd` · `body.gd` (남끼리 맞은 반응을 50ms 늦추는 길만) · `card_props.gd` (풍선만)
- `godot/client/ui/match_config.gd` · `cards_ui.gd` · `comic_ink.gd` · `hud.gd`
- `godot/client/fx/card_fx.gd` · `fx_config.gd`
- `godot/client/tests/comic/`

완료 기준
- 압사로 끝난 판에서도 승자 클로즈업에 승자가 보임. 카메라가 몸·블록·소품 속에 들어가지 않음 (테스트: 블록에 둘러싸인 승자 200자리, 칸 속 0)
- 1인칭에서 맞거나 경직이어도 팔이 화면의 35% 이하 (테스트 또는 도구로 잼)
- 등 뒤가 난간·벽일 때도 내 몸의 허리 위가 아래 사람 칸에 안 가려짐 (2명·4명·8명, 1280×720·960×540)
- 카드 그림 속 소리 글자가 한눈에 읽힘 (두꺼운 먹 테 바깥, 글자 속은 한 색). 12장 사진
- 풍선 1·2·3개: 실제 서버 판에서 맞은 사람이 둥실 뜨고 버둥거리다, 지붕 밖 아래로 내려가면 펑 터져 뚝 떨어지는 연속 사진. 풍선이 몸과 이름표를 안 가림
- 남끼리 맞은 몸의 반응도 그림과 같이 50ms 늦게 (테스트)
- run_tests.gd 전체 실패 0

## Z1 합치기·성능·시험판 (M)

전부 합쳐 매치를 끝까지 돌리고, 어긋난 곳을 고치고, 옛 모델을 내보내기에서 빼고, 버린 기능의 테스트를 까닭과 함께 정리한다. 웹·윈도우 시험판과 재혁이 볼 순서를 만든다.

기다릴 단위: S2, B1, W1, N1, A1, F1, U2

파일
- `godot/client/export_presets.cfg`
- `godot/client/README.md`
- `godot/client/tests/ (버린 기능의 테스트)`
- `godot/client/tests/fixtures/predict.json (다시 뽑음)`
- `godot/server/README.md`
- `godot/server/tools/package.mjs`
- `docs/godot-play.md`
- `docs/remake/README.md (답 받은 결정만)`
- `CLAUDE.md`
- `합치다 드러난 잔고장은 해당 파일을 고치되 목록으로 보고 (Z2 파일 목록에 있는 것은 고치지 말고 패치로)`

완료 기준
- $D test 전체·run_tests.gd 전체 실패 0, -- hash bf2e2951… · -- cshash 817aede5… 그대로, -- comichash 고정값과 같음. 바뀌었으면 까닭을 README 에 적음
- -- --auto host --bots 3 과 --bots 7 이 5승 매치를 표지까지 사람 손 없이 끝냄, 스크립트 오류 0
- 전후 비교 사진 6장(메뉴·대기실·판 2명·판 8명·카드·표지)을 기준 그림과 나란히
- 8명 판 --perf-log: 그리기 160번 이하, 삼각형 12만 이하 (목표값, 이 환경은 GPU 없음)
- 웹 내보내기를 web_shot.cjs 로 열어 메뉴·판 사진, 셰이더 오류 0, 묶음 크기가 지금보다 작음(전후 숫자)
- node godot/server/tools/package.mjs 로 윈도우 zip 이 만들어지고, 압축을 푼 서버로 접속해 한 판이 돎
- 재혁에게 줄 글: 매치 한 번 → 연습에서 카드 12장 → F3 숫자 복사, 물어볼 것 3개(움직임·맞는 느낌·카드)

## R1 리뷰 고침: 서버 (M)

`review-1.md` 의 R1 항목 (2 · 3 · 4 · 15 · 16 · 19 · 20 · 21 · 23) 을 고친다. 전부 `comic` 일 때만 바뀐다.

파일
- `godot/server/src/` 의 만화 판 코드 (`Game.Match.cs` · `Game.Players.cs` · `Game.CardFx.cs` · `Game.Roof.cs` · `Game.Pieces.cs` · `Game.CxWire.cs` · `Player.Comic.cs` · `Bot.Comic.cs` · `Cards.cs` · `ConfigComic.cs` · `ConfigRoof.cs`), `Tetrafall.Server/Program.cs` · `Rooms.cs`, `Tetrafall.Sim/MatchSim.cs`
- `godot/server/tests/`, `godot/server/README.md`, `godot/server/tools/package.test.mjs`
- `godot/client/core/cards.gd` (도구로 만듦), `godot/client/world/roof_view.gd` (3×3 까지 무너지는 그림만), `docs/remake/design.md` · `interfaces.md` 의 해당 줄

정한 것
- 2번: 자동 봇을 뺄 때 많은 팀의 봇부터. 팀전을 켤 때와 자동 봇을 맞춘 뒤 두 팀 차이가 2 이상이면 봇부터 (없으면 가장 늦게 온 사람) 옮겨 맞춤. 사람이 직접 고른 팀은 판 시작 때까지 다시 안 섞음
- 3번: 조건을 "맞은 지 2초 안" **또는** "마지막으로 맞은 뒤 발이 땅에 안 닿음" 으로. 1단·2단 횟수는 그대로. 세져서 기준을 넘으면 횟수·범위가 아니라 바뀐 뒤의 이득 (자리·속도·피해) 을 줄여 맞춤. 카드 글은 그대로 두되 어긋나면 고침
- 4번: 이름은 매치 중에도 받음. 캐릭터·색은 매치 중에 들어와 아직 한 판도 안 뛴 사람만 (첫 판이 시작되면 잠김). 색 겹침 검사 그대로
- 19번: 때린 사람도 지붕 밖에서 떨어지는 중이면 안 바꾸고 횟수도 안 씀 (오리 튜브 차례가 됨)
- 20번: 5×5 에서 멈춘 뒤에도 25초마다 한 줄 더, 3×3 까지. 그래도 안 끝나는 판이 있으면 뒤에 넉백을 천천히 키움. 봇도 3×3 을 피할 줄 알아야 함
- 21번: 방장은 매치 중 아무 단계에서나 **사람** 을 내보낼 수 있음 (나간 것과 같은 처리). 봇 내보내기·추가는 지금처럼 매치 밖에서만
- 23번: 만화 판이면 밸런스 표 줄을 안 찍거나 '예전 판·튜토리얼 방만' 이라고 찍음. README 도
- 덤: `package.test.mjs` 의 report.sh 시험 둘이 시험용 PATH 에 `rm` 이 없어 실패함 (시작 전부터). 까닭을 보고 고침

완료 기준
- 항목마다 고치기 전에는 실패하고 지금은 통과하는 테스트 (테스트 이름에 번호가 아니라 무엇을 지키는지)
- `$D test` 실패 0. `hash` bf2e2951… · `cshash` 817aede5… 그대로. `comichash` 는 바뀌면 `--write` 로 다시 고정하고 README 에 까닭. `cards --check` · `predict --check` 같음
- 180매치 × 시드 1·777 (2·4·8명): 카드 든 판·다음 판 승률 배수 0.8~1.5 (두 시드 평균), 낙사 70% 이상, 시간 초과 0. 고치기 전 값과 나란히 표
- 봇 매치 400개: 가장 긴 판 150초 이하
- `node --test godot/server/tools/package.test.mjs` 실패 0
- 실제 서버 + 화면으로 3×3 까지 무너진 사진 1장: 지붕 그림이 판정과 맞음

## R2 리뷰 고침: 화면·문서 (M)

`review-1.md` 의 R2 항목 (1 · 5 · 6 · 7 · 8 · 9 · 10 · 11 · 12 · 13 · 14 · 17 · 18 · 22 · 24) 과 4번의 화면 쪽, 21번의 화면 쪽을 고친다.

파일
- `godot/client/` 전부. 단 `core/cards.gd` · `world/roof_view.gd` 는 R1
- `docs/remake/playtest.md` · `docs/godot-play.md` · `godot/server/tools/package.mjs` 의 README 글

정한 것
- 1번: 이긴 팀 이름 + 팀 색 + 승 도장, 진 팀 제목은 '졌다! 하나 골라'. 진짜 무승부만 '비겼다!'
- 4번: 이름 칸이 서버의 빈 이름 때문에 기억해 둔 이름을 지우지 않게. 서버 (R1) 는 매치 중에 들어온 사람의 첫 setName·setChar·setColor 를 받게 바뀜
- 7번: 판이 숨어 있어도 데우기가 돌게. 만화 판이 실제로 쓰는 재질 (타격 별판·난간 파편·착지 신호·유령·사람·종이색 테·카드 소품) 이 목록에 다 들어감. 안 쓰는 옛 것은 만화 판에서 안 데움. 대기실에서 눈에 띄게 끊기지 않게 지금 스케줄러의 프레임 예산을 지킴
- 9번: 표지에서 '대기실로' 간 뒤 서버가 아직 표지면 캐릭터·색·봇·팀 단추를 잠근 모양으로 두고 '곧 바꿀 수 있음 N' 을 보임. '한 번 더!' 는 그대로
- 13번: 만화 판에서 안 쓰는 키 12개는 설정에서 숨기고 겹침 경고에서도 뺌. 저장된 값은 안 지움. 예전 판 방이면 다 보임
- 21번: 방장이 판 중에 여는 설정 창 '방' 자리에 사람마다 '내보내기' (한 번 더 눌러 확인). 봇은 안 보임. 메시지는 대기실과 같은 `{type:"kick", target}`
- 22번: 풍선은 처음 달 때 세 개를 만들어 두고 보이기만 바꿈. 횟수가 줄 때도 바뀐 것만. 타격 프레임에 새 메시·재질 0
- 24번: 옥상 무대를 붙들거나 카메라를 먼저 놓음 (둘 중 덜 튀는 쪽)

완료 기준
- 항목마다 고치기 전에는 실패하고 지금은 통과하는 테스트. `run_tests.gd` 전체 실패 0
- 7번: `--mat-first` 의 '판에서 처음' 을 봇 3명 매치 한 판으로 (`--start-delay 0` 과 `5`) 고치기 전·뒤 나란히. 뒤가 5 이하, 남은 것은 이름과 까닭
- 22번: 풍선 1→2→3→0 에 걸린 ms 전·뒤 (전 4.6~9.4ms), 뒤 1ms 이하
- 24번: 대기실 → 첫 판을 프레임마다 저장한 연속 사진 (봇 7) 에 까만·엉뚱한 화면 0
- 실제 서버 사진: 팀전 승자 도장·팀전 진 쪽 카드 고르기·표지 뒤 대기실·설정 조작 키·판 중 설정 창의 내보내기. 직접 열어 봄
- `playtest.md` 를 실제 서버로 한 줄씩 따라 해 봄 (대기실에서 친구 1명 = 봇 2명, 매치 중 입장, 연습 카드 12장, F3 복사)
