class_name Fx
extends Node3D
## Pooled visual effects: tracers, particles, death fragments, shell casings, remote muzzle
## flashes, shockwave rings and impact rings (same pool sizes and curves as the original).

var tracers: Array[Dictionary] = []
var particles: Array[Dictionary] = []
var fragments: Array[Dictionary] = []
var shells: Array[Dictionary] = []
var remote_flash: Array[Dictionary] = []
var shock_waves: Array[Dictionary] = []
var impact_rings: Array[Dictionary] = []


func _ready() -> void:
	for i in 22:
		var im := ImmediateMesh.new()
		var mi := MeshInstance3D.new()
		mi.mesh = im
		var m := Kit.basic(0x77f7ff, 0.9)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mi.material_override = m
		mi.visible = false
		mi.extra_cull_margin = 16384.0
		add_child(mi)
		tracers.append({"mi": mi, "im": im, "mat": m, "life": 0.0})
	var oct := Kit.octa(0.07)
	for i in 120:
		var m := Kit.basic(0xffffff, 0.0, true, false, false)
		var mi := Kit.add(self, oct, m)
		mi.visible = false
		particles.append({"mi": mi, "mat": m, "vel": Vector3.ZERO, "life": 0.0, "max": 0.5, "drag": 1.0})
	var ico := Kit.ico(0.14)
	for i in 120:
		var m := Kit.basic(0xffffff, 0.0, true, false, false)
		var mi := Kit.add(self, ico, m)
		mi.visible = false
		fragments.append({"mi": mi, "mat": m, "vel": Vector3.ZERO, "spin": Vector3.ZERO, "life": 0.0, "max": 0.0, "size": 1.0})
	var shell_mat := StandardMaterial3D.new()
	shell_mat.albedo_color = Defs.hexc(0xd49a42)
	shell_mat.metallic = 0.82
	shell_mat.roughness = 0.28
	var shell_mesh := Kit.cyl(0.026, 0.026, 0.105, 7)
	for i in 12:
		var mi := Kit.add(self, shell_mesh, shell_mat)
		mi.visible = false
		shells.append({"mi": mi, "vel": Vector3.ZERO, "life": 0.0, "max": 1.15, "spin": Vector3.ZERO})
	for i in 14:
		var g := Node3D.new()
		g.visible = false
		add_child(g)
		# No spherical core: a slim directional flame and cross-shaped spark keep targets visible.
		var flare_m := Kit.basic(0xffc16a, 0.0, true, true, false)
		Kit.add(g, Kit.cone(0.052, 0.24, 6), flare_m, Vector3(0, 0, 0.12), Vector3(PI / 2, 0, 0))
		var wide_m := Kit.basic(0xffdf9c, 0.0, true, true, false)
		Kit.add(g, Kit.cone(0.09, 0.35, 6), wide_m, Vector3(0, 0, 0.19), Vector3(PI / 2, 0, 0))
		var ray_m := Kit.basic(0xffe6a0, 0.0, true, false, false)
		Kit.add(g, Kit.box(0.29, 0.016, 0.02), ray_m)
		Kit.add(g, Kit.box(0.016, 0.29, 0.02), ray_m)
		var light := OmniLight3D.new()
		light.light_color = Defs.hexc(0xffc16a)
		light.light_energy = 0.0
		light.omni_range = 2.8
		g.add_child(light)
		remote_flash.append({"g": g, "flare": flare_m, "wide": wide_m, "ray": ray_m, "light": light, "life": 0.0, "max": 0.095})


func reset() -> void:
	for f in remote_flash:
		f.life = 0.0
		f.g.visible = false
	for s in shells:
		s.life = 0.0
		s.mi.visible = false
	for r in impact_rings:
		r.node.queue_free()
	impact_rings.clear()
	for w in shock_waves:
		w.node.queue_free()
	shock_waves.clear()


func tracer(a: Vector3, b: Vector3, color: int = 0x6af7ff, life: float = 0.055, opacity: float = 0.78) -> void:
	var t: Dictionary = tracers[0]
	for x in tracers:
		if x.life <= 0.0:
			t = x
			break
	t.life = life
	t.mi.visible = true
	(t.mat as StandardMaterial3D).albedo_color = Defs.hexc(color, opacity)
	var im: ImmediateMesh = t.im
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	im.surface_add_vertex(a)
	im.surface_add_vertex(b)
	im.surface_end()


static func _rand_dir(ylo: float, yhi: float) -> Vector3:
	var d := Vector3(randf_range(-1, 1), randf_range(ylo, yhi), randf_range(-1, 1))
	return d.normalized() if d.length_squared() > 1e-8 else Vector3.UP


