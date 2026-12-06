class_name World
extends Node3D
## Map construction and the original's AABB movement/collision model.

var map_root: Node3D
var env: Environment
var active_map := "arena"
var stage_scale := 1.0
var quality := "medium"
## Each obstacle: [minX, maxX, minZ, maxZ, minY, maxY] (already stage-scaled).
var obstacles: Array[PackedFloat32Array] = []
## Each platform: [minX, maxX, minZ, maxZ, top].
var platforms: Array[PackedFloat32Array] = []
var jump_pads: Array[Dictionary] = []
var pickups: Array[Dictionary] = []
var _label_cache := {}


func build(map: String) -> void:
	if map_root:
		map_root.queue_free()
	map_root = Node3D.new()
	map_root.name = "MapRoot"
	add_child(map_root)
	active_map = map
	obstacles.clear()
	platforms.clear()
	jump_pads.clear()
	pickups.clear()
	match map:
		"jungle":
			_build_jungle()
		"city":
			_build_city()
		_:
			_build_arena()
	_build_arena_boundary()
	_apply_stage_scale()
	apply_fog()


func set_background(bg: int, fog: int) -> void:
	env.background_color = Defs.hexc(bg)
	env.fog_light_color = Defs.hexc(fog)


## three.js FogExp2 density -> Godot exponential fog density (matched at typical combat range).
func apply_fog() -> void:
	var d := 0.011
	var ref := 40.0
	if active_map == "jungle":
		d = 0.012 if quality == "low" else 0.018
		ref = 30.0
	elif active_map == "city":
		d = 0.012
	env.fog_density = pow(d * ref, 2.0) / ref


# ---------------------------------------------------------------- collision model

func collides(x: float, z: float, r: float = 0.48, y: float = 0.0, height: float = 1.7) -> bool:
	var boundary := 49.0 * stage_scale
	if absf(x) > boundary - r or absf(z) > boundary - r:
		return true
	for o in obstacles:
		if x + r <= o[0] or x - r >= o[1] or z + r <= o[2] or z - r >= o[3]:
			continue
		var top := o[5]
		var bottom := o[4]
		# Standing on a roof is not a side collision. The player can walk off its edge.
		if y >= top - 0.08:
			continue
		if y + height > bottom + 0.04 and y < top - 0.04:
			return true
	return false


## Moves pos horizontally by vel*dt with per-axis collision; returns the updated [pos, vel].
func move_actor(pos: Vector3, vel: Vector3, dt: float, r: float = 0.48, height: float = 1.7) -> Array:
	var nx := pos.x + vel.x * dt
	var nz := pos.z + vel.z * dt
	if not collides(nx, pos.z, r, pos.y, height):
		pos.x = nx
	else:
		vel.x *= -0.15
	if not collides(pos.x, nz, r, pos.y, height):
		pos.z = nz
	else:
		vel.z *= -0.15
	return [pos, vel]


## Footstep material under a position, mirroring the original's per-mesh footstepSurface tags:
## ground (jungle grass / gravel path, city concrete, arena metal), jungle bridges (metal)
## and boxes (jungle gravel, city concrete, arena metal).
func footstep_surface(pos: Vector3) -> String:
	var ss := stage_scale
	if active_map == "jungle":
		for bx in [-5.0, 5.0]:
			if absf(pos.x - bx * ss) <= 1.6 * ss and absf(pos.z) <= 9.0 * ss and pos.y > 0.2 and pos.y < 1.4:
				return "metal"
	if pos.y > 0.25:
		return "gravel" if active_map == "jungle" else ("concrete" if active_map == "city" else "metal")
	if active_map == "jungle":
		return "gravel" if absf(pos.x) <= 8.5 * ss else "grass"
	return "concrete" if active_map == "city" else "metal"


