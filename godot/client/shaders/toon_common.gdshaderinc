// 툰 재질 공통 (toon.gdshader 불투명 · toon_alpha.gdshader 투명 이 include) — 인쇄 만화 (docs/remake/design.md 4절).
// 빛: 해 하나. 다 밝은 곳 = 바탕색 × pr_lit, 그늘 = 바탕색 × pr_dark() (보라), 그 사이는 망점 크기로만 (print_dots.gdshaderinc). 하늘빛·해 색·안개·림 빛은 안 씀
// 면은 늘 각지게: 법선을 화면 미분으로 다시 만듦 (꼭짓점 법선은 먹선 껍질·그림자 어긋남에만)
//
// 색 공간 (고도 4.7 Compatibility, drivers/gles3/shaders/scene.glsl 읽음): 셰이더가 내는 ALBEDO·EMISSION 은 sRGB 로 보고 선형으로 바꾼 뒤 빛을 셈하고
// 끝에 sRGB 로 바꿈 (source_color 값은 그대로 sRGB). 그림자 있는 해는 '더하기 패스' 라 바탕 패스 (EMISSION·환경빛) 와 따로 sRGB 로 바꿔 더함
// → 해가 있으면 다 light() 안에서 (ALBEDO = 1, EMISSION = 0) 한 번만 바뀌게. 점 광원은 안 받음

global uniform float g3_sun_on; // 1 = 해 있음 (light() 가 다 그림), 0 = 해 없는 장면 (EMISSION 이 평평한 색)

// 위험에 잠긴 블록 물들임 (JS hazard.js tint: 블록·바닥 재질만, hz_tint 켠 재질). g3_hz = (표면 z, 깊이당 섞기, 닿는 선 띠 세기, 켬)
global uniform vec4 g3_hz;
global uniform vec3 g3_hz_tint; // 선형
global uniform vec3 g3_hz_band; // 선형
global uniform float g3_hz_mode; // 1 = 띠가 빛남 (용암·에너지), 0 = 띠가 어두워짐 (젖음)
uniform bool hz_tint = false;
uniform bool local_light = false; // 제 장면을 가진 몸 (1인칭 팔·초상·대기실 큰 캐릭터, G3.toon_local_light): 가까운 몸 깎기를 안 받음

uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform bool use_tex = false;
uniform vec2 uv_scale = vec2(1.0); // three texture.repeat (figure.js 체크 무늬 FIGURE_PLAID_REPEAT)
uniform bool tex_nearest_mag = false; // three magFilter = NearestFilter (가까이서 크게 볼 때 칸이 또렷하게, 작게 볼 땐 밉맵 그대로)
uniform vec3 emissive : source_color = vec3(0.0);
uniform float emissive_energy = 1.0;
uniform vec3 toon_steps = vec3(0.43137, 0.68627, 1.0); // g3_config.TOON_STEPS
#include "res://shaders/hz_light.gdshaderinc"
#include "res://shaders/print_dots.gdshaderinc"
#include "res://shaders/hole.gdshaderinc"
uniform float dots = 1.0; // 망점 세기 (0 = 그늘이 평평)
uniform bool dot_world = false; // 점을 면에 붙임 (판에 박힌 것). 기본은 물체 원점의 화면 자리
uniform vec2 flash_edge = vec2(0.0); // 1인칭에서 맞은 몸 번쩍 (Y2): 눈에서 이 거리 (칸) [테두리만, 온몸] — 코앞의 몸이 화면을 하얗게 덮지 않게. 0 = 늘 온몸
uniform bool holed = false; // 몸을 가리면 둥글게 뚫림 (hole.gdshaderinc). 맵·날아가는 벽만 — 사람은 near_keep 으로 옅어짐
uniform vec2 flat_two = vec2(0.0); // 점 없는 2단 색 (도시·먼 배경): 빛 받는 면·그늘 면에 곱하는 밝기. x = 0 이면 끔 (망점)
uniform bool use_vertex_color = false;
uniform bool vertex_color_linear = false; // COLOR 가 이미 선형 (world/scenery.gd 꼭짓점 색)
// 피부 조각 (batch.gd: UV2.x = 1 인 정점, 정점 색 재질만): 색을 skin_tint 로 섞고 (a = 섞는 양), 발광은 emissive 대신 skin_emissive (JS render.js bodyMat 효과: 경직 깜빡·발광)
uniform vec3 skin_emissive : source_color = vec3(0.0);
uniform vec4 skin_tint : source_color = vec4(0.0); 
uniform float color_glow = 0.0; // 제 색으로 빛남 (JS 결정·버섯 갓: 발광 += 색 × glow, 인스턴스 색 포함)
// W19 외부 (Blender) 모델: 몸 색 칸을 플레이어 색으로 '곱함' (기본 false = 바꿔 칠함)
uniform bool skin_multiply = false;
// W34 몸 색 칸 마스크 텍스처: 켜면 꼭짓점 UV2.x 대신 알베도와 같은 UV 의 이 그림 (R, 칸 = 1) 이 피부 정도
uniform bool use_skin_mask = false;
uniform sampler2D skin_mask_tex : hint_default_black, filter_linear_mipmap, repeat_disable;
// c8-u3 가까운 몸 깎기: 눈에서 x m 안의 화소는 다 버리고 y m 까지 점점 덜 버림 (디더 — 반투명 아님, 버린 화소는 깊이도 안 씀). y = 0 이면 끔 (기본).
// 1인칭·관전 카메라 바로 앞을 지나는 남의 몸이 화면을 통째로 덮던 것 → 그 화소만 빠져 뒤 (바닥·이름표) 가 보임. 값은 몸 재질에만 (chars/external.gd Ext.look, g3_config NEAR_CUT)
global uniform vec2 g3_near_in; // 1인칭이면 깎는 거리를 [이만큼 (칸) 눈 쪽으로, 폭은 이만큼 배 좁게] — 붙어 선 상대가 비치지 않고 또렷하게 (world/cam_math.gd FIRST.near_in). 보통은 (0, 1)
uniform vec2 near_cut = vec2(0.0);
// c10-fix F1 몸 옅게: 디더로 남길 화소 비율의 상한 (1 = 끔, 기본). 가까운 몸 깎기와 같은 화소 난수에 상한만 얹음 — 어느 화소도 near_cut 만 있을 때보다 더 덮지 않음.
// 관전 따라가기에서 대상을 가리는 남의 몸에만 (chars/body.gd set_see_thru, world/cam_rig.gd). near_cut 이 꺼진 재질 (y = 0) 도 이 값만으로 옅어짐
uniform float near_keep = 1.0;

varying vec3 world_n;
varying vec3 v_wp; // 월드 자리
varying flat vec2 v_org; // 물체 원점의 화면 자리 (-1~1)
varying vec3 v_clip; // 이 점의 화면 자리 (x, y, w)
varying vec3 v_base; // 바탕색 (sRGB)
varying vec3 v_amb; // 선형: 발광 (빛과 상관없는 몫)
varying float v_rho; // 망점 문턱 반지름
varying float v_even; // 1 = 멀어서 점 대신 평평한 색

