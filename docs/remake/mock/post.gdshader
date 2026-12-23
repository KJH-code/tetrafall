shader_type canvas_item;
uniform sampler2D scr : hint_screen_texture, repeat_disable, filter_linear;
uniform float mis = 2.0; uniform float grain = 0.05;
float h(vec2 p){ return fract(sin(dot(p,vec2(12.9898,78.233)))*43758.5453); }
void fragment(){
  vec2 px = SCREEN_PIXEL_SIZE; vec2 c = SCREEN_UV-0.5; float k = mis*(0.35+1.8*dot(c,c));
  vec3 a; a.r = texture(scr,SCREEN_UV+vec2(k,0.4*k)*px).r; a.g = texture(scr,SCREEN_UV).g; a.b = texture(scr,SCREEN_UV-vec2(k,0.4*k)*px).b;
  a += (h(floor(FRAGCOORD.xy/1.5))-0.5)*grain;
  COLOR = vec4(a,1.0);
}
