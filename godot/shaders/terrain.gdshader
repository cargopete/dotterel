shader_type spatial;
// Grass, worn dirt road/square, rocky slopes and damp riverbank, blended from vertex colour
// (R = road, G = wet bank), surface slope and world-space noise.
varying vec3 wpos;
varying vec3 wnorm;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) {
	float a = 0.5, s = 0.0;
	for (int i = 0; i < 4; i++) { s += a * vnoise(p); p *= 2.03; a *= 0.5; }
	return s;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float broad = fbm(wpos.xz * 0.09);
	float mid = fbm(wpos.xz * 0.45);
	float fine = vnoise(wpos.xz * 3.5);
	vec3 grass = mix(vec3(0.30, 0.46, 0.15), vec3(0.52, 0.6, 0.22), broad);
	grass = mix(grass, vec3(0.5, 0.44, 0.2), smoothstep(0.65, 0.85, mid) * 0.5);
	grass *= 0.88 + 0.24 * fine;
	vec3 dirt = mix(vec3(0.5, 0.4, 0.28), vec3(0.6, 0.5, 0.36), mid) * (0.9 + 0.2 * fine);
	vec3 rock = mix(vec3(0.38, 0.36, 0.33), vec3(0.52, 0.49, 0.44), mid) * (0.85 + 0.3 * fine);
	vec3 wet = mix(vec3(0.17, 0.15, 0.11), vec3(0.28, 0.24, 0.17), mid);
	float slope = 1.0 - wnorm.y;
	float road = smoothstep(0.35, 0.65, COLOR.r + (mid - 0.5) * 0.35);
	float rocky = smoothstep(0.17, 0.32, slope + (mid - 0.5) * 0.1) ;
	float damp = smoothstep(0.2, 0.7, COLOR.g + (fine - 0.5) * 0.2);
	vec3 c = mix(grass, dirt, road);
	c = mix(c, rock, rocky);
	c = mix(c, wet, damp);
	ALBEDO = pow(c, vec3(2.2));
	ROUGHNESS = mix(0.95, 0.75, damp);
}
