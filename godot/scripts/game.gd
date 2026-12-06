extends Node3D
## SLOPSHOOTER — game core. A line-by-line port of v31's simulation: fixed 120 Hz steps,
## Krunker-style movement with bhop/jetpack/air brake, hitscan weapons with authored
## recoil patterns, bots, pickups, abilities and the host-authoritative PeerJS protocol.

var profile: Dictionary
var selected_map := "arena"
var active_map := "arena"
var built_map := ""
var sfx: Sfx
var net: Net
var ui: UI
var world: World
var fx: Fx
var cam: Camera3D
var env: Environment
var key_light: DirectionalLight3D
var autotest := false
# Performance probe: open the web build with ?perf to log frame, draw and per-system timings.
var _perf_on := false
var _perf_t := 0.0
var _perf_us := {}
var _dbg_query := ""  # e.g. ?perf&nolights&nomsaa&nooutline&nofog&nobots&nomap
var _autotest_t := 0.0

# viewmodel
var weapon_g: Node3D
var wp := {}
var local_fx := {}

# match state
var running := false
var mode := "solo"
var is_host := false
var match_paused := false
var game_over := false
var match_time := 240.0
var _clock_start := 0.0

# player
var p_pos := Vector3.ZERO
var p_vel := Vector3.ZERO
var p_yaw := 0.0
var p_pitch := 0.0
var p_hp := 100.0
var p_grounded := true
var p_invuln := 0.0
var p_pad_cooldown := 0.0
var p_knockback := 0.0
var p_crouch := false
var p_eye := 1.65

# input
var keys := {}
var mouse_down := false
var pointer_locked := false
var _was_locked := false
var pad_move := Vector2.ZERO
var pad_look := Vector2.ZERO
var pad_fire := false
var pad_prev: Array = []
var touch_move := Vector2.ZERO
var touch_jump := false
var _look_index := -1
var _look_last := Vector2.ZERO
var last_sprint := false

# weapons
var weapon_index := 0
var weapon_ammo: Array = []
var weapon_reserve: Array = []
var ammo := 160
var reserve := 640
var reload_duration := 1.45
var reload_timer := 0.0
var fire_timer := 0.0
var semi_fired := false
var sniper_aiming := false
var weapon_fire_state: Array = []
var recoil := 0.0
var recoil_yaw := 0.0
var weapon_kick := 0.0
var knife_mode := false
var knife_action_timer := 0.0
var knife_action_direction := 1.0

# stats / abilities
var kills := 0
var streak := 0
var total_damage := 0.0
var shield_cooldown := 0.0
var shock_cooldown := 0.0
var air_brake_cooldown := 0.0
var air_brake_active := false
var air_brake_elapsed := 0.0
var air_brake_velocity := Vector3.ZERO
var air_brake_position := Vector3.ZERO
var overdrive_timer := 0.0
var speed_boost_timer := 0.0
var shield_visual := 0.0
var last_space_tap := 0.0
var jetpack_pending := false
var jetpack_boost_timer := 0.0
var jetpack_fx_timer := 0.0
var jetpack_trail_timer := 0.0
var jetpack_charges := 2
var jetpack_cooldown := 0.0
var bhop_streak := 0
var bhop_multiplier := 1.0
var bhop_last_landing := 0.0
var bhop_last_jump_press := 0.0
var bhop_consumed_landing := 0.0
var footstep_clock := 0.0
var ui_timer := 0.0
var damage_flash := 0.0
var _damage_flash_hold := 0.0
var low_health := false
var _death_timer := -1.0
var melee_seq := 0
var wall_kick_pending := false
var wall_kicks_remaining := 0
var wall_kick_cooldown := 0.0
var wall_kick_fx_timer := 0.0
var emote_timer := 0.0
var local_emote_avatar: Actor = null
const EMOTE_DURATION := 4.8
const AIR_CONTROL_K := 200.0  # CPMA-style forward-only air control (velocity follows the view)
var killcam: Dictionary = {}  # {target_id, remaining, last_position, last_look}
const KNIFE_RANGE := 2.75
const KNIFE_DAMAGE := 42.0
const WALL_KICK_LIMIT := 2
# Source-style movement (metres / second).
const GROUND_ACCEL := 10.0
const GROUND_FRICTION := 5.8
const STOP_SPEED := 3.0
const AIR_ACCEL := 12.0
const AIR_WISH_CAP := 1.25  # sv_air wishspeed cap: strafing gains speed, straight-line air control stays weak
const MAX_HORIZONTAL_SPEED := 38.0
const DOUBLE_JUMP_VELOCITY := 12.5
const AIR_BOOST_SPEED := 15.0
const BOOST_COOLDOWN := 2.0
var boost_cooldown := 0.0
var boost_glide := 0.0  # seconds of frictionless travel after a boost
const BOOST_GLIDE := 0.6
var last_headshot_fx := 0.0
var bots: Array[Dictionary] = []
var next_bot_id := 1

# online
var my_id := "host"
var room_code := ""
var guest_peer := ""
var roster := {}
var remote_players := {}
var host_connections := {}
var player_histories := {}  # id -> Array of {at,x,y,z,yaw,crouch} for host-side lag compensation
var host_hit_proxy: Actor = null  # hidden copy of the host's own rig used for guest hit tests
var last_hud_packet_at := 0.0
var last_host_hud_at := 0.0
var pending_peers := {}
var seen_shots := {}
var seen_remote_fx := {}
var world_seq := 0
var last_world_seq := 0
var seq := 0
var shot_seq := 0
var net_timer := 0.0
var ping_sent := 0.0
var last_hud_kills := 0


func clock_now() -> float:
	return Time.get_ticks_usec() / 1000.0


func elapsed() -> float:
	return (clock_now() - _clock_start) / 1000.0


# ================================================================ setup

func _ready() -> void:
	if OS.has_feature("web"):
		_perf_on = bool(JavaScriptBridge.eval("location.search.indexOf('perf')>=0", true))
		_dbg_query = str(JavaScriptBridge.eval("location.search", true))
	autotest = OS.get_cmdline_user_args().has("--autotest")
	profile = ProfileStore.load_profile()
	selected_map = profile.selectedMap
	sfx = Sfx.new()
	add_child(sfx)
	sfx.set_master_volume(profile.volume)
	net = Net.new()
	add_child(net)
	net.event.connect(_on_net_event)
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Defs.hexc(0x070b18)
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.18
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Defs.hexc(0x8ebdff).lerp(Defs.hexc(0x12172c), 0.35)
	env.ambient_light_energy = 1.05
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Defs.hexc(0x080d1d)
	env.fog_sky_affect = 0.0
	we.environment = env
	add_child(we)
	key_light = DirectionalLight3D.new()
	key_light.light_color = Defs.hexc(0xd5f3ff)
	key_light.light_energy = 1.45
	add_child(key_light)
	key_light.look_at_from_position(Vector3(-16, 28, 12), Vector3.ZERO)
	var rim := DirectionalLight3D.new()
	rim.light_color = Defs.hexc(0x76dfff)
	rim.light_energy = 0.45
	add_child(rim)
	rim.look_at_from_position(Vector3(8, 12, -30), Vector3.ZERO)
	for spec in [[0x00dfff, 5.5, 42.0, Vector3(-23, 8, -20)], [0xff168c, 5.2, 44.0, Vector3(22, 7, 20)]]:
		var l := OmniLight3D.new()
		l.light_color = Defs.hexc(spec[0])
		l.light_energy = spec[1]
		l.omni_range = spec[2]
		l.omni_attenuation = 2.0
		l.position = spec[3]
		add_child(l)
	world = World.new()
	world.env = env
	world.quality = profile.quality
	add_child(world)
	fx = Fx.new()
	add_child(fx)
	cam = Camera3D.new()
	cam.fov = 84
	cam.near = 0.06
	cam.far = 180
	add_child(cam)
	cam.current = true
	_build_weapon()
	ui = UI.new()
	add_child(ui)
	ui.build(self)
	world.build(selected_map)
	built_map = selected_map
	cam.position = Vector3(0, 1.65, 0)
	apply_graphics_settings()
	warm_shaders()
	if autotest:
		print("[autotest] starting solo match")
		on_solo()
	elif _perf_on and _dbg_query.contains("go"):
		on_solo()  # ?perf&go: jump straight into a bot match for measuring


## The Compatibility renderer compiles each material variant the first time it is drawn,
## which stalls the frame (muzzle flashes, explosions, pickups...). Draw one tiny copy of
## every distinct variant in front of the camera for a few frames so the stalls happen
## behind the menu / at match start instead of mid-fight.
func warm_shaders() -> void:
	var seen := {}
	var mats: Array[Material] = []
	var stack: Array[Node] = [self]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		var list: Array[Material] = []
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.mesh:
				for i in mi.mesh.get_surface_count():
					var m := mi.get_active_material(i)
					if m:
						list.append(m)
			elif mi.material_override:
				list.append(mi.material_override)
		elif n is GeometryInstance3D and (n as GeometryInstance3D).material_override:
			list.append((n as GeometryInstance3D).material_override)
		for m in list:
			var key := _material_key(m)
			if not seen.has(key):
				seen[key] = true
				mats.append(m)
	var holder := Node3D.new()
	cam.add_child(holder)
	var quad := QuadMesh.new()
	quad.size = Vector2(0.02, 0.02)
	for i in mats.size():
		var w := MeshInstance3D.new()
		w.mesh = quad
		w.material_override = mats[i]
		w.position = Vector3((i % 24 - 12) * 0.025, -0.35 - int(i / 24) * 0.025, -1.0)
		holder.add_child(w)
	for _f in 3:
		await get_tree().process_frame
	holder.queue_free()


## Profiling switches for the web build (only with ?perf): strip features to find the cost.
func _apply_debug_toggles() -> void:
	if not _perf_on:
		return
	var q := _dbg_query
	if q.contains("nomsaa"):
		get_viewport().msaa_3d = Viewport.MSAA_DISABLED
	if q.contains("nofog"):
		env.fog_enabled = false
	if q.contains("half"):
		get_viewport().scaling_3d_scale = 0.5
	if q.contains("notone"):
		env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	if q.contains("noui"):
		ui.visible = false
	var stack: Array[Node] = [self]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if q.contains("nolights") and n is OmniLight3D:
			(n as OmniLight3D).visible = false
		if q.contains("nooutline") and n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.mesh:
				for i in mi.mesh.get_surface_count():
					var m := mi.get_active_material(i)
					if m is BaseMaterial3D and (m as BaseMaterial3D).next_pass:
						(m as BaseMaterial3D).next_pass = null
	if q.contains("nobots"):
		for b in bots:
			(b.group as Node3D).visible = false
	if q.contains("nomap"):
		world.map_root.visible = false
	print("[perf] toggles: ", q)


static func _material_key(m: Material) -> String:
	if m is BaseMaterial3D:
		var b := m as BaseMaterial3D
		return "%d|%d|%d|%d|%d|%s|%s|%s|%s|%d|%s|%s" % [b.transparency, b.shading_mode, b.blend_mode, b.cull_mode, b.depth_draw_mode,
			b.no_depth_test, b.emission_enabled, b.vertex_color_use_as_albedo, b.grow, b.billboard_mode, b.albedo_texture != null, b.fixed_size]
	return str(m.get_instance_id())


func apply_graphics_settings() -> void:
	sfx.set_master_volume(profile.volume)
	var q: String = profile.quality
	var vp := get_viewport()
	var scale: float = {"low": 0.72, "medium": 0.88, "high": 1.0, "ultra": 1.2}.get(q, 0.88)
	# On the web any 3D scale other than 1.0 makes the Compatibility renderer upscale the
	# depth/stencil buffer with a scaled blitFramebuffer, which ANGLE emulates very slowly
	# (~17 ms/frame at 1440p, more than the whole 3D pass). Render 3D at the canvas size
	# instead; the page caps devicePixelRatio at 1.35 like the original (export head_include).
	vp.scaling_3d_scale = 1.0 if OS.has_feature("web") else scale
	vp.msaa_3d = Viewport.MSAA_DISABLED if q == "low" else Viewport.MSAA_2X
	key_light.shadow_enabled = q == "ultra"
	env.tonemap_exposure = 1.05 if q == "low" else (1.28 if q == "ultra" else 1.18)
	world.quality = q
	world.apply_fog()
	Engine.max_fps = int(profile.fpsLimit)


# ================================================================ viewmodel (buildWeapon)

func _build_weapon() -> void:
	var g := Node3D.new()
	g.position = Vector3(0.34, -0.31, -0.66)
	g.rotation = Vector3(-0.04, -0.08, 0)
	cam.add_child(g)
	weapon_g = g
	var dark := Kit.mat(0x172337, 0x071c2b, 0.34, 0.75)
	var steel := Kit.mat(0x4b627a, 0x102236, 0.24, 0.8)
	var glow := Kit.basic(0x59f5ff)
	var pink := Kit.basic(0xff398e)
	var body := Kit.add(g, Kit.box(0.24, 0.19, 0.74), dark, Vector3(0, 0, -0.12))
	var top := Kit.add(g, Kit.box(0.14, 0.08, 0.46), steel, Vector3(0, 0.13, -0.1))
	var barrel := Kit.add(g, Kit.cyl(0.052, 0.052, 0.63, 10), steel, Vector3(0, 0.005, -0.69), Vector3(PI / 2, 0, 0))
	var muzzle := Kit.add(g, Kit.cyl(0.086, 0.07, 0.09, 10), dark, Vector3(0, 0.005, -1.01), Vector3(PI / 2, 0, 0))
	var grip := Kit.add(g, Kit.box(0.12, 0.25, 0.17), dark, Vector3(0, -0.19, 0.04), Vector3(-0.18, 0, 0))
	var side_mat := Kit.basic(0x59f5ff)
	var stripe_mat := Kit.basic(0xff398e)
	var side := Kit.add(g, Kit.box(0.025, 0.055, 0.48), side_mat, Vector3(0.13, 0.03, -0.12))
	var stripe := Kit.add(g, Kit.box(0.025, 0.04, 0.26), stripe_mat, Vector3(-0.13, 0.035, -0.15))
	# Shared NOVA/PULSE iron sight: the front post ends exactly at the rear-ring center.
	var rear := Kit.torus(g, 0.048, 0.009, glow, Vector3(0, 0.22, 0.105), Vector3.ZERO, 18)
	var notch_l := Kit.add(g, Kit.box(0.018, 0.07, 0.025), steel, Vector3(-0.045, 0.22, 0.105))
	var notch_r := Kit.add(g, Kit.box(0.018, 0.07, 0.025), steel, Vector3(0.045, 0.22, 0.105))
	var front := Kit.add(g, Kit.box(0.018, 0.048, 0.025), glow, Vector3(0, 0.196, -0.51))
	var sniper_kit := Node3D.new()
	sniper_kit.visible = false
	g.add_child(sniper_kit)
	Kit.add(sniper_kit, Kit.cyl(0.032, 0.052, 1.04, 12), steel, Vector3(0, 0.005, -1.14), Vector3(PI / 2, 0, 0))
	Kit.add(sniper_kit, Kit.box(0.13, 0.09, 0.34), dark, Vector3(0, 0.205, -0.17))
	Kit.add(sniper_kit, Kit.cyl(0.075, 0.075, 0.43, 14), steel, Vector3(0, 0.285, -0.2), Vector3(PI / 2, 0, 0))
	Kit.add(sniper_kit, Kit.cyl(0.065, 0.065, 0.012, 14), Kit.basic(0x8ceaff), Vector3(0, 0.285, -0.425), Vector3(PI / 2, 0, 0))
	Kit.torus(sniper_kit, 0.078, 0.012, glow, Vector3(0, 0.285, -0.435), Vector3.ZERO, 20)
	# A compact karambit-style knife. Slot 1 is a mobility stance, not an ammo weapon.
	var knife_kit := Node3D.new()
	knife_kit.visible = false
	knife_kit.position = Vector3(0.06, -0.07, -0.40)
	knife_kit.rotation_order = EULER_ORDER_XYZ
	g.add_child(knife_kit)
	Kit.add(knife_kit, Kit.cyl(0.045, 0.052, 0.31, 9), dark, Vector3(0, 0, 0.05), Vector3(PI / 2, 0, 0))
	Kit.add(knife_kit, Kit.box(0.17, 0.045, 0.055), steel, Vector3(0, 0, -0.105))
	Kit.add(knife_kit, Kit.box(0.075, 0.028, 0.39), steel, Vector3(0, 0, -0.315))
	Kit.add(knife_kit, Kit.cone(0.04, 0.14, 4), steel, Vector3(0, 0, -0.565), Vector3(-PI / 2, 0, 0))
	Kit.add(knife_kit, Kit.box(0.012, 0.012, 0.35), glow, Vector3(-0.037, 0.019, -0.33))
	# Layered, forward-pointing muzzle flame. All parts stay below/aside from the crosshair.
	var fxg := Node3D.new()
	fxg.position = Vector3(0, 0.005, -1.08)
	fxg.visible = false
	g.add_child(fxg)
	var parts: Array = []
	var specs := [[Kit.cone(0.075, 0.34, 7), 0x63efff, Vector3(0, 0, -0.12), Vector3(-PI / 2, 0, 0)], [Kit.cone(0.038, 0.25, 6), 0xfff2c4, Vector3(0, 0, -0.20), Vector3(-PI / 2, 0, 0)],
		[Kit.box(0.24, 0.018, 0.025), 0xffb85a, Vector3(0, 0.055, -0.08), Vector3(0, 0, 0.32)], [Kit.box(0.24, 0.018, 0.025), 0xffb85a, Vector3(0, -0.055, -0.08), Vector3(0, 0, -0.32)]]
	for s in specs:
		var m := Kit.basic(s[1], 0.0, true, true, false)
		Kit.add(fxg, s[0], m, s[2], s[3])
		parts.append(m)
	var ring_m := Kit.basic(0x8cfaff, 0.0, true, true, false)
	Kit.torus(fxg, 0.085, 0.012, ring_m, Vector3(0, 0, 0.025), Vector3.ZERO, 18)
	parts.append(ring_m)
	var light := OmniLight3D.new()
	light.light_color = Defs.hexc(0x66efff)
	light.light_energy = 0.0
	light.omni_range = 3.0
	light.position = Vector3(0, 0, -0.15)
	fxg.add_child(light)
	wp = {"sniper_kit": sniper_kit, "side": side_mat, "stripe": stripe_mat, "knife_kit": knife_kit,
		"sights": [rear, notch_l, notch_r, front], "gun_parts": [body, top, barrel, muzzle, grip, side, stripe, rear, notch_l, notch_r, front, sniper_kit], "fx_group": fxg}
	local_fx = {"group": fxg, "parts": parts, "light": light, "life": 0.0, "max": 0.082}


# ================================================================ helpers

static func forward_of(yaw: float) -> Vector3:
	return Vector3(-sin(yaw), 0, -cos(yaw))


static func right_of(yaw: float) -> Vector3:
	return Vector3(cos(yaw), 0, -sin(yaw))


func max_hp_local() -> float:
	return float(Defs.CHARACTER_DEFS.get(profile.character, Defs.CHARACTER_DEFS.vanguard).hp)


func show_toast(text: String) -> void:
	ui.show_toast(text)


func feed(text: String) -> void:
	ui.feed(text, str(profile.name))


func feed_kill(killer: String, victim: String, weapon_id: int) -> void:
	ui.feed_kill(killer, victim, weapon_id, str(profile.name))


func cam_forward() -> Vector3:
	return -cam.global_transform.basis.z


func local_to_world(v: Vector3) -> Vector3:
	return cam.global_transform * v


func flash_damage(opacity: float, hold: float) -> void:
	damage_flash = opacity
	_damage_flash_hold = hold


# ================================================================ bhop

func reset_bhop() -> void:
	bhop_streak = 0
	bhop_multiplier = 1.0
	bhop_last_landing = 0.0
	bhop_last_jump_press = 0.0
	bhop_consumed_landing = 0.0


func register_bhop_success() -> bool:
	if bhop_last_landing == 0.0 or bhop_consumed_landing == bhop_last_landing:
		return false
	bhop_consumed_landing = bhop_last_landing
	bhop_streak = mini(9, bhop_streak + 1)
	bhop_multiplier = minf(Defs.BHOP_MAX_MULTIPLIER, 1.0 + bhop_streak * Defs.BHOP_STEP)
	return true


func mark_bhop_jump_press() -> void:
	if not running or p_hp <= 0.0:
		return
	var now := clock_now()
	bhop_last_jump_press = now
	if p_grounded and bhop_last_landing > 0.0:
		if now - bhop_last_landing <= Defs.BHOP_WINDOW_MS:
			register_bhop_success()
		else:
			bhop_streak = 0
			bhop_multiplier = 1.0


