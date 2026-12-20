// Rain squall seen from above: a soft grey veil of rain with moving streaks and darker cores.
// Drawn on a flat quad high over the sea (mode 0) or on the open cylinder curtain round it (mode 1).
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, fog_disabled;

uniform vec4 tint : source_color = vec4(0.56, 0.6, 0.64, 1.0);
uniform float strength = 0.62;     // the veil's alpha at the core
uniform float fade = 1.0;          // the squall building or dying away (0..1)
uniform float seed = 0.0;
uniform int mode = 0;              // 0 veil (top), 1 curtain (side)
uniform vec2 drift = vec2(0.0);    // wind, for the streaks

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
float fbm(vec2 p) {
	float v = 0.0, a = 0.5;
	for (int k = 0; k < 4; k++) { v += a * noise(p); p *= 2.03; a *= 0.5; }
	return v;
}

void fragment() {
	float t = TIME;
	if (mode == 0) {
		vec2 c = UV * 2.0 - 1.0;
		float d = length(c);
		// ragged edge: the outline wobbles with slow noise
		// lobed, ragged outline: warp the circle with slow noise so no two squalls are alike
		vec2 wq = c + 0.35 * vec2(fbm(c * 1.3 + seed), fbm(c * 1.3 + seed + 7.7)) - 0.17;
		float dw = length(wq);
		float edge = 0.55 + 0.45 * fbm(wq * 2.0 + seed * 1.7 + drift * t * 0.002);
		float body = 1.0 - smoothstep(edge * 0.25, edge, dw);
		body *= body;
		float cells = fbm(c * 3.5 + vec2(seed * 3.1, seed) - drift * t * 0.004);
		// fine rain streaks sliding across, slanted with the wind
		vec2 sp = c * 70.0 + drift * t * 0.08;
		float streak = smoothstep(0.55, 0.95, noise(vec2(sp.x * 0.35 + sp.y, sp.y * 4.0 + t * 3.0)));
		float a = body * (0.55 + 0.45 * cells) * strength * fade;
		a = clamp(a + streak * body * 0.08 * fade, 0.0, 0.92);
		ALBEDO = tint.rgb * (0.86 + 0.24 * cells) - streak * 0.05;
		ALPHA = a;
	} else {
		// the curtain: vertical falling streaks, thinning towards the top and the cloud base
		float u = UV.x * 120.0 + seed * 17.0;
		float fall = UV.y * 9.0 - t * 2.6;
		float s = smoothstep(0.35, 0.9, noise(vec2(u, fall)));
		float h = smoothstep(0.0, 0.25, UV.y) * (1.0 - smoothstep(0.75, 1.0, UV.y));
		// seen from above the curtain is edge-on: let it vanish so it does not draw a rim
		float facing = abs(dot(NORMAL, VIEW));
		float a = (0.35 + 0.45 * s) * h * strength * 0.75 * fade * smoothstep(0.5, 0.9, facing);
		ALBEDO = tint.rgb * (0.9 + 0.15 * s);
		ALPHA = clamp(a, 0.0, 0.8);
	}
}
