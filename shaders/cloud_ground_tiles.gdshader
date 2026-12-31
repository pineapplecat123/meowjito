shader_type spatial;
render_mode unshaded, fog_disabled;

// 模拟云关闭时的云彩地面：按世界坐标格子哈希，确定性地从 4 张同边缘贴图里挑一张，
// 任意相邻格子都能无缝拼接。1 次绘制。
// 不用 mipmap（filter_linear），避免 fract() 在格子边界处导数跳变产生的 mip 接缝线。

uniform sampler2D tile0 : source_color, filter_linear, repeat_enable;
uniform sampler2D tile1 : source_color, filter_linear, repeat_enable;
uniform sampler2D tile2 : source_color, filter_linear, repeat_enable;
uniform sampler2D tile3 : source_color, filter_linear, repeat_enable;
uniform float tile_world_size = 16.0; // 3D units per tile
uniform vec3 tint = vec3(1.0); // Legacy day/night tint; v5 paper stays consistent.
uniform float cloud_opacity : hint_range(0.0, 1.0, 0.01) = 0.50;
uniform int cloud_detail = 2; // 2=full 4-tile textureGrad, 1=fast 1-tile texture, 0=flat paper
uniform float coordinate_cross_spacing = 280.0; // 2D world pixels
uniform float coordinate_cross_opacity : hint_range(0.0, 1.0, 0.01) = 0.25;
// 运行时色板（ThemePalette）：纸底主色与坐标十字色，默认 v5 值。
uniform vec3 paper_color = vec3(1.0, 1.0, 1.0); // #FFFFFF
uniform vec3 cross_color = vec3(0.533333, 0.533333, 0.533333); // #888888

varying vec3 world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

vec3 linear_to_srgb(vec3 c) {
	c = clamp(c, vec3(0.0), vec3(1.0));
	return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}

vec3 srgb_to_linear(vec3 c) {
	c = clamp(c, vec3(0.0), vec3(1.0));
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 paper = paper_color;
	vec3 ground = paper;
	float c_op = clamp(cloud_opacity, 0.0, 1.0);
	if (cloud_detail > 0 && c_op > 0.005) {
		vec2 wuv = world_pos.xz / max(tile_world_size, 0.01);
		vec3 col;
		if (cloud_detail == 1) {
			// Standard quality: single seamless tile lookup without dFdx/dFdy or 4-way branch
			col = texture(tile0, wuv).rgb;
		} else {
			vec2 cell = floor(wuv);
			vec2 f = fract(wuv);
			// Explicit derivatives of the continuous world uv (not of fract) -> correct LOD,
			// and no spike at cell borders.
			vec2 dx = dFdx(wuv);
			vec2 dy = dFdy(wuv);
			float h = hash21(cell + vec2(0.37, 0.71));
			int idx = int(floor(h * 4.0));
			if (idx == 0) {
				col = textureGrad(tile0, f, dx, dy).rgb;
			} else if (idx == 1) {
				col = textureGrad(tile1, f, dx, dy).rgb;
			} else if (idx == 2) {
				col = textureGrad(tile2, f, dx, dy).rgb;
			} else {
				col = textureGrad(tile3, f, dx, dy).rgb;
			}
		}
		vec3 display_col = col;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
		display_col = linear_to_srgb(col);
#endif
		float lum = dot(display_col, vec3(0.2126, 0.7152, 0.0722));
		vec3 warm_cloud = paper * lum;
		ground = mix(paper, warm_cloud, c_op);
	}

	// Sparse crosses anchored to world coordinates, with crisp 1-2 screen-pixel arms.
	vec2 world_px = world_pos.xz * 100.0;
	float spacing = max(coordinate_cross_spacing, 1.0);
	vec2 local = (fract(world_px / spacing + vec2(0.5)) - vec2(0.5)) * spacing;
	vec2 wx = dFdx(world_px);
	vec2 wy = dFdy(world_px);
	// Convert the world offset to screen pixels so each + stays upright in perspective.
	float det = wx.x * wy.y - wy.x * wx.y;
	det = abs(det) < 0.000001 ? (det < 0.0 ? -0.000001 : 0.000001) : det;
	vec2 screen_offset = vec2(wy.y * local.x - wy.x * local.y, -wx.y * local.x + wx.x * local.y) / det;
	vec2 q = abs(screen_offset);
	float horizontal = (1.0 - step(0.8, q.y)) * (1.0 - step(5.5, q.x));
	float vertical = (1.0 - step(0.8, q.x)) * (1.0 - step(5.5, q.y));
	float cross_mask = max(horizontal, vertical);
	ground = mix(ground, cross_color, cross_mask * clamp(coordinate_cross_opacity, 0.0, 1.0));
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
	ALBEDO = srgb_to_linear(ground);
#else
	ALBEDO = ground;
#endif
}
