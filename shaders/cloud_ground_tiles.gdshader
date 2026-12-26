shader_type spatial;
render_mode unshaded;

// 模拟云关闭时的云彩地面：按世界坐标格子哈希，确定性地从 4 张同边缘贴图里挑一张，
// 任意相邻格子都能无缝拼接。1 次绘制。
// 不用 mipmap（filter_linear），避免 fract() 在格子边界处导数跳变产生的 mip 接缝线。

uniform sampler2D tile0 : source_color, filter_linear, repeat_enable;
uniform sampler2D tile1 : source_color, filter_linear, repeat_enable;
uniform sampler2D tile2 : source_color, filter_linear, repeat_enable;
uniform sampler2D tile3 : source_color, filter_linear, repeat_enable;
uniform float tile_world_size = 16.0; // 3D units per tile
uniform vec3 tint = vec3(1.0);

varying vec3 world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 wuv = world_pos.xz / max(tile_world_size, 0.01);
	vec2 cell = floor(wuv);
	vec2 f = fract(wuv);
	// Explicit derivatives of the continuous world uv (not of fract) -> correct LOD,
	// and no spike at cell borders.
	vec2 dx = dFdx(wuv);
	vec2 dy = dFdy(wuv);
	float h = hash21(cell + vec2(0.37, 0.71));
	int idx = int(floor(h * 4.0));
	vec3 col;
	if (idx == 0) {
		col = textureGrad(tile0, f, dx, dy).rgb;
	} else if (idx == 1) {
		col = textureGrad(tile1, f, dx, dy).rgb;
	} else if (idx == 2) {
		col = textureGrad(tile2, f, dx, dy).rgb;
	} else {
		col = textureGrad(tile3, f, dx, dy).rgb;
	}
	ALBEDO = col * tint;
}
