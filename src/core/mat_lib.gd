class_name MatLib
extends RefCounted
## Библиотека общих PS1-материалов (кэшируются по параметрам).

const PSX_LIT := preload("res://src/fx/psx_lit.gdshader")
const PSX_LIT_DOUBLE := preload("res://src/fx/psx_lit_double.gdshader")
const PSX_UNLIT := preload("res://src/fx/psx_unlit.gdshader")
const PSX_GLASS := preload("res://src/fx/psx_glass.gdshader")
const TEX_DIR := "res://assets/textures/"
const SNAP_RES := Vector2(480.0, 270.0)

static var _lit_cache: Dictionary = {}
static var _unlit_cache: Dictionary = {}
static var _std_cache: Dictionary = {}
static var _tex_cache: Dictionary = {}
static var _glass_cache: Dictionary = {}


static func tex(name: String) -> Texture2D:
	var key := name
	if _tex_cache.has(key):
		return _tex_cache[key]
	var path := name if name.begins_with("res://") else TEX_DIR + name
	var t: Texture2D = null
	if ResourceLoader.exists(path):
		t = load(path) as Texture2D
	if t == null:
		t = load(TEX_DIR + "flat_white.png") as Texture2D
	_tex_cache[key] = t
	return t


static func lit_tex(tex_name: String, opts: Dictionary = {}) -> ShaderMaterial:
	var vc: bool = opts.get("vertex_color", true)
	var key := "T|%s|%s|%s" % [tex_name, str(vc), str(opts)]
	if _lit_cache.has(key):
		return _lit_cache[key]
	var m := ShaderMaterial.new()
	m.shader = PSX_LIT
	m.set_shader_parameter("albedo_tex", tex(tex_name))
	m.set_shader_parameter("albedo_color", opts.get("color", Color.WHITE))
	m.set_shader_parameter("emission_color", opts.get("emission", Color(0, 0, 0)))
	m.set_shader_parameter("emission_energy", float(opts.get("emission_energy", 0.0)))
	m.set_shader_parameter("snap_amount", float(opts.get("snap", 1.0)))
	m.set_shader_parameter("snap_resolution", SNAP_RES)
	m.set_shader_parameter("roughness_value", float(opts.get("roughness", 1.0)))
	m.set_shader_parameter("use_vertex_color", vc)
	_lit_cache[key] = m
	return m


static func lit_color(color: Color, opts: Dictionary = {}) -> ShaderMaterial:
	var o := opts.duplicate()
	o["vertex_color"] = false
	o["color"] = color
	var key := "C|%s|%s" % [color.to_html(true), str(o)]
	if _lit_cache.has(key):
		return _lit_cache[key]
	var m := ShaderMaterial.new()
	m.shader = PSX_LIT
	m.set_shader_parameter("albedo_tex", tex("flat_white.png"))
	m.set_shader_parameter("albedo_color", color)
	m.set_shader_parameter("emission_color", o.get("emission", Color(0, 0, 0)))
	m.set_shader_parameter("emission_energy", float(o.get("emission_energy", 0.0)))
	m.set_shader_parameter("snap_amount", float(o.get("snap", 1.0)))
	m.set_shader_parameter("snap_resolution", SNAP_RES)
	m.set_shader_parameter("roughness_value", float(o.get("roughness", 1.0)))
	m.set_shader_parameter("use_vertex_color", false)
	_lit_cache[key] = m
	return m


static func vertex_lit(opts: Dictionary = {}) -> ShaderMaterial:
	## Двусторонний материал для процедурных мешей с вершинными цветами.
	var key := "V|%s" % str(opts)
	if _lit_cache.has(key):
		return _lit_cache[key]
	var m := ShaderMaterial.new()
	m.shader = PSX_LIT_DOUBLE
	m.set_shader_parameter("albedo_tex", tex("flat_white.png"))
	m.set_shader_parameter("albedo_color", Color.WHITE)
	m.set_shader_parameter("emission_color", opts.get("emission", Color(0, 0, 0)))
	m.set_shader_parameter("emission_energy", float(opts.get("emission_energy", 0.0)))
	m.set_shader_parameter("snap_amount", float(opts.get("snap", 1.0)))
	m.set_shader_parameter("snap_resolution", SNAP_RES)
	m.set_shader_parameter("roughness_value", float(opts.get("roughness", 1.0)))
	m.set_shader_parameter("use_vertex_color", true)
	_lit_cache[key] = m
	return m