func landing_height(x: float, z: float, previous_y: float, next_y: float, r: float = 0.48) -> float:
	var floor_y := 0.0
	for s in platforms:
		if x + r <= s[0] or x - r >= s[1] or z + r <= s[2] or z - r >= s[3]:
			continue
		if previous_y >= s[4] - 0.08 and next_y <= s[4] + 0.02:
			floor_y = maxf(floor_y, s[4])
	return floor_y


## Ray against cover boxes (used for the target-vitals line of sight check).
func line_blocked(origin: Vector3, dir: Vector3, dist: float) -> bool:
	for o in obstacles:
		var t := _ray_aabb(origin, dir, Vector3(o[0], o[4], o[2]), Vector3(o[1], o[5], o[3]))
		if t >= 0.0 and t < dist:
			return true
	return false


static func _ray_aabb(o: Vector3, d: Vector3, mn: Vector3, mx: Vector3) -> float:
	var tmin := -INF
	var tmax := INF
	for a in 3:
		if absf(d[a]) < 1e-9:
			if o[a] < mn[a] or o[a] > mx[a]:
				return -1.0
		else:
			var t1 := (mn[a] - o[a]) / d[a]
			var t2 := (mx[a] - o[a]) / d[a]
			tmin = maxf(tmin, minf(t1, t2))
			tmax = minf(tmax, maxf(t1, t2))
	if tmax < maxf(tmin, 0.0):
		return -1.0
	return maxf(tmin, 0.0)


func in_jump_pad(x: float, z: float, hx: float, hz: float) -> Dictionary:
	for pad in jump_pads:
		var dx: float = x - pad.x
		var dz: float = z - pad.z
		var c := cos(pad.yaw)
		var s := sin(pad.yaw)
		var lx := dx * c - dz * s
		var lz := dx * s + dz * c
		if absf(lx) < hx and absf(lz) < hz:
			return pad
	return {}


# ---------------------------------------------------------------- building blocks

func add_box(x: float, y: float, z: float, w: float, h: float, d: float, material: Material, collide: bool = true) -> MeshInstance3D:
	var mesh := Kit.add(map_root, Kit.box(w, h, d), material, Vector3(x, y, z))
	_shadow(mesh)
	if collide:
		obstacles.append(PackedFloat32Array([x - w / 2, x + w / 2, z - d / 2, z + d / 2, y - h / 2, y + h / 2]))
		if h >= 1.2:
			platforms.append(PackedFloat32Array([x - w / 2, x + w / 2, z - d / 2, z + d / 2, y + h / 2]))
	return mesh


func _shadow(mi: GeometryInstance3D) -> void:
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if quality == "ultra" else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _ground(w: float, d: float, material: Material, pos: Vector3) -> MeshInstance3D:
	return Kit.add(map_root, Kit.plane(w, d), material, pos)


func _apply_stage_scale() -> void:
	stage_scale = 2.0
	map_root.scale = Vector3(stage_scale, 1, stage_scale)
	for o in obstacles:
		for i in 4:
			o[i] *= stage_scale
	for s in platforms:
		for i in 4:
			s[i] *= stage_scale
	for pad in jump_pads:
		pad.x *= stage_scale
		pad.z *= stage_scale
	for p in pickups:
		p.x *= stage_scale
		p.z *= stage_scale


func _build_arena_boundary() -> void:
	var glass := Kit.basic(0x54eaff, 0.075, false, true, false)
	var glow := Kit.basic(0x54eaff, 0.42)
	var wall_h := 44.0
	var edge := 49.0
	Kit.add(map_root, Kit.box(98, wall_h, 0.22), glass, Vector3(0, wall_h / 2, -edge))
	Kit.add(map_root, Kit.box(98, wall_h, 0.22), glass, Vector3(0, wall_h / 2, edge))
	Kit.add(map_root, Kit.box(0.22, wall_h, 98), glass, Vector3(-edge, wall_h / 2, 0))
	Kit.add(map_root, Kit.box(0.22, wall_h, 98), glass, Vector3(edge, wall_h / 2, 0))
	for sign in [-1.0, 1.0]:
		Kit.add(map_root, Kit.box(98, 0.1, 0.16), glow, Vector3(0, wall_h, sign * edge))
		Kit.add(map_root, Kit.box(0.16, 0.1, 98), glow, Vector3(sign * edge, wall_h, 0))


