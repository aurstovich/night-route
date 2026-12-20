class_name MeshKit
extends RefCounted
## Утилиты для сборки низкополигональной геометрии: примитивы-ноды
## и процедурные меши через SurfaceTool (с вершинными цветами).


# ---------------------------------------------------------------- примитивы-ноды
static func _attach(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot: Vector3, node_name: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	if node_name != "":
		mi.name = node_name
	parent.add_child(mi)
	return mi


static func box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO, node_name: String = "") -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _attach(parent, mesh, mat, pos, rot, node_name)


static func quad(parent: Node3D, size: Vector2, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO, node_name: String = "") -> MeshInstance3D:
	var mesh := QuadMesh.new()
	mesh.size = size
	return _attach(parent, mesh, mat, pos, rot, node_name)


static func cyl(parent: Node3D, top_r: float, bottom_r: float, height: float, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO, sides: int = 8, node_name: String = "") -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top_r
	mesh.bottom_radius = bottom_r
	mesh.height = height
	mesh.radial_segments = sides
	mesh.rings = 1
	return _attach(parent, mesh, mat, pos, rot, node_name)


static func sphere(parent: Node3D, radius: float, pos: Vector3, mat: Material, sides: int = 8, rings: int = 5, node_name: String = "") -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = sides
	mesh.rings = rings
	return _attach(parent, mesh, mat, pos, Vector3.ZERO, node_name)


static func torus(parent: Node3D, inner_r: float, outer_r: float, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO, rings: int = 12, ring_segments: int = 6, node_name: String = "") -> MeshInstance3D:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner_r
	mesh.outer_radius = outer_r
	mesh.rings = rings
	mesh.ring_segments = ring_segments
	return _attach(parent, mesh, mat, pos, rot, node_name)


static func make_halo(parent: Node3D, pos: Vector3, color: Color, size: float, node_name: String = "") -> MeshInstance3D:
	var mesh := QuadMesh.new()
	mesh.size = Vector2(1.0, 1.0)
	var mi := _attach(parent, mesh, MatLib.halo_material(color), pos, Vector3.ZERO, node_name)
	mi.scale = Vector3(size, size, 1.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


# ---------------------------------------------------------------- SurfaceTool
static func new_st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


static func st_vertex(st: SurfaceTool, p: Vector3, n: Vector3, c: Color, uv: Vector2 = Vector2.ZERO) -> void:
	st.set_color(c)
	st.set_normal(n)
	st.set_uv(uv)
	st.add_vertex(p)


static func st_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, n: Vector3, color: Color) -> void:
	var ca := color
	st_vertex(st, a, n, ca, Vector2(0, 0))
	st_vertex(st, b, n, ca, Vector2(1, 0))
	st_vertex(st, c, n, ca, Vector2(0.5, 1))


static func st_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, color: Color) -> void:
	st_quad_grad(st, a, b, c, d, normal, color, color, color, color)


static func st_quad_grad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, ca: Color, cb: Color, cc: Color, cd: Color) -> void:
	st_vertex(st, a, normal, ca, Vector2(0, 0))
	st_vertex(st, b, normal, cb, Vector2(1, 0))
	st_vertex(st, c, normal, cc, Vector2(1, 1))
	st_vertex(st, a, normal, ca, Vector2(0, 0))
	st_vertex(st, c, normal, cc, Vector2(1, 1))
	st_vertex(st, d, normal, cd, Vector2(0, 1))