func register_bhop_landing() -> void:
	var now := clock_now()
	bhop_last_landing = now
	if bhop_last_jump_press > 0.0 and now - bhop_last_jump_press <= Defs.BHOP_WINDOW_MS:
		register_bhop_success()
	else:
		bhop_streak = 0
		bhop_multiplier = 1.0


# ================================================================ ballistics

func update_weapon_fire_state() -> void:
	var cfg: Dictionary = Defs.BALLISTICS[weapon_index]
	var st: Dictionary = weapon_fire_state[weapon_index]
	if st.last > 0.0 and clock_now() - st.last > cfg.sprayReset * 1000.0:
		st.shots = 0


func get_weapon_spread(i: int) -> float:
	return float(Defs.WEAPONS[i].spread) * (float(Defs.BALLISTICS[i].aimSpread) if sniper_aiming else 1.0)


func apply_weapon_recoil(i: int) -> void:
	var cfg: Dictionary = Defs.BALLISTICS[i]
	var st: Dictionary = weapon_fire_state[i]
	var pattern: Array = cfg.pattern[int(st.shots) % cfg.pattern.size()]
	recoil = clampf(recoil + float(pattern[1]) * PI / 180.0, 0.0, 0.22)
	recoil_yaw = clampf(recoil_yaw + float(pattern[0]) * PI / 180.0, -0.14, 0.14)
	st.shots = int(st.shots) + 1
	st.last = clock_now()


func reset_weapon_ballistics() -> void:
	weapon_fire_state = []
	for i in Defs.BALLISTICS.size():
		weapon_fire_state.append({"shots": 0, "last": 0.0})
	recoil = 0.0
	recoil_yaw = 0.0


# ================================================================ match flow

func on_solo() -> void:
	close_peer()
	is_host = true
	my_id = "host"
	selected_map = "arena"
	profile.selectedMap = "arena"
	persist_profile()
	start_game("solo")


func start_game(next_mode: String) -> void:
	mode = next_mode
	active_map = selected_map
	game_over = false
	running = true
	match_paused = false
	keys.clear()
	p_crouch = false
	mouse_down = false
	match_time = 240.0
	weapon_index = 0
	knife_mode = false
	knife_action_timer = 0.0
	semi_fired = false
	sniper_aiming = false
	weapon_ammo = []
	weapon_reserve = []
	for w in Defs.WEAPONS:
		weapon_ammo.append(int(w.mag))
		weapon_reserve.append(int(w.reserve))
	ammo = weapon_ammo[0]
	reserve = weapon_reserve[0]
	kills = 0
	streak = 0
	total_damage = 0.0
	reload_timer = 0.0
	fire_timer = 0.0
	reload_duration = Defs.WEAPONS[0].reload
	seq = 0
	shot_seq = 0
	net_timer = 0.0
	last_world_seq = 0
	last_sprint = false
	ping_sent = 0.0
	last_space_tap = 0.0
	reset_bhop()
	wall_kick_pending = false
	wall_kicks_remaining = 0
	wall_kick_cooldown = 0.0
	wall_kick_fx_timer = 0.0
	end_killcam()
	cancel_dance_emote()
	jetpack_pending = false
	jetpack_boost_timer = 0.0
	jetpack_fx_timer = 0.0
	jetpack_trail_timer = 0.0
	jetpack_charges = 1
	jetpack_cooldown = 0.0
	boost_cooldown = 0.0
	boost_glide = 0.0
	ui.jetpack_flash(false)
	shield_cooldown = 0.0
	shock_cooldown = 0.0
	air_brake_cooldown = 0.0
	air_brake_active = false
	air_brake_elapsed = 0.0
	air_brake_velocity = Vector3.ZERO
	air_brake_position = Vector3.ZERO
	overdrive_timer = 0.0
	speed_boost_timer = 0.0
	shield_visual = 0.0
	seen_shots.clear()
	seen_remote_fx.clear()
	last_hud_kills = 0
	world_seq = 0
	last_hud_packet_at = 0.0
	last_host_hud_at = 0.0
	fx.reset()
	local_fx.life = 0.0
	(local_fx.group as Node3D).visible = false
	reset_weapon_ballistics()
	weapon_kick = 0.0
	for p in world.pickups:
		p.active = true
		(p.group as Node3D).visible = true
		p.respawn = 0.0
	if active_map != built_map:
		world.build(active_map)
		built_map = active_map
	cam.fov = 84
	clear_actors()
	init_player()
	roster = {}
	if mode == "online":
		if is_host:
			roster["host"] = make_player_row("host")
			for entry in host_connections.values():
				roster[entry.id] = make_player_row(entry.id)
		else:
			roster[my_id] = make_player_row(my_id)
		for row in roster.values():
			record_player_history(row)
			if is_host and row.id != "host":
				ensure_remote_player(row.id, row)
	else:
		init_bots()
	render_scoreboard()
	ui.menu.visible = false
	ui.hud.visible = true
	ui.pause.visible = false
	ui.hub.visible = false
	ui.touch.visible = DisplayServer.is_touchscreen_available()
	ui.mode_label.text = "FREE FOR ALL // " + active_map.to_upper()
	ui.room_label.text = ("ROOM " + room_code if is_host else "ROOM CONNECTED") if mode == "online" else ""
	ui.clear_feed()
	update_weapon_hud()
	ui.kills.text = "00"
	ui.hp.text = str(int(p_hp))
	ui.hp_max.text = " / %d" % int(max_hp_local())
	ui.streak.text = "0"
	ui.damage_stat.text = "0"
	update_crouch_hud()
	ui.overlay.scope_on = false
	ui.match_end.visible = false
	for part in wp.gun_parts:
		(part as Node3D).visible = true
	(wp.sniper_kit as Node3D).visible = false
	(wp.knife_kit as Node3D).visible = false
	(wp.side as StandardMaterial3D).albedo_color = Defs.hexc(0x59f5ff)
	(wp.stripe as StandardMaterial3D).albedo_color = Defs.hexc(0xff398e)
	weapon_g.scale = Vector3.ONE
	ui.ping.text = "LOCAL" if mode == "solo" else ("HOST" if is_host else "--")
	ui.death_overlay.visible = false
	ui.death_status.text = "RESPAWNING..."
	_death_timer = -1.0
	low_health = false
	ui.ability_hud.visible = true
	ui.ammo_box.visible = true
	ui.overlay.crosshair_visible = true
	apply_graphics_settings()
	warm_shaders()
	_apply_debug_toggles()
	_apply_debug_toggles()
	sfx.audio()
	sfx.start_ambient(active_map)
	_clock_start = clock_now()
	_capture_mouse()
	show_toast("BOT ARENA // 10 HOSTILES" if mode == "solo" else "FREE FOR ALL // %d OPERATORS" % Defs.PLAYER_LIMIT)
	get_tree().create_timer(0.65).timeout.connect(func() -> void:
		if running and not pointer_locked and not autotest:
			show_toast("CLICK THE ARENA TO LOCK AIM"))


func start_next_round() -> void:
	if not game_over:
		return
	if mode == "online":
		if not is_host:
			return
		var map := selected_map if selected_map != "" else active_map
		for entry in host_connections.values():
			entry.state_seq = -1
			entry.last_shot_at = 0.0
			entry.last_state_at = 0.0
			entry.shot_tokens = 2.5
			entry.shot_token_at = clock_now()
			entry.rtt_ms = 100.0
		host_broadcast({"t": "matchRestart", "map": map})
		selected_map = map
		start_game("online")
		set_net_status("ROOM %s // %d/6 OPERATORS" % [room_code, host_connections.size() + 1])
		return
	start_game("solo")


func exit_to_menu() -> void:
	running = false
	match_paused = false
	end_killcam()
	cancel_dance_emote()
	ui.scoreboard_panel.visible = false
	sfx.stop_ambient()
	_release_mouse()
	ui.hud.visible = false
	ui.pause.visible = false
	ui.hub.visible = false
	ui.menu.visible = true
	ui.touch.visible = false
	ui.overlay.crosshair_visible = false
	ui.overlay.scope_on = false
	ui.overlay.vitals_on = false
	ui.match_end.visible = false
	keys.clear()
	mouse_down = false
	pad_fire = false
	close_peer()


func spawn_point(id: String) -> Dictionary:
	var ss := world.stage_scale
	var slot := 0 if id == "host" else clampi(Defs.player_slot(id) if Defs.player_slot(id) > 0 else 1, 1, 5)
	var points := [[-10, -44, -2.92], [10, 44, 0.22], [-42, 14, -1.25], [42, -14, 1.89], [-42, -42, -PI * 0.75], [42, 42, PI * 0.25]]
	for offset in points.size():
		var p: Array = points[(slot + offset) % points.size()]
		var c := {"x": p[0] * ss, "z": p[1] * ss, "yaw": p[2]}
		if not world.collides(c.x, c.z, 0.9, 0, 1.8) and world.in_jump_pad(c.x, c.z, 3.1, 3.9).is_empty():
			return c
	return {"x": points[slot][0] * ss, "z": points[slot][1] * ss, "yaw": points[slot][2]}


func bot_spawn_position(index: int) -> Vector3:
	var slot := ((index % 5) + 5) % 5
	var ss := world.stage_scale
	for attempt in 32:
		var angle := slot * TAU / 5.0 + attempt * 0.23
		var radius := randf_range(27, 36) * ss
		var c := Vector3(sin(angle) * radius, 0, cos(angle) * radius)
		if not world.collides(c.x, c.z, 0.62, 0, 1.8):
			return c
	var a := slot * TAU / 5.0
	var r := 31.0 * ss
	return Vector3(sin(a) * r, 0, cos(a) * r)


func make_player_row(id: String) -> Dictionary:
	var sp := spawn_point(id)
	var n := 0 if id == "host" else (Defs.player_slot(id) if Defs.player_slot(id) > 0 else 1)
	var is_local := id == my_id or id == "host"
	var cls: String = profile.character if is_local else "vanguard"
	var max_hp := float(Defs.CHARACTER_DEFS.get(cls, Defs.CHARACTER_DEFS.vanguard).hp)
	return {"id": id, "name": (str(profile.name) if str(profile.name) != "" else "OPERATOR") if is_local else ("HOST" if id == "host" else "PLAYER %d" % n),
		"color": profile.color if is_local else "#%06x" % int(Defs.PLAYER_PALETTE[n % Defs.PLAYER_PALETTE.size()]),
		"character": cls, "bodySkin": profile.bodySkin if is_local else "standard",
		"x": sp.x, "y": 0.0, "z": sp.z, "yaw": sp.yaw, "pitch": 0.0, "vx": 0.0, "vy": 0.0, "vz": 0.0,
		"hp": max_hp, "maxHp": max_hp, "kills": 0, "score": 0, "streak": 0, "respawn": 0.0, "shield": 0.0, "overdrive": 0.0,
		"speedBoost": 0.0, "repairLock": 0.0, "shockCooldown": 0.0, "crouch": false, "interact": false, "q": 0}


func init_player() -> void:
	var sp := spawn_point(my_id)
	p_pos = Vector3(sp.x, 0, sp.z)
	p_vel = Vector3.ZERO
	p_yaw = sp.yaw
	p_pitch = 0.0
	p_hp = max_hp_local()
	p_grounded = true
	p_invuln = 0.0
	p_pad_cooldown = 0.0
	p_knockback = 0.0
	p_crouch = false
	p_eye = 1.65
	cam.position = Vector3(sp.x, 1.65, sp.z)
	cam.rotation = Vector3(0, sp.yaw, 0)


func init_bots() -> void:
	bots.clear()
	var count := 5
	for i in count:
		var elite := i == count - 1
		var scout := not elite and i % 3 == 0
		var heavy := not elite and i % 4 == 2
		var spawn := bot_spawn_position(i)
		var color := 0xff9a32 if elite else (0x55c9ff if scout else (0xb76cff if heavy else (0xff387f if i % 2 else 0xa847ff)))
		var accent := 0xffe36d if elite else (0x9bffff if scout else (0xd6a6ff if heavy else (0xffc35a if i % 2 else 0x6dfff4)))
		var hp := 260.0 if elite else (135.0 if heavy else 100.0)
		var actor := Actor.new()
		add_child(actor)
		actor.build(color, accent, "heavy" if heavy else ("scout" if scout else "vanguard"))
		actor.add_outline(0xffc04d if elite else (0x77eaff if scout else 0xff526d))
		var bot := {"id": next_bot_id, "elite": elite, "scout": scout, "heavy": heavy, "pos": spawn, "vel": Vector3.ZERO, "hp": hp, "max_hp": hp, "alive": true,
			"fire_at": randf_range(0.45, 1.8), "think": randf_range(0.1, 0.8), "strafe": 1.0 if i % 2 else -1.0, "strafe_timer": randf_range(0.45, 1.2), "knockback": 0.0,
			"jump_cd": randf_range(0.7, 2.8), "dash_cd": randf_range(0.5, 1.8), "dash_time": 0.0, "grounded": true, "lift_used": false,
			"orbit": randf_range(0.7, 1.35), "group": actor, "respawn": 0.0, "step": randf_range(0, 0.25)}
		next_bot_id += 1
		if elite:
			actor.scale = Vector3.ONE * 1.28
		actor.position = spawn
		bots.append(bot)


func clear_actors() -> void:
	cancel_dance_emote()
	for b in bots:
		(b.group as Node).queue_free()
	bots.clear()
	for rec in remote_players.values():
		(rec.avatar as Node).queue_free()
	remote_players.clear()
	if host_hit_proxy:
		host_hit_proxy.queue_free()
		host_hit_proxy = null
	player_histories.clear()


## Nearest wall (obstacle side or arena edge) within reach; returns Vector3.ZERO when none.
func get_wall_contact_normal(pos: Vector3, radius: float = 0.78, height: float = 1.7) -> Vector3:
	var best := Vector3.ZERO
	var best_distance := radius
	for box in world.obstacles:
		var min_y: float = box[4]
		var max_y: float = box[5]
		if pos.y + height < min_y + 0.05 or pos.y > max_y - 0.05:
			continue
		var px := clampf(pos.x, box[0], box[1])
		var pz := clampf(pos.z, box[2], box[3])
		var dx := pos.x - px
		var dz := pos.z - pz
		var dist := Vector2(dx, dz).length()
		if dist < 1e-4:
			var faces := [[absf(pos.x - box[0]), -1.0, 0.0], [absf(box[1] - pos.x), 1.0, 0.0], [absf(pos.z - box[2]), 0.0, -1.0], [absf(box[3] - pos.z), 0.0, 1.0]]
			faces.sort_custom(func(a, b) -> bool: return a[0] < b[0])
			dx = faces[0][1]
			dz = faces[0][2]
			dist = 1.0
		if dist < best_distance:
			best_distance = dist
			best = Vector3(dx / dist, 0, dz / dist)
	var edge := 49.0 * world.stage_scale
	for e in [[edge - pos.x, -1.0, 0.0], [edge + pos.x, 1.0, 0.0], [edge - pos.z, 0.0, -1.0], [edge + pos.z, 0.0, 1.0]]:
		if e[0] >= 0.0 and e[0] < best_distance:
			best_distance = e[0]
			best = Vector3(e[1], 0, e[2])
	return best


func perform_wall_kick() -> bool:
	if p_grounded or wall_kicks_remaining <= 0 or wall_kick_cooldown > 0.0:
		return false
	var normal := get_wall_contact_normal(p_pos)
	if normal == Vector3.ZERO:
		return false
	var fwd := forward_of(p_yaw)
	p_vel.x = clampf(p_vel.x * 0.48 + normal.x * 14.0 + fwd.x * 3.2, -38.0, 38.0)
	p_vel.z = clampf(p_vel.z * 0.48 + normal.z * 14.0 + fwd.z * 3.2, -38.0, 38.0)
	p_vel.y = maxf(p_vel.y, 11.8)
	p_grounded = false
	wall_kicks_remaining -= 1
	wall_kick_cooldown = 0.24
	wall_kick_fx_timer = 0.28
	fx.spawn_burst(p_pos - normal * 0.34 + Vector3(0, 1.0, 0), 0x6cefff, 22, 6.5)
	sfx.wall_kick()
	show_toast("WALL KICK // %d LEFT" % wall_kicks_remaining)
	return true


func start_dance_emote() -> void:
	if not running or game_over or p_hp <= 0.0:
		return
	if not p_grounded:
		show_toast("LAND BEFORE EMOTING")
		return
	stop_air_brake(true)
	emote_timer = EMOTE_DURATION
	p_vel.x = 0.0
	p_vel.z = 0.0
	mouse_down = false
	semi_fired = false
	set_sniper_aiming(false)
	if local_emote_avatar == null:
		local_emote_avatar = Actor.new()
		add_child(local_emote_avatar)
		local_emote_avatar.build(Defs.css_to_int(str(profile.get("color", "#39dfff"))), 0xe8fdff, str(profile.get("character", "vanguard")), str(profile.get("bodySkin", "standard")))
	ui.emote_status.visible = true
	show_toast("GOBLIN DANCE // MOVE OR FIRE TO CANCEL")


func cancel_dance_emote() -> void:
	if emote_timer <= 0.0 and local_emote_avatar == null:
		return
	emote_timer = 0.0
	if ui and ui.emote_status:
		ui.emote_status.visible = false
	if local_emote_avatar:
		local_emote_avatar.queue_free()
		local_emote_avatar = null
	if weapon_g:
		weapon_g.visible = true


## Third-person look at whoever eliminated the local player.
func start_killcam(target_id: Variant, duration: float = 2.15) -> void:
	if not running or target_id == null or str(target_id) == "" or str(target_id) == my_id:
		return
	var tid := str(target_id)
	killcam = {"target_id": tid, "remaining": duration, "last_position": cam.position, "last_look": p_pos}
	ui.death_overlay.visible = true
	ui.death_status.text = "KILLCAM // " + ("HOSTILE BOT" if tid.begins_with("bot-") else Defs.player_name(tid))
	weapon_g.visible = false
	cam.fov = 84.0
	ui.overlay.scope_on = false


func end_killcam() -> void:
	killcam = {}
	if weapon_g:
		weapon_g.visible = true
	if cam:
		cam.fov = 84.0
	if ui and ui.death_status:
		ui.death_status.text = "RESPAWNING..."


func update_killcam_camera(dt: float) -> bool:
	if killcam.is_empty():
		return false
	killcam.remaining -= dt
	var actor: Node3D = null
	var tid: String = killcam.target_id
	if tid.begins_with("bot-"):
		var id := int(tid.substr(4))
		for b in bots:
			if b.id == id and (b.group as Node3D).visible:
				actor = b.group
				break
	elif tid != "host" or my_id != "host":
		var rec: Dictionary = remote_players.get(tid, {})
		if not rec.is_empty() and (rec.avatar as Node3D).visible:
			actor = rec.avatar
	if actor:
		var target := actor.global_position
		# Rigs face -Z after their +PI yaw offset, so the camera sits behind along +Z.
		var back := actor.global_transform.basis.z
		back.y = 0.0
		back = back.normalized() if back.length_squared() > 0.01 else Vector3(0, 0, -1)
		var desired := target + back * 4.25 + Vector3(0, 2.15, 0)
		cam.position = cam.position.lerp(desired, 1.0 - exp(-dt * 8.0))
		var look := target + Vector3(0, 1.18, 0)
		if not cam.position.is_equal_approx(look):
			cam.look_at(look)
		killcam.last_position = cam.position
		killcam.last_look = look
	else:
		cam.position = cam.position.lerp(killcam.last_position, 1.0 - exp(-dt * 4.0))
		if not cam.position.is_equal_approx(killcam.last_look):
			cam.look_at(killcam.last_look)
	if killcam.remaining <= 0.0:
		end_killcam()
		return false
	return true


func respawn_local() -> void:
	end_killcam()
	var sp := spawn_point("host")
	reset_bhop()
	wall_kicks_remaining = 0
	wall_kick_pending = false
	shield_visual = 0.0
	low_health = false
	p_pos = Vector3(sp.x, 0, sp.z)
	p_yaw = sp.yaw
	p_vel = Vector3.ZERO
	p_knockback = 0.0
	p_hp = max_hp_local()
	p_invuln = 2.0
	p_crouch = false
	p_eye = 1.65
	update_crouch_hud()
	show_toast("REDEPLOYED")


func update_crouch_hud() -> void:
	ui.crouch_state.text = "ON" if p_crouch else "OFF"
	if ui.crouch_btn:
		ui.crouch_btn.highlighted = p_crouch
		ui.crouch_btn.text = "CROUCHED" if p_crouch else "CROUCH"
		ui.crouch_btn.queue_redraw()


func set_crouch(active: bool, notify: bool = false) -> void:
	if not running or p_hp <= 0.0:
		if not active:
			p_crouch = false
			update_crouch_hud()
		return
	if p_crouch == active:
		return
	p_crouch = active
	update_crouch_hud()
	if notify:
		show_toast("CROUCH // ACTIVE" if active else "STANDING")


