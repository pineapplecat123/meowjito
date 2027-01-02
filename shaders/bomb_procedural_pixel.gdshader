shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque;

// True 3D same-layer procedural pixel-art explosion (The Binding of Isaac: Rebirth style).
// - Opaque pass with discard; -> exact per-pixel 3D depth occlusion against cat & enemies (1 DC MultiMesh).
// - Per-instance INSTANCE_CUSTOM = (seed, progress_0_to_1, scale, reserved).
// - Pixel grid 112x112 matches PlayerCat3D & enemy pixel density & 1px crisp ink outline.
// - Compact polynomial metaballs (14 randomized puffs) -> distinct cauliflower silhouettes every seed!
// - 4-beat stepped yellow-orange-to-smoke palette (ZERO red) + internal Chew-out cavities + 1px sparks.

uniform float pixel_grid : hint_range(48.0, 144.0) = 112.0;
uniform float y_lift : hint_range(0.0, 0.8) = 0.28;

varying vec4 v_custom;

void vertex() {
	v_custom = INSTANCE_CUSTOM;
	VERTEX.y += y_lift;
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

float fbm2(vec2 p) {
	return 0.65 * vnoise(p) + 0.35 * vnoise(p * 2.07 + vec2(13.7, 9.2));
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

// Compact polynomial metaball cloud field -> crisp distinct cauliflower billows per seed!
float eval_density(vec2 pt, float seed, float t) {
	float field = 0.0;
	float pop = mix(0.48, 1.0, smoothstep(0.0, 0.08, t));
	vec2 base_c = vec2(0.0, -0.18 + 0.16 * t * t);
	vec2 q = pt - base_c;

	// Per-seed asymmetric stretch/tilt so silhouettes differ wildly
	float bias_ang = hash11(seed * 0.77 + 1.9) * 6.28318;
	vec2 bias_dir = vec2(cos(bias_ang), sin(bias_ang));

	for (int i = 0; i < 14; i++) {
		float fi = float(i);
		float h0 = hash11(seed * 1.13 + fi * 17.31 + 0.7);
		float h1 = hash11(seed * 2.41 + fi * 29.17 + 3.1);
		float h2 = hash11(seed * 3.77 + fi * 43.09 + 7.9);
		float h3 = hash11(seed * 5.03 + fi * 61.53 + 11.3);

		float ang = 0.0;
		float reach = 0.0;
		float r0 = 0.0;
		float delay = 0.0;
		float drag = 7.0;
		float rise = 0.14;
		float wt = 1.0;

		if (i < 3) {
			// Core heart puffs (slightly off-center)
			ang = fi * 2.0944 + (h0 - 0.5) * 1.60 + seed * 1.11;
			reach = (0.06 + 0.18 * h1) * pop;
			r0 = (0.34 + 0.12 * h2) * pop;
			delay = 0.0;
			drag = 11.0;
			rise = 0.06 + 0.08 * h3;
			wt = 1.15;
		} else if (i < 10) {
			// 7 billowing cauliflower lobes with huge per-seed radial & angular contrast
			ang = (fi - 3.0) * 0.8976 + (h0 - 0.5) * 0.95 + seed * 1.73;
			float asym = 0.72 + 0.56 * (0.5 + 0.5 * dot(vec2(cos(ang), sin(ang)), bias_dir));
			reach = (0.22 + 0.34 * h1) * asym * pop;
			r0 = (0.22 + 0.14 * h2) * pop;
			delay = 0.01 + 0.05 * h3;
			drag = 5.8 + 3.0 * h1;
			rise = 0.14 + 0.16 * h3;
			wt = 1.05;
		} else {
			// 4 detached outer breakup smoke puffs (pop out & drift up separately!)
			ang = (fi - 10.0) * 1.5708 + (h0 - 0.5) * 1.25 + seed * 2.57;
			reach = (0.42 + 0.28 * h1) * pop;
			r0 = (0.16 + 0.10 * h2) * pop;
			delay = 0.04 + 0.09 * h3;
			drag = 4.2 + 2.2 * h0;
			rise = 0.24 + 0.20 * h2;
			wt = 0.95;
		}

		float lt = max(0.0, (t - delay) / max(0.001, 1.0 - delay));
		float travel = 1.0 - exp(-drag * lt);
		vec2 dir = vec2(cos(ang), sin(ang) * 0.86 + 0.20);
		vec2 c = dir * (reach * travel) + vec2(0.0, rise * lt * lt);

		float swell = smoothstep(0.0, 0.12, lt + 0.04);
		float shrink = 1.0 - 0.58 * smoothstep(0.45, 1.0, lt) * (0.70 + 0.55 * h2);
		float rad = max(0.03, r0 * swell * shrink);

		vec2 d = q - c;
		float u = max(0.0, 1.0 - dot(d, d) / (rad * rad));
		// Compact polynomial metaball (zero infinite tail -> distinct cauliflower domes!)
		field += (u * u) * wt;
	}

	// Organic 2D value noise contour perturbation
	vec2 n_uv = q * 4.0 + vec2(seed * 1.73, seed * 2.89 - t * 1.2);
	float n_val = fbm2(n_uv);
	field += (n_val - 0.5) * 0.22;

	// Chew-out internal hollowing erosion during smoke phase (t = 0.36..1.0):
	// Eats bold organic pixel holes from the inside out while keeping drifting rim puffs visible!
	float chew_t = smoothstep(0.38, 0.96, t);
	if (chew_t > 0.001) {
		float chew_n = fbm2(q * 4.4 + vec2(seed * 4.11 + 5.3, seed * 1.97 - t * 1.5));
		float dist_c = length(q - vec2(0.0, 0.06 * t));
		float center_bias = exp(-dist_c * dist_c * 3.8);
		float eat = chew_t * (0.34 + 1.05 * center_bias) * (0.38 + 0.92 * chew_n);
		float end_dry = smoothstep(0.85, 1.0, t) * 1.10;
		field -= (eat + end_dry);
	}

	if (pt.y < -0.56) {
		field -= (-0.56 - pt.y) * 5.0;
	}

	return field;
}

void fragment() {
	float seed = v_custom.x;
	float t = clamp(v_custom.y, 0.0, 1.0);

	vec2 px_id = floor(UV * pixel_grid);
	vec2 q_uv = (px_id + 0.5) / pixel_grid;
	vec2 p = vec2(q_uv.x * 2.0 - 1.0, (1.0 - q_uv.y) * 2.0 - 1.0);

	float thr = 0.32;
	float step_p = 2.0 / pixel_grid;
	bool keep = false;
	vec3 out_col = vec3(0.0);

	if (t < 0.995 && abs(p.x) < 0.98 && abs(p.y) < 0.98) {
		float d_c = eval_density(p, seed, t);
		bool inside = (d_c >= thr);

		if (inside) {
			float d_l = eval_density(p + vec2(-step_p, 0.0), seed, t);
			float d_r = eval_density(p + vec2(step_p, 0.0), seed, t);
			float d_u = eval_density(p + vec2(0.0, step_p), seed, t);
			float d_d = eval_density(p + vec2(0.0, -step_p), seed, t);
			bool is_edge = (d_l < thr || d_r < thr || d_u < thr || d_d < thr);

			// Palette (ZERO RED!)
			vec3 c_ink     = vec3(0.102, 0.082, 0.071); // #1A1512 deep charred ink
			vec3 c_ink_lt  = vec3(0.380, 0.360, 0.340); // softer late-smoke ink
			vec3 c_white   = vec3(1.000, 0.992, 0.941); // #FFFDF0 incandescent warm white
			vec3 c_yellow  = vec3(1.000, 0.824, 0.247); // #FFD23F golden yellow
			vec3 c_orange  = vec3(1.000, 0.522, 0.141); // #FF8524 fiery orange
			vec3 c_smk_hi  = vec3(0.910, 0.898, 0.875); // #E8E5DF lit paper-gray smoke
			vec3 c_smk_mid = vec3(0.769, 0.753, 0.722); // #C4C0B8 mid warm gray smoke
			vec3 c_smk_shd = vec3(0.561, 0.545, 0.518); // #8F8B84 shadow warm gray smoke

			if (is_edge) {
				float late_fade = smoothstep(0.64, 0.96, t);
				if (late_fade > 0.01 && bayer4(px_id) < late_fade * 0.76) {
					out_col = c_smk_shd;
					keep = (bayer4(px_id + vec2(1.0, 2.0)) > late_fade * 0.65);
				} else {
					out_col = mix(c_ink, c_ink_lt, smoothstep(0.46, 0.82, t));
					keep = true;
				}
			} else {
				keep = true;
				float detail_n = fbm2(p * 6.2 + vec2(seed * 2.3, -t * 1.8));
				float core_d = length(p - vec2(0.0, -0.14 + 0.10 * t));
				float heat = (d_c - thr) * 0.72 + (0.46 - core_d * 0.78) + (detail_n - 0.5) * 0.24;

				if (t < 0.08) {
					// Beat 1: 1-2 frame compact incandescent warm-white flash
					out_col = (heat > 0.10) ? c_white : c_yellow;
				} else if (t < 0.36) {
					// Beat 2: Rich 3-band stepped flat cel fireball (#FFFDF0 -> #FFD23F -> #FF8524)
					float cool = smoothstep(0.16, 0.36, t);
					float h_adj = heat - cool * 0.38;
					if (h_adj > 0.42) {
						out_col = c_white;
					} else if (h_adj > 0.18) {
						out_col = c_yellow;
					} else if (h_adj > -0.04 || cool < 0.55) {
						out_col = c_orange;
					} else {
						out_col = c_smk_shd;
					}
				} else {
					// Beat 3 & 4: Airy warm paper-gray pixel smoke with cel puff shading
					float smk_t = smoothstep(0.36, 0.50, t);
					float ember = heat - smk_t * 0.70;
					if (ember > 0.28) {
						out_col = c_yellow;
					} else if (ember > 0.14) {
						out_col = c_orange;
					} else {
						float shade = 0.44 + (p.y + 0.18) * 0.38 - p.x * 0.18 + (d_c - thr) * 0.42 + (detail_n - 0.5) * 0.22;
						if (shade > 0.70) {
							out_col = c_smk_hi;
						} else if (shade > 0.42) {
							out_col = c_smk_mid;
						} else {
							out_col = c_smk_shd;
						}
					}
					float end_dith = smoothstep(0.78, 0.99, t);
					if (end_dith > 0.01 && bayer4(px_id) < end_dith * 0.58) {
						keep = false;
					}
				}
			}
		} else if (t > 0.04 && t < 0.76) {
			// Procedural 1px per-seed radial sparks/embers (zero extra geometry!)
			for (int si = 0; si < 10; si++) {
				float fsi = float(si);
				float sh0 = hash11(seed * 4.31 + fsi * 19.7 + 2.3);
				float sh1 = hash11(seed * 6.17 + fsi * 37.3 + 5.9);
				float sh2 = hash11(seed * 8.09 + fsi * 53.1 + 9.1);
				float s_ang = fsi * 0.6283 + (sh0 - 0.5) * 0.52 + seed * 1.43;
				float s_spd = 0.55 + 0.55 * sh1;
				float s_life = 0.40 + 0.36 * sh2;
				if (t < s_life) {
					float st = t / s_life;
					float drag_s = 1.0 - exp(-4.8 * st);
					vec2 s_pos = vec2(0.0, -0.14) + vec2(cos(s_ang), sin(s_ang) * 0.85 + 0.28) * (s_spd * drag_s);
					s_pos.y -= 0.45 * st * st;
					vec2 s_uv = vec2(s_pos.x * 0.5 + 0.5, 1.0 - (s_pos.y * 0.5 + 0.5));
					vec2 s_px = floor(s_uv * pixel_grid);
					if (abs(px_id.x - s_px.x) < 0.6 && abs(px_id.y - s_px.y) < 0.6) {
						keep = true;
						if (st < 0.32) {
							out_col = vec3(1.000, 0.992, 0.941);
						} else if (st < 0.70) {
							out_col = vec3(1.000, 0.824, 0.247);
						} else {
							out_col = vec3(1.000, 0.522, 0.141);
						}
					}
				}
			}
		}
	}

	if (!keep) {
		discard;
	}
	ALBEDO = out_col;
}
