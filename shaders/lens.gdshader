shader_type canvas_item;
// What fast motion does to a real eye or lens: blur that streams out from the
// point you're heading for, slight colour split, and dimming at the edges.
uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear;
uniform vec2 focus = vec2(0.5);
uniform float blur = 0.0;
uniform float dim = 0.0;
uniform float slow = 0.0;
uniform float hurt = 0.0;

void fragment() {
	vec2 d = SCREEN_UV - focus;
	vec2 c = SCREEN_UV - 0.5;
	float edge = smoothstep(0.12, 0.75, length(c));
	vec2 stride = d * blur * edge * 0.08;
	float jitter = fract(sin(dot(FRAGCOORD.xy, vec2(12.9898, 78.233))) * 43758.5453);
	vec3 col = vec3(0.0);
	for (int i = 0; i < 12; i++) {
		float t = (float(i) + jitter) / 12.0 - 0.5;
		col += textureLod(screen, SCREEN_UV - stride * t, 0.0).rgb;
	}
	col /= 12.0;
	vec2 split = c * edge * (0.0015 + blur * 0.005);
	col.r = mix(col.r, textureLod(screen, SCREEN_UV + split, 0.0).r, 0.5 - blur * 0.3);
	col.b = mix(col.b, textureLod(screen, SCREEN_UV - split, 0.0).b, 0.5 - blur * 0.3);
	col *= 1.0 - smoothstep(0.3, 0.95, length(c)) * (0.22 + dim);
	// Aiming: colour drains toward the edges so the crosshair holds your eye.
	col = mix(col, vec3(dot(col, vec3(0.3, 0.59, 0.11))) * vec3(0.92, 0.98, 1.06), slow * smoothstep(0.08, 0.55, length(c)) * 0.75);
	// Injured: colour drains and the edges close in red until you recover.
	col = mix(col, vec3(dot(col, vec3(0.3, 0.59, 0.11))), hurt * 0.6);
	col = mix(col, vec3(0.35, 0.03, 0.02), hurt * smoothstep(0.25, 0.8, length(c)) * 0.8);
	COLOR = vec4(col, 1.0);
}
