// 바닥 판 (인쇄 만화): 두 칸 색 체크 + 칸 줄 (화면 px 굵기) + 낭떠러지 테. 윗면만 무늬, 옆면은 rim 색. 칸 = 게임 x·y 1칸, 점은 바닥에 붙음
shader_type spatial;
#define TOON_CUSTOM
#include "res://shaders/toon_common.gdshaderinc"

uniform vec3 f_a : source_color;
uniform vec3 f_b : source_color;
uniform vec3 f_rim : source_color;
uniform vec4 f_line : source_color; // 칸 줄 색 + 진하기
uniform float f_line_px = 1.6; // 칸 줄 굵기 (px, 720 기준)
uniform vec2 f_field = vec2(0.0); // C7 낭떠러지 테 (world/edge_look.gd): 판 크기 (게임 x·y 칸). 0 이면 끔
uniform vec3 f_edge = vec3(0.0); // 띠 색 (선형)
uniform vec3 f_edge_w = vec3(0.0); // 띠 폭 · 그 안쪽 어두운 선 폭 (칸) · 어두운 선 배율 (선형)

void vertex() {
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	if (g3_hole.w > 0.0 && hole_cut(hole_front(v_wp, v_wp.y, CAMERA_POSITION_WORLD), 1.0, FRAGCOORD.xy, VIEWPORT_SIZE, VIEW_MATRIX, PROJECTION_MATRIX)) discard; // 내가 선로로 내려가 있으면 승강장 윗면이 가림. 발밑 바닥은 안 뚫림 (hole_front)
	vec3 n = pr_facet(dFdx(VERTEX), dFdy(VERTEX), VIEW);
	NORMAL = n;
	vec2 g = vec2(v_wp.x, -v_wp.z); // 게임 x, y
	vec3 c = f_rim;
	if (world_n.y > 0.5) {
		vec2 cell = floor(g);
		c = mod(cell.x + cell.y, 2.0) > 0.5 ? f_b : f_a;
		// 칸 줄: 축마다 화소 굵기로, 줄이 한 화소보다 가늘어지는 먼 곳은 그만큼 옅게
		vec2 fw = vec2(length(vec2(dFdx(g.x), dFdy(g.x))), length(vec2(dFdx(g.y), dFdy(g.y)))) + 1e-6;
		vec2 e = min(fract(g), 1.0 - fract(g)) / fw;
		float w = f_line_px * pr_px(VIEWPORT_SIZE.y) * 0.5;
		vec2 l = (1.0 - smoothstep(vec2(w - 0.5), vec2(w + 0.5), e)) * clamp(0.25 / fw, 0.0, 1.0);
		c = mix(c, f_line.rgb, max(l.x, l.y) * f_line.a);
		if (f_field.x > 0.0) { // 필드 바깥 변: 밝은 띠 + 안쪽 어두운 선 (문턱마다 한 화소만큼 부드럽게 — 먼 변도 선으로 남음)
			float de = min(min(g.x, f_field.x - g.x), min(g.y, f_field.y - g.y));
			float aa = fwidth(de) + 1e-4;
			float ke = 1.0 - smoothstep(f_edge_w.x - aa, f_edge_w.x + aa, de);
			float ki = (1.0 - ke) * (1.0 - smoothstep(f_edge_w.x + f_edge_w.y - aa, f_edge_w.x + f_edge_w.y + aa, de));
			c = mix(c * mix(1.0, f_edge_w.z, ki), g3_srgb(f_edge), ke);
		}
	}
	v_base = c;
	v_amb = vec3(0.0);
	g3_hazard(v_wp, world_n, v_base, v_amb);
	v_rho = pr_world_rho(pr_face(v_wp, world_n), pr_surf(VIEWPORT_SIZE.y));
	v_even = max(pr_flat(-VERTEX.z, PROJECTION_MATRIX[1][1]), pr_graze(dot(n, VIEW)));
	ALBEDO = vec3(1.0);
	EMISSION = g3_sun_on > 0.5 ? vec3(0.0) : pr_unlit(v_base, v_amb);
}
