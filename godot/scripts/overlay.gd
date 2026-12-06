class_name Overlay
extends Control
## Screen-space combat overlay: CSS gradient layers (damage, low health, kill flash, jetpack
## burst, shield corners, sniper scope mask) via one shader, plus crisp vector items drawn
## with _draw (crosshair, scope reticle, hitmarker, ADS hit cue, target vitals).

const SHADER := """
shader_type canvas_item;
uniform vec2 size = vec2(1280.0, 720.0);
uniform float damage = 0.0;
uniform float low = 0.0;
uniform float kill = 0.0;
uniform float jet = 0.0;
uniform float shield = 0.0;
uniform float scope = 0.0;

vec4 over(vec4 dst, vec3 c, float a) { return vec4(dst.rgb * (1.0 - a) + c * a, dst.a * (1.0 - a) + a); }

float stops(float e, float a, float b) { return clamp((e - a) / max(b - a, 1e-4), 0.0, 1.0); }

void fragment() {
	vec2 uv = UV;
	vec2 c = uv - 0.5;
	float e = length(c * 2.0) / 1.41421356;
	vec4 col = vec4(0.0);
	vec3 add = vec3(0.0);
	// #damage: radial-gradient(ellipse, transparent 45%, #ff174c99 100%)
	col = over(col, vec3(1.0, 0.09, 0.3), stops(e, 0.45, 1.0) * 0.6 * damage);
	// #lowHealth (screen): transparent 42% -> rgba(255,26,65,.30)
	add += vec3(1.0, 0.1, 0.25) * stops(e, 0.42, 1.0) * 0.30 * low;
	// #killFlash (screen)
	float kf = 0.0; vec3 kc = vec3(1.0);
	if (e < 0.27) { kc = mix(vec3(1.0), vec3(1.0, 0.2, 0.54), e / 0.27); kf = mix(0.36, 0.28, e / 0.27); }
	else if (e < 0.52) { kc = mix(vec3(1.0, 0.2, 0.54), vec3(0.33, 0.95, 1.0), (e - 0.27) / 0.25); kf = mix(0.28, 0.18, (e - 0.27) / 0.25); }
	else { kc = vec3(0.33, 0.95, 1.0); kf = mix(0.18, 0.0, clamp((e - 0.52) / 0.24, 0.0, 1.0)); }
	float side = max(1.0 - uv.x / 0.18, 0.0) * 0.12 + max((uv.x - 0.82) / 0.18, 0.0) * 0.12;
	add += (kc * kf + vec3(0.6, 0.6, 0.8) * side) * kill;
	// #jetpackFlash (screen): ellipse at 50% 56%
	float je = length((uv - vec2(0.5, 0.56)) * 2.0) / 1.41421356;
	float ja = je < 0.34 ? 0.0 : (je < 0.7 ? mix(0.0, 0.15, (je - 0.34) / 0.36) : mix(0.15, 0.4, clamp((je - 0.7) / 0.3, 0.0, 1.0)));
	float streak = smoothstep(0.0, 0.01, abs(fract((uv.x + uv.y * 0.23) * 7.0) - 0.5) - 0.48) * 0.0 + step(0.985, fract((uv.x + uv.y * 0.23) * 11.0)) * 0.22;
	add += vec3(0.4, 0.92, 1.0) * (ja + streak * smoothstep(0.2, 0.6, je)) * jet;
	// #shieldCorners (screen): ellipses 30% x 38% at each corner
	float sc = 0.0;
	for (int i = 0; i < 4; i++) {
		vec2 corner = vec2(float(i % 2), float(i / 2));
		vec2 d = (uv - corner) / vec2(0.30, 0.38);
		sc += 0.48 * (1.0 - clamp(length(d) / 0.74, 0.0, 1.0));
	}
	add += vec3(0.18, 0.88, 1.0) * sc * shield;
	// #sniperScope mask: transparent inside 34vmin, black beyond 35vmin
	float vmin = min(size.x, size.y);
	float r = length(c * size) / vmin * 100.0;
	float sa = r < 34.0 ? 0.0 : mix(0.88, 0.98, clamp((r - 35.0) / 60.0, 0.0, 1.0));
	sa = r < 35.0 ? mix(0.0, 0.88, r - 34.0) : sa;
	col = over(col, vec3(0.0), clamp(sa * 1.0 + (r < 34.0 ? 0.0 : 0.22 * (1.0 - sa)), 0.0, 1.0) * scope);
	float fa = clamp(col.a + max(max(add.r, add.g), add.b), 0.0, 1.0);
	COLOR = vec4((col.rgb + add) / max(fa, 1e-4), fa);
}
"""

var mat: ShaderMaterial
var crosshair_visible := true
var crosshair_anim := 0.0  # remaining seconds of the hit/headshot reticle pulse
var crosshair_anim_max := 0.62
var crosshair_headshot := false
var hitmarker := 0.0
var hitmarker_headshot := false
var ads_feedback := 0.0
var ads_feedback_headshot := false
var scope_on := false
var scope_title := ""
var scope_subtitle := ""
var scope_readout := ""
var vitals_on := false
var vitals_pos := Vector2.ZERO
var vitals_ratio := 1.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mat = ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = SHADER
	mat.shader = sh
	bg.material = mat
	add_child(bg)
	var front := Control.new()
	front.name = "Front"
	front.mouse_filter = Control.MOUSE_FILTER_IGNORE
	front.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	front.draw.connect(_draw_front.bind(front))
	add_child(front)


