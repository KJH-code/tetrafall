// 공사장 시멘트 (W2): 회보라 덩어리 — 느린 혹 + 망점 그늘 + 먹선 결 + 자갈. 하얀 반짝임·파도 없음 (물로 읽히면 안 됨). 넣는 곳 world/site_view.gd, 수치 world/site_config.gd CEMENT·MARK·POUR
// 메시 하나에 다 들어 있고 UV2.x 가 무엇인지: 0 표면 · 1 벽의 다음 높이 점선 · 2 눈금자 · 3 단·블록의 다음 높이 점선 (예고 때만) · 4 벽·단에 들러붙은 자국 · 5 펌프카 호스에서 쏟아지는 기둥
shader_type spatial;
render_mode cull_disabled;
#define TOON_CUSTOM
#include "res://shaders/toon_common.gdshaderinc"

uniform sampler2D solid_tex : filter_nearest, repeat_disable; // 표면 높이의 칸이 막혔나 (판 크기 그대로)
uniform vec2 field = vec2(14.0);
uniform float surf = -1.0; // 표면 높이 (= 스냅샷 site.z)
uniform float next_z = 0.6; // 다음에 멈출 높이 (= site.top)
uniform float rod_h = 1.0; // 눈금자 높이 (단단한 벽 높이)
uniform float amp = 0.05; // 출렁임 (칸)
uniform float clock = 0.0; // 기어간 거리
uniform float alarm = 0.0; // 예고 중 1
uniform float blink = 0.0; // 예고 깜빡임 0·1
uniform float pour = 0.0; // 호스에서 쏟아지는 세기
uniform vec4 pour_at = vec4(0.0, 0.0, 8.5, 0.0); // 호스 끝 (게임 x, y, z)
uniform vec4 pour_k = vec4(0.12, 0.2, 0.3, 1.1); // 기둥 반지름 위·아래 · 쌓이는 자리 높이·반지름
uniform vec4 men[8]; // 잠긴 사람: 게임 x, y, 파인 깊이, 세기
uniform vec4 man_k = vec4(0.44, 0.95, 0.12, 0.0); // 파인 자리 반지름 안·밖 · 테두리 높이
uniform vec3 col : source_color;
uniform vec3 col_low : source_color;
uniform vec3 col_high : source_color;
uniform vec3 col_ink : source_color;
uniform vec3 col_stone : source_color;
uniform vec4 mark_calm : source_color;
uniform vec4 mark_warn : source_color;
uniform vec4 paper : source_color;
uniform vec4 look = vec4(0.62, 1.0, 2.6, 0.5); // 덩어리 크기 · 그늘 과장 · 먹선 굵기 (px) · 먹선 자리 문턱
uniform vec4 stone_k = vec4(2.6, 0.34, 0.035, 0.075);
uniform vec4 edge = vec4(2.2, 0.035, 0.1, 0.2); // 닿는 먹선 (px, 칸) · 들러붙은 자국 높이·들쭉날쭉
uniform vec4 dash = vec4(0.34, 0.22, 0.045, 0.13); // 점선 길이·틈 · 굵기 평소·예고
uniform float tick = 0.2;
uniform bool detail = true; // 자갈 (그래픽 낮춤이면 끔)

varying vec2 v_g; // 게임 x, y
varying vec2 v_uv;
varying flat float v_part;

float h21(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float vn(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1.0, 0.0)), f.x), mix(h21(i + vec2(0.0, 1.0)), h21(i + vec2(1.0, 1.0)), f.x), f.y);
}

// 덩어리 0~1: 잡음을 잡음으로 휘어 반죽처럼 접힌 결
float goo(vec2 p) {
	vec2 q = p * look.x + vec2(clock, clock * 0.37);
	vec2 w = vec2(vn(q * 0.8 + 3.1), vn(q * 0.8 + vec2(9.7, 41.0))) - 0.5;
	return vn(q + w * 2.2 + vec2(0.0, clock * 0.5));
}

