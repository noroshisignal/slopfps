class_name Actor
extends Node3D
## Humanoid operator model (makeActor), enemy outline, walk animation and exact-geometry hits.
## Every visible body mesh is a hit surface (the held rifle is excluded), tested analytically
## against its primitive shape through the live animated transform hierarchy.

var torso: Node3D
var head_rig: Node3D
var left_arm: Node3D
var right_arm: Node3D
var left_leg: Node3D
var right_leg: Node3D
var rifle: Node3D
var outline_mat: StandardMaterial3D
## [node, kind, a, b, c, head]  kind: 0 box(half extents a,b,c) 1 sphere(r=a) 2 capsule(r=a, half segment=b)
var _parts: Array = []
var _materials: Array[StandardMaterial3D] = []
var _in_head := false
var _in_rifle := false


func build(color: int, accent: int, character: String = "vanguard", skin: String = "standard") -> Actor:
	var skin_color := 0x858c91 if skin == "urban" else (0x4f7048 if skin == "jungle" else (0x343b46 if skin == "carbon" else color))
	var armor := _m(Kit.mat(skin_color, skin_color, 0.46, 0.32))
	var dark := _m(Kit.mat(0x121a2b, 0x071525, 0.5, 0.42))
	var metal := _m(Kit.mat(0x52677d, 0x15283b, 0.34, 0.72))
	var accent_mat := StandardMaterial3D.new()
	accent_mat.albedo_color = Defs.hexc(accent)
	accent_mat.emission_enabled = true
	accent_mat.emission = Defs.hexc(accent)
	accent_mat.emission_energy_multiplier = 1.15
	accent_mat.metallic = 0.35
	accent_mat.roughness = 0.3
	_m(accent_mat)
	var visor_mat := _m(Kit.basic(accent))
	var heavy := character == "heavy"
	var scout := character == "scout"
	torso = _node(self, Vector3(0, 1.08, 0))
	_cap(torso, 0.42 if heavy else 0.34, 0.56 if heavy else 0.62, armor, Vector3(0, 0.02, 0))
	_box(torso, Vector3(0.84 if heavy else 0.68, 0.54, 0.39), dark, Vector3(0, 0.02, 0.08))
	_box(torso, Vector3(0.62 if heavy else 0.49, 0.3, 0.045), metal, Vector3(0, 0.07, 0.29))
	_box(torso, Vector3(0.22, 0.055, 0.025), accent_mat, Vector3(0, 0.12, 0.32))
	_box(torso, Vector3(0.68, 0.15, 0.4), dark, Vector3(0, -0.35, 0))
	_box(torso, Vector3(0.68 if heavy else 0.46, 0.62, 0.28), dark, Vector3(0, 0.02, -0.31))
	for side in [-1.0, 1.0]:
		_box(torso, Vector3(0.17, 0.21, 0.2), metal, Vector3(side * 0.31, -0.32, 0.11))
		_sph(torso, 0.25 if heavy else 0.19, armor, Vector3(side * (0.48 if heavy else 0.41), 0.28, 0.02))
		_box(torso, Vector3(0.16, 0.07, 0.23), accent_mat, Vector3(side * (0.48 if heavy else 0.41), 0.28, 0.12))
	_cyl(torso, 0.12, 0.14, 0.18, dark, Vector3(0, 0.43, 0))
	head_rig = _node(torso, Vector3(0, 0.59, 0))
	_in_head = true
	var head := _sph(head_rig, 0.235, _m(Kit.mat(0x26364b, 0x0b1829, 0.36, 0.48)), Vector3.ZERO)
	head.scale = Vector3(0.92, 1.08, 0.9)
	var helmet := _sph(head_rig, 0.27, dark, Vector3(0, 0.075, 0))
	helmet.scale = Vector3(1.08, 0.72, 1.03)
	_box(head_rig, Vector3(0.44, 0.07, 0.2), metal, Vector3(0, 0.105, 0.08))
	_box(head_rig, Vector3(0.43 if scout else 0.37, 0.115, 0.045), visor_mat, Vector3(0, 0.005, 0.215))
	_box(head_rig, Vector3(0.08, 0.16, 0.15), metal, Vector3(-0.24, 0.01, 0))
	_box(head_rig, Vector3(0.08, 0.16, 0.15), metal, Vector3(0.24, 0.01, 0))
	_in_head = false
	left_arm = _node(self, Vector3(-0.43, 1.36, 0.05))
	right_arm = _node(self, Vector3(0.43, 1.36, 0.05))
	for pair in [[-1.0, left_arm], [1.0, right_arm]]:
		var arm: Node3D = pair[1]
		_cap(arm, 0.115, 0.35, armor, Vector3(0, -0.22, 0))
		_sph(arm, 0.115, metal, Vector3(0, -0.43, 0))
		_cap(arm, 0.095, 0.34, dark, Vector3(0, -0.62, 0))
		_box(arm, Vector3(0.19, 0.19, 0.22), metal, Vector3(0, -0.63, 0.06))
		_sph(arm, 0.105, _m(Kit.mat(0x111927, 0, 0.55, 0.35)), Vector3(0, -0.84, 0.075))
		if pair[0] > 0.0:
			_box(arm, Vector3(0.13, 0.055, 0.13), accent_mat, Vector3(0, -0.58, 0.13))
	left_leg = _node(self, Vector3(-0.2, 1, 0))
	right_leg = _node(self, Vector3(0.2, 1, 0))
	for leg in [left_leg, right_leg]:
		_cap(leg, 0.145, 0.38, armor, Vector3(0, -0.25, 0))
		_box(leg, Vector3(0.24, 0.2, 0.2), metal, Vector3(0, -0.48, 0.11))
		_cap(leg, 0.105, 0.37, dark, Vector3(0, -0.69, -0.015))
		_box(leg, Vector3(0.27, 0.16, 0.43), dark, Vector3(0, -0.91, 0.12))
		_box(leg, Vector3(0.28, 0.045, 0.4), accent_mat, Vector3(0, -0.99, 0.13))
	# A compact rifle gives the silhouette a readable combat pose (not a hit surface).
	rifle = _node(torso, Vector3(0.02, -0.3, 0.24))
	rifle.rotation.x = -0.08
	_in_rifle = true
	_box(rifle, Vector3(0.14, 0.14, 0.62), dark, Vector3(0, 0, 0.08))
	var barrel := _cyl(rifle, 0.028, 0.028, 0.55, metal, Vector3(0, 0.015, 0.55))
	barrel.rotation.x = PI / 2
	_box(rifle, Vector3(0.12, 0.13, 0.2), armor, Vector3(0, 0, -0.31))
	_box(rifle, Vector3(0.07, 0.07, 0.14), accent_mat, Vector3(0, 0.1, 0.08))
	_in_rifle = false
	return self


