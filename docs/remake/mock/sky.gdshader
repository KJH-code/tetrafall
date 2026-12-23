shader_type sky;
uniform vec3 top : source_color; uniform vec3 hor : source_color; uniform vec3 dotc : source_color; uniform float mode = 0.0;
void sky(){
  float h = clamp(EYEDIR.y*1.6,0.0,1.0);
  vec3 c = mix(hor, top, smoothstep(0.0,0.7,h));
  if (mode < 0.5 || mode > 1.5) {
    c = hor;
    vec2 p = FRAGCOORD.xy; p = mat2(vec2(0.7071,-0.7071),vec2(0.7071,0.7071))*p/(mode<0.5?13.0:16.0);
    float d = length(fract(p)-0.5);
    float r = smoothstep(0.02,0.95,h)*0.78;
    c = mix(c, dotc, 1.0-smoothstep(r-0.05,r+0.05,d));
  }
  COLOR = c;
}
