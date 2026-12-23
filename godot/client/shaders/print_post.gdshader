// 인쇄 후처리: 화면 한 장에 색 어긋남 (빨강·파랑 판이 가장자리로 갈수록 밀림) + 멈춘 종이 알갱이. 넣는 곳 world/print_post.gd, 수치 core/print_config.gd POST
shader_type canvas_item;

uniform sampler2D scr : hint_screen_texture, repeat_disable, filter_linear;
uniform float mis = 2.6; // 어긋남 (px, 720 기준)
uniform vec2 spread = vec2(0.35, 1.8); // 가운데 배율 · 가장자리로 더하는 배율
uniform float grain = 0.04;
uniform float grain_px = 1.5;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 c = SCREEN_UV - 0.5;
	float u = 1.0 / (SCREEN_PIXEL_SIZE.y * 720.0); // 720 기준 1px = 몇 화소
	vec2 k = mis * (spread.x + spread.y * dot(c, c)) * vec2(1.0, 0.4) * u * SCREEN_PIXEL_SIZE;
	vec3 a = vec3(texture(scr, SCREEN_UV + k).r, texture(scr, SCREEN_UV).g, texture(scr, SCREEN_UV - k).b);
	COLOR = vec4(a + (hash(floor(FRAGCOORD.xy / (grain_px * u))) - 0.5) * grain, 1.0);
}
