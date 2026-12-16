shader_type canvas_item;
render_mode unshaded, blend_mix;

uniform int bullet_count = 0;
uniform vec4 bullet_pos_r[32];
uniform vec4 bullet_dir_sq[32];
uniform vec4 bullet_color[32];
uniform vec4 bullet_skin_a[32];
uniform vec4 bullet_skin_b[32];
uniform vec4 bullet_skin_c[32];
uniform vec4 bullet_skin_d[32];
uniform vec2 rect_size = vec2(1.0, 1.0);
uniform float influence_mul = 2.35;
uniform float threshold = 0.42;
// Outline refraction: bend the background along the density gradient.
uniform float refract_px = 14.0;
uniform float rim_soft = 0.72;
uniform float rim_mix = 0.95;
uniform float rim_boost = 0.40;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear;

const int SKIN_N = 16;

float kernel(float q2) {
	if (q2 >= 1.0) {
		return 0.0;
	}
	float q = 1.0 - q2;
	return q * q * q;
}

float _comp4(vec4 v, int i) {
	if (i == 0) return v.x;
	if (i == 1) return v.y;
	if (i == 2) return v.z;
	return v.w;
}

float _skin_at(vec4 a, vec4 b, vec4 c, vec4 d, int i) {
	i = i % SKIN_N;
	if (i < 0) {
		i += SKIN_N;
	}
	if (i < 4) return _comp4(a, i);
	if (i < 8) return _comp4(b, i - 4);
	if (i < 12) return _comp4(c, i - 8);
	return _comp4(d, i - 12);
}

float _skin_radius(vec4 a, vec4 b, vec4 c, vec4 d, float ang) {
	// Cubic Hermite through polar samples — continuous, no facet corners.
	float ft = (ang + 3.14159265) / 6.2831853 * float(SKIN_N);
	float base = floor(ft);
	int i0 = int(base);
	float f = fract(ft);
	int im = i0 - 1;
	int i1 = i0 + 1;
	int i2 = i0 + 2;
	float rm = _skin_at(a, b, c, d, im);
	float r0 = _skin_at(a, b, c, d, i0);
	float r1 = _skin_at(a, b, c, d, i1);
	float r2 = _skin_at(a, b, c, d, i2);
	float d0 = 0.5 * (r1 - rm);
	float d1 = 0.5 * (r2 - r0);
	float f2 = f * f;
	float f3 = f2 * f;
	return (2.0 * f3 - 3.0 * f2 + 1.0) * r0
		+ (f3 - 2.0 * f2 + f) * d0
		+ (-2.0 * f3 + 3.0 * f2) * r1
		+ (f3 - f2) * d1;
}

void _accum_at(vec2 p, out float dens, out vec3 col_acc) {
	dens = 0.0;
	col_acc = vec3(0.0);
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
		vec2 dir = bullet_dir_sq[i].xy;
		float dlen = length(dir);
		if (dlen < 0.001) {
			dir = vec2(1.0, 0.0);
		} else {
			dir /= dlen;
		}
		vec2 perp = vec2(-dir.y, dir.x);
		vec3 col = bullet_color[i].rgb;

		vec2 local = p - center;
		float along = dot(local, dir);
		float across = dot(local, perp);
		float ang = atan(across, along);
		float skin = max(_skin_radius(bullet_skin_a[i], bullet_skin_b[i], bullet_skin_c[i], bullet_skin_d[i], ang), 0.40);
		float support = rad * influence_mul * skin;
		float q2 = (along * along + across * across) / max(support * support, 1.0);
		float k = kernel(q2);
		k *= opacity;
		if (k > 0.0) {
			dens += k;
			col_acc += col * k;
		}
	}
}

void fragment() {
	vec2 p = UV * rect_size;
	float dens = 0.0;
	vec3 col_acc = vec3(0.0);
	_accum_at(p, dens, col_acc);

	if (dens < threshold) {
		discard;
	}

	vec3 liquid = col_acc / max(dens, 0.0001);

	// Density gradient → surface normal for outline refraction.
	vec2 eps = vec2(2.2, 2.2);
	float d_px = 0.0;
	float d_mx = 0.0;
	float d_py = 0.0;
	float d_my = 0.0;
	vec3 ignore;
	_accum_at(p + vec2(eps.x, 0.0), d_px, ignore);
	_accum_at(p - vec2(eps.x, 0.0), d_mx, ignore);
	_accum_at(p + vec2(0.0, eps.y), d_py, ignore);
	_accum_at(p - vec2(0.0, eps.y), d_my, ignore);
	vec2 grad = vec2(d_px - d_mx, d_py - d_my);
	float glen = length(grad);
	vec2 nrm = glen > 0.0001 ? grad / glen : vec2(0.0);

	// Rim weight: strongest near the threshold, fades into the interior.
	float edge = 1.0 - smoothstep(threshold, threshold + rim_soft, dens);
	// Extra thin outer band for a glass highlight.
	float glass = 1.0 - smoothstep(threshold, threshold + rim_soft * 0.45, dens);

	// Larger screen-space bend so grid kinks read at 720p + camera zoom.
	vec2 uv_off = nrm * refract_px * max(edge, 0.25) * SCREEN_PIXEL_SIZE;
	vec3 bg = texture(screen_texture, SCREEN_UV - uv_off).rgb;
	vec3 bg2 = texture(screen_texture, SCREEN_UV - uv_off * 1.55).rgb;

	// Bent background along the contour; interior stays mostly liquid color.
	vec3 bent = mix(bg, bg2, 0.45);
	vec3 refracted = mix(bent, liquid, 0.22);
	// Fresnel-ish bright rim so the outline reads even on a dark stage.
	refracted = mix(refracted, liquid * 1.25 + vec3(rim_boost), 0.35 * glass);
	refracted += vec3(0.22, 0.28, 0.34) * glass;

	vec3 outc = mix(liquid, refracted, clamp(edge * rim_mix + glass * 0.25, 0.0, 1.0));
	float alpha = mix(0.92, 0.70, edge * 0.55);
	COLOR = vec4(outc, alpha);
}