func set_layers(damage: float, low: float, kill: float, jet: float, shield: float) -> void:
	mat.set_shader_parameter("size", size)
	mat.set_shader_parameter("damage", damage)
	mat.set_shader_parameter("low", low)
	mat.set_shader_parameter("kill", kill)
	mat.set_shader_parameter("jet", jet)
	mat.set_shader_parameter("shield", shield)
	mat.set_shader_parameter("scope", 1.0 if scope_on else 0.0)


func tick(dt: float) -> void:
	crosshair_anim = maxf(0.0, crosshair_anim - dt)
	hitmarker = maxf(0.0, hitmarker - dt)
	ads_feedback = maxf(0.0, ads_feedback - dt)
	($Front as Control).queue_redraw()


func _draw_front(c: Control) -> void:
	var center := c.size * 0.5
	var bold := Kit.display(700)
	if scope_on:
		var vmin := minf(c.size.x, c.size.y)
		var dia := minf(vmin * 0.68, c.size.x * 0.78)
		c.draw_arc(center, dia * 0.5, 0, TAU, 128, Color(224 / 255.0, 244 / 255.0, 232 / 255.0, 0.88), 2.0, true)
		var lc := Color(220 / 255.0, 239 / 255.0, 226 / 255.0, 0.78)
		c.draw_line(center - Vector2(dia * 0.5, 0), center + Vector2(dia * 0.5, 0), lc, 1.0)
		c.draw_line(center - Vector2(0, dia * 0.5), center + Vector2(0, dia * 0.5), lc, 1.0)
		c.draw_arc(center, 3.5, 0, TAU, 24, Color("#e8f6e9"), 1.0, true)
		_text(c, bold, scope_title, Vector2(center.x, c.size.y * 0.08 + 10), 10, Color("#d8e8dc"), true)
		_text(c, bold, scope_subtitle, Vector2(center.x, c.size.y * 0.92), 10, Color("#ffe3a0"), true)
		var y := c.size.y * 0.12 + 10
		for line in scope_readout.split("\n"):
			_text(c, bold, line, Vector2(c.size.x * 0.07, y), 10, Color("#d8e8dc"), false)
			y += 18
	if crosshair_visible:
		var k := 0.0
		if crosshair_anim > 0.0:
			var t := 1.0 - crosshair_anim / crosshair_anim_max
			k = sin(clampf(t / 0.35, 0.0, 1.0) * PI * 0.5) if t < 0.35 else 1.0 - (t - 0.35) / 0.65
		var s := 1.0 + (0.95 if crosshair_headshot else 0.45) * k
		var glow := Color("#ffe27a") if crosshair_headshot else (Color("#ff3e9e") if k > 0.0 else Color("#50eeff"))
		var col := Color("#dfffff").lerp(Color("#ffe27a") if crosshair_headshot else Color("#ffffff"), k)
		var half := 11.0 * s
		for g in 2:
			var w := (2.0 if g == 1 else 6.0) * (1.0 if g == 1 else 1.0)
			var cc := col if g == 1 else Color(glow, 0.35 + 0.3 * k)
			c.draw_line(center - Vector2(0, half), center + Vector2(0, half), cc, w)
			c.draw_line(center - Vector2(half, 0), center + Vector2(half, 0), cc, w)
		c.draw_circle(center, 2.0 * s, Color("#ff3e9e"))
	if hitmarker > 0.0:
		var t := hitmarker / 0.18
		var hc := Color("#ffe27a") if hitmarker_headshot else Color.WHITE
		hc.a = t
		var sz := 9.0 + (1.0 - t) * 5.0
		for d in [Vector2(1, 1), Vector2(1, -1)]:
			c.draw_line(center - d * sz, center - d * (sz * 0.35), hc, 2.5, true)
			c.draw_line(center + d * sz * 0.35, center + d * sz, hc, 2.5, true)
	if ads_feedback > 0.0:
		var a := ads_feedback / (0.76 if ads_feedback_headshot else 0.62)
		var fc := Color("#ffe27a") if ads_feedback_headshot else Color("#ff3e9e")
		fc.a = a
		c.draw_arc(center, 7.0 + (1.0 - a) * 6.0, 0, TAU, 32, fc, 2.0, true)
	if vitals_on:
		var w := 138.0
		var origin := vitals_pos - Vector2(w * 0.5, 0)
		c.draw_rect(Rect2(origin - Vector2(4, 4), Vector2(w + 8, 13)), Color(0.02, 0.05, 0.1, 0.78))
		c.draw_rect(Rect2(origin, Vector2(w, 5)), Color(1, 1, 1, 0.12))
		var fill := Color("#ff4f72") if vitals_ratio <= 0.3 else Color("#5dffbd")
		c.draw_rect(Rect2(origin, Vector2(w * vitals_ratio, 5)), fill)


func _text(c: Control, f: Font, s: String, pos: Vector2, fs: int, col: Color, centered: bool) -> void:
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var p := pos - Vector2(w * 0.5 if centered else 0.0, 0)
	c.draw_string(f, p + Vector2(0, 2), s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0, 0, 0, 0.7))
	c.draw_string(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