func add_tree(x: float, z: float, s: float = 1.0) -> void:
	var g := Node3D.new()
	g.position = Vector3(x, 0, z)
	map_root.add_child(g)
	Kit.add(g, Kit.cyl(0.22 * s, 0.42 * s, 3.3 * s, 7), Kit.mat(0x57402b, 0x24170c, 0.95), Vector3(0, 1.65 * s, 0))
	for i in 5:
		var leaf := Kit.add(g, Kit.ico((1.05 + randf() * 0.25) * s), Kit.mat(0x285b39 if i % 2 else 0x377648, 0x102a14, 0.94),
			Vector3(randf_range(-0.65, 0.65) * s, 3.05 * s + randf_range(-0.3, 0.8) * s, randf_range(-0.65, 0.65) * s))
		leaf.scale = Vector3(1.25, 0.78, 1)
	obstacles.append(PackedFloat32Array([x - 0.48 * s, x + 0.48 * s, z - 0.48 * s, z + 0.48 * s, 0.0, 3.3 * s]))


func add_jump_pad(x: float, z: float, yaw: float, color: int) -> void:
	var g := Node3D.new()
	g.position = Vector3(x, 0.04, z)
	g.rotation.y = yaw
	map_root.add_child(g)
	var frame := Kit.mat(0x14243a, 0x062e46, 0.38, 0.68)
	var top := Kit.mat(0x203e55, color, 0.28, 0.52)
	var ramp := 0.14
	Kit.add(g, Kit.box(6.2, 0.42, 8.2), frame, Vector3(0, 0.4, 0), Vector3(ramp, 0, 0))
	Kit.add(g, Kit.box(5.7, 0.09, 7.7), top, Vector3(0, 0.65, 0), Vector3(ramp, 0, 0))
	var edge := Kit.basic(color, 0.95)
	for xs in [-1.0, 1.0]:
		Kit.add(g, Kit.box(0.09, 0.12, 7.35), edge, Vector3(xs * 2.78, 0.72, 0), Vector3(ramp, 0, 0))
	for i in 3:
		var zp := 1.7 - i * 1.65
		for side in [-1.0, 1.0]:
			Kit.add(g, Kit.box(1.18, 0.075, 0.16), edge, Vector3(side * 0.43, 0.77 - sin(ramp) * zp, zp), Vector3(ramp, side * 0.62, 0))
	var ring := Kit.torus(g, 2.05, 0.055, edge, Vector3(0, 0.77, 0), Vector3(-PI / 2, 0, 0))
	jump_pads.append({"x": x, "z": z, "yaw": yaw, "group": g, "color": color, "ring": ring})


func _pickup_label(text: String, color: int) -> Texture2D:
	var key := text + str(color)
	if _label_cache.has(key):
		return _label_cache[key]
	var vp := SubViewport.new()
	vp.size = Vector2i(256, 64)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(vp)
	var panel := Panel.new()
	panel.position = Vector2(4, 5)
	panel.size = Vector2(248, 54)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(3 / 255.0, 10 / 255.0, 20 / 255.0, 0.9)
	sb.border_color = Defs.hexc(color)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(8)
	panel.add_theme_stylebox_override("panel", sb)
	vp.add_child(panel)
	var label := Label.new()
	label.text = text
	label.size = Vector2(256, 64)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", Kit.font(700))
	label.add_theme_font_size_override("font_size", 25)
	label.add_theme_color_override("font_color", Color("#f5fbff"))
	vp.add_child(label)
	var tex := vp.get_texture()
	_label_cache[key] = tex
	return tex


