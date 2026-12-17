shader_type canvas_item;
render_mode unshaded;

// Постобработка поверх низкого 3D-разрешения:
//  1) пиксельная сетка виртуального экрана (nearest-апскейл вручную);
//  2) упорядоченный дизеринг Байера 4x4 + квантование цвета (15-битный вид PS1);
//  3) лёгкая хроматическая аберрация;
//  4) экранное плёночное зерно (как на шумном ночном фото), виньетка, грейдинг;
//  5) затемнение для переходов (fade).

uniform sampler2D view_tex : source_color, filter_nearest, repeat_disable;
uniform vec2 virtual_size = vec2(480.0, 270.0);
uniform float fade : hint_range(0.0, 1.0) = 0.0;
uniform float brightness : hint_range(0.0, 2.0) = 1.0;
uniform float contrast : hint_range(0.5, 1.5) = 1.03;
uniform float saturation : hint_range(0.0, 1.5) = 0.97;
uniform float color_levels : hint_range(8.0, 64.0) = 26.0;
uniform float dither_strength : hint_range(0.0, 2.0) = 1.0;
uniform float aberration : hint_range(0.0, 3.0) = 0.45;
uniform float grain_strength : hint_range(0.0, 0.3) = 0.07;
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.55;
uniform float frost_strength : hint_range(0.0, 1.0) = 0.0;

float bayer2(vec2 a) {
	a = floor(a);
	return fract(a.x * 0.5 + a.y * a.y * 0.75);
}

float bayer4(vec2 a) {
	return bayer2(0.5 * a) * 0.25 + bayer2(a);
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 px = 1.0 / virtual_size;
	vec2 vp = floor(UV * virtual_size);
	vec2 uvc = (vp + 0.5) * px;
	vec2 dir = uvc - vec2(0.5);

	// Лёгкая хроматическая аберрация в пределах виртуальных пикселей.
	vec2 off = dir * px * aberration * 2.0;
	vec3 col;
	col.r = texture(view_tex, clamp(uvc + off, vec2(0.0005), vec2(0.9995))).r;
	col.g = texture(view_tex, uvc).g;
	col.b = texture(view_tex, clamp(uvc - off, vec2(0.0005), vec2(0.9995))).b;

	// Грейдинг.
	col *= brightness;
	col = (col - 0.5) * contrast + 0.5;
	float luma = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(vec3(luma), col, saturation);
	col = clamp(col, 0.0, 1.5);

	// Иней по краям кадра (лёгкая холодная дымка в углах, когда мы в кабине).
	if (frost_strength > 0.001) {
		vec2 cq = (uvc - 0.5) * vec2(1.08, 1.0);
		float edge = smoothstep(0.44, 0.82, length(cq));
		vec2 fp = floor(vp / 3.0);
		float crystal = hash21(fp + vec2(floor(TIME * 0.25) * 0.37, 3.1));
		float mask = smoothstep(0.35, 0.95, edge + crystal * 0.22) * frost_strength;
		col = mix(col, vec3(0.55, 0.64, 0.78) * (0.55 + crystal * 0.25), mask * 0.42);
	}

	// Дизеринг и квантование на сетке виртуальных пикселей.
	float d = bayer4(vp) - 0.5;
	col = floor(col * color_levels + d * dither_strength + 0.5) / color_levels;
	col = max(col, vec3(0.0));

	// Экранное зерно (на разрешении окна, а не на пикселях PS1).
	float t = TIME;
	vec2 fcoord = FRAGCOORD.xy;
	float n1 = fract(sin(dot(fcoord + vec2(t * 71.3, t * 39.7), vec2(12.9898, 78.233))) * 43758.5453);
	float n2 = fract(sin(dot(floor(fcoord * 0.5) + vec2(t * 37.1, t * 17.9), vec2(39.3468, 11.135))) * 24634.6345);
	float grain = (n1 * 0.62 + n2 * 0.38 - 0.5);
	// Зерно чуть слабее в светлых участках, как у настоящей плёнки.
	float grain_mask = 1.0 - smoothstep(0.35, 0.95, luma) * 0.45;
	col += grain * grain_strength * grain_mask;

	// Виньетка.
	vec2 q = UV - 0.5;
	float vig = 1.0 - smoothstep(0.30, 0.92, dot(q, q) * 1.45) * vignette_strength;
	col *= vig;

	col = clamp(col, 0.0, 1.0);
	col = mix(col, vec3(0.0), clamp(fade, 0.0, 1.0));
	COLOR = vec4(col, 1.0);
}
