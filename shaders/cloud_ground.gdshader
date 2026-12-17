shader_type canvas_item;
render_mode unshaded, blend_mix;

// Layered 2.5D cloud RIDGES — Ghibli / Kirby / Paper Mario style.
// Far (screen top) → near (screen bottom): each row overlaps the one behind.
// GL Compatibility / WebGL2. NO grid clips, NO flat fBM fog plane, NO donut halos.
// layer_mode 0 = CloudBack (all ridges), 1 = CloudFront (only ridges with row_y > unit.foot_y)

uniform vec2 world_origin = vec2(0.0);
uniform vec2 rect_size = vec2(1.0);
uniform float cloud_time = 0.0;
uniform float phase_blend = 0.0;
uniform vec3 sun_dir = vec3(0.42, -0.55, 0.72);
uniform float layer_mode = 0.0;

uniform sampler2D floor_tex : hint_default_white, filter_linear, repeat_enable;
uniform float tile_world_size = 460.0;
uniform float has_floor_tex = 0.0;

uniform int dent_count = 0;
uniform vec4 dents[64]; // xy=pos, z=radius, w=depth

uniform int unit_count = 0;
uniform vec4 units[32]; // xy=foot, z=radius, w=body_height upward

const int MAX_DENTS = 64;
const int MAX_UNITS = 32;
const float ROW_SPACING = 50.0;
// Rows checked per pixel: base_row-1 .. base_row+5 (covers denser rows + dented crests pushed down).
const int ROW_LOOKAHEAD = 7;
const float ROW_START_OFFSET = -1.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	mat2 m = mat2(vec2(1.6, 1.2), vec2(-1.2, 1.6));
	for (int i = 0; i < 4; i++) {
		v += a * value_noise(p);
		p = m * p;
		a *= 0.5;
	}
	return v;
}

vec3 palette_top(float phase) {
	vec3 day_c = vec3(1.0, 0.992, 0.976); // #FFFDF9
	vec3 prep_c = vec3(0.99, 0.88, 0.74);
	vec3 night_c = vec3(0.863, 0.902, 1.0); // #DCE6FF
	if (phase < 1.0) {
		return mix(day_c, prep_c, clamp(phase, 0.0, 1.0));
	}
	return mix(prep_c, night_c, clamp(phase - 1.0, 0.0, 1.0));
}

vec3 palette_mid(float phase) {
	vec3 day_c = vec3(0.90, 0.94, 0.99);
	vec3 prep_c = vec3(0.88, 0.68, 0.60);
	vec3 night_c = vec3(0.55, 0.62, 0.84);
	if (phase < 1.0) {
		return mix(day_c, prep_c, clamp(phase, 0.0, 1.0));
	}
	return mix(prep_c, night_c, clamp(phase - 1.0, 0.0, 1.0));
}

vec3 palette_bot(float phase) {
	vec3 day_c = vec3(0.70, 0.84, 0.96);
	vec3 prep_c = vec3(0.52, 0.38, 0.52);
	vec3 night_c = vec3(0.28, 0.36, 0.58);
	if (phase < 1.0) {
		return mix(day_c, prep_c, clamp(phase, 0.0, 1.0));
	}
	return mix(prep_c, night_c, clamp(phase - 1.0, 0.0, 1.0));
}

vec3 palette_ao(float phase) {
	vec3 day_c = vec3(0.52, 0.66, 0.86);
	vec3 prep_c = vec3(0.38, 0.26, 0.44);
	vec3 night_c = vec3(0.14, 0.18, 0.36);
	if (phase < 1.0) {
		return mix(day_c, prep_c, clamp(phase, 0.0, 1.0));
	}
	return mix(prep_c, night_c, clamp(phase - 1.0, 0.0, 1.0));
}

vec3 floor_tint(float phase) {
	vec3 day_t = vec3(0.88, 0.86, 0.82);
	vec3 prep_t = vec3(0.98, 0.86, 0.76);
	vec3 night_t = vec3(0.38, 0.42, 0.60);
	if (phase < 1.0) {
		return mix(day_t, prep_t, clamp(phase, 0.0, 1.0));
	}
	return mix(prep_t, night_t, clamp(phase - 1.0, 0.0, 1.0));
}

