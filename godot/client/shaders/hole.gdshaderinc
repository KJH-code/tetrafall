// 둥근 구멍 (Y2): 카메라와 보는 몸 사이를 막는 칸·벽·소품을 몸 둘레만 망점으로 비치게. 화소를 버릴 뿐이라 셰이더·그리기 수는 그대로, 해 그림자도 온전히.
// 값은 world/cam_rig.gd hole_to 가 프레임마다 (g3_hole), 나머지는 world/cam_math.gd HOLE (project.godot 전역 값과 같아야 함 — 테스트 tests/comic/test_hole.gd)
// 칸 하나씩 그리는 것 (블록·건축가 벽) 은 칸 가운데로, 통째로 합친 맵 메시는 화소 자리로 '몸보다 앞인가' 를 봄 — 칸은 면과 먹선 껍질이 같은 답이라 까만 속이 안 남음
global uniform vec4 g3_hole; // 몸 가운데 (고도 좌표) · 세기 (0 = 끔)
global uniform vec4 g3_hole_a; // 반지름 가로·세로 (칸) · 가장자리가 시작되는 곳 (0~1) · 한가운데에 남기는 점의 넓이
global uniform vec4 g3_hole_b; // 몸 가운데 → 발 (칸) · 점 간격 (px, 720 기준) · 렌즈 앞에서 다 지우는 거리·다 그리는 거리 (칸)
global uniform vec4 g3_hole_c; // 몸보다 앞으로 (시선 방향, 칸) 이만큼이면 다 뚫음·이만큼부터 안 뚫음 · 윗면이 발보다 이만큼 위부터·이만큼이면 다 (칸)

global uniform vec2 g3_hole_d; // 렌즈 앞에서 지우는 것: 윗면이 렌즈보다 이만큼 (칸, 음수 = 아래) 부터 [안 지움, 다 지움] — 내려다보이는 단·지붕은 앞을 안 가리니 그대로

// 발보다 위로 솟은 것인가 (내가 딛고 선 칸·바닥은 0) × 세기
float hole_over(float top) {
	return smoothstep(g3_hole_c.z, g3_hole_c.w, top - g3_hole.y + g3_hole_b.x) * g3_hole.w;
}

// at = 칸 가운데 (칸마다) 또는 화소 자리, top = 그 칸 윗면 높이 → 뚫을 정도 0~1
float hole_front(vec3 at, float top, vec3 eye) {
	vec3 d = normalize(g3_hole.xyz - eye);
	vec3 off = vec3(at.x, max(at.y, g3_hole.y), at.z) - g3_hole.xyz; // 낮은 벽도 내려다볼 때 '몸보다 뒤' 로 세지 않게
	return (1.0 - smoothstep(g3_hole_c.x, g3_hole_c.y, dot(off, d))) * hole_over(top);
}

// 먹선 껍질 (뒤쪽 면) 앞에 있던 앞면의 자리: 그 껍질이 든 칸에 시선이 들어간 점 (맵 덩어리는 다 칸에 맞음). 앞면과 같은 자리로 봐야 뚫린 앞면 뒤로 까만 속이 안 남음
vec3 hole_entry(vec3 at, vec3 eye) {
	vec3 d = normalize(at - eye);
	vec3 cell = floor(at - d * 0.02);
	vec3 t = (at - cell - step(d, vec3(0.0))) / (d + (step(vec3(0.0), d) * 2.0 - 1.0) * 1e-5);
	return at - d * max(min(t.x, min(t.y, t.z)), 0.0);
}

// 먹선 껍질 (뒤쪽 면): 그 면이 눈과 몸 사이를 가르면 앞면도 뚫린 벽. 비스듬히 멀어지는 벽은 껍질이 몸보다 한참 뒤까지 가 있어 자리로는 못 가림.
// 앞면이 남은 화소에서는 어차피 앞면에 가려 안 보이므로 거리·높이는 안 따짐. n = 면 방향 (부호는 상관없음)
float hole_split(vec3 at, vec3 n, vec3 eye) {
	return dot(n, g3_hole.xyz - at) * dot(n, eye - at) < 0.0 ? g3_hole.w : 0.0;
}

// 렌즈 코앞 (dist = 눈에서, 칸): 남길 비율
float hole_near(float dist, float top, vec3 eye) {
	return mix(1.0, smoothstep(g3_hole_b.z, g3_hole_b.w, dist), hole_over(top) * smoothstep(g3_hole_d.x, g3_hole_d.y, top - eye.y));
}

// 화면에서 몸 둘레 원의 어디인가: 0 한가운데 · 1 가장자리. c = 몸 가운데의 클립 좌표
float hole_at(vec4 c, vec2 frag, vec2 vp, mat4 p) {
	return length((frag - (c.xy / c.w * 0.5 + 0.5) * vp) / (g3_hole_a.xy * p[1][1] / c.w * 0.5 * vp.y));
}

// 원 안에서 몸 가운데보다 낮은 데 (y = 높이) 있는 껍질: 뚫린 윗면 아래의 저편일 수 있음 0~1
float hole_inside(float y, vec2 frag, vec2 vp, mat4 v, mat4 p) {
	vec4 c = p * v * vec4(g3_hole.xyz, 1.0);
	return c.w > 0.1 ? (1.0 - smoothstep(g3_hole_a.z, 1.0, hole_at(c, frag, vp, p))) * step(y, g3_hole.y) * g3_hole.w : 0.0;
}

// 이 화소를 버리는가. front = hole_front, near = hole_near. v = 뷰 행렬, p = 투영 (해 그림자 지도 = 직교에는 안 뚫음)
bool hole_cut(float front, float near, vec2 frag, vec2 vp, mat4 v, mat4 p) {
	if ((front <= 0.0 && near >= 1.0) || p[3][3] > 0.5) return false;
	vec4 c = p * v * vec4(g3_hole.xyz, 1.0);
	float keep = near;
	if (c.w > 0.1) {
		keep = min(keep, mix(1.0, mix(g3_hole_a.w, 1.0, smoothstep(g3_hole_a.z, 1.0, hole_at(c, frag, vp, p))), front));
	}
	if (keep >= 1.0) return false;
	float s = g3_hole_b.y * max(vp.y, 480.0) / 720.0;
	vec2 q = fract(mat2(vec2(0.7071, -0.7071), vec2(0.7071, 0.7071)) * frag / s) - 0.5;
	return length(q) >= 0.7072 * sqrt(keep); // 남는 점이 자라다 서로 붙음 (인쇄 망점)
}
