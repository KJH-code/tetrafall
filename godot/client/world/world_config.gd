# 고도 판 그리기 (G1) 에만 필요한 수치. 게임 수치는 core/config.gd (shared/config.js) 를 씀
extends RefCounted
const Opts := preload("res://core/opts.gd")

# 판 화면·1인칭 팔 다중 샘플 (render.js WebGLRenderer({ antialias: true }) — 크롬 기본 4×). 웹·PC 따로 정함 (재혁 2026-11-02: PC 4× 그대로,
# 웹은 지금 PC 와 같은 값 — 웹 성능 작업이 정함). 고르기는 msaa_3d
const MSAA_3D_PC := Viewport.MSAA_4X
const MSAA_3D_WEB := Viewport.MSAA_4X
const MSAA_LOW := Viewport.MSAA_DISABLED # 그래픽 낮춤: 끔 (웹·PC 둘 다. JS 는 낮춤에서 setPixelRatio(1) 로 비용을 줄임. 소프트웨어 GL 8명 판 4× = 프레임 약 2.4배)
const CELL_SIZE := 0.98 # 쌓인 칸·떨어지는 칸 상자 크기 (칸 사이 살짝 틈)
const CHECKER := 0.94 # 이웃 칸 체커보드 명암 (render.js updateGrid)
const FLOOR_THICK := 0.6 # 필드 바닥판 두께 (z 0 아래)
const CLIFF_THICK := 5.0 # 바닥판 아래 섬 절벽 두께
const SHADOW_LIFT := 0.03 # 그림자 칸을 착지 높이 위로 띄움
const SKY_PIECE_ALPHA_SKYVIEW := 0.45 # 하늘 시점일 때 하늘 계단 블록 비침 (render.js skyMats opacity)
const PIECE_SKY_ALPHA := 0.55 # 하늘 시점에선 블록 너머 착지 미리보기가 보이게
const CONTROLLED_COLOR := 0xd040d0 # 누가 조종 중인 블록
const PREVIEW_COLOR := [0xf0a030, 0xff2020, 0.35] # 내 블록 착지 그림자 (놓을 수 있음, 없음, 진하기)
const DANGER_SHADOW := [0xff1010, 0.6] # 내 머리 위로 떨어지는 블록 그림자
const TEAM_COLORS := {"red": [0xe04040, 0xff8c50, 0xc02868, 0xff6090], "blue": [0x3a6ee8, 0x30c0e8, 0x6a50e0, 0x40d8b0]} # render.js TEAM_COLORS
const SEA_SIZE := 600.0 # 위험 표면 판 한 변 (필드 밖 지평선까지 이어진 바다 자리)
const FOAM_SIZE := [1.0, 0.22] # 닿는 곳 거품 띠 칸 (길이, 폭)
const ITEM_SIZE := 0.42 # 아이템 자리 상자 (모델은 나중)
const ITEM_BOB := [0.45, 0.06, 300.0, 2.0] # 높이, 출렁임, 주기 ms, 도는 빠르기 (/초)
# 몸 자세 LOD (W12 성능, world/pose_lod.gd): 자세 (figureAnim·래그돌·묶음 뼈) 를 다시 셈하는 최소 간격. 자리·방향은 매 프레임 그대로.
#   near: 카메라에서 이 거리 (m) 안이면 매 프레임 · far_hz: 그보다 멀면 초당 이만큼 (120fps 면 2프레임에 한 번, 60fps 면 매 프레임)
#   (3인칭 카메라는 내 몸 뒤 ~5m 라 9m 로 두면 8명 판에서 7명이 매 프레임 — 재연 몸 자세 3.7ms. 3m = 화면에 아주 크게 보일 때만 → 2.1ms)
#   off_hz: 화면 밖이면 초당 이만큼 · margin: 화면 안 판정 공 반지름 (m, 몸 크기 + 그림자·카메라 한 프레임 늦음 여유)
#   내 몸 (1인칭 팔이 관절을 베낌) 은 늘 매 프레임
const SUBVIEW_HZ := 60.0 # W15: 대기실 큰 캐릭터·타이틀/대기실 거울 반사 SubViewport 를 다시 그리는 최대 빈도 (60fps 이하 화면이면 그대로 매 프레임, 120fps 면 한 프레임 걸러)
#   far3 (W32 셋째 단): 외곽선 껍질을 떼는 거리 (16m, outline_far) 보다 먼 몸은 far3_hz — 화면에서 18px 안팎이라 팔다리가 15Hz 로 바뀌어도 안 보이고, 뼈·천 갱신·figureAnim 이 몸마다 줄음
const POSE_LOD := {"near": 3.0, "far_hz": 60.0, "far2": 10.0, "far2_hz": 30.0, "far3": 18.0, "far3_hz": 15.0, "off_hz": 20.0, "margin": 2.5} # W15: 10m 밖 30Hz (둘째 단), W32: 18m 밖 15Hz (셋째 단)
# W29 웹: 먼 몸 자세를 더 드물게 (60→30Hz, 10m 밖 30→20Hz, 시야 밖 20→10Hz)
const POSE_LOD_WEB := {"near": 3.0, "far_hz": 30.0, "far2": 10.0, "far2_hz": 20.0, "far3": 18.0, "far3_hz": 10.0, "off_hz": 10.0, "margin": 2.5}
const LABEL_PIXEL := 0.0011 # 머리 위 이름표 글자 크기 (fixed_size 화면 크기)
const LABEL_FONT := [40, 10] # 글자 크기, 외곽선
const AMBIENT_DEFAULT := [0x8090c0, 0.7] # 테마 없을 때 주변광
const SUN_ENERGY := 1.0 / PI # 테마 sunIntensity 배율 (three.js 는 램버트에 1/π 가 붙음 → 고도 세기 = three 세기 / π)
const HEMI_ENERGY := 1.0 / PI # 테마 hemi 세기 배율 (같은 까닭)
const OVER_POSE := [1.2, -0.75] # 확인용 --world-view over: 전체 보기 yaw·pitch
const HAZARD_SURF := [0.35, 0.35] # 위험 표면 거칠기, 반사 세기
const HAZARD_LIGHT_DECAY := 1.4 # 위험 빛 거리 감쇠 지수 (hazard.js new THREE.PointLight(…, LAVA_LIGHT_RANGE, 1.4)). 세기·색은 three 값 그대로 툰 셰이더 전역 값으로 (OmniLight 안 씀)
const HAZARD_GLOW := [0.4, 0.2] # 위험 표면 스스로 빛남 (용암, 물·기타)
const FOAM_ALPHA := 0.85 # 닿는 곳 거품 띠 진하기
# 종이 이름표 (world/labels.gd paper): h 높이 · pad 글자 옆 · tab 색 딱지 폭 · ink 먹 테 · skew 모서리 어긋남 · font 글자 크기 (글자 px — 화면에선 약 0.8배, 먼 사람은 LABEL_FAR_SCALE 배)
const LABEL_PAPER := {"h": 40.0, "pad": 9.0, "tab": 15.0, "ink": 3.6, "skew": 2.6, "font": 27}
const LABEL_LIFT := 0.2 # 이름표를 머리 위로 더 (두 줄 글자 가운데 자리)
const LABEL_LIGHTEN := 0.35 # 이름표 글자 색을 몸 색보다 밝게
# 이름표 그리기 순서 (c6): 반투명 효과보다 뒤에 그려 효과와 겹쳐도 이름·% 가 위에. 외곽선·HP 막대 뒤판은 이 값 - 1 (= 10).
# 11 인 까닭 (c6 리뷰 F3 — 3 이었을 땐 fx/effects.gd 효과 (0~1) 만 넘고 아래 것들이 글자를 덮음): 외곽선 (10) 까지 판 빛·빛 터짐·블록 출렁 (5) · 갈고리 호 (6) ·
# 바닥 표시 (world/marks.gd 8) · 위험 고리 (world/body_fx.gd 9) 보다 크고, 머리 위 상태 글자·음표·사냥 표식 (body_fx.gd 12) · 조준 표시 (world/shots.gd 13) 보다는 작게 — 둘 다 채우는 값은 11 하나.
# 새 효과 재질의 순서는 9 이하로 (이름표 위에 떠야 하는 표시만 12 이상) — tests/test_fx.gd test_c6_label_above_fx 가 소스의 순서 값을 훑어 고정
const LABEL_PRIORITY := 11
# c7-u1 발밑 색 고리 (world/foot_rings.gd, 계산 foot_ring_math.gd): 판 중 살아 있는 사람 발 아래 바닥에 그 사람 색 납작한 고리.
#   r 바깥 반지름 (칸) · inner 안쪽 = 바깥 × 이 값 · alpha 진하기 · lift 바닥 (기둥 꼭대기 칸의 실제 윗면·위험 액체 표면) 위로 띄움 · segs 고리 조각 수
#   disp_k (c7-fix F3) 테마 지형 윗면 잡음 밀림 여유 = 재질 tf_disp × 이 값 (terrain.gdshader: (잡음 − 0.5) × tf_disp × 0.6 → 위로 가장 많이 0.5 × 0.6). 칸마다 높낮이 (tf_step) 는 foot_rings.gd top_bump 가 따로 더함
#   fade·fade_min 공중이면 바닥에서 h 칸 위일 때 반지름·알파 × max(fade_min, 1 − fade × h)
#   me_r·me_alpha·me_lift 3인칭의 나: 안쪽 흰 테 (반지름 × me_r, 흰색 알파, 색 고리보다 이만큼 위)
#   step 기둥 꼭대기가 발보다 이만큼 넘게 높으면 머리 위 지붕으로 보고 발 아래 칸을 찾음 · phases 그리는 판 단계
#   key 표준 재질 모양 (warm_scan.gd STD_KEYS 안의 것 — 빛 안 받음·반투명·정점 색·깊이 검사, 떨어지는 블록 그림자 칸과 같은 모양) · order 그리기 순서 (이름표 외곽선 10 아래, 바닥 표시 8 아래)
#   on: 거짓 = 안 그림 (2026-12-23 인쇄 만화: 평소 화면에 고리·빛을 안 깖 — 누가 누구인지는 몸 색과 종이 이름표로)
const FOOT_RING := {"on": false, "r": 0.42, "inner": 0.72, "alpha": 0.85, "lift": 0.04, "disp_k": 0.3, "segs": 32, "fade": 0.12, "fade_min": 0.45, "me_r": 0.78, "me_alpha": 0.6, "me_lift": 0.005,
	"step": 0.5, "phases": ["countdown", "playing"], "key": [0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0], "order": 7}
