shader_type canvas_item;
render_mode unshaded, blend_mix;

/** Metaball liquid with a smooth skin sampled from a Catmull-Rom curve
 *  through the closed spring chain. No per-node lobes, no analytic egg.
 *  Densities of nearby bullets add, so they adhere.
 */
uniform int bullet_count : hint_range(0, 32) = 0;
uniform vec2 rect_size = vec2(1.0, 1.0);
uniform vec4 bullet_pos_r[32];
uniform vec4 bullet_dir_sq[32];
uniform vec4 bullet_color[32];
uniform vec4 bullet_skin_a[32];
uniform vec4 bullet_skin_b[32];
uniform vec4 bullet_skin_c[32];
uniform vec4 bullet_skin_d[32];
uniform float threshold = 0.42;
uniform float influence_mul = 2.35;

const int SKIN_N = 16;

float kernel(float q2) {
	if (q2 >= 1.0) {
		return 0.0;
	}
	float t = 1.0 - q2;
	return t * t * t;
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

void fragment() {
	vec2 p = UV * rect_size;
	float dens = 0.0;
	vec3 col_acc = vec3(0.0);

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

	if (dens < threshold) {
		discard;
	}
	vec3 base = col_acc / max(dens, 0.0001);
	COLOR = vec4(base, 0.92);
}
