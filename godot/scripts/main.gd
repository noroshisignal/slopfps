extends Node3D
## SLOPSHOOTER Godot prototype: NEON ARENA bot match.
## Builds the map, HUD, weapons and effects from code so the project stays text-only.

const BotScript := preload("res://scripts/bot.gd")
const PlayerScript := preload("res://scripts/player.gd")

const WEAPONS := [
	{"name": "VULCAN HYPER-MG", "rpm": 960.0, "damage": 34.0, "head": 68.0, "spread": 0.008, "pellets": 1, "mag": 160, "reserve": 640, "reload": 1.45, "range": 75.0, "auto": true, "color": Color("6af7ff")},
	{"name": "NOVA SCATTER-12", "rpm": 92.0, "damage": 12.0, "head": 18.0, "spread": 0.075, "pellets": 9, "mag": 12, "reserve": 96, "reload": 1.85, "range": 34.0, "auto": true, "color": Color("ffbd62")},
	{"name": "PULSE RIFLE", "rpm": 480.0, "damage": 48.0, "head": 96.0, "spread": 0.0035, "pellets": 1, "mag": 36, "reserve": 216, "reload": 1.25, "range": 90.0, "auto": true, "color": Color("91a8ff")},
	{"name": "LYNX PRECISION", "rpm": 54.0, "damage": 82.0, "head": 165.0, "spread": 0.00035, "pellets": 1, "mag": 5, "reserve": 40, "reload": 2.15, "range": 150.0, "auto": false, "color": Color("ffd777")},
]
const HALF := 48.0

var player: CharacterBody3D
var bots: Array = []
var running := false
var match_time := 240.0
var weapon := 0
var ammo := [160, 12, 36, 5]
var reserve := [640, 96, 216, 40]
var fire_timer := 0.0
var reload_timer := 0.0
var semi_fired := false
var mouse_down := false
var kills := 0
var streak := 0
var shield := 0.0
var shield_cd := 0.0
var shock_cd := 0.0
var toast_timer := 0.0
var respawn_timer := 0.0

var hud: CanvasLayer
var lbl := {}
var menu: Control
var hitmarker: Label
var damage_flash: ColorRect
var weapon_node: Node3D
var autotest := false


func _ready() -> void:
	randomize()
	_build_environment()
	_build_map()
	player = PlayerScript.new()
	add_child(player)
	player.jetpack_fired.connect(func(): _toast("JETPACK // BOOST %d/2" % (2 - player.jet_charges)); _burst(player.global_position + Vector3(0, 0.3, 0), Color("67efff"), 30, 10.0))
	_build_viewmodel()
	for i in 6:
		var a := i * PI / 3.0
		var elite := i == 5
		var b := BotScript.new()
		b.main = self
		b.target = player
		var col := Color("ff9a32") if elite else (Color("ff387f") if i % 2 else Color("a847ff"))
		var acc := Color("ffe36d") if elite else (Color("ffc35a") if i % 2 else Color("6dfff4"))
		b.setup(col, acc, elite)
		add_child(b)
		b.global_position = Vector3(sin(a) * 30.0, 0.5, cos(a) * 30.0)
		bots.append(b)
	_build_hud()
	_show_menu(true)
	# `godot --headless -- --autotest`: play a short match and print the result.
	if "--autotest" in OS.get_cmdline_user_args():
		autotest = true
		_start_match.call_deferred()
		get_tree().create_timer(12.0).timeout.connect(func():
			print("AUTOTEST kills=%d hp=%d ammo=%d/%d time=%.1f" % [kills, player.hp, ammo[weapon], reserve[weapon], match_time])
			get_tree().quit())


# ------------------------------------------------------------------ world

func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("070b18")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("5a78b8")
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.1
	env.fog_enabled = true
	env.fog_light_color = Color("080d1d")
	env.fog_density = 0.011
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_bloom = 0.15
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color("d5f3ff")
	sun.light_energy = 0.9
	sun.rotation = Vector3(-0.95, 0.6, 0)
	add_child(sun)
	for l in [[Vector3(-23, 8, -20), Color("00dfff")], [Vector3(22, 7, 20), Color("ff168c")]]:
		var o := OmniLight3D.new()
		o.position = l[0]
		o.light_color = l[1]
		o.light_energy = 3.0
		o.omni_range = 42.0
		add_child(o)


