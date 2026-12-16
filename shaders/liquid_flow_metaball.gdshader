shader_type canvas_item;
render_mode unshaded, blend_mix;

uniform sampler2D particle_data : filter_nearest, repeat_disable;
uniform int particle_count = 0;
uniform int particle_tex_width = 160;
uniform vec2 rect_size = vec2(1.0, 1.0);
uniform vec4 liquid_color = vec4(0.55, 0.82, 1.0, 1.0);
uniform float influence_mul = 2.85;
uniform float threshold = 0.32;
uniform float rim_soft = 0.48;
uniform float rim_boost = 0.42;
uniform float highlight = 0.26;

float kernel(float q2) {
	if (q2 >= 1.0) {
		return 0.0;
	}
	float q = 1.0 - q2;
	return q * q * q;
}

void accum_at(vec2 p, out float dens) {
	dens = 0.0;
	float tw = float(max(particle_tex_width, 1));
	for (int i = 0; i < 160; i++) {
		if (i >= particle_count) {
			break;
		}
		float u = (float(i) + 0.5) / tw;
		vec4 pr = texture(particle_data, vec2(u, 0.5));
		vec2 c = pr.xy;
		float rad = max(pr.z, 0.5);
		float inf = rad * influence_mul;
		vec2 d = p - c;
		float q2 = dot(d, d) / (inf * inf);
		dens += kernel(q2);
	}
}

void fragment() {
	vec2 p = UV * rect_size;
	float dens;
	accum_at(p, dens);
	if (dens < threshold) {
		discard;
	}
	float edge = smoothstep(threshold, threshold + rim_soft, dens);
	float body = clamp((dens - threshold) / (1.6 + rim_soft), 0.0, 1.0);
	vec3 col = liquid_color.rgb;
	float hl = clamp(0.6 - body * 0.3 + (1.0 - UV.y) * 0.2, 0.0, 1.0);
	col = mix(col * 0.68, col, body);
	col += vec3(highlight) * hl * hl;
	float rim = clamp(1.0 - body, 0.0, 1.0);
	col *= 1.0 - rim * rim_boost;
	// Slightly deepen core so outline reads clearer.
	col = mix(col * 0.9, col * 1.08, body * body);
	COLOR = vec4(col, edge * liquid_color.a);
}