// 잠긴 사람 둘레가 파이고 테두리가 밀려 올라옴 + 호스 밑에 쌓임
float press(vec2 p) {
	float h = 0.0;
	for (int i = 0; i < 8; i++) {
		if (men[i].w <= 0.01) continue;
		float d = length(p - men[i].xy);
		float k = 1.0 - smoothstep(man_k.x, man_k.y, d);
		float r = (d - man_k.y) / 0.22;
		h += min(men[i].w, 1.0) * (man_k.z * exp(-r * r)) - men[i].z * k;
	}
	if (pour > 0.01) {
		float d = length(p - pour_at.xy) / pour_k.w;
		h += pour * pour_k.z * exp(-d * d * 2.0);
	}
	return h;
}

float solid_d(vec2 g) { // 가장 가까운 막힌 칸까지 (1칸 안에서만 맞음)
	ivec2 c = ivec2(floor(g));
	float d = 1.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			ivec2 q = c + ivec2(x, y);
			if (q.x < 0 || q.y < 0 || q.x >= int(field.x) || q.y >= int(field.y)) continue;
			if (texelFetch(solid_tex, q, 0).r < 0.001) continue;
			d = min(d, length(max(abs(g - vec2(q) - 0.5) - 0.5, 0.0)));
		}
	}
	return d;
}

