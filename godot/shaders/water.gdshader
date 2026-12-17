shader_type spatial;
render_mode specular_schlick_ggx;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

void fragment() {
	vec2 p = wpos.xz;
	vec2 flow = vec2(TIME * 0.35, TIME * 0.05);
	float h0 = vnoise(p * vec2(0.9, 1.6) - flow);
	float hx = vnoise((p + vec2(0.1, 0)) * vec2(0.9, 1.6) - flow);
	float hz = vnoise((p + vec2(0, 0.1)) * vec2(0.9, 1.6) - flow);
	vec3 bump = vec3((h0 - hx) * 1.2, 0.0, (h0 - hz) * 1.2);
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(bump, 0.0)).xyz);
	float sheen = vnoise(p * 4.0 + flow * 3.0);
	ALBEDO = pow(mix(vec3(0.16, 0.34, 0.38), vec3(0.34, 0.54, 0.52), sheen * 0.5 + h0 * 0.5), vec3(2.2));
	ALPHA = 0.82;
	ROUGHNESS = 0.06;
	SPECULAR = 0.9;
	METALLIC = 0.0;
}