func _build_pickups() -> void:
	var defs: Array
	if active_map == "jungle":
		defs = [[-29, -10, "ammo", 0x28cfff], [29, 10, "ammo", 0x28cfff], [-12, 30, "overdrive", 0xeaff38], [12, -30, "overdrive", 0xeaff38], [-40, 0, "speed", 0xff8a24], [40, 0, "speed", 0xff8a24], [-28, 32, "repair", 0x35e99a], [28, -32, "repair", 0x35e99a]]
	else:
		defs = [[-27, -8, "ammo", 0x28cfff], [27, 8, "ammo", 0x28cfff], [-8, 27, "overdrive", 0xeaff38], [8, -27, "overdrive", 0xeaff38], [-37, 0, "speed", 0xff8a24], [37, 0, "speed", 0xff8a24], [-22, 30, "repair", 0x35e99a], [22, -30, "repair", 0x35e99a]]
	var labels := {"ammo": "AMMO", "overdrive": "FIRE RATE", "speed": "SPEED 1.5X", "repair": "REPAIR"}
	for d in defs:
		var color: int = d[3]
		var type: String = d[2]
		var g := Node3D.new()
		g.position = Vector3(d[0], 0.8, d[1])
		map_root.add_child(g)
		var core_mat := StandardMaterial3D.new()
		core_mat.albedo_color = Defs.hexc(color)
		core_mat.emission_enabled = true
		core_mat.emission = Defs.hexc(color)
		core_mat.emission_energy_multiplier = 2.1
		core_mat.metallic = 0.25
		core_mat.roughness = 0.25
		var core := Kit.add(g, Kit.tetra(0.56) if type == "speed" else Kit.octa(0.48), core_mat)
		var ring := Kit.torus(g, 0.72, 0.045, Kit.basic(color, 0.95), Vector3.ZERO, Vector3(PI / 2, 0, 0), 28)
		var beam_mat := Kit.basic(color, 0.14, false, true, false)
		Kit.add(g, Kit.cyl(0.09, 0.34, 2.8, 8), beam_mat, Vector3(0, 0.2, 0))
		# Like the original, pickups live under the stage-scaled map root.
		var spr := Sprite3D.new()
		spr.texture = _pickup_label(labels[type], color)
		spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		spr.pixel_size = 2.25 / 256.0
		spr.position.y = 1.25
		spr.shaded = false
		spr.transparent = true
		g.add_child(spr)
		pickups.append({"x": float(d[0]), "z": float(d[1]), "type": type, "group": g, "core": core, "ring": ring, "label": spr, "active": true, "respawn": 0.0})


# ---------------------------------------------------------------- maps

func _build_jungle() -> void:
	set_background(0x102b27, 0x173b31)
	_ground(112, 112, Kit.mat(0x315d38, 0x102718, 0.98), Vector3(0, -0.12, 0))
	_ground(17, 112, Kit.mat(0x98734c, 0x392819, 0.95), Vector3(0, -0.07, 0))
	var river := StandardMaterial3D.new()
	river.albedo_color = Defs.hexc(0x1c8f9b, 0.88)
	river.emission_enabled = true
	river.emission = Defs.hexc(0x064653)
	river.roughness = 0.18
	river.metallic = 0.45
	river.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ground(13, 112, river, Vector3(23, -0.06, 0))
	var rock := Kit.mat(0x53634b, 0x17251a, 0.95)
	var ruin := Kit.mat(0x726d55, 0x29291c, 0.92)
	var wood := Kit.mat(0x543b27, 0x1c1008, 0.96)
	var blocks := [[-22, -24, 10, 4, 5], [22, -24, 8, 5, 5], [-22, 24, 9, 4, 5], [22, 24, 9, 4, 5], [-38, 0, 4, 7, 12], [38, 0, 4, 7, 12], [-7, -35, 9, 3, 3], [7, 35, 9, 3, 3]]
	for i in blocks.size():
		var v: Array = blocks[i]
		add_box(v[0], v[3] / 2.0, v[1], v[2], v[3], v[4], rock if i % 2 else ruin)
	for i in 44:
		var x := randf_range(-47, 47)
		var z := randf_range(-47, 47)
		if absf(x) < 13 and absf(z) < 14:
			continue
		if absf(x - 23) < 9:
			continue
		add_tree(x, z, randf_range(0.78, 1.35))
	for x in [-5.0, 5.0]:
		var bridge := add_box(x, 0.48, 0, 3.2, 0.7, 18, wood, false)
		bridge.rotation.y = 0.02
	for x in [-34.0, 34.0]:
		add_box(x, 3, 0, 1.5, 6, 1.5, ruin, false)
		add_box(x, 6, 0, 8, 1.2, 1.5, ruin, false)
	for i in 9:
		Kit.add(map_root, Kit.cone(0.55, randf_range(1.4, 2.5), 5), Kit.mat(0x7f9b51, 0x243812, 0.9), Vector3(randf_range(-44, 44), 0.7, randf_range(-44, 44)))
	add_jump_pad(-43, -39, -PI / 4, 0xb7ff58)
	add_jump_pad(43, -39, PI / 4, 0x57f4d0)
	add_jump_pad(-43, 39, PI / 4, 0xffcf65)
	add_jump_pad(43, 39, -PI / 4, 0xb7ff58)
	_build_pickups()


