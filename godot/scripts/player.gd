extends CharacterBody3D
## First-person player: movement, jump, double-tap jetpack, crouch.
## Tuned to the same numbers as the Rust version (speed 13.5 / 19 sprint / 7.2 crouch, gravity 22).

const GRAVITY := 22.0
const JUMP := 8.2

var cam: Camera3D
var hp := 100.0
var max_hp := 100.0
var yaw := 0.0
var pitch := 0.0
var sensitivity := 0.00225
var crouch := false
var eye := 1.65
var knockback := 0.0
var jet_charges := 2
var jet_cooldown := 0.0
var jet_boost := 0.0
var invuln := 0.0
var _last_space := -10.0
var _jet_pending := false
var enabled := false

signal jetpack_fired


func _ready() -> void:
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.48
	cap.height = 1.7
	shape.shape = cap
	shape.position.y = 0.85
	add_child(shape)
	cam = Camera3D.new()
	cam.position.y = eye
	cam.fov = 84.0
	cam.near = 0.06
	cam.far = 400.0
	add_child(cam)
	floor_snap_length = 0.3


func look(rel: Vector2) -> void:
	yaw -= rel.x * sensitivity
	pitch = clampf(pitch - rel.y * sensitivity * 0.844, -1.42, 1.42)


func space_pressed() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now - _last_space <= 0.32:
		_jet_pending = true
	_last_space = now


func toggle_crouch() -> void:
	crouch = not crouch


func _physics_process(dt: float) -> void:
	rotation.y = yaw
	cam.rotation.x = pitch
	eye = lerpf(eye, 1.04 if crouch else 1.65, 1.0 - exp(-18.0 * dt))
	cam.position.y = eye
	if invuln > 0.0:
		invuln -= dt
	if jet_cooldown > 0.0:
		jet_cooldown = maxf(0.0, jet_cooldown - dt)
		if jet_cooldown == 0.0:
			jet_charges = 2
	jet_boost = maxf(0.0, jet_boost - dt)
	knockback = maxf(0.0, knockback - dt)
	if not enabled or hp <= 0.0:
		velocity.x = 0.0
		velocity.z = 0.0
		velocity.y -= GRAVITY * dt
		move_and_slide()
		return

	var input := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_W): input.y += 1.0
	if Input.is_physical_key_pressed(KEY_S): input.y -= 1.0
	if Input.is_physical_key_pressed(KEY_D): input.x += 1.0
	if Input.is_physical_key_pressed(KEY_A): input.x -= 1.0
	input = input.limit_length(1.0)
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	var wish := right * input.x + fwd * input.y
	var sprint := not crouch and Input.is_physical_key_pressed(KEY_SHIFT)
	var max_speed := (7.2 if crouch else (19.0 if sprint else 13.5))
	var launched := knockback > 0.0 or jet_boost > 0.0
	var accel := (1.15 if launched else (7.0 if crouch else 9.0)) if wish.length_squared() > 0.0 else (0.6 if launched else 9.0)

	var h := Vector3(velocity.x, 0.0, velocity.z)
	h = h.lerp(wish * max_speed, 1.0 - exp(-accel * dt))
	velocity.x = h.x
	velocity.z = h.z

	if is_on_floor():
		if Input.is_physical_key_pressed(KEY_SPACE):
			velocity.y = JUMP
		_jet_pending = false
	elif _jet_pending:
		_jet_pending = false
		_activate_jetpack(fwd)
	velocity.y -= GRAVITY * dt
	move_and_slide()


func _activate_jetpack(fwd: Vector3) -> void:
	if jet_charges <= 0:
		return
	jet_charges -= 1
	if jet_charges == 0:
		jet_cooldown = 3.0
	velocity.x += fwd.x * 46.0
	velocity.z += fwd.z * 46.0
	velocity.y = maxf(velocity.y + 7.0, 16.0)
	jet_boost = 1.45
	jetpack_fired.emit()


func launch(v: Vector3) -> void:
	velocity = v
	knockback = 1.05