# ---- 옥상 맵 (W1 2026-12-23, docs/remake/design.md '옥상 맵'). 그리기 world/roof_view.gd · 배경 world/roof_city.gd · 메뉴·대기실 world/roof_stage.gd. 색 0xRRGGBB
#   색은 세 덩어리 (하늘 노랑·주황 / 도시 보라 / 바닥 크림), 소품은 사람보다 눈에 안 띄게 원색에서 채도를 한 칸 낮춤
const ROOF_MAP := "roof" # 서버 맵 id
const ROOF := {
	"brick": 0xc47a68, "brick_dark": 0xa86156, "cope": 0xd9cdb8, "fence": 0x4f8f66, "ink": 0x2a2440, "rubble": 0xc9bba6,
	"stripe": [0xf0c93a, 0x2a2440], "warn": [0xe5402f, 0xf3e7d2],
	"body": 0x6b5a94, "body_band": 0xb9a9c0, "window": 0xd8c07a, # 우리 건물 벽
	"brick_in": 0.03, "cope_h": 0.12, "fence_at": 0.24, "fence_top": 1.96, "post": 0.05, # 벽돌 한 칸 안쪽으로 들어간 양 · 갓돌 높이 · 철망 자리 (칸 안쪽 변에서) · 윗대 높이 · 기둥 굵기 (칸)
	"mesh_cells": 5.0, "mesh_px": [1.5, 0.03], "mesh_a": 0.95, # 철망: 칸마다 마름모 수 · 줄 굵기 (px 와 칸 폭 중 굵은 쪽) · 진하기
	"stripe_w": 0.34, # 구멍 끝 빗금 띠 폭 (칸)
	"depth": 15.0, "floor": 0.6, # 옥상에서 거리까지 · 바닥판 두께
	"warn_tint": [1.0, 0.42, 0.36], "warn_hz": [1.2, 3.5], "shake": [0.015, 0.075], "shake_hz": 17.0, "tilt": 0.05, # 무너지기 전 떨림 (칸, 처음 → 끝) · 빠르기 · 기울기 (라디안)
	"fall_ms": 1500.0, "fall_g": 22.0, "fall_wait": 260.0, "fall_spin": 2.4, # 떨어지는 줄: 보이는 시간 · 중력 (칸/초²) · 칸마다 늦게 떨어지는 폭 (ms) · 도는 빠르기 (라디안/초)
	"bits": 140, "bit_n": 18, "bit_s": [0.42, 0.24, 0.2], "bit_ms": 1400.0, "bit_g": 20.0, "bit_v": [3.0, 7.0], "bit_up": [1.5, 5.5], "crack_n": 4, "wobble_ms": 260.0, "wobble": 0.09, # 부서진 벽돌: 한꺼번에 최대 · 한 칸에 몇 개 · 보이는 시간 · 중력 · 나가는 속도 · 위 속도 / 금 갈 때 조각 수 · 흔들림
	"ink_px": 1.8, "dots": 1.0}