vec3 sample_floor(vec2 world_pos) {
	float tw = max(tile_world_size, 8.0);
	if (has_floor_tex < 0.5) {
		float n = fbm(world_pos * 0.02);
		return vec3(0.36, 0.34, 0.30) * (0.85 + 0.25 * n);
	}
	return texture(floor_tex, world_pos / tw).rgb;
}

// Soft scalloped dome: one cumulus lobe along X for a given row.
float soft_dome(float px, float center, float half_w, float peak) {
	float t = abs(px - center) / max(half_w, 1.0);
	if (t >= 1.0) {
		return 0.0;
	}
	// Smooth half-ellipse (not a hard semicircle).
	float h = sqrt(max(1.0 - t * t, 0.0));
	// Keep fuller round tops (less pointy / less finger-like).
	h = mix(h, h * h * (3.0 - 2.0 * h), 0.35);
	return peak * h;
}

// Smooth union so neighbouring lobes merge into one plump cotton puff instead of sharp V valleys.
float smax(float a, float b, float k) {
	float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
	return mix(a, b, h) + k * h * (1.0 - h);
}

// Multi-scale scalloped ridge height above the row foot line (screen -Y = up).
float ridge_height(float px, float row_f) {
	float seed = hash21(vec2(row_f * 0.17, 9.1));
	float seed2 = hash21(vec2(row_f * 0.31, 3.7));
	float drift = cloud_time * (1.1 + seed * 0.6);
	// Strong per-row phase offset so layers don't stack into a wallpaper grid.
	float x = px + drift * 8.0 + seed * 160.0 + seed2 * 47.0 + sin(row_f * 1.7) * 28.0;

	// Large overlapping cumulus packs — staggered per row.
	float phase0 = seed * 6.28;
	float spacing0 = 118.0 + seed * 20.0;
	float i0 = floor(x / spacing0);
	float h0 = 0.0;
	for (int k = -2; k <= 2; k++) {
		float ck = (i0 + float(k) + 0.5 + (hash21(vec2(i0 + float(k), row_f)) - 0.5) * 0.28) * spacing0;
		float pk = mix(48.0, 70.0, hash21(vec2(ck * 0.01, row_f + 1.3)));
		float hw = mix(72.0, 100.0, hash21(vec2(ck * 0.013, row_f + 2.7)));
		h0 = smax(h0, soft_dome(x, ck, hw, pk), 10.0);
	}

	// Mid lobes — fill valleys, stagger differently.
	float spacing1 = 62.0 + fract(seed * 7.1) * 14.0;
	float i1 = floor((x + 31.0) / spacing1);
	float h1 = 0.0;
	for (int k = -2; k <= 2; k++) {
		float ck = (i1 + float(k) + 0.5 + (hash21(vec2(i1 + float(k), row_f + 5.0)) - 0.5) * 0.32) * spacing1;
		float pk = mix(18.0, 32.0, hash21(vec2(ck * 0.02, row_f + 4.1)));
		float hw = mix(36.0, 56.0, hash21(vec2(ck * 0.017, row_f + 6.2)));
		h1 = smax(h1, soft_dome(x + 17.0, ck, hw, pk), 8.0);
	}

	// Tiny fluff perturbation along the crest.
	float fluff = fbm(vec2(x * 0.03, row_f * 0.5)) * 7.0;
	float h = h0 + h1 * 0.85 + fluff;
	return clamp(h, 28.0, 105.0);
}

// Physical sag of the crest under unit/trail weight — NOT a donut halo.
// Returns sag amount in pixels (positive = crest pushed downward on screen = +Y).
float dent_sag_at(float px, float row_y) {
	float sag = 0.0;
	float bulge = 0.0; // unused here; applied as lateral lift via negative sag nearby
	for (int i = 0; i < MAX_DENTS; i++) {
		if (i >= dent_count) {
			break;
		}
		vec4 d = dents[i];
		float rad = max(d.z, 8.0);
		float dep = d.w;
		float dx = px - d.x;
		float dy = row_y - d.y;
		// Affect the ridge whose foot line is near the unit (same-ish row band).
		float row_w = ROW_SPACING * 1.35;
		float along = exp(-0.5 * (dy * dy) / (row_w * row_w));
		// Rows BEHIND the unit/footprint (row_y < d.y, further up screen) stay full and undented;
		// only the ridge under the feet and just in front sags.
		along *= smoothstep(-10.0, 6.0, dy);
		float nd = abs(dx) / rad;
		if (nd < 1.45 && along > 0.015) {
			float t = 1.0 - clamp(nd / 1.45, 0.0, 1.0);
			float bowl = t * t * (3.0 - 2.0 * t);
			// Push crest down ~20–40px — clear marshmallow sit-in.
			sag += dep * bowl * along * 30.0;
		}
		// Soft side bulge: slight crest LIFT just outside the bowl (pushed fluff).
		if (nd > 0.75 && nd < 1.95 && along > 0.015) {
			float u = (nd - 0.75) / 1.2;
			float ring = pow(sin(3.14159 * clamp(u, 0.0, 1.0)), 1.05);
			sag -= dep * ring * along * 9.0; // negative sag = crest rises
		}
	}
	return sag;
}

