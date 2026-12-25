// 먹선: 뒤집은 면을 화면에서 정한 px 만큼 바깥으로 밀어냄 (인쇄 만화, docs/remake/design.md 4절). 굵기는 거리와 상관없이 px — 멀면 ink_min 까지만 줄어듦.
// 미는 방향은 꼭짓점 법선 (화면에서) — 각진 상자는 법선을 '조각 가운데에서 바깥' 으로 구워 두면 모서리가 안 벌어짐 (G3.print_piece_mesh)
shader_type spatial;
render_mode unshaded, cull_front, shadows_disabled, depth_draw_never;

#include "res://shaders/hole.gdshaderinc"

global uniform vec3 g3_outline_far; // 줄기 시작·끝 거리 (칸, 시야각 70° 기준). y = 0 이면 안 줄임

uniform float ink_px = 2.0; // 굵기 (화면 높이 720 기준 px, core/print_config.gd INK_PX)
uniform float ink_min = 1.0; // 멀어도 이보다 안 가늘어짐
uniform vec4 line_color : source_color = vec4(0.055, 0.039, 0.102, 1.0);
uniform vec2 near_cut = vec2(0.0); // c8-u3 가까운 몸 깎기 (toon_common near_cut 과 같은 값·같은 식): 몸 화소가 빠진 자리에 껍질이 잉크색 실루엣으로 남지 않게. 몸 외곽선 사본 (G3.far_outline) 에만, 공용 외곽선은 0
uniform float near_keep = 1.0; // c10-fix F1 몸 옅게 (toon_common near_keep 과 같은 값·같은 화소 난수): 몸 화소가 빠진 자리에서 껍질도 같이 빠짐. 이 몸만의 외곽선 사본에만 (chars/body.gd set_see_thru)
uniform float near_shell = 0.0; // c8-u3: 몸 두께 어림 (m, g3_config NEAR_CUT_SHELL). 몸 앞면이 빠진 화소 뒤로 보이는 것은 몸 반대편 껍질 (속에서 본 면) — 앞면보다 몸 두께만큼 멀어 near_cut 거리 밖에 남음 → 껍질은 이만큼 가깝게 쳐서 같이 버림
uniform int hole = 0; // 둥근 구멍 (hole.gdshaderinc): 0 안 뚫림 · 1 칸마다 (블록) · 2 화소마다 (맵 메시) — 면과 같이 빠지게 G3.hole_ink 가 넣음
uniform vec4 hole_shade : source_color = vec4(0.231, 0.188, 0.408, 1.0); // 뚫린 큰 덩이 (승강장) 속으로 저편 껍질이 보이면 먹 대신 이 그늘색
uniform float push = 0.0; // c7-u1·c7-fix F1: 0 보다 크면 껍질의 깊이만 눈에서 멀어지는 쪽으로 push m (뷰 공간 거리) 뒤로 (화면 xy 밀기·굵기는 그대로) — 양면 천 (toon_double) 안쪽 면 위로 껍질이 비치지 않게. 0 = 예전 식 그대로

varying vec3 v_hp;
varying flat vec2 v_hole;

void vertex() {
	v_hp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_hole = hole == 1 && g3_hole.w > 0.0 ? vec2(hole_front(MODEL_MATRIX[3].xyz, MODEL_MATRIX[3].y + 0.5, CAMERA_POSITION_WORLD), hole_near(distance(MODEL_MATRIX[3].xyz, CAMERA_POSITION_WORLD), MODEL_MATRIX[3].y + 0.5, CAMERA_POSITION_WORLD)) : vec2(0.0, 1.0);
	// 해 그림자 지도 (직교 투영) 엔 껍질을 안 그림 (W15): 고도는 next_pass 도 그림자 패스에 그려서 몸·블록 그림자가 껍질 두께만큼 (직교라 그림자 범위의 0.65%) 커지고
	// 그림자 지도에 삼각형이 한 벌 더 들어가던 것. JS OutlineEffect 는 그림자와 따로라 그림자에 외곽선이 없음. 게임 카메라는 다 원근 (직교 카메라 없음)
	vec4 pos = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	float px = ink_px;
	if (g3_outline_far.y > 0.0) {
		float nd = pos.w * PROJECTION_MATRIX[1][1] * 0.70021; // 시야각 70° 로 환산한 거리 (tan 35°)
		px = mix(ink_px, min(ink_min, ink_px), smoothstep(g3_outline_far.x, g3_outline_far.y, nd));
	}
	// 화면에서 바깥 방향: 법선 끝 점을 투영한 차이 (물체 크기를 따라 작은 걸음), 화소 비율로 재서 어느 쪽이든 같은 굵기
	vec3 vn = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec2 d = vec2(PROJECTION_MATRIX[0][0], PROJECTION_MATRIX[1][1]) * vn.xy * VIEWPORT_SIZE;
	d /= max(length(d), 1e-4);
	pos.xy += d * px * (VIEWPORT_SIZE.y / 720.0) * 2.0 / VIEWPORT_SIZE * pos.w;
	POSITION = pos;
	if (push > 0.0) {
		// 깊이만: 눈에서 push m 더 먼 점의 NDC 깊이로 (투영을 그대로 지나가서 보통·뒤집힌 깊이 어느 쪽이든 맞음).
		// 예전 (c7-u1) 은 클립 z 에 push × w 를 더함 = NDC 깊이 상수 → 세계 거리로는 거리² 에 비례 (12칸에서 수 m) 라 껍질이 발밑 바닥·제 몸 뒤로 숨어 하늘을 등진 곳에만 선이 남음
		vec4 pp = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0) + vec4(0.0, 0.0, -push, 0.0));
		POSITION.z = pp.z / pp.w * POSITION.w;
	}
	if (PROJECTION_MATRIX[3][3] > 0.5) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0); // 클립 밖 한 점 → 삼각형이 다 납작해져 안 그려짐
	}
}