# 메뉴·대기실 옥상 무대 (world/roof_stage.gd, docs/remake/look-menu.jpg). 자리는 판 가운데 줄 기준 게임 좌표 (x 오른쪽, y 안쪽, z 위)
#   cam 자리·보는 곳 · spots 메뉴의 닌자·탱크 [캐릭터, x, y, yaw 더하기, 색] · shade 뒤의 먹 실루엣 [캐릭터, x, y, z, yaw 더하기] · row 대기실 줄: 한 줄 사람 수 · 가운데 x · 사이 · y · 뒷줄 y·높이·밀림
const STAGE := {"w": 16, "d": 13, "fov": 42.0, "cam": {"menu": [Vector3(0.0, -0.7, 0.82), Vector3(0.0, 4.3, 1.36)], "lobby": [Vector3(0.0, -2.1, 0.82), Vector3(0.0, 4.2, 2.2)]}, # 대기실은 더 물러나 올려다봄: 왼쪽 위 명단 칸 (8명이면 화면 높이의 절반 가까이) 아래로 머리가 옴
	 "sway": [0.05, 0.02, 9.0],
	"spots": [["tank", -0.46, 4.3, 0.0, 0.3, 0x2f5fd0], ["ninja", 0.88, 4.0, 0.0, -0.12, 0xe5402f], ["hook", 2.2, 4.15, 0.0, -0.4, 0xd6336c], ["builder", 4.68, 7.3, 1.0, -0.55, 0x3fae5a]], # 메뉴에 선 네 명 [캐릭터, x, y, z, 도는 각, 색]
	"row": {"n": 4, "x": -1.9, "gap": 0.95, "y": 4.2, "back_y": 5.75, "back_z": 0.75, "back_dx": 0.28, "yaw": 0.12},
	"sat": 0.8, # 블록 더미 채도 배율 (사람보다 눈에 안 띄게)
	"towers": [[-1.6, 27.0, 11.0, 10.2, 0.02], [-11.5, 34.0, 9.0, 8.4, 0.35], [7.0, 31.0, 5.0, 7.2, 0.3], [15.5, 30.0, 7.0, 10.5, 0.12]], # 사람 뒤를 받치는 큰 건물 [x, y, 한 변, 꼭대기, 색 단계]
	"taunt_ms": [5200.0, 4100.0], "bench": 0xb7a9b8,
	"blocks": {"menu": {"L": [[2, 7, 0], [3, 7, 0], [4, 7, 0]], "J": [[5, 8, 0], [5, 9, 0], [5, 9, 1]], "O": [[-3, 7, 0], [-2, 7, 0], [-3, 7, 1], [-2, 7, 1]], "S": [[-5, 8, 0], [-4, 8, 0], [-4, 9, 0]]},
		"lobby": {"O": [[-6, 8, 0], [-5, 8, 0], [-6, 8, 1], [-5, 8, 1]], "L": [[1, 8, 0], [2, 8, 0], [3, 8, 0], [3, 8, 1]], "J": [[5, 7, 0], [5, 8, 0], [5, 8, 1]]}},
	"props": [{"k": "ac", "x": -2, "y": 10, "w": 2, "d": 1, "h": 1}, {"k": "stair", "x": -7, "y": 9, "w": 2, "d": 2, "h": 2}], "cloth": [Vector3(-0.4, 9.4, 0), Vector3(4.6, 9.7, 0), 2.35]}
