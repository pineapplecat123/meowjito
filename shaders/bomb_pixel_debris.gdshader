shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque;

// True 3D same-layer pixel-art bomb debris chunks & yellow-orange glowing embers (1 DC MultiMesh).
// - Exact pixel density match with PlayerCat3D & BombExplosion3D (~0.032 3D units/pixel).
// - INSTANCE_CUSTOM = (kind_and_size, rot_rad, progress_0_to_1, seed_f)
//   kind_and_size < 0.5  -> char/rock pixel debris chunk (2x2..4x4 + 1px dark ink outline)
//   kind_and_size >= 0.5 -> warm yellow-orange glowing spark/ember (ZERO red)
// - Opaque pass + discard; -> exact 3D depth occlusion against cat & enemies.

uniform float pixel_grid : hint_range(6.0, 16.0) = 10.0;

varying vec4 v_custom;

void vertex() {
	v_custom = INSTANCE_CUSTOM;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		MAIN_CAM_INV_VIEW_MATRIX[0],
		MAIN_CAM_INV_VIEW_MATRIX[1],
		MAIN_CAM_INV_VIEW_MATRIX[2],
		MODEL_MATRIX[3]
	);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
		vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0)
	);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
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

float chunk_mask(vec2 p, float rad, float rot, float seed) {
	float cr = cos(rot);
	float sr = sin(rot);
	vec2 rp = vec2(p.x * cr - p.y * sr, p.x * sr + p.y * cr);
	float sx = 0.78 + 0.42 * hash11(seed * 3.17 + 1.2);
	float sy = 0.72 + 0.44 * hash11(seed * 5.41 + 2.7);
	vec2 q = abs(rp) / vec2(sx, sy);
	// Slightly chipped pixel rock/char block
	float d = max(q.x, q.y) * 0.76 + (q.x + q.y) * 0.24;
	float chip = (hash11(seed * 7.13 + floor(rp.x * 3.0) * 1.7 + floor(rp.y * 3.0) * 2.9) - 0.5) * 0.14;
	return rad - (d + chip);
}

void fragment() {
	float kind = v_custom.x;
	float rot = v_custom.y;
	float t = clamp(v_custom.z, 0.0, 1.0);
	float seed = v_custom.w;

	vec2 px_id = floor(UV * pixel_grid);
	vec2 px_uv = (px_id + 0.5) / pixel_grid;
	vec2 p = px_uv * 2.0 - 1.0;
	float step_p = 2.0 / pixel_grid;

	bool keep = false;
	vec3 out_col = vec3(0.0);

	float shrink = 1.0 - smoothstep(0.70, 1.0, t);
	if (shrink > 0.08) {
		if (kind < 0.5) {
			// Pixel char/rock debris chunk (2x2 .. 4x4 interior + crisp 1px dark outline)
			float sz_n = clamp(kind * 2.0, 0.0, 1.0);
			float base_r = mix(0.28, 0.54, sz_n) * (0.45 + 0.55 * shrink);
			float m_c = chunk_mask(p, base_r, rot, seed);
			float m_l = chunk_mask(p + vec2(-step_p, 0.0), base_r, rot, seed);
			float m_r = chunk_mask(p + vec2(step_p, 0.0), base_r, rot, seed);
			float m_u = chunk_mask(p + vec2(0.0, -step_p), base_r, rot, seed);
			float m_d = chunk_mask(p + vec2(0.0, step_p), base_r, rot, seed);

			bool inside = m_c > 0.0;
			bool adj = (m_l > 0.0) || (m_r > 0.0) || (m_u > 0.0) || (m_d > 0.0);

			if (inside || adj) {
				keep = true;
				if (!inside) {
					// Crisp 1px deep soot ink outline
					out_col = vec3(0.071, 0.055, 0.047); // #120E0C
				} else {
					// Dark char interior with top-left highlight & early warm orange glint
					float glint_hash = hash11(seed * 9.31 + 4.1);
					bool warm_glint = (t < 0.32) && (glint_hash > 0.55) && (p.y < 0.02) && (p.x < 0.08);
					if (warm_glint) {
						out_col = (t < 0.14) ? vec3(1.000, 0.824, 0.247) : vec3(1.000, 0.522, 0.141);
					} else if (p.y < -0.02 || p.x < -0.06) {
						out_col = vec3(0.245, 0.205, 0.180); // warm char highlight
					} else {
						out_col = vec3(0.145, 0.118, 0.102); // #251E1A deep char
					}
				}
				float dith_end = smoothstep(0.76, 0.99, t);
				if (dith_end > 0.01 && bayer4(px_id) < dith_end * 0.72) {
					keep = false;
				}
			}
		} else {
			// Glowing warm yellow-orange pixel spark / ember (ZERO red!)
			float sz_s = clamp((kind - 0.5) * 2.0, 0.0, 1.0);
			float r_core = mix(0.18, 0.30, sz_s) * (0.40 + 0.60 * shrink);
			float d_c = max(abs(p.x), abs(p.y));
			bool in_core = d_c <= r_core;
			bool in_rim = (!in_core) && (d_c <= r_core + step_p * 0.95) && (abs(p.x) + abs(p.y) <= (r_core + step_p) * 1.45);
			if (in_core || in_rim) {
				keep = true;
				if (in_core) {
					if (t < 0.26) {
						out_col = vec3(1.000, 0.992, 0.941); // #FFFDF0 warm white-yellow
					} else if (t < 0.62) {
						out_col = vec3(1.000, 0.824, 0.247); // #FFD23F bright yellow
					} else {
						out_col = vec3(1.000, 0.522, 0.141); // #FF8524 vivid orange
					}
				} else {
					// Crisp warm orange/amber 1px rim so spark reads cleanly on light cloud floor
					out_col = (t < 0.45) ? vec3(1.000, 0.522, 0.141) : vec3(0.320, 0.180, 0.095);
				}
				float dith_s = smoothstep(0.72, 0.99, t);
				if (dith_s > 0.01 && bayer4(px_id) < dith_s * 0.78) {
					keep = false;
				}
			}
		}
	}

	if (!keep) {
		discard;
	}
	ALBEDO = out_col;
}
