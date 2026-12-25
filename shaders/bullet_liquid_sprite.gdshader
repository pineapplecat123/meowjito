shader_type canvas_item;
render_mode unshaded, blend_mix;

// Low-cost liquid droplet sprite shader: ONE texture tap per pixel, no bullet loops,
// no screen-texture refraction. The pre-baked 4x4 atlas stores teardrop variants:
//   R = body shading (lit cocktail body), G = white specular / glints,
//   B = rim / meniscus mask, A = coverage.
// Instance COLOR = cocktail tint, INSTANCE_CUSTOM.rgb = rim colour,
// INSTANCE_CUSTOM.a = atlas variant index (0..15).

varying vec4 inst_custom;
varying vec4 body_col;

void vertex() {
	inst_custom = INSTANCE_CUSTOM;
	body_col = COLOR;
}

void fragment() {
	float v = floor(inst_custom.a + 0.5);
	vec2 cell = vec2(mod(v, 4.0), floor(v / 4.0));
	// Half-texel inset keeps linear filtering inside the chosen atlas cell.
	vec2 uv = (cell + clamp(UV, vec2(0.008), vec2(0.992))) * 0.25;
	vec4 t = texture(TEXTURE, uv);
	if (t.a < 0.004) {
		discard;
	}
	vec3 tint = body_col.rgb;
	float lum = dot(tint, vec3(0.299, 0.587, 0.114));
	vec3 vivid = clamp(mix(vec3(lum), tint, 1.4) * 1.25, 0.0, 1.0);
	vivid = clamp(mix(vivid, vec3(0.30, 0.88, 1.0) * max(lum, 0.35) * 1.35, 0.12), 0.0, 1.0);
	vec3 col = vivid * (t.r * 1.35);
	vec3 rim = mix(inst_custom.rgb, vec3(0.85, 0.98, 1.0), 0.35);
	col = mix(col, rim * 1.15, t.b * 0.85);
	col += vec3(t.g);
	COLOR = vec4(min(col, vec3(1.0)), t.a * body_col.a);
}
