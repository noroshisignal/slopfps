class_name Sfx
extends Node
## Audio. The original game synthesizes every cue with WebAudio oscillators, filters and
## gain ramps; this renders the same voice graphs offline into AudioStreamWAV buffers
## (cached per variant) and plays them through a player pool. Optional sample files are
## loaded like the original: Assets/audio/manifest.json, local files, then fallback URLs.

const RATE := 22050
const POOL := 32

const SFX_ASSET_NAMES := {
	"rifle": "rifle", "machineGun": "machine-gun", "shotgun": "shotgun", "sniper": "sniper", "distant": "distant",
	"fleshHit": "flesh-hit", "headImpact": "head-impact", "metalHit": "metal-hit", "wallImpact": "wall-impact",
	"ricochet": "ricochet", "reload": "reload", "casing": "casing", "explosion": "explosion", "hitmarker": "hitmarker",
	"jetpack": "jetpack", "damageHit": "damageHit",
	"footstepConcrete": "footsteps-concrete", "footstepGrass": "footsteps-grass",
	"footstepGravel": "footsteps-gravel", "footstepMetal": "footsteps-metal",
	"ambientMachinery": "ambient-machinery", "ambientWind": "ambient-wind",
	"ambientCity": "ambient-city", "ambientForest": "ambient-forest",
	"ambientBattlefield": "ambient-battlefield", "ambientRain": "ambient-rain",
	"ambientCityTraffic": "ambient-city-traffic", "ambientBirds": "ambient-birds",
	"ambientCrickets": "ambient-crickets",
}
const SFX_FALLBACK_URLS := {
	"rifle": "https://sfxmint.com/dl/impact-gunshot-08.mp3",
	"machineGun": "https://sfxmint.com/dl/automatic-gunfire-01.mp3",
	"shotgun": "https://sfxmint.com/dl/shotgun-01.mp3",
	"sniper": "https://sfxmint.com/dl/sniper-shot-04.mp3",
	"distant": "https://sfxmint.com/dl/impact-gunshot-08.mp3",
	"fleshHit": "https://sfxmint.com/dl/impact-punch-77.mp3",
	"headImpact": "https://sfxmint.com/dl/stylized-bone-crack-01.mp3",
	"wallImpact": "https://sfxmint.com/dl/bullet-impact-01.mp3",
	"metalHit": "https://sfxmint.com/dl/bullet-impact-08.mp3",
	"ricochet": "https://sfxmint.com/dl/bullet-ricochet-01.mp3",
	"reload": "https://sfxmint.com/dl/mechanical-reload-08.mp3",
	"casing": "https://sfxmint.com/dl/bullet-casing-01.mp3",
	"explosion": "https://sfxmint.com/dl/impact-explosion-02.mp3",
	"hitmarker": "https://sfxmint.com/dl/hitmarker-01.mp3",
	# External CC0 1.0 footstep samples and environmental beds from SFXMint.
	"footstepConcrete": "https://sfxmint.com/dl/footsteps-single-12.mp3",
	"footstepGrass": "https://sfxmint.com/dl/footsteps-single-01.mp3",
	"footstepGravel": "https://sfxmint.com/dl/footsteps-single-16.mp3",
	"footstepMetal": "https://sfxmint.com/dl/footsteps-single-17.mp3",
	"ambientMachinery": "https://sfxmint.com/dl/factory-machinery-ambience-11.mp3",
	"ambientWind": "https://sfxmint.com/dl/ambience-wind-58.mp3",
	"ambientCity": "https://sfxmint.com/dl/city-night-ambience-01.mp3",
	"ambientForest": "https://sfxmint.com/dl/ambience-forest-50.mp3",
	# Additional CC0 ambience: battlefield wind/fire, heavy rain, city traffic and insects.
	"ambientBattlefield": "https://sfxmint.com/dl/battlefield-ambience-04.mp3",
	"ambientRain": "https://sfxmint.com/dl/ambience-rain-63.mp3",
	"ambientCityTraffic": "https://sfxmint.com/dl/city-traffic-ambience-04.mp3",
	"ambientBirds": "https://sfxmint.com/dl/ambience-forest-50.mp3",
	"ambientCrickets": "https://sfxmint.com/dl/ambience-forest-23.mp3",
}

