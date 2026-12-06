class_name ProfileStore
## Profile persistence. On the web it uses the same localStorage key as the original game.

const FILE := "user://profile.json"


static func load_profile() -> Dictionary:
	var raw := ""
	if OS.has_feature("web"):
		var v: Variant = JavaScriptBridge.eval("localStorage.getItem('%s')||localStorage.getItem('neon_overdrive_profile_v1')||''" % Defs.PROFILE_KEY, true)
		raw = str(v) if v != null else ""
	elif FileAccess.file_exists(FILE):
		raw = FileAccess.get_file_as_string(FILE)
	var out: Dictionary = Defs.DEFAULT_PROFILE.duplicate()
	var parsed: Variant = JSON.parse_string(raw) if raw != "" else null
	if parsed is Dictionary:
		for key in Defs.DEFAULT_PROFILE.keys():
			if parsed.has(key):
				out[key] = parsed[key]
	if not Defs.MAPS.has(out.selectedMap):
		out.selectedMap = "arena"
	if not Defs.CHARACTER_DEFS.has(out.character):
		out.character = "vanguard"
	if not Defs.SKINS.has(out.bodySkin):
		out.bodySkin = "standard"
	for key in ["sensitivity", "sniperSensitivity", "volume", "fpsLimit"]:
		if not (out[key] is float or out[key] is int):
			out[key] = Defs.DEFAULT_PROFILE[key]
		out[key] = float(out[key])
	out.volume = clampf(out.volume, 0.0, 100.0)
	out.showFps = out.showFps == true
	if not Defs.QUALITIES.has(out.quality):
		out.quality = Defs.DEFAULT_PROFILE.quality
	out.name = str(out.name).substr(0, 16)
	if not (out.color is String) or not str(out.color).begins_with("#") or str(out.color).length() != 7:
		out.color = Defs.DEFAULT_PROFILE.color
	return out


static func save_profile(p: Dictionary) -> void:
	var raw := JSON.stringify(p)
	if OS.has_feature("web"):
		JavaScriptBridge.eval("try{localStorage.setItem('%s',%s)}catch(e){}" % [Defs.PROFILE_KEY, JSON.stringify(raw)], true)
	else:
		var f := FileAccess.open(FILE, FileAccess.WRITE)
		if f:
			f.store_string(raw)
