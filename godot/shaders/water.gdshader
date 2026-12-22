shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;
// River surface: tinted body, two scrolling ripple normals, a Fresnel lift toward the sky colour.

uniform sampler2D ripples : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec3 deep_colour : source_color = vec3(0.03, 0.12, 0.14);
uniform vec3 shallow_colour : source_color = vec3(0.1, 0.26, 0.24);
uniform vec3 sky_colour : source_color = vec3(0.42, 0.5, 0.52);
uniform vec2 flow = vec2(0.6, 0.0);

void fragment() {
	vec2 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	vec2 uv1 = p * 0.11 + flow * TIME * 0.05;
	vec2 uv2 = p * 0.27 - flow * TIME * 0.035 + vec2(0.31, 0.7);
	vec3 n = normalize(texture(ripples, uv1).rgb * 2.0 - 1.0 + (texture(ripples, uv2).rgb * 2.0 - 1.0) * 0.6);
	NORMAL_MAP = n * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.7;
	float fres = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 3.0);
	vec3 body = mix(shallow_colour, deep_colour, 0.55);
	ALBEDO = mix(body, sky_colour, fres * 0.5);
	ROUGHNESS = 0.08;
	SPECULAR = 0.6;
	METALLIC = 0.0;
	ALPHA = clamp(0.78 + fres * 0.2, 0.0, 1.0);
}
