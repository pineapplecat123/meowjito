shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix;

// Lightweight nearest-filtered billboard sprite shader for enemies.
// Supports solid pure-white hit flash (flash_amount -> 1.0) and 1-frame
// black/white color invert flash (invert_amount -> 1.0) for death telegraph,
// while leaving pixel colors identical when both are 0.

uniform sampler2D sprite_tex : source_color, filter_nearest, repeat_disable;
uniform vec4 modulate_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float invert_amount : hint_range(0.0, 1.0) = 0.0;

void vertex() {
	// Standard Godot 4 BILLBOARD_ENABLED preserving node scale.
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		MAIN_CAM_INV_VIEW_MATRIX[0],
		MAIN_CAM_INV_VIEW_MATRIX[1],
		MAIN_CAM_INV_VIEW_MATRIX[2],
		MODEL_MATRIX[3]
	);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
		vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0)
	);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec4 tex = texture(sprite_tex, UV);
	if (tex.a < 0.01) {
		discard;
	}
	vec3 col = tex.rgb * modulate_color.rgb;
	if (invert_amount > 0.001) {
		vec3 inv = vec3(1.0) - col;
		col = mix(col, inv, clamp(invert_amount, 0.0, 1.0));
	}
	if (flash_amount > 0.001) {
		col = mix(col, flash_color.rgb, clamp(flash_amount, 0.0, 1.0));
	}
	ALBEDO = col;
	ALPHA = tex.a * modulate_color.a;
}