static func st_box(st: SurfaceTool, center: Vector3, size: Vector3, color: Color, basis: Basis = Basis.IDENTITY) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var faces := [
		[Vector3(1, 0, 0), [Vector3(hx, -hy, hz), Vector3(hx, -hy, -hz), Vector3(hx, hy, -hz), Vector3(hx, hy, hz)]],
		[Vector3(-1, 0, 0), [Vector3(-hx, -hy, -hz), Vector3(-hx, -hy, hz), Vector3(-hx, hy, hz), Vector3(-hx, hy, -hz)]],
		[Vector3(0, 1, 0), [Vector3(-hx, hy, hz), Vector3(hx, hy, hz), Vector3(hx, hy, -hz), Vector3(-hx, hy, -hz)]],
		[Vector3(0, -1, 0), [Vector3(-hx, -hy, -hz), Vector3(hx, -hy, -hz), Vector3(hx, -hy, hz), Vector3(-hx, -hy, hz)]],
		[Vector3(0, 0, 1), [Vector3(-hx, -hy, hz), Vector3(hx, -hy, hz), Vector3(hx, hy, hz), Vector3(-hx, hy, hz)]],
		[Vector3(0, 0, -1), [Vector3(hx, -hy, -hz), Vector3(-hx, -hy, -hz), Vector3(-hx, hy, -hz), Vector3(hx, hy, -hz)]],
	]
	for f in faces:
		var n: Vector3 = (basis * (f[0] as Vector3)).normalized()
		var pts: Array = f[1]
		# Лицевые грани в Godot обходятся по часовой стрелке (если смотреть снаружи),
		# поэтому вершины грани берём в обратном порядке: 0, 3, 2, 1.
		var a: Vector3 = center + basis * (pts[0] as Vector3)
		var b: Vector3 = center + basis * (pts[3] as Vector3)
		var c: Vector3 = center + basis * (pts[2] as Vector3)
		var d: Vector3 = center + basis * (pts[1] as Vector3)
		st_quad(st, a, b, c, d, n, color)


static func st_box_grad(st: SurfaceTool, center: Vector3, size: Vector3, col_bottom: Color, col_top: Color, basis: Basis = Basis.IDENTITY) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var faces := [
		[Vector3(1, 0, 0), [Vector3(hx, -hy, hz), Vector3(hx, -hy, -hz), Vector3(hx, hy, -hz), Vector3(hx, hy, hz)]],
		[Vector3(-1, 0, 0), [Vector3(-hx, -hy, -hz), Vector3(-hx, -hy, hz), Vector3(-hx, hy, hz), Vector3(-hx, hy, -hz)]],
		[Vector3(0, 1, 0), [Vector3(-hx, hy, hz), Vector3(hx, hy, hz), Vector3(hx, hy, -hz), Vector3(-hx, hy, -hz)]],
		[Vector3(0, -1, 0), [Vector3(-hx, -hy, -hz), Vector3(hx, -hy, -hz), Vector3(hx, -hy, hz), Vector3(-hx, -hy, hz)]],
		[Vector3(0, 0, 1), [Vector3(-hx, -hy, hz), Vector3(hx, -hy, hz), Vector3(hx, hy, hz), Vector3(-hx, hy, hz)]],
		[Vector3(0, 0, -1), [Vector3(hx, -hy, -hz), Vector3(-hx, -hy, -hz), Vector3(-hx, hy, -hz), Vector3(hx, hy, -hz)]],
	]
	for f in faces:
		var n: Vector3 = (basis * (f[0] as Vector3)).normalized()
		var pts: Array = f[1]
		# Обход по часовой стрелке снаружи (лицевая грань): 0, 3, 2, 1.
		var p0: Vector3 = pts[0]
		var p1: Vector3 = pts[1]
		var p2: Vector3 = pts[2]
		var p3: Vector3 = pts[3]
		# Градиент по локальной высоте: нижние вершины — col_bottom, верхние — col_top.
		st_quad_grad(st, center + basis * p0, center + basis * p3, center + basis * p2, center + basis * p1, n,
			col_top if p0.y > 0.0 else col_bottom,
			col_top if p3.y > 0.0 else col_bottom,
			col_top if p2.y > 0.0 else col_bottom,
			col_top if p1.y > 0.0 else col_bottom)


