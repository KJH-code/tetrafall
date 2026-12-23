// 망점 (P1): 점 하나의 '문턱 반지름' ρ 를 화소마다 냄 — 밝기에서 정한 점 반지름 r 이 ρ 보다 크면 밝은 점. 수치는 core/print_config.gd DOT (전역 값 pr_*)
//   사람·물건 = pr_screen_rho: 화면에 고른 점, 물체 원점의 화면 자리에 붙임 (몸이 움직이면 점도 같이)
//   바닥·블록 = pr_world_rho: 면 좌표에 붙은 점. 화면 간격이 벌어지면 사이사이에 새 점이 0 부터 자라남 (굵은 격자는 늘 그대로) → 카메라가 움직여도 점이 면 위를 안 미끄러짐
global uniform vec4 pr_dot; // 점 간격 (px, 720 기준) · 반지름 계수 · 가장자리 부드러움 · 최소 화면 높이
global uniform vec4 pr_tone; // 또렷한 경계 아래·위 · 망점 밝기 · 가장 어두운 곳에 남는 밝기
global uniform vec4 pr_fade; // 평평해지기 시작·끝 거리 · tan(기준 시야각 ÷ 2) · 면에 붙은 점의 간격 배율
global uniform vec3 pr_shade; // 그늘 (바탕색에 곱함, sRGB)
global uniform vec3 pr_lit; // 빛 받은 곳 (바탕색에 곱함, sRGB)

// 판에서 읽히게 (V1) — 값은 core/print_config.gd READ 와 같아야 함 (테스트 tests/comic/test_read.gd)
const vec2 PR_SHADE = vec2(1.6, 0.15); // 그늘 색 (pr_shade) 을 이만큼 밝게 · 그다음 흰 쪽으로 (역광에서도 제 색이 남게)
const float PR_V_MIN = 0.3; // 가장 어두운 곳에도 이 밝기만큼 밝은 점 = 그늘 점이 덮는 넓이의 상한
const vec2 PR_GRAZE = vec2(0.2, 0.55); // 면이 눈과 이루는 각 (sin) 이 이 아래면 평평한 색, 위면 점 — 비스듬한 면에서 점이 그물로 뭉치지 않게

float pr_step(float vh) { // 점 간격 (화소)
	return pr_dot.x * max(vh, pr_dot.w) / 720.0;
}

float pr_surf(float vh) { // 면에 붙은 점의 간격 (화소)
	return pr_step(vh) * pr_fade.w;
}

float pr_px(float vh) { // 720 기준 1px 이 몇 화소인가
	return vh / 720.0;
}

float pr_screen_rho(vec2 px, float s) {
	vec2 p = mat2(vec2(0.7071, -0.7071), vec2(0.7071, 0.7071)) * px / s;
	return length(fract(p) - 0.5);
}

// q = 면 좌표 (칸 단위). 축마다 화면 간격이 s ~ 2s 가 되는 2의 거듭제곱 격자를 고르고, 사이 점은 넓이 (f - 1) 배로 자람 → 덮는 넓이가 거리와 상관없이 같음
float pr_world_rho(vec2 q, float s) {
	vec2 dx = dFdx(q);
	vec2 dy = dFdy(q);
	vec2 e = -0.5 * log2(max(dx * dx + dy * dy, 1e-16) * s * s); // 1칸 떨어진 두 줄 사이 화소 ÷ s (비스듬히 눌린 면에서도 줄 간격이 s 아래로 안 뭉개지게 줄에 수직으로 잼)
	vec2 k = floor(e);
	vec2 f = exp2(e - k);
	vec2 p = q * exp2(k);
	vec2 a = (fract(p + 0.5) - 0.5) * f;
	vec2 b = (fract(p) - 0.5) * f;
	a *= a;
	b *= b;
	vec2 g = max(f - 1.0, 1e-4);
	return sqrt(min(min(a.x + a.y, (b.x + a.y) / g.x), min((a.x + b.y) / g.y, (b.x + b.y) / (g.x * g.y))));
}

// 카메라가 돈 만큼 화면 점을 밂 (하늘 = 아주 먼 면이라 이것으로 충분)
vec2 pr_turn(mat4 iv, float fpx, float period) {
	vec3 d = -iv[2].xyz;
	float full = max(round(TAU * fpx / period), 1.0) * period / TAU; // 한 바퀴 돌아도 점이 이어지게
	return vec2(atan(d.x, -d.z) * full, asin(clamp(d.y, -1.0, 1.0)) * fpx);
}

// 축에 맞춘 면의 점 좌표: 윗면은 칸 줄 방향, 옆면은 45도 (칸 하나 옮겨도 무늬가 같음 — 한 칸씩 떨어지는 블록)
vec2 pr_face(vec3 p, vec3 n) {
	vec3 a = abs(n);
	if (a.y > a.x && a.y > a.z) return p.xz;
	vec2 q = a.x > a.z ? p.zy : p.xy;
	return vec2(q.x + q.y, q.x - q.y);
}

// 멀수록 1 (점 대신 평평한 색). 좁은 시야각이면 그만큼 가깝게 침
float pr_flat(float dist, float p11) {
	return smoothstep(pr_fade.x, pr_fade.y, dist / (p11 * pr_fade.z));
}

// 면에 붙은 점: 비스듬히 볼수록 1 (점 대신 평평한 색). facing = 면 법선 · 눈 쪽 (둘 다 단위 길이)
float pr_graze(float facing) {
	return 1.0 - smoothstep(PR_GRAZE.x, PR_GRAZE.y, facing);
}

// 그늘진 곳에 곱하는 색
vec3 pr_dark() {
	return mix(pr_shade * PR_SHADE.x, vec3(1.0), PR_SHADE.y);
}

// 밝기 v (0~1) 인 곳의 빛 몫 0~1. dots = 재질마다 망점 세기
float pr_light(float v, float rho, float flat_k, float dots) {
	float r = pr_dot.y * sqrt(max(v, max(pr_tone.w, PR_V_MIN)));
	float d = 1.0 - smoothstep(r - pr_dot.z, r + pr_dot.z, rho);
	d = mix(d, min(PI * r * r, 1.0), flat_k);
	return max(smoothstep(pr_tone.x, pr_tone.y, v), d * pr_tone.z * dots);
}