func clear_crouch_input() -> void:
	if p_crouch:
		set_crouch(false)


func toggle_crouch() -> void:
	if not running or p_hp <= 0.0:
		return
	set_crouch(not p_crouch, true)


func set_sniper_aiming(active: bool) -> void:
	var next := active and not knife_mode
	if sniper_aiming == next:
		return
	sniper_aiming = next
	var info: Dictionary = Defs.SCOPE_INFO[weapon_index]
	var is_sniper := weapon_index == 3
	cam.fov = Defs.AIM_FOV[weapon_index] if sniper_aiming else 84.0
	ui.overlay.scope_on = sniper_aiming and is_sniper
	ui.overlay.crosshair_visible = not sniper_aiming
	ui.overlay.scope_title = info.title
	ui.overlay.scope_subtitle = info.subtitle
	ui.overlay.scope_readout = info.readout
	if ui.sniper_btn:
		ui.sniper_btn.highlighted = sniper_aiming
		ui.sniper_btn.text = ("4X AIM" if is_sniper else "ADS") if sniper_aiming else "AIM"
		ui.sniper_btn.queue_redraw()
	update_view_weapon_pose(0, p_crouch, 1.0 / 120.0, Vector2(p_vel.x, p_vel.z).length())
	if sniper_aiming:
		show_toast(info.title if is_sniper else info.title + " // ADS")


func toggle_touch_sniper() -> void:
	if knife_mode:
		knife_slash(-1)
		return
	set_sniper_aiming(not sniper_aiming)


# ================================================================ input

func _capture_mouse() -> void:
	if not DisplayServer.is_touchscreen_available() or not OS.has_feature("web"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _release_mouse() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _sens() -> float:
	return (profile.sniperSensitivity if weapon_index == 3 else profile.sensitivity * 0.72) if sniper_aiming else profile.sensitivity


func _input(e: InputEvent) -> void:
	if e is InputEventKey:
		_key_event(e)
	elif e is InputEventMouseMotion and running and pointer_locked and e.device != InputEvent.DEVICE_ID_EMULATION:
		var s := _sens()
		p_yaw -= e.relative.x * s
		p_pitch = clampf(p_pitch - e.relative.y * s * 0.844, -1.42, 1.42)


func _key_event(e: InputEventKey) -> void:
	var code := e.physical_keycode
	if code == KEY_TAB:
		ui.scoreboard_panel.visible = e.pressed and running and not ui.hub.visible and not ui.pause.visible
		get_viewport().set_input_as_handled()
		return
	if not e.pressed:
		keys[code] = false
		if code == KEY_E:
			stop_air_brake(true)
		return
	if ui.hub.visible:
		if code == KEY_ESCAPE:
			close_hub()
			get_viewport().set_input_as_handled()
		return
	if ui.pause.visible:
		if code == KEY_ESCAPE:
			resume()
			get_viewport().set_input_as_handled()
		return
	if not running:
		return
	if code == KEY_F1:
		open_hub("settings")
		get_viewport().set_input_as_handled()
		return
	if code == KEY_F3 and not e.echo:
		profile.showFps = not bool(profile.get("showFps", false))
		persist_profile()
		_fps_t = 0.0
		show_toast("FPS COUNTER ON" if profile.showFps else "FPS COUNTER OFF")
		get_viewport().set_input_as_handled()
		return
	if code == KEY_C and not e.echo:
		if pointer_locked:
			toggle_crouch()
		return
	if code == KEY_H and not e.echo:
		start_dance_emote()
		get_viewport().set_input_as_handled()
		return
	keys[code] = true
	if code == KEY_SPACE and not e.echo:
		mark_bhop_jump_press()
		wall_kick_pending = true
		last_space_tap = clock_now()
	match code:
		KEY_R:
			start_reload()
		KEY_1:
			enter_knife_mode()
		KEY_2:
			switch_weapon(0)
		KEY_3:
			switch_weapon(1)
		KEY_4:
			switch_weapon(2)
		KEY_5:
			switch_weapon(3)
	if not e.echo:
		if code == KEY_Q:
			activate_shield()
		if code == KEY_F:
			activate_shockwave()
		if code == KEY_E:
			start_air_brake()
	if code == KEY_ESCAPE:
		pause_game()


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		if e.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if e.pressed and (e.button_index == MOUSE_BUTTON_WHEEL_UP or e.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			if running and pointer_locked:
				cycle_weapon_slot(1 if e.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1)
			return
		if e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed:
				if running and not pointer_locked and not ui.pause.visible and not ui.match_end.visible:
					_capture_mouse()
					return
				if not running or not pointer_locked:
					return
				if knife_mode:
					knife_slash(1)
					return
				mouse_down = true
				semi_fired = false
				sfx.audio()
			else:
				mouse_down = false
				semi_fired = false
		elif e.button_index == MOUSE_BUTTON_RIGHT:
			if e.pressed:
				if running and pointer_locked:
					sfx.audio()
					if knife_mode:
						knife_slash(-1)
					else:
						set_sniper_aiming(true)
			else:
				set_sniper_aiming(false)
	elif e is InputEventScreenTouch:
		var vp := get_viewport().get_visible_rect().size
		if e.pressed and e.position.x > vp.x * 0.42 and _look_index < 0:
			_look_index = e.index
			_look_last = e.position
		elif not e.pressed and e.index == _look_index:
			_look_index = -1
	elif e is InputEventScreenDrag and e.index == _look_index and running:
		var s := _sens()
		p_yaw -= (e.position.x - _look_last.x) * (s / 0.75)
		p_pitch = clampf(p_pitch - (e.position.y - _look_last.y) * (s / 0.9), -1.42, 1.42)
		_look_last = e.position


func touch_button(id: String, down: bool) -> void:
	match id:
		"fire":
			if down:
				if knife_mode:
					knife_slash(1)
					return
				mouse_down = true
				semi_fired = false
				sfx.audio()
			else:
				mouse_down = false
				semi_fired = false
		"jump":
			if down:
				mark_bhop_jump_press()
				wall_kick_pending = true
				touch_jump = true
		"reload":
			if down:
				start_reload()
		"shield":
			if down:
				sfx.audio()
				activate_shield()
		"shock":
			if down:
				sfx.audio()
				activate_shockwave()
		"crouch":
			if down:
				toggle_crouch()
		"knife":
			if down:
				enter_knife_mode()
		"aim":
			if down:
				toggle_touch_sniper()


func _key(code: int) -> bool:
	return bool(keys.get(code, false))


func poll_gamepad(dt: float) -> void:
	var pads := Input.get_connected_joypads()
	if pads.is_empty():
		pad_move = Vector2.ZERO
		pad_look = Vector2.ZERO
		pad_fire = false
		return
	var dev: int = pads[0]
	var dead := func(v: float) -> float: return 0.0 if absf(v) < 0.14 else signf(v) * ((absf(v) - 0.14) / 0.86)
	pad_move = Vector2(dead.call(Input.get_joy_axis(dev, JOY_AXIS_LEFT_X)), -dead.call(Input.get_joy_axis(dev, JOY_AXIS_LEFT_Y)))
	pad_look = Vector2(dead.call(Input.get_joy_axis(dev, JOY_AXIS_RIGHT_X)), dead.call(Input.get_joy_axis(dev, JOY_AXIS_RIGHT_Y)))
	if running:
		var s := _sens()
		p_yaw -= pad_look.x * 2.35 * dt * (s / 0.00225)
		p_pitch = clampf(p_pitch + pad_look.y * 1.75 * dt * (s / 0.00225), -1.42, 1.42)
	var lt := Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_LEFT)
	var rt := Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_RIGHT)
	var now := [Input.is_joy_button_pressed(dev, JOY_BUTTON_A), Input.is_joy_button_pressed(dev, JOY_BUTTON_B), Input.is_joy_button_pressed(dev, JOY_BUTTON_X),
		Input.is_joy_button_pressed(dev, JOY_BUTTON_Y), Input.is_joy_button_pressed(dev, JOY_BUTTON_LEFT_SHOULDER), Input.is_joy_button_pressed(dev, JOY_BUTTON_RIGHT_SHOULDER),
		lt > 0.5, rt > 0.5, false, false, Input.is_joy_button_pressed(dev, JOY_BUTTON_LEFT_STICK)]
	var edge := func(i: int) -> bool: return now[i] and not (pad_prev.size() > i and pad_prev[i])
	pad_fire = now[7] or rt > 0.22
	if running:
		if edge.call(0):
			mark_bhop_jump_press()
			wall_kick_pending = true
			touch_jump = true
		if edge.call(1):
			toggle_crouch()
		if edge.call(2):
			start_reload()
		if edge.call(3):
			cycle_weapon_slot(1)
		if edge.call(4):
			activate_shield()
		if edge.call(5):
			activate_shockwave()
		if edge.call(6):
			set_sniper_aiming(true)
		if not now[6] and sniper_aiming and pad_prev.size() > 6 and pad_prev[6]:
			set_sniper_aiming(false)
		keys[KEY_SHIFT] = now[10] or bool(keys.get(KEY_SHIFT, false)) and Input.is_physical_key_pressed(KEY_SHIFT)
	pad_prev = now


# ================================================================ abilities & movement

func start_air_brake() -> void:
	if not running or game_over or p_hp <= 0.0 or p_grounded or p_pos.y <= 0.15 or air_brake_active or air_brake_cooldown > 0.0 or ui.pause.visible:
		return
	air_brake_active = true
	air_brake_elapsed = 0.0
	air_brake_cooldown = 2.0
	air_brake_position = p_pos
	air_brake_velocity = p_vel
	p_vel = Vector3.ZERO
	update_ability_hud()
	show_toast("AIR BRAKE // HOLD")


func stop_air_brake(restore: bool = true) -> void:
	if not air_brake_active:
		return
	air_brake_active = false
	if restore:
		p_pos = air_brake_position
		p_vel = air_brake_velocity
	keys[KEY_E] = false
	update_ability_hud()


## Double jump: straight up only, once per airtime; landing restores it immediately.
func activate_jetpack() -> void:
	if not running or game_over or p_hp <= 0.0 or p_grounded or jetpack_charges <= 0:
		return
	jetpack_charges = 0
	var f := forward_of(p_yaw)
	p_vel.y = maxf(p_vel.y, DOUBLE_JUMP_VELOCITY)
	p_grounded = false
	jetpack_boost_timer = 0.35
	jetpack_fx_timer = 0.4
	jetpack_trail_timer = 0.0
	ui.jetpack_flash(true)
	sfx.jetpack()
	var exhaust := Vector3(p_pos.x - f.x * 0.65, p_pos.y + 0.25, p_pos.z - f.z * 0.65)
	fx.spawn_burst(exhaust, 0x67efff, 38, 12)
	fx.spawn_burst(exhaust, 0xffd68a, 14, 7)
	update_ability_hud()
	show_toast("DOUBLE JUMP")


## Shift: one burst toward the input direction relative to the view (view forward when there
## is no input), on the ground or in the air, on a ~2 s cooldown.
## The input direction is rotated by the full view (yaw and pitch): forward while looking up
## boosts upward. Downward components are dropped while standing on the ground.
func activate_boost(ix: float, iz: float) -> void:
	if not running or game_over or p_hp <= 0.0 or boost_cooldown > 0.0:
		return
	var look := Vector3(-sin(p_yaw) * cos(p_pitch), sin(p_pitch), -cos(p_yaw) * cos(p_pitch))
	var dir := right_of(p_yaw) * ix + look * iz
	if dir.length_squared() < 1e-4:
		dir = look
	if p_grounded and dir.y < 0.0:
		dir.y = 0.0
	if dir.length_squared() < 1e-4:
		dir = forward_of(p_yaw)
	dir = dir.normalized()
	boost_cooldown = BOOST_COOLDOWN
	boost_glide = BOOST_GLIDE
	p_vel.x += dir.x * AIR_BOOST_SPEED
	p_vel.z += dir.z * AIR_BOOST_SPEED
	if dir.y > 0.0:
		p_vel.y = maxf(p_vel.y, 0.0) + dir.y * AIR_BOOST_SPEED
		p_grounded = false
	else:
		p_vel.y += dir.y * AIR_BOOST_SPEED
	_clamp_horizontal(MAX_HORIZONTAL_SPEED)
	jetpack_fx_timer = 0.55
	jetpack_boost_timer = 0.5
	sfx.dash()
	var exhaust := p_pos - dir * 0.65 + Vector3(0, 0.6, 0)
	fx.spawn_burst(exhaust, 0x67efff, 26, 9)
	show_toast("BOOST")


## CPMA PM_Aircontrol: holding only forward bends the horizontal velocity toward the view
## without changing speed, so W + mouse steers. Strafing (A/D) keeps Source-style gains.
func _air_control(wish_dir: Vector3, dt: float) -> void:
	var hv := Vector2(p_vel.x, p_vel.z)
	var sp := hv.length()
	if sp < 0.01:
		return
	var d := hv / sp
	var w := Vector2(wish_dir.x, wish_dir.z).normalized()
	var dot := d.dot(w)
	if dot <= 0.0:
		return
	var k := AIR_CONTROL_K * dot * dot * dt
	d = (d * sp + w * k).normalized()
	p_vel.x = d.x * sp
	p_vel.z = d.y * sp


func _clamp_horizontal(limit: float) -> void:
	var sp := Vector2(p_vel.x, p_vel.z).length()
	if sp > limit:
		p_vel.x *= limit / sp
		p_vel.z *= limit / sp


## Quake/Source PM_Accelerate: only adds speed along wish_dir up to wish_speed.
func _accelerate(wish_dir: Vector3, wish_speed: float, accel: float, cap: float, dt: float) -> void:
	var current := p_vel.x * wish_dir.x + p_vel.z * wish_dir.z
	var add := minf(wish_speed, cap) - current
	if add <= 0.0:
		return
	var step := minf(accel * wish_speed * dt, add)
	p_vel.x += wish_dir.x * step
	p_vel.z += wish_dir.z * step


func _apply_camera(bob: float) -> void:
	if emote_timer > 0.0 and local_emote_avatar:
		local_emote_avatar.position = p_pos
		local_emote_avatar.rotation = Vector3(0, p_yaw + PI, 0)
		local_emote_avatar.scale = Vector3(1, 0.68 if p_crouch else 1.0, 1)
		local_emote_avatar.animate(0.0, elapsed(), true)
		cam.position = Vector3(p_pos.x + sin(p_yaw) * 4.35, p_pos.y + 2.05, p_pos.z + cos(p_yaw) * 4.35)
		cam.look_at(p_pos + Vector3(0, 1.12, 0))
		weapon_g.visible = false
		return
	cam.position = Vector3(p_pos.x, p_pos.y + p_eye + bob, p_pos.z)
	cam.rotation = Vector3(p_pitch + recoil, p_yaw + recoil_yaw, 0)


func update_player(dt: float) -> void:
	if air_brake_cooldown > 0.0:
		air_brake_cooldown = maxf(0.0, air_brake_cooldown - dt)
	if wall_kick_cooldown > 0.0:
		wall_kick_cooldown = maxf(0.0, wall_kick_cooldown - dt)
	if boost_cooldown > 0.0:
		boost_cooldown = maxf(0.0, boost_cooldown - dt)
	if boost_glide > 0.0:
		boost_glide = maxf(0.0, boost_glide - dt)
	if wall_kick_fx_timer > 0.0:
		wall_kick_fx_timer = maxf(0.0, wall_kick_fx_timer - dt)
	if p_hp <= 0.0:
		stop_air_brake(false)
		if not update_killcam_camera(dt):
			cam.position = Vector3(p_pos.x, p_pos.y + (1.04 if p_crouch else 1.65), p_pos.z)
			cam.rotation = Vector3(p_pitch + recoil, p_yaw + recoil_yaw, 0)
		return
	var rec: float = Defs.BALLISTICS[weapon_index].recoilRecovery
	if air_brake_active:
		air_brake_elapsed += dt
		if not _key(KEY_E) or air_brake_elapsed >= 2.0:
			stop_air_brake(true)
		else:
			# Freeze position and gravity, but keep the pre-brake velocity for release.
			p_pos = air_brake_position
			p_vel = Vector3.ZERO
			if p_invuln > 0.0:
				p_invuln -= dt
			if shield_visual > 0.0:
				shield_visual = maxf(0.0, shield_visual - dt)
			update_weapon_fire_state()
			recoil *= exp(-dt * rec)
			recoil_yaw *= exp(-dt * rec)
			weapon_kick *= exp(-dt * 22.0)
			p_eye += ((1.04 if p_crouch else 1.65) - p_eye) * (1.0 - exp(-18.0 * dt))
			_apply_camera(0.0)
			update_view_weapon_pose(0, p_crouch, dt)
			return
	var fwd := forward_of(p_yaw)
	var right := right_of(p_yaw)
	var ix := 0.0
	var iz := 0.0
	if _key(KEY_W) or _key(KEY_UP):
		iz += 1
	if _key(KEY_S) or _key(KEY_DOWN):
		iz -= 1
	if _key(KEY_D) or _key(KEY_RIGHT):
		ix += 1
	if _key(KEY_A) or _key(KEY_LEFT):
		ix -= 1
	var tm := ui.joy.value if ui.joy else touch_move
	ix += tm.x + pad_move.x
	iz += tm.y + pad_move.y
	var il := sqrt(ix * ix + iz * iz)
	if il > 1.0:
		ix /= il
		iz /= il
	if p_knockback > 0.0:
		p_knockback = maxf(0.0, p_knockback - dt)
	var launched := p_knockback > 0.0
	var crouch := p_crouch
	var wish := right * ix + fwd * iz
	var shift_down := _key(KEY_SHIFT)
	var sprint := not crouch and shift_down and p_grounded
	if shift_down and not last_sprint:
		activate_boost(ix, iz)
	var cls: Dictionary = Defs.CHARACTER_DEFS.get(profile.character, Defs.CHARACTER_DEFS.vanguard)
	var max_speed := (7.2 if crouch else (19.0 if sprint else 13.5)) * float(cls.speed) * (1.5 if speed_boost_timer > 0.0 else 1.0) * (1.35 if knife_mode else 1.0)
	var wish_dir := wish.normalized() if wish.length_squared() > 0.0 else Vector3.ZERO
	var wish_speed := max_speed * minf(1.0, wish.length())
	# A jump on this frame skips ground friction, so jumping keeps horizontal momentum.
	var jumping_now := (_key(KEY_SPACE) or touch_jump) and p_grounded
	if p_grounded and not jumping_now:
		var sp := Vector2(p_vel.x, p_vel.z).length()
		if sp > 0.001 and boost_glide <= 0.0:
			var drop := maxf(sp, STOP_SPEED) * GROUND_FRICTION * (0.25 if launched else 1.0) * dt
			var k := maxf(sp - drop, 0.0) / sp
			p_vel.x *= k
			p_vel.z *= k
		if wish_dir != Vector3.ZERO:
			_accelerate(wish_dir, wish_speed, GROUND_ACCEL * (0.13 if launched else 1.0), INF, dt)
	elif wish_dir != Vector3.ZERO:
		_accelerate(wish_dir, wish_speed, AIR_ACCEL, AIR_WISH_CAP, dt)
	if iz > 0.0 and absf(ix) < 0.01 and (not p_grounded or boost_glide > 0.0):
		_air_control(wish_dir, dt)
	_clamp_horizontal(MAX_HORIZONTAL_SPEED)
	var speed := Vector2(p_vel.x, p_vel.z).length()
	last_sprint = shift_down
	# Trigger launch pads only while grounded. The cooldown prevents repeat launches on landing.
	if p_pad_cooldown > 0.0:
		p_pad_cooldown = maxf(0.0, p_pad_cooldown - dt)
	if p_grounded and p_pad_cooldown <= 0.0:
		var pad := world.in_jump_pad(p_pos.x, p_pos.z, 2.75, 3.55)
		if not pad.is_empty():
			reset_bhop()
			p_vel.y = 15.2
			p_vel.x += -sin(pad.yaw) * 6.5
			p_vel.z += -cos(pad.yaw) * 6.5
			p_grounded = false
			p_pad_cooldown = 1.1
			sfx.launch()
			fx.spawn_burst(Vector3(pad.x, 0.9, pad.z), pad.color, 32, 9)
			show_toast("JUMP PAD // LAUNCH")
	if wall_kick_pending:
		wall_kick_pending = false
		if not p_grounded:
			if not perform_wall_kick():
				activate_jetpack()
			touch_jump = false
	if (_key(KEY_SPACE) or touch_jump) and p_grounded:
		p_vel.y = 8.2
		p_grounded = false
		wall_kicks_remaining = WALL_KICK_LIMIT
		touch_jump = false
	if jetpack_pending:
		jetpack_pending = false
		if not p_grounded:
			activate_jetpack()
	var was_airborne := not p_grounded
	var fall_speed := p_vel.y
	var previous_y := p_pos.y
	p_vel.y -= 22.0 * dt
	p_pos.y += p_vel.y * dt
	var moved := world.move_actor(p_pos, p_vel, dt, 0.48, 1.7)
	p_pos = moved[0]
	p_vel = moved[1]
	var floor_y := world.landing_height(p_pos.x, p_pos.z, previous_y, p_pos.y, 0.48)
	if p_vel.y <= 0.0 and p_pos.y <= floor_y and previous_y >= floor_y - 0.08:
		p_pos.y = floor_y
		p_vel.y = 0.0
		p_grounded = true
		if was_airborne:
			if fall_speed < -5.0:
				sfx.land(clampf(-fall_speed / 15.0, 0.35, 1.6))
			register_bhop_landing()
			wall_kicks_remaining = WALL_KICK_LIMIT
			wall_kick_cooldown = 0.0
			jetpack_charges = 1
			jetpack_cooldown = 0.0
			update_ability_hud()
	else:
		p_grounded = false
	if p_invuln > 0.0:
		p_invuln -= dt
	if shield_visual > 0.0:
		shield_visual = maxf(0.0, shield_visual - dt)
	# Smooth, bounded weapon recoil. Camera roll is deliberately never randomized.
	update_weapon_fire_state()
	recoil *= exp(-dt * rec)
	recoil_yaw *= exp(-dt * rec)
	weapon_kick *= exp(-dt * 22.0)
	var bob := sin(elapsed() * 13.0) * minf(0.014 if crouch else 0.035, speed * 0.002) if speed > 0.6 and p_grounded else 0.0
	p_eye += ((1.04 if crouch else 1.65) - p_eye) * (1.0 - exp(-18.0 * dt))
	var target_fov: float = 78.0 if emote_timer > 0.0 else Defs.AIM_FOV[weapon_index] if sniper_aiming else 84.0 + (10.0 * (jetpack_fx_timer / 0.68) if jetpack_fx_timer > 0.0 else 0.0) + (5.0 * (wall_kick_fx_timer / 0.28) if wall_kick_fx_timer > 0.0 else 0.0)
	if absf(cam.fov - target_fov) > 0.15:
		cam.fov = target_fov
	_apply_camera(bob)
	update_view_weapon_pose(bob, crouch, dt, speed)


