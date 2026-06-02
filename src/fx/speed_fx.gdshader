shader_type canvas_item;

// Phase 16: "sense of speed" post-process. Radial (zoom) blur + chromatic aberration + faint
// radial speed-line streaks, all scaled by `intensity` (0 = identity passthrough, set from the
// car's speed). Drawn on a full-screen ColorRect that samples the rendered frame.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform float aberration : hint_range(0.0, 20.0) = 7.0;
uniform float blur_strength : hint_range(0.0, 1.0) = 0.6;
uniform float streak_strength : hint_range(0.0, 1.0) = 0.18;

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 dir = uv - vec2(0.5);          // from screen centre
	float edge = clamp(length(dir) * 1.4, 0.0, 1.0);  // ~0 centre .. ~1 corner
	float amt = intensity;

	vec3 col = texture(screen_tex, uv).rgb;
	if (amt > 0.001) {
		// Radial (zoom) blur — average samples stepping toward the centre, stronger at edges.
		float blur = blur_strength * amt * edge;
		const int SAMPLES = 6;
		for (int i = 1; i <= SAMPLES; i++) {
			float t = float(i) / float(SAMPLES);
			col += texture(screen_tex, uv - dir * blur * t * 0.12).rgb;
		}
		col /= float(SAMPLES + 1);

		// Chromatic aberration — split R/B along the radial direction, growing toward the edges.
		vec2 ca = dir * (aberration * amt * 0.0025);
		float r = texture(screen_tex, uv + ca).r;
		float b = texture(screen_tex, uv - ca).b;
		col.r = mix(col.r, r, amt);
		col.b = mix(col.b, b, amt);

		// Speed-line streaks radiating from the centre, only near the edges.
		float ang = atan(dir.y, dir.x);
		float streak = pow(sin(ang * 90.0) * 0.5 + 0.5, 10.0);
		col += vec3(streak * smoothstep(0.45, 1.0, edge) * amt * streak_strength);
	}
	COLOR = vec4(col, 1.0);
}
