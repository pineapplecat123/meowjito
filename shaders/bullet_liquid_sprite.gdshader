shader_type canvas_item;
render_mode unshaded, blend_mix;

// Retro-print liquid sprite shader: ONE texture tap per pixel, no bullet loops.
// The pre-baked 4x4 atlas stores rounded water-balloon wobble variants:
//   R = two-tone cel body with Bayer transition, G = hard warm-white highlight,
//   B = print ink outline mask, A = binary coverage.
// Instance COLOR = primary cocktail ink (or retro ink for single-effect bullets).
// INSTANCE_CUSTOM.rgb = secondary cocktail ink (equals COLOR.rgb when single-color).
// INSTANCE_CUSTOM.a = atlas variant index (0..15), or 16 for an impact star.
//
// Translucent water-bead look (v3): the body is see-through in the middle so the
// ground shows through, the inner rim thickens and deepens (Fresnel-like liquid
// thickness), a soft caustic crescent glows on the lower-right inner wall
// opposite the upper-left highlight, and the cel shadow is lightened.

varying vec4 inst_custom;
varying vec4 body_col;

// Body opacity: clear centre, thicker rim.
const float CENTER_ALPHA = 0.42;
const float RIM_ALPHA = 0.84;
const float OUTLINE_ALPHA = 0.88;
const float HIGHLIGHT_ALPHA = 0.95;
const float CAUSTIC_ALPHA = 0.80;
const vec3 PAPER = vec3(250.0, 246.0, 237.0) / 255.0;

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
	float v = floor(inst_custom.a + 0.5);
	bool is_star = v > 15.5;
	float atlas_v = is_star ? 0.0 : v;
	vec2 cell = vec2(mod(atlas_v, 4.0), floor(atlas_v / 4.0));
	vec2 uv = (cell + clamp(UV, vec2(0.008), vec2(0.992))) * 0.25;
	vec4 t = texture(TEXTURE, uv);

	vec3 ink = vec3(22.0 / 255.0);
	vec3 col;
	float out_a = 1.0;
	if (is_star) {
		// Sharp four-point Y2K star, drawn only by impact/splash instances.
		vec2 p = abs((UV * 64.0 - vec2(36.0, 32.0)) / 15.0);
		// A slightly fuller astroid remains readable at mobile portrait size.
		vec2 root_p = pow(p / 1.5, vec2(0.65));
		float outer = root_p.x + root_p.y;
		if (outer > 1.0) {
			discard;
		}
		col = body_col.rgb;
		vec2 inner_p = pow(p / 1.12, vec2(0.65));
		if (p.x + p.y < 0.30) {
			col = vec3(250.0, 246.0, 237.0) / 255.0;
		}
		if (inner_p.x + inner_p.y > 1.0) {
			col = ink;
		}
	} else {
		if (t.a < 0.5) {
			discard;
		}
		// Local position in unit-radius space (atlas cell is 64 px, centre (36, 32), unit 15 px).
		vec2 lp = (UV * 64.0 - vec2(36.0, 32.0)) / 15.0;
		float nd = clamp(length(lp), 0.0, 1.0);

		// Stratified cocktail layer: crisp angled split between primary (upper/core)
		// and secondary (lower/rim) so multi-effect droplets stay vibrant without turning muddy.
		vec3 sec_col = inst_custom.rgb;
		float multi_delta = length(sec_col - body_col.rgb);
		float layer_t = smoothstep(-0.18, 0.22, lp.y * 0.85 + lp.x * 0.35);
		vec3 cocktail_rgb = multi_delta > 0.02 ? mix(body_col.rgb, sec_col, layer_t) : body_col.rgb;

		// Lightened cel shadow: a softer, thinner tone instead of a heavy dark crescent.
		vec3 shadow_col = mix(body_col.rgb, ink, 0.10);
		if (multi_delta > 0.02) {
			shadow_col = mix(cocktail_rgb, ink, 0.10);
		}
		vec3 base = t.r < 0.89 ? shadow_col : cocktail_rgb;

		// Centre: slightly clearer, a touch of paper light so the ground reads through.
		vec3 clear_col = mix(base, PAPER, 0.10);
		// Rim: deeper, more saturated liquid thickness.
		float lum = dot(cocktail_rgb, vec3(0.299, 0.587, 0.114));
		vec3 deep_col = mix(vec3(lum), cocktail_rgb, 1.25) * 0.80;
		deep_col = clamp(deep_col, vec3(0.0), vec3(1.0));
		if (t.r < 0.89) {
			deep_col = mix(deep_col, ink, 0.10);
		}
		float rim_t = smoothstep(0.58, 0.94, nd);
		col = mix(clear_col, deep_col, rim_t);
		out_a = mix(CENTER_ALPHA, RIM_ALPHA, smoothstep(0.62, 0.97, nd));

		// Caustic crescent on the lower-right inner wall (light comes from upper-left).
		float ang = atan(lp.y, lp.x);
		float da = abs(ang - 0.80);
		float arc = 1.0 - smoothstep(0.42, 0.95, da);
		float band = smoothstep(0.56, 0.68, nd) * (1.0 - smoothstep(0.80, 0.90, nd));
		float caustic = arc * band;
		vec3 caustic_src = multi_delta > 0.02 ? mix(body_col.rgb, sec_col, 0.60) : body_col.rgb;
		vec3 caustic_col = mix(caustic_src, PAPER, 0.72);
		col = mix(col, caustic_col, caustic * 0.95);
		out_a = mix(out_a, CAUSTIC_ALPHA, caustic * 0.7);

		if (t.g >= 0.5) {
			col = PAPER;
			out_a = HIGHLIGHT_ALPHA;
		}
		if (t.b >= 0.5) {
			col = ink;
			out_a = OUTLINE_ALPHA;
		}
	}

	// Fade with hard 1-bit dots instead of translucent edges.
	if (body_col.a < 0.8 && body_col.a <= bayer4(FRAGCOORD.xy)) {
		discard;
	}
	COLOR = vec4(col, out_a * body_col.a);
}