const ROOF_PROP := {"ac": 0x9ea3b2, "ac_dark": 0x74778e, "stair": 0xb7aac0, "door": 0x5f7f8f, "tank": 0x5b94a0, "tank_dark": 0x40627a, "frame": 0x8c7d86, "step": 0xb08f66, "step_dark": 0x8d7053, "inset": 0.03}
# 도시 배경 (메시 하나 + 거리 판): near·mid·far = 둘레 줄 [판 끝에서 거리 (칸), 폭, 건물 수, 꼭대기 높이 (옥상 바닥 = 0), 한 변, 색 단계 0~1] · flat 점 없는 2단 색 (빛 받는 면·그늘 면 밝기 배율 — 그늘 면은 그늘 색 쪽으로 반만, V1)
const CITY := {"seed": 11, "street": 0xa58fae, "road": 0x8a78a0, "mark": 0xd9cbd0, "tones": [0x574d92, 0x6b528c, 0x95637c, 0xc9805c], "window": 0xd8c07a, "roof_green": 0x7d9d8c, "roof_gray": 0x9a8fb0,
	"near": [9.0, 7.0, 13, [-7.5, -2.5], [6.0, 9.0], 0.1], "mid": [21.0, 9.0, 15, [1.0, 11.0], [8.0, 13.0], 0.25], "far": [40.0, 16.0, 20, [6.0, 19.0], [8.0, 15.0], 0.72],
	"crane": 0xe3ad34, "crane_at": [13.0, 27.0], "wire": 0x2a2440, "wire_r": 0.035, "chimney": [0xb0625a, 0xd9cdb8], "win": [0.5, 0.72, 1.5, 1.9], "win_fill": 0.42, "win_k": [0.62, 0.4], # win 창 폭·높이·칸 간격 · win_fill 불 켜진 비율 · win_k 창 색이 벽 색에서 멀어지는 양 (가까운 줄, 먼 줄로 갈수록 덜)
	"cloth": [0xd9cdb8, 0x7f9cb4, 0xc98a7c, 0xc9b26a], "car": [0xc98a7c, 0x7f9cb4, 0xc9b26a, 0xd9cdb8], "ink_px": 1.2, "flat": Vector2(1.12, 1.2), "size": 170.0}