func _build_city() -> void:
	set_background(0x0a1020, 0x101c2d)
	_ground(112, 112, Kit.mat(0x202b39, 0x080f19, 0.86, 0.35), Vector3(0, -0.1, 0))
	var road := Kit.mat(0x101722, 0x03070d, 0.74, 0.45)
	var building := [Kit.mat(0x27354a, 0x081b2c, 0.42, 0.55), Kit.mat(0x3a2c4a, 0x230b28, 0.42, 0.5), Kit.mat(0x30443e, 0x102b1c, 0.5, 0.44)]
	for i in range(-2, 3):
		var x := i * 19.0
		add_box(x, 5, -36, 11, 10, 14, building[(i + 2) % 3])
		add_box(x, 7, 36, 12, 14, 15, building[(i + 4) % 3])
	add_box(-35, 0.12, 0, 17, 0.22, 112, road, false)
	add_box(35, 0.12, 0, 17, 0.22, 112, road, false)
	add_box(0, 0.12, 0, 14, 0.22, 112, road, false)
	for i in 12:
		var x := randf_range(-45, 45)
		var z := randf_range(-45, 45)
		if absf(x) < 12 or absf(z) < 14:
			continue
		add_box(x, randf_range(3, 7), z, randf_range(5, 9), randf_range(6, 14), randf_range(5, 9), building[i % 3])
	for i in 10:
		var lamp := Node3D.new()
		lamp.position = Vector3(-15.0 if i % 2 else 15.0, 0, -42 + i * 9)
		map_root.add_child(lamp)
		Kit.add(lamp, Kit.cyl(0.08, 0.12, 5, 6), Kit.mat(0x4c6476, 0x102a42, 0.35, 0.8), Vector3(0, 2.5, 0))
		var bulb := OmniLight3D.new()
		bulb.light_color = Defs.hexc(0x52eaff if i % 2 else 0xff65bc)
		bulb.light_energy = 1.2
		bulb.omni_range = 11.0
		bulb.position.y = 5
		lamp.add_child(bulb)
	add_jump_pad(-43, -42, -PI / 4, 0x57eaff)
	add_jump_pad(43, 42, PI / 4, 0xff64a6)
	_build_pickups()


