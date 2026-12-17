shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque;

// Неосвещённый «PS1»-материал для светящихся объектов: окна, вывески, приборная
// панель, лампы. Текстура низкого разрешения, nearest-фильтрация, без сглаживания.

uniform sampler2D albedo_tex : source_color, filter_nearest_mipmap, repeat_enable;
uniform vec4 albedo_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float energy : hint_range(0.0, 8.0) = 1.0;
uniform bool use_vertex_color = false;

void fragment() {
	vec4 tex = texture(albedo_tex, UV);
	vec3 col = tex.rgb * albedo_color.rgb;
	if (use_vertex_color) {
		col *= COLOR.rgb;
	}
	ALBEDO = col * energy;
}