const LOBBY_DARK_ON := false # 대기실 어두운 무대 (lobby_dark.gd): 끔 — 대기실은 옥상 무대 (roof_stage.gd)
const CAM_CLIP := [0.05, 900.0] # 카메라 가까운·먼 자름
const BLOCK_ROUGH := [0.9, 0.6] # 쌓인 칸, 떨어지는 칸 거칠기
const ITEM_GLOW := 0.4 # 아이템 스스로 빛남
const CLIFF_COLOR := 0x6a5a4a # 테마 없을 때 섬 절벽
const SEA_RINGS := 8 # 구름 바다 판 끝 투명해지는 고리 수
const CAM_ABOVE_HAZARD := 0.8 # 승자·셀카 카메라를 위험 표면 위 이만큼 이상으로
const VICTORY_PULL := [0.3, 0.6] # 승자 카메라가 막히면: 막힌 칸 앞 여백, 승자에서 가장 가까운 거리
const MARK_CELL := 0.94 # 스킬 예고 칸 판 크기 (render.js markBox)
const LABEL_GAP := [96.0, 40.0] # 보통 시점 이름표 겹침 판정 크기 (화면 px, 가까운 4명 크기 기준 — 먼 것은 LABEL_FAR_SCALE 배)
const HUNT_PIP_PX := 0.0013 # 머리 위 표식 칸 그림 한 장 (32px) 의 fixed_size pixel_size. 720p 에서 그림 높이 ~21px → 마름모 26/32 = ~17px (JS sprite pip 0.045 와 같은 크기)
const VULN_NOTE_PX := 0.001 # 취약 ♫ 그림 (64px, fixed_size): 720p 에서 그림 높이 ~32px·음표 ~22px (JS sprite 0.07)
const HUNT_PIP_GAP := 32.0 # 칸 사이 (그림 px — JS canvas 칸 32px 간격 그대로)
const HP_BAR := [130.0, 16.0, 64.0] # 체력전 머리 위 HP 막대: 폭·높이·이름 아래로 (이름표 글자 px 단위 — 화면에선 약 절반)
const SPIN_ARC_COLOR := 0xe8ecf4 # 갈고리 스핀 원호 색 (render.js spinArc)


# ---- 화질 (W6 2026-11-02, 재혁 PC 랙): 설정 '화질' 자동·높음·보통·낮음 (View.settings.gfx). 계산은 world/gfx_calc.gd, 적용은 world/gfx.gd
# 높음 = 예전 그대로 (MSAA 4×, 3D 해상도 1). 보통 = 모습은 거의 같음 (MSAA 2×, 거울 반사 작게, 창이 아주 크면 3D 해상도를 GFX_MAX_PX 까지).
# 낮음 = 예전 '그래픽 낮춤' (lowGfx: MSAA 끔·그림자·블룸·거울·장식 줄임) + 3D 해상도를 GFX_MAX_PX.low 까지 (JS 낮춤 setPixelRatio(1) 자리)
# 자동: 내장 그래픽 (Intel·AMD APU 등) 이면 낮음, 창 픽셀이 GFX_BIG_PX (고성능 외장이면 GFX_BIG_PX_FAST) 보다 많으면 보통, 아니면 높음 (소프트웨어 GL 은 개발 확인용이라 높음 그대로)
const WEB_LOW_SCALE := 0.75 # W29: 웹 낮음 화질의 3D 해상도 배율 상한
const GFX_CHOICES := ["auto", "high", "medium", "low"]
const GFX_LABEL := {"auto": "자동", "high": "높음", "medium": "보통", "low": "낮음"}
const GFX_BIG_PX := 2560 * 1440 # 자동: 이보다 큰 창이면 보통
const GFX_BIG_PX_FAST := 3200 * 2000 # (W15) 자동, 고성능 외장 (gfx_calc FAST_RE: NVIDIA RTX·Radeon RX) 이면 이 픽셀까지 높음 — 2880×1800 (5.2M)·3024×1964 는 높음, 4K (8.3M) 는 보통
const GFX_MAX_PX := {"high": 0, "medium": 2560 * 1440, "low": 1920 * 1080} # 3D 를 그리는 픽셀 상한 (0 = 창 그대로). 넘으면 scaling_3d_scale 로 줄여 늘림
const GFX_MIN_SCALE := {"high": 1.0, "medium": 0.75, "low": 0.5} # 3D 해상도 배율 하한 (보통은 흐려 보이지 않게 0.75 까지만)
const MSAA_MEDIUM := Viewport.MSAA_2X # 보통: 판·1인칭 팔 다중 샘플 (4× 의 반 — 모서리 모습은 거의 같음)
const MIRROR_SCALE := {"high": 0.5, "medium": 0.35} # 타이틀·대기실 거울 반사 SubViewport = 창 크기 × 이 값 × 3D 배율 (낮음은 거울 없음). 반사는 흐리게 덮여 해상도가 잘 안 보임
# ---- 적응형 3D 해상도 (W31, world/adapt_calc.gd): 판 중에만. 천장 = 화질이 정한 배율, 바닥 = min(min, 천장)
#   hz_min~hz_max: 목표 프레임 = 모니터 주사율을 이 사이로 (144Hz 여도 60fps 만 맞춤) · window: 프레임 몇 개씩 모아 판단 (60fps 에서 20개 = 0.33초) · trim: 느린 쪽 이 비율은 버림 (히치)
#   down: 목표의 이 배 넘게 느리면 내림 · aim: 내릴 때 목표의 이 배를 노림 · down_min/down_max: 한 번에 내리는 폭 · cpu_bound: 프레임 중 CPU 일이 이 비율 넘으면 해상도로 안 풀리는 병목
#   up_meet: 목표의 이 배 이하면 '맞춤' · headroom: GPU 시간을 알 때/프레임이 이 배 이하일 때만 '여유' 로 쳐서 올린 뒤 예상 (up_pred) 을 따짐 · up_hold: 연속 이만큼 맞추면 올림 (프로브 실패마다 2배) · up_step: 올리는 폭
#   probe_windows: 올린 뒤 이 창 안에 도로 내리면 실패 · fails_max: 기다림 2^fails 배 상한 · ban_windows: 프로브 실패한 배율을 이만큼 (×2^실패 횟수) 창 동안 다시 안 올림 · cut_windows: 바닥에서 이 창 연속 느리면 MSAA 한 단계 낮춤
const ADAPT := {"min": 0.6, "hz_min": 30.0, "hz_max": 60.0, "window": 20, "trim": 0.2, "down": 1.10, "aim": 0.92, "down_min": 0.05, "down_max": 0.15, "cpu_bound": 0.8,
	"up_meet": 1.04, "headroom": 0.8, "up_pred": 0.92, "up_hold": 6, "up_step": 0.05, "probe_windows": 3, "fails_max": 3, "cut_windows": 9, "ban_windows": 30,
	# W41 렉 사냥: 판 시작 직후 로딩·첫 사용 스파이크를 GPU 병목으로 오판해 배율을 내렸다 올렸다 (3D 버퍼 다시 만들기 = 또 끊김) 하지 않게
	"grace_ms": 4000.0, "spike": 3.0, "spike_min": 25.0, "settle": 1, "hist": 40,
	# W45 몸 압박: 해상도 바닥 → MSAA 낮춤 (cut_windows) 에서도 느리면 press_windows 창마다 한 단계씩 (press_max 단까지): 1 = 먼 몸 외곽선 앞당김 + 먼 몸 자세 LOD 한 단계 (BODY_PRESS), 2 = 먼 몸 그림자 거리 줄임. 판이 끝나면 되돌림. press_max 0 = 끔 (--no-body-pressure)
	"press_windows": 9, "press_max": 2}
