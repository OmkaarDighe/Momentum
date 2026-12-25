shader_type sky;
uniform vec4 low : source_color;
uniform vec4 high : source_color;
uniform vec4 glow : source_color;
uniform vec4 cloud_dark : source_color;
uniform vec4 cloud_lit : source_color;
uniform float disc = 5.0;
uniform float stars = 0.0;
// Late sun and lit cloud. No TIME here: a still sky only has to render once.
float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) { s += noise(p) * a; p = p * 2.03 + 7.1; a *= 0.5; }
	return s;
}
void sky() {
	vec3 d = EYEDIR;
	float up = max(d.y, 0.0);
	vec3 col = mix(low.rgb, high.rgb, pow(up, 0.45));
	float sun = max(dot(d, LIGHT0_DIRECTION), 0.0);
	col += glow.rgb * (pow(sun, 8.0) * 0.35 + pow(sun, 90.0) * 0.6) * mix(1.0, 0.3, stars);
	vec2 cell = vec2(atan(d.x, d.z) * 60.0, d.y * 90.0);
	float star = step(0.985, hash(floor(cell) + 200.0)) * smoothstep(0.22, 0.05, length(fract(cell) - 0.5));
	col += vec3(0.8, 0.85, 1.0) * star * stars * smoothstep(0.05, 0.4, d.y);
	// Sun, or a larger, dimmer moon at night.
	float size = mix(0.9993, 0.9988, stars);
	col += mix(vec3(1.0, 0.8, 0.52), vec3(0.8, 0.88, 1.0), stars) * disc * smoothstep(size, size + 0.0003, sun);
	if (d.y > 0.02) {
		vec2 p = d.xz / (d.y + 0.12) * 1.3;
		float c = smoothstep(0.46, 0.78, fbm(p));
		float lit = clamp(0.5 + (fbm(p) - fbm(p + LIGHT0_DIRECTION.xz * 0.25)) * 2.6, 0.0, 1.0);
		vec3 cloud = mix(cloud_dark.rgb, cloud_lit.rgb, lit) + glow.rgb * pow(sun, 6.0) * 0.4;
		col = mix(col, cloud, c * 0.85 * smoothstep(0.02, 0.2, d.y));
	}
	COLOR = mix(col, low.rgb * 0.4, smoothstep(0.0, -0.2, d.y));
}
