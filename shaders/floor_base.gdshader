shader_type canvas_item;

// 云效果关闭时露出的无缝野外地面。
// 与 cloud_ground.gdshader 的 sample_floor / floor_tint 保持一致（平铺尺寸、昼夜色调）。

uniform sampler2D floor_tex : hint_default_white, filter_linear, repeat_enable;
uniform float has_floor_tex = 0.0;
uniform vec2 world_origin = vec2(-4000.0, -4000.0);
uniform vec2 rect_size = vec2(8000.0, 8000.0);
uniform float tile_world_size = 460.0;
uniform float phase_blend = 0.0;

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
	for (int i = 0; i < 4; i++) {
		v += a * value_noise(p);
		p *= 2.03;
		a *= 0.5;
	}
	return v;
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

void fragment() {
	vec2 world_pos = world_origin + UV * rect_size;
	COLOR = vec4(sample_floor(world_pos) * floor_tint(phase_blend), 1.0);
}