// Shade one ridge layer at pixel (px, py). Returns premultiplied-ish rgb+a via out params.
void shade_ridge(
	float px,
	float py,
	float row_f,
	out vec3 rgb,
	out float alpha,
	out float crest_out
) {
	rgb = vec3(0.0);
	alpha = 0.0;
	float row_y = row_f * ROW_SPACING;
	float rh = ridge_height(px, row_f);
	float sag = dent_sag_at(px, row_y);
	float crest_y = row_y - rh + sag;
	crest_out = crest_y;

	// d >= 0 → inside / below the crest (cloud body). Soft AA + fluff.
	float fluff_edge = fbm(vec2(px * 0.048, row_f + py * 0.01)) * 3.4;
	float d = py - crest_y + fluff_edge;
	float edge_a = smoothstep(-4.0, 5.5, d);
	if (edge_a <= 0.001) {
		return;
	}

	// How deep into this ridge body (0 at crest, 1 near next row / deep).
	float body_depth = clamp(d / max(rh * 0.95, 20.0), 0.0, 1.0);

	vec3 top_c = palette_top(phase_blend);
	vec3 mid_c = palette_mid(phase_blend);
	vec3 bot_c = palette_bot(phase_blend);
	vec3 ao_c = palette_ao(phase_blend);

	// Sunlit rim: cream/silver in the top 0~24px of the ridge.
	float rim = 1.0 - smoothstep(0.0, 32.0, d);
	float fluff_tex = 0.88 + 0.12 * fbm(vec2(px * 0.055, crest_y * 0.04 + row_f));

	// Keep body relatively light so layers read as soft pillows, not dark pillars.
	rgb = mix(mid_c, bot_c, body_depth * 0.48);
	rgb = mix(rgb, top_c, rim * 1.0 * fluff_tex);

	// Soft volume darkening deeper in the body.
	rgb = mix(rgb, ao_c, body_depth * body_depth * 0.28);

	// Dent bowl: cool shadow inside the sagged crease (not a bright ring).
	float sag_n = clamp(sag / 28.0, 0.0, 1.0);
	if (sag_n > 0.0) {
		rgb = mix(rgb, ao_c * 0.85, sag_n * (0.35 + 0.45 * body_depth));
	}

	// Inter-row AO: darken near the crest from the row in FRONT of this one
	// (the next higher row_idx casts soft shadow onto us). Approximated by
	// checking distance from the next row's crest.
	float next_row = row_f + 1.0;
	float next_rh = ridge_height(px, next_row);
	float next_sag = dent_sag_at(px, next_row * ROW_SPACING);
	float next_crest = next_row * ROW_SPACING - next_rh + next_sag;
	// Shadow band just under the front ridge's crest, falling onto this row.
	float shadow_d = next_crest - py; // >0 means we're above (behind) the front crest line? 
	// Front row is at larger Y. Its crest sits below its row_y. Shadow falls on
	// pixels of THIS row that sit near/under where the front crest overlaps us.
	float under_front = smoothstep(18.0, -6.0, py - next_crest);
	float near_front_body = 1.0 - smoothstep(0.0, ROW_SPACING * 0.85, next_crest - crest_y);
	float cast_ao = under_front * near_front_body * 0.88;
	rgb = mix(rgb, ao_c, cast_ao);

	// Side sun kiss.
	float side = clamp(0.5 + 0.5 * sin((px + cloud_time * 20.0) * 0.01) * sign(sun_dir.x + 0.001), 0.0, 1.0);
	rgb += top_c * side * rim * 0.06;

	// Cover until roughly the next row foot (overlap fills gaps).
	// Cover enough to hide the row behind (~50%+ overlap) without tall finger shafts.
	float cover_h = max(rh * 0.92 + ROW_SPACING * 0.70, ROW_SPACING * 1.25);
	float cover_a = 1.0 - smoothstep(cover_h * 0.70, cover_h, d);
	alpha = clamp(edge_a * cover_a, 0.0, 1.0);
	alpha = clamp(alpha * 0.99, 0.0, 0.995);
}

