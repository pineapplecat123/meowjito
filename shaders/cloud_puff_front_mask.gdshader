shader_type canvas_item;
render_mode unshaded, blend_mix;

// 前景云片的轻量遮罩：只在「位于该云片之后（脚底 Y 小于云片 base_y）的单位」的下半身区域内显示，
// 这样身前的云盖住角色的腿/脚，而站在云片前面的单位不会被盖住。没有任何噪声 / 云层循环。

uniform int unit_count = 0;
uniform vec4 units[32]; // xy = 脚底位置, z = 半径, w = 身高（向上）
uniform float cloud_base_y = 0.0;
uniform float span_x0 = -1.0e9;
uniform float span_x1 = 1.0e9;

varying vec2 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

float unit_lower_mask(float px, float py, vec4 u) {
	float ur = max(u.z, 8.0);
	float uh = max(u.w, 36.0);
	float side = 1.0 - smoothstep(ur * 1.15, ur * 1.85, abs(px - u.x));
	// 脚底视觉位置在单位原点下方约 0.46h（猫猫 rig 下移 FOOT_Y≈38）。
	float foot_y = u.y + uh * 0.62;
	float above = foot_y - py;
	// 只遮小腿 / 脚踝以下（above > 0.32h 不遮），身体、手、调酒器和脸都露在云上面。
	float below_chest = smoothstep(18.0, 4.0, above);
	// 脚底下方一小段后淡出，避免在身前很远处留下云块。
	float not_far_below = 1.0 - smoothstep(ur * 1.2 + 30.0, ur * 2.2 + 50.0, py - foot_y);
	return clamp(side * below_chest * not_far_below, 0.0, 1.0);
}

void fragment() {
	float px = world_pos.x;
	float py = world_pos.y;
	float mask = 0.0;
	for (int i = 0; i < 32; i++) {
		if (i >= unit_count) {
			break;
		}
		vec4 u = units[i];
		if (cloud_base_y <= u.y + 1.0) {
			continue; // 云片在该单位身后 / 同一高度：不作为前景
		}
		mask = max(mask, unit_lower_mask(px, py, u));
	}
	// 同一排相邻云片的横向分界，避免重叠处前景 alpha 叠加变深。
	float span = smoothstep(span_x0 - 3.0, span_x0 + 3.0, px) * (1.0 - smoothstep(span_x1 - 3.0, span_x1 + 3.0, px));
	vec4 c = COLOR * texture(TEXTURE, UV);
	c.a *= mask * span;
	COLOR = c;
}
