shader_type canvas_item;
render_mode unshaded, blend_mix;

// Retro-print liquid sprite shader: ONE texture tap per pixel, no bullet loops.
// The pre-baked 4x4 atlas stores rounded water-balloon wobble variants:
//   R = two-tone cel body with Bayer transition, G = hard warm-white highlight,
//   B = print ink outline mask, A = binary coverage.
// Instance COLOR = primary cocktail ink (or retro ink for single-effect bullets).
// INSTANCE_CUSTOM.rgb = secondary cocktail ink (equals COLOR.rgb when single-color).
// INSTANCE_CUSTOM.a = low 5 bits (mod 32): atlas variant (0..15) or 16 for impact star;
//   high bits (floor(raw / 32)):
//     +32  (bit 0): HEAVY_OUTLINE — thickened black ink outline synced 1:1 with squash/stretch
//     +64  (bit 1): PIERCE_SPEAR  — bullet body directly warped into a razor spearhead
//     +128 (bit 2): HOMING_GLOW   — bright fluorescent purple body + radial neon halo
//     +256 (bit 3): BOMB_BLACK    — pure black timed-bomb sphere + crisp white highlight
//     +512 (bit 4): OIL_DARK      — dense pitch-black crude tar body + dark oil sheen

varying vec4 inst_custom;
varying vec4 body_col;

// Body opacity: clear centre, thicker rim.
const float CENTER_ALPHA = 0.42;
const float RIM_ALPHA = 0.84;
const float OUTLINE_ALPHA = 0.88;
const float HIGHLIGHT_ALPHA = 0.95;
const float CAUSTIC_ALPHA = 0.80;
const vec3 PAPER = vec3(250.0, 246.0, 237.0) / 255.0;
const vec3 HOMING_PURPLE = vec3(0.784, 0.294, 1.0);   // #C84BFF
const vec3 HOMING_GLOW_COL = vec3(0.875, 0.420, 1.0); // #DF6BFF
const vec3 OIL_CORE_COL = vec3(0.071, 0.063, 0.086);  // #121016
const vec3 OIL_RIM_COL = vec3(0.114, 0.102, 0.133);   // #1D1A22
const vec3 OIL_SHEEN_COL = vec3(0.50, 0.58, 0.70);
const vec3 BOMB_CORE_COL = vec3(0.062, 0.065, 0.082);
const vec3 BOMB_RIM_COL = vec3(0.118, 0.122, 0.148);

void vertex() {
	inst_custom = INSTANCE_CUSTOM;
	body_col = COLOR;
}

float bayer4(vec2 p) {
	vec2 q = mod(floor(p), 4.0);
	vec2 a = mod(q, 2.0);
	vec2 b = floor(q * 0.5);
	float lo = mod(2.0 * a.x + 3.0 * a.y, 4.0);
	float hi = mod(2.0 * b.x + 3.0 * b.y, 4.0);
	return (4.0 * lo + hi + 0.5) / 16.0;
}