# ---- 외곽선 거리 (W31, 외곽선 껍질 = next_pass 로 몸이 한 번 더 그려짐): 거리는 시야각 70° 기준으로 맞춘 값 (시야각을 넓히면 같은 거리가 더 작게 보이므로 거리 × tan(fov/2)/tan(35°)).
#   2026-12-23 인쇄 만화: 먹선이 화풍의 뼈대라 사람 먹선은 판 안에서 안 뗌 — gone 을 가장 큰 판 대각선 (27칸) + 카메라 거리, 넓은 시야각 환산 (× 1.7) 보다 크게 (예전 16)
#   taper_from~gone: 이 사이에서 외곽선 굵기가 1 → min_k 배로 줄어듦 (셰이더, 화면 일정 굵기라 먼 몸은 상대적으로 굵었음) · gone 넘으면 껍질을 아예 뗌 (그리기·삼각형 한 벌 줄음), hyst: 켜고 끄는 문턱 여유 (m)
#   gone 은 몸 자세 LOD 둘째 단 (POSE_LOD.far2 = 10m) 보다 멀게 (그 안은 자세도 매 프레임 가까이 있는 몸). 8명 판 필드 대각선 27m 라 20m 로 두면 3인칭에서 거의 안 떼짐 (재연 전후 삼각형 같음). min_k 0.25 × 굵기 1.6px = 0.4px 이라 떼는 순간 눈에 안 띔. 내 몸·대기실·1인칭·초상은 늘 가까워서 (taper_from 안) 그대로
const OUTLINE_FAR := {"taper_from": 8.0, "gone": 60.0, "min_k": 0.25, "hyst": 1.0}
# ---- 해 그림자 비용 (W32, 해 그림자 패스 = 3D 삼각형의 38%): 몸 그림자만 줄임 (블록·지형 그림자는 그대로). 순수 계산 world/shadow_calc.gd, 적용 chars/body.gd set_shadow_off + world/bodies.gd
#   far: 카메라 거리 (시야각 70° 기준 환산, 외곽선 거리와 같은 식) 가 이 값 넘으면 그 몸의 그림자를 끔 (hyst: 켜고 끄는 문턱 ±m). 몸 자세 LOD 첫 단 10m · 외곽선 껍질 떼는 16m 보다 멀게
#   (큰 판 대각선 27m 의 가장 먼 모퉁이까지 가는 3인칭에선 거의 안 걸림 — 전체 보기·하늘 시점에서만 이득) · view_pad: 몸도 그 몸 그림자 자리도 시야 밖일 때 (공 반지름 m, 몸 크기 + 그림자 길이 여유) 끔
#   caster_lod: 판 몸 그림자 전용 저폴리 (외부 모델의 가장 낮은 LOD 메시를 SHADOWS_ONLY 로, 보이는 메시는 그림자 끔 — chars/ext_shadow.gd) · 보이는 LOD 가 이미 가장 낮으면 안 함
#   reach: 그림자 거리를 판 크기뿐 아니라 카메라에서 판 가장 먼 모퉁이까지 + pad (m) 로도 제한 (step m 단위로 올림 — 자주 바뀌면 그림자 지도 픽셀이 흔들림), min: 이 아래로는 안 줄임
#   batch_twin (W37): 코드 몸 합친 메시도 그림자는 껍질 없는 쌍둥이 메시가 던짐 (보이는 메시는 그림자 끔)
#   piece_proxy: 떨어지는 블록 칸 (칸 모양이 300~430 삼각형인 테마) 의 그림자는 상자 (12 삼각형) 하나로 던짐 — 보이는 칸은 그림자 끔 + 같은 자리 상자 MultiMesh 가 그림자만 (SHADOWS_ONLY)
const SHADOW := {"far": 22.0, "hyst": 1.5, "view_pad": 3.0, "caster_lod": true, "piece_proxy": true, "piece_proxy_min_tris": 24, "batch_twin": true, "reach_pad": 8.0, "reach_step": 4.0, "reach_min": 16.0}
# ---- 블록 칸 LOD (W39, world/cell_lod.gd): far = 시야각 70° 기준 카메라 거리 (m) 를 넘는 칸은 낮은 모양 (hyst = 켜고 끄는 문턱 여유), min_ratio = 칸 모양 삼각형이 낮은 모양의 이 배 이상일 때만 (수정 56 < 108 은 그대로),
#   하늘 계단 블록도 같은 거리 규칙 (반투명이라 따로 먼 하늘 블록 MultiMesh), regroup_move = 쌓인 칸은 카메라가 이만큼 (m) 움직였을 때만 가까움·멂을 다시 가름. 끄기 --no-cell-lod
const CELL_LOD := {"far": 14.0, "hyst": 1.5, "min_ratio": 1.5, "regroup_move": 1.0}
static var cell_lod: bool = not Opts.args().has("--no-cell-lod")
static var cell_lod_far: float = float(Opts.args()[Opts.args().find("--cell-lod-far") + 1]) if Opts.args().has("--cell-lod-far") else float(CELL_LOD.far) # 확인용: 낮은 모양으로 바꾸는 거리 (m) 덮어쓰기
# ---- 몸 만들기 분산 (W32): 방에 들어가거나 봇을 넣을 때 몸이 한꺼번에 8개 나오면 (몸 만들기 2~5ms + 처음 그리기 9~12ms 씩) 한 프레임이 크게 끊김 → 한 프레임에 이만큼만 만들고 나머지는 다음 프레임 (내 몸은 늘 바로)
const BODY_BUILDS_PER_FRAME := 2
const DARK_STEP_MS := 4.0 # W51: 대기실 어두운 무대 소품 한 조각 시간 (ms) — 한 덩어리 22~32ms 를 이 시간 넘으면 다음 프레임으로 끊음 (title_world.gd _cut). --no-dark-split 이면 예전처럼 한 덩어리
const BODY_BUILDS_PER_FRAME_SPLIT := 1 # W45: 외부 모델 붙이기를 조각으로 나눈 때 (코드 몸 부분 1.1~2.5ms 만 남음) 한 프레임 새 몸 수 — 입장 첫 프레임에 몸 둘 + 조각 셋이 겹쳐 9~10ms 하던 것
const BODY_JOBS_PER_FRAME := 2 # W45: 한 프레임에 외부 모델 붙이기 조각 (장면·재질·소품·모션 연결 한 단계 0.2~2ms) 을 돌리는 몸 수 (내 몸은 늘 바로)
const BODY_BUILD_MS := 8.0 # W41: 한 프레임 몸 만들기 ms 상한 (넘으면 나머지는 다음 프레임, 내 몸은 늘 바로)
# 확인용: --no-shadow-opt = W32 그림자 줄이기 전부 끔 (저폴리 캐스터·칸 상자 그림자·먼 몸 끄기·그림자 거리), --no-shadow-far = 먼 몸·시야 밖 몸 그림자 끄기만 끔 (전후 비교)
static var shadow_opt: bool = not Opts.args().has("--no-shadow-opt")
# W39 항목 4: 필드 아래 섬·섬 뿌리 바위·먼 떠 있는 섬은 해 그림자를 안 던짐 (필드 밖·아래라 그림자가 떨어질 곳이 구름 바다 (빛 안 받음) 뿐 — 그림자 패스 삼각형 3.4~4.2k). 끄기 --no-scenery-opt
static var scenery_opt: bool = not Opts.args().has("--no-scenery-opt")
static var batch_twin_on: bool = not Opts.args().has("--no-batch-twin") # W37: 코드 몸 그림자 쌍둥이만 끔 (전후 비교)
# 지금 적용된 화질 (world/gfx.gd 가 정함, msaa_3d·mirror_scale 이 읽음). 테스트·헤드리스는 기본 high = 예전 값
static var level := "high"
# W45 몸 압박 (적응형 해상도가 바닥·MSAA 낮춤에서도 느릴 때의 다음 수단, 먼 몸만 — 가까운 몸·내 몸·1인칭은 그대로). 단계는 adapt_calc.gd Ctl.press (1·2), 수치:
#   outline: 외곽선 굵기 줄기 시작 / 껍질 떼는 거리 (시야각 70° 환산 m, OUTLINE_FAR 의 8·16 보다 가깝게) · pose: 먼 몸 자세 LOD 거리를 이 배율로 당김 (10m 밖 30Hz → 6m 밖, 18m 밖 15Hz → 10.8m 밖) · shadow_far: 먼 몸 그림자 끄는 거리 (SHADOW.far 22 보다 가깝게)
const BODY_PRESS := {"outline_from": 5.0, "outline_gone": 24.0, "pose_k": 0.6, "shadow_far": 14.0}
# 몸 압박 단계 (0 = 평소) 에 맞는 외곽선 거리 값 (OUTLINE_FAR 모양). 순수 계산
static func outline_far_cfg(press: int) -> Dictionary:
	if press < 1:
		return OUTLINE_FAR
	var d: Dictionary = OUTLINE_FAR.duplicate()
	d["taper_from"] = minf(float(OUTLINE_FAR.taper_from), float(BODY_PRESS.outline_from))
	d["gone"] = minf(float(OUTLINE_FAR.gone), float(BODY_PRESS.outline_gone))
	return d


