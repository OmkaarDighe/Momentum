shader_type spatial;
uniform float lamps = 0.0;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(0.0, 1.0, fract(p));
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float wave(float t, float a, float k, float b, float l, float c, float m) {
	float s = sin(t * m);
	return a * (1.0 - cos(t * k)) + b * (1.0 - cos(t * l)) + c * s * s * s;
}
// The street plan's bend. Must match to_grid() in city.gd.
vec2 to_grid(vec2 p) {
	float x = p.x - 32.0;
	return vec2(
		p.x + wave(p.y, 22.0, 0.0137, 5.0, 0.031, 6.0, 0.019) + 10.0 * (1.0 - cos(x * 0.02)),
		p.y + wave(x, 19.0, 0.0121, 6.0, 0.027, -6.0, 0.0173) + 9.0 * (1.0 - cos(p.y * 0.0217)));
}
void fragment() {
	vec2 g = to_grid(wp.xz);
	// Streets run along the cell borders, 32 m either side of each block centre.
	vec2 s = abs(mod(g, 64.0) - 32.0);
	vec3 col = vec3(0.2, 0.2, 0.23);
	vec2 w = fwidth(g) + 0.02;
	float cross_ = step(s.x, 9.5) * step(s.y, 9.5);
	vec2 line = smoothstep(vec2(0.15) + w, vec2(0.15), s);
	vec2 dash_ = step(vec2(0.5), fract(g.yx / 6.0));
	float m = max(line.x * dash_.x * step(9.5, s.y), line.y * dash_.y * step(9.5, s.x)) * (1.0 - cross_);
	vec2 band = step(vec2(10.0), s) * step(s, vec2(13.0));
	float zebra = max(band.x * step(s.y, 8.0) * step(0.5, fract(g.y / 1.6)), band.y * step(s.x, 8.0) * step(0.5, fract(g.x / 1.6)));
	float fade = clamp(1.0 - max(w.x, w.y) * 1.2, 0.0, 1.0);
	col = mix(col, vec3(0.85, 0.8, 0.68), max(m, zebra * 0.7) * fade);
	// Worn, patched asphalt with damp areas that catch the sky.
	float wear = noise(wp.xz * 0.35) * 0.6 + noise(wp.xz * 1.7) * 0.4;
	col *= 0.78 + 0.4 * wear;
	float damp = smoothstep(0.55, 0.75, noise(wp.xz * 0.11 + 9.0));
	ALBEDO = col * mix(1.0, 0.6, damp);
	ROUGHNESS = mix(0.95, 0.18, damp);
	// Pools of lamplight, painted on: real lights for every lamp would cost far too much.
	vec2 c = abs(mod(g + 32.0, 64.0) - 32.0);
	vec2 a = c - vec2(23.8, 7.5);
	vec2 b = c - vec2(23.8, 22.0);
	EMISSION = vec3(1.0, 0.66, 0.32) * (col + 0.06) * lamps * (exp(-dot(a, a) / 22.0) + exp(-dot(b, b) / 22.0)) * 1.6;
}