func update_view_weapon_pose(bob: float = 0.0, crouch: bool = false, _dt: float = 1.0 / 120.0, speed: float = 0.0) -> void:
	var moving := speed > 0.6
	var t := elapsed()
	var move_bob := sin(t * 13.0) if moving else 0.0
	var knife_kit: Node3D = wp.knife_kit
	if knife_mode:
		weapon_g.position = Vector3(0.27, -0.27 - (0.075 if crouch else 0.0) + bob * 0.25, -0.62 + (move_bob * 0.025 if moving else 0.0))
		weapon_g.rotation = Vector3(-0.02, 0, sin(t * 2.1) * 0.075)
		var progress := 1.0 - knife_action_timer / 0.42 if knife_action_timer > 0.0 else 0.0
		var swing := sin(progress * PI) if knife_action_timer > 0.0 else 0.0
		knife_kit.rotation = Vector3(-0.12 - swing * 0.48, knife_action_direction * (0.08 + swing * 0.55), knife_action_direction * (0.06 + swing * 0.92))
		knife_kit.position = Vector3(0.06 + knife_action_direction * swing * 0.13, -0.07 - swing * 0.06, -0.40 - swing * 0.10)
		return
	if sniper_aiming and weapon_index != 3:
		# NOVA is the reference sight picture; PULSE is lifted a hair to line up its rail.
		var lift := -0.022 if weapon_index == 2 else 0.0
		weapon_g.position = Vector3(0, -0.22 + lift, -0.47 + weapon_kick * 0.55)
		weapon_g.rotation = Vector3.ZERO
	else:
		weapon_g.position = Vector3(0.34, -0.31 - (0.075 if crouch else 0.0) + bob * 0.35 - weapon_kick * 0.14, -0.66 + (move_bob * 0.018 if moving else 0.0) + weapon_kick)
		weapon_g.rotation = Vector3(0.0 if weapon_index == 3 else -0.04 + (move_bob * 0.015 if moving else 0.0) + weapon_kick * 0.45, 0.0 if weapon_index == 3 else -0.08, 0)
	knife_kit.visible = false
	(wp.sniper_kit as Node3D).visible = weapon_index == 3
	for s in wp.sights:
		(s as Node3D).visible = true
	weapon_g.scale = Defs.WEAPON_SCALES[1] if sniper_aiming and weapon_index == 2 else Defs.WEAPON_SCALES[weapon_index]


# ================================================================ hit model

static func ray_ellipsoid_distance(origin: Vector3, dir: Vector3, center: Vector3, radii: Vector3, max_range: float) -> float:
	var o := (origin - center) / radii
	var d := dir / radii
	var a := d.dot(d)
	var b := 2.0 * o.dot(d)
	var c := o.dot(o) - 1.0
	var disc := b * b - 4.0 * a * c
	if disc < 0.0 or a < 1e-12:
		return -1.0
	var root := sqrt(disc)
	var dist := (-b - root) / (2.0 * a)
	if dist < 0.0:
		dist = (-b + root) / (2.0 * a)
	return dist if dist >= 0.0 and dist <= max_range else -1.0


## Position-only targets (online players) use the capsule/ellipsoid model.
static func actor_hit_pos(origin: Vector3, dir: Vector3, pos: Vector3, max_range: float = 75.0, crouched: bool = false) -> Dictionary:
	var hc := Vector3(pos.x, pos.y + (1.19 if crouched else 1.75), pos.z)
	var hr := Vector3(0.265, 0.19, 0.265) if crouched else Vector3(0.265, 0.225, 0.265)
	var bc := Vector3(pos.x, pos.y + (0.73 if crouched else 1.08), pos.z)
	var br := Vector3(0.47, 0.30, 0.34) if crouched else Vector3(0.47, 0.43, 0.34)
	var hd := ray_ellipsoid_distance(origin, dir, hc, hr, max_range)
	var bd := ray_ellipsoid_distance(origin, dir, bc, br, max_range)
	if hd >= 0.0 and (bd < 0.0 or hd <= bd):
		return {"dist": hd, "damage": 52, "head": true}
	if bd >= 0.0:
		return {"dist": bd, "damage": 26, "head": false}
	return {}


# ================================================================ weapons

func trigger_weapon_muzzle(w: int) -> void:
	var g: Node3D = local_fx.group
	g.position = Vector3(0, 0.005, -1.66 if w == 3 else -1.08)
	var colors := [0x64efff, 0xffa047, 0x9c9bff, 0xffd777]
	var c: int = colors[w]
	local_fx.max = 0.17 if w == 3 else 0.082
	local_fx.life = local_fx.max
	g.visible = true
	var s := 1.5 if w == 1 else (1.12 if w == 2 else (1.3 if w == 3 else 1.0))
	g.scale = Vector3(s, 1.38 if w == 1 else (1.18 if w == 3 else 1.0), 1.18 if w == 1 else (1.3 if w == 3 else 1.0))
	var parts: Array = local_fx.parts
	for i in parts.size():
		(parts[i] as StandardMaterial3D).albedo_color = Defs.hexc(0xfff4cf if i == 1 else c, 0.98 if i == 0 else (0.93 if i == 1 else 0.84))
	var light: OmniLight3D = local_fx.light
	light.light_color = Defs.hexc(c)
	light.light_energy = 2.2 if w == 1 else (1.55 if w == 2 else (2.5 if w == 3 else 1.25))


func fire() -> void:
	if knife_mode:
		return
	if not running or p_hp <= 0.0 or reload_timer > 0.0 or ammo <= 0 or fire_timer > 0.0:
		return
	var w: Dictionary = Defs.WEAPONS[weapon_index]
	if not w.auto and semi_fired:
		return
	if not w.auto:
		semi_fired = true
	ammo -= 1
	weapon_ammo[weapon_index] = ammo
	fire_timer = 60.0 / (float(w.rpm) * (1.42 if overdrive_timer > 0.0 else 1.0))
	var cfg: Dictionary = Defs.BALLISTICS[weapon_index]
	var st: Dictionary = weapon_fire_state[weapon_index]
	var pulse_ads := sniper_aiming and weapon_index == 2
	var now := clock_now()
	if st.last > 0.0 and now - st.last > cfg.sprayReset * 1000.0:
		st.shots = 0
	var spread := get_weapon_spread(weapon_index)
	var basis := cam.global_transform.basis
	var base := (-basis.z).normalized()
	var aim_right := basis.x.normalized()
	# Keep the existing PULSE sight calibration while applying spread around it.
	if pulse_ads:
		base = base.rotated(aim_right, 0.006).normalized()
	var aim_up := basis.y.normalized()
	var dirs: Array[Vector3] = []
	for i in int(w.pellets):
		var d := base
		if spread > 0.0:
			# Uniform samples over a circular cone, not a rectangular random box.
			var ang := randf() * TAU
			var radius := sqrt(randf()) * spread
			d += aim_right * cos(ang) * radius + aim_up * sin(ang) * radius
		dirs.append(d.normalized())
	var origin := cam.global_position
	var id: String = w.id
	var color := 0xffbd62 if id == "nova" else (0x91a8ff if id == "pulse" else (0xffd777 if id == "lynx" else 0x6af7ff))
	var muzzle_origin := local_to_world(Vector3(0.34, -0.305, -2.32 if weapon_index == 3 else -1.67))
	for d in dirs:
		var trace_end := origin + d * float(w.range) if weapon_index == 3 else muzzle_origin + d * (8.0 if id == "nova" else 13.0)
		fx.tracer(muzzle_origin, trace_end, color, 0.11 if id == "lynx" else 0.045, 0.9 if id == "lynx" else 0.72)
	sfx.shot(weapon_index)
	trigger_weapon_muzzle(weapon_index)
	if weapon_index != 2:
		fx.spawn_shell(local_to_world(Vector3(0.57, -0.23, -0.86)), right_of(p_yaw), p_vel, weapon_index)
	fx.spawn_burst(muzzle_origin + base * 0.22, color, 13 if id == "nova" else (9 if id == "pulse" else (18 if id == "lynx" else 7)), 4.6 if id == "nova" else (7.5 if id == "lynx" else 3.1))
	apply_weapon_recoil(weapon_index)
	weapon_kick = minf(0.19, weapon_kick + (0.06 if id == "nova" else (0.038 if id == "pulse" else (0.105 if id == "lynx" else 0.03))))
	if mode == "solo":
		# Infinite penetration: each ray can hit every BOT along its path. Pellets are
		# aggregated per target so one NOVA trigger pull cannot exceed the non-sniper cap.
		var total := 0.0
		var headshot_kill := false
		var any_head := false
		var fwd := cam_forward()
		for b in bots:
			if not b.alive:
				continue
			var target_damage := 0.0
			var target_head := false
			var last_hit: Dictionary = {}
			for d in dirs:
				var hit := (b.group as Actor).ray_hit(origin, d, float(w.range))
				if hit.is_empty():
					continue
				target_damage += Defs.calculate_weapon_damage(weapon_index, hit.head, hit.dist, b.max_hp)
				target_head = target_head or hit.head
				last_hit = hit
			if target_damage <= 0.0:
				continue
			target_damage = Defs.cap_non_sniper_shot_damage(target_damage, weapon_index, b.max_hp)
			var killed := damage_bot(b, target_damage)
			if not last_hit.is_empty():
				sfx.impact_at(last_hit.point, target_head, false, 0.58)
			any_head = any_head or target_head
			headshot_kill = headshot_kill or (weapon_index == 3 and target_head and killed)
			if not last_hit.is_empty():
				fx.weapon_impact_fx(last_hit.point, weapon_index, target_head, fwd)
			total += target_damage
		if total > 0.0:
			if headshot_kill:
				headshot_fx()
			else:
				hit_fx(any_head)
	elif is_host:
		sync_host_local_row()
		shot_seq += 1
		var packet := {"s": shot_seq, "w": weapon_index, "o": [origin.x, origin.y, origin.z], "d": _dirs_json(dirs)}
		host_process_shot("host", packet)
		broadcast_shot_fx("host", packet)
	else:
		send_shot(dirs, weapon_index, origin)
	if ammo == 0:
		start_reload()
	update_weapon_hud()


static func _dirs_json(dirs: Array[Vector3]) -> Array:
	var out := []
	for v in dirs:
		out.append([v.x, v.y, v.z])
	return out


func kill_celebration(count: int = 1) -> void:
	var title := "RAMPAGE" if count >= 5 else ("QUAD ELIM" if count == 4 else ("TRIPLE ELIM" if count == 3 else ("DOUBLE ELIM" if count == 2 else "ELIMINATION")))
	ui.kill_pop(title, "OVERDRIVE CHAIN // %dX" % count if count >= 3 else "TARGET CONFIRMED")
	sfx.kill()


func show_kill_streak_announcement(name: String, count: int) -> void:
	var tier := "UNSTOPPABLE" if count >= 20 else ("DOMINATING" if count >= 15 else ("RAMPAGE" if count >= 10 else "KILLING SPREE"))
	var n := name if name != "" else "OPERATOR"
	ui.kill_pop(tier, "%s // %d KILL STREAK" % [n.to_upper(), count])
	sfx.kill()
	show_toast("%s // %d KILL STREAK" % [n, count])


func damage_bot(bot: Dictionary, dmg: float, w: int = -1) -> bool:
	if w < 0:
		w = weapon_index
	if not bot.alive:
		return false
	var applied := minf(bot.hp, maxf(0.0, dmg))
	bot.hp = maxf(0.0, bot.hp - applied)
	total_damage += applied
	ui.damage_stat.text = str(roundi(total_damage))
	if bot.hp <= 0.0:
		bot.alive = false
		(bot.group as Node3D).visible = false
		bot.respawn = 7.5 if bot.elite else 4.2
		var death_pos := Vector3(bot.pos.x, 1, bot.pos.z)
		var col := 0xffb64d if bot.elite else 0xff4c9a
		fx.spawn_burst(death_pos, col, 48, 13)
		fx.spawn_death_burst(death_pos, col, 34, 17)
		sfx.explosion(1.35)
		kills += 1
		streak += 1
		ui.kills.text = "%02d" % kills
		ui.streak.text = str(streak)
		kill_celebration(streak)
		feed_kill("YOU", "ELITE TITAN" if bot.elite else "HOSTILE-%d" % bot.id, w)
		if streak % 3 == 0:
			overdrive_timer = 6.0
			show_toast("KILL STREAK // OVERDRIVE")
		else:
			show_toast("ELITE ELIMINATED" if bot.elite else "TARGET ELIMINATED")
		if mode == "solo":
			render_scoreboard()
		return true
	return false


func crosshair_feedback(type: String = "hit") -> void:
	var head := type == "headshot"
	ui.overlay.crosshair_headshot = head
	ui.overlay.crosshair_anim_max = 0.34 if head else 0.62
	ui.overlay.crosshair_anim = ui.overlay.crosshair_anim_max
	if sniper_aiming:
		ui.overlay.ads_feedback_headshot = head
		ui.overlay.ads_feedback = 0.76 if head else 0.62


func headshot_fx() -> void:
	var now := clock_now()
	# Keep the large banner and kill-confirmation sound exclusive to lethal headshots.
	if now - last_headshot_fx < 115.0:
		return
	last_headshot_fx = now
	crosshair_feedback("headshot")
	ui.overlay.hitmarker_headshot = true
	ui.overlay.hitmarker = 0.18
	ui.headshot_pop()
	ui.kill_sub.text = "HEADSHOT // CRITICAL ELIMINATION"
	sfx.headshot()
	fx.spawn_burst(cam.global_position + cam_forward() * 8.0, 0xff354f, 30, 8)


func hit_fx(headshot: bool = false) -> void:
	crosshair_feedback("headshot" if headshot else "hit")
	ui.overlay.hitmarker_headshot = headshot
	ui.overlay.hitmarker = 0.18
	sfx.hit(headshot, true)


func start_reload() -> void:
	if knife_mode:
		return
	var w: Dictionary = Defs.WEAPONS[weapon_index]
	if reload_timer > 0.0 or ammo == int(w.mag) or reserve <= 0 or p_hp <= 0.0:
		return
	sfx.reload()
	reload_duration = w.reload
	reload_timer = reload_duration
	ui.reload_bar.modulate.a = 1.0
	ui.reload_fill.size.x = 0
	show_toast("RELOADING")


func update_reload(dt: float) -> void:
	if reload_timer > 0.0:
		reload_timer -= dt
		ui.reload_fill.size.x = 190.0 * clampf(1.0 - reload_timer / reload_duration, 0.0, 1.0)
		if reload_timer <= 0.0:
			var n := mini(int(Defs.WEAPONS[weapon_index].mag) - ammo, reserve)
			ammo += n
			reserve -= n
			weapon_ammo[weapon_index] = ammo
			weapon_reserve[weapon_index] = reserve
			ui.reload_bar.modulate.a = 0.0
			update_weapon_hud()


func bot_damage(dmg: float, attacker_id: Variant = null) -> void:
	if p_invuln > 0.0 or p_hp <= 0.0:
		return
	var reduced := dmg * Defs.SHIELD_DAMAGE_MULTIPLIER if shield_visual > 0.0 else dmg
	p_hp = maxf(0.0, p_hp - reduced)
	if shield_visual > 0.0:
		sfx.shield_impact()
	else:
		sfx.damage()
	low_health = p_hp > 0.0 and p_hp < 28.0
	flash_damage(0.68, 0.11)
	if p_hp <= 0.0:
		reset_bhop()
		wall_kicks_remaining = 0
		clear_crouch_input()
		streak = 0
		ui.streak.text = "0"
		start_killcam(attacker_id, 1.55)
		show_toast("ELIMINATED")
		_death_timer = 1.8


# ================================================================ bots