void vertex() {
	v_part = floor(UV2.x + 0.5);
	v_uv = UV;
	v_g = vec2(VERTEX.x, -VERTEX.z);
	if (v_part < 0.5) {
		VERTEX.y = surf + (goo(v_g) - 0.5) * 2.0 * amp + press(v_g);
	} else if (v_part < 1.5 || (v_part > 2.5 && v_part < 3.5)) {
		VERTEX.y = next_z + (UV.y - 0.5) * dash.w * 2.0;
	} else if (v_part < 2.5) {
		VERTEX.y = UV.y * rod_h;
	} else if (v_part < 4.5) {
		VERTEX.y = surf - 0.3 + UV.y * (0.3 + edge.z + edge.w * 1.5);
	} else {
		// 위는 가늘고 아래는 퍼짐, 덩어리져 흘러내리며 조금 휘청
		float fl = pow(1.0 - UV.y, 3.0);
		float r = mix(pour_k.x, pour_k.y, fl) * pour * (0.7 + 0.75 * vn(vec2(UV.y * 7.0 + clock * 16.0, 2.0)));
		vec2 sway = vec2(sin(UV.y * 7.0 + clock * 13.0), cos(UV.y * 5.0 + clock * 11.0)) * 0.07 * (1.0 - UV.y);
		VERTEX = vec3(pour_at.x + sway.x + NORMAL.x * r, mix(surf - 0.1, pour_at.z, UV.y), -pour_at.y + sway.y + NORMAL.z * r);
	}
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float ink_line(float d_px, float w_px) { // 줄 가운데까지 화소 거리 → 0~1
	return 1.0 - smoothstep(w_px * 0.5 - 0.5, w_px * 0.5 + 0.5, d_px);
}

void fragment() {
	float u = pr_px(VIEWPORT_SIZE.y);
	vec3 n = world_n;
	vec3 c = col;
	bool plain = false; // 빛을 안 받는 칠 (점선)
	if (v_part < 0.5) {
		if (surf < -0.4) discard;
		float g0 = goo(v_g);
		float e = 0.07;
		float h0 = g0 * 0.42 * look.y + press(v_g);
		float hx = goo(v_g + vec2(e, 0.0)) * 0.42 * look.y + press(v_g + vec2(e, 0.0));
		float hy = goo(v_g + vec2(0.0, e)) * 0.42 * look.y + press(v_g + vec2(0.0, e));
		n = normalize(vec3(-(hx - h0) / e, 0.62, (hy - h0) / e));
		c = g0 > 0.63 ? col_high : (g0 < 0.34 ? col_low : col);
		float ink = 0.0;
		// 반죽 결: 높이 줄 몇 개를 토막 내어 붓 자국처럼 (가운데가 굵고 끝이 가늚)
		float f = g0 * 3.4;
		float px = abs(fract(f) - 0.5) / max(fwidth(f), 1e-4);
		float m = vn(v_g * 0.85 + vec2(17.0 + clock * 0.6, 5.0));
		float w = look.z * u * smoothstep(look.w, look.w + 0.3, m);
		if (w > 0.4) ink = max(ink, ink_line(px, w) * clamp(0.35 / max(fwidth(f), 1e-4), 0.0, 1.0));
		// 자갈과 모래알 (시멘트로 읽히게): 가까이서만
		if (detail) {
			float fd = length(vec2(dFdx(v_g.x), dFdy(v_g.x))) + length(vec2(dFdx(v_g.y), dFdy(v_g.y)));
			float near_k = 1.0 - smoothstep(0.015, 0.04, fd);
			if (near_k > 0.0) {
				float a = max(fd * 0.6, 1e-4);
				vec2 at = v_g + vec2(clock * 0.6, clock * 0.25);
				vec2 q = at * stone_k.x;
				vec2 id = floor(q);
				float rnd = h21(id + 7.0);
				if (rnd < stone_k.y) {
					vec2 dv = (q - id - vec2(h21(id + 11.0), h21(id + 23.0)) * 0.5 - 0.25) / stone_k.x;
					float ang = atan(dv.y, dv.x);
					float r = mix(stone_k.z, stone_k.w, h21(id + 31.0)) * (0.85 + 0.22 * sin(ang * 2.0 + rnd * 60.0) + 0.13 * sin(ang * 3.0 + rnd * 97.0));
					float d = length(dv) - r;
					c = mix(c, col_stone, (1.0 - smoothstep(-a, a, d)) * near_k);
					float under = dv.y < 0.25 * r && dv.x > -0.6 * r ? 1.0 : 0.35; // 해 반대쪽 테가 굵게
					ink = max(ink, (1.0 - smoothstep(0.0, a * 1.2, abs(d) - a * under)) * near_k * under);
				}
				q = at * 6.3;
				id = floor(q);
				if (h21(id + 3.0) < 0.4) {
					float d = length((q - id - vec2(h21(id + 41.0), h21(id + 53.0)) * 0.6 - 0.2) / 6.3) - 0.011;
					ink = max(ink, (1.0 - smoothstep(-a, a, d)) * near_k * 0.75);
				}
			}
		}
		// 벽·단·블록에 닿는 곳: 밝은 입술 + 울퉁불퉁한 먹선
		float d = solid_d(v_g);
		if (d < 0.5) {
			float fw = max(fwidth(d), 1e-4);
			float wob = vn(v_g * 3.1 + 5.0);
			if (d < 0.1 + 0.1 * wob) c = col_high;
			ink = max(ink, 1.0 - smoothstep(-fw, fw, d - max(edge.y * (0.5 + wob), fw * edge.x * u * 0.5)));
		}
		// 잠긴 사람 둘레: 몸에 닿는 굵은 테 + 밀려난 자리의 끊긴 테
		for (int i = 0; i < 8; i++) {
			if (men[i].w <= 0.02) continue;
			vec2 b = v_g - men[i].xy;
			float l = length(b);
			if (l > 1.6) continue;
			float a = atan(b.y, b.x);
			float wob = 0.05 * sin(a * 3.0 + clock * 9.0 + men[i].x) + 0.03 * sin(a * 7.0 - clock * 5.0);
			float fw = max(fwidth(l), 1e-4);
			ink = max(ink, 1.0 - smoothstep(-fw, fw, abs(l - 0.36 - wob * 0.5) - 0.035));
			float broken = step(0.0, sin(a * 2.0 + men[i].y * 3.0 + clock * 3.0) + 0.35);
			ink = max(ink, broken * (1.0 - smoothstep(-fw, fw, abs(l - man_k.y - wob - 0.16 * max(men[i].w - 1.0, 0.0)) - max(0.018, fw * u))));
		}
		c = mix(c, col_ink, ink);
	} else if (v_part < 1.5 || (v_part > 2.5 && v_part < 3.5)) {
		if (next_z < 0.0 || (v_part > 2.0 && alarm < 0.5)) discard;
		float s = mod(v_uv.x, dash.x + dash.y);
		float y = abs((v_uv.y - 0.5) * dash.w * 2.0 + (vn(vec2(v_uv.x * 1.7, 3.0)) - 0.5) * 0.02);
		float hh = mix(dash.z, dash.w, alarm) * 0.5;
		if (s > dash.x || y > hh) discard;
		float in_x = min(s, dash.x - s);
		bool rim_ = alarm > 0.5 && (y > hh * 0.62 || in_x < hh * 0.38);
		c = alarm > 0.5 ? (blink > 0.5 ? (rim_ ? paper.rgb : mark_warn.rgb) : (rim_ ? mark_warn.rgb : paper.rgb)) : mark_calm.rgb;
		plain = true;
	} else if (v_part < 2.5) {
		// 측량 자: 한 칸마다 빨강·먹이 번갈고 왼쪽 반에 눈금 토막
		float h = v_wp.y;
		float x = v_uv.x;
		vec3 a = mod(floor(h), 2.0) < 0.5 ? mark_warn.rgb : col_ink;
		bool on = x < 0.5 && mod(floor(h / tick), 2.0) < 0.5;
		c = on ? a : paper.rgb;
		if (alarm > 0.5 && blink > 0.5) c = on ? paper.rgb : mark_warn.rgb;
		float fx = fwidth(x);
		float fh = fwidth(h);
		float b = min(x, 1.0 - x) / max(fx, 1e-4);
		float t = min(abs(fract(h + 0.5) - 0.5) / max(fh, 1e-4), abs(h - rod_h) / max(fh, 1e-4));
		if (min(b, t) < 1.3 * u) c = col_ink;
	} else if (v_part < 4.5) {
		// 들러붙은 자국: 가장자리가 울퉁불퉁한 덩어리, 위쪽에 먹선
		if (surf < 0.02) discard;
		float s = vn(vec2(v_uv.x * 1.9, 11.0)) * 0.7 + vn(vec2(v_uv.x * 5.3, 27.0)) * 0.3;
		float top = surf + edge.z + edge.w * (s * 2.0 - 0.7) + amp * 0.5;
		float over = v_wp.y - top;
		if (over > 0.0) discard;
		float fw = max(fwidth(over), 1e-4);
		c = over > -max(0.02, fw * edge.x * u) ? col_ink : (over > -0.09 ? col_high : col);
	} else {
		if (pour < 0.02) discard;
		n = normalize(vec3(world_n.x, 0.0, world_n.z));
		float f = abs(dot((VIEW_MATRIX * vec4(n, 0.0)).xyz, VIEW));
		float k = vn(vec2(atan(n.z, n.x) * 1.7 + 9.0, v_uv.y * 3.0 + clock * 22.0)); // 흘러내리는 결
		c = k > 0.6 ? col_high : (k < 0.33 ? col_low : col);
		float px = abs(fract(k * 3.0) - 0.5) / max(fwidth(k * 3.0), 1e-4);
		if (f < 0.4 || px < u * 1.1) c = col_ink;
	}
	vec3 vnn = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	NORMAL = vnn;
	v_base = c;
	v_amb = vec3(0.0);
	v_rho = pr_world_rho(pr_face(v_wp, v_part < 0.5 ? vec3(0.0, 1.0, 0.0) : n), pr_surf(VIEWPORT_SIZE.y));
	v_even = max(pr_flat(-VERTEX.z, PROJECTION_MATRIX[1][1]), pr_graze(abs(dot(normalize((VIEW_MATRIX * vec4(world_n, 0.0)).xyz), VIEW))));
	if (plain) { // 점선은 그늘에서도 그 색 그대로
		v_base = vec3(0.0);
		v_amb = g3_lin(c);
	}
	ALBEDO = vec3(1.0);
	EMISSION = g3_sun_on > 0.5 ? vec3(0.0) : pr_unlit(v_base, v_amb);
}
