// A searchlight beam: a long thin cone of lit haze, bright along its axis and fading with distance.
// The mesh is a unit tube (x, y on the unit circle, z = 0 at the lamp .. -1 at the far end); the
// vertex step stretches it to `reach` metres and flares it from r0 to r1.
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, fog_disabled, shadows_disabled;

uniform vec4 tint : source_color = vec4(0.82, 0.9, 1.0, 1.0);
uniform float strength = 0.5;
uniform float level = 1.0;         // shutters opening and closing (0..1)
uniform float reach = 3000.0;
uniform float r0 = 0.7;
uniform float r1 = 55.0;
uniform float t = 0.0;

varying float along;
varying vec3 wpos;

void vertex() {
	along = -VERTEX.z;
	float r = mix(r0, r1, along);
	vec2 c = normalize(VERTEX.xy);
	VERTEX = vec3(c * r, -along * reach);
	NORMAL = normalize(vec3(c, (r1 - r0) / reach));
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

void fragment() {
	// thick through the middle, nothing at the rim: reads as a volume from any side
	float facing = abs(dot(normalize(NORMAL), VIEW));
	float body = 0.35 * pow(facing, 1.6) + 0.65 * pow(facing, 7.0);
	float fall = pow(1.0 - along, 0.8) * (0.45 + 0.55 * exp(-along * 9.0));
	float haze = 0.8 + 0.4 * noise(wpos.xz * 0.012 + vec2(t * 0.15, 0.0));
	// melt into the sea instead of cutting it in a hard line
	haze *= smoothstep(0.0, 14.0, wpos.y + 1.0);
	ALBEDO = tint.rgb;
	ALPHA = clamp(body * fall * haze * strength * level, 0.0, 1.0);
}
