shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque;

// True 3D same-layer procedural pixel dust ring & slow-rising aftermath smoke (1 DC MultiMesh).
// - Exact pixel density match with PlayerCat3D & BombExplosion3D (~0.032 3D units/pixel).
// - INSTANCE_CUSTOM = (seed_f, progress_0_to_1, puff_kind, size_mul)
//   puff_kind < 0.5  -> Ground-hugging outward pixel dust puff ring (t = 0.03..0.45s)
//   puff_kind >= 0.5 -> Delayed slow-rising aftermath pixel smoke puff (t = 0.25..1.25s)
// - Organic seeded metaball silhouette + crisp 1px fine outline that thins/dithers out + Chew-out erosion.

uniform float pixel_grid : hint_range(16.0, 48.0) = 28.0;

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

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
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

float puff_density(vec2 p, float seed, float t, bool is_smoke) {
	// Ground dust puffs are slightly wider/flatter; rising smoke puffs are rounder
	vec2 q = is_smoke ? p : vec2(p.x * 0.86, p.y * 1.18);
	float grow = smoothstep(0.0, 0.20, t);
	float shrink = 1.0 - smoothstep(0.58, 1.0, t);
	float env = (0.35 + 0.65 * grow) * (0.28 + 0.72 * shrink);

	float dens = 0.0;
	// 4 seeded compact polynomial metaball lobes -> organic non-circular pixel cloud
	for (int i = 0; i < 4; i++) {
		float fi = float(i);
		float h0 = hash11(seed * 3.71 + fi * 13.3 + 1.1);
		float h1 = hash11(seed * 5.29 + fi * 23.7 + 2.9);
		float h2 = hash11(seed * 7.83 + fi * 37.1 + 4.3);
		float ang = fi * 1.5708 + (h0 - 0.5) * 0.95 + seed * 1.13;
		float rad_off = (i == 0) ? 0.06 : (0.16 + 0.18 * h1) * (0.65 + 0.45 * t);
		vec2 c = vec2(cos(ang), sin(ang)) * rad_off;
		float lobe_r = (0.34 + 0.22 * h2) * env;
		float d2 = dot(q - c, q - c);
		float r2 = max(lobe_r * lobe_r, 0.0004);
		float w = max(0.0, 1.0 - d2 / r2);
		dens += w * w * 1.15;
	}

	// Organic pixel noise edge perturbation
	float n = vnoise(q * 4.2 + vec2(seed * 3.1, t * 1.4));
	dens += (n - 0.48) * 0.24 * env;

	// Internal chew-out cavity erosion on late phase (t > 0.48)
	float chew = smoothstep(0.46, 0.96, t);
	if (chew > 0.001) {
		float cn = vnoise(q * 3.6 + vec2(seed * 5.7, -t * 1.2));
		float center_bias = 1.0 - smoothstep(0.0, 0.72, length(q));
		dens -= chew * (0.42 + 0.55 * cn + 0.28 * center_bias);
	}

	return dens;
}

void fragment() {
	float seed = v_custom.x;
	float t = clamp(v_custom.y, 0.0, 1.0);
	bool is_smoke = v_custom.z >= 0.5;

	vec2 px_id = floor(UV * pixel_grid);
	vec2 px_uv = (px_id + 0.5) / pixel_grid;
	vec2 p = vec2(px_uv.x * 2.0 - 1.0, (1.0 - px_uv.y) * 2.0 - 1.0);
	float step_p = 2.0 / pixel_grid;

	bool keep = false;
	vec3 out_col = vec3(0.0);

	if (t < 0.995) {
		float thr = 0.44 + smoothstep(0.62, 1.0, t) * 0.26;
		float d_c = puff_density(p, seed, t, is_smoke);
		bool inside = d_c >= thr;

		float d_l = puff_density(p + vec2(-step_p, 0.0), seed, t, is_smoke);
		float d_r = puff_density(p + vec2(step_p, 0.0), seed, t, is_smoke);
		float d_u = puff_density(p + vec2(0.0, step_p), seed, t, is_smoke);
		float d_d = puff_density(p + vec2(0.0, -step_p), seed, t, is_smoke);
		bool adj = (d_l >= thr) || (d_r >= thr) || (d_u >= thr) || (d_d >= thr);

		if (inside) {
			keep = true;
			float shade = 0.46 + p.y * 0.36 - p.x * 0.16 + (d_c - thr) * 0.38;
			if (is_smoke) {
				// Warm paper-gray rising aftermath smoke (#E0DDD6 / #B8B4AC / #908C85)
				if (shade > 0.68) {
					out_col = vec3(0.878, 0.867, 0.839);
				} else if (shade > 0.42) {
					out_col = vec3(0.722, 0.706, 0.675);
				} else {
					out_col = vec3(0.565, 0.549, 0.522);
				}
			} else {
				// Light ground-hugging dust puff ring (#DDDAD4 / #C4C0B8 / #9E9A92)
				if (shade > 0.66) {
					out_col = vec3(0.867, 0.855, 0.831);
				} else if (shade > 0.40) {
					out_col = vec3(0.769, 0.753, 0.722);
				} else {
					out_col = vec3(0.620, 0.604, 0.573);
				}
			}
			// Gentle Bayer dither dissolve near end of life so it blends softly into cloud ground
			float dith_end = smoothstep(0.64, 0.99, t);
			if (dith_end > 0.01 && bayer4(px_id) < dith_end * 0.68) {
				keep = false;
			}
		} else if (adj) {
			// Crisp 1px fine outline that thins/dithers out gracefully as the puff fades
			float out_fade = 1.0 - smoothstep(0.42, 0.86, t);
			if (out_fade > 0.05 && bayer4(px_id) < out_fade * 0.92) {
				keep = true;
				out_col = is_smoke ? vec3(0.245, 0.227, 0.212) : vec3(0.305, 0.286, 0.267);
			}
		}
	}

	if (!keep) {
		discard;
	}
	ALBEDO = out_col;
}
