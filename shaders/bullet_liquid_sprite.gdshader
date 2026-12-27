shader_type canvas_item;
render_mode unshaded, blend_mix;

// Retro-print liquid sprite shader: ONE texture tap per pixel, no bullet loops.
// The pre-baked 4x4 atlas stores rounded water-balloon wobble variants:
//   R = two-tone cel body with Bayer transition, G = hard warm-white highlight,
//   B = print ink outline mask, A = binary coverage.
// Instance COLOR = retro ink selected by LiquidLowCostRenderer.retro_ink().
// INSTANCE_CUSTOM.a = atlas variant index (0..15), or 16 for an impact star.

varying vec4 inst_custom;
varying vec4 body_col;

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
		vec3 shadow_col = mix(body_col.rgb, ink, 0.32);
		col = t.r < 0.89 ? shadow_col : body_col.rgb;
		if (t.g >= 0.5) {
			col = vec3(250.0, 246.0, 237.0) / 255.0;
		}
		if (t.b >= 0.5) {
			col = ink;
		}
	}

	// Fade with hard 1-bit dots instead of translucent edges.
	if (body_col.a < 0.8 && body_col.a <= bayer4(FRAGCOORD.xy)) {
		discard;
	}
	COLOR = vec4(col, 1.0);
}