## Positional ambience per map: looping beds placed around the arena (world coordinates).
const AMBIENT_PROFILES := {
	"arena": [
		{"key": "ambientMachinery", "pos": Vector3(-78, 7, -72), "volume": 0.23, "ref": 18.0},
		{"key": "ambientMachinery", "pos": Vector3(76, 6, 70), "volume": 0.19, "ref": 18.0},
		{"key": "ambientWind", "pos": Vector3(0, 17, -88), "volume": 0.17, "ref": 22.0},
		{"key": "ambientBattlefield", "pos": Vector3(2, 5, 78), "volume": 0.12, "ref": 20.0},
		{"key": "ambientRain", "pos": Vector3(-68, 13, 54), "volume": 0.065, "ref": 24.0},
	],
	"city": [
		{"key": "ambientCity", "pos": Vector3(-78, 11, -70), "volume": 0.23, "ref": 18.0},
		{"key": "ambientCity", "pos": Vector3(78, 9, 70), "volume": 0.17, "ref": 18.0},
		{"key": "ambientCityTraffic", "pos": Vector3(0, 4, -86), "volume": 0.17, "ref": 22.0},
		{"key": "ambientMachinery", "pos": Vector3(72, 7, -68), "volume": 0.11, "ref": 16.0},
		{"key": "ambientRain", "pos": Vector3(-8, 16, 84), "volume": 0.075, "ref": 24.0},
	],
	"jungle": [
		{"key": "ambientForest", "pos": Vector3(-76, 10, -68), "volume": 0.25, "ref": 20.0},
		{"key": "ambientBirds", "pos": Vector3(72, 12, 67), "volume": 0.21, "ref": 18.0},
		{"key": "ambientCrickets", "pos": Vector3(-6, 5, 84), "volume": 0.12, "ref": 16.0},
		{"key": "ambientWind", "pos": Vector3(0, 19, -88), "volume": 0.14, "ref": 22.0},
		{"key": "ambientRain", "pos": Vector3(76, 16, -64), "volume": 0.10, "ref": 24.0},
	],
}
const SPATIAL_POOL := 16

var started := false
var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _cache := {}
var _external := {}
var _noise := PackedFloat32Array()
var _xnoise := PackedFloat32Array()
var _last_headshot := -10.0
var _footstep_side := 1.0
var _remote_clock := {}
var _load_started := false
var _spatial: Array[AudioStreamPlayer3D] = []
var _next_spatial := 0
var _ambient: Array[AudioStreamPlayer3D] = []
var _ambient_map := ""
var _wanted_ambient := ""  # map whose ambience should play (set while a match runs)


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1337
	var n := int(RATE * 0.095)
	_noise.resize(n)
	for i in n:
		_noise[i] = (rng.randf() * 2.0 - 1.0) * pow(1.0 - float(i) / n, 2.2)
	var m := int(RATE * 0.28)
	_xnoise.resize(m)
	for i in m:
		_xnoise[i] = (rng.randf() * 2.0 - 1.0) * (1.0 - float(i) / m)
	for i in POOL:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	for i in SPATIAL_POOL:
		var p3 := AudioStreamPlayer3D.new()
		p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p3.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		add_child(p3)
		_spatial.append(p3)


func now() -> float:
	return Time.get_ticks_msec() / 1000.0


## Equivalent of the original audio(): unlock on a user gesture, start ambience and loading.
func audio() -> void:
	if started:
		return
	started = true
	_load_external()
	if _wanted_ambient != "":
		start_ambient(_wanted_ambient)


func set_master_volume(volume: float) -> void:
	var v := clampf(volume / 100.0, 0.0, 1.0)
	AudioServer.set_bus_mute(0, v <= 0.0001)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(v, 0.0001)))


# ---------------------------------------------------------------- playback helpers

func _play(stream: AudioStream, volume: float = 1.0, pitch: float = 1.0) -> void:
	if stream == null or volume <= 0.0:
		return
	var p := _players[_next]
	_next = (_next + 1) % POOL
	p.stream = stream
	p.volume_db = linear_to_db(volume)
	p.pitch_scale = pitch
	p.play()


