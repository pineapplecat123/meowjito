shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

// Unified zero-texture procedural dual-layer soft contact shadow on the XZ ground plane.
// - Layer 1 (Contact Core): crisp grounded core directly beneath feet when height_norm ~ 0.
// - Layer 2 (Soft Penumbra): smooth Gaussian/cubic radial falloff melting cleanly into cloud ground.
// - Dynamic height coupling: rising height softens/expands penumbra while fading core & overall alpha.
// - Supports both MultiMeshInstance3D (use_instance_custom = true) and single MeshInstance3D.
// - Zero textures, zero Bayer checkerboard pixel dots, zero return statements in fragment().

uniform bool use_instance_custom = false;
uniform float height_norm : hint_range(0.0, 1.0) = 0.0;
uniform float softness : hint_range(0.05, 1.0) = 0.48;
uniform float base_alpha : hint_range(0.0, 1.0) = 0.48;
uniform float aspect_bias : hint_range(0.4, 1.6) = 0.78;
uniform vec3 shadow_color : source_color = vec3(0.14, 0.15, 0.19);

varying vec4 v_custom;

void vertex() {
	v_custom = INSTANCE_CUSTOM;
}

void fragment() {
	float h = clamp(use_instance_custom ? v_custom.x : height_norm, 0.0, 1.0);
	float soft = clamp(use_instance_custom ? v_custom.y : softness, 0.05, 1.0);
	float alpha_in = clamp(use_instance_custom ? v_custom.z : base_alpha, 0.0, 1.0);
	float asp = clamp(use_instance_custom ? v_custom.w : aspect_bias, 0.4, 1.6);

	vec2 p = (UV - 0.5) * 2.0;
	p.y /= asp;
	float d = length(p);

	// Dynamic height coupling:
	// - Near ground (h ~ 0): focused rich contact core + clean soft penumbra
	// - High in air (h -> 1): contact core softens/fades, penumbra spreads gently, overall alpha drops
	float core_weight = mix(1.0, 0.14, smoothstep(0.0, 0.85, h));
	float core_r = mix(0.48, 0.66, h);
	float core = (1.0 - smoothstep(0.12, core_r, d)) * core_weight;

	float pen_scale = mix(0.92, 1.0, h);
	float d_pen = d / pen_scale;
	float edge_cut = 1.0 - smoothstep(0.68, 1.0, d_pen);
	float k = mix(3.6, 2.0, clamp(soft + h * 0.35, 0.0, 1.0));
	float penumbra = exp(-k * d_pen * d_pen) * edge_cut;

	float mask = clamp(penumbra * 0.64 + core * 0.50, 0.0, 1.0);
	float height_fade = mix(1.0, 0.30, h);
	float out_alpha = mask * alpha_in * height_fade;

	ALBEDO = shadow_color;
	ALPHA = out_alpha;
}
