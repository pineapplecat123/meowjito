shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

// Smooth dual-layer procedural soft ground shadow underneath airborne 3D bomb debris chunks (1 DC MultiMesh).
// Sits at y = 0.025 (render_priority = -1) strictly under characters & debris.
// INSTANCE_CUSTOM: (height_norm, softness, base_alpha, aspect_bias)
// Zero textures, zero Bayer checkerboard pixel dots, zero return statements in fragment().

uniform vec3 shadow_color : source_color = vec3(0.15, 0.15, 0.18);

varying vec4 v_custom;

void vertex() {
	v_custom = INSTANCE_CUSTOM;
}

void fragment() {
	float h = clamp(v_custom.x, 0.0, 1.0);
	float soft = clamp(v_custom.y > 0.01 ? v_custom.y : 0.52, 0.05, 1.0);
	float alpha_in = clamp(v_custom.z, 0.0, 1.0);
	float asp = clamp(v_custom.w > 0.01 ? v_custom.w : 0.84, 0.4, 1.6);

	vec2 p = (UV - 0.5) * 2.0;
	p.y /= asp;
	float d = length(p);

	float core_weight = mix(1.0, 0.16, smoothstep(0.0, 0.85, h));
	float core_r = mix(0.46, 0.64, h);
	float core = (1.0 - smoothstep(0.10, core_r, d)) * core_weight;

	float edge_cut = 1.0 - smoothstep(0.68, 1.0, d);
	float k = mix(3.5, 2.0, clamp(soft + h * 0.35, 0.0, 1.0));
	float penumbra = exp(-k * d * d) * edge_cut;

	float mask = clamp(penumbra * 0.64 + core * 0.48, 0.0, 1.0);
	float height_fade = mix(1.0, 0.30, h);
	float out_alpha = mask * alpha_in * height_fade;

	ALBEDO = shadow_color;
	ALPHA = out_alpha;
}
