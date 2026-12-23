// 만화 그림 한 장 (F1, fx/effects.gd 의 MultiMesh 하나): 그림판 (assets/fx/comic.png — R 종이 몫 · G 칸 색 몫 · 나머지 먹 · A 모양) 을 먹·종이·칸 색으로 섞음.
// CUSTOM.xyz = 그림판 자리 (왼쪽 위 u·v, 한 변) · COLOR.rgb = 칸 색 (선형) · COLOR.a = 남은 정도 (1 → 0 이면 망점 구멍이 커지며 사라짐 — 흐려지지 않음)
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

#include "res://shaders/print_dots.gdshaderinc"

uniform sampler2D atlas : filter_linear_mipmap, repeat_disable;
uniform vec3 ink : source_color = vec3(0.055, 0.04, 0.1);
uniform vec3 paper : source_color = vec3(1.0, 0.992, 0.96);
uniform vec2 near_fade = vec2(0.5, 1.4);

varying float dist;

void vertex() {
	UV = INSTANCE_CUSTOM.xy + UV * INSTANCE_CUSTOM.z;
	dist = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

void fragment() {
	vec4 t = texture(atlas, UV);
	float keep = COLOR.a * clamp((dist - near_fade.x) / (near_fade.y - near_fade.x), 0.0, 1.0);
	float rho = pr_screen_rho(FRAGCOORD.xy, pr_step(VIEWPORT_SIZE.y));
	float hole = (1.0 - keep) * 0.8;
	ALBEDO = ink * (1.0 - t.r - t.g) + paper * t.r + COLOR.rgb * t.g;
	ALPHA = t.a * (keep >= 0.999 ? 1.0 : smoothstep(hole - 0.06, hole + 0.06, rho));
}
