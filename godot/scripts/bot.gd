extends CharacterBody3D
## Hostile bot: strafes toward the player, shoots with distance-based accuracy.

const GRAVITY := 22.0

var hp := 100.0
var max_hp := 100.0
var elite := false
var alive := true
var respawn := 0.0
var think := 0.0
var strafe := 1.0
var fire_at := 1.0
var knockback := 0.0
var target: Node3D
var main: Node
var body_mesh: MeshInstance3D
var _phase := 0.0
var _legs: Array[Node3D] = []


func setup(color: Color, accent: Color, is_elite: bool) -> void:
	elite = is_elite
	max_hp = 260.0 if elite else 100.0
	hp = max_hp
	fire_at = randf_range(0.5, 2.0)
	var shape := CollisionShape3D.new()
	shape.name = "CollisionShape3D"
	var cap := CapsuleShape3D.new()
	cap.radius = 0.48
	cap.height = 1.9
	shape.shape = cap
	shape.position.y = 0.95
	add_child(shape)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.4
	mat.metallic = 0.3
	var glow := StandardMaterial3D.new()
	glow.albedo_color = accent
	glow.emission_enabled = true
	glow.emission = accent
	glow.emission_energy_multiplier = 2.2
	body_mesh = _part(BoxMesh.new(), Vector3(0.72, 0.78, 0.42), Vector3(0, 1.22, 0), mat)
	_part(BoxMesh.new(), Vector3(0.46, 0.4, 0.44), Vector3(0, 1.82, 0), mat)
	_part(BoxMesh.new(), Vector3(0.38, 0.09, 0.05), Vector3(0, 1.86, -0.23), glow)
	_part(BoxMesh.new(), Vector3(0.74, 0.07, 0.44), Vector3(0, 1.36, 0), glow)
	for side in [-0.2, 0.2]:
		var pivot := Node3D.new()
		pivot.position = Vector3(side, 0.82, 0)
		add_child(pivot)
		var leg := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.22, 0.8, 0.24)
		leg.mesh = bm
		leg.material_override = mat
		leg.position.y = -0.4
		pivot.add_child(leg)
		_legs.append(pivot)
	if elite:
		scale = Vector3.ONE * 1.28


func _part(m: BoxMesh, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	m.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
	return mi


func _physics_process(dt: float) -> void:
	if not alive:
		respawn -= dt
		if respawn <= 0.0:
			var a := randf() * TAU
			var r := randf_range(25.0, 38.0)
			global_position = Vector3(cos(a) * r, 0.5, sin(a) * r)
			velocity = Vector3.ZERO
			hp = max_hp
			alive = true
			visible = true
			$CollisionShape3D.disabled = false
		return
	if not main.running:
		return
	think -= dt
	if think <= 0.0:
		think = randf_range(0.45, 0.9)
		strafe = -1.0 if randf() < 0.5 else 1.0
	knockback = maxf(0.0, knockback - dt)
	var to := target.global_position - global_position
	to.y = 0.0
	var dist := to.length()
	var dir := to / maxf(dist, 0.001)
	var side := Vector3(-dir.z, 0, dir.x) * strafe
	var want := (dir * (1.0 if dist > 14.0 else -0.35) + side * 0.8).normalized() * 9.5
	if knockback <= 0.0:
		var h := Vector3(velocity.x, 0, velocity.z).lerp(want, 1.0 - exp(-4.0 * dt))
		velocity.x = h.x
		velocity.z = h.z
	velocity.y -= GRAVITY * dt
	move_and_slide()
	rotation.y = atan2(-dir.x, -dir.z)
	var speed := Vector2(velocity.x, velocity.z).length()
	_phase += dt * (6.0 + minf(speed, 12.0) * 0.45)
	var swing := sin(_phase) * 0.62 * clampf(speed / 4.5, 0.0, 1.0)
	_legs[0].rotation.x = swing
	_legs[1].rotation.x = -swing

	fire_at -= dt
	if dist < 33.0 and fire_at <= 0.0:
		fire_at = randf_range(0.8, 1.5)
		if randf() < clampf(0.65 - dist * 0.012, 0.25, 0.58):
			main.bot_shot(self)


func damage(amount: float) -> bool:
	if not alive:
		return false
	hp -= amount
	if hp <= 0.0:
		alive = false
		visible = false
		$CollisionShape3D.disabled = true
		respawn = 7.5 if elite else 4.2
		return true
	return false