func update_bots(dt: float) -> void:
	for b in bots:
		var actor: Actor = b.group
		if not b.alive:
			b.respawn -= dt
			if b.respawn <= 0.0:
				b.pos = bot_spawn_position(b.id)
				actor.position = b.pos
				b.vel = Vector3.ZERO
				b.knockback = 0.0
				b.hp = b.max_hp
				b.alive = true
				b.grounded = true
				b.jump_cd = randf_range(0.8, 2)
				b.dash_cd = randf_range(0.8, 1.5)
				actor.visible = true
				if mode == "solo":
					render_scoreboard()
			continue
		var pos: Vector3 = b.pos
		var vel: Vector3 = b.vel
		var to := Vector3(p_pos.x - pos.x, 0, p_pos.z - pos.z)
		var dist := to.length()
		if dist > 0.001:
			to = to.normalized()
		b.think -= dt
		b.strafe_timer -= dt
		b.jump_cd -= dt
		b.dash_cd -= dt
		if b.think <= 0.0:
			b.think = randf_range(0.25, 0.55)
			b.orbit = randf_range(0.75, 1.5)
			if randf() < 0.38:
				b.strafe *= -1.0
		if b.strafe_timer <= 0.0:
			b.strafe_timer = randf_range(0.7, 1.6)
			if randf() < 0.66:
				b.strafe *= -1.0
		var side := Vector3(-to.z, 0, to.x) * float(b.strafe)
		var wish := Vector3.ZERO
		# Close in, then circle-strafe, occasionally disengage before re-entering.
		if dist > (18.0 if b.scout else 15.0):
			wish += to
		elif dist < (7.0 if b.heavy else 9.0):
			wish += to * -0.82
		else:
			wish += to * ((dist - (11.0 if b.heavy else 13.0)) * 0.035)
		wish += side * float(b.orbit)
		if b.scout and dist < 25.0:
			wish += side * float(b.strafe) * 0.35
		if wish.length_squared() > 0.0:
			wish = wish.normalized()
		var move_speed := 6.5 if b.scout else (4.45 if b.heavy else 5.5)
		if b.knockback > 0.0:
			b.knockback = maxf(0.0, b.knockback - dt)
			vel.x *= exp(-0.42 * dt)
			vel.z *= exp(-0.42 * dt)
		elif wish.length_squared() > 0.0:
			var response := 1.0 - exp(-(4.2 if b.grounded else 2.1) * dt)
			vel.x += (wish.x * move_speed - vel.x) * response
			vel.z += (wish.z * move_speed - vel.z) * response
		else:
			var drag := exp(-3.0 * dt)
			vel.x *= drag
			vel.z *= drag
		# Bots jump to break predictable horizontal tracking, then dash in mid-air.
		if b.grounded and b.jump_cd <= 0.0 and dist < 30.0:
			vel.y = randf_range(9.8, 12.6)
			b.grounded = false
			b.jump_cd = randf_range(2.4, 4.4)
			b.dash_cd = randf_range(0.55, 1.25)
			b.lift_used = false
			vel.x += side.x * randf_range(1.8, 3.5) + to.x * randf_range(1.2, 2.8)
			vel.z += side.z * randf_range(1.8, 3.5) + to.z * randf_range(1.2, 2.8)
		if not b.grounded:
			if not b.lift_used and pos.y < 1.25 and dist < 24.0 and randf() < 0.018:
				vel.y = maxf(vel.y, 7.2)
				b.lift_used = true
			if b.dash_cd <= 0.0 and pos.y > 1.1 and dist < 32.0:
				b.dash_cd = randf_range(1.35, 2.25)
				vel.x += to.x * randf_range(4.5, 7.5) + side.x * randf_range(3.5, 6.5)
				vel.z += to.z * randf_range(4.5, 7.5) + side.z * randf_range(3.5, 6.5)
				vel.y = maxf(vel.y, 4.8)
				b.dash_time = 0.34
				fx.spawn_burst(Vector3(pos.x, pos.y + 0.65, pos.z), 0x6eeaff if b.scout else 0xff79bd, 5, 2.8)
		b.dash_time = maxf(0.0, b.dash_time - dt)
		var previous_y := pos.y
		vel.y -= 22.0 * dt
		pos.y += vel.y * dt
		var moved := world.move_actor(pos, vel, dt, 0.48, 1.7)
		pos = moved[0]
		vel = moved[1]
		var floor_y := world.landing_height(pos.x, pos.z, previous_y, pos.y, 0.48)
		if vel.y <= 0.0 and pos.y <= floor_y and previous_y >= floor_y - 0.08:
			pos.y = floor_y
			vel.y = 0.0
			b.grounded = true
			b.lift_used = false
		else:
			b.grounded = false
		b.pos = pos
		b.vel = vel
		actor.position = pos
		var yaw := atan2(p_pos.x - pos.x, p_pos.z - pos.z)
		var speed := Vector2(vel.x, vel.z).length()
		actor.animate(speed, elapsed())
		if b.grounded and speed > 2.0 and dist < 24.0:
			b.step -= dt
			if b.step <= 0.0:
				b.step = clampf(0.54 - speed * 0.027, 0.30, 0.46)
				var cam_right := cam.global_transform.basis.x
				var rel := pos - cam.global_position
				var pan := clampf(rel.dot(cam_right) / maxf(1.0, rel.length()), -1.0, 1.0)
				sfx.footstep(speed, false, 0.9, pan, b.pos, world.footstep_surface(b.pos), cam.global_transform.basis.x)
		else:
			b.step = maxf(0.0, b.step - dt)
		var air := clampf(pos.y / 3.8, 0.0, 1.0)
		var bank := clampf(vel.x * cos(yaw) - vel.z * sin(yaw), -7.0, 7.0)
		actor.left_arm.rotation.x -= air * 0.42
		actor.right_arm.rotation.x -= air * 0.58
		actor.left_arm.rotation.z = -0.04 - air * 0.25
		actor.right_arm.rotation.z = 0.04 + air * 0.32
		actor.left_leg.rotation.x -= air * 0.62
		actor.right_leg.rotation.x -= air * 0.48
		actor.torso.rotation.x += air * 0.11
		actor.torso.rotation.z = clampf(-bank * 0.025, -0.22, 0.22)
		actor.head_rig.rotation.x -= air * 0.035
		actor.rotation_order = EULER_ORDER_XYZ
		actor.rotation = Vector3(0, yaw, clampf(-bank * 0.012, -0.16, 0.16))
		# Bots keep pressure while airborne, with a visible projectile telegraph.
		b.fire_at -= dt
		if dist < 35.0 and b.fire_at <= 0.0:
			b.fire_at = randf_range(0.58 if b.scout else 0.78, 1.05 if b.scout else 1.35)
			var airborne := pos.y > 1.1
			var accuracy := clampf((0.52 if b.scout else 0.47) - dist * 0.009 - (0.12 if airborne else 0.0), 0.16, 0.48)
			var muzzle := Vector3(pos.x, pos.y + 1.38, pos.z)
			var target := Vector3(p_pos.x, p_pos.y + (1.0 if p_crouch else 1.2), p_pos.z)
			fx.tracer(muzzle, target, 0xffb64d if b.elite else 0xff5aab, 0.035, 0.62)
			if randf() < accuracy:
				bot_damage(randf_range(6.0 if b.heavy else 4.0, 9.0 if b.elite else 7.0), "bot-%d" % b.id)


# ================================================================ pickups

func update_pickups(dt: float) -> void:
	for p in world.pickups:
		var g: Node3D = p.group
		g.rotation.y += dt * 1.2
		(p.core as Node3D).rotation.x += dt * 0.8
		(p.ring as Node3D).rotate_object_local(Vector3(0, 0, 1), dt * 0.6)
		if not p.active:
			p.respawn -= dt
			if p.respawn <= 0.0:
				p.active = true
				g.visible = true
			continue
		if Vector2(p_pos.x - p.x, p_pos.z - p.z).length() < 1.8 and p_pos.y < 2.2:
			var type: String = p.type
			sfx.pickup(type)
			if type == "ammo":
				reserve = mini(1200, reserve + 120)
				ammo = mini(int(Defs.WEAPONS[weapon_index].mag), ammo + ceili(int(Defs.WEAPONS[weapon_index].mag) * 0.35))
				show_toast("AMMO CACHE +120")
			elif type == "overdrive":
				overdrive_timer = maxf(overdrive_timer, 7.0)
				if mode == "online":
					if is_host:
						if roster.has(my_id):
							roster[my_id].overdrive = 7.0
					else:
						guest_send({"t": "ability", "a": "overdrive"})
				show_toast("OVERDRIVE // FIRE RATE 1.42X")
			elif type == "speed":
				speed_boost_timer = maxf(speed_boost_timer, Defs.SPEED_BOOST_DURATION)
				if mode == "online":
					if is_host:
						if roster.has(my_id):
							roster[my_id].speedBoost = Defs.SPEED_BOOST_DURATION
					else:
						guest_send({"t": "ability", "a": "speed"})
				show_toast("SPRINT DRIVE // MOVE SPEED 1.5X // 8 SEC")
			elif type == "repair":
				if mode == "solo":
					p_hp = minf(100.0, p_hp + 38.0)
					show_toast("REPAIR CELL +38 HP")
				elif is_host:
					var row: Dictionary = roster.get(my_id, {})
					if not row.is_empty():
						row.hp = minf(100.0, row.hp + 35.0)
						p_hp = row.hp
					broadcast_world()
					show_toast("REPAIR CELL +35 HP")
				elif net.is_open(guest_peer):
					guest_send({"t": "ability", "a": "repair"})
					show_toast("REPAIR REQUEST")
			p.active = false
			p.respawn = 18.0
			g.visible = false
			update_weapon_hud()


# ================================================================ knife & weapon slots

func knife_slash(direction: float = 1.0) -> void:
	if not running or not knife_mode or p_hp <= 0.0 or knife_action_timer > 0.16:
		return
	cancel_dance_emote()
	knife_action_direction = -1.0 if direction < 0.0 else 1.0
	knife_action_timer = 0.42
	sfx.audio()
	sfx.knife_slash(knife_action_direction)
	var origin := cam.global_position
	var aim := cam_forward()
	var at := local_to_world(Vector3(knife_action_direction * 0.24, -0.16, -1.05))
	fx.spawn_burst(at, 0xffd36a if knife_action_direction > 0.0 else 0x68efff, 9, 3.8)
	if mode == "solo":
		var best: Dictionary = {}
		for bot in bots:
			if not bot.alive:
				continue
			var hit := (bot.group as Actor).ray_hit(origin, aim, KNIFE_RANGE)
			if hit.is_empty() or world.line_blocked(origin, aim, hit.dist):
				continue
			if best.is_empty() or hit.dist < best.hit.dist:
				best = {"bot": bot, "hit": hit}
		if not best.is_empty():
			damage_bot(best.bot, KNIFE_DAMAGE, 4)
			fx.weapon_impact_fx(best.hit.point, 0, false, aim)
			sfx.impact_at(best.hit.point, false, false, 0.82)
			hit_fx(false)
			show_toast("MELEE HIT // %d HP LEFT" % roundi(best.bot.hp))
	elif mode == "online":
		melee_seq += 1
		var packet := {"s": melee_seq, "o": [origin.x, origin.y, origin.z], "d": [aim.x, aim.y, aim.z]}
		if is_host:
			host_process_melee(my_id, packet)
		else:
			guest_send({"t": "melee", "s": packet.s, "o": packet.o, "d": packet.d})


func enter_knife_mode() -> void:
	if not running or p_hp <= 0.0 or knife_mode:
		return
	set_sniper_aiming(false)
	knife_mode = true
	mouse_down = false
	pad_fire = false
	semi_fired = false
	fire_timer = 0.0
	for part in wp.gun_parts:
		(part as Node3D).visible = false
	(wp.fx_group as Node3D).visible = false
	(wp.knife_kit as Node3D).visible = true
	update_weapon_hud()
	if ui.knife_btn:
		ui.knife_btn.highlighted = true
		ui.knife_btn.queue_redraw()
	sfx.switch_weapon()
	show_toast("KARAMBIT // MOBILITY +35%")


func select_weapon_slot(slot: int) -> void:
	var next := clampi(slot, 0, Defs.WEAPONS.size())
	if next == 0:
		enter_knife_mode()
		return
	switch_weapon(next - 1)


func cycle_weapon_slot(direction: int) -> void:
	var current := 0 if knife_mode else weapon_index + 1
	select_weapon_slot(clampi(current + signi(direction), 0, Defs.WEAPONS.size()))


func update_weapon_hud() -> void:
	if knife_mode:
		ui.mag.text = "∞"
		ui.reserve.text = "MELEE"
		ui.weapon_name.text = "KARAMBIT // MOBILITY"
		ui.ammo_sub.text = "MELEE ACTION // MOVE SPEED +35%"
		if ui.sniper_btn:
			ui.sniper_btn.text = "KNIFE"
			ui.sniper_btn.highlighted = false
			ui.sniper_btn.queue_redraw()
		return
	var w: Dictionary = Defs.WEAPONS[weapon_index]
	ui.mag.text = str(ammo)
	ui.reserve.text = str(reserve)
	ui.weapon_name.text = w.name
	match weapon_index:
		3:
			ui.ammo_sub.text = "BODY 80%% // HEADSHOT 1-SHOT // %dM" % int(w.range)
		1:
			ui.ammo_sub.text = "9 PELLETS // 85%% MAX HP / SHOT // %dM" % int(w.range)
		0:
			ui.ammo_sub.text = "%d DMG // HEAD 1.2X // %d RPM" % [int(w.damage), int(w.rpm)]
		_:
			ui.ammo_sub.text = "%d DMG // HEAD 1.2X // NOT LETHAL AT FULL HP" % int(w.damage)
	if not sniper_aiming and ui.sniper_btn:
		ui.sniper_btn.text = "AIM"
		ui.sniper_btn.queue_redraw()


func switch_weapon(i: int) -> void:
	if i < 0 or i >= Defs.WEAPONS.size() or reload_timer > 0.0 or p_hp <= 0.0 or (not knife_mode and i == weapon_index):
		return
	set_sniper_aiming(false)
	if not knife_mode:
		weapon_ammo[weapon_index] = ammo
		weapon_reserve[weapon_index] = reserve
	knife_mode = false
	if ui.knife_btn:
		ui.knife_btn.highlighted = false
		ui.knife_btn.queue_redraw()
	sfx.switch_weapon()
	weapon_index = i
	semi_fired = false
	ammo = weapon_ammo[i]
	reserve = weapon_reserve[i]
	fire_timer = 0.0
	weapon_g.scale = Defs.WEAPON_SCALES[i]
	for part in wp.gun_parts:
		(part as Node3D).visible = true
	(wp.knife_kit as Node3D).visible = false
	(wp.sniper_kit as Node3D).visible = i == 3
	(wp.fx_group as Node3D).visible = local_fx.life > 0.0
	(wp.side as StandardMaterial3D).albedo_color = Defs.hexc(Defs.WEAPON_SIDE_COLORS[i])
	(wp.stripe as StandardMaterial3D).albedo_color = Defs.hexc(Defs.WEAPON_STRIPE_COLORS[i])
	update_weapon_hud()
	update_view_weapon_pose(0, p_crouch, 1.0 / 120.0, Vector2(p_vel.x, p_vel.z).length())
	show_toast(str(Defs.WEAPONS[i].name) + " EQUIPPED")


func activate_shield(_from_pickup: bool = false) -> void:
	if p_hp <= 0.0:
		return
	if not _from_pickup and shield_cooldown > 0.0:
		return
	shield_cooldown = Defs.SHIELD_COOLDOWN
	shield_visual = maxf(shield_visual, Defs.SHIELD_DURATION)
	sfx.shield()
	fx.spawn_burst(p_pos + Vector3(0, 1, 0), 0x53dfff, 34, 6)
	if mode == "online":
		if is_host:
			if roster.has(my_id):
				roster[my_id].shield = Defs.SHIELD_DURATION
		else:
			guest_send({"t": "ability", "a": "shield"})
	show_toast("AEGIS SHIELD // 4.0s // 72% DAMAGE BLOCK")


func apply_bot_shock_impulse(bot: Dictionary, origin: Vector3) -> bool:
	var pos: Vector3 = bot.pos
	var dx := pos.x - origin.x
	var dz := pos.z - origin.z
	var dist := sqrt(dx * dx + dz * dz)
	if dist < 0.001:
		dx = sin(bot.id * 2.13)
		dz = cos(bot.id * 2.13)
		dist = maxf(sqrt(dx * dx + dz * dz), 1e-6)
	if dist > 18.0:
		return false
	var falloff := 1.0 - dist / 18.0
	var force := 23.0 + 13.0 * falloff
	var vel: Vector3 = bot.vel
	vel.x += dx / dist * force
	vel.z += dz / dist * force
	vel.y = maxf(vel.y, 18.0 + 8.0 * falloff)
	bot.vel = vel
	bot.knockback = 1.05
	return true


func apply_online_shock_impulse(target: Dictionary, origin: Vector3, from_id: String) -> bool:
	var dx: float = target.x - origin.x
	var dz: float = target.z - origin.z
	var dist := sqrt(dx * dx + dz * dz)
	if dist < 0.001:
		dx = -sin(float(target.get("yaw", 0.0)))
		dz = -cos(float(target.get("yaw", 0.0)))
		dist = maxf(sqrt(dx * dx + dz * dz), 1e-6)
	if dist > 18.0:
		return false
	var falloff := 1.0 - dist / 18.0
	var force := 25.0 + 16.0 * falloff
	var ix := dx / dist * force
	var iz := dz / dist * force
	var vy := 19.0 + 9.0 * falloff
	target.vx = clampf(float(target.get("vx", 0.0)) + ix, -38, 38)
	target.vz = clampf(float(target.get("vz", 0.0)) + iz, -38, 38)
	target.vy = maxf(float(target.get("vy", 0.0)), vy)
	if target.id == "host":
		if p_hp > 0.0:
			p_vel.x = clampf(p_vel.x + ix, -38, 38)
			p_vel.z = clampf(p_vel.z + iz, -38, 38)
			p_vel.y = maxf(p_vel.y, vy)
			p_grounded = false
			p_knockback = 1.05
	else:
		var entry := _entry_by_id(target.id)
		if not entry.is_empty():
			net.send(entry.peer, {"t": "knockback", "dx": ix, "dz": iz, "dy": vy, "from": from_id})
	return true


func activate_shockwave() -> void:
	if p_hp <= 0.0 or shock_cooldown > 0.0:
		return
	shock_cooldown = 3.0
	fx.shockwave_fx(p_pos, 0x5cf4ff)
	sfx.shockwave()
	if mode == "solo":
		for b in bots:
			var bp: Vector3 = b.pos
			if b.alive and Vector2(bp.x - p_pos.x, bp.z - p_pos.z).length() < 18.0:
				apply_bot_shock_impulse(b, p_pos)
	elif is_host:
		if roster.has(my_id):
			roster[my_id].shockCooldown = 3.0
		for row in roster.values():
			if row.id != my_id and row.hp > 0.0:
				apply_online_shock_impulse(row, p_pos, my_id)
		host_broadcast({"t": "abilityFx", "from": my_id, "a": "shock"}, my_id)
		broadcast_world()
	else:
		guest_send({"t": "ability", "a": "shock"})
	show_toast("SHOCKWAVE // KNOCKBACK ONLY")


# ================================================================ HUD

func update_ability_hud() -> void:
	if shield_visual > 0.0:
		ui.set_ability(ui.shield_ab, ui.shield_state, "ACTIVE %.1fs" % shield_visual, true, false)
	else:
		ui.set_ability(ui.shield_ab, ui.shield_state, "%.1fs" % shield_cooldown if shield_cooldown > 0.0 else "READY", false, shield_cooldown > 0.0)
	ui.set_ability(ui.shock_ab, ui.shock_state, "%.1fs" % shock_cooldown if shock_cooldown > 0.0 else "READY", false, shock_cooldown > 0.0)
	var bt := "HOLD %.1fs" % maxf(0.0, 2.0 - air_brake_elapsed) if air_brake_active else ("%.1fs" % air_brake_cooldown if air_brake_cooldown > 0.0 else "READY")
	ui.set_ability(ui.brake_ab, ui.brake_state, bt, air_brake_active, not air_brake_active and air_brake_cooldown > 0.0)


func update_target_vitals() -> void:
	var o := ui.overlay
	var ui_open := ui.pause.visible or ui.hub.visible or ui.match_end.visible
	if not running or game_over or ui_open or p_hp <= 0.0:
		o.vitals_on = false
		return
	var origin := cam.global_position
	var direction := cam_forward().normalized()
	var max_distance := 45.0
	var best := {}
	if mode == "solo":
		for b in bots:
			if not b.alive:
				continue
			var actor: Actor = b.group
			var hit := actor.ray_hit(origin, direction, max_distance)
			if hit.is_empty() or world.line_blocked(origin, direction, hit.dist):
				continue
			if best.is_empty() or hit.dist < best.distance:
				best = {"hp": b.hp, "max": maxf(1.0, b.max_hp), "distance": hit.dist, "position": actor.head_world_position() + Vector3(0, 0.34, 0)}
	else:
		for row in roster.values():
			if row.id == my_id or row.hp <= 0.0:
				continue
			var pos := Vector3(row.x, row.y, row.z)
			var hit := actor_hit_pos(origin, direction, pos, max_distance, bool(row.get("crouch", false)))
			if hit.is_empty() or world.line_blocked(origin, direction, hit.dist):
				continue
			if best.is_empty() or hit.dist < best.distance:
				best = {"hp": row.hp, "max": maxf(1.0, float(row.get("maxHp", 100.0))), "distance": hit.dist, "position": pos + Vector3(0, 1.78 if row.get("crouch", false) else 2.16, 0)}
	if best.is_empty() or cam.is_position_behind(best.position):
		o.vitals_on = false
		return
	var sp := cam.unproject_position(best.position)
	var vp := get_viewport().get_visible_rect().size
	if sp.x < 0 or sp.y < 0 or sp.x > vp.x or sp.y > vp.y:
		o.vitals_on = false
		return
	o.vitals_on = true
	o.vitals_pos = sp
	o.vitals_ratio = clampf(best.hp / best.max, 0.0, 1.0)


func update_hud(dt: float) -> void:
	# Cooldowns tick on every simulation step, not only on throttled HUD refreshes.
	if shield_cooldown > 0.0:
		shield_cooldown = maxf(0.0, shield_cooldown - dt)
	if shock_cooldown > 0.0:
		shock_cooldown = maxf(0.0, shock_cooldown - dt)
	if overdrive_timer > 0.0:
		overdrive_timer = maxf(0.0, overdrive_timer - dt)
	if speed_boost_timer > 0.0:
		speed_boost_timer = maxf(0.0, speed_boost_timer - dt)
	ui.speed_pill.visible = speed_boost_timer > 0.0
	if speed_boost_timer > 0.0:
		ui.speed_state.text = "1.5X %.1fs" % speed_boost_timer
	ui_timer += dt
	if ui_timer < 0.08:
		return
	ui_timer = 0.0
	update_target_vitals()
	var mx := max_hp_local()
	if mode == "solo":
		ui.hp.text = str(ceili(p_hp))
		ui.hpbar.size.x = 160.0 * clampf(p_hp / mx, 0.0, 1.0)
		low_health = p_hp > 0.0 and p_hp < 28.0
		ui.death_overlay.visible = p_hp <= 0.0
	else:
		var row: Dictionary = roster.get(my_id, {})
		if not row.is_empty():
			ui.hp.text = str(ceili(row.hp))
			ui.hpbar.size.x = 160.0 * clampf(row.hp / float(row.get("maxHp", 100.0)), 0.0, 1.0)
			ui.kills.text = "%02d" % int(row.get("kills", 0))
	if knife_mode:
		ui.mag.text = "∞"
		ui.reserve.text = "MELEE"
	else:
		ui.mag.text = str(ammo)
		ui.reserve.text = str(reserve)
	var secs := maxi(0, ceili(match_time))
	ui.timer.text = "%02d:%02d" % [secs / 60, secs % 60]
	update_ability_hud()


