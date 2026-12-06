class_name Defs
## Static game data, ported 1:1 from SLOPSHOOTER v31.

const PROFILE_KEY := "slopshooter_profile_v1"
const DEFAULT_PROFILE := {
	"name": "OPERATOR", "character": "vanguard", "color": "#39dfff", "bodySkin": "standard",
	"selectedMap": "arena", "sensitivity": 0.00225, "sniperSensitivity": 0.0007,
	"volume": 1, "quality": "medium", "fpsLimit": 0, "showFps": false,
}
const MAPS := ["arena", "jungle", "city"]
const MAP_NAMES := {"arena": "NEON ARENA", "jungle": "JADE JUNGLE", "city": "NIGHT CITY"}
const CHARACTER_DEFS := {
	"vanguard": {"name": "VANGUARD", "label": "標準装備", "speed": 1.0, "hp": 100},
	"scout": {"name": "SCOUT", "label": "高速偵察", "speed": 1.13, "hp": 90},
	"heavy": {"name": "HEAVY", "label": "重装甲", "speed": 0.88, "hp": 125},
	"medic": {"name": "MEDIC", "label": "支援兵", "speed": 0.96, "hp": 110},
}
const CHARACTER_ORDER := ["vanguard", "scout", "heavy", "medic"]
const SKINS := ["standard", "urban", "jungle", "carbon"]
const SKIN_NAMES := {"standard": "TACTICAL", "urban": "URBAN", "jungle": "JUNGLE", "carbon": "CARBON"}
const COLOR_OPTIONS := ["#39dfff", "#ff4c9a", "#b76cff", "#ffb64a", "#74ff9b", "#ff6c59", "#f5f5f5", "#f4dc57"]
const QUALITIES := ["low", "medium", "high", "ultra"]
const FPS_OPTIONS := [[0, "UNLOCKED"], [60, "60 FPS"], [120, "120 FPS"], [144, "144 FPS"], [240, "240 FPS"]]

const WEAPONS := [
	{"id": "vulcan", "name": "VULCAN HYPER-MG", "rpm": 960.0, "damage": 26.0, "head": 52.0, "spread": 0.0009, "pellets": 1, "mag": 160, "reserve": 640, "reload": 1.45, "range": 75.0, "auto": true},
	{"id": "nova", "name": "NOVA SCATTER-12", "rpm": 92.0, "damage": 14.0, "head": 8.0, "spread": 0.064, "pellets": 9, "mag": 12, "reserve": 96, "reload": 1.85, "range": 34.0, "auto": true},
	{"id": "pulse", "name": "PULSE RIFLE", "rpm": 480.0, "damage": 60.0, "head": 80.0, "spread": 0.00065, "pellets": 1, "mag": 36, "reserve": 216, "reload": 1.25, "range": 90.0, "auto": true},
	{"id": "lynx", "name": "LYNX PRECISION", "rpm": 54.0, "damage": 80.0, "head": 100.0, "spread": 0.00012, "pellets": 1, "mag": 5, "reserve": 40, "reload": 2.15, "range": 150.0, "auto": false},
]
## Pattern entries are per-shot [yaw, pitch] recoil impulses in degrees.
const BALLISTICS := [
	{"sprayReset": 0.34, "recoilRecovery": 4.4, "aimSpread": 0.72, "rangeModifier": 0.97, "pattern": [[0, .10], [.02, .18], [.06, .22], [.12, .24], [.16, .20], [.12, .18], [.04, .20], [-.06, .24], [-.14, .22], [-.12, .18], [-.02, .20], [.10, .24], [.16, .22], [.08, .18], [-.08, .22], [-.16, .24]]},
	{"sprayReset": 0.58, "recoilRecovery": 5.8, "aimSpread": 0.82, "rangeModifier": 0.76, "pattern": [[0, .32], [-.10, .38], [.08, .34], [.14, .30], [-.12, .36], [.04, .32], [.16, .34], [-.08, .38]]},
	{"sprayReset": 0.36, "recoilRecovery": 4.1, "aimSpread": 0.34, "rangeModifier": 0.97, "pattern": [[0, .12], [-.04, .20], [-.08, .24], [-.04, .26], [.06, .24], [.14, .22], [.18, .24], [.10, .26], [-.06, .28], [-.16, .24], [-.10, .22], [.04, .24], [.16, .28], [.18, .26], [.04, .24], [-.12, .28]]},
	{"sprayReset": 0.95, "recoilRecovery": 7.0, "aimSpread": 0.42, "rangeModifier": 0.99, "pattern": [[0, .82], [0, .04]]},
]
const SHIELD_DURATION := 4.0
const SHIELD_COOLDOWN := 12.0
const SPEED_BOOST_DURATION := 8.0
const SHIELD_DAMAGE_MULTIPLIER := 0.28
const AIM_FOV := [68.0, 60.0, 60.0, 24.0]
const SCOPE_INFO := [
	{"title": "VULCAN // 1.25X OPTIC", "subtitle": "STABILIZED RED DOT", "readout": "CLOSE / MID RANGE\nQUICK ACQUISITION\nHOLD TO AIM"},
	{"title": "NOVA // 1.4X OPTIC", "subtitle": "WIDE FIELD REFLEX", "readout": "CLOSE QUARTERS\n9-PELLET SPREAD\nPOINT-BLANK BONUS"},
	{"title": "PULSE // REFLEX ADS", "subtitle": "NOVA-STYLE IRON SIGHT", "readout": "CENTERED FRONT POST\nOPEN REAR RING\nPRECISION AIM"},
	{"title": "LYNX // 4X PRECISION", "subtitle": "ONE SHOT. ONE KILL.", "readout": "BODY: 80% DAMAGE\nHEAD: INSTANT ELIM\nSHIELD BYPASS ON HEAD"},
]
const WEAPON_SCALES := [Vector3(1, 1, 1), Vector3(1.18, 1.08, 1.08), Vector3(.9, .94, .92), Vector3(1.02, 1.04, 1.15)]
const WEAPON_SIDE_COLORS := [0x59f5ff, 0xffb65e, 0x9a9cff, 0xffd777]
const WEAPON_STRIPE_COLORS := [0xff398e, 0xff4d68, 0x55d8ff, 0xffe9a6]
const BHOP_WINDOW_MS := 115.0
const BHOP_STEP := 0.12
const BHOP_MAX_MULTIPLIER := 2.0
const PLAYER_LIMIT := 6
const PLAYER_PALETTE := [0x39dfff, 0xff4c9a, 0xb76cff, 0xffb64a, 0x74ff9b, 0xff6c59]
const FIXED_DT := 1.0 / 120.0
const NET_HZ := 24.0
const INTERP_DELAY := 125.0