func _mat(color: Color, emit := Color.BLACK, energy := 1.6) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.55
	m.metallic = 0.25
	if emit != Color.BLACK:
		m.emission_enabled = true
		m.emission = emit
		m.emission_energy_multiplier = energy
	return m


func _box(pos: Vector3, size: Vector3, mat: Material, solid := true) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	if solid:
		var body := StaticBody3D.new()
		body.position = pos
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		cs.shape = bs
		body.add_child(cs)
		body.add_child(mi)
		add_child(body)
	else:
		mi.position = pos
		add_child(mi)


func _build_map() -> void:
	# Floor with an emissive grid shader.
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(HALF * 2.0, HALF * 2.0)
	floor_mi.mesh = pm
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 g = abs(fract(wp.xz / 4.0 - 0.5) - 0.5) / fwidth(wp.xz / 4.0);
	float line = 1.0 - min(min(g.x, g.y), 1.0);
	ALBEDO = vec3(0.025, 0.04, 0.09);
	ROUGHNESS = 0.35;
	METALLIC = 0.4;
	EMISSION = vec3(0.1, 0.75, 1.0) * line * 0.55;
}
"""
	var smat := ShaderMaterial.new()
	smat.shader = sh
	floor_mi.material_override = smat
	add_child(floor_mi)
	var floor_body := StaticBody3D.new()
	var fcs := CollisionShape3D.new()
	var fbs := BoxShape3D.new()
	fbs.size = Vector3(HALF * 2.0, 1.0, HALF * 2.0)
	fcs.shape = fbs
	fcs.position.y = -0.5
	floor_body.add_child(fcs)
	add_child(floor_body)

	var wall := _mat(Color("0d1530"), Color("1a6cff"), 0.25)
	var trim_c := _mat(Color("00e5ff"), Color("00e5ff"), 2.4)
	var trim_m := _mat(Color("ff2d95"), Color("ff2d95"), 2.4)
	for s in [-1.0, 1.0]:
		_box(Vector3(0, 6, s * (HALF + 0.5)), Vector3(HALF * 2.0 + 2.0, 12, 1), wall)
		_box(Vector3(s * (HALF + 0.5), 6, 0), Vector3(1, 12, HALF * 2.0 + 2.0), wall)
		_box(Vector3(0, 1.2, s * HALF), Vector3(HALF * 2.0, 0.12, 0.12), trim_c if s < 0 else trim_m, false)
		_box(Vector3(s * HALF, 1.2, 0), Vector3(0.12, 0.12, HALF * 2.0), trim_m if s < 0 else trim_c, false)
	# Center pillars and cover.
	var cover := _mat(Color("16224a"), Color("2a4dff"), 0.3)
	for p in [Vector3(-20, 0, 0), Vector3(20, 0, 0), Vector3(0, 0, -20), Vector3(0, 0, 20)]:
		_box(p + Vector3(0, 4, 0), Vector3(3, 8, 3), cover)
		_box(p + Vector3(0, 8.05, 0), Vector3(3.2, 0.1, 3.2), trim_c, false)
	for c in [[Vector3(-10, 0, -10), Vector3(6, 1.6, 1.2)], [Vector3(10, 0, 10), Vector3(6, 1.6, 1.2)],
			[Vector3(-10, 0, 10), Vector3(1.2, 1.6, 6)], [Vector3(10, 0, -10), Vector3(1.2, 1.6, 6)],
			[Vector3(-32, 0, -30), Vector3(8, 2.4, 2)], [Vector3(32, 0, 30), Vector3(8, 2.4, 2)],
			[Vector3(30, 0, -32), Vector3(2, 2.4, 8)], [Vector3(-30, 0, 32), Vector3(2, 2.4, 8)]]:
		_box(c[0] + Vector3(0, c[1].y / 2.0, 0), c[1], cover)
		_box(c[0] + Vector3(0, c[1].y + 0.03, 0), Vector3(c[1].x, 0.06, c[1].z), trim_m, false)
	# Raised platform in the middle.
	_box(Vector3(0, 1.5, 0), Vector3(10, 3, 10), cover)
	_box(Vector3(0, 3.04, 0), Vector3(10.2, 0.08, 10.2), trim_c, false)
	# Jump pads.
	for jp in [Vector3(0, 0, -36), Vector3(0, 0, 36), Vector3(-36, 0, 0), Vector3(36, 0, 0)]:
		var pad := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 2.2
		cyl.bottom_radius = 2.4
		cyl.height = 0.18
		pad.mesh = cyl
		pad.material_override = _mat(Color("74ff9b"), Color("74ff9b"), 2.0)
		pad.position = jp + Vector3(0, 0.09, 0)
		add_child(pad)
		var area := Area3D.new()
		area.position = jp + Vector3(0, 0.8, 0)
		var acs := CollisionShape3D.new()
		var cs := CylinderShape3D.new()
		cs.radius = 2.4
		cs.height = 1.6
		acs.shape = cs
		area.add_child(acs)
		add_child(area)
		area.body_entered.connect(func(b):
			if b == player:
				var out: Vector3 = -jp.normalized() * 6.5
				player.launch(Vector3(player.velocity.x + out.x, 15.2, player.velocity.z + out.z))
				_burst(jp + Vector3(0, 0.9, 0), Color("74ff9b"), 32, 9.0)
				_toast("JUMP PAD // LAUNCH"))


func _build_viewmodel() -> void:
	weapon_node = Node3D.new()
	weapon_node.position = Vector3(0.34, -0.31, -0.66)
	weapon_node.rotation = Vector3(-0.04, -0.08, 0)
	player.cam.add_child(weapon_node)
	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.16, 0.18, 0.9)
	body.mesh = bm
	body.material_override = _mat(Color("1b2a4a"))
	weapon_node.add_child(body)
	var stripe := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(0.17, 0.04, 0.6)
	stripe.mesh = sm
	stripe.name = "Stripe"
	stripe.material_override = _mat(Color("59f5ff"), Color("59f5ff"), 2.5)
	stripe.position = Vector3(0, 0.06, -0.05)
	weapon_node.add_child(stripe)


# ------------------------------------------------------------------ HUD

func _label(parent: Control, text: String, size: int, pos: Vector2, anchor := Vector2.ZERO, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	l.add_theme_constant_override("outline_size", 4)
	l.anchor_left = anchor.x
	l.anchor_right = anchor.x
	l.anchor_top = anchor.y
	l.anchor_bottom = anchor.y
	l.position = pos
	parent.add_child(l)
	return l


func _build_hud() -> void:
	hud = CanvasLayer.new()
	add_child(hud)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(root)
	damage_flash = ColorRect.new()
	damage_flash.color = Color(1, 0.1, 0.3, 0)
	damage_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	damage_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(damage_flash)
	var cyan := Color("39dfff")
	lbl.hp = _label(root, "100", 40, Vector2(24, 16), Vector2.ZERO, cyan)
	lbl.timer = _label(root, "04:00", 30, Vector2(-45, 14), Vector2(0.5, 0))
	lbl.kills = _label(root, "ELIMINATIONS 00", 20, Vector2(-230, 20), Vector2(1, 0), cyan)
	lbl.ammo = _label(root, "160 / 640", 40, Vector2(-260, -80), Vector2(1, 1))
	lbl.weapon = _label(root, "VULCAN HYPER-MG", 16, Vector2(-260, -100), Vector2(1, 1), cyan)
	lbl.abilities = _label(root, "", 15, Vector2(24, -40), Vector2(0, 1), Color("b7c7ff"))
	lbl.toast = _label(root, "", 20, Vector2(-160, 70), Vector2(0.5, 0), Color("ffd777"))
	lbl.crosshair = _label(root, "+", 28, Vector2(-8, -20), Vector2(0.5, 0.5), Color(1, 1, 1, 0.85))
	hitmarker = _label(root, "×", 34, Vector2(-10, -24), Vector2(0.5, 0.5), Color(1, 0.35, 0.5, 0))
	menu = ColorRect.new()
	(menu as ColorRect).color = Color(0.02, 0.03, 0.08, 0.82)
	menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(menu)
	_label(menu, "SLOP", 72, Vector2(-120, -170), Vector2(0.5, 0.5), Color.WHITE)
	_label(menu, "SHOOTER", 72, Vector2(-160, -95), Vector2(0.5, 0.5), Color("ff4c9a"))
	_label(menu, "GODOT PROTOTYPE // BOT ARENA", 18, Vector2(-150, -10), Vector2(0.5, 0.5), cyan)
	var btn := Button.new()
	btn.text = "  DEPLOY  "
	btn.add_theme_font_size_override("font_size", 26)
	btn.anchor_left = 0.5
	btn.anchor_right = 0.5
	btn.anchor_top = 0.5
	btn.anchor_bottom = 0.5
	btn.position = Vector2(-80, 30)
	btn.pressed.connect(_start_match)
	menu.add_child(btn)
	_label(menu, "WASD MOVE / SHIFT DASH / SPACE x2 JETPACK / 1-4 WEAPON / R RELOAD / Q SHIELD / F SHOCK / C CROUCH", 15, Vector2(-400, 100), Vector2(0.5, 0.5), Color("b7c7ff"))


func _show_menu(on: bool) -> void:
	menu.visible = on
	if on:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _toast(t: String) -> void:
	lbl.toast.text = t
	toast_timer = 1.7


# ------------------------------------------------------------------ flow

func _start_match() -> void:
	running = true
	match_time = 240.0
	kills = 0
	streak = 0
	weapon = 0
	for i in 4:
		ammo[i] = WEAPONS[i].mag
		reserve[i] = WEAPONS[i].reserve
	_respawn_player()
	player.enabled = true
	_show_menu(false)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_toast("ELIMINATE ALL HOSTILES")


func _respawn_player() -> void:
	player.global_position = Vector3(-10, 0.5, -44)
	player.velocity = Vector3.ZERO
	player.yaw = -2.92
	player.pitch = 0.0
	player.hp = player.max_hp
	player.invuln = 2.0


func _unhandled_input(e: InputEvent) -> void:
	if not running:
		return
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		player.look(e.relative)
	elif e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
				return
			mouse_down = e.pressed
			if not e.pressed:
				semi_fired = false
		elif e.button_index == MOUSE_BUTTON_RIGHT and e.pressed:
			_shockwave()
	elif e is InputEventKey and e.pressed and not e.echo:
		match e.physical_keycode:
			KEY_SPACE: player.space_pressed()
			KEY_R: _start_reload()
			KEY_1: _switch(0)
			KEY_2: _switch(1)
			KEY_3: _switch(2)
			KEY_4: _switch(3)
			KEY_Q: _shield()
			KEY_F: _shockwave()
			KEY_C: player.toggle_crouch()
			KEY_ESCAPE: Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _physics_process(dt: float) -> void:
	toast_timer -= dt
	if toast_timer <= 0.0:
		lbl.toast.text = ""
	hitmarker.modulate.a = maxf(0.0, hitmarker.modulate.a - dt * 5.0)
	damage_flash.color.a = maxf(0.0, damage_flash.color.a - dt * 4.0)
	if not running:
		return
	match_time -= dt
	if match_time <= 0.0:
		running = false
		player.enabled = false
		_show_menu(true)
		_toast("MATCH COMPLETE // %d ELIMINATIONS" % kills)
		return
	fire_timer = maxf(0.0, fire_timer - dt)
	shield = maxf(0.0, shield - dt)
	shield_cd = maxf(0.0, shield_cd - dt)
	shock_cd = maxf(0.0, shock_cd - dt)
	if reload_timer > 0.0:
		reload_timer -= dt
		if reload_timer <= 0.0:
			var n := mini(WEAPONS[weapon].mag - ammo[weapon], reserve[weapon])
			ammo[weapon] += n
			reserve[weapon] -= n
	if autotest:
		_autotest_aim()
	if player.hp <= 0.0:
		respawn_timer -= dt
		if respawn_timer <= 0.0:
			_respawn_player()
			_toast("REDEPLOYED")
	elif mouse_down:
		_fire()
	_update_hud()
	# Weapon recoil recovery.
	weapon_node.position.z = lerpf(weapon_node.position.z, -0.66, 1.0 - exp(-22.0 * dt))


func _autotest_aim() -> void:
	var best = null
	var best_d := INF
	var eye: Vector3 = player.cam.global_position
	for b in bots:
		var d: float = eye.distance_to(b.global_position)
		if b.alive and d < best_d:
			best_d = d
			best = b
	mouse_down = best != null
	if best:
		var to: Vector3 = best.global_position + Vector3(0, 1.1, 0) - eye
		player.yaw = atan2(-to.x, -to.z)
		player.pitch = atan2(to.y, Vector2(to.x, to.z).length())
		player.rotation.y = player.yaw
		player.cam.rotation.x = player.pitch


func _update_hud() -> void:
	lbl.hp.text = "%d / %d" % [ceili(player.hp), player.max_hp]
	var s := ceili(maxf(match_time, 0.0))
	lbl.timer.text = "%02d:%02d" % [s / 60, s % 60]
	lbl.kills.text = "ELIMINATIONS %02d" % kills
	lbl.ammo.text = "%d / %d" % [ammo[weapon], reserve[weapon]]
	lbl.weapon.text = WEAPONS[weapon].name + ("  // RELOADING" if reload_timer > 0.0 else "")
	var jet: String = ("%.1fs" % player.jet_cooldown) if player.jet_cooldown > 0.0 else ("%d/2" % player.jet_charges)
	lbl.abilities.text = "Q SHIELD %s    F SHOCK %s    JETPACK %s    STREAK %d" % [
		("%.1fs" % shield_cd) if shield_cd > 0.0 else "READY",
		("%.1fs" % shock_cd) if shock_cd > 0.0 else "READY", jet, streak]


# ------------------------------------------------------------------ combat

func _switch(i: int) -> void:
	if i == weapon or reload_timer > 0.0:
		return
	weapon = i
	fire_timer = 0.0
	semi_fired = false
	var stripe: MeshInstance3D = weapon_node.get_node("Stripe")
	var c: Color = WEAPONS[i].color
	(stripe.material_override as StandardMaterial3D).albedo_color = c
	(stripe.material_override as StandardMaterial3D).emission = c
	_toast("%s EQUIPPED" % WEAPONS[i].name)


func _start_reload() -> void:
	var w: Dictionary = WEAPONS[weapon]
	if reload_timer > 0.0 or ammo[weapon] == w.mag or reserve[weapon] <= 0:
		return
	reload_timer = w.reload
	_toast("RELOADING")


func _fire() -> void:
	var w: Dictionary = WEAPONS[weapon]
	if fire_timer > 0.0 or reload_timer > 0.0 or ammo[weapon] <= 0:
		if ammo[weapon] <= 0:
			_start_reload()
		return
	if not w.auto and semi_fired:
		return
	semi_fired = true
	ammo[weapon] -= 1
	fire_timer = 60.0 / w.rpm
	var cam: Camera3D = player.cam
	var origin := cam.global_position
	var base := -cam.global_transform.basis.z
	var space := get_world_3d().direct_space_state
	var muzzle := weapon_node.global_transform * Vector3(0, 0.02, -0.5)
	var total := 0.0
	var head_hit := false
	for p in w.pellets:
		var spread: float = w.spread + minf(Vector2(player.velocity.x, player.velocity.z).length() * 0.0009, 0.022)
		var dir := (base + Vector3(randf_range(-spread, spread), randf_range(-spread, spread), randf_range(-spread, spread))).normalized()
		var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * w.range)
		q.exclude = [player.get_rid()]
		var hit := space.intersect_ray(q)
		var end: Vector3 = hit.position if hit else origin + dir * w.range
		_tracer(muzzle, end, w.color)
		if hit and hit.collider in bots:
			var b = hit.collider
			var head: bool = hit.position.y - b.global_position.y > 1.55 * b.scale.y
			var dmg: float = b.hp if weapon == 3 else (w.head if head else w.damage)
			total += dmg
			head_hit = head_hit or head
			_burst(hit.position, Color("ffe17a") if head else w.color, 14, 6.0)
			if b.damage(dmg):
				_on_kill(b)
		elif hit:
			_burst(hit.position, w.color, 4, 3.0)
	if total > 0.0:
		hitmarker.modulate.a = 1.0
		if head_hit:
			_toast("HEADSHOT // CRITICAL HIT")
	weapon_node.position.z = -0.66 + 0.08
	if ammo[weapon] == 0:
		_start_reload()


func _on_kill(b) -> void:
	kills += 1
	streak += 1
	_burst(b.global_position + Vector3(0, 1, 0), Color("ffb64d") if b.elite else Color("ff4c9a"), 48, 13.0)
	_toast(("ELITE ELIMINATED" if b.elite else "TARGET ELIMINATED") + ("  // x%d" % streak if streak > 1 else ""))


func bot_shot(b) -> void:
	var from: Vector3 = b.global_position + Vector3(0, 1.4, 0)
	var to: Vector3 = player.global_position + Vector3(0, 1.2, 0)
	_tracer(from, to, Color("ff5aab"))
	if player.invuln > 0.0 or player.hp <= 0.0:
		return
	var dmg := randf_range(5.0, 9.0) * (0.42 if shield > 0.0 else 1.0)
	player.hp = maxf(0.0, player.hp - dmg)
	damage_flash.color.a = 0.35
	if player.hp <= 0.0:
		streak = 0
		respawn_timer = 1.8
		_toast("ELIMINATED")


func _shield() -> void:
	if shield_cd > 0.0 or player.hp <= 0.0:
		return
	shield_cd = 12.0
	shield = 3.2
	_burst(player.global_position + Vector3(0, 1, 0), Color("53dfff"), 26, 5.0)
	_toast("AEGIS SHIELD // ACTIVE")


func _shockwave() -> void:
	if shock_cd > 0.0 or player.hp <= 0.0:
		return
	shock_cd = 3.0
	var o := player.global_position
	_burst(o + Vector3(0, 0.5, 0), Color("5cf4ff"), 76, 19.0)
	_ring(o, Color("5cf4ff"))
	for b in bots:
		if not b.alive:
			continue
		var d: Vector3 = b.global_position - o
		d.y = 0.0
		var dist := d.length()
		if dist >= 18.0:
			continue
		var fall := 1.0 - dist / 18.0
		var force := 19.0 + 11.0 * fall
		var n := d / maxf(dist, 0.001)
		b.velocity = Vector3(n.x * force, 15.0 + 7.0 * fall, n.z * force)
		b.knockback = 1.05
		if b.damage(72.0):
			_on_kill(b)
	_toast("SHOCKWAVE // LAUNCH")


# ------------------------------------------------------------------ effects

func _unshaded(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	return m


func _tracer(a: Vector3, b: Vector3, c: Color) -> void:
	var len := a.distance_to(b)
	if len < 0.01:
		return
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.025, 0.025, len)
	mi.mesh = bm
	var m := _unshaded(c * 1.6)
	mi.material_override = m
	add_child(mi)
	mi.global_position = (a + b) * 0.5
	mi.look_at_from_position(mi.global_position, b, Vector3.UP if absf((b - a).normalized().y) < 0.99 else Vector3.RIGHT)
	var tw := create_tween()
	tw.tween_property(m, "albedo_color:a", 0.0, 0.07)
	tw.tween_callback(mi.queue_free)


func _burst(pos: Vector3, c: Color, count: int, power: float) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = count
	p.lifetime = 0.55
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = power * 0.25
	p.initial_velocity_max = power
	p.gravity = Vector3(0, -7.5, 0)
	p.damping_min = 2.0
	p.damping_max = 4.0
	var mesh := BoxMesh.new()
	mesh.size = Vector3.ONE * 0.08
	mesh.material = _unshaded(c * 1.8)
	p.mesh = mesh
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.6
	add_child(p)
	p.global_position = pos
	p.emitting = true
	get_tree().create_timer(1.0).timeout.connect(p.queue_free)


func _ring(pos: Vector3, c: Color) -> void:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.92
	tm.outer_radius = 1.0
	mi.mesh = tm
	var m := _unshaded(c * 1.5)
	mi.material_override = m
	add_child(mi)
	mi.global_position = pos + Vector3(0, 0.2, 0)
	var tw := create_tween().set_parallel()
	tw.tween_property(mi, "scale", Vector3(26, 1, 26), 0.72)
	tw.tween_property(m, "albedo_color:a", 0.0, 0.72)
	tw.chain().tween_callback(mi.queue_free)