vec3 g3_lin(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

vec3 g3_srgb(vec3 c) {
	c = max(c, vec3(0.0));
	return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}

// 잠긴 부분은 위험 색으로 섞고 (최종 색 = (1-k) 빛 + k 색 → 바탕·하늘빛 몫을 줄이고 그만큼 더함), 닿는 선 바로 위는 띠. gz = 게임 높이 (고도 월드 y)
void g3_hz_apply(float gz, inout vec3 base, inout vec3 amb) {
	if (g3_hz.w < 0.5) return;
	float d = g3_hz.x - gz;
	if (d > 0.0) {
		float k = clamp(0.35 + d * g3_hz.y, 0.0, 0.85);
		base *= 1.0 - k;
		amb = amb * (1.0 - k) + g3_hz_tint * k;
	} else {
		float hb = (1.0 - smoothstep(0.0, 0.5, -d)) * g3_hz.z;
		if (g3_hz_mode > 0.5) amb += g3_hz_band * hb;
		else { vec3 m = mix(vec3(1.0), g3_hz_band, hb); base *= m; amb *= m; }
	}
}

// 바탕색 (sRGB) 과 발광에 위험 빛·잠긴 물들임을 얹음 — 위험이 없으면 아무 일도 안 함
void g3_hazard(vec3 wp, vec3 wn, inout vec3 base, inout vec3 amb) {
	if (g3_hz_lp.w > 0.0) amb += g3_lin(base) * g3_hz_light(wp, wn);
	if (hz_tint && g3_hz.w > 0.5) {
		vec3 b = g3_lin(base);
		g3_hz_apply(wp.y, b, amb);
		base = g3_srgb(b);
	}
}

// 보이는 쪽을 보는 면 법선 (뷰 공간): dx·dy = 뷰 공간 자리의 화면 미분
vec3 pr_facet(vec3 dx, vec3 dy, vec3 view) {
	vec3 n = normalize(cross(dx, dy));
	return dot(n, view) < 0.0 ? -n : n;
}

// 해가 없는 장면에서만 (light() 가 안 불림): 반쯤 밝은 평평한 색
vec3 pr_unlit(vec3 base, vec3 amb) {
	return min(base * mix(pr_dark(), pr_lit, 0.7), vec3(1.0)) + g3_srgb(amb);
}

// 화소마다 고른 난수 0~1 (interleaved gradient noise) — 가까운 몸 깎기 디더. 4×4 격자 (Bayer) 는 방충망처럼 줄무늬가 보여서 안 씀
float near_ign(vec2 p) {
	return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

// TOON_CUSTOM: 셰이더가 vertex()·fragment() 를 직접 씀 (piece·floor·terrain·bblock) — NORMAL·v_base·v_amb·v_rho·v_even·ALBEDO·EMISSION 을 아래처럼 채우고 light() 는 이것
#ifndef TOON_CUSTOM
void vertex() {
	world_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec4 o = PROJECTION_MATRIX * VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0);
	v_org = o.xy / max(o.w, 0.1);
	v_clip = (PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyw;
#ifdef TOON_DOUBLE
	// c7-fix F4: 엔진은 해 그림자를 받는 자리를 꼭짓점 법선 쪽으로 띄움 (normal bias). 법선이 안쪽을 보는 겹 (구운 갈고리 코트 겉) 을 바깥에서 보면 거꾸로 띄워져
	// 제 그림자에 묻힘 (코트 전체가 검게 가라앉고 사선 줄무늬) → 엔진에 넘기는 꼭짓점 법선만 눈 쪽으로 돌려 둠. 그늘·하늘빛은 안 돌린 world_n 으로 fragment() 가 따로 셈
	if (dot(MODELVIEW_NORMAL_MATRIX * NORMAL, (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz) > 0.0) NORMAL = -NORMAL;
#endif
}

void fragment() {
	// c8-u3 가까운 몸 깎기 (near_cut): 원근 카메라에만 (해 그림자 지도 = 직교 투영엔 안 깎음 — 그림자는 온전히), 제 빛을 가진 몸 (local_light: 1인칭 팔·초상·대기실 큰 캐릭터) 은 빼고
	if (near_cut.y > 0.0 && !local_light && PROJECTION_MATRIX[3][3] < 0.5) {
		float nk = clamp((length(VERTEX) - near_cut.x + g3_near_in.x) / (near_cut.y - near_cut.x) * g3_near_in.y, 0.0, 1.0);
		if (near_ign(FRAGCOORD.xy) >= nk) discard;
	}
	// c10-fix F1 몸 옅게 (near_keep): 같은 화소 난수 — 위 깎기와 합치면 남는 화소 = 난수 < min(nk, near_keep). 같은 조건 (원근 투영 · 제 빛 가진 몸 아님)
	if (near_keep < 1.0 && !local_light && PROJECTION_MATRIX[3][3] < 0.5 && near_ign(FRAGCOORD.xy) >= near_keep) discard;
	if (holed && g3_hole.w > 0.0 && hole_cut(hole_front(v_wp, v_wp.y, CAMERA_POSITION_WORLD), hole_near(length(VERTEX), v_wp.y, CAMERA_POSITION_WORLD), FRAGCOORD.xy, VIEWPORT_SIZE, VIEW_MATRIX, PROJECTION_MATRIX)) discard;
	vec4 c = albedo;
	if (use_tex) {
		vec2 uv = UV * uv_scale;
		if (tex_nearest_mag) {
			vec2 ts = vec2(textureSize(albedo_tex, 0));
			vec2 fw = fwidth(uv * ts);
			if (max(fw.x, fw.y) < 1.0) uv = (floor(uv * ts) + 0.5) / ts; // 확대 중: 글자 칸 가운데를 집음 = 가장 가까운 칸 (선형이라도 한 칸 색)
		}
		c *= texture(albedo_tex, uv);
	}
	float skin_k = 0.0; // 피부 정도 0~1 (꼭짓점 판정은 0/1, 마스크 텍스처는 가장자리 부드럽게)
	if (use_vertex_color) skin_k = use_skin_mask ? smoothstep(0.3, 0.7, texture(skin_mask_tex, UV).r) : step(0.5, UV2.x);
	if (use_vertex_color && !vertex_color_linear) c *= COLOR;
	float sk = skin_tint.a * skin_k;
	c.rgb = skin_multiply ? c.rgb * mix(vec3(1.0), skin_tint.rgb, sk) : mix(c.rgb, skin_tint.rgb, sk);
	if (use_vertex_color && vertex_color_linear) c.rgb = g3_srgb(g3_lin(c.rgb) * COLOR.rgb);
	vec3 n = pr_facet(dFdx(VERTEX), dFdy(VERTEX), VIEW);
	vec3 wn = (INV_VIEW_MATRIX * vec4(n, 0.0)).xyz;
	NORMAL = n;
	v_base = c.rgb;
	v_amb = g3_lin(mix(emissive, skin_emissive, skin_k)) * emissive_energy;
	if (flash_edge.y > 0.0 && !local_light) v_amb *= max(smoothstep(flash_edge.x, flash_edge.y, length(VERTEX)), step(0.62, 1.0 - abs(dot(n, VIEW))));
	if (color_glow > 0.0) v_amb += g3_lin(v_base) * color_glow;
	g3_hazard(v_wp, wn, v_base, v_amb);
	float s = pr_step(VIEWPORT_SIZE.y);
	v_rho = dot_world ? pr_world_rho(pr_face(v_wp, wn), pr_surf(VIEWPORT_SIZE.y)) : pr_screen_rho((v_clip.xy / v_clip.z - v_org) * 0.5 * VIEWPORT_SIZE, s);
	v_even = pr_flat(-VERTEX.z, PROJECTION_MATRIX[1][1]);
	if (dot_world) v_even = max(v_even, pr_graze(dot(n, VIEW)));
	ALBEDO = vec3(1.0);
	EMISSION = g3_sun_on > 0.5 ? vec3(0.0) : pr_unlit(v_base, v_amb);
#ifdef TOON_ALPHA
	ALPHA = c.a; // 투명 재질만 (ALPHA 를 쓰면 고도는 투명으로 보고 그림자를 안 드리움)
#endif
}
#endif

void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		vec3 k;
		if (flat_two.x > 0.0) k = mix(mix(pr_dark(), vec3(1.0), 0.5) * flat_two.y, vec3(flat_two.x), step(pr_tone.x, dot(NORMAL, LIGHT))); // 그늘 면은 그늘 색 쪽으로 반만
		else k = mix(pr_dark(), pr_lit, pr_light(max(dot(NORMAL, LIGHT), 0.0) * ATTENUATION, v_rho, v_even, dots));
		DIFFUSE_LIGHT += g3_lin(min(v_base * k, vec3(1.0))) + v_amb; // 선형 (고도가 sRGB 로)
	}
}
