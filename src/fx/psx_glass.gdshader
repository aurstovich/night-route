shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, specular_disabled;

// Полупрозрачное стекло (стёкла кабины, витрины). Двустороннее, с лёгким бликом.

uniform vec4 tint : source_color = vec4(0.30, 0.40, 0.55, 0.14);
uniform float streak_strength : hint_range(0.0, 1.0) = 0.35;
uniform float snap_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec2 snap_resolution = vec2(480.0, 270.0);

void vertex() {
	if (snap_amount > 0.001) {
		vec4 clip = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
		if (clip.w > 0.05) {
			vec2 half_res = snap_resolution * 0.5;
			vec2 ndc = clip.xy / clip.w;
			vec2 snapped = floor(ndc * half_res + 0.5) / half_res;
			clip.xy = mix(clip.xy, snapped * clip.w, snap_amount);
		}
		POSITION = clip;
	}
}

void fragment() {
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - facing, 3.0);
	// Диагональные блики, как от тусклого фонаря.
	float streak = smoothstep(0.86, 1.0, sin((UV.x + UV.y) * 14.0) * 0.5 + 0.5);
	vec3 col = tint.rgb + vec3(0.30, 0.36, 0.46) * (fresnel * 0.6 + streak * streak_strength * 0.35);
	float alpha = clamp(tint.a + fresnel * 0.12 + streak * streak_strength * 0.05, 0.0, 0.75);
	ALBEDO = col;
	ALPHA = alpha;
}
