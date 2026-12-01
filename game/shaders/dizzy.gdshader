// 晕眩（镇定值过低时的屏幕效果）
//
// 依据 godot-shaders-basics 的硬规矩：
//   ① 动态选择一律 mix / smoothstep，不用 if/else
//   ② 颜色 uniform 带 source_color；数值 uniform 带 hint_range
//   ③ TIME 配 speed multiplier
//
// 做法：整屏按 intensity（0..1，由镇定值驱动）做三件事：
//   ① 横向波纹位移（像站不稳，越靠上下越明显）
//   ② 去饱和成灰蓝（血色退掉，只剩冷光）
//   ③ 四周压暗 + 一点双影（瞳孔对不上焦）
// intensity = 0 时三件事全部为 0，画面与不挂这层完全一致（所以可以常驻、只改参数）。

shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform float speed = 1.0;

void fragment() {
	float t = TIME * speed;
	vec2 uv = SCREEN_UV;

	// ① 位移：两条不同频率的波叠加，避免机械感
	float band = 0.0075 * intensity;
	uv.x += sin(uv.y * 16.0 + t * 2.1) * band;
	uv.y += cos(uv.x * 11.0 + t * 1.6) * band * 0.55;

	vec3 col = texture(screen_tex, uv).rgb;

	// ② 去饱和（偏冷：红色压得比蓝绿更狠）
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	vec3 drained = vec3(lum) * vec3(0.84, 0.93, 1.02);
	col = mix(col, drained, 0.6 * intensity);

	// ③ 暗角 + 双影
	float dist = distance(SCREEN_UV, vec2(0.5));
	float vig = smoothstep(0.88, 0.22, dist + 0.03 * sin(t * 3.3));
	col *= mix(1.0, vig, 0.8 * intensity);

	vec3 ghost = texture(screen_tex, uv + vec2(0.005 * intensity, 0.0)).rgb;
	col = mix(col, min(col, ghost), 0.22 * intensity);

	COLOR = vec4(col, 1.0);
}
