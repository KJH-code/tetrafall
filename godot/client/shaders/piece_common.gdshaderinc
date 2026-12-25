// 블록 칸 (인쇄 만화): 원색 상자 + 면마다 안쪽 판 (밝은 네모 + 가는 먹 테) + 칸 모서리 먹선. 메시 = G3.print_piece_mesh (UV = 면 안 자리 0~1, UV2.x = 1 윗면 · 0 옆면 · -1 아랫면)
// 점은 면 (UV) 에 붙음 — 칸 간격이 1 이라 이웃 칸·한 칸씩 내려오는 칸과 무늬가 이어짐. 수치 core/print_config.gd BLOCK
#define TOON_CUSTOM
#include "res://shaders/toon_common.gdshaderinc"

uniform float opacity = 1.0;
uniform float edge_px = 1.4; // 면 안쪽 모서리 먹선 (맞닿은 칸 사이는 껍질이 안 보여서). 0 = 없음
uniform vec4 ink_col : source_color = vec4(0.055, 0.039, 0.102, 1.0);
uniform vec4 panel = vec4(0.16, 0.2, 0.12, 0.96); // 안쪽 판 자리 (0.5 = 판 없음) · 윗면·옆면 판 밝아짐 · 옆면 바탕 배율
uniform vec4 panel_line = vec4(1.3, 0.75, 16.0, 40.0); // 판 테 px · 진하기 · 칸 화면 크기 (px) 이 사이에서 나타남

varying float v_kind;
varying flat vec2 v_hole; // 이 칸을 뚫을 정도 · 렌즈 앞이라 남길 비율

void vertex() {
	v_kind = UV2.x;
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_hole = g3_hole.w > 0.0 ? vec2(hole_front(MODEL_MATRIX[3].xyz, MODEL_MATRIX[3].y + 0.5, CAMERA_POSITION_WORLD), hole_near(distance(MODEL_MATRIX[3].xyz, CAMERA_POSITION_WORLD), MODEL_MATRIX[3].y + 0.5, CAMERA_POSITION_WORLD)) : vec2(0.0, 1.0);
}

void fragment() {
	if (hole_cut(v_hole.x, v_hole.y, FRAGCOORD.xy, VIEWPORT_SIZE, VIEW_MATRIX, PROJECTION_MATRIX)) discard;
	vec3 n = pr_facet(dFdx(VERTEX), dFdy(VERTEX), VIEW);
	NORMAL = n;
	vec3 c = albedo.rgb * COLOR.rgb;
	vec2 px = vec2(length(vec2(dFdx(UV.x), dFdy(UV.x))), length(vec2(dFdx(UV.y), dFdy(UV.y)))) + 1e-6; // 화소 하나 = 칸의 몇 배
	float u = pr_px(VIEWPORT_SIZE.y);
	bool top = v_kind > 0.5;
	if (!top) c *= panel.w;
	vec2 e = min(UV, 1.0 - UV);
	vec2 pe = (e - panel.x) / px; // 안쪽 판 테까지 (화소, + = 안쪽)
	float pd = min(pe.x, pe.y);
	float inside = smoothstep(-0.5, 0.5, pd);
	c = mix(c, vec3(1.0), inside * (top ? panel.y : panel.z));
	float cell = 1.0 / max(px.x, px.y) / u; // 이 칸이 화면에서 몇 px (좁은 쪽)
	bool low_side = min(1.0 - UV.x, UV.y) <= min(UV.x, 1.0 - UV.y); // 오른쪽·아래 변은 굵게 — 판이 튀어나와 보임
	float w = panel_line.x * u * (low_side ? 1.6 : 0.5);
	float line = smoothstep(-w - 0.5, -w + 0.5, pd) * (1.0 - smoothstep(0.0, 1.0, pd));
	c = mix(c, ink_col.rgb, line * panel_line.y * smoothstep(panel_line.z, panel_line.w, cell));
	vec2 ee = e / px;
	float edge = edge_px > 0.0 ? 1.0 - smoothstep(edge_px * u - 0.5, edge_px * u + 0.5, min(ee.x, ee.y)) : 0.0;
	c = mix(c, ink_col.rgb, edge);
	v_base = c;
	v_amb = g3_lin(emissive) * emissive_energy;
	g3_hazard(v_wp, (INV_VIEW_MATRIX * vec4(n, 0.0)).xyz, v_base, v_amb);
	v_rho = pr_world_rho(top || v_kind < -0.5 ? UV : vec2(UV.x + UV.y, UV.x - UV.y), pr_surf(VIEWPORT_SIZE.y));
	v_even = max(pr_flat(-VERTEX.z, PROJECTION_MATRIX[1][1]), pr_graze(dot(n, VIEW)));
	ALBEDO = vec3(1.0);
	EMISSION = g3_sun_on > 0.5 ? vec3(0.0) : pr_unlit(v_base, v_amb);
#ifdef TOON_ALPHA
	ALPHA = opacity * COLOR.a;
#endif
}
