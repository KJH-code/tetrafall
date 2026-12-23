// 하늘 구 (인쇄 만화): 노랑 바탕에 위로 갈수록 커지는 주황 망점. 화면에 고른 점이되 카메라가 돈 만큼 밀어서 하늘에 붙어 보임. 수치 core/print_config.gd SKY_LOOK (G3 가 넣음)
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, shadows_disabled;

#include "res://shaders/print_dots.gdshaderinc"

uniform vec3 base_col : source_color = vec3(1.0, 0.847, 0.29);
uniform vec3 dot_col : source_color = vec3(1.0, 0.541, 0.169);
uniform float dot_px = 13.0; // 점 간격 (px, 720 기준)
uniform vec4 dot_h = vec4(1.6, 0.02, 0.95, 0.78); // 높이 배율 · 점이 커지기 시작·끝 · 가장 큰 반지름
uniform float dot_aa = 0.05;

varying vec3 v_dir;

void vertex() {
	v_dir = VERTEX;
	// 늘 카메라를 따라다니고 가장 멀리 (큰 판·먼 관전에서도 잘리지 않게)
	POSITION = PROJECTION_MATRIX * vec4((VIEW_MATRIX * vec4(VERTEX, 0.0)).xyz, 1.0);
}

void fragment() {
	float h = clamp(normalize(v_dir).y * dot_h.x, 0.0, 1.0);
	float s = dot_px * pr_px(VIEWPORT_SIZE.y);
	vec2 turn = pr_turn(INV_VIEW_MATRIX, PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y * 0.5, s * 1.41421356);
	float r = smoothstep(dot_h.y, dot_h.z, h) * dot_h.w;
	float d = pr_screen_rho((SCREEN_UV - 0.5) * vec2(1.0, -1.0) * VIEWPORT_SIZE + turn, s);
	ALBEDO = mix(base_col, dot_col, 1.0 - smoothstep(r - dot_aa, r + dot_aa, d));
}
