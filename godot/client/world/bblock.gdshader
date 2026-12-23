// 건축가 블록 판자·쇠: 인쇄 망점 빛 (shaders/toon_common.gdshaderinc) + 칸마다 금·하얀 번쩍.
// MultiMesh INSTANCE_CUSTOM.x = 금 0~1 (금 무늬 가리개에서 밝기 < 금 인 곳을 어둡게), .y = 번쩍 (발광으로 더함). 띠·빛 판은 인스턴스 색 (COLOR)
shader_type spatial;
render_mode diffuse_lambert, specular_disabled;
#define TOON_CUSTOM
#include "res://shaders/toon_common.gdshaderinc"

const vec2 FACE_UV = vec2(3.0, 2.0); // 고도 BoxMesh 는 면 6개가 3×2 로 나눠 가짐 → 면마다 텍스처 한 장 (three BoxGeometry 처럼)
uniform sampler2D crack_tex : filter_linear, repeat_enable;
uniform bool use_crack = false;
uniform bool unlit = false; // 빛 판 (MeshBasicMaterial)

varying vec2 v_cf;

void vertex() {
	world_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_cf = INSTANCE_CUSTOM.xy;
}

void fragment() {
	vec4 c = albedo;
	if (use_tex) c *= texture(albedo_tex, UV * FACE_UV);
	if (use_vertex_color) c *= COLOR;
	if (use_crack && texture(crack_tex, UV * FACE_UV).r < v_cf.x * 0.97) c.rgb *= 0.5; // 0.97: 바탕 (흰 1.0) 은 금이 다 퍼져도 안 어두워짐
	NORMAL = pr_facet(dFdx(VERTEX), dFdy(VERTEX), VIEW);
	v_base = c.rgb;
	v_amb = vec3(v_cf.y);
	g3_hazard(v_wp, world_n, v_base, v_amb);
	v_rho = pr_world_rho(pr_face(v_wp, world_n), pr_surf(VIEWPORT_SIZE.y));
	v_even = pr_flat(-VERTEX.z, PROJECTION_MATRIX[1][1]);
	if (unlit) { // 빛 판: light() 몫을 0 으로, 색은 EMISSION
		v_base = vec3(0.0);
		v_amb = vec3(0.0);
	}
	ALBEDO = unlit ? vec3(0.0) : vec3(1.0);
	EMISSION = unlit ? c.rgb : (g3_sun_on > 0.5 ? vec3(0.0) : pr_unlit(v_base, v_amb));
}