static func st_cylinder(st: SurfaceTool, base: Vector3, top: Vector3, r_base: float, r_top: float, sides: int, col_base: Color, col_top: Color, cap_base: bool = true, cap_top: bool = true) -> void:
	var axis := top - base
	if axis.length() < 0.00001:
		return
	var dir := axis.normalized()
	var u := dir.cross(Vector3.UP)
	if u.length() < 0.01:
		u = dir.cross(Vector3.RIGHT)
	u = u.normalized()
	var v := dir.cross(u).normalized()
	for i in sides:
		var a0 := TAU * float(i) / float(sides)
		var a1 := TAU * float(i + 1) / float(sides)
		var n0 := (u * cos(a0) + v * sin(a0))
		var n1 := (u * cos(a1) + v * sin(a1))
		var p00 := base + n0 * r_base
		var p10 := base + n1 * r_base
		var p01 := top + n0 * r_top
		var p11 := top + n1 * r_top
		if r_top < 0.0001:
			st_vertex(st, p00, n0, col_base, Vector2(float(i) / sides, 0.0))
			st_vertex(st, p01, n0 * 0.7 + dir * 0.3, col_top, Vector2(float(i) / sides + 0.5 / sides, 1.0))
			st_vertex(st, p10, n1, col_base, Vector2(float(i + 1) / sides, 0.0))
		else:
			st_vertex(st, p00, n0, col_base, Vector2(float(i) / sides, 0.0))
			st_vertex(st, p01, n0, col_top, Vector2(float(i) / sides, 1.0))
			st_vertex(st, p11, n1, col_top, Vector2(float(i + 1) / sides, 1.0))
			st_vertex(st, p00, n0, col_base, Vector2(float(i) / sides, 0.0))
			st_vertex(st, p11, n1, col_top, Vector2(float(i + 1) / sides, 1.0))
			st_vertex(st, p10, n1, col_base, Vector2(float(i + 1) / sides, 0.0))
	if cap_base and r_base > 0.0001:
		for i in sides:
			var a0 := TAU * float(i) / float(sides)
			var a1 := TAU * float(i + 1) / float(sides)
			st_vertex(st, base, -dir, col_base)
			st_vertex(st, base + (u * cos(a0) + v * sin(a0)) * r_base, -dir, col_base)
			st_vertex(st, base + (u * cos(a1) + v * sin(a1)) * r_base, -dir, col_base)
	if cap_top and r_top > 0.0001:
		for i in sides:
			var a0 := TAU * float(i) / float(sides)
			var a1 := TAU * float(i + 1) / float(sides)
			st_vertex(st, top, dir, col_top)
			st_vertex(st, top + (u * cos(a1) + v * sin(a1)) * r_top, dir, col_top)
			st_vertex(st, top + (u * cos(a0) + v * sin(a0)) * r_top, dir, col_top)


static func st_tube(st: SurfaceTool, points: PackedVector3Array, radius: float, color: Color, sides: int = 4, radius_end: float = -1.0) -> void:
	## Трубка вдоль ломаной (провода, кабели). Радиус может меняться к концу.
	var n := points.size()
	if n < 2:
		return
	var r_end := radius if radius_end < 0.0 else radius_end
	var rings: Array = []
	for i in n:
		var p := points[i]
		var tangent: Vector3
		if i == 0:
			tangent = points[1] - points[0]
		elif i == n - 1:
			tangent = points[n - 1] - points[n - 2]
		else:
			tangent = points[i + 1] - points[i - 1]
		if tangent.length() < 0.00001:
			tangent = Vector3.FORWARD
		tangent = tangent.normalized()
		var u := tangent.cross(Vector3.UP)
		if u.length() < 0.01:
			u = tangent.cross(Vector3.RIGHT)
		u = u.normalized()
		var v := tangent.cross(u).normalized()
		var t := float(i) / float(n - 1)
		var rr := lerpf(radius, r_end, t)
		var ring: Array = []
		for s in sides:
			var ang := TAU * float(s) / float(sides)
			var nrm := (u * cos(ang) + v * sin(ang)).normalized()
			ring.append({"p": p + nrm * rr, "n": nrm})
		rings.append(ring)
	for i in n - 1:
		var r0: Array = rings[i]
		var r1: Array = rings[i + 1]
		for s in sides:
			var s2 := (s + 1) % sides
			var a: Dictionary = r0[s]
			var b: Dictionary = r0[s2]
			var c: Dictionary = r1[s2]
			var d: Dictionary = r1[s]
			st_vertex(st, a["p"], a["n"], color)
			st_vertex(st, d["p"], d["n"], color)
			st_vertex(st, c["p"], c["n"], color)
			st_vertex(st, a["p"], a["n"], color)
			st_vertex(st, c["p"], c["n"], color)
			st_vertex(st, b["p"], b["n"], color)


static func commit(st: SurfaceTool) -> ArrayMesh:
	return st.commit()
