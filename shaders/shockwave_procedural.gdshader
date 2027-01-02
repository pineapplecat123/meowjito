shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

// True 3D ground-plane procedural pixel-art sonic-boom shockwave (1 DC MultiMesh).
// Sits flat on XZ at y = 0.022 (render_priority = -2) strictly under cat & enemies.
// INSTANCE_CUSTOM = (seed_f, progress_0_to_1, radius_world, style_flag)
//   style_flag < 0.5 -> dmg_shockwave (mint-cyan #90F9E4 sonic blade)
//   style_flag >= 0.5 -> dmg_stun_quake (cherry-crimson #FF1A38 seismic blade)
// 4-Beat Synchronized Sonic-Boom Rhythm:
//   1. Center instant pixel starburst flash (t = 0.00..0.24)
//   2. High-speed sonic-boom wavefront with fast-burst/hard-brake curve,
//      razor bright leading edge + 1px ink rim + radially torn airwake tail + late arc breakup
//   3. Delayed secondary echo pressure ring (~0.72x radius)
//   4. 10 seeded radial ground air-streak speed lines sweeping behind the wave

uniform float pixel_grid : hint_range(64.0, 144.0) = 112.0;

varying vec4 v_custom;

void vertex() {
	v_custom = INSTANCE_CUSTOM;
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

// Seamless periodic angular noise (period = freq over full 2*PI circle)
float ang_noise(float ang, float freq, float seed_off) {
	float x = (ang / 6.2831853 + 0.5) * freq;
	float i0 = floor(x);
	float f = fract(x);
	float u = f * f * (3.0 - 2.0 * f);
	float a = hash11(mod(i0, freq) + seed_off);
	float b = hash11(mod(i0 + 1.0, freq) + seed_off);
	return mix(a, b, u);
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

float angle_diff(float a, float b) {
	float d = mod(a - b + 3.14159265, 6.2831853) - 3.14159265;
	return abs(d);
}

void fragment() {
	float seed = v_custom.x;
	float t = clamp(v_custom.y, 0.0, 1.0);
	float style = v_custom.w;

	// Pixel-grid quantization aligned with PlayerCat3D & BombExplosion3D
	vec2 px_id = floor(UV * pixel_grid);
	vec2 p = ((px_id + 0.5) / pixel_grid) * 2.0 - 1.0;
	float r = length(p);
	float ang = atan(p.y, p.x);
	float px_step = 2.0 / pixel_grid;
	float bayer = bayer4(px_id);

	// Palette: mint-cyan (#90F9E4) for dmg_shockwave, cherry-crimson (#FF1A38) for dmg_stun_quake
	bool is_quake = style >= 0.5;
	vec3 col_white = vec3(1.0, 1.0, 1.0);
	vec3 col_ink = vec3(0.05, 0.05, 0.07);
	vec3 col_accent = is_quake ? vec3(1.0, 0.102, 0.220) : vec3(0.565, 0.976, 0.894);
	vec3 col_mid = is_quake ? vec3(0.86, 0.24, 0.30) : vec3(0.16, 0.72, 0.68);
	vec3 col_wake = is_quake ? vec3(0.36, 0.20, 0.22) : vec3(0.22, 0.34, 0.36);

	bool hit = false;
	vec3 out_col = col_ink;
	float out_alpha = 0.0;

	if (r < 0.99 && t < 0.995) {
		// Seeded multi-frequency angular turbulence
		float an_low = ang_noise(ang, 6.0, seed * 13.7 + 1.3);
		float an_mid = ang_noise(ang, 14.0, seed * 29.1 + 5.7);
		float an_hi = ang_noise(ang, 32.0, seed * 47.3 + 9.1);
		float turb = (an_low - 0.5) * 0.65 + (an_mid - 0.5) * 0.35;

		// ================================================================
		// LAYER 4: 10 Seeded Radial Ground Air-Streak Speed Lines (t=0.04..0.82)
		// ================================================================
		if (t >= 0.03 && t <= 0.84) {
			float u_st = clamp((t - 0.03) / 0.81, 0.0, 1.0);
			float r_wave_ref = 0.12 + 0.76 * (1.0 - pow(1.0 - clamp((t - 0.03) / 0.85, 0.0, 1.0), 3.2));
			for (int i = 0; i < 10; i++) {
				float fi = float(i);
				float h0 = hash11(seed * 7.31 + fi * 19.7 + 2.1);
				float h1 = hash11(seed * 11.93 + fi * 31.3 + 4.9);
				float h2 = hash11(seed * 17.57 + fi * 43.1 + 8.3);
				float s_ang = -3.14159265 + (fi + 0.18 + 0.64 * h0) * (6.2831853 / 10.0);
				float da = angle_diff(ang, s_ang);
				float arc_dist = da * max(r, 0.05);
				float half_w = mix(px_step * 1.20, px_step * 0.65, u_st);
				if (arc_dist <= half_w) {
					float head_r = min(r_wave_ref - 0.015, (0.20 + 0.68 * (1.0 - pow(1.0 - u_st, 2.4))) * (0.82 + 0.26 * h1));
					float len_r = (0.18 + 0.22 * h2) * (1.0 - 0.45 * u_st);
					float tail_r = max(0.06, head_r - len_r);
					if (r >= tail_r && r <= head_r) {
						float along = (r - tail_r) / max(head_r - tail_r, 0.001);
						float fade_s = (1.0 - smoothstep(0.55, 1.0, u_st)) * (0.35 + 0.65 * along);
						if (bayer < fade_s * 1.15) {
							hit = true;
							out_col = along > 0.72 ? col_accent : col_ink;
							out_alpha = clamp(fade_s * 0.92, 0.0, 0.95);
						}
					}
				}
			}
		}

		// ================================================================
		// LAYER 3: Secondary Echo Pressure Ring (~0.72x radius, t=0.17..0.96)
		// ================================================================
		if (t >= 0.17 && t <= 0.97) {
			float u2 = clamp((t - 0.17) / 0.80, 0.0, 1.0);
			float r_echo_base = 0.08 + 0.56 * (1.0 - pow(1.0 - u2, 2.8));
			float echo_pert = (ang_noise(ang, 8.0, seed * 23.3 + 17.0) - 0.5) * 0.042;
			float r_echo = r_echo_base + echo_pert;
			float d2 = r_echo - r;
			float echo_thick = mix(0.070, 0.032, u2);
			float echo_tear_n = ang_noise(ang, 10.0, seed * 41.9 + 3.1) * 0.65 + an_hi * 0.35;
			float echo_tear_thr = smoothstep(0.32, 0.94, u2) * 0.82;
			if (d2 >= -px_step * 0.85 && d2 <= echo_thick && echo_tear_n > echo_tear_thr) {
				float e_fade = (1.0 - smoothstep(0.60, 1.0, u2));
				if (d2 < px_step * 0.65) {
					if (bayer < e_fade * 1.1) {
						hit = true;
						out_col = col_ink;
						out_alpha = 0.82 * e_fade;
					}
				} else if (d2 < px_step * 2.2) {
					if (bayer < e_fade * 1.15) {
						hit = true;
						out_col = mix(col_accent, col_white, 0.35 * (1.0 - u2));
						out_alpha = 0.88 * e_fade;
					}
				} else {
					float t_rat = 1.0 - (d2 - px_step * 2.2) / max(echo_thick - px_step * 2.2, 0.001);
					float d_prob = t_rat * e_fade * (0.55 + 0.45 * an_hi);
					if (bayer < d_prob) {
						hit = true;
						out_col = col_mid;
						out_alpha = 0.62 * e_fade;
					}
				}
			}
		}

		// ================================================================
		// LAYER 2: Primary High-Speed Sonic-Boom Wavefront (t=0.03..0.94)
		// ================================================================
		if (t >= 0.02 && t <= 0.95) {
			float u1 = clamp((t - 0.02) / 0.90, 0.0, 1.0);
			// Explosive fast-burst, hard-brake expansion curve: 1 - (1-u)^3.2
			float r_main = 0.10 + 0.78 * (1.0 - pow(1.0 - u1, 3.2));
			float r_front = r_main + turb * (0.088 + 0.055 * u1);
			float d_lead = r_front - r;

			// Radially stretched, noise-torn compressed airwake tail length
			float tail_len = mix(0.26, 0.11, u1) * (0.68 + 0.64 * an_mid);

			// Late-stage wavefront tearing into fast-dissipating curved airwake arc shards
			float tear_field = ang_noise(ang, 7.0, seed * 37.1 + 11.4) * 0.58 + an_mid * 0.27 + an_hi * 0.15;
			float tear_thr = smoothstep(0.42, 0.94, t) * 0.88;
			bool arc_alive = tear_field > tear_thr;
			float shard_edge = clamp((tear_field - tear_thr) / 0.16, 0.0, 1.0);

			if (arc_alive && d_lead >= -px_step * 1.15 && d_lead <= tail_len) {
				float w_fade = 1.0 - smoothstep(0.70, 1.0, u1);
				// Outer 1px razor ink leading rim (makes bright sonic blade pop on white cloud ground)
				if (d_lead < px_step * 0.35) {
					if (bayer < w_fade * shard_edge * 1.25) {
						hit = true;
						out_col = col_ink;
						out_alpha = 0.96 * w_fade;
					}
				} else if (d_lead < px_step * 2.55) {
					// Razor-bright white + accent sonic leading blade
					float hot = 1.0 - smoothstep(0.0, 0.45, u1);
					vec3 blade_col = mix(col_accent, col_white, hot * 0.72 + (1.0 - d_lead / (px_step * 2.55)) * 0.35);
					if (bayer < w_fade * shard_edge * 1.3) {
						hit = true;
						out_col = blade_col;
						out_alpha = 0.98 * w_fade;
					}
				} else if (d_lead < px_step * 4.2) {
					// Secondary crisp accent-to-ink compression seam
					if (bayer < w_fade * shard_edge * (0.72 + 0.38 * an_hi)) {
						hit = true;
						out_col = an_hi > 0.58 ? col_accent : col_mid;
						out_alpha = 0.86 * w_fade;
					}
				} else {
					// Radially torn compressed airwake tail with pixel dither striations
					float tail_u = (d_lead - px_step * 4.2) / max(tail_len - px_step * 4.2, 0.001);
					float radial_streak = vnoise(vec2(ang * 10.0 + seed * 3.7, r * 14.0 - u1 * 6.0));
					float wake_dens = (1.0 - tail_u) * (1.0 - tail_u * 0.35) * (0.45 + 0.75 * radial_streak) * w_fade * shard_edge;
					if (bayer < wake_dens * 0.95) {
						hit = true;
						out_col = (radial_streak > 0.62 && tail_u < 0.45) ? col_mid : col_wake;
						out_alpha = clamp(wake_dens * 0.85, 0.25, 0.82);
					}
				}
			}
		}

		// ================================================================
		// LAYER 1: Center Instant Pixel Starburst Flash (t=0.00..0.24)
		// ================================================================
		if (t <= 0.25) {
			float u0 = clamp(t / 0.24, 0.0, 1.0);
			float pop = smoothstep(0.0, 0.16, u0) * (1.0 - smoothstep(0.38, 1.0, u0));
			float star_rot = seed * 2.39996;
			float n_pts = hash11(seed * 5.1 + 0.7) > 0.45 ? 8.0 : 6.0;
			float spike_phase = abs(sin((ang + star_rot) * n_pts * 0.5));
			float ray_jitter = 0.78 + 0.44 * ang_noise(ang + star_rot, n_pts, seed * 19.3 + 2.7);
			float star_r = (0.14 + 0.24 * pow(spike_phase, 2.2) * ray_jitter) * (0.55 + 0.55 * pop);

			if (pop > 0.04 && r <= star_r + px_step * 1.15) {
				if (r <= star_r * 0.58) {
					hit = true;
					out_col = col_white;
					out_alpha = 1.0;
				} else if (r <= star_r) {
					hit = true;
					out_col = mix(col_accent, col_white, 0.35 * (1.0 - u0));
					out_alpha = 0.96;
				} else if (bayer < pop * 1.35) {
					// Crisp 1px black ink outline around the starburst
					hit = true;
					out_col = col_ink;
					out_alpha = 0.95;
				}
			}
		}
	}

	if (!hit || out_alpha <= 0.02) {
		discard;
	}

	ALBEDO = out_col;
	ALPHA = out_alpha;
}
