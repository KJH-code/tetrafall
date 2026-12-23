// 테마 지형 블록 (숨긴 옛 맵 7개): 모서리 깎임·높낮이·윗면/옆면 색·칸 줄·낭떠러지 테만, 빛은 인쇄 망점 (toon_common). 잡음 무늬·빛나는 결은 뺌 (P1)
// MultiMesh 칸마다 INSTANCE_CUSTOM = (이웃 빈 방향 비트, 그늘 비트, 윗면 높낮이, 0) — block_style.gd cell_looks. 메시 = 1×1×1 상자 (g3.gd terrain_mesh)
// 계산은 게임 좌표 (x, y, z위) 로 (JS 와 같은 식): 고도 → 게임 g(), 게임 → 고도 gd() (core/coords.gd 와 같음). 색 값은 전부 선형 (g3.gd 가 바꿔 넣음)
shader_type spatial;
render_mode cull_back;
#define TOON_CUSTOM
#include "res://shaders/toon_common.gdshaderinc"

uniform vec3 tf_top; uniform vec3 tf_side; uniform vec3 tf_rim;
uniform vec3 tf_tint0; uniform vec3 tf_tint1; uniform vec3 tf_tint2; uniform vec3 tf_glow;
uniform float tf_disp; uniform vec2 tf_chamfer; uniform float tf_step;
uniform vec2 tf_blotch; uniform float tf_edge; uniform vec2 tf_height; uniform float tf_vein; uniform float tf_vein_scale;
uniform float tf_mottle; uniform float tf_wear; uniform float tf_top_lift = 1.0;
uniform vec2 tf_grid; uniform float tf_lip; uniform vec2 tf_strata; uniform vec4 tf_brick; uniform float tf_sheen;
uniform float tf_side_shade = 1.0; uniform float tf_ao; uniform float tf_hi; uniform float tf_self;
uniform vec2 tf_field = vec2(0.0); // C7 낭떠러지 테 (world/edge_look.gd, 바닥 판 floor.gdshader 와 같은 띠): 판 크기 (칸). 0 이면 끔 = 예전 화소
uniform vec3 tf_field_edge = vec3(0.0); // 띠 색 (선형)
uniform vec3 tf_field_w = vec3(0.0); // 띠 폭 · 그 안쪽 어두운 선 폭 (칸) · 어두운 선 배율 (선형)

varying vec3 v_w; varying vec3 v_cell; varying float v_open; varying float v_ao; varying float v_lift;
varying vec2 v_flat; // 깎기·흔들기 전 자리 (게임 x·y) — 낭떠러지 테는 이걸로 재서 깎인 윗면 가장자리에도 같은 폭으로 놓임

vec3 g(vec3 v) { return vec3(v.x, -v.z, v.y); }
vec3 gd(vec3 v) { return vec3(v.x, v.z, -v.y); }

