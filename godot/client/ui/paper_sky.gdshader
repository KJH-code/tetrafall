// 메뉴·대기실 뒤 그림 (world/roof_stage.gd 가 없을 때 화면 가득): 노랑 바탕 + 위로 갈수록 커지는 주황 망점, 도시 덩어리, 크림색 옥상 바닥 (줄눈)
shader_type canvas_item;
uniform vec3 base : source_color; uniform vec3 dotc : source_color; uniform vec3 city : source_color; uniform vec3 city2 : source_color;
uniform vec3 win : source_color; uniform vec3 floor_c : source_color; uniform vec3 line_c : source_color; uniform vec3 ink : source_color;
uniform vec2 px = vec2(1280.0, 720.0); // 칸 크기 (UI px)
uniform float horizon = 0.70;
uniform float step_px = 13.0;

float rnd(float n) { return fract(sin(n * 91.345) * 43758.5453); }

// 건물 줄: 칸 폭 w, 높이 h0~h1 (화면 높이 배), 테 굵기 e px. 0 없음 · 1 먹 테 · 2 벽 · 3 창
float row(vec2 p, float w, float h0, float h1, float e, float s, float windows) {
	float i = floor(p.x / w); float h = mix(h0, h1, rnd(i + s)) * px.y; float x = p.x - i * w; float y = horizon * px.y - p.y;
	if (y < 0.0 || y > h || rnd(i * 3.1 + s) < 0.12) return 0.0;
	if (x < e || w - x < e || h - y < e) return 1.0;
	vec2 g = vec2(x, h - y) / vec2(w * 0.24, 38.0); vec2 f = fract(g);
	if (windows > 0.5 && g.x > 0.5 && g.x < 3.6 && g.y > 0.6 && rnd(floor(g.x) * 7.0 + floor(g.y) * 3.0 + i + s) > 0.55 && f.x > 0.25 && f.x < 0.8 && f.y > 0.3 && f.y < 0.7) return 3.0;
	return 2.0;
}

float dots(vec2 p, float step_v, float r) {
	p = mat2(vec2(0.7071, -0.7071), vec2(0.7071, 0.7071)) * p / step_v;
	float d = length(fract(p) - 0.5); float a = fwidth(p.x) * 1.2;
	return 1.0 - smoothstep(r - a, r + a, d);
}

void fragment() {
	vec2 p = UV * px; float hy = horizon * px.y;
	vec3 c = mix(base, dotc, dots(p, step_px, clamp((hy - p.y) / hy, 0.0, 1.0) * 0.72));
	float a = row(p + vec2(40.0, 0.0), 150.0, 0.20, 0.36, 2.0, 5.0, 0.0);
	if (a > 0.5) c = a < 1.5 ? ink : mix(city2, ink, 0.35 * dots(p, 6.5, 0.30));
	float b = row(p, 216.0, 0.22, 0.52, 3.0, 2.0, 1.0);
	if (b > 0.5) c = b < 1.5 ? ink : (b > 2.5 ? win : mix(city, ink, 0.45 * dots(p, 6.5, 0.18 + 0.3 * step(0.55, fract(p.x / 216.0)))));
	if (p.y > hy) {
		float z = (p.y - hy) / (px.y - hy); float q = 1.0 / (z * 0.9 + 0.1); // 원근 줄눈
		vec2 g = vec2((UV.x - 0.42) * q * 3.4, q * 2.2); vec2 f = abs(fract(g) - 0.5); vec2 w = fwidth(g);
		float l = max(1.0 - smoothstep(0.0, w.x * 1.6, 0.5 - f.x), 1.0 - smoothstep(0.0, w.y * 1.6, 0.5 - f.y));
		c = mix(floor_c, line_c, l * smoothstep(0.0, 0.12, z));
		if (p.y - hy < 4.0) c = ink;
	}
	COLOR = vec4(c, 1.0);
}