func _m(m: StandardMaterial3D) -> StandardMaterial3D:
	_materials.append(m)
	return m


func _node(parent: Node3D, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	parent.add_child(n)
	return n


func _register(mi: MeshInstance3D, kind: int, a: float, b: float, c: float) -> void:
	if not _in_rifle:
		_parts.append([mi, kind, a, b, c, _in_head])


func _box(parent: Node3D, size: Vector3, m: Material, pos: Vector3) -> MeshInstance3D:
	var mi := Kit.add(parent, Kit.box(size.x, size.y, size.z), m, pos)
	_register(mi, 0, size.x / 2, size.y / 2, size.z / 2)
	return mi


func _sph(parent: Node3D, r: float, m: Material, pos: Vector3) -> MeshInstance3D:
	var mi := Kit.add(parent, Kit.sphere(r, 14, 10), m, pos)
	_register(mi, 1, r, 0, 0)
	return mi


func _cap(parent: Node3D, r: float, length: float, m: Material, pos: Vector3) -> MeshInstance3D:
	var mi := Kit.add(parent, Kit.capsule(r, length), m, pos)
	_register(mi, 2, r, length / 2, 0)
	return mi


func _cyl(parent: Node3D, rt: float, rb: float, h: float, m: Material, pos: Vector3) -> MeshInstance3D:
	var mi := Kit.add(parent, Kit.cyl(rt, rb, h, 9), m, pos)
	var r := maxf(rt, rb)
	_register(mi, 2, r, maxf(0.0, h / 2 - r), 0)
	return mi


## Back-face hull outline (addEnemyOutline). `grow` is the hull thickness in metres.
func add_outline(color: int, grow: float = 0.004) -> Actor:
	outline_mat = StandardMaterial3D.new()
	outline_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	outline_mat.cull_mode = BaseMaterial3D.CULL_FRONT
	outline_mat.albedo_color = Defs.hexc(color, 0.94)
	outline_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	outline_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	outline_mat.grow = true
	outline_mat.grow_amount = grow
	for m in _materials:
		m.next_pass = outline_mat
	return self


func set_outline(color: int, opacity: float, grow: float) -> void:
	if outline_mat:
		outline_mat.albedo_color = Defs.hexc(color, opacity)
		outline_mat.grow_amount = grow


func animate(speed: float, time: float, emote: bool = false) -> void:
	if emote:
		# Goblin dance emote: rifle hidden, bouncing torso, flailing raised arms.
		var ph := time * 11.5
		rifle.visible = false
		left_leg.rotation.x = sin(ph * 1.35 + PI) * 1.02
		right_leg.rotation.x = sin(ph * 1.35) * 1.02
		left_leg.rotation.z = -0.12 + sin(ph * 0.68) * 0.16
		right_leg.rotation.z = 0.12 - sin(ph * 0.68) * 0.16
		left_arm.rotation.x = -2.05 + sin(ph * 1.7) * 0.48
		right_arm.rotation.x = -2.05 + cos(ph * 1.7) * 0.48
		left_arm.rotation.z = -1.05 + sin(ph * 1.1) * 0.5
		right_arm.rotation.z = 1.05 - cos(ph * 1.1) * 0.5
		torso.position.y = 1.08 + absf(sin(ph * 1.35)) * 0.13
		torso.rotation = Vector3(sin(ph * 0.7) * 0.16, sin(ph * 0.9) * 0.38, sin(ph * 1.8) * 0.16)
		head_rig.rotation = Vector3(sin(ph * 1.6) * 0.12, cos(ph * 0.9) * 0.18, sin(ph * 1.3) * 0.13)
		return
	rifle.visible = true
	left_leg.rotation.z = 0.0
	right_leg.rotation.z = 0.0
	torso.rotation.y = 0.0
	head_rig.rotation.y = 0.0
	head_rig.rotation.z = 0.0
	var blend := clampf(speed / 4.5, 0.0, 1.0)
	var phase := time * (6.0 + minf(speed, 12.0) * 0.45)
	var swing := sin(phase) * 0.62 * blend
	left_leg.rotation.x = swing
	right_leg.rotation.x = -swing
	left_arm.rotation.x = -swing * 0.72 - 0.08
	right_arm.rotation.x = swing * 0.72 - 0.18
	left_arm.rotation.z = -0.04
	right_arm.rotation.z = 0.04
	torso.position.y = 1.08 + (absf(sin(phase * 2.0)) * 0.035 if blend > 0.0 else 0.0)
	torso.rotation.x = -0.035 * blend if blend > 0.0 else 0.0
	torso.rotation.z = 0.0
	head_rig.rotation.x = sin(phase * 2.0) * 0.018 if blend > 0.0 else 0.0
	rifle.rotation.x = -0.08 + sin(phase * 2.0) * 0.025 * blend


func head_world_position() -> Vector3:
	return head_rig.global_position


## Nearest hit along a normalized world ray: {dist, head, point} or {} on a miss.
func ray_hit(origin: Vector3, dir: Vector3, max_range: float) -> Dictionary:
	var best := INF
	var head := false
	for p in _parts:
		var node: MeshInstance3D = p[0]
		var inv := node.global_transform.affine_inverse()
		var lo := inv * origin
		var ld := inv.basis * dir
		var t := -1.0
		match int(p[1]):
			0:
				t = _ray_box(lo, ld, Vector3(p[2], p[3], p[4]))
			1:
				t = _ray_sphere(lo, ld, Vector3.ZERO, p[2])
			_:
				t = _ray_capsule(lo, ld, p[2], p[3])
		if t >= 0.0 and t <= max_range and t < best:
			best = t
			head = p[5]
	if best == INF:
		return {}
	return {"dist": best, "head": head, "point": origin + dir * best}


static func _ray_box(o: Vector3, d: Vector3, h: Vector3) -> float:
	var tmin := -INF
	var tmax := INF
	for a in 3:
		if absf(d[a]) < 1e-12:
			if absf(o[a]) > h[a]:
				return -1.0
		else:
			var t1 := (-h[a] - o[a]) / d[a]
			var t2 := (h[a] - o[a]) / d[a]
			tmin = maxf(tmin, minf(t1, t2))
			tmax = minf(tmax, maxf(t1, t2))
	if tmax < maxf(tmin, 0.0):
		return -1.0
	return tmin if tmin >= 0.0 else tmax


static func _ray_sphere(o: Vector3, d: Vector3, c: Vector3, r: float) -> float:
	var oc := o - c
	var a := d.dot(d)
	var b := 2.0 * oc.dot(d)
	var cc := oc.dot(oc) - r * r
	var disc := b * b - 4.0 * a * cc
	if disc < 0.0 or a < 1e-12:
		return -1.0
	var s := sqrt(disc)
	var t := (-b - s) / (2.0 * a)
	if t < 0.0:
		t = (-b + s) / (2.0 * a)
	return t


static func _ray_capsule(o: Vector3, d: Vector3, r: float, h: float) -> float:
	var best := INF
	var a := d.x * d.x + d.z * d.z
	if a > 1e-12:
		var b := 2.0 * (o.x * d.x + o.z * d.z)
		var c := o.x * o.x + o.z * o.z - r * r
		var disc := b * b - 4.0 * a * c
		if disc >= 0.0:
			var s := sqrt(disc)
			for t in [(-b - s) / (2.0 * a), (-b + s) / (2.0 * a)]:
				if t >= 0.0 and absf(o.y + t * d.y) <= h:
					best = minf(best, t)
					break
	for cy in [-h, h]:
		var t := _ray_sphere(o, d, Vector3(0, cy, 0), r)
		if t >= 0.0:
			best = minf(best, t)
	return best if best < INF else -1.0