func update_effects(dt: float) -> void:
	if fire_timer > 0.0:
		fire_timer = maxf(0.0, fire_timer - dt)
	if knife_action_timer > 0.0:
		knife_action_timer = maxf(0.0, knife_action_timer - dt)
	if jetpack_boost_timer > 0.0:
		jetpack_boost_timer = maxf(0.0, jetpack_boost_timer - dt)
	if jetpack_cooldown > 0.0:
		jetpack_cooldown = maxf(0.0, jetpack_cooldown - dt)
	if jetpack_fx_timer > 0.0:
		jetpack_fx_timer = maxf(0.0, jetpack_fx_timer - dt)
	if jetpack_boost_timer > 0.0:
		jetpack_trail_timer -= dt
		if jetpack_trail_timer <= 0.0:
			jetpack_trail_timer = 0.065
			var f := forward_of(p_yaw)
			fx.spawn_burst(Vector3(p_pos.x - f.x * 0.55, p_pos.y + 0.22, p_pos.z - f.z * 0.55), 0x6deeff, 5, 3.5)
	if local_fx.life > 0.0:
		local_fx.life = maxf(0.0, local_fx.life - dt)
		var k: float = local_fx.life / local_fx.max
		var parts: Array = local_fx.parts
		for i in parts.size():
			var m: StandardMaterial3D = parts[i]
			var c := m.albedo_color
			c.a = k * (0.98 if i == 0 else (0.92 if i == 1 else 0.82))
			m.albedo_color = c
		(local_fx.light as OmniLight3D).light_energy = (2.2 if weapon_index == 1 else (2.5 if weapon_index == 3 else 1.4)) * k
		var g: Node3D = local_fx.group
		g.scale *= 1.0 + dt * 1.8
		if local_fx.life == 0.0:
			g.visible = false
			(local_fx.light as OmniLight3D).light_energy = 0.0
	fx.update(dt)
	for pad in world.jump_pads:
		(pad.ring as Node3D).rotate_object_local(Vector3(0, 0, 1), dt * 0.7)
	update_pickups(dt)


func finish_match(winner: Variant = null, title: String = "MATCH COMPLETE", subtitle: String = "RESULT CONFIRMED") -> void:
	if game_over:
		return
	game_over = true
	match_time = 0.0
	mouse_down = false
	pad_fire = false
	semi_fired = false
	stop_air_brake(true)
	set_sniper_aiming(false)
	var won := winner != null and (str(winner) == my_id or (mode == "solo" and str(winner) == "YOU"))
	ui.kill_pop("VICTORY" if won else (title if title != "" else "MATCH OVER"), subtitle if subtitle != "" else title, false)
	ui.match_title.text = "VICTORY" if won else (title if title != "" else "MATCH COMPLETE")
	ui.match_sub.text = subtitle if subtitle != "" else "RESULT CONFIRMED"
	if mode == "online":
		ui.match_message.text = "このルームは維持されています。ホストが次のラウンドを開始できます。" if is_host else "ルームに接続したままです。ホストが次のラウンドを開始するまで待機してください。"
	else:
		ui.match_message.text = "同じ設定で次のラウンドを開始できます。"
	ui.rematch_btn.disabled = mode == "online" and not is_host
	ui.rematch_btn.text = ("START NEXT ROUND // SAME ROOM" if is_host else "WAITING FOR HOST") if mode == "online" else "PLAY AGAIN"
	ui.match_end.visible = true
	ui.pause.visible = false
	show_toast("VICTORY" if won else (title if title != "" else "MATCH COMPLETE"))
	_release_mouse()
	if mode == "online" and is_host:
		host_broadcast({"t": "matchEnd", "winner": winner, "title": title, "subtitle": subtitle})
		broadcast_world()


# ================================================================ main loop

func simulate(dt: float) -> void:
	if not running or game_over:
		return
	if mode == "solo" and match_paused:
		return
	match_time -= dt
	if match_time <= 0.0:
		match_time = 0.0
		if mode == "solo" or is_host:
			finish_match(null, "MATCH COMPLETE", "TIME LIMIT")
	if game_over:
		return
	var ui_blocked := ui.pause.visible or ui.hub.visible
	if ui_blocked:
		keys.clear()
		mouse_down = false
		pad_fire = false
		pad_move = Vector2.ZERO
		touch_move = Vector2.ZERO
		stop_air_brake(true)
	else:
		poll_gamepad(dt)
	if ui_blocked:
		cancel_dance_emote()
	if emote_timer > 0.0:
		var moving := _key(KEY_W) or _key(KEY_A) or _key(KEY_S) or _key(KEY_D) or _key(KEY_SHIFT) or _key(KEY_SPACE) or mouse_down or pad_fire \
			or pad_move.length() > 0.12 or touch_move.length() > 0.12 or (ui.joy and ui.joy.value.length() > 0.12)
		if moving or p_hp <= 0.0:
			cancel_dance_emote()
		else:
			emote_timer = maxf(0.0, emote_timer - dt)
			if emote_timer == 0.0:
				cancel_dance_emote()
	if mode == "online" and is_host:
		update_online_respawns(dt)
	var t0 := Time.get_ticks_usec() if _perf_on else 0
	update_player(dt)
	var t1 := Time.get_ticks_usec() if _perf_on else 0
	if mode == "solo":
		update_bots(dt)
	var t2 := Time.get_ticks_usec() if _perf_on else 0
	update_reload(dt)
	if (mouse_down or pad_fire) and ammo > 0 and reload_timer <= 0.0 and p_hp > 0.0:
		fire()
	update_effects(dt)
	var t3 := Time.get_ticks_usec() if _perf_on else 0
	update_net(dt)
	update_hud(dt)
	if _perf_on:
		var t4 := Time.get_ticks_usec()
		for pair in [["player", t1 - t0], ["bots", t2 - t1], ["fire_fx", t3 - t2], ["net_hud", t4 - t3]]:
			_perf_us[pair[0]] = int(_perf_us.get(pair[0], 0)) + pair[1]
	var ps := Vector2(p_vel.x, p_vel.z).length()
	if p_hp > 0.0 and p_grounded and ps > 1.25 and not ui_blocked:
		footstep_clock -= dt
		if footstep_clock <= 0.0:
			var sprinting := _key(KEY_SHIFT)
			footstep_clock = 0.62 if p_crouch else (0.29 if sprinting else (0.34 if ps > 5.0 else 0.43))
			sfx.footstep(ps, p_crouch, 1.0, 0.0, p_pos, world.footstep_surface(p_pos), cam.global_transform.basis.x)
	elif ps < 0.8 or not p_grounded:
		footstep_clock = 0.08
	if _death_timer > 0.0:
		_death_timer -= dt
		if _death_timer <= 0.0 and running and mode == "solo":
			respawn_local()
			ui.death_overlay.visible = false


func _physics_process(dt: float) -> void:
	if autotest:
		_autotest_step(dt)
	simulate(Defs.FIXED_DT)


func _process(dt: float) -> void:
	# pointerlockchange
	pointer_locked = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if _was_locked and not pointer_locked:
		set_sniper_aiming(false)
		clear_crouch_input()
		if running and not game_over and not ui.pause.visible and not ui.menu.visible and not ui.match_end.visible:
			ui.pause.visible = true
			match_paused = mode == "solo"
			keys.clear()
			mouse_down = false
			pad_fire = false
			semi_fired = false
	_was_locked = pointer_locked
	if _damage_flash_hold > 0.0:
		_damage_flash_hold -= dt
	else:
		damage_flash = move_toward(damage_flash, 0.0, dt / 0.12)
	var tu := Time.get_ticks_usec() if _perf_on else 0
	ui.tick(dt, damage_flash, low_health and running, shield_visual > 0.0 and running)
	update_fps_counter(dt)
	if mode == "online" and running:
		remote_render()
	if _perf_on:
		_perf_us["ui_tick"] = int(_perf_us.get("ui_tick", 0)) + Time.get_ticks_usec() - tu
		_perf_t += dt
		if _perf_t >= 2.0:
			var parts := []
			for k in _perf_us:
				parts.append("%s=%.2fms" % [k, _perf_us[k] / 1000.0 / maxf(1.0, Engine.get_frames_per_second() * _perf_t)])
			print("[perf] fps=%d draws=%d objects=%d prims=%d proc=%.2fms phys=%.2fms per-frame: %s" % [
				Engine.get_frames_per_second(),
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
				Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
				Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
				" ".join(parts)])
			_perf_us.clear()
			_perf_t = 0.0


var _fps_t := 0.0


## Refreshes the FPS counter four times a second (colour: lime >= 55, amber >= 30, red below).
func update_fps_counter(dt: float) -> void:
	var show := bool(profile.get("showFps", false))
	ui.fps_label.visible = show
	if not show:
		return
	_fps_t -= dt
	if _fps_t > 0.0:
		return
	_fps_t = 0.25
	var fps := Engine.get_frames_per_second()
	ui.fps_label.text = "%d FPS  %.1f MS" % [fps, 1000.0 / maxf(1.0, fps)]
	ui.fps_label.add_theme_color_override("font_color", Color("#c8ff59") if fps >= 55 else (Color("#ffd166") if fps >= 30 else Color("#ff5c7a")))


func pause_game() -> void:
	if not running or game_over:
		return
	cancel_dance_emote()
	stop_air_brake(true)
	clear_crouch_input()
	match_paused = mode == "solo"
	keys.clear()
	mouse_down = false
	pad_fire = false
	pad_move = Vector2.ZERO
	touch_move = Vector2.ZERO
	ui.pause.visible = true
	_was_locked = false
	_release_mouse()


func resume() -> void:
	if running and not game_over:
		match_paused = false
		ui.hub.visible = false
		ui.pause.visible = false
		keys.clear()
		_capture_mouse()
		sfx.audio()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		keys[KEY_E] = false
		keys[KEY_SPACE] = false
		ui.scoreboard_panel.visible = false
		jetpack_pending = false
		if running:
			stop_air_brake(true)
			clear_crouch_input()


# ================================================================ command center

func open_hub(tab: String = "profile") -> void:
	if running and not game_over:
		stop_air_brake(true)
		match_paused = mode == "solo"
		keys.clear()
		mouse_down = false
		pad_fire = false
		pad_move = Vector2.ZERO
		touch_move = Vector2.ZERO
		ui.pause.visible = true
		_was_locked = false
		_release_mouse()
	ui.hub_close.text = "BACK TO PAUSE" if running else "CLOSE ✕"
	ui.hub_notice.visible = running
	ui.hub_notice.text = "ONLINE MATCH CONTINUES WHILE SETTINGS ARE OPEN. LOCAL CONTROLS ARE DISABLED." if mode == "online" and running else "MATCH PAUSED. SETTINGS APPLY WITHOUT RESETTING THE CURRENT ROUND."
	ui.hub.visible = true
	ui.hub.move_to_front()  # above the pause panel when opened from PAUSED
	ui.render_hub(tab)


func close_hub() -> void:
	ui.hub.visible = false
	ui.pause.visible = running and not game_over


func persist_profile() -> void:
	ProfileStore.save_profile(profile)


func set_volume_live(v: float) -> void:
	profile.volume = clampf(v, 0, 100)
	sfx.set_master_volume(profile.volume)


func set_profile_color(c: String) -> void:
	profile.color = c
	persist_profile()
	ui.render_hub("profile")


func save_operative(name_text: String, character: String, skin: String) -> void:
	var n := name_text.strip_edges().substr(0, 16).replace("<", "").replace(">", "")
	profile.name = n if n != "" else "OPERATOR"
	profile.character = character
	profile.bodySkin = skin
	persist_profile()
	ui.render_hub("profile")
	show_toast("OPERATIVE SAVED")


func apply_settings(s: Dictionary) -> void:
	var next_map: String = s.map
	profile.sensitivity = s.sensitivity
	profile.sniperSensitivity = s.sniperSensitivity
	profile.volume = clampf(s.volume, 0, 100)
	profile.quality = s.quality
	profile.fpsLimit = float(s.fpsLimit)
	profile.showFps = bool(s.get("showFps", false))
	profile.selectedMap = next_map
	persist_profile()
	var changed := selected_map != next_map
	if changed:
		selected_map = next_map
		if not running:
			active_map = next_map
			world.build(next_map)
			built_map = next_map
	apply_graphics_settings()
	show_toast("MAP SAVED // NEXT ROUND" if changed and running else "SETTINGS APPLIED")


# ================================================================ scoreboard

func render_scoreboard() -> void:
	var rows := []
	if mode == "solo":
		rows.append({"name": "YOU", "color": Color(profile.color), "kills": kills, "dead": p_hp <= 0.0, "score": "%02d" % kills})
		for b in bots:
			rows.append({"name": ("ELITE BOT %d" if b.elite else "BOT %d") % b.id, "color": Color("#ffb64d") if b.elite else (Color("#55cfff") if b.scout else Color("#ff5368")),
				"kills": 0, "dead": not b.alive, "score": "ELITE" if b.elite else ("OUT" if not b.alive else "AI")})
		var alive := 0
		for b in bots:
			if b.alive:
				alive += 1
		rows.sort_custom(func(a: Dictionary, c: Dictionary) -> bool: return int(a.kills) > int(c.kills))
		ui.render_scoreboard(rows, "%d/%d BOT" % [alive, bots.size()])
		return
	for row in roster.values():
		var n := 0 if row.id == "host" else mini(5, Defs.player_slot(row.id) if Defs.player_slot(row.id) > 0 else 1)
		var col := Color(str(row.get("color", ""))) if str(row.get("color", "")).begins_with("#") else Defs.hexc(Defs.PLAYER_PALETTE[n % 6])
		rows.append({"name": "YOU" if row.id == my_id else str(row.get("name", Defs.player_name(row.id))), "color": col, "kills": int(row.get("kills", 0)),
			"dead": float(row.get("hp", 0.0)) <= 0.0, "score": "AI" if false else ("OUT" if float(row.get("hp", 0.0)) <= 0.0 else "AI")})
	rows.sort_custom(func(a: Dictionary, c: Dictionary) -> bool: return int(a.kills) > int(c.kills))
	ui.render_scoreboard(rows, "%d/6" % maxi(1, rows.size()))


# ================================================================ online

func set_net_status(s: String) -> void:
	ui.net_status.text = s


func guest_send(packet: Dictionary) -> void:
	if guest_peer != "" and net.is_open(guest_peer):
		net.send(guest_peer, packet)


func _entry_by_id(id: String) -> Dictionary:
	for e in host_connections.values():
		if e.id == id:
			return e
	return {}


static func _is_safe_int(v: Variant) -> bool:
	return (v is float or v is int) and is_finite(float(v)) and float(v) == floorf(float(v)) and absf(float(v)) < 9007199254740991.0


static func _num(v: Variant, fallback: float = 0.0) -> float:
	return float(v) if (v is float or v is int) and is_finite(float(v)) else fallback


func close_peer() -> void:
	net.destroy()
	host_connections.clear()
	pending_peers.clear()
	for rec in remote_players.values():
		(rec.avatar as Node).queue_free()
	remote_players.clear()
	guest_peer = ""
	room_code = ""
	roster.clear()
	my_id = "host"
	last_world_seq = 0


func on_host() -> void:
	sfx.audio()
	if not net.available():
		set_net_status("PeerJSを読み込めません。CDN接続を確認してください。")
		return
	close_peer()
	is_host = true
	my_id = "host"
	var chars := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
	room_code = ""
	for i in 6:
		room_code += chars[randi() % chars.length()]
	set_net_status("ROOM %s を作成中... 最大6人" % room_code)
	net.host(room_code)


func on_join(raw: String) -> void:
	sfx.audio()
	var code := raw.strip_edges().to_upper()
	var re := RegEx.create_from_string("^[A-Z0-9]{6}$")
	if re.search(code) == null:
		set_net_status("6文字のルームコードを入力してください。")
		return
	if not net.available():
		set_net_status("PeerJSを読み込めません。CDN接続を確認してください。")
		return
	close_peer()
	is_host = false
	set_net_status("ROOM %s に接続中..." % code)
	net.join(code)


func _on_net_event(e: Dictionary) -> void:
	var kind: String = e.get("e", "")
	var peer: String = str(e.get("id", ""))
	if is_host:
		match kind:
			"open":
				# Start playing right away; guests drop into the running match as they join.
				if not running or mode != "online":
					start_game("online")
				ui.room_label.text = "ROOM " + room_code
				set_net_status("ROOM CODE: %s // 参加者を待っています 1/6" % room_code)
				show_toast("ROOM %s CREATED" % room_code)
			"incoming":
				if host_connections.size() + pending_peers.size() >= Defs.PLAYER_LIMIT - 1:
					pending_peers[peer] = "reject"
				else:
					pending_peers[peer] = "ok"
			"conn_open":
				_host_conn_open(peer)
			"data":
				var entry: Dictionary = host_connections.get(peer, {})
				if not entry.is_empty() and e.get("d") is Dictionary:
					handle_host_packet(entry, e.d)
			"conn_close":
				_host_conn_close(peer)
			"conn_error":
				set_net_status("通信エラー: " + str(e.get("err", "")))
			"error":
				set_net_status("接続エラー: " + str(e.get("type", "")))
	else:
		match kind:
			"open":
				pass
			"conn_open":
				guest_peer = peer
				set_net_status("ルームに接続。ホストから参加情報を受信中...")
			"data":
				if e.get("d") is Dictionary:
					on_guest_data(e.d)
			"conn_close":
				if running and mode == "online":
					show_toast("HOST CONNECTION LOST")
					ui.ping.text = "--"
			"conn_error":
				set_net_status("通信エラー: " + str(e.get("err", "")))
			"error":
				set_net_status("接続エラー: %s。コードを確認してください。" % str(e.get("type", "")))


func _host_conn_open(peer: String) -> void:
	var verdict: String = pending_peers.get(peer, "ok")
	pending_peers.erase(peer)
	if verdict == "reject":
		net.send(peer, {"t": "reject", "reason": "ROOM_FULL"})
		get_tree().create_timer(0.12).timeout.connect(func() -> void: net.close(peer))
		return
	var occupied := {}
	for en in host_connections.values():
		occupied[en.id] = true
	var slot := 1
	while occupied.has("p%d" % slot) and slot < Defs.PLAYER_LIMIT:
		slot += 1
	var id := "p%d" % slot
	var entry := {"id": id, "peer": peer, "state_seq": -1.0, "last_shot_at": 0.0, "last_state_at": 0.0,
		"shot_tokens": 2.5, "shot_token_at": clock_now(), "rtt_ms": 100.0, "ping_id": null, "ping_at": 0.0}
	host_connections[peer] = entry
	if not running or mode != "online":
		is_host = true
		my_id = "host"
		start_game("online")
	var row := make_player_row(id)
	roster[id] = row
	record_player_history(row)
	ensure_remote_player(id, row)
	net.send(peer, {"t": "welcome", "id": id, "players": serialize_world(), "map": active_map})
	if game_over:
		net.send(peer, {"t": "matchEnd", "winner": null, "title": "MATCH COMPLETE", "subtitle": "WAITING FOR NEXT ROUND"})
	set_net_status("ROOM %s // %d/6 OPERATORS" % [room_code, host_connections.size() + 1])
	ui.room_label.text = "ROOM " + room_code
	show_toast(id.to_upper() + " JOINED")
	broadcast_world()


func _host_conn_close(peer: String) -> void:
	pending_peers.erase(peer)
	var entry: Dictionary = host_connections.get(peer, {})
	if entry.is_empty():
		return
	host_connections.erase(peer)
	roster.erase(entry.id)
	if remote_players.has(entry.id):
		(remote_players[entry.id].avatar as Node).queue_free()
		remote_players.erase(entry.id)
	set_net_status("PLAYER LEFT // %d/6" % (host_connections.size() + 1))
	ui.room_label.text = "ROOM %s // %d/6" % [room_code, host_connections.size() + 1]
	broadcast_world()
	render_scoreboard()


func sync_host_local_row() -> void:
	var row: Dictionary = roster.get("host", {})
	if row.is_empty():
		return
	row.x = p_pos.x
	row.y = p_pos.y
	row.z = p_pos.z
	row.yaw = p_yaw
	row.pitch = p_pitch
	row.crouch = p_crouch
	row.emote = emote_timer > 0.0
	row.vx = p_vel.x
	row.vy = p_vel.y
	row.vz = p_vel.z
	row.airBrake = air_brake_active
	row.hp = p_hp
	row.shield = maxf(float(row.get("shield", 0.0)), shield_visual if shield_visual > 0.0 else 0.0)
	row.overdrive = overdrive_timer
	row.speedBoost = speed_boost_timer
	record_player_history(row)


