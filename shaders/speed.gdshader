shader_type canvas_item;
uniform float amount = 0.0;
float hash(float n) { return fract(sin(n * 91.345) * 47453.5453); }
void fragment() {
	vec2 p = (UV - 0.5) * vec2(1.78, 1.0);
	float a = (atan(p.y, p.x) / 6.2831 + 0.5) * 140.0;
	float id = floor(a);
	float r = length(p);
	float seed = hash(id + floor(TIME * 14.0) * 17.0);
	float streak = step(0.86, seed) * smoothstep(0.5, 0.0, abs(fract(a) - 0.5));
	float start = 0.62 + hash(id * 3.1) * 0.25;
	COLOR = vec4(1.0, 0.96, 0.88, streak * smoothstep(start, start + 0.35, r) * amount * 0.4);
}