void fragment() {
	// c8-u3 가까운 몸 깎기: 몸 재질 (toon_common fragment) 과 같은 디더 — 같은 화소 난수라 몸이 빠진 화소에서 껍질도 같이 빠짐.
	// 몸 앞면이 빠진 화소 뒤로는 몸 반대편 껍질이 보임 (속에서 본 면, 앞면보다 그 화소의 몸 두께만큼 멂 — 그대로 두면 빠진 자리가 잉크색 실루엣으로 남음)
	// → 껍질은 near_shell (몸 두께 어림) 만큼 가깝게 친 거리로 뺌: 두께가 그 안인 몸은 앞면이 빠진 화소에서 껍질도 늘 빠짐 (같은 난수, 문턱이 더 낮지 않음).
	// 화소를 버리지 않고 알파 0 으로 (껍질은 원래 알파로 그림): 버리기를 넣으면 소프트웨어 렌더에서 구운 몸 8명 장면 프레임이 ~160 → ~180 ms (tools/shadow_meas.gd --no-ext 5번씩 중앙값) 로 느려졌음
	float keep = 1.0;
	vec3 ink = line_color.rgb;
	// 1인칭에서 몸은 더 가까이까지 그리지만 (g3_near_in) 껍질은 예전 거리 그대로 — 같이 당기면 겹친 몸의 반대편 껍질이 까맣게 남음
	if (near_cut.y > 0.0 && PROJECTION_MATRIX[3][3] < 0.5) {
		float nk = clamp((length(VERTEX) - near_shell - near_cut.x) / (near_cut.y - near_cut.x), 0.0, 1.0);
		if (fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715)))) >= nk) keep = 0.0;
	}
	// c10-fix F1 몸 옅게: 몸 재질 (toon_common near_keep) 과 같은 화소 난수·같은 값 → 몸이 빠진 화소에서 껍질도 빠짐
	if (near_keep < 1.0 && PROJECTION_MATRIX[3][3] < 0.5 && fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715)))) >= near_keep) keep = 0.0;
	if (hole > 0 && g3_hole.w > 0.0) {
		vec2 h = v_hole;
		if (hole == 2) {
			vec3 e = hole_entry(v_hp, CAMERA_POSITION_WORLD);
			h = vec2(hole_front(e, e.y, CAMERA_POSITION_WORLD), hole_near(distance(e, CAMERA_POSITION_WORLD), e.y, CAMERA_POSITION_WORLD));
			ink = mix(ink, hole_shade.rgb, hole_inside(v_hp.y, FRAGCOORD.xy, VIEWPORT_SIZE, VIEW_MATRIX, PROJECTION_MATRIX));
		}
		if (hole == 2) h.x = max(h.x, hole_split(v_hp, cross(dFdx(v_hp), dFdy(v_hp)), CAMERA_POSITION_WORLD));
		if (hole_cut(h.x, h.y, FRAGCOORD.xy, VIEWPORT_SIZE, VIEW_MATRIX, PROJECTION_MATRIX)) keep = 0.0;
	}
	ALBEDO = ink;
	ALPHA = line_color.a * keep;
}
