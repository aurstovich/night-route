shader_type spatial;
render_mode diffuse_lambert, specular_disabled, cull_disabled;

// Двусторонний вариант PS1-материала для процедурных мешей с вершинными цветами
// (столбы, ели, провода): порядок обхода треугольников не важен, важна нормаль.

uniform sampler2D albedo_tex : source_color, filter_nearest_mipmap, repeat_enable;
uniform vec4 albedo_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec3 emission_color : source_color = vec3(0.0, 0.0, 0.0);
uniform float emission_energy : hint_range(0.0, 8.0) = 0.0;
uniform float snap_amount : hint_range(0.0, 1.0) = 1.0;
uniform vec2 snap_resolution = vec2(480.0, 270.0);
uniform float roughness_value : hint_range(0.0, 1.0) = 1.0;
uniform bool use_vertex_color = true;

void vertex() {
	vec4 clip = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	if (clip.w > 0.05) {
		vec2 half_res = snap_resolution * 0.5;
		vec2 ndc = clip.xy / clip.w;
		vec2 snapped = floor(ndc * half_res + 0.5) / half_res;
		clip.xy = mix(clip.xy, snapped * clip.w, snap_amount);
	}
	POSITION = clip;
}

void fragment() {
	vec4 tex = texture(albedo_tex, UV);
	vec3 col = tex.rgb * albedo_color.rgb;
	if (use_vertex_color) {
		col *= COLOR.rgb;
	}
	ALBEDO = col;
	ROUGHNESS = roughness_value;
	METALLIC = 0.0;
	SPECULAR = 0.0;
	EMISSION = emission_color * emission_energy;
}
