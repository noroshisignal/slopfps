class_name Kit
## Small helpers that translate three.js primitives/materials into Godot nodes.

static var _mesh_cache := {}
static var _fonts := {}
static var font_file: FontFile = preload("res://fonts/NotoSansJP.ttf")
static var display_file: FontFile = preload("res://fonts/Orbitron-VF.ttf")
static var _display := {}


static func font(weight: int = 400) -> Font:
	if not _fonts.has(weight):
		var f := FontVariation.new()
		f.base_font = font_file
		f.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
		_fonts[weight] = f
	return _fonts[weight]


## Orbitron (the original's display/HUD face); Japanese glyphs fall back to Noto Sans JP.
static func display(weight: int = 700) -> Font:
	if not _display.has(weight):
		var f := FontVariation.new()
		f.base_font = display_file
		f.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): clampi(weight, 400, 900)}
		f.fallbacks = [font(weight)]
		_display[weight] = f
	return _display[weight]


## MeshStandardMaterial({color, emissive, emissiveIntensity: emissive ? 1.6 : 0, roughness, metalness})
static func mat(color: int, emissive: int = 0, rough: float = 0.75, metal: float = 0.12, emissive_energy: float = 1.6) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Defs.hexc(color)
	m.roughness = rough
	m.metallic = metal
	if emissive != 0:
		m.emission_enabled = true
		m.emission = Defs.hexc(emissive)
		m.emission_energy_multiplier = emissive_energy
	return m


## MeshBasicMaterial (unlit), optionally transparent / additive / double sided.
static func basic(color: int, opacity: float = 1.0, additive: bool = false, double_sided: bool = false, depth_write: bool = true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Defs.hexc(color, opacity)
	if opacity < 1.0 or additive:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if additive:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	if double_sided:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if not depth_write:
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	return m


static func _cached(key: String, make: Callable) -> Mesh:
	if not _mesh_cache.has(key):
		_mesh_cache[key] = make.call()
	return _mesh_cache[key]


static func box(w: float, h: float, d: float) -> Mesh:
	return _cached("b%f,%f,%f" % [w, h, d], func() -> Mesh:
		var m := BoxMesh.new()
		m.size = Vector3(w, h, d)
		return m)


static func cyl(rt: float, rb: float, h: float, seg: int = 8) -> Mesh:
	return _cached("c%f,%f,%f,%d" % [rt, rb, h, seg], func() -> Mesh:
		var m := CylinderMesh.new()
		m.top_radius = rt
		m.bottom_radius = rb
		m.height = h
		m.radial_segments = seg
		m.rings = 1
		return m)


static func cone(r: float, h: float, seg: int = 8) -> Mesh:
	return cyl(0.0, r, h, seg)


static func sphere(r: float, seg: int = 12, rings: int = 8) -> Mesh:
	return _cached("s%f,%d,%d" % [r, seg, rings], func() -> Mesh:
		var m := SphereMesh.new()
		m.radius = r
		m.height = r * 2.0
		m.radial_segments = seg
		m.rings = rings
		return m)


## three CapsuleGeometry(radius, length): `length` is the straight middle section.
static func capsule(r: float, length: float) -> Mesh:
	return _cached("k%f,%f" % [r, length], func() -> Mesh:
		var m := CapsuleMesh.new()
		m.radius = r
		m.height = length + r * 2.0
		m.radial_segments = 10
		m.rings = 4
		return m)


static func ico(r: float) -> Mesh:
	return sphere(r, 6, 3)


static func octa(r: float) -> Mesh:
	return sphere(r, 4, 1)


static func tetra(r: float) -> Mesh:
	return cyl(0.0, r, r * 1.33, 3)


static func plane(w: float, d: float) -> Mesh:
	return _cached("p%f,%f" % [w, d], func() -> Mesh:
		var m := PlaneMesh.new()
		m.size = Vector2(w, d)
		return m)


static func disc(r: float, seg: int = 48) -> Mesh:
	return cyl(r, r, 0.004, seg)


static func add(parent: Node, mesh: Mesh, material: Material, pos: Vector3 = Vector3.ZERO, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	mi.position = pos
	mi.rotation_order = EULER_ORDER_XYZ
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## three TorusGeometry(R, tube) lies in the XY plane; Godot's TorusMesh lies in XZ.
## Returns a holder carrying the three.js transform with a correctly oriented mesh inside.
static func torus(parent: Node, radius: float, tube: float, material: Material, pos: Vector3 = Vector3.ZERO, rot: Vector3 = Vector3.ZERO, seg: int = 32) -> Node3D:
	var holder := Node3D.new()
	holder.position = pos
	holder.rotation_order = EULER_ORDER_XYZ
	holder.rotation = rot
	parent.add_child(holder)
	var mesh: Mesh = _cached("t%f,%f,%d" % [radius, tube, seg], func() -> Mesh:
		var m := TorusMesh.new()
		m.inner_radius = radius - tube
		m.outer_radius = radius + tube
		m.rings = seg
		m.ring_segments = 6
		return m)
	var mi := add(holder, mesh, material, Vector3.ZERO, Vector3(PI / 2.0, 0, 0))
	mi.name = "Mesh"
	return holder


## three GridHelper(size, divisions, centerColor, gridColor) with material opacity.
static func grid(parent: Node, size: float, divisions: int, c1: int, c2: int, opacity: float, y: float) -> MeshInstance3D:
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	var half := size / 2.0
	var step := size / divisions
	for i in divisions + 1:
		var k := -half + i * step
		var col := Defs.hexc(c1 if i == divisions / 2 else c2, opacity)
		im.surface_set_color(col)
		im.surface_add_vertex(Vector3(-half, 0, k))
		im.surface_add_vertex(Vector3(half, 0, k))
		im.surface_add_vertex(Vector3(k, 0, -half))
		im.surface_add_vertex(Vector3(k, 0, half))
	im.surface_end()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var mi := MeshInstance3D.new()
	mi.mesh = im
	mi.material_override = m
	mi.position.y = y
	parent.add_child(mi)
	return mi