func ensure_remote_player(id: String, row: Dictionary = {}) -> Dictionary:
	if id == my_id:
		return {}
	var rec: Dictionary = remote_players.get(id, {})
	if not rec.is_empty() and not row.is_empty():
		var key := "%s|%s|%s" % [row.get("color", ""), row.get("character", "vanguard"), row.get("bodySkin", "standard")]
		if rec.cosmetic != key:
			(rec.avatar as Node).queue_free()
			remote_players.erase(id)
			rec = {}
	if not rec.is_empty():
		return rec
	var idx := 0 if id == "host" else mini(5, Defs.player_slot(id) if Defs.player_slot(id) > 0 else 1)
	var color: int = Defs.PLAYER_PALETTE[idx % 6]
	if str(row.get("color", "")).begins_with("#"):
		color = Defs.css_to_int(str(row.color))
	var avatar := Actor.new()
	add_child(avatar)
	avatar.build(color, 0xe8fdff, str(row.get("character", "vanguard")), str(row.get("bodySkin", "standard")))
	avatar.add_outline(0xff5368)
	rec = {"id": id, "avatar": avatar, "shield_active": false, "samples": [], "state": row if not row.is_empty() else make_player_row(id),
		"cosmetic": "%s|%s|%s" % [row.get("color", ""), row.get("character", "vanguard"), row.get("bodySkin", "standard")], "next_step": 0.0}
	remote_players[id] = rec
	return rec


func push_remote_state(row: Dictionary) -> void:
	if row.is_empty() or row.id == my_id:
		return
	var rec := ensure_remote_player(row.id, row)
	if rec.is_empty():
		return
	rec.state = row.duplicate()
	var sample := row.duplicate()
	sample.at = clock_now()
	(rec.samples as Array).append(sample)
	if (rec.samples as Array).size() > 8:
		(rec.samples as Array).pop_front()


func update_local_authoritative(row: Dictionary) -> void:
	if row.is_empty():
		return
	var old := p_hp
	p_hp = _num(row.get("hp"), p_hp)
	shield_visual = maxf(0.0, _num(row.get("shield")))
	if row.has("shockCooldown") and mode == "online":
		shock_cooldown = maxf(0.0, _num(row.shockCooldown))
	kills = int(_num(row.get("kills")))
	streak = int(_num(row.get("streak")))
	overdrive_timer = _num(row.get("overdrive"))
	speed_boost_timer = _num(row.get("speedBoost"))
	ui.streak.text = str(streak)
	if old > 0.0 and p_hp <= 0.0:
		cancel_dance_emote()
		reset_bhop()
		clear_crouch_input()
		low_health = false
		p_vel = Vector3.ZERO
		p_knockback = 0.0
		ui.death_overlay.visible = true
		flash_damage(0.9, 0.18)
		sfx.explosion(0.75)
		start_killcam(row.get("lastAttacker"), 2.3)
		show_toast("ELIMINATED")
	if old <= 0.0 and p_hp > 0.0:
		end_killcam()
		reset_bhop()
		wall_kicks_remaining = 0
		p_crouch = false
		p_eye = 1.65
		update_crouch_hud()
		low_health = false
		p_pos = Vector3(_num(row.get("x")), _num(row.get("y")), _num(row.get("z")))
		p_vel = Vector3.ZERO
		p_knockback = 0.0
		p_yaw = _num(row.get("yaw"))
		p_pitch = 0.0
		ui.death_overlay.visible = false
		show_toast("REDEPLOYED")
		fx.spawn_burst(p_pos + Vector3(0, 1, 0), 0x70f5ff, 30, 8)
		sfx.shield()
	ui.hp.text = str(ceili(p_hp))
	ui.hpbar.size.x = 160.0 * clampf(p_hp / max_hp_local(), 0.0, 1.0)
	low_health = p_hp > 0.0 and p_hp < 28.0
	ui.kills.text = "%02d" % kills
	ui.death_overlay.visible = p_hp <= 0.0


func update_online_hud() -> void:
	var row: Dictionary = roster.get(my_id, {})
	if not row.is_empty():
		update_local_authoritative(row)
		var k := int(_num(row.get("kills")))
		if k > last_hud_kills:
			var st := int(_num(row.get("streak")))
			kill_celebration(st if st > 0 else k - last_hud_kills)
			if _num(row.get("overdrive")) > 0.0:
				overdrive_timer = _num(row.overdrive)
				show_toast("KILL STREAK // OVERDRIVE")
			last_hud_kills = k
	render_scoreboard()
	for id in remote_players:
		var r: Dictionary = roster.get(id, remote_players[id].state)
		(remote_players[id].avatar as Node3D).visible = not r.is_empty() and _num(r.get("hp")) > 0.0


func host_broadcast(packet: Dictionary, except_id: String = "") -> void:
	for entry in host_connections.values():
		if entry.id == except_id:
			continue
		net.send(entry.peer, packet)


func serialize_world() -> Array:
	var out := []
	for r in roster.values():
		out.append(r.duplicate())
	return out


func broadcast_world() -> void:
	if not is_host:
		return
	sync_host_local_row()
	var all := serialize_world()
	for entry in host_connections.values():
		var self_row: Variant = null
		var others := []
		for r in all:
			if r.id == entry.id:
				self_row = r
			else:
				others.append(r)
		world_seq += 1
		# Snapshots are superseded by the next one, so skip a congested channel.
		net.send(entry.peer, {"t": "world", "q": world_seq, "time": match_time, "players": others, "self": self_row, "ts": Time.get_unix_time_from_system() * 1000.0}, true)
	var now := clock_now()
	if now - last_host_hud_at > 180.0:
		last_host_hud_at = now
		update_online_hud()


func damage_online_player(target_id: String, damage: float, attacker_id: String, is_headshot: bool = false, weapon_id: int = 0) -> bool:
	if not is_host or damage <= 0.0:
		return false
	var target: Dictionary = roster.get(target_id, {})
	var attacker: Dictionary = roster.get(attacker_id, {})
	if target.is_empty() or target.hp <= 0.0:
		return false
	var shielded: bool = target.get("shield", 0.0) > 0.0
	var lethal_head := weapon_id == 3 and is_headshot
	var shield_applied := shielded and not lethal_head
	var base_damage := float(target.get("maxHp", 100.0)) * 0.8 if weapon_id == 3 and not is_headshot else damage
	var shield_factor := 0.68 if weapon_id == 4 else Defs.SHIELD_DAMAGE_MULTIPLIER
	var final_damage: float = target.hp if lethal_head else base_damage * (shield_factor if shield_applied else 1.0)
	target.hp = maxf(0.0, target.hp - final_damage)
	if shield_applied:
		sfx.shield_impact()
	if attacker_id == my_id:
		total_damage += final_damage
		ui.damage_stat.text = str(roundi(total_damage))
	var crouch: bool = target.get("crouch", false)
	var impact := Vector3(target.x, target.y + ((1.2 if crouch else 1.78) if is_headshot else (0.69 if crouch else 1.05)), target.z)
	fx.weapon_impact_fx(impact, weapon_id, is_headshot, cam_forward())
	sfx.impact_at(impact, is_headshot, shield_applied, 0.52)
	if shielded:
		fx.spawn_burst(impact, 0x55eaff, 10, 4.2)
	if target.hp <= 0.0:
		target.respawn = 2.6
		target.streak = 0
		target.lastAttacker = attacker_id
		target.emote = false
		if not attacker.is_empty():
			attacker.kills = int(_num(attacker.get("kills"))) + 1
			attacker.score = int(_num(attacker.get("score"))) + 1
			attacker.streak = int(_num(attacker.get("streak"))) + 1
			if attacker.streak % 3 == 0:
				attacker.overdrive = 6.0
			if attacker.streak >= 5 and attacker.streak % 5 == 0:
				var nm := str(attacker.get("name", Defs.player_name(attacker_id)))
				show_kill_streak_announcement(nm, attacker.streak)
				host_broadcast({"t": "killStreak", "name": nm, "streak": attacker.streak})
		var death_pos := Vector3(target.x, target.y + 1.1, target.z)
		fx.spawn_burst(death_pos, 0xff4c9a, 52, 15)
		fx.spawn_death_burst(death_pos, 0xff4c9a, 36, 18)
		sfx.explosion(1.35)
		feed_kill(str(attacker.get("name", Defs.player_name(attacker_id))), str(target.get("name", Defs.player_name(target_id))), weapon_id)
		if attacker_id == my_id and not attacker.is_empty():
			streak = attacker.streak
			ui.streak.text = str(streak)
			if streak % 3 == 0:
				overdrive_timer = 6.0
				show_toast("KILL STREAK // OVERDRIVE")
		if target_id == my_id:
			start_killcam(attacker_id, 2.3)
			show_toast("ELIMINATED")
	if target_id == "host":
		p_hp = target.hp
		if target_id == my_id:
			flash_damage(0.68, 0.13)
			sfx.damage()
	host_broadcast({"t": "combatFx", "target": target_id, "attacker": attacker_id, "x": target.x, "y": target.y, "z": target.z,
		"point": [impact.x, impact.y, impact.z], "dead": target.hp <= 0.0, "head": is_headshot, "shield": shield_applied, "melee": weapon_id == 4, "weapon": weapon_id})
	update_online_hud()
	return target.hp <= 0.0


## Host-authoritative knife hit: rewound poses, a short ray and the cover check.
func host_process_melee(from_id: String, p: Dictionary) -> bool:
	if not is_host or not _is_safe_int(p.get("s")) or float(p.s) < 0.0:
		return false
	var shooter: Dictionary = roster.get(from_id, {})
	if shooter.is_empty() or shooter.hp <= 0.0:
		return false
	var entry := _entry_by_id(from_id)
	var now := clock_now()
	if not entry.is_empty():
		if float(p.s) <= float(entry.get("last_melee_seq", -1.0)) or now - float(entry.get("last_melee_at", 0.0)) < 255.0:
			return false
		entry.last_melee_seq = float(p.s)
		entry.last_melee_at = now
	var pose := sample_player_history(from_id, now - Defs.INTERP_DELAY, shooter)
	var yaw_v: Variant = pose.get("yaw")
	var expected_yaw := float(yaw_v) if (yaw_v is float or yaw_v is int) else _num(shooter.get("yaw"))
	var pitch := clampf(_num(shooter.get("pitch")), -1.25, 1.25)
	var expected_dir := Vector3(-sin(expected_yaw) * cos(pitch), sin(pitch), -cos(expected_yaw) * cos(pitch)).normalized()
	var direction := expected_dir
	var d_raw: Variant = p.get("d")
	if d_raw is Array and d_raw.size() == 3 and _all_finite(d_raw):
		var reported_dir := Vector3(d_raw[0], d_raw[1], d_raw[2])
		if reported_dir.length_squared() > 0.5:
			reported_dir = reported_dir.normalized()
			var flat_a := Vector3(expected_dir.x, 0, expected_dir.z).normalized()
			var flat_b := Vector3(reported_dir.x, 0, reported_dir.z).normalized()
			if flat_a.dot(flat_b) > 0.38:
				direction = reported_dir
	var px := _num(pose.get("x"))
	var py := _num(pose.get("y"))
	var pz := _num(pose.get("z"))
	var origin := Vector3(px, py + (1.04 if bool(pose.get("crouch", false)) else 1.65), pz)
	var o_raw: Variant = p.get("o")
	if o_raw is Array and o_raw.size() == 3 and _all_finite(o_raw):
		var reported := Vector3(o_raw[0], o_raw[1], o_raw[2])
		# Allow the legitimate position delta a fast player accumulates between the guest
		# snapshot and the host's rewind timestamp.
		var speed := Vector2(_num(shooter.get("vx")), _num(shooter.get("vz"))).length()
		var vertical_speed := absf(_num(shooter.get("vy")))
		var lag_seconds := clampf((Defs.INTERP_DELAY + float(entry.get("rtt_ms", 0.0)) * 0.5) / 1000.0, 0.035, 0.22)
		var h_tol := clampf(1.15 + speed * lag_seconds, 1.35, 4.4)
		var v_tol := clampf(1.25 + vertical_speed * lag_seconds, 1.4, 4.0)
		if Vector2(reported.x - px, reported.z - pz).length() <= h_tol and absf(reported.y - origin.y) <= v_tol and reported.y >= 0.0 and reported.y < 30.0:
			origin = reported
	var best: Dictionary = {}
	for target in roster.values():
		if target.id == from_id or target.hp <= 0.0:
			continue
		var target_pose := sample_player_history(str(target.id), now - Defs.INTERP_DELAY, target)
		var actor := get_online_hit_actor(target, target_pose)
		if actor == null:
			continue
		var hit := actor.ray_hit(origin, direction, KNIFE_RANGE)
		if hit.is_empty() or world.line_blocked(origin, direction, hit.dist):
			continue
		if best.is_empty() or hit.dist < best.hit.dist:
			best = {"target": target, "hit": hit}
	if best.is_empty():
		return false
	var killed := damage_online_player(str(best.target.id), KNIFE_DAMAGE, from_id, false, 4)
	if from_id == my_id:
		hit_fx(false)
	if not entry.is_empty():
		net.send(entry.peer, {"t": "meleeConfirm", "hit": true, "killed": killed, "damage": KNIFE_DAMAGE, "s": p.s})
	return true


func _all_finite(a: Array) -> bool:
	for v in a:
		if not (v is float or v is int) or is_nan(float(v)) or is_inf(float(v)):
			return false
	return true


func host_process_shot(from_id: String, p: Dictionary) -> bool:
	if not is_host or not _is_safe_int(p.get("s")) or float(p.s) < 0.0 or not _is_safe_int(p.get("w")):
		return false
	var wi := int(p.w)
	if wi < 0 or wi >= Defs.WEAPONS.size():
		return false
	var d_raw: Variant = p.get("d")
	if not (d_raw is Array) or (d_raw as Array).size() != int(Defs.WEAPONS[wi].pellets):
		return false
	for v in d_raw:
		if not (v is Array) or (v as Array).size() != 3:
			return false
		for n in v:
			if not ((n is float or n is int) and is_finite(float(n))):
				return false
	var shooter: Dictionary = roster.get(from_id, {})
	if shooter.is_empty() or shooter.hp <= 0.0:
		return false
	var entry := _entry_by_id(from_id)
	var now := clock_now()
	# Token bucket tolerates packet bunching from normal WebRTC jitter while preserving each
	# weapon's long-term fire rate.
	if not entry.is_empty():
		var rpm := float(Defs.WEAPONS[wi].rpm) * (1.42 if _num(shooter.get("overdrive")) > 0.0 else 1.0)
		var elapsed := maxf(0.0, now - float(entry.get("shot_token_at", now))) / 1000.0
		entry.shot_tokens = minf(3.0, float(entry.get("shot_tokens", 2.5)) + elapsed * rpm / 60.0)
		entry.shot_token_at = now
		if entry.shot_tokens < 1.0:
			return false
		entry.shot_tokens -= 1.0
		entry.last_shot_at = now
	var weapon: Dictionary = Defs.WEAPONS[wi]
	var rtt_ms := clampf(float(entry.get("rtt_ms", 100.0)), 25.0, 500.0) if not entry.is_empty() else 0.0
	# A guest sees a host-delayed snapshot and its shot then travels back to the host:
	# rewind by the measured round trip plus the interpolation buffer.
	var network_rewind_ms := clampf(rtt_ms, 25.0, 280.0) if not entry.is_empty() else 0.0
	var shot_at := now - (Defs.INTERP_DELAY + network_rewind_ms)
	var crouch: bool = shooter.get("crouch", false)
	var origin := Vector3(shooter.x, shooter.y + (1.04 if crouch else 1.65), shooter.z)
	var o_raw: Variant = p.get("o")
	if o_raw is Array and (o_raw as Array).size() == 3:
		var ok := true
		for n in o_raw:
			ok = ok and (n is float or n is int) and is_finite(float(n))
		if ok:
			var reported := Vector3(o_raw[0], o_raw[1], o_raw[2])
			var horiz := Vector2(reported.x - shooter.x, reported.z - shooter.z).length()
			var vert: float = reported.y - shooter.y
			# Accept a plausible camera position; tolerance grows with speed and state age.
			var h_speed := Vector2(_num(shooter.get("vx")), _num(shooter.get("vz"))).length()
			var v_speed := absf(_num(shooter.get("vy")))
			var state_age := clampf((network_rewind_ms + 55.0) / 1000.0, 0.055, 0.42)
			var h_tol := 1.7 + h_speed * state_age
			var v_tol := 1.8 + v_speed * state_age
			var lim := 50.0 * world.stage_scale
			var inside := absf(reported.x) <= lim and absf(reported.z) <= lim and reported.y >= 0.0 and reported.y <= 36.0
			if inside and horiz <= h_tol and vert >= -v_tol and vert <= 1.9 + v_tol:
				origin = reported
	var any_hit := false
	var any_head := false
	var any_headshot_kill := false
	var any_kill := false
	var total_hit := 0.0
	for target in roster.values():
		if target.id == from_id or target.hp <= 0.0:
			continue
		var pose := sample_player_history(str(target.id), shot_at, target)
		var actor := get_online_hit_actor(target, pose)
		var total := 0.0
		var head := false
		# Match the visible animated player mesh at the rewound pose. Infinite penetration remains intentional.
		for raw in d_raw:
			var dir := Vector3(raw[0], raw[1], raw[2])
			if dir.length_squared() < 1e-8:
				continue
			dir = dir.normalized()
			var h: Dictionary
			if actor:
				h = actor.ray_hit(origin, dir, float(weapon.range))
			else:
				h = actor_hit_pos(origin, dir, Vector3(_num(pose.get("x")), _num(pose.get("y")), _num(pose.get("z"))), float(weapon.range), bool(pose.get("crouch", false)))
			if not h.is_empty():
				total += Defs.calculate_weapon_damage(wi, h.head, h.dist, float(target.get("maxHp", 100.0)))
				head = head or h.head
		if total > 0.0:
			total = Defs.cap_non_sniper_shot_damage(total, wi, float(target.get("maxHp", 100.0)))
			any_hit = true
			any_head = any_head or head
			total_hit += total
			var killed := damage_online_player(target.id, total, from_id, head, wi)
			any_kill = any_kill or killed
			any_headshot_kill = any_headshot_kill or (wi == 3 and head and killed)
	if from_id == my_id and any_hit:
		if any_headshot_kill:
			headshot_fx()
		else:
			hit_fx(any_head)
	if not entry.is_empty() and any_hit:
		net.send(entry.peer, {"t": "hitConfirm", "s": p.s, "hit": true, "head": any_head, "headshotKill": any_headshot_kill, "killed": any_kill, "damage": roundi(total_hit)})
	return true


## Host-side pose history for lag compensation (one sample per ~18 ms, ~850 ms window).
func record_player_history(row: Dictionary, at: float = -1.0) -> void:
	if row.is_empty() or not row.has("id"):
		return
	if at < 0.0:
		at = clock_now()
	var id := str(row.id)
	if not player_histories.has(id):
		player_histories[id] = []
	var samples: Array = player_histories[id]
	if not samples.is_empty() and at - float(samples[-1].at) < 18.0:
		return
	samples.append({"at": at, "x": _num(row.get("x")), "y": _num(row.get("y")), "z": _num(row.get("z")),
		"yaw": _num(row.get("yaw")), "crouch": bool(row.get("crouch", false)), "emote": bool(row.get("emote", false))})
	while samples.size() > 2 and at - float(samples[0].at) > 850.0:
		samples.pop_front()
	while samples.size() > 48:
		samples.pop_front()


func sample_player_history(id: String, at: float, fallback: Dictionary) -> Dictionary:
	var samples: Array = player_histories.get(id, [])
	if samples.is_empty():
		return fallback
	if at <= float(samples[0].at):
		return samples[0]
	for i in range(1, samples.size()):
		var b: Dictionary = samples[i]
		var a: Dictionary = samples[i - 1]
		if at <= float(b.at):
			var t := clampf((at - float(a.at)) / maxf(1.0, float(b.at) - float(a.at)), 0.0, 1.0)
			return {"x": lerpf(a.x, b.x, t), "y": lerpf(a.y, b.y, t), "z": lerpf(a.z, b.z, t),
				"yaw": lerp_angle_js(a.yaw, b.yaw, t), "crouch": a.crouch if t < 0.5 else b.crouch, "emote": a.emote if t < 0.5 else b.emote}
	return samples[-1]