static func hexc(v: int, a: float = 1.0) -> Color:
	return Color(((v >> 16) & 255) / 255.0, ((v >> 8) & 255) / 255.0, (v & 255) / 255.0, a)


static func css_to_int(s: String) -> int:
	return s.trim_prefix("#").hex_to_int()


static func calculate_weapon_damage(weapon_id: int, headshot: bool, distance: float, max_hp: float = 100.0) -> float:
	var w: Dictionary = WEAPONS[weapon_id]
	var b: Dictionary = BALLISTICS[weapon_id]
	# LYNX is the only weapon allowed to eliminate a full-health player with one headshot.
	if weapon_id == 3 and headshot:
		return maxf(1.0, max_hp)
	if weapon_id == 3:
		return maxf(1.0, max_hp) * 0.8
	var damage: float = w.damage
	if weapon_id == 1:
		var close := 1.0 - clampf((distance - 4.0) / 12.0, 0.0, 1.0)
		damage *= 1.0 + 0.65 * close
	# Other weapons get a modest precision bonus, never a one-hit headshot multiplier.
	if headshot:
		damage *= 1.2
	damage *= pow(float(b.rangeModifier), distance * 18.5 / 500.0)
	return maxf(1.0, damage)


## Caps the combined damage of one trigger pull (all NOVA pellets included), so a healthy
## target always survives one non-sniper shot.
static func cap_non_sniper_shot_damage(damage: float, weapon_id: int, max_hp: float) -> float:
	return damage if weapon_id == 3 else minf(damage, maxf(1.0, max_hp) * 0.85)


static func player_slot(id: String) -> int:
	if id == "host":
		return 0
	var digits := ""
	for c in id:
		if c >= "0" and c <= "9":
			digits += c
	return int(digits) if digits != "" else 0


static func player_name(id: String) -> String:
	if id == "host":
		return "HOST"
	var n := player_slot(id)
	return "PLAYER " + (str(n) if n > 0 else "?")