func play_sfx(key: String, volume: float = 1.0, rate: float = 1.0) -> bool:
	if not started or not _external.has(key):
		return false
	_play(_external[key], maxf(0.0, volume), clampf(rate, 0.75, 1.25))
	return true


## Positional playback of a loaded sample (PannerNode equivalent, inverse distance model).
func play_spatial(key: String, position: Vector3, volume: float = 1.0, rate: float = 1.0, ref_distance: float = 2.0, max_distance: float = 58.0) -> bool:
	if not started or not _external.has(key):
		return false
	var p := _spatial[_next_spatial]
	_next_spatial = (_next_spatial + 1) % SPATIAL_POOL
	p.stream = _external[key]
	p.global_position = position
	p.unit_size = ref_distance
	p.max_distance = max_distance
	p.volume_db = linear_to_db(maxf(0.0001, volume))
	p.pitch_scale = clampf(rate, 0.82, 1.22)
	p.play()
	return true


func stop_ambient() -> void:
	_wanted_ambient = ""
	for p in _ambient:
		var tw := p.create_tween()
		tw.tween_property(p, "volume_db", -60.0, 0.4)
		tw.tween_callback(p.queue_free)
	_ambient.clear()
	_ambient_map = ""


## Looping positional beds for the map; retried whenever samples finish loading.
func start_ambient(map: String) -> void:
	_wanted_ambient = map
	if not started or (_ambient_map == map and not _ambient.is_empty()):
		return
	for p in _ambient:
		p.queue_free()
	_ambient.clear()
	for spec in AMBIENT_PROFILES.get(map, AMBIENT_PROFILES.arena):
		var src: Variant = _external.get(spec.key)
		if src == null:
			continue
		var stream: AudioStream = (src as AudioStream).duplicate()
		if stream is AudioStreamMP3:
			(stream as AudioStreamMP3).loop = true
		elif stream is AudioStreamOggVorbis:
			(stream as AudioStreamOggVorbis).loop = true
		elif stream is AudioStreamWAV:
			(stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
			(stream as AudioStreamWAV).loop_end = int((stream as AudioStreamWAV).get_length() * (stream as AudioStreamWAV).mix_rate)
		var p := AudioStreamPlayer3D.new()
		p.stream = stream
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.unit_size = spec.ref
		p.max_distance = 155.0
		p.volume_db = -60.0
		add_child(p)
		p.global_position = spec.pos
		p.play(randf() * stream.get_length() * 0.8)
		var tw := p.create_tween()
		tw.tween_property(p, "volume_db", linear_to_db(spec.volume), 2.8)
		_ambient.append(p)
	_ambient_map = map if not _ambient.is_empty() else ""


func _cached(key: String, builder: Callable) -> AudioStreamWAV:
	if not _cache.has(key):
		_cache[key] = builder.call()
	return _cache[key]


func _synth(key: String, length: float, voices: Array, volume: float = 1.0, pan: float = INF) -> void:
	if not started:
		return
	var s := _cached(key, func() -> AudioStreamWAV: return _render(voices, length, pan))
	_play(s, volume)


# ---------------------------------------------------------------- the sounds

func shot(weapon: int, remote: bool = false, distance: float = 0.0) -> void:
	if not started:
		return
	var sniper := weapon == 3
	var dist_gain := clampf(1.0 - distance / 95.0, 0.12, 0.78) if remote else 1.0
	var key := ("distant" if remote else "sniper") if sniper else ("shotgun" if weapon == 1 else ("machineGun" if weapon == 0 else "rifle"))
	var shotgun_level := 0.27 if weapon == 1 else 1.0
	var vol := (dist_gain * (1.65 if sniper else 1.2) if remote else (3.8 if sniper else (2.2 if weapon == 0 else 2.6))) * shotgun_level
	if play_sfx(key, vol):
		return
	var gain := (0.68 if remote else 1.0) * shotgun_level
	var base := 1.25 if weapon == 1 else (0.82 if weapon == 2 else (1.9 if sniper else 1.0))
	var v: Array = [
		{"w": "sawtooth", "t1": 0.41 if sniper else 0.125,
			"f0": 92.0 if weapon == 1 else (168.0 if weapon == 2 else (54.0 if sniper else 126.0)),"f1": 31.0 if weapon == 1 else (24.0 if sniper else 44.0), "fr": 0.34 if sniper else 0.105,
			"flt": "lp", "ff0": 510.0 if weapon == 1 else (1250.0 if sniper else 1050.0), "ff1": 155.0 if sniper else 190.0, "ffr": 0.37 if sniper else 0.11,
			"g0": (0.42 if sniper else 0.15) * base, "gr": 0.4 if sniper else 0.12},
		{"w": "square", "t1": 0.15 if sniper else 0.04,
			"f0": 1180.0 if weapon == 2 else (3400.0 if sniper else 2100.0), "f1": 430.0 if sniper else 320.0, "fr": 0.12 if sniper else 0.028,
			"g0": 0.14 if sniper else 0.028, "gr": 0.14 if sniper else 0.034},
	]
	if sniper:
		v.append({"w": "sine", "t1": 0.45, "f0": 48.0, "f1": 25.0, "fr": 0.42, "flt": "lp", "ff0": 95.0, "g0": 0.24, "gr": 0.44})
	_synth("shot%d" % weapon, 0.46 if sniper else 0.13, v, gain * dist_gain)


func remote_shot(id: String, w: int, distance: float) -> void:
	var t := now()
	if t - float(_remote_clock.get(id, -10.0)) < 0.058:
		return
	_remote_clock[id] = t
	shot(w, true, distance)


## Positional bullet/knife impact at the struck point; falls back to the flat hit sound.
func impact_at(position: Vector3, head: bool = false, shield: bool = false, volume: float = 0.62) -> void:
	if not started:
		return
	var key := "metalHit" if shield else ("headImpact" if head else "fleshHit")
	if play_spatial(key, position, volume * (1.08 if head else 1.0), 1.0, 1.6, 42.0):
		return
	hit(head, false)


func wall_kick() -> void:
	if not started:
		return
	_synth("wallKick", 0.25, [{"w": "triangle", "t1": 0.25, "f0": 180.0, "f1": 680.0, "fr": 0.075, "f2": 240.0, "fr2": 0.22,
		"flt": "bp", "ff0": 520.0, "atk": 0.012, "g0": 0.085, "gr": 0.24}])


func hit(head: bool = false, confirmed: bool = false) -> void:
	if not started:
		return
	if confirmed and play_sfx("hitmarker", 0.95):
		return
	if not confirmed and play_sfx("headImpact" if head else "fleshHit", 1.05 if head else 0.9):
		return
	var v := []
	var fs := [1380.0 if head else 920.0, 1960.0 if head else 620.0]
	for i in 2:
		var s := i * 0.018
		v.append({"w": "triangle", "t0": s, "t1": 0.12 + s, "f0": fs[i], "f1": fs[i] * 0.48, "fr": 0.095 + s, "g0": 0.075 if head else 0.052, "gr": 0.11 + s})
	_synth("hit%d" % int(head), 0.16, v)


func kill() -> void:
	var v := []
	var fs := [110.0, 440.0, 660.0, 990.0, 1320.0]
	for i in 5:
		var s := i * 0.035
		var d := {"w": "sawtooth" if i == 0 else "sine", "t0": s, "t1": 0.43, "f0": fs[i], "g0": 0.11 if i == 0 else 0.045, "gr": 0.42}
		if i == 0:
			d.f1 = 42.0
			d.fr = 0.4
		v.append(d)
	_synth("kill", 0.45, v)


func explosion(power: float = 1.0) -> void:
	if not started:
		return
	if play_sfx("explosion", minf(2.4, 0.95 * power)):
		return
	_synth("explosion", 0.48, [
		{"w": "sawtooth", "t1": 0.47, "f0": 88.0, "f1": 24.0, "fr": 0.42, "flt": "lp", "ff0": 420.0, "ff1": 70.0, "ffr": 0.4, "g0": 0.19, "gr": 0.46},
		{"w": "xnoise", "t1": 0.28, "flt": "lp", "ff0": 950.0, "g0": 0.13, "gr": 0.28},
	], power)


func shockwave() -> void:
	_synth("shockwave", 0.57, [
		{"w": "sine", "t1": 0.56, "f0": 58.0, "f1": 22.0, "fr": 0.5, "flt": "lp", "ff0": 115.0, "g0": 0.24, "gr": 0.55},
		{"w": "triangle", "t1": 0.39, "f0": 170.0, "f1": 42.0, "fr": 0.36, "g0": 0.075, "gr": 0.38},
	])
	explosion(0.72)


func shield() -> void:
	var v := []
	var fs := [540.0, 810.0, 1215.0]
	for i in 3:
		var s := i * 0.045
		v.append({"w": "sine", "t0": s, "t1": 0.25 + s, "f0": fs[i], "f1": fs[i] * 1.35, "fr": 0.14 + s, "g0": 0.065, "gr": 0.24 + s})
	_synth("shield", 0.36, v)


func jetpack() -> void:
	if not started:
		return
	if play_sfx("jetpack", 1.2):
		launch()
		return
	_synth("jetpack", 1.15, [
		{"w": "noise", "loop": true, "t1": 1.1, "flt": "bp", "ff0": 680.0, "ff1": 240.0, "ffr": 1.05, "q": 0.72, "g0": 0.16, "atk": 0.055, "gr": 1.08},
		{"w": "sawtooth", "t1": 1.14, "f0": 104.0, "f1": 38.0, "fr": 1.12, "flt": "lp", "ff0": 390.0, "ff1": 105.0, "ffr": 1.1, "g0": 0.12, "atk": 0.04, "gr": 1.12},
	])
	launch()


func launch() -> void:
	_synth("launch", 0.3, [{"w": "sawtooth", "t1": 0.29, "f0": 180.0, "f1": 980.0, "fr": 0.22, "flt": "hp", "ff0": 220.0, "g0": 0.075, "gr": 0.28}])


func headshot() -> void:
	if not started:
		return
	var t := now()
	# Sustained automatic fire can produce many head hits; keep the cue punchy, not a buzz.
	if t - _last_headshot < 0.13:
		return
	_last_headshot = t
	var v: Array = [
		{"w": "sine", "t1": 0.25, "f0": 118.0, "f1": 43.0, "fr": 0.22, "g0": 0.24, "gr": 0.24},
		{"w": "triangle", "t1": 0.14, "f0": 520.0, "f1": 165.0, "fr": 0.105, "flt": "hp", "ff0": 260.0, "g0": 0.19, "gr": 0.13},
		{"w": "noise", "t1": 0.08, "flt": "bp", "ff0": 2650.0, "q": 0.85, "g0": 0.16, "gr": 0.075},
	]
	var fs := [784.0, 1046.5, 1318.5, 1760.0]
	for i in 4:
		var s := 0.025 + i * 0.045
		v.append({"w": "sine" if i == 3 else "triangle", "t0": s, "t1": s + 0.2, "f0": fs[i], "f1": fs[i] * 1.018, "fr": s + 0.07,
			"flt": "lp", "ff0": 5200.0 if i == 3 else 3600.0, "g0": 0.105 if i == 3 else 0.085, "gr": s + 0.19})
	_synth("headshot", 0.42, v)


func pickup(type: String) -> void:
	var notes: Array = [420.0, 630.0, 840.0] if type == "repair" else ([620.0, 930.0, 1240.0] if type == "speed" else ([520.0, 780.0, 1170.0] if type == "overdrive" else [330.0, 495.0, 740.0]))
	var v := []
	for i in 3:
		var s := i * 0.045
		v.append({"w": "sine", "t0": s, "t1": 0.23 + s, "f0": notes[i], "f1": notes[i] * 1.18, "fr": 0.12 + s, "g0": 0.045, "gr": 0.22 + s})
	_synth("pickup_" + type, 0.34, v)


func switch_weapon() -> void:
	var v := []
	var ds := [0.0, 0.055, 0.11]
	var fs := [740.0, 1080.0, 560.0]
	for i in 3:
		var d: float = ds[i]
		v.append({"w": "square", "t0": d, "t1": d + 0.06, "f0": fs[i], "f1": 250.0, "fr": d + 0.045, "g0": 0.025, "gr": d + 0.055})
	_synth("switch", 0.18, v)


func dash() -> void:
	_synth("dash", 0.23, [{"w": "sawtooth", "t1": 0.22, "f0": 95.0, "f1": 520.0, "fr": 0.18, "flt": "hp", "ff0": 130.0, "g0": 0.045, "gr": 0.21}])


func land(power: float = 1.0) -> void:
	_synth("land", 0.17, [{"w": "sine", "t1": 0.16, "f0": 92.0, "f1": 34.0, "fr": 0.13, "flt": "lp", "ff0": 190.0, "g0": 0.07, "gr": 0.15}], power)


func shield_impact() -> void:
	_synth("shieldImpact", 0.2, [{"w": "triangle", "t1": 0.19, "f0": 960.0, "f1": 170.0, "fr": 0.16, "flt": "bp", "ff0": 720.0, "g0": 0.085, "gr": 0.18}])


func damage() -> void:
	if not started:
		return
	if play_sfx("damageHit", 0.95):
		return
	_synth("damage", 0.22, [{"w": "sawtooth", "t1": 0.21, "f0": 115.0, "f1": 42.0, "fr": 0.19, "flt": "lp", "ff0": 260.0, "g0": 0.075, "gr": 0.2}])


func reload() -> void:
	if not started:
		return
	if play_sfx("reload", 1.15):
		return
	var v := []
	var ds := [0.0, 0.12, 0.34]
	var fs := [520.0, 760.0, 430.0]
	for i in 3:
		var d: float = ds[i]
		v.append({"w": "square", "t0": d, "t1": d + 0.07, "f0": fs[i], "f1": 180.0, "fr": d + 0.055, "g0": 0.028, "gr": d + 0.065})
	_synth("reload", 0.42, v)


func knife_slash(direction: float) -> void:
	var f := 520.0 if direction > 0.0 else 420.0
	_synth("knife%d" % int(direction > 0.0), 0.18, [{"w": "sawtooth", "t1": 0.17, "f0": f, "f1": 145.0, "fr": 0.13, "flt": "hp", "ff0": 380.0, "g0": 0.045, "gr": 0.16}])


## position: world position for positional samples (null = non-positional);
## surface: grass / gravel / metal / concrete (picks the sample and its gain).
func footstep(speed: float = 4.0, crouched: bool = false, volume: float = 1.0, pan: float = 0.0, position: Variant = null, surface: String = "concrete", listener_right: Vector3 = Vector3.RIGHT) -> void:
	if not started:
		return
	var strength := clampf(volume, 0.0, 1.2) * (0.58 if crouched else 1.0) * clampf(0.72 + speed * 0.055, 0.72, 1.18)
	var stereo := clampf(pan + _footstep_side * 0.045, -1.0, 1.0)
	var side := _footstep_side
	_footstep_side *= -1.0
	var asset := {"grass": "footstepGrass", "gravel": "footstepGravel", "metal": "footstepMetal"}.get(surface, "footstepConcrete") as String
	var surface_gain := {"grass": 1.55, "gravel": 0.82, "metal": 0.88}.get(surface, 1.45) as float
	var sample_rate := clampf(0.93 + speed * 0.012 + randf_range(-0.035, 0.035), 0.88, 1.2)
	if position is Vector3:
		var step_pos: Vector3 = position + Vector3(0, 0.06, 0) + listener_right * side * 0.105
		if play_spatial(asset, step_pos, strength * surface_gain, sample_rate, 1.65, 48.0):
			return
	if play_sfx(asset, strength * surface_gain, sample_rate):
		return
	var rate := snappedf(clampf(0.82 + speed * 0.045, 0.85, 1.28), 0.04)
	var band := 230.0 if crouched else (520.0 if speed > 6.0 else 360.0)
	var qpan := snappedf(stereo, 0.1)
	var key := "step_%s_%.2f_%d_%.1f" % [crouched, rate, int(band), qpan]
	_synth(key, 0.13, [
		{"w": "noise", "rate": rate, "t1": 0.095, "flt": "bp", "ff0": band, "q": 0.72, "g0": 0.047, "atk": 0.012, "gr": 0.092},
		{"w": "sine", "t1": 0.125, "f0": 76.0 if crouched else 94.0, "f1": 38.0 if crouched else 43.0, "fr": 0.105, "flt": "lp", "ff0": 190.0, "g0": 0.052, "atk": 0.008, "gr": 0.12},
	], strength, qpan)


# ---------------------------------------------------------------- offline voice renderer

static func _exp_ramp(v0: float, v1: float, ts: float, te: float, t: float) -> float:
	if t <= ts or te <= ts:
		return v0 if t <= ts else v1
	if t >= te:
		return v1
	return v0 * pow(v1 / v0, (t - ts) / (te - ts))


func _render(voices: Array, length: float, pan: float) -> AudioStreamWAV:
	var n := int(length * RATE) + 1
	var mix := PackedFloat32Array()
	mix.resize(n)
	for v in voices:
		_render_voice(mix, v)
	var gl := 1.0
	var gr := 1.0
	if pan != INF:
		var x := (clampf(pan, -1.0, 1.0) + 1.0) * 0.5
		gl = cos(x * PI * 0.5)
		gr = sin(x * PI * 0.5)
	var bytes := PackedByteArray()
	bytes.resize(n * 4)
	for i in n:
		var s := mix[i]
		bytes.encode_s16(i * 4, int(clampf(s * gl, -1.0, 1.0) * 32767.0))
		bytes.encode_s16(i * 4 + 2, int(clampf(s * gr, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.stereo = true
	w.mix_rate = RATE
	w.data = bytes
	return w


func _render_voice(mix: PackedFloat32Array, v: Dictionary) -> void:
	var wave: String = v.w
	var t0: float = v.get("t0", 0.0)
	var t1: float = v.get("t1", 0.2)
	var f0: float = v.get("f0", 440.0)
	var f1: float = v.get("f1", f0)
	var fr: float = v.get("fr", t0)
	var g0: float = v.get("g0", 0.1)
	var g1: float = v.get("g1", 0.001)
	var gend: float = v.get("gr", t1)
	var atk: float = v.get("atk", 0.0)
	var flt: String = v.get("flt", "")
	var ff0: float = v.get("ff0", 1000.0)
	var ff1: float = v.get("ff1", ff0)
	var ffr: float = v.get("ffr", t0)
	var q: float = v.get("q", -1.0)
	var rate: float = v.get("rate", 1.0)
	var loop: bool = v.get("loop", false)
	var f2: float = v.get("f2", 0.0)
	var fr2: float = v.get("fr2", fr)
	var src: PackedFloat32Array = _xnoise if wave == "xnoise" else _noise
	var i0 := int(t0 * RATE)
	var i1 := mini(int(t1 * RATE), mix.size())
	var phase := 0.0
	var npos := 0.0
	# Biquad state (RBJ cookbook). WebAudio lowpass/highpass Q is in dB, bandpass Q is linear.
	var b0 := 1.0
	var b1 := 0.0
	var b2 := 0.0
	var a1 := 0.0
	var a2 := 0.0
	var x1 := 0.0
	var x2 := 0.0
	var y1 := 0.0
	var y2 := 0.0
	var qlin := (q if q > 0.0 else 1.0) if flt == "bp" else pow(10.0, (q if q > 0.0 else 1.0) / 20.0)
	for i in range(i0, i1):
		var t := float(i) / RATE
		var s := 0.0
		if wave == "noise" or wave == "xnoise":
			var idx := int(npos)
			if idx >= src.size():
				if loop:
					npos = fmod(npos, src.size())
					idx = int(npos)
				else:
					break
			s = src[idx]
			npos += rate
		else:
			var f := _exp_ramp(f0, f1, t0, fr, t) if f1 != f0 else f0
			if f2 > 0.0 and t > fr:
				f = _exp_ramp(f1, f2, fr, fr2, t)  # optional second frequency ramp
			phase = fmod(phase + f / RATE, 1.0)
			match wave:
				"sine":
					s = sin(phase * TAU)
				"square":
					s = 1.0 if phase < 0.5 else -1.0
				"sawtooth":
					s = 2.0 * phase - 1.0
				_:
					s = 4.0 * absf(phase - 0.5) - 1.0
		if flt != "" and ((i - i0) & 15) == 0:
			var fc := clampf(_exp_ramp(ff0, ff1, t0, ffr, t) if ff1 != ff0 else ff0, 10.0, RATE * 0.45)
			var w0 := TAU * fc / RATE
			var cw := cos(w0)
			var alpha := sin(w0) / (2.0 * qlin)
			var a0 := 1.0 + alpha
			match flt:
				"lp":
					b0 = (1.0 - cw) * 0.5 / a0
					b1 = (1.0 - cw) / a0
					b2 = b0
				"hp":
					b0 = (1.0 + cw) * 0.5 / a0
					b1 = -(1.0 + cw) / a0
					b2 = b0
				_:
					b0 = alpha / a0
					b1 = 0.0
					b2 = -alpha / a0
			a1 = -2.0 * cw / a0
			a2 = (1.0 - alpha) / a0
		if flt != "":
			var y := b0 * s + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
			x2 = x1
			x1 = s
			y2 = y1
			y1 = y
			s = y
		var g: float
		if atk > 0.0 and t < t0 + atk:
			g = lerpf(0.0001, g0, (t - t0) / atk)
		else:
			g = _exp_ramp(g0, g1, t0 + atk, gend, t)
		mix[i] += s * g


# ---------------------------------------------------------------- optional sample files

func _load_external() -> void:
	if _load_started:
		return
	_load_started = true
	var base := ""
	if OS.has_feature("web"):
		base = str(JavaScriptBridge.eval("location.href.replace(/[?#].*$/,'').replace(/[^/]*$/,'')", true))
	var manifest := {}
	if base != "":
		var r: Array = await _fetch(base + "Assets/audio/manifest.json")
		if r[0] == 200:
			var parsed: Variant = JSON.parse_string((r[1] as PackedByteArray).get_string_from_utf8())
			if parsed is Dictionary and parsed.get("assets") is Dictionary:
				manifest = parsed.assets
	for key in SFX_ASSET_NAMES.keys():
		_load_key(key, base, manifest)


func _load_key(key: String, base: String, manifest: Dictionary) -> void:
	var candidates: Array = []
	if base != "":
		var entry: Variant = manifest.get(key)
		if entry is Dictionary and entry.get("file") is String:
			candidates.append(base + str(entry.file))
		else:
			for ext in ["mp3", "ogg", "wav"]:
				candidates.append("%sAssets/audio/%s.%s" % [base, SFX_ASSET_NAMES[key], ext])
	if SFX_FALLBACK_URLS.has(key):
		candidates.append(SFX_FALLBACK_URLS[key])
	for url in candidates:
		var r: Array = await _fetch(url)
		if r[0] != 200 or (r[1] as PackedByteArray).is_empty():
			continue
		var stream := _decode(url, r[1])
		if stream:
			_external[key] = stream
			if str(key).begins_with("ambient") and _wanted_ambient != "":
				_ambient_map = ""  # rebuild with the newly loaded layer
				start_ambient(_wanted_ambient)
			return


func _fetch(url: String) -> Array:
	var req := HTTPRequest.new()
	add_child(req)
	if req.request(url) != OK:
		req.queue_free()
		return [0, PackedByteArray()]
	var res: Array = await req.request_completed
	req.queue_free()
	if res[0] != HTTPRequest.RESULT_SUCCESS:
		return [0, PackedByteArray()]
	return [res[1], res[3]]


func _decode(url: String, body: PackedByteArray) -> AudioStream:
	var lower := url.to_lower()
	if lower.ends_with(".ogg"):
		return AudioStreamOggVorbis.load_from_buffer(body)
	if lower.ends_with(".wav"):
		return AudioStreamWAV.load_from_buffer(body)
	var mp3 := AudioStreamMP3.new()
	mp3.data = body
	return mp3 if mp3.get_length() > 0.0 else null
