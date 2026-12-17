shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;

uniform int bullet_count = 0;
uniform vec4 bullet_pos_r[32];
uniform vec4 bullet_dir_sq[32];
uniform vec4 bullet_color[32];
uniform vec4 bullet_skin_a[32];
uniform vec4 bullet_skin_b[32];
uniform vec4 bullet_skin_c[32];
uniform vec4 bullet_skin_d[32];
uniform vec2 rect_size = vec2(1.0, 1.0);
uniform float influence_mul = 1.05;
uniform float refract_px = 9.0;
// Edge AA in normalized radius (~1px). Keep tiny — no frosted halo.
uniform float edge_aa = 0.010;
uniform float meniscus_w = 0.028;
uniform float specular_pow = 140.0;
uniform float specular_str = 1.25;
uniform float body_alpha = 0.88;
uniform float depth_darken = 0.30;
uniform vec2 light_dir = vec2(-0.40, -0.80);

uniform sampler2D screen_texture : hint_screen_texture, filter_linear;

const int SKIN_N = 16;
const float TAU_F = 6.28318530718;

float _comp4(vec4 v, int i) {
	if (i == 0) return v.x;
	if (i == 1) return v.y;
	if (i == 2) return v.z;
	return v.w;
}

float _skin_at(vec4 a, vec4 b, vec4 c, vec4 d, int i) {
	i = ((i % SKIN_N) + SKIN_N) % SKIN_N;
	if (i < 4) return _comp4(a, i);
	if (i < 8) return _comp4(b, i - 4);
	if (i < 12) return _comp4(c, i - 8);
	return _comp4(d, i - 12);
}

float _skin_radius(vec4 a, vec4 b, vec4 c, vec4 d, float ang) {
	float u = ang / TAU_F;
	if (u < 0.0) {
		u += 1.0;
	}
	float ft = u * float(SKIN_N);
	int i0 = int(floor(ft));
	float f = fract(ft);
	float rm = _skin_at(a, b, c, d, i0 - 1);
	float r0 = _skin_at(a, b, c, d, i0);
	float r1 = _skin_at(a, b, c, d, i0 + 1);
	float r2 = _skin_at(a, b, c, d, i0 + 2);
	float d0 = 0.5 * (r1 - rm);
	float d1 = 0.5 * (r2 - r0);
	float f2 = f * f;
	float f3 = f2 * f;
	return (2.0 * f3 - 3.0 * f2 + 1.0) * r0
		+ (f3 - 2.0 * f2 + f) * d0
		+ (-2.0 * f3 + 3.0 * f2) * r1
		+ (f3 - f2) * d1;
}

void fragment() {
	vec2 p = UV * rect_size;

	float cover = 0.0;
	vec3 col_acc = vec3(0.0);
	float w_acc = 0.0;
	// Hemisphere-normal accumulator for specular (3D droplet, NOT flat radial).
	vec3 n3_acc = vec3(0.0);
	float nd_acc = 0.0;
	vec2 n2_acc = vec2(0.0);

	for (int i = 0; i < 32; i++) {
		if (i >= bullet_count) {
			break;
		}
		vec2 center = bullet_pos_r[i].xy;
		float rad = max(bullet_pos_r[i].z, 1.0);
		float opacity = clamp(bullet_pos_r[i].w, 0.0, 1.0);
		if (opacity <= 0.001) {
			continue;
		}
		vec2 local = p - center;
		float r = length(local);
		if (r > rad * influence_mul * 2.6) {
			continue;
		}
		float ang = atan(local.y, local.x);
		float skin = max(_skin_radius(bullet_skin_a[i], bullet_skin_b[i], bullet_skin_c[i], bullet_skin_d[i], ang), 0.60);
		float R = max(rad * influence_mul * skin, 1.0);
		float nd = r / R;
		// Hard silhouette with ~1px AA only.
		float c = (1.0 - smoothstep(1.0 - edge_aa, 1.0 + edge_aa * 0.15, nd)) * opacity;
		if (c <= 0.001) {
			continue;
		}
		cover = max(cover, c);
		float w = c;
		col_acc += bullet_color[i].rgb * w;
		w_acc += w;
		nd_acc += nd * w;

		// Unit disk coords for fake 3D droplet normal.
		vec2 q = local / R;
		float z2 = max(0.0, 1.0 - dot(q, q));
		vec3 n3 = normalize(vec3(q, sqrt(z2) + 0.001));
		n3_acc += n3 * w;
		vec2 n2 = r > 0.0001 ? local / r : vec2(0.0, -1.0);
		n2_acc += n2 * w;
	}

	if (cover < 0.02) {
		discard;
	}

	vec3 liquid = col_acc / max(w_acc, 0.0001);
	float nd = nd_acc / max(w_acc, 0.0001);
	vec3 N = length(n3_acc) > 0.0001 ? normalize(n3_acc) : vec3(0.0, 0.0, 1.0);
	vec2 n2 = length(n2_acc) > 0.0001 ? normalize(n2_acc) : vec2(0.0, -1.0);

	// Watery depth: clearer center, richer near edge absorption.
	float core = 1.0 - smoothstep(0.0, 0.65, nd);
	vec3 deep = liquid * (1.0 - depth_darken) + vec3(0.02, 0.09, 0.20) * depth_darken;
	vec3 body = mix(deep, liquid * 1.04, clamp(0.35 + 0.65 * core, 0.0, 1.0));

	// Refraction of background through the volume (no outline glow).
	vec2 uv_off = n2 * refract_px * (0.15 + 0.85 * (1.0 - nd)) * cover * SCREEN_PIXEL_SIZE;
	vec3 bg = texture(screen_texture, SCREEN_UV - uv_off).rgb;
	vec3 bg_c = vec3(
		texture(screen_texture, SCREEN_UV - uv_off * 1.05).r,
		bg.g,
		texture(screen_texture, SCREEN_UV - uv_off * 0.95).b
	);
	float tint = mix(0.20, 0.58, core);
	vec3 watery = mix(bg_c, body, tint);

	// Thin meniscus: only a 1-3px band, slight brighten of liquid color (not grey fog).
	float meniscus = smoothstep(1.0 - meniscus_w * 2.0, 1.0 - meniscus_w * 0.4, nd)
		* (1.0 - smoothstep(1.0 - meniscus_w * 0.4, 1.0, nd));
	watery = mix(watery, liquid * 1.18 + vec3(0.12, 0.18, 0.22), meniscus * 0.40);

	// Crisp curved specular on the 3D droplet hemisphere — NEVER a radial spoke.
	vec3 L = normalize(vec3(light_dir, 0.65));
	vec3 V = vec3(0.0, 0.0, 1.0);
	vec3 H = normalize(L + V);
	float ndh = clamp(dot(N, H), 0.0, 1.0);
	float spec = pow(ndh, specular_pow) * specular_str;
	float glint = pow(ndh, specular_pow * 3.2) * 0.85;
	// Narrow crescent / arc on the lit face — no soft flood fill.
	float lit = clamp(dot(N, normalize(vec3(light_dir, 0.55))), 0.0, 1.0);
	float spec_mask = smoothstep(1.0, 0.88, nd) * smoothstep(0.08, 0.25, nd) * smoothstep(0.15, 0.55, lit);
	watery += vec3(spec + glint) * spec_mask;

	// Premultiplied alpha — AA fringe stays chromatic, no grey frosted halo.
	float alpha = clamp(body_alpha * cover, 0.0, 0.96);
	COLOR = vec4(watery * alpha, alpha);
}