# 몸 압박 단계에 맞는 먼 몸 그림자 끄는 거리 (m, 시야각 70° 환산) 값 (SHADOW 모양): 2단계부터 BODY_PRESS.shadow_far
static func shadow_cfg(press: int) -> Dictionary:
	if press < 2:
		return SHADOW
	var d: Dictionary = SHADOW.duplicate()
	d["far"] = minf(float(SHADOW.far), float(BODY_PRESS.shadow_far))
	return d


# 몸 압박 1단계부터 먼 몸 자세 LOD 거리를 당긴 표 (POSE_LOD 모양, far2·far3 만 × pose_k)
static func pose_lod_cfg(base: Dictionary, press: int) -> Dictionary:
	if press < 1:
		return base
	var d: Dictionary = base.duplicate()
	d["far2"] = float(base.far2) * float(BODY_PRESS.pose_k)
	d["far3"] = float(base.far3) * float(BODY_PRESS.pose_k)
	return d


static var body_press := 0 # W45: 지금 몸 압박 단계 (0 = 없음) — 적응형 해상도 (world/gfx.gd) 가 판 중에만 켬, 판이 끝나면 0
static var msaa_cut := false # W31: 적응형 해상도 (world/adapt_calc.gd) 가 판 중에만 켬 — 판이 끝나면 꺼짐