static func vertex_lit_tex(tex_name: String, opts: Dictionary = {}) -> ShaderMaterial:
	## Двусторонний материал для процедурных мешей с текстурой и вершинными цветами.
	var key := "VT|%s|%s" % [tex_name, str(opts)]
	if _lit_cache.has(key):
		return _lit_cache[key]
	var m := ShaderMaterial.new()
	m.shader = PSX_LIT_DOUBLE
	m.set_shader_parameter("albedo_tex", tex(tex_name))
	m.set_shader_parameter("albedo_color", opts.get("color", Color.WHITE))
	m.set_shader_parameter("emission_color", opts.get("emission", Color(0, 0, 0)))
	m.set_shader_parameter("emission_energy", float(opts.get("emission_energy", 0.0)))
	m.set_shader_parameter("snap_amount", float(opts.get("snap", 1.0)))
	m.set_shader_parameter("snap_resolution", SNAP_RES)
	m.set_shader_parameter("roughness_value", float(opts.get("roughness", 1.0)))
	m.set_shader_parameter("use_vertex_color", true)
	_lit_cache[key] = m
	return m


static func unlit_tex(tex_name: String, energy: float = 1.0, opts: Dictionary = {}) -> ShaderMaterial:
	var color: Color = opts.get("color", Color.WHITE)
	var vc: bool = opts.get("vertex_color", false)
	var snap: float = float(opts.get("snap", 0.0))
	var key := "UT|%s|%.3f|%s|%s" % [tex_name, energy, color.to_html(true), str(vc)]
	if _unlit_cache.has(key):
		return _unlit_cache[key]
	var m := ShaderMaterial.new()
	m.shader = PSX_UNLIT
	m.set_shader_parameter("albedo_tex", tex(tex_name))
	m.set_shader_parameter("albedo_color", color)
	m.set_shader_parameter("energy", energy)
	m.set_shader_parameter("use_vertex_color", vc)
	_unlit_cache[key] = m
	return m


static func unlit_color(color: Color, energy: float = 1.0) -> ShaderMaterial:
	var key := "UC|%s|%.3f" % [color.to_html(true), energy]
	if _unlit_cache.has(key):
		return _unlit_cache[key]
	var m := ShaderMaterial.new()
	m.shader = PSX_UNLIT
	m.set_shader_parameter("albedo_tex", tex("flat_white.png"))
	m.set_shader_parameter("albedo_color", color)
	m.set_shader_parameter("energy", energy)
	m.set_shader_parameter("use_vertex_color", false)
	_unlit_cache[key] = m
	return m


static func glass(tint: Color = Color(0.30, 0.40, 0.55, 0.14), streak: float = 0.35) -> ShaderMaterial:
	var key := "G|%s|%.2f" % [tint.to_html(true), streak]
	if _glass_cache.has(key):
		return _glass_cache[key]
	var m := ShaderMaterial.new()
	m.shader = PSX_GLASS
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("streak_strength", streak)
	m.set_shader_parameter("snap_amount", 0.0)
	m.set_shader_parameter("snap_resolution", SNAP_RES)
	_glass_cache[key] = m
	return m


static func clear_caches() -> void:
	_lit_cache.clear()
	_unlit_cache.clear()
	_std_cache.clear()
	_tex_cache.clear()
	_glass_cache.clear()


static func halo_material(color: Color) -> StandardMaterial3D:
	var key := "halo|" + color.to_html(true)
	if _std_cache.has(key):
		return _std_cache[key]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.billboard_keep_scale = true
	m.albedo_texture = tex("halo.png")
	m.albedo_color = color
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_std_cache[key] = m
	return m


static func snow_particle_material(color: Color) -> StandardMaterial3D:
	var key := "snow|" + color.to_html(true)
	if _std_cache.has(key):
		return _std_cache[key]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.billboard_keep_scale = true
	m.albedo_texture = tex("snowflake.png")
	m.albedo_color = color
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.vertex_color_use_as_albedo = true
	_std_cache[key] = m
	return m