void fragment() {
	float raw = floor(inst_custom.a + 0.5);
	float v = mod(raw, 32.0);
	float mask = floor(raw / 32.0);
	bool has_heavy_outline = mod(mask, 2.0) >= 0.5;
	bool has_pierce_spear = mod(floor(mask / 2.0), 2.0) >= 0.5;
	bool has_homing_glow = mod(floor(mask / 4.0), 2.0) >= 0.5;
	bool has_bomb_black = mod(floor(mask / 8.0), 2.0) >= 0.5;
	bool has_oil_dark = mod(floor(mask / 16.0), 2.0) >= 0.5;

	bool is_star = v > 15.5 && v < 17.5;
	float atlas_v = is_star ? 0.0 : clamp(v, 0.0, 15.0);
	vec2 cell = vec2(mod(atlas_v, 4.0), floor(atlas_v / 4.0));

	// Local position in unit-radius space (atlas cell is 64 px, centre (36, 32), unit 15 px).
	vec2 lp = (UV * 64.0 - vec2(36.0, 32.0)) / 15.0;

	vec3 ink = vec3(22.0 / 255.0);
	vec3 col = body_col.rgb;
	float out_a = 1.0;
	bool is_outer_glow = false;

	if (is_star) {
		// Sharp four-point Y2K star, drawn only by impact/splash instances.
		vec2 p = abs(lp);
		vec2 root_p = pow(p / 1.5, vec2(0.65));
		float outer = root_p.x + root_p.y;
		if (outer > 1.0) {
			discard;
		}
		col = body_col.rgb;
		vec2 inner_p = pow(p / 1.12, vec2(0.65));
		if (p.x + p.y < 0.30) {
			col = PAPER;
		}
		if (inner_p.x + inner_p.y > 1.0) {
			col = ink;
		}
	} else {
		float nd = 0.0;
		bool is_outline = false;
		bool is_highlight = false;
		float cel_r = 1.0;

		// Compute single atlas sample coordinate (strictly one texture tap per pixel).
		float max_w = has_heavy_outline ? 0.94 : 0.84;
		float tip_x = 1.76;
		float shoulder_x = -0.22;
		float tail_x = -1.26;
		float half_w = 0.0;
		float edge_d = -1.0;
		vec2 sample_lp = has_heavy_outline ? (lp * 0.89) : lp;
		if (has_pierce_spear) {
			if (lp.x >= shoulder_x && lp.x <= tip_x) {
				float tf = (lp.x - shoulder_x) / (tip_x - shoulder_x);
				half_w = max_w * pow(clamp(1.0 - tf, 0.0, 1.0), 0.78);
				edge_d = min((half_w - abs(lp.y)) * 0.90, (tip_x - lp.x) * 0.46);
			} else if (lp.x >= tail_x && lp.x < shoulder_x) {
				float tr = (shoulder_x - lp.x) / (shoulder_x - tail_x);
				half_w = max_w * sqrt(clamp(1.0 - tr * tr, 0.0, 1.0));
				float tail_r = length(vec2(tr, lp.y / max_w));
				edge_d = (1.0 - tail_r) * max_w;
			}
			sample_lp = vec2(clamp(lp.x / 1.55, -0.92, 0.92), clamp(lp.y / max(half_w, 0.12), -0.92, 0.92));
		}
		vec2 local_uv = clamp((sample_lp * 15.0 + vec2(36.0, 32.0)) / 64.0, vec2(0.008), vec2(0.992));
		vec4 t = texture(TEXTURE, (cell + local_uv) * 0.25);

		if (has_pierce_spear) {
			// Direct bullet-body warp into a sharp liquid spearhead along +X.
			bool inside_spear = (lp.x <= tip_x && lp.x >= tail_x && abs(lp.y) <= half_w);
			if (!inside_spear) {
				if (has_homing_glow) {
					float gx = max(max(tail_x - lp.x, lp.x - tip_x), 0.0);
					float gy = max(abs(lp.y) - half_w, 0.0);
					float gd = length(vec2(gx, gy));
					if (gd < 0.52) {
						col = HOMING_GLOW_COL;
						out_a = pow(1.0 - smoothstep(0.0, 0.52, gd), 1.65) * 0.62;
						is_outer_glow = true;
					} else {
						discard;
					}
				} else {
					discard;
				}
			}
			if (!is_outer_glow) {
				float outline_w = has_heavy_outline ? 0.34 : 0.175;
				is_outline = edge_d < outline_w;
				nd = clamp(1.0 - edge_d / max_w, 0.0, 1.0);
				cel_r = t.r;
				bool ridge_hl = (lp.y < -0.05 && lp.y > -0.34 && lp.x > -0.35 && lp.x < 1.08 && abs(lp.y) < half_w * 0.68);
				is_highlight = (ridge_hl || t.g >= 0.5) && !is_outline;
			}
		} else {
			// Standard water-balloon bead; HEAVY_OUTLINE expands sample space 1:1 with squash/stretch.
			if (t.a < 0.5) {
				if (has_homing_glow) {
					float nd_raw = length(lp);
					if (nd_raw < 1.52) {
						col = HOMING_GLOW_COL;
						out_a = pow(1.0 - smoothstep(0.90, 1.52, nd_raw), 1.6) * 0.60;
						is_outer_glow = true;
					} else {
						discard;
					}
				} else {
					discard;
				}
			}
			if (!is_outer_glow) {
				nd = clamp(length(sample_lp), 0.0, 1.0);
				is_outline = (t.b >= 0.5) || (has_heavy_outline && nd >= 0.68);
				is_highlight = (t.g >= 0.5) && !is_outline;
				cel_r = t.r;
			}
		}

		if (!is_outer_glow) {
			if (has_bomb_black) {
				// Pure black timed-bomb sphere with crisp hard white upper-left highlight.
				float rim_t = smoothstep(0.45, 0.92, nd);
				col = mix(BOMB_CORE_COL, BOMB_RIM_COL, rim_t);
				if (cel_r < 0.89) {
					col *= 0.72;
				}
				out_a = 0.98;
				if (is_highlight) {
					col = vec3(0.99, 0.99, 1.0);
					out_a = 0.98;
				}
				if (is_outline) {
					col = vec3(0.03, 0.03, 0.04);
					out_a = 1.0;
				}
			} else if (has_oil_dark) {
				// Dense pitch-black crude tar with dark oily specular sheen.
				float rim_t = smoothstep(0.42, 0.94, nd);
				vec3 sec_col = inst_custom.rgb;
				float multi_delta = length(sec_col - body_col.rgb);
				vec3 base_oil = mix(OIL_CORE_COL, OIL_RIM_COL, rim_t);
				if (multi_delta > 0.12) {
					float layer_t = smoothstep(-0.18, 0.22, lp.y * 0.85 + lp.x * 0.35);
					base_oil = mix(base_oil, sec_col * 0.35, layer_t * 0.45);
				}
				if (cel_r < 0.89) {
					base_oil *= 0.76;
				}
				col = base_oil;
				out_a = mix(0.88, 0.98, rim_t);
				float ang = atan(lp.y, lp.x);
				float da = abs(ang - 0.80);
				float arc = 1.0 - smoothstep(0.42, 0.95, da);
				float band = smoothstep(0.56, 0.68, nd) * (1.0 - smoothstep(0.80, 0.90, nd));
				col = mix(col, OIL_SHEEN_COL, arc * band * 0.55);
				if (is_highlight) {
					col = mix(OIL_SHEEN_COL, PAPER, 0.55);
					out_a = 0.94;
				}
				if (is_outline) {
					col = vec3(0.04, 0.04, 0.05);
					out_a = 0.98;
				}
			} else {
				// Stratified cocktail layer: crisp angled split between primary (upper/core)
				// and secondary (lower/rim) so multi-effect droplets stay vibrant without turning muddy.
				vec3 pri_col = body_col.rgb;
				vec3 sec_col = inst_custom.rgb;
				if (has_homing_glow) {
					float multi_d0 = length(sec_col - pri_col);
					if (multi_d0 <= 0.04) {
						pri_col = HOMING_PURPLE;
						sec_col = HOMING_GLOW_COL;
					} else {
						pri_col = mix(pri_col, HOMING_PURPLE, 0.38);
						sec_col = mix(sec_col, HOMING_GLOW_COL, 0.42);
					}
				}
				float multi_delta = length(sec_col - pri_col);
				float layer_t = smoothstep(-0.18, 0.22, lp.y * 0.85 + lp.x * 0.35);
				vec3 cocktail_rgb = multi_delta > 0.02 ? mix(pri_col, sec_col, layer_t) : pri_col;

				vec3 shadow_col = mix(body_col.rgb, ink, 0.10);
				if (multi_delta > 0.02 || has_homing_glow) {
					shadow_col = mix(cocktail_rgb, ink, 0.10);
				}
				vec3 base = cel_r < 0.89 ? shadow_col : cocktail_rgb;

				vec3 clear_col = mix(base, PAPER, has_homing_glow ? 0.24 : 0.10);
				float lum = dot(cocktail_rgb, vec3(0.299, 0.587, 0.114));
				vec3 deep_col = mix(vec3(lum), cocktail_rgb, 1.25) * (has_homing_glow ? 0.98 : 0.80);
				deep_col = clamp(deep_col, vec3(0.0), vec3(1.0));
				if (cel_r < 0.89) {
					deep_col = mix(deep_col, ink, 0.10);
				}
				float rim_t = smoothstep(0.58, 0.94, nd);
				col = mix(clear_col, deep_col, rim_t);
				out_a = mix(has_homing_glow ? 0.68 : CENTER_ALPHA, has_homing_glow ? 0.95 : RIM_ALPHA, smoothstep(0.62, 0.97, nd));

				float ang = atan(lp.y, lp.x);
				float da = abs(ang - 0.80);
				float arc = 1.0 - smoothstep(0.42, 0.95, da);
				float band = smoothstep(0.56, 0.68, nd) * (1.0 - smoothstep(0.80, 0.90, nd));
				float caustic = arc * band;
				vec3 caustic_src = multi_delta > 0.02 ? mix(pri_col, sec_col, 0.60) : pri_col;
				vec3 caustic_col = mix(caustic_src, PAPER, 0.72);
				col = mix(col, caustic_col, caustic * 0.95);
				out_a = mix(out_a, CAUSTIC_ALPHA, caustic * 0.7);

				if (has_homing_glow) {
					col = clamp(mix(col, HOMING_GLOW_COL, 0.22 * rim_t), vec3(0.0), vec3(1.0));
				}

				if (is_highlight) {
					col = PAPER;
					out_a = HIGHLIGHT_ALPHA;
				}
				if (is_outline) {
					col = ink;
					out_a = has_heavy_outline ? 0.98 : OUTLINE_ALPHA;
				}
			}
		}
	}

	// Fade with hard 1-bit dots instead of translucent edges (skip dither on soft outer glow).
	if (!is_outer_glow && body_col.a < 0.8 && body_col.a <= bayer4(FRAGCOORD.xy)) {
		discard;
	}
	COLOR = vec4(col, out_a * body_col.a);
}
