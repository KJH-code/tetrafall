// 착지 신호 (인쇄 만화): 떨어질 자리 칸마다 조각 색 망점이 차오름. COLOR.rgb = 색, INSTANCE_CUSTOM.x = 점 반지름 (간격 = 1), .y = 덮는 비율 (먼 곳은 점 대신 이 진하기로 평평하게).
// 점은 칸 (UV) 에 붙음 — 이웃 칸과 이어짐. 계산 world/landing_rim.gd, 수치 core/print_config.gd LAND
shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never;

#include "res://shaders/print_dots.gdshaderinc"

uniform float dot_px = 10.0; // 점 간격 (px, 720 기준)
uniform float alpha = 0.95;

varying flat vec2 v_fill;

void vertex() {
	v_fill = INSTANCE_CUSTOM.xy;
}

void fragment() {
	float rho = pr_world_rho(UV, dot_px * pr_px(VIEWPORT_SIZE.y));
	float a = 1.0 - smoothstep(v_fill.x - pr_dot.z, v_fill.x + pr_dot.z, rho);
	ALBEDO = COLOR.rgb;
	ALPHA = mix(a, v_fill.y, pr_flat(-VERTEX.z, PROJECTION_MATRIX[1][1])) * alpha;
}
