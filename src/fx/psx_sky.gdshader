shader_type sky;

// Ночное небо «Ночного рейса»: тёмный градиент от горизонта к зениту и редкие
// звёзды. Фонарей на трассе нет, поэтому небо — единственный «свет» в вышине.

uniform vec3 zenith_color : source_color = vec3(0.006, 0.010, 0.022);
uniform vec3 horizon_color : source_color = vec3(0.022, 0.034, 0.062);
uniform vec3 ground_color : source_color = vec3(0.008, 0.011, 0.018);
uniform float energy = 0.55;
uniform float star_density : hint_range(0.0, 1.0) = 0.55;
uniform float star_brightness : hint_range(0.0, 4.0) = 1.35;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

vec3 hash33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}

float star_layer(vec3 dir, float scale, float threshold, float size) {
	vec3 p = dir * scale;
	vec3 cell = floor(p);
	vec3 f = fract(p) - 0.5;
	float h = hash13(cell);
	if (h < threshold) {
		return 0.0;
	}
	vec3 off = (hash33(cell + 7.0) - 0.5) * 0.6;
	float d = length(f - off);
	float b = smoothstep(size, 0.0, d);
	float mag = 0.35 + 0.65 * hash13(cell + 3.1);
	return b * mag;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	vec3 col = mix(horizon_color, zenith_color, smoothstep(0.0, 0.55, dir.y));
	if (dir.y < 0.0) {
		col = mix(horizon_color, ground_color, smoothstep(0.0, 0.30, -dir.y));
	}
	float horizon_fade = smoothstep(0.03, 0.25, dir.y);
	float s1 = star_layer(dir, 95.0, 1.0 - 0.035 * star_density, 0.20);
	float s2 = star_layer(dir, 170.0, 1.0 - 0.050 * star_density, 0.24);
	float stars = (s1 + s2 * 0.6) * horizon_fade;
	col += vec3(0.75, 0.85, 1.0) * stars * star_brightness;
	COLOR = col * energy;
}
