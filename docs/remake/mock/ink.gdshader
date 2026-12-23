shader_type spatial;
render_mode unshaded, cull_front, shadows_disabled;
uniform vec3 ink : source_color = vec3(0.05,0.04,0.1);
uniform float px = 3.0;
void vertex(){
  vec4 c = PROJECTION_MATRIX*MODELVIEW_MATRIX*vec4(VERTEX,1.0);
  vec3 nn = normalize((MODELVIEW_MATRIX*vec4(normalize(VERTEX),0.0)).xyz);
  vec2 d = normalize((PROJECTION_MATRIX*vec4(nn,0.0)).xy + vec2(1e-5));
  c.xy += d*px*2.0/VIEWPORT_SIZE*c.w;
  POSITION = c;
}
void fragment(){ ALBEDO = ink; }
