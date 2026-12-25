shader_type spatial;
uniform float lit_share = 0.2;
uniform float lit_power = 0.9;
uniform float shop_power = 1.0;
varying vec3 wp;
varying flat vec3 wn;
varying flat vec4 tint;   // wall colour, with the window style in alpha

float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	tint = COLOR;
	wn = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec3 col = tint.rgb;
	ROUGHNESS = 0.9;
	// Weathering, so big walls aren't one flat colour.
	col *= 0.86 + 0.14 * hash(floor(wp.xz * 0.12 + wp.y * 0.07)) * 0.6 + 0.08 * sin(wp.y * 0.21 + wp.x * 0.13 + wp.z * 0.17);
	if (abs(wn.y) > 0.5) {
		col = mix(col, vec3(0.45, 0.42, 0.4), 0.7);
	} else {
		float u = wp.z * wn.x - wp.x * wn.z;   // distance along the wall, whatever way it faces
		// Old buildings get small windows, newer ones wide, tall panes.
		float wide = step(0.63, tint.a);
		vec2 g = vec2(u / mix(2.1 + tint.a * 1.6, 3.4, wide), wp.y / mix(3.3 + tint.a, 3.8, wide));
		vec2 edge0 = mix(vec2(0.2, 0.24), vec2(0.05, 0.12), wide);
		vec2 edge1 = mix(vec2(0.8, 0.82), vec2(0.95, 0.94), wide);
		vec2 f = fract(g);
		vec2 id = floor(g);
		// Fade the pattern out before it gets small enough to shimmer.
		float blur = clamp(max(fwidth(g.x), fwidth(g.y)) * 1.6, 0.0, 1.0);
		vec2 e = fwidth(g) + 0.001;
		float win = smoothstep(edge0.x - e.x, edge0.x + e.x, f.x) * smoothstep(edge1.x + e.x, edge1.x - e.x, f.x)
			* smoothstep(edge0.y - e.y, edge0.y + e.y, f.y) * smoothstep(edge1.y + e.y, edge1.y - e.y, f.y);
		win = mix(win, mix(0.35, 0.7, wide), blur);
		float r = hash(id + round(wn.xz * 3.0));
		float lit = step(1.0 - lit_share, r) * (1.0 - blur * 0.5);
		vec3 glass = mix(vec3(0.13, 0.2, 0.25), vec3(0.3, 0.4, 0.45), r);
		col *= 0.9 + 0.1 * step(0.08, f.y);
		col = mix(col, glass, win);
		// Frame around each window, and a stone band every sixth floor.
		float frame_ = smoothstep(0.14, 0.17, f.x) * smoothstep(0.86, 0.83, f.x) * smoothstep(0.17, 0.2, f.y) * smoothstep(0.89, 0.86, f.y);
		col = mix(col, tint.rgb * 0.6, (frame_ - min(frame_, win)) * (1.0 - blur) * 0.7);
		float band = step(5.0, mod(id.y, 6.0)) * step(0.86, f.y);
		col = mix(col, tint.rgb * 1.2, band * (1.0 - blur));
		// Sun-warmed reflection that strengthens at a glancing angle, like glass.
		float graze = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
		col = mix(col, vec3(0.75, 0.6, 0.48), win * graze * 0.6);
		ROUGHNESS = mix(0.9, 0.12, win);
		SPECULAR = mix(0.4, 0.8, win);
		// Curtain or blind drawn partway down some lit windows.
		float blind = mix(1.0, step(f.y, 0.82 - r * r * 0.4), 1.0 - blur);
		EMISSION = vec3(1.0, 0.6, 0.25) * win * lit * lit_power * mix(0.35, 1.0, blind);
		// Street level: lit shopfronts under coloured awnings.
		if (wp.y < 4.6) {
			float shop = floor(u / 7.0);
			float sx = fract(u / 7.0);
			float h1 = hash(vec2(shop, 3.0 + floor(wn.x * 2.0 + 0.5)));
			vec3 awning = 0.5 + 0.5 * cos(6.2831 * (h1 + vec3(0.0, 0.18, 0.4)));
			float pane = step(0.07, sx) * step(sx, 0.93) * step(0.5, wp.y) * step(wp.y, 3.2);
			float stripe = step(0.5, fract(u * 1.4));
			col = mix(tint.rgb * 0.5, vec3(0.2, 0.17, 0.15), pane);
			float bar = step(0.04, fract(sx * 3.0)) * step(0.05, abs(wp.y - 2.5));
			float goods = 0.35 + 0.65 * hash(vec2(floor(u * 1.8), floor(wp.y * 1.6) + shop));
			float fall_ = mix(0.35, 1.0, smoothstep(0.5, 3.2, wp.y));
			EMISSION = vec3(0.9, 0.5, 0.22) * pane * bar * goods * fall_ * (0.25 + 0.45 * h1) * shop_power;
			if (wp.y > 3.2 && wp.y < 4.2) { col = mix(awning * 0.55, vec3(0.85, 0.8, 0.7), stripe * 0.6); EMISSION = vec3(0.0); }
			ROUGHNESS = mix(0.8, 0.2, pane);
		}
		col *= mix(0.65, 1.0, smoothstep(0.0, 22.0, wp.y));
	}
	ALBEDO = col;
}