float tf_hash(vec3 p) { p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
float tf_noise(vec3 x) {
	vec3 i = floor(x); vec3 f = fract(x); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(tf_hash(i), tf_hash(i + vec3(1,0,0)), f.x), mix(tf_hash(i + vec3(0,1,0)), tf_hash(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(tf_hash(i + vec3(0,0,1)), tf_hash(i + vec3(1,0,1)), f.x), mix(tf_hash(i + vec3(0,1,1)), tf_hash(i + vec3(1,1,1)), f.x), f.y), f.z);
}
float tf_bit(float m, float b) { return mod(floor(m / b + 0.001), 2.0); }

void vertex() {
	vec3 cell = g((MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz);
	vec3 position = g(VERTEX);
	vec3 tr = position;
	float open = INSTANCE_CUSTOM.r;
	v_cell = cell; v_open = open; v_ao = INSTANCE_CUSTOM.g; v_lift = INSTANCE_CUSTOM.b * tf_step;
	vec3 w0 = cell + position;
	v_flat = w0.xy;
	vec3 ex = vec3(0.0);
	if (position.x > 0.49) ex.x = tf_bit(open, 1.0); else if (position.x < -0.49) ex.x = -tf_bit(open, 2.0);
	if (position.y > 0.49) ex.y = tf_bit(open, 4.0); else if (position.y < -0.49) ex.y = -tf_bit(open, 8.0);
	if (position.z > 0.49) ex.z = tf_bit(open, 16.0); else if (position.z < -0.49) ex.z = -tf_bit(open, 32.0);
	float n_ex = abs(ex.x) + abs(ex.y) + abs(ex.z);
	float open_n = tf_bit(open, 1.0) + tf_bit(open, 2.0) + tf_bit(open, 4.0) + tf_bit(open, 8.0);
	float ch = mix(tf_chamfer.x, tf_chamfer.y, tf_hash(floor(w0 * 2.0 + 0.5) + 3.1)) * (1.0 + 0.25 * open_n);
	if (n_ex > 1.5) tr -= ex * ch;
	if (position.z > 0.49 && tf_bit(open, 16.0) > 0.5) tr.z += v_lift;
	vec3 q = w0 * 1.9;
	tr += (vec3(tf_noise(q), tf_noise(q + 19.7), tf_noise(q + 41.3)) - 0.5) * tf_disp * vec3(1.0, 1.0, 0.6);
	v_w = cell + tr;
	VERTEX = gd(tr);
}

void fragment() {
	vec3 n = normalize(cross(dFdx(v_w), dFdy(v_w)));
	if (dot(n, g(CAMERA_POSITION_WORLD) - v_w) < 0.0) n = -n; // 화면 미분 방향과 상관없이 카메라 쪽
	float up = smoothstep(0.55, 0.85, n.z);
	vec3 base = mix(tf_side * tf_side_shade, tf_top * tf_top_lift, up);
	base *= mix(tf_height.x, 1.0, clamp(v_w.z / tf_height.y, 0.0, 1.0));
	if (up > 0.5) {
		vec2 gg = abs(v_w.xy - floor(v_w.xy + 0.5));
		float gw = min(gg.x, gg.y); float aa = fwidth(gw) + 1e-4;
		base *= 1.0 - tf_grid.x * clamp(1.5 - 0.5 * aa / tf_grid.y, 0.0, 1.0) * (1.0 - smoothstep(tf_grid.y - aa, tf_grid.y + aa, gw));
	}
	if (up > 0.5 && tf_field.x > 0.0) { // 필드 바깥 변에 닿은 칸의 윗면: 변에서 폭 안쪽은 밝은 띠, 그 안쪽은 어두운 선 (안쪽 칸은 변까지 1칸 넘어 그대로)
		float de = min(min(v_flat.x, tf_field.x - v_flat.x), min(v_flat.y, tf_field.y - v_flat.y));
		float aa = fwidth(de) + 1e-4;
		float ke = 1.0 - smoothstep(tf_field_w.x - aa, tf_field_w.x + aa, de);
		float ki = (1.0 - ke) * (1.0 - smoothstep(tf_field_w.x + tf_field_w.y - aa, tf_field_w.x + tf_field_w.y + aa, de));
		base = mix(base * mix(1.0, tf_field_w.z, ki), tf_field_edge, ke);
	}
	vec3 wn = gd(n);
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	vec3 wp = gd(v_w);
	v_base = g3_srgb(base);
	v_amb = vec3(0.0);
	g3_hazard(wp, wn, v_base, v_amb);
	v_rho = pr_world_rho(pr_face(wp, wn), pr_surf(VIEWPORT_SIZE.y));
	v_even = max(pr_flat(-VERTEX.z, PROJECTION_MATRIX[1][1]), pr_graze(dot(NORMAL, VIEW)));
	ALBEDO = vec3(1.0);
	EMISSION = g3_sun_on > 0.5 ? vec3(0.0) : pr_unlit(v_base, v_amb);
}
