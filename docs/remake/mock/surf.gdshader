shader_type spatial;
render_mode specular_disabled, cull_back;
uniform vec3 col : source_color = vec3(1.0);
uniform vec3 shade : source_color = vec3(0.3,0.3,0.6);
uniform float mode = 0.0; // 0 인쇄 1 저폴리 2 합침
uniform float dot_px = 6.0;
uniform float dots = 1.0;
uniform float grid = 0.0;
uniform vec3 grid_col : source_color = vec3(0.0);
uniform float stripe = 0.0;
varying vec3 wp; varying vec3 wn;
void vertex(){ wp=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz; }
void fragment(){
  vec3 n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
  if (dot(n, VIEW) < 0.0) n = -n;
  NORMAL = n;
  wn = (INV_VIEW_MATRIX*vec4(n,0.0)).xyz;
  vec3 c = col;
  if (grid > 0.5 && wn.y > 0.5) {
    vec2 g = abs(fract(wp.xz) - 0.5);
    float e = max(g.x,g.y);
    float w = fwidth(e);
    c = mix(c, grid_col, smoothstep(0.485-w, 0.485, e)*0.55);
    float ck = mod(floor(wp.x)+floor(wp.z),2.0);
    c *= mix(1.0,0.94,ck);
  }
  ALBEDO = c;
  if (mode > 0.5 && mode < 1.5) { ALBEDO = c * mix(0.86,1.06, wn.y*0.5+0.5); }
}
void light(){
  float v = max(dot(NORMAL,LIGHT),0.0)*ATTENUATION;
  float m;
  if (mode > 0.5 && mode < 1.5) { m = v*0.95 + 0.0; }
  else {
    float hard = smoothstep(0.42,0.46,v);
    vec2 p = FRAGCOORD.xy; p = mat2(vec2(0.7071,-0.7071),vec2(0.7071,0.7071))*p/dot_px;
    vec2 q = fract(p)-0.5; float d = length(q);
    float base = mode < 0.5 ? 0.17 : 0.10;
    float r = sqrt(max(v*1.1, base))*0.62;
    float dm = 1.0 - smoothstep(r-0.09, r+0.09, d);
    m = max(hard, dm*dots*(mode<0.5?0.85:0.55));
    if (mode > 1.5) { float t = smoothstep(0.10,0.13,v)*0.42; m = max(m, max(t, hard*(0.86+0.14*smoothstep(0.75,0.78,v)))); }
  }
  DIFFUSE_LIGHT += (vec3(1.0)-shade)*m;
}