## Pose the rig that represents this player at the rewound pose so hits match the visible mesh.
## Remote avatars are re-placed by remote_render() on the next frame.
func get_online_hit_actor(row: Dictionary, pose: Dictionary) -> Actor:
	var actor: Actor = null
	if row.id == "host":
		if host_hit_proxy == null:
			host_hit_proxy = Actor.new()
			add_child(host_hit_proxy)
			host_hit_proxy.build(Defs.css_to_int(str(profile.get("color", "#39dfff"))), 0xe8fdff, str(profile.get("character", "vanguard")), str(profile.get("bodySkin", "standard")))
			host_hit_proxy.visible = false
		actor = host_hit_proxy
	else:
		var rec := ensure_remote_player(str(row.id), row)
		if not rec.is_empty():
			actor = rec.avatar
	if actor == null:
		return null
	actor.position = Vector3(_num(pose.get("x")), _num(pose.get("y")), _num(pose.get("z")))
	var yaw: Variant = pose.get("yaw")
	actor.rotation = Vector3(0, (float(yaw) if (yaw is float or yaw is int) else _num(row.get("yaw"))) + PI, 0)
	actor.scale = Vector3(1, 0.68 if bool(pose.get("crouch", false)) else 1.0, 1)
	actor.animate(Vector2(_num(row.get("vx")), _num(row.get("vz"))).length(), elapsed(), bool(pose.get("emote", false)))
	return actor


func broadcast_shot_fx(from_id: String, p: Dictionary) -> void:
	host_broadcast({"t": "fx", "from": from_id, "s": p.s, "w": p.w, "d": p.d})


func send_shot(dirs: Array[Vector3], w: int, origin: Vector3) -> void:
	if guest_peer == "" or not net.is_open(guest_peer):
		return
	shot_seq += 1
	net.send(guest_peer, {"t": "shot", "s": shot_seq, "w": w, "o": [origin.x, origin.y, origin.z], "d": _dirs_json(dirs)})


func show_remote_shot(p: Dictionary) -> void:
	var rec: Dictionary = remote_players.get(str(p.get("from", "")), {})
	if rec.is_empty() or not (rec.avatar as Node3D).visible or not (p.get("d") is Array) or (p.d as Array).is_empty():
		return
	var raw: Variant = p.d[0]
	if not (raw is Array) or (raw as Array).size() != 3:
		return
	var dir := Vector3(_num(raw[0]), _num(raw[1]), _num(raw[2]))
	if dir.length_squared() < 1e-8:
		return
	dir = dir.normalized()
	var wi := int(_num(p.get("w")))
	var avatar: Actor = rec.avatar
	var muzzle := avatar.global_transform * Vector3(0.47, 1.27, 0.49)
	var w: Dictionary = Defs.WEAPONS[wi] if wi >= 0 and wi < 4 else Defs.WEAPONS[0]
	var colors := [0x7deaff, 0xff984b, 0x7deaff, 0xffd777]
	var color: int = colors[wi] if wi >= 0 and wi < 4 else colors[0]
	fx.show_remote_flash(muzzle, dir, wi)
	fx.tracer(muzzle + dir * 0.28, muzzle + dir * minf(48.0 if wi == 3 else 13.0, float(w.range)), color, 0.12 if wi == 3 else 0.05, 0.92 if wi == 3 else 0.76)
	var side := Vector3(-dir.z, randf_range(-0.22, 0.22), dir.x).normalized()
	fx.tracer(muzzle, muzzle + (dir + side * 0.12).normalized() * randf_range(2, 3.5), 0xffe3a2, 0.035, 0.62)
	fx.spawn_burst(muzzle, color, 10 if wi == 1 else (18 if wi == 3 else 7), 4.2 if wi == 1 else (7.0 if wi == 3 else 3.1))
	sfx.remote_shot(str(p.from), wi, cam.global_position.distance_to(avatar.global_position))


func receive_remote_shot_fx(p: Dictionary) -> void:
	if not _is_safe_int(p.get("s")) or str(p.get("from", "")) == "" or not _is_safe_int(p.get("w")) or int(p.w) < 0 or int(p.w) >= 4 or not (p.get("d") is Array):
		return
	var key := "%s:%d" % [p.from, int(p.s)]
	if seen_remote_fx.has(key):
		return
	seen_remote_fx[key] = true
	if seen_remote_fx.size() > 1024:
		seen_remote_fx.erase(seen_remote_fx.keys()[0])
	show_remote_shot(p)


func update_online_respawns(dt: float) -> void:
	if not is_host or mode != "online":
		return
	var changed := false
	for row in roster.values():
		for k in ["shield", "overdrive", "speedBoost", "repairLock", "shockCooldown"]:
			if _num(row.get(k)) > 0.0:
				row[k] = maxf(0.0, _num(row[k]) - dt)
		if row.hp <= 0.0 and _num(row.get("respawn")) > 0.0:
			row.respawn = maxf(0.0, row.respawn - dt)
			if row.respawn == 0.0:
				var sp := spawn_point(row.id)
				row.x = sp.x
				row.y = 0.0
				row.z = sp.z
				row.yaw = sp.yaw
				row.vx = 0.0
				row.vy = 0.0
				row.vz = 0.0
				row.hp = float(row.get("maxHp", 100.0))
				row.shield = 0.0
				row.speedBoost = 0.0
				row.crouch = false
				if row.id == "host":
					p_crouch = false
					p_eye = 1.65
					update_crouch_hud()
				changed = true
	if changed:
		update_online_hud()


func host_ability(from_id: String, ability: String) -> void:
	if not is_host:
		return
	var row: Dictionary = roster.get(from_id, {})
	if row.is_empty() or row.hp <= 0.0:
		return
	match ability:
		"shield":
			row.shield = Defs.SHIELD_DURATION
			if from_id == my_id:
				shield_visual = Defs.SHIELD_DURATION
		"repair":
			if _num(row.get("repairLock")) > 0.0:
				return
			row.hp = minf(100.0, row.hp + 35.0)
			row.repairLock = 14.0
		"overdrive":
			row.overdrive = maxf(_num(row.get("overdrive")), 7.0)
		"speed":
			row.speedBoost = maxf(_num(row.get("speedBoost")), Defs.SPEED_BOOST_DURATION)
		"shock":
			if _num(row.get("shockCooldown")) > 0.02:
				return
			row.shockCooldown = 3.0
			var pos := Vector3(row.x, row.y, row.z)
			fx.shockwave_fx(pos, 0x9b7dff)
			sfx.shockwave()
			host_broadcast({"t": "abilityFx", "from": from_id, "a": "shock"}, from_id)
			for target in roster.values():
				if target.id != from_id and target.hp > 0.0:
					apply_online_shock_impulse(target, pos, from_id)
			broadcast_world()


static func lerp_angle_js(a: float, b: float, t: float) -> float:
	var d := fposmod(b - a + PI * 3.0, TAU) - PI
	return a + d * t


func remote_render() -> void:
	var target := clock_now() - Defs.INTERP_DELAY
	for id in remote_players:
		var rec: Dictionary = remote_players[id]
		var avatar: Actor = rec.avatar
		var row: Dictionary = roster.get(id, rec.state)
		avatar.visible = not row.is_empty() and _num(row.get("hp")) > 0.0
		if not avatar.visible:
			continue
		var samples: Array = rec.samples
		while samples.size() > 2 and float(samples[1].at) < target:
			samples.pop_front()
		var a: Dictionary = samples[0] if samples.size() > 0 else {}
		var b: Dictionary = samples[1] if samples.size() > 1 else {}
		if not a.is_empty() and not b.is_empty() and float(b.at) > float(a.at):
			var t := clampf((target - float(a.at)) / (float(b.at) - float(a.at)), 0.0, 1.0)
			avatar.position = Vector3(lerpf(a.x, b.x, t), lerpf(a.y, b.y, t), lerpf(a.z, b.z, t))
			avatar.rotation.y = lerp_angle_js(a.yaw, b.yaw, t) + PI
			if target > float(b.at) and not bool(b.get("airBrake", false)):
				var ahead := clampf((target - float(b.at)) / 1000.0, 0.0, 0.07)
				avatar.position.x += _num(b.get("vx")) * ahead
				avatar.position.z += _num(b.get("vz")) * ahead
		elif not a.is_empty():
			avatar.position = Vector3(a.x, a.y, a.z)
			avatar.rotation.y = float(a.yaw) + PI
		elif not row.is_empty():
			avatar.position = Vector3(_num(row.get("x")), _num(row.get("y")), _num(row.get("z")))
			avatar.rotation.y = _num(row.get("yaw")) + PI
		var crouched: bool = row.get("crouch", rec.state.get("crouch", false))
		avatar.scale.y = 0.68 if crouched else 1.0
		var remote_speed := Vector2(_num(row.get("vx")), _num(row.get("vz"))).length()
		var remote_dist := cam.global_position.distance_to(avatar.position)
		var now := clock_now()
		if remote_speed > 2.0 and remote_dist < 25.0 and _num(row.get("hp")) > 0.0:
			if rec.next_step == 0.0:
				rec.next_step = now + randf_range(80, 220)
			if now >= rec.next_step:
				rec.next_step = now + clampf(560.0 - remote_speed * 30.0, 300.0, 470.0)
				var cam_right := cam.global_transform.basis.x
				var rel := avatar.position - cam.global_position
				sfx.footstep(remote_speed, crouched, 0.9, clampf(rel.dot(cam_right) / maxf(1.0, rel.length()), -1.0, 1.0), avatar.position, world.footstep_surface(avatar.position), cam_right)
		else:
			rec.next_step = now + 100.0
		var shield_active := _num(row.get("shield")) > 0.0
		if rec.shield_active != shield_active:
			rec.shield_active = shield_active
			avatar.set_outline(0x55f2ff if shield_active else 0xff5368, 1.0 if shield_active else 0.94, 0.03 if shield_active else 0.02)
		avatar.animate(remote_speed, elapsed(), bool(row.get("emote", false)))


func net_send_state() -> void:
	if guest_peer == "" or not net.is_open(guest_peer):
		return
	seq += 1
	net.send(guest_peer, {"t": "state", "q": seq, "x": p_pos.x, "y": p_pos.y, "z": p_pos.z, "yaw": p_yaw, "pitch": p_pitch, "vx": p_vel.x, "vy": p_vel.y, "vz": p_vel.z,
		"airBrake": air_brake_active, "crouch": p_crouch, "emote": emote_timer > 0.0, "name": profile.name, "color": profile.color, "character": profile.character, "bodySkin": profile.bodySkin, "ts": Time.get_unix_time_from_system() * 1000.0}, true)


func apply_world_packet(p: Dictionary) -> void:
	if not (p.get("players") is Array) or not _is_safe_int(p.get("q")) or int(p.q) <= last_world_seq:
		return
	last_world_seq = int(p.q)
	var rows: Array = (p.players as Array).duplicate()
	if p.get("self") is Dictionary:
		rows.append(p.self)
	var active := {}
	for r in rows:
		if r is Dictionary and r.get("id") is String:
			active[r.id] = true
	for id in remote_players.keys():
		if not active.has(id):
			(remote_players[id].avatar as Node).queue_free()
			remote_players.erase(id)
	for id in roster.keys():
		if not active.has(id):
			roster.erase(id)
	for r in rows:
		if not (r is Dictionary) or not (r.get("id") is String):
			continue
		roster[r.id] = r.duplicate()
		if r.id != my_id:
			push_remote_state(r)
	if p.get("time") is float or p.get("time") is int:
		match_time = float(p.time)
	if p.get("self") is Dictionary and clock_now() - last_hud_packet_at > 100.0:
		last_hud_packet_at = clock_now()
		update_online_hud()


func handle_host_packet(entry: Dictionary, p: Dictionary) -> void:
	if not (p.get("t") is String):
		return
	var row: Dictionary = roster.get(entry.id, {})
	if row.is_empty():
		return
	match p.t:
		"state":
			if not _is_safe_int(p.get("q")) or float(p.q) <= float(entry.state_seq):
				return
			entry.state_seq = float(p.q)
			var now := clock_now()
			if now - float(entry.last_state_at) < 14.0 or row.hp <= 0.0:
				return
			entry.last_state_at = now
			var limit := 48.0 * world.stage_scale
			row.x = clampf(_num(p.get("x")), -limit, limit)
			row.y = clampf(_num(p.get("y")), 0.0, 28.0)
			row.z = clampf(_num(p.get("z")), -limit, limit)
			if p.get("yaw") is float or p.get("yaw") is int:
				row.yaw = float(p.yaw)
			row.pitch = clampf(_num(p.get("pitch")), -1.42, 1.42)
			row.crouch = bool(p.get("crouch", false))
			if p.get("name") is String:
				row.name = str(p.name).substr(0, 16)
			if p.get("color") is String and RegEx.create_from_string("^#[0-9a-fA-F]{6}$").search(p.color) != null:
				row.color = p.color
			var ch: Variant = p.get("character")
			if ch is String and Defs.CHARACTER_DEFS.has(ch) and ch != row.get("character"):
				var prior := float(row.get("maxHp", 100.0))
				var next := float(Defs.CHARACTER_DEFS[ch].hp)
				row.hp = clampf(row.hp / prior * next, 0.0, next)
				row.maxHp = next
				row.character = ch
			if p.get("bodySkin") is String and Defs.SKINS.has(p.bodySkin):
				row.bodySkin = p.bodySkin
			ensure_remote_player(row.id, row)
			row.vx = clampf(_num(p.get("vx")), -38, 38)
			row.vy = clampf(_num(p.get("vy")), -35, 35)
			row.vz = clampf(_num(p.get("vz")), -38, 38)
			row.airBrake = bool(p.get("airBrake", false))
			row.emote = p.get("emote") == true
			row.q = p.q
			record_player_history(row, now)
			push_remote_state(row)
		"shot":
			var key := "%s:%s" % [entry.id, str(p.get("s"))]
			if seen_shots.has(key):
				return
			seen_shots[key] = true
			if seen_shots.size() > 1024:
				seen_shots.erase(seen_shots.keys()[0])
			if host_process_shot(entry.id, p):
				var fxp := p.duplicate()
				fxp.from = entry.id
				show_remote_shot(fxp)
				broadcast_shot_fx(entry.id, p)
		"melee":
			host_process_melee(entry.id, p)
		"ability":
			host_ability(entry.id, str(p.get("a", "")))
		"ping":
			if p.get("k") == "q":
				entry.ping_id = p.get("id")
				entry.ping_at = clock_now()
				net.send(entry.peer, {"t": "ping", "k": "a", "id": p.get("id")})
			elif p.get("k") == "r" and entry.get("ping_id") != null and p.get("id") == entry.ping_id:
				var sample := clock_now() - float(entry.ping_at)
				entry.rtt_ms = clampf(float(entry.get("rtt_ms", 100.0)) * 0.7 + sample * 0.3, 20.0, 350.0)
				entry.ping_id = null


func apply_local_shock_impulse(p: Dictionary) -> void:
	if p_hp <= 0.0:
		return
	stop_air_brake(false)
	var dx := clampf(_num(p.get("dx")), -36, 36)
	var dz := clampf(_num(p.get("dz")), -36, 36)
	var dy := clampf(_num(p.get("dy")), 0, 26)
	p_vel.x = clampf(p_vel.x + dx, -40, 40)
	p_vel.z = clampf(p_vel.z + dz, -40, 40)
	p_vel.y = maxf(p_vel.y, dy)
	p_grounded = false
	p_knockback = 1.05


func on_guest_data(p: Dictionary) -> void:
	if not (p.get("t") is String):
		return
	match p.t:
		"welcome":
			my_id = str(p.get("id", "p1"))
			is_host = false
			if Defs.MAPS.has(p.get("map")):
				selected_map = p.map
			if not running or mode != "online":
				start_game("online")
			if p.get("players") is Array:
				for row in p.players:
					if row is Dictionary and row.get("id") is String:
						roster[row.id] = row.duplicate()
			set_net_status("接続完了。最大6人のフリー・フォー・オール")
			show_toast("JOINED // " + my_id.to_upper())
		"reject":
			set_net_status("ルーム満員です。最大6人です。" if p.get("reason") == "ROOM_FULL" else "参加できませんでした。")
			close_peer()
		"world":
			apply_world_packet(p)
		"matchEnd":
			finish_match(p.get("winner"), str(p.get("title", "MATCH COMPLETE")), str(p.get("subtitle", p.get("title", "RESULT CONFIRMED"))))
		"killStreak":
			show_kill_streak_announcement(str(p.get("name", "")), int(_num(p.get("streak"))))
		"matchRestart":
			if Defs.MAPS.has(p.get("map")):
				selected_map = p.map
			is_host = false
			start_game("online")
			show_toast("NEW ROUND // SAME ROOM")
		"knockback":
			apply_local_shock_impulse(p)
		"fx":
			receive_remote_shot_fx(p)
		"abilityFx":
			var rec: Dictionary = remote_players.get(str(p.get("from", "")), {})
			if not rec.is_empty():
				fx.shockwave_fx((rec.avatar as Node3D).position, 0x9b7dff)
				sfx.shockwave()
		"combatFx":
			var pt: Variant = p.get("point")
			var pos := Vector3(pt[0], pt[1], pt[2]) if pt is Array and pt.size() == 3 and _all_finite(pt) else Vector3(_num(p.get("x")), _num(p.get("y")) + 1.0, _num(p.get("z")))
			var attacker := str(p.get("attacker", ""))
			var tgt := str(p.get("target", ""))
			if p.get("dead", false):
				fx.shockwave_fx(pos, 0xff4c9a)
				sfx.shockwave()
				fx.spawn_burst(pos, 0xfff0b0, 34, 12)
				fx.spawn_death_burst(pos, 0xff4c9a, 34, 17)
				sfx.explosion(1.25)
				if attacker != my_id:
					ui.kill_pop("TARGET DOWN", "HOSTILE ELIMINATED")
					sfx.kill()
				var wv: Variant = p.get("weapon")
				feed_kill(Defs.player_name(attacker), Defs.player_name(tgt), int(wv) if (wv is float or wv is int) else (4 if p.get("melee", false) else 0))
			else:
				var head: bool = p.get("head", false)
				var shield: bool = p.get("shield", false)
				fx.spawn_burst(pos, 0xffe27a if head else (0x55eaff if shield else 0x79f7ff), 22 if head else 14, 7.0 if head else 5.0)
			if tgt == my_id:
				flash_damage(0.68, 0.13)
				if p.get("shield", false):
					sfx.shield_impact()
				else:
					sfx.damage()
				if p_hp < 28.0:
					low_health = true
			if p.get("dead", false) and tgt == my_id:
				start_killcam(attacker, 2.3)
			if not p.get("dead", false):
				sfx.impact_at(pos, bool(p.get("head", false)), bool(p.get("shield", false)), 0.5)
		"meleeConfirm":
			if p.get("hit", false):
				hit_fx(false)
				show_toast("KNIFE ELIMINATION" if p.get("killed", false) else "KNIFE HIT")
		"hitConfirm":
			if p.get("hit", false):
				if p.get("headshotKill", false):
					headshot_fx()
				else:
					hit_fx(bool(p.get("head", false)))
				if p.get("killed", false):
					show_toast("ELIMINATION CONFIRMED")
		"ping":
			if p.get("k") == "q":
				guest_send({"t": "ping", "k": "a", "id": p.get("id")})
			elif p.get("k") == "a" and _num(p.get("id")) == ping_sent:
				ui.ping.text = "%d MS" % roundi(clock_now() - ping_sent)
				# Echo back so the host can measure this guest's round trip for lag compensation.
				guest_send({"t": "ping", "k": "r", "id": p.get("id")})


func update_net(dt: float) -> void:
	if mode != "online":
		return
	net_timer += dt
	if net_timer >= 1.0 / Defs.NET_HZ:
		net_timer = 0.0
		if is_host:
			sync_host_local_row()
			broadcast_world()
		else:
			net_send_state()
	if not is_host and guest_peer != "" and clock_now() - ping_sent > 1800.0:
		ping_sent = clock_now()
		guest_send({"t": "ping", "k": "q", "id": ping_sent})


# ================================================================ headless self-test

func _autotest_step(dt: float) -> void:
	_autotest_t += dt
	if not running:
		return
	pointer_locked = true
	var best: Dictionary = {}
	var bd := INF
	for b in bots:
		if b.alive:
			var d: float = (b.pos as Vector3).distance_to(p_pos)
			if d < bd:
				bd = d
				best = b
	if not best.is_empty():
		var actor: Actor = best.group
		var aim := actor.head_world_position() + Vector3(0, -0.45, 0)
		var to := aim - cam.global_position
		p_yaw = atan2(-to.x, -to.z)
		p_pitch = atan2(to.y, Vector2(to.x, to.z).length())
		mouse_down = true
	if int(_autotest_t * 120.0) % 240 == 0:
		print("[autotest] t=%.1f kills=%d hp=%d damage=%d ammo=%d/%d bots_alive=%d" % [_autotest_t, kills, int(p_hp), int(total_damage), ammo, reserve, bots.filter(func(b: Dictionary) -> bool: return b.alive).size()])
	if _autotest_t > 14.0:
		print("[autotest] done kills=%d damage=%d" % [kills, int(total_damage)])
		get_tree().quit()
