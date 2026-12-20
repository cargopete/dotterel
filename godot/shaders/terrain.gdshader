shader_type spatial;
// Four Poly Haven PBR layers (grass, dirt road, rock, river gravel) blended by a baked splat map,
// with two-scale sampling and noisy weights so nothing reads as a flat tile or a hard edge.

uniform sampler2D splat : filter_linear, repeat_disable;
uniform sampler2D albedo_0 : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D albedo_1 : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D albedo_2 : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D albedo_3 : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_0 : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_1 : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_2 : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_3 : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec4 tiles = vec4(7.0, 4.5, 9.0, 4.0);
uniform float size = 257.0;

varying vec3 wpos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	TANGENT = vec3(1.0, 0.0, 0.0);
	BINORMAL = normalize(cross(NORMAL, TANGENT));
	TANGENT = normalize(cross(BINORMAL, NORMAL));
}

vec3 two_scale(sampler2D t, vec2 uv) {
	vec3 a = texture(t, uv).rgb;
	vec3 b = texture(t, uv * 0.19 + vec2(0.37, 0.11)).rgb;
	return a * mix(vec3(1.0), b * 1.7, 0.45);
}

void fragment() {
	vec2 suv = (wpos.xz + (size - 1.0) * 0.5 + 0.5) / size;
	vec4 w = texture(splat, suv);
	float n = vnoise(wpos.xz * 0.35) * 0.6 + vnoise(wpos.xz * 1.7) * 0.4;
	w = max(w + (n - 0.5) * 0.5, vec4(0.0));
	w = w * w;
	w /= max(w.r + w.g + w.b + w.a, 0.0001);

	vec2 p = wpos.xz;
	vec3 col = two_scale(albedo_0, p / tiles.x) * w.r
		+ two_scale(albedo_1, p / tiles.y) * w.g
		+ two_scale(albedo_2, p / tiles.z) * w.b
		+ two_scale(albedo_3, p / tiles.w) * w.a;
	// Lush meadow green, a lighter lane surface.
	col = mix(col, col * vec3(0.78, 1.12, 0.62), w.r);
	col = mix(col, col * 1.55, w.g);
	// Slow colour drift across the meadow.
	float drift = vnoise(wpos.xz * 0.045);
	col *= mix(vec3(0.82, 0.86, 0.72), vec3(1.12, 1.08, 0.95), drift);
	ALBEDO = col;

	vec3 nm = texture(normal_0, p / tiles.x).rgb * w.r
		+ texture(normal_1, p / tiles.y).rgb * w.g
		+ texture(normal_2, p / tiles.z).rgb * w.b
		+ texture(normal_3, p / tiles.w).rgb * w.a;
	NORMAL_MAP = nm;
	NORMAL_MAP_DEPTH = 1.0;
	ROUGHNESS = 0.92;
	SPECULAR = 0.25;
}