// Soft lower-body mask for a unit (0 outside → 1 over feet/shins). Never a hard rect.
float unit_lower_mask(float px, float py, vec4 u) {
	float ur = max(u.z, 8.0);
	float uh = max(u.w, 36.0);
	// Soft sideways falloff only — TOP edge of occlusion comes from ridge crest, not a flat cut.
	float side = 1.0 - smoothstep(ur * 1.15, ur * 1.85, abs(px - u.x));
	// Allow from mid-shin down past the feet a bit; head stays clear.
	float above = u.y - py;
	float below_chest = smoothstep(uh * 0.52, uh * 0.30, above); // 1 near feet, 0 at chest+
	float not_far_below = 1.0 - smoothstep(ur * 0.9, ur * 1.8, py - u.y);
	return clamp(side * below_chest * not_far_below, 0.0, 1.0);
}

// Among units covering this pixel, pick the foremost foot line + combined soft mask.
void front_unit_query(float px, float py, out float ref_y, out float mask) {
	ref_y = -1.0e9;
	mask = 0.0;
	for (int ui = 0; ui < MAX_UNITS; ui++) {
		if (ui >= unit_count) {
			break;
		}
		vec4 u = units[ui];
		float m = unit_lower_mask(px, py, u);
		if (m > 0.001) {
			mask = max(mask, m);
			if (u.y > ref_y) {
				ref_y = u.y;
			}
		}
	}
}

void fragment() {
	vec2 world_pos = world_origin + UV * rect_size;
	float px = world_pos.x;
	float py = world_pos.y;
	bool front_pass = layer_mode > 0.5;

	vec3 floor_c = sample_floor(world_pos) * floor_tint(phase_blend);

	float base_row = floor(py / ROW_SPACING) + ROW_START_OFFSET;
	float ref_y = -1.0e9;
	float umask = 0.0;
	if (front_pass) {
		front_unit_query(px, py, ref_y, umask);
	}

	if (front_pass && umask < 0.012) {
		COLOR = vec4(0.0);
	} else if (front_pass) {
		// Front ridges only, gated by soft unit lower-body mask (no rectangular envelope).
		vec3 col = vec3(0.0);
		float cov = 0.0;
		bool any = false;
		for (int ri = 0; ri < ROW_LOOKAHEAD; ri++) {
			float row_f = base_row + float(ri);
			float row_y = row_f * ROW_SPACING;
			if (row_y <= ref_y + 1.0) {
				continue;
			}
			vec3 rcol;
			float ra;
			float crest;
			shade_ridge(px, py, row_f, rcol, ra, crest);
			if (ra > 0.001) {
				if (!any) {
					col = rcol;
					cov = ra;
					any = true;
				} else {
					col = mix(col, rcol, ra);
					cov = cov + ra * (1.0 - cov);
				}
			}
		}
		float a = clamp(cov * umask, 0.0, 0.98);
		if (a < 0.012) {
			COLOR = vec4(0.0);
		} else {
			COLOR = vec4(col, a);
		}
	} else {
		vec3 col = floor_c;
		float cov = 0.0;
		for (int ri = 0; ri < ROW_LOOKAHEAD; ri++) {
			float row_f = base_row + float(ri);
			vec3 rcol;
			float ra;
			float crest;
			shade_ridge(px, py, row_f, rcol, ra, crest);
			if (ra > 0.001) {
				col = mix(col, rcol, ra);
				cov = max(cov, ra);
			}
		}
		float deep_sag = 0.0;
		for (int i = 0; i < MAX_DENTS; i++) {
			if (i >= dent_count) { break; }
			vec4 d = dents[i];
			float nd = length(world_pos - d.xy) / max(d.z, 1.0);
			if (nd < 1.0) {
				float t = 1.0 - nd;
				deep_sag = max(deep_sag, d.w * t * t);
			}
		}
		float open = smoothstep(1.8, 3.4, deep_sag);
		col = mix(col, floor_c * 0.50, open * (1.0 - cov) * 0.30);
		COLOR = vec4(col, 1.0);
	}
}
