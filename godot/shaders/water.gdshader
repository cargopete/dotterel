shader_type spatial;
render_mode depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;
// River surface: tinted body, two scrolling ripple normals, a Fresnel lift toward the sky colour.
// Opaque on purpose: it writes depth, so there is nothing to sort against the banks and bridge.
// Ripples flatten and the surface roughens with distance. Sharp ripples under a smooth surface
// sparkle differently at every camera position, which reads as flicker.

uniform sampler2D ripples : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 deep_colour : source_color = vec3(0.03, 0.12, 0.14);
uniform vec3 shallow_colour : source_color = vec3(0.1, 0.26, 0.24);
uniform vec3 sky_colour : source_color = vec3(0.42, 0.5, 0.52);
uniform vec2 flow = vec2(0.6, 0.0);

varying vec2 world_xz;

void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec2 uv1 = world_xz * 0.07 + flow * TIME * 0.03;
	vec2 uv2 = world_xz * 0.15 - flow * TIME * 0.022 + vec2(0.31, 0.7);
	vec2 slope = (texture(ripples, uv1).rg * 2.0 - 1.0) + (texture(ripples, uv2).rg * 2.0 - 1.0) * 0.5;
	float far = smoothstep(6.0, 45.0, length(VERTEX));
	NORMAL_MAP = vec3(clamp(slope, -1.0, 1.0) * 0.5 + 0.5, 1.0);
	NORMAL_MAP_DEPTH = mix(0.35, 0.08, far);
	float fres = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 3.0);
	vec3 body = mix(shallow_colour, deep_colour, 0.55);
	ALBEDO = mix(body, sky_colour, fres * 0.5);
	ROUGHNESS = mix(0.22, 0.4, far);
	SPECULAR = 0.4;
	METALLIC = 0.0;
}