func _build_arena() -> void:
	set_background(0x070b18, 0x080d1d)
	_ground(110, 110, Kit.mat(0x101a2b, 0x071020, 0.88, 0.25), Vector3(0, -0.08, 0))
	Kit.grid(map_root, 110, 55, 0x1c8da7, 0x16314a, 0.3, -0.055)
	var wall := Kit.mat(0x121f35, 0x071d34, 0.52, 0.45)
	var trim_c := Kit.basic(0x38eaff)
	var trim_p := Kit.basic(0xff2b9b)
	add_box(0, 3, -52, 108, 6, 2, wall)
	add_box(0, 3, 52, 108, 6, 2, wall)
	add_box(-52, 3, 0, 2, 6, 108, wall)
	add_box(52, 3, 0, 2, 6, 108, wall)
	for i in range(-4, 5):
		var x := i * 10.0
		var odd := absi(i) % 2 == 1
		add_box(x, 2.5, 0, 2.5, 5, 2.5, Kit.mat(0x17263a if odd else 0x251932, 0x062c4a if odd else 0x390c2b, 0.45, 0.45))
		add_box(x, 5.05, 0, 2.7, 0.12, 2.7, trim_c if odd else trim_p, false)
		add_box(x, 0.08, 0, 3, 0.12, 3, Kit.mat(0x0a1829, 0x061f3d), false)
	var crate := Kit.mat(0x26374d, 0x071a2c, 0.62, 0.42)
	var crate2 := Kit.mat(0x3a2443, 0x260a24, 0.58, 0.3)
	var islands := [[-18, 0, -18, 7, 3, 5], [18, 0, -18, 7, 3, 5], [-18, 0, 18, 7, 3, 5], [18, 0, 18, 7, 3, 5], [-3, 0, -28, 12, 2.4, 3], [3, 0, 28, 12, 2.4, 3], [-30, 0, 3, 3, 2.5, 13], [30, 0, -3, 3, 2.5, 13]]
	for i in islands.size():
		var a: Array = islands[i]
		add_box(a[0], a[4] / 2.0, a[2], a[3], a[4], a[5], crate2 if i % 2 else crate)
	var lows := [[-34, -25], [34, -25], [-34, 25], [34, 25], [-8, -8], [8, 8], [-8, 8], [8, -8]]
	for i in lows.size():
		add_box(lows[i][0], 0.85, lows[i][1], 3.2, 1.7, 3.2, crate if i % 2 else crate2)
	var tower := Kit.mat(0x26384d, 0x0b3550, 0.42, 0.62)
	var tower_glass := Kit.basic(0x59eaff, 0.72)
	for p in [[-29, -28], [29, -28], [-29, 28], [29, 28]]:
		var x: float = p[0]
		var z: float = p[1]
		add_box(x, 4.5, z, 10, 9, 10, tower)
		for side in [-1.0, 1.0]:
			Kit.add(map_root, Kit.box(10.05, 0.34, 0.055), tower_glass, Vector3(x, 4.4, z + side * 5.03))
			Kit.add(map_root, Kit.box(0.055, 0.34, 10.05), tower_glass, Vector3(x + side * 5.03, 4.4, z))
		Kit.add(map_root, Kit.box(3.2, 0.08, 3.2), Kit.basic(0x7dffbd), Vector3(x, 9.06, z))
	for s in [-1.0, 1.0]:
		Kit.add(map_root, Kit.box(100, 0.07, 0.12), trim_c, Vector3(0, 0.12, s * 49))
		Kit.add(map_root, Kit.box(0.12, 0.07, 100), trim_p, Vector3(s * 49, 0.12, 0))
	for i in 16:
		var a := i * PI / 8
		Kit.add(map_root, Kit.cyl(0.22, 0.36, 7, 6), Kit.mat(0x16394b if i % 2 else 0x3a1638, 0x00dfff if i % 2 else 0xff168c), Vector3(cos(a) * 45, 3.5, sin(a) * 45))
	add_jump_pad(-39, -37, -3 * PI / 4, 0x43efff)
	add_jump_pad(39, -37, 3 * PI / 4, 0xff4aa8)
	add_jump_pad(-39, 37, -PI / 4, 0xff4aa8)
	add_jump_pad(39, 37, PI / 4, 0x43efff)
	add_jump_pad(0, -42, PI, 0xb7ff58)
	_build_pickups()