func spawn_burst(pos: Vector3, color: int = 0x66efff, count: int = 18, power: float = 7.0) -> void:
	for i in count:
		var p: Dictionary = particles[0]
		var found := false
		for x in particles:
			if x.life <= 0.0:
				p = x
				found = true
				break
		if not found:
			for x in particles:
				if x.life < p.life:
					p = x
		var dir := _rand_dir(-0.1, 1.2)
		p.mi.position = pos
		(p.mat as StandardMaterial3D).albedo_color = Defs.hexc(color, randf_range(0.72, 1.0))
		p.mi.scale = Vector3.ONE * randf_range(0.55, 1.7)
		p.vel = dir * randf_range(power * 0.25, power)
		p.life = randf_range(0.2, 0.62)
		p.max = p.life
		p.drag = randf_range(0.88, 0.97)
		p.mi.visible = true


func spawn_death_burst(pos: Vector3, color: int = 0xff4c9a, count: int = 30, power: float = 15.0) -> void:
	for i in count:
		var f: Dictionary = fragments[0]
		var found := false
		for x in fragments:
			if x.life <= 0.0:
				f = x
				found = true
				break
		if not found:
			for x in fragments:
				if x.life < f.life:
					f = x
		var dir := _rand_dir(-0.2, 1.2)
		f.mi.position = pos
		f.mi.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
		f.size = randf_range(0.65, 1.8)
		f.mi.scale = Vector3.ONE * f.size
		(f.mat as StandardMaterial3D).albedo_color = Defs.hexc(0xffe7a2 if randf() < 0.28 else color, 1.0)
		f.vel = dir * randf_range(power * 0.42, power)
		f.vel.y += randf_range(1.5, 5.5)
		f.spin = Vector3(randf_range(-12, 12), randf_range(-15, 15), randf_range(-12, 12))
		f.life = randf_range(0.55, 1.05)
		f.max = f.life
		f.mi.visible = true


func shockwave_fx(pos: Vector3, color: int = 0x54edff) -> void:
	for i in 5:
		var m := Kit.basic(color, 0.94 - i * 0.13, true, false, false)
		var node := Kit.torus(self, 1.0, 0.09 - i * 0.012, m, pos + Vector3(0, 0.16 + i * 0.105, 0), Vector3(PI / 2, 0, 0), 64)
		shock_waves.append({"node": node, "mat": m, "life": -i * 0.045, "max": 0.72 + i * 0.045})
	spawn_burst(pos + Vector3(0, 0.5, 0), color, 76, 19.0)


func weapon_impact_fx(pos: Vector3, w: int, head: bool, cam_forward: Vector3) -> void:
	var color := 0xffe17a if head else (0xffa347 if w == 1 else (0x9c9bff if w == 2 else (0xb18aff if w == 3 else 0x66efff)))
	spawn_burst(pos, color, 26 if head else (18 if w == 1 else (22 if w == 2 else (30 if w == 3 else 12))), 9.0 if head else (7.0 if w == 1 else (8.0 if w == 2 else (11.0 if w == 3 else 5.0))))
	for i in (5 if w == 1 else (6 if w == 3 else 3)):
		var d := _rand_dir(-0.35, 1.0)
		tracer(pos, pos + d * randf_range(0.5, 2.8 if w == 3 else 1.8), color, 0.075, 0.9)
	if w == 2 or w == 3:
		var m := Kit.basic(color, 0.9, true, false, false)
		var node := Kit.torus(self, 0.42 if w == 3 else 0.22, 0.018, m, pos, Vector3.ZERO, 28)
		var facing := -cam_forward
		if facing.length_squared() > 1e-6:
			node.basis = Basis(Quaternion(Vector3(0, 0, 1), facing.normalized()))
		impact_rings.append({"node": node, "mat": m, "life": 0.0, "max": 0.42 if w == 3 else 0.28})


func spawn_shell(pos: Vector3, right: Vector3, player_vel: Vector3, w: int) -> void:
	var shell: Dictionary = {}
	for s in shells:
		if s.life <= 0.0:
			shell = s
			break
	if shell.is_empty():
		return
	shell.mi.position = pos
	shell.mi.rotation = Vector3(randf() * PI, randf() * PI, randf() * PI)
	shell.mi.scale = Vector3.ONE * (1.32 if w == 1 else (0.82 if w == 2 else (1.18 if w == 3 else 1.0)))
	shell.vel = right * randf_range(2.8, 4.2) + Vector3(randf_range(-0.6, 0.6), randf_range(2.1, 3.3), randf_range(-0.6, 0.6)) + player_vel * 0.12
	shell.spin = Vector3(randf_range(-16, 16), randf_range(-18, 18), randf_range(-20, 20))
	shell.life = shell.max
	shell.mi.visible = true


