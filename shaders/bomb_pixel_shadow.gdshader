shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque;

// Flat-XZ ground pixel shadow dots underneath airborne 3D bomb debris chunks (1 DC MultiMesh).
// Sits at y = 0.025 (render_priority = -1) strictly under characters & debris.

uniform float pixel_grid : hint_range(4.0, 12.0) = 6.0;

varying vec4 v_custom;

void vertex() {
	v_custom = INSTANCE_CUSTOM;
}

float bayer4(vec2 px) {
	int x = int(mod(px.x, 4.0));
	int y = int(mod(px.y, 4.0));
	int idx = y * 4 + x;
	float m = 0.0;
	if (idx == 0) m = 0.0;
	else if (idx == 1) m = 8.0;
	else if (idx == 2) m = 2.0;
	else if (idx == 3) m = 10.0;
	else if (idx == 4) m = 12.0;
	else if (idx == 5) m = 4.0;
	else if (idx == 6) m = 14.0;
	else if (idx == 7) m = 6.0;
	else if (idx == 8) m = 3.0;
	else if (idx == 9) m = 11.0;
	else if (idx == 10) m = 1.0;
	else if (idx == 11) m = 9.0;
	else if (idx == 12) m = 15.0;
	else if (idx == 13) m = 7.0;
	else if (idx == 14) m = 13.0;
	else m = 5.0;
	return (m + 0.5) / 16.0;
}

void fragment() {
	float fade = clamp(v_custom.x, 0.0, 1.0);
	vec2 px_id = floor(UV * pixel_grid);
	vec2 p = ((px_id + 0.5) / pixel_grid) * 2.0 - 1.0;
	float r = length(p);
	bool keep = false;
	if (r < 0.78 && fade > 0.08) {
		float dens = smoothstep(0.78, 0.25, r) * fade * 0.78;
		if (bayer4(px_id) < dens) {
			keep = true;
		}
	}
	if (!keep) {
		discard;
	}
	ALBEDO = vec3(0.24, 0.22, 0.20);
}