# 다중 샘플 고르기: 그래픽 낮춤 → MSAA_LOW, 아니면 보통 화질이면 MSAA_MEDIUM, 웹이면 MSAA_3D_WEB, PC 면 MSAA_3D_PC (web 기본 = 지금 실행이 웹 내보내기인가)
static func msaa_3d(low: bool, web: bool = Opts.web(), lv: String = level) -> Viewport.MSAA:
	if low or lv == "low":
		return MSAA_LOW
	var m: Viewport.MSAA = MSAA_MEDIUM if lv == "medium" else (MSAA_3D_WEB if web else MSAA_3D_PC)
	if msaa_cut: # W31: 적응형 해상도가 바닥에서도 느려서 한 단계 낮춤 (4× → 2× → 끔)
		m = (Viewport.MSAA_2X if m == Viewport.MSAA_4X or m == Viewport.MSAA_8X else Viewport.MSAA_DISABLED) as Viewport.MSAA
	return m


# W37: 1인칭 팔 SubViewport (창 크기 그대로 한 장 더) 의 MSAA 는 판 값이 4× 이상이어도 2× 까지만 — 팔 가장자리는 외곽선 껍질이 가려 주고, 화면 한 장 더의 MSAA 4× 렌더 타깃이
#   영상 메모리 ~33MB 였음 (1인칭 183.7MB vs 3인칭 150.6MB, 소프트웨어 렌더 재연). 확인용 --no-vm-msaa-cap 으로 예전 (판과 같은 값)
static var vm_msaa_cap: bool = not Opts.args().has("--no-vm-msaa-cap")


static func vm_msaa(low: bool, web: bool = Opts.web(), lv: String = level) -> Viewport.MSAA:
	var m := msaa_3d(low, web, lv)
	if vm_msaa_cap and (m == Viewport.MSAA_4X or m == Viewport.MSAA_8X):
		return Viewport.MSAA_2X
	return m


# 거울 반사 크기 배율 (창 크기에 곱함). scale_3d: 판 3D 해상도 배율
static func mirror_scale(scale_3d := 1.0, lv: String = level) -> float:
	return float(MIRROR_SCALE.get(lv, MIRROR_SCALE.medium)) * scale_3d