func show_remote_flash(muzzle: Vector3, dir: Vector3, w: int) -> void:
	var fx: Dictionary = remote_flash[0]
	for x in remote_flash:
		if x.life <= 0.0:
			fx = x
			break
	var colors := [0x7deaff, 0xff984b, 0x7deaff, 0xffd777]
	var color: int = colors[w] if w >= 0 and w < 4 else colors[0]
	var g: Node3D = fx.g
	g.position = muzzle
	g.basis = Basis(Quaternion(Vector3(0, 0, 1), dir))
	g.visible = true
	fx.max = 0.17 if w == 3 else 0.095
	fx.life = fx.max
	(fx.flare as StandardMaterial3D).albedo_color = Defs.hexc(color, 0.88)
	(fx.wide as StandardMaterial3D).albedo_color = Defs.hexc(0xffd2a0 if w == 1 else color, 0.78 if w == 3 else 0.62)
	(fx.ray as StandardMaterial3D).albedo_color = Defs.hexc(0xffefc0, 0.86)
	(fx.light as OmniLight3D).light_color = Defs.hexc(color)
	(fx.light as OmniLight3D).light_energy = 2.35 if w == 3 else 1.7
	g.scale = Vector3.ONE * (1.22 if w == 1 else (1.08 if w == 2 else (1.3 if w == 3 else 0.98)))


static func _set_alpha(m: StandardMaterial3D, a: float) -> void:
	var c := m.albedo_color
	c.a = a
	m.albedo_color = c


func update(dt: float) -> void:
	for fx in remote_flash:
		if fx.life > 0.0:
			fx.life = maxf(0.0, fx.life - dt)
			var k: float = fx.life / fx.max
			_set_alpha(fx.flare, 0.76 * k)
			_set_alpha(fx.wide, 0.58 * k)
			_set_alpha(fx.ray, 0.78 * k)
			(fx.light as OmniLight3D).light_energy = 1.65 * k
			fx.g.scale = Vector3.ONE * (0.88 + (1.0 - k) * 0.24)
			if fx.life == 0.0:
				fx.g.visible = false
	for p in particles:
		if p.life > 0.0:
			p.life -= dt
			p.vel.y -= 7.5 * dt
			p.vel *= p.drag
			p.mi.position += p.vel * dt
			var k := maxf(0.0, p.life / p.max)
			_set_alpha(p.mat, k)
			p.mi.scale = Vector3.ONE * ((0.45 + k) * 1.25)
			if p.life <= 0.0:
				p.mi.visible = false
	for f in fragments:
		if f.life > 0.0:
			f.life -= dt
			f.vel.y -= 9.5 * dt
			f.vel *= exp(-0.7 * dt)
			f.mi.position += f.vel * dt
			f.mi.rotation += f.spin * dt
			var k := maxf(0.0, f.life / f.max)
			_set_alpha(f.mat, k)
			f.mi.scale = Vector3.ONE * (f.size * (0.72 + 0.28 * k))
			if f.life <= 0.0:
				f.mi.visible = false
	for s in shells:
		if s.life > 0.0:
			s.life -= dt
			s.vel.y -= 19.0 * dt
			s.vel *= exp(-0.22 * dt)
			s.mi.position += s.vel * dt
			s.mi.rotation += s.spin * dt
			if s.mi.position.y < 0.055:
				s.mi.position.y = 0.055
				s.vel.y = absf(s.vel.y) * 0.25
				s.vel.x *= 0.72
				s.vel.z *= 0.72
			if s.life <= 0.0:
				s.mi.visible = false
	for i in range(impact_rings.size() - 1, -1, -1):
		var r: Dictionary = impact_rings[i]
		r.life += dt
		var t := clampf(r.life / r.max, 0.0, 1.0)
		var n: Node3D = r.node
		n.scale = Vector3.ONE * (0.45 + t * 2.2)
		_set_alpha(r.mat, (1.0 - t) * 0.86)
		if r.life >= r.max:
			n.queue_free()
			impact_rings.remove_at(i)
	for i in range(shock_waves.size() - 1, -1, -1):
		var w: Dictionary = shock_waves[i]
		w.life += dt
		var t := clampf(w.life / w.max, 0.0, 1.0)
		var n: Node3D = w.node
		n.scale = Vector3.ONE * (1.0 + t * 26.0)
		_set_alpha(w.mat, (1.0 - t) * 0.92)
		if t >= 1.0:
			n.queue_free()
			shock_waves.remove_at(i)
	for t in tracers:
		if t.life > 0.0:
			t.life -= dt
			if t.life <= 0.0:
				t.mi.visible = false
