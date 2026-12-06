class_name UI
extends CanvasLayer
## Every screen of the original HTML overlay rebuilt as Godot Controls:
## main menu, command center (profile/settings), HUD, pause, match end and touch controls.

const CYAN := Color("#55f1ff")
const PINK := Color("#ff3e9e")
const LIME := Color("#cbff59")
const WHITE := Color("#effaff")
const MUTED := Color("#8192aa")

var game: Node
var root: Control
var overlay: Overlay
var menu: Control
var menu_grid: GridContainer
var hub: Control
var hud: Control
var pause: Control
var match_end: Control
var touch: Control

var net_status: Label
var join_code: LineEdit
var hub_heading: Label
var hub_body: VBoxContainer
var hub_close: Button
var hub_notice: Label
var hub_tabs := {}
var hub_tab := "settings"

var hp: Label
var hp_max: Label
var hpbar: ColorRect
var timer: Label
var mode_label: Label
var room_label: Label
var kills: Label
var ping: Label
var fps_label: Label
var player_count: Label
var player_rows: VBoxContainer
var feed_box: VBoxContainer
var scoreboard_panel: PanelContainer
var emote_status: PanelContainer
var emote_dancer: Label
static var _weapon_icons := {}

## Kill-feed weapon badges (id, label, text colour, background, border, line-art SVG).
const FEED_WEAPON_META := [
	{"id": "vulcan", "label": "VULCAN", "color": Color("#82efff"), "bg": Color(85 / 255.0, 241 / 255.0, 1.0, 0.10), "border": Color(85 / 255.0, 241 / 255.0, 1.0, 0.27),
		"svg": '<path d="M3 8h7l3-3h12l2 3h9v4h-8l-2 3H14l-3-3H3z"/><path d="M15 15l2 4h5l-1-4M27 8V5h5v3M4 8V5h5v3"/><path d="M31 10h6"/>'},
	{"id": "nova", "label": "NOVA", "color": Color("#ffc27a"), "bg": Color(1.0, 166 / 255.0, 74 / 255.0, 0.11), "border": Color(1.0, 183 / 255.0, 94 / 255.0, 0.35),
		"svg": '<path d="M3 7h8l4-3h13l3 3h6v5h-8l-3 3H14l-3-3H3z"/><path d="M13 15l2 4h6l-1-4M28 7V4h4v3M35 8h3"/><path d="M7 7V4h6v3"/>'},
	{"id": "pulse", "label": "PULSE", "color": Color("#b4b7ff"), "bg": Color(151 / 255.0, 153 / 255.0, 1.0, 0.12), "border": Color(151 / 255.0, 153 / 255.0, 1.0, 0.36),
		"svg": '<path d="M3 8h8l3-3h15l3 3h5v4h-8l-3 3H14l-3-3H3z"/><path d="M15 15l2 4h5l-1-4M22 5V2h6v3M33 9h5"/><path d="M8 8V5h5"/>'},
	{"id": "lynx", "label": "LYNX", "color": Color("#ffe18a"), "bg": Color(1.0, 206 / 255.0, 92 / 255.0, 0.15), "border": Color(1.0, 219 / 255.0, 125 / 255.0, 0.52),
		"svg": '<path d="M2 9h7l4-2h17l3 2h5v3h-9l-3 2H14l-3-2H2z"/><path d="M16 14l2 5h5l-1-5M14 7V4h16v3M20 3V1h5v2M34 9h5"/><path d="M4 9V6h6"/>'},
	{"id": "knife", "label": "KNIFE", "color": Color("#ff9cbd"), "bg": Color(1.0, 76 / 255.0, 145 / 255.0, 0.12), "border": Color(1.0, 92 / 255.0, 155 / 255.0, 0.36),
		"svg": '<path d="M5 15l8-5 20-8-10 12-9 3-4-2"/><path d="M13 10l5 7M7 14l-3 3"/>'},
]
var streak: Label
var damage_stat: Label
var crouch_state: Label
var speed_pill: Control
var speed_state: Label
var ammo_box: Control
var weapon_name: Label
var mag: Label
var reserve: Label
var ammo_sub: Label
var ability_hud: Control
var shield_ab: PanelContainer
var shield_state: Label
var shock_ab: PanelContainer
var shock_state: Label
var brake_ab: PanelContainer
var brake_state: Label
var reload_bar: Control
var reload_fill: ColorRect
var toast: PanelContainer
var toast_label: Label
var kill_banner: Control
var kill_title: Label
var kill_sub: Label
var headshot_banner: Control
var death_overlay: Control
var death_status: Label
var match_title: Label
var match_sub: Label
var match_message: Label
var rematch_btn: Button
var crouch_btn: TouchPad
var sniper_btn: TouchPad
var knife_btn: TouchPad
var joy: TouchJoystick

var _kill_t := 0.0
var _headshot_t := 0.0
var _kill_flash_t := 0.0
var _jet_flash_t := 0.0
var _toast_t := 0.0
var _feed_lines: Array = []


# ---------------------------------------------------------------- style helpers

static func sb(bg: Color, border: Color = Color(0, 0, 0, 0), bw: int = 1, pad: Vector4 = Vector4(10, 8, 10, 8), radius: int = 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw if border.a > 0.0 else 0)
	s.content_margin_left = pad.x
	s.content_margin_top = pad.y
	s.content_margin_right = pad.z
	s.content_margin_bottom = pad.w
	s.set_corner_radius_all(radius)
	return s


static func lbl(text: String, size: int, color: Color = WHITE, weight: int = 400, disp: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_override("font", Kit.display(weight) if disp else Kit.font(weight))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func panel(style: StyleBox) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", style)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


static func btn(text: String, primary: bool = false, size: int = 12) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_override("font", Kit.font(800))
	b.add_theme_font_size_override("font_size", size)
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.6))
	var base := Color("#087e90") if primary else Color("#12364b")
	var border := Color(0.54, 0.97, 1.0, 0.61) if primary else Color(0.33, 0.92, 1.0, 0.4)
	b.add_theme_stylebox_override("normal", sb(base, border, 1, Vector4(16, 12, 16, 12)))
	b.add_theme_stylebox_override("hover", sb(base.lightened(0.12), CYAN, 1, Vector4(16, 12, 16, 12)))
	b.add_theme_stylebox_override("pressed", sb(base.darkened(0.15), CYAN, 1, Vector4(16, 12, 16, 12)))
	b.add_theme_stylebox_override("disabled", sb(Color(base, 0.6), Color(border, 0.4), 1, Vector4(16, 12, 16, 12)))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return b


static func vbox(sep: int = 6) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return v


static func hbox(sep: int = 6) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return h


static func full(c: Control) -> Control:
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	return c


func _place(c: Control, preset: int, offset: Vector2 = Vector2.ZERO) -> Control:
	return _pin(c, preset, offset)


## Anchor a content-sized control to a screen point: collapse its rect to the anchor (plus
## offset) and let it grow away from the screen edge to its minimum size.
func _pin(c: Control, preset: int, offset: Vector2 = Vector2.ZERO) -> Control:
	c.set_anchors_preset(preset)
	c.offset_left = offset.x
	c.offset_right = offset.x
	c.offset_top = offset.y
	c.offset_bottom = offset.y
	var ax := c.anchor_left
	var ay := c.anchor_top
	c.grow_horizontal = Control.GROW_DIRECTION_END if ax == 0.0 else (Control.GROW_DIRECTION_BEGIN if ax == 1.0 else Control.GROW_DIRECTION_BOTH)
	c.grow_vertical = Control.GROW_DIRECTION_END if ay == 0.0 else (Control.GROW_DIRECTION_BEGIN if ay == 1.0 else Control.GROW_DIRECTION_BOTH)
	c.reset_size()
	return c


# ---------------------------------------------------------------- build

func build(g: Node) -> void:
	game = g
	layer = 10
	root = full(Control.new())
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	# The bundled Noto Sans JP is a variable font whose default instance is Thin; pin Regular.
	var th := Theme.new()
	th.default_font = Kit.font(400)
	root.theme = th
	_build_hud()
	_build_menu()
	_build_hub()
	_build_pause()
	_build_match_end()
	_build_touch()
	get_viewport().size_changed.connect(_layout)
	_layout()


func _layout() -> void:
	var w := root.get_viewport_rect().size.x
	if menu_grid:
		menu_grid.columns = 1 if w < 820 else 2


func _build_menu() -> void:
	menu = full(ColorRect.new())
	(menu as ColorRect).color = Color(0.012, 0.024, 0.06, 0.62)
	root.add_child(menu)
	var scroll := full(ScrollContainer.new()) as ScrollContainer
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	menu.add_child(scroll)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
	var card := panel(sb(Color(0.06, 0.09, 0.17, 0.96), Color(0.33, 0.95, 1.0, 0.28), 1, Vector4(0, 0, 0, 0)))
	card.custom_minimum_size.x = minf(960, root.get_viewport_rect().size.x - 40)
	center.add_child(card)
	menu_grid = GridContainer.new()
	menu_grid.columns = 2
	menu_grid.add_theme_constant_override("h_separation", 0)
	card.add_child(menu_grid)

	var hero_wrap := panel(sb(Color(0.02, 0.05, 0.1, 0.35), Color(0, 0, 0, 0), 0, Vector4(40, 44, 40, 40)))
	hero_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu_grid.add_child(hero_wrap)
	var hero := vbox(14)
	hero_wrap.add_child(hero)
	hero.add_child(lbl("SLOPSHOOTER // ARENA FPS", 11, LIME, 700, true))
	var brand := RichTextLabel.new()
	brand.bbcode_enabled = true
	brand.fit_content = true
	brand.scroll_active = false
	brand.autowrap_mode = TextServer.AUTOWRAP_OFF
	brand.add_theme_font_override("normal_font", Kit.display(900))
	brand.add_theme_font_size_override("normal_font_size", 64)
	brand.add_theme_constant_override("line_separation", -14)
	brand.text = "SLOP\n[color=#55f1ff]SHOOTER[/color]"
	brand.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero.add_child(brand)
	hero.add_child(lbl("移動、照準、撃破。", 16, Color("#cfe2f2"), 500))
	var chips := HFlowContainer.new()
	chips.add_theme_constant_override("h_separation", 6)
	chips.add_theme_constant_override("v_separation", 6)
	for t in ["ARENA FPS", "CLASSIC ARENA", "JETPACK", "6 PLAYER FFA", "ONLINE P2P"]:
		var chip := panel(sb(Color(0.32, 0.91, 1.0, 0.045), Color(0.34, 0.91, 1.0, 0.27), 1, Vector4(10, 6, 10, 6)))
		chip.add_child(lbl(t, 10, Color("#a9f7ff"), 600, true))
		chips.add_child(chip)
	hero.add_child(chips)

	var right_wrap := panel(sb(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, Vector4(30, 34, 30, 30)))
	right_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu_grid.add_child(right_wrap)
	var right := vbox(9)
	right_wrap.add_child(right)
	right.add_child(lbl("SELECT DEPLOYMENT", 10, CYAN, 700, true))
	right.add_child(_action("BOT ARENA", "元のアリーナ / AI 5体と戦う", "›", true, func() -> void: game.on_solo()))
	right.add_child(_action("CREATE ONLINE ROOM", "最大6人のルームを作成 / 参加者5人まで", "+", false, func() -> void: game.on_host()))
	var join_row := hbox(8)
	join_code = LineEdit.new()
	join_code.placeholder_text = "ROOM CODE"
	join_code.max_length = 6
	join_code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_code.add_theme_font_override("font", Kit.font(700))
	join_code.add_theme_font_size_override("font_size", 14)
	join_code.add_theme_stylebox_override("normal", sb(Color("#0a1424"), Color(0.35, 0.92, 1.0, 0.3), 1, Vector4(12, 10, 12, 10)))
	join_code.add_theme_stylebox_override("focus", sb(Color("#0a1424"), CYAN, 1, Vector4(12, 10, 12, 10)))
	join_code.text_submitted.connect(func(_t: String) -> void: game.on_join(join_code.text))
	join_row.add_child(join_code)
	var join_btn := btn("JOIN", true)
	join_btn.pressed.connect(func() -> void: game.on_join(join_code.text))
	join_row.add_child(join_btn)
	right.add_child(join_row)
	net_status = lbl("オンライン対戦にはHTTPSとインターネット接続が必要です。最大6人（ホスト1 + 参加者5）。HTTPSとPeerJS Cloudが必要です。ホストが対戦状態を同期します。", 11, Color("#8ea5bb"))
	net_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	net_status.custom_minimum_size.x = 260
	right.add_child(net_status)
	right.add_child(_action("COMMAND CENTER", "外見・感度・グラフィック設定", "⌘", false, func() -> void: game.open_hub("settings")))
	var div := ColorRect.new()
	div.color = Color(0.33, 0.92, 1.0, 0.18)
	div.custom_minimum_size.y = 1
	right.add_child(div)
	right.add_child(lbl("COMBAT CONTROLS", 10, CYAN, 700, true))
	var controls := GridContainer.new()
	controls.columns = 2
	controls.add_theme_constant_override("h_separation", 8)
	controls.add_theme_constant_override("v_separation", 8)
	for pair in [["W A S D", "移動"], ["SHIFT", "視点基準の入力方向へブースト (上を向くと上昇) / 2秒CD"], ["SPACE", "ジャンプ / 空中でもう一度押すと真上にダブルジャンプ (着地で回復)"], ["MOUSE", "照準"], ["左クリック", "射撃 / ナイフは左スラッシュ"], ["R", "リロード"], ["1 KNIFE / 2-5 GUNS", "武器切替"], ["C", "しゃがみ切替"], ["Q", "シールド"], ["F", "ショックウェーブ / 3秒CD"], ["E", "空中停止 / 長押し最大2秒"], ["右クリック", "ADS / ナイフは右スラッシュ"], ["F1", "設定 / ESC 一時停止"], ["F3", "FPS表示の切替"], ["H", "変なダンスエモート"]]:
		var cell := panel(sb(Color(1, 1, 1, 0.024), Color(1, 1, 1, 0.05), 1, Vector4(9, 6, 9, 6)))
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var row := hbox(5)
		var key := panel(sb(Color("#26334a"), Color("#526078"), 1, Vector4(6, 1, 6, 1), 4))
		key.add_child(lbl(pair[0], 10, Color.WHITE, 700, true))
		row.add_child(key)
		var desc := lbl(pair[1], 11, Color("#9db1c8"))
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		desc.custom_minimum_size.x = 60
		row.add_child(desc)
		cell.add_child(row)
		controls.add_child(cell)
	right.add_child(controls)
	right.add_child(lbl("BOT ARENA または ONLINE ROOM。最大6人で対戦。", 11, Color("#8ea5bb")))


func _action(title: String, sub: String, arrow: String, primary: bool, cb: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size.y = 62
	var base := Color("#0b6476") if primary else Color("#112a40")
	var border := Color(0.54, 0.97, 1.0, 0.61) if primary else Color(0.35, 0.92, 1.0, 0.25)
	b.add_theme_stylebox_override("normal", sb(base, border, 1))
	b.add_theme_stylebox_override("hover", sb(base.lightened(0.1), CYAN, 1))
	b.add_theme_stylebox_override("pressed", sb(base.darkened(0.1), CYAN, 1))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var row := full(hbox(12)) as HBoxContainer
	row.offset_left = 18
	row.offset_right = -18
	var col := vbox(3)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(lbl(title, 14, Color.WHITE, 800))
	col.add_child(lbl(sub, 11, Color("#9bb4c9")))
	row.add_child(col)
	var a := lbl(arrow, 22, CYAN, 700, true)
	a.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(a)
	b.add_child(row)
	b.pressed.connect(cb)
	return b


func _build_hub() -> void:
	hub = full(ColorRect.new())
	(hub as ColorRect).color = Color(0.01, 0.02, 0.05, 0.72)
	hub.visible = false
	hub.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			game.close_hub())
	root.add_child(hub)
	var center := full(CenterContainer.new())
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hub.add_child(center)
	var shell := panel(sb(Color(0.05, 0.08, 0.15, 0.97), Color(0.33, 0.95, 1.0, 0.35), 1, Vector4(0, 0, 0, 0)))
	shell.mouse_filter = Control.MOUSE_FILTER_STOP
	shell.custom_minimum_size = Vector2(minf(920, root.get_viewport_rect().size.x - 24), 0)
	center.add_child(shell)
	var row := hbox(0)
	shell.add_child(row)
	var side := panel(sb(Color(0.02, 0.04, 0.09, 0.9), Color(0, 0, 0, 0), 0, Vector4(16, 22, 16, 22)))
	side.custom_minimum_size.x = 170
	row.add_child(side)
	var side_box := vbox(8)
	side.add_child(side_box)
	side_box.add_child(lbl("SLOPSHOOTER", 14, CYAN, 900, true))
	for tab in [["profile", "OPERATIVE"], ["settings", "SETTINGS"]]:
		var b := btn(tab[1], false, 11)
		b.pressed.connect(func() -> void: render_hub(tab[0]))
		hub_tabs[tab[0]] = b
		side_box.add_child(b)
	var main_wrap := panel(sb(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, Vector4(22, 20, 22, 20)))
	main_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(main_wrap)
	var main := vbox(12)
	main_wrap.add_child(main)
	var top := hbox(10)
	var titles := vbox(2)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_child(lbl("SLOPSHOOTER // CONTROL PANEL", 10, CYAN, 700, true))
	hub_heading = lbl("CONTROL SETTINGS", 24, Color.WHITE, 900, true)
	titles.add_child(hub_heading)
	top.add_child(titles)
	hub_close = btn("CLOSE ✕", false, 11)
	hub_close.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hub_close.pressed.connect(func() -> void: game.close_hub())
	top.add_child(hub_close)
	main.add_child(top)
	hub_body = vbox(12)
	main.add_child(hub_body)
	hub_notice = lbl("", 11, Color("#8ea5bb"))
	hub_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	main.add_child(hub_notice)


func _card(title: String) -> VBoxContainer:
	var c := panel(sb(Color(0.03, 0.06, 0.12, 0.85), Color(0.35, 0.92, 1.0, 0.2), 1, Vector4(16, 14, 16, 14)))
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_PASS
	var v := vbox(9)
	c.add_child(v)
	v.add_child(lbl(title, 12, CYAN, 800, true))
	return v


func _row(parent: Control, label: String, ctl: Control) -> void:
	var r := hbox(10)
	var l := lbl(label, 11, Color("#9db1c8"), 700)
	l.custom_minimum_size.x = 120
	r.add_child(l)
	ctl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_child(ctl)
	parent.add_child(r)


func _select(items: Array, selected: int) -> OptionButton:
	var o := OptionButton.new()
	for i in items.size():
		o.add_item(str(items[i]), i)
	o.select(selected)
	o.add_theme_font_size_override("font_size", 12)
	o.add_theme_stylebox_override("normal", sb(Color("#0a1424"), Color(0.35, 0.92, 1.0, 0.3), 1, Vector4(10, 6, 10, 6)))
	o.add_theme_stylebox_override("hover", sb(Color("#0f1e33"), CYAN, 1, Vector4(10, 6, 10, 6)))
	o.add_theme_stylebox_override("pressed", sb(Color("#0a1424"), CYAN, 1, Vector4(10, 6, 10, 6)))
	o.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return o


func _slider(lo: float, hi: float, step: float, value: float) -> HSlider:
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.custom_minimum_size.y = 22
	return s


func render_hub(tab: String) -> void:
	hub_tab = tab
	for k in hub_tabs:
		var b: Button = hub_tabs[k]
		b.add_theme_color_override("font_color", CYAN if k == tab else Color.WHITE)
	for c in hub_body.get_children():
		c.queue_free()
	var p: Dictionary = game.profile
	var grid := GridContainer.new()
	grid.columns = 1 if root.get_viewport_rect().size.x < 820 else 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	hub_body.add_child(grid)
	if tab == "profile":
		hub_heading.text = "OPERATIVE PROFILE"
		var a := _card("OPERATOR IDENTITY")
		grid.add_child(a.get_parent())
		var name_edit := LineEdit.new()
		name_edit.max_length = 16
		name_edit.text = str(p.name)
		_row(a, "CALLSIGN", name_edit)
		var classes := []
		for id in Defs.CHARACTER_ORDER:
			var d: Dictionary = Defs.CHARACTER_DEFS[id]
			classes.append("%s / %s / HP %d" % [d.name, d.label, d.hp])
		var cls := _select(classes, Defs.CHARACTER_ORDER.find(p.character))
		_row(a, "CLASS", cls)
		var skins := []
		for s in Defs.SKINS:
			skins.append(Defs.SKIN_NAMES[s])
		var skin := _select(skins, Defs.SKINS.find(p.bodySkin))
		_row(a, "BODY FINISH", skin)
		var note := lbl("CLASS affects movement speed and maximum HP. Your callsign, color and character are shown to other players.", 11, Color("#8ea5bb"))
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		note.custom_minimum_size.x = 240
		a.add_child(note)
		var save := btn("SAVE OPERATIVE", true)
		save.pressed.connect(func() -> void:
			game.save_operative(name_edit.text, Defs.CHARACTER_ORDER[cls.selected], Defs.SKINS[skin.selected]))
		a.add_child(save)
		var b := _card("PLAYER COLOR")
		grid.add_child(b.get_parent())
		var sw := HFlowContainer.new()
		sw.add_theme_constant_override("h_separation", 8)
		sw.add_theme_constant_override("v_separation", 8)
		for c in Defs.COLOR_OPTIONS:
			var s := Button.new()
			s.custom_minimum_size = Vector2(44, 44)
			var selected: bool = p.color == c
			s.add_theme_stylebox_override("normal", sb(Color(c), Color.WHITE if selected else Color(1, 1, 1, 0.15), 3 if selected else 1, Vector4.ZERO, 6))
			s.add_theme_stylebox_override("hover", sb(Color(c).lightened(0.15), CYAN, 2, Vector4.ZERO, 6))
			s.add_theme_stylebox_override("pressed", sb(Color(c), Color.WHITE, 3, Vector4.ZERO, 6))
			s.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
			s.tooltip_text = c
			s.pressed.connect(func() -> void: game.set_profile_color(c))
			sw.add_child(s)
		b.add_child(sw)
		return
	hub_heading.text = "CONTROL SETTINGS"
	var aim := _card("AIM SENSITIVITY")
	grid.add_child(aim.get_parent())
	var sens := _slider(0.0007, 0.006, 0.00005, p.sensitivity)
	_row(aim, "GENERAL", sens)
	var sens_v := lbl("%.5f" % p.sensitivity, 12, LIME, 700)
	aim.add_child(sens_v)
	sens.value_changed.connect(func(v: float) -> void: sens_v.text = "%.5f" % v)
	var snip := _slider(0.00015, 0.003, 0.00005, p.sniperSensitivity)
	_row(aim, "SNIPER 4X", snip)
	var snip_v := lbl("%.5f" % p.sniperSensitivity, 12, LIME, 700)
	aim.add_child(snip_v)
	snip.value_changed.connect(func(v: float) -> void: snip_v.text = "%.5f" % v)
	var note2 := lbl("SNIPER sensitivity is independent from general mouse, touch and gamepad look sensitivity.", 11, Color("#8ea5bb"))
	note2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note2.custom_minimum_size.x = 240
	aim.add_child(note2)
	var gs := _card("GAME SETTINGS")
	grid.add_child(gs.get_parent())
	var map_names := []
	for m in Defs.MAPS:
		map_names.append(Defs.MAP_NAMES[m])
	var map_sel := _select(map_names, Defs.MAPS.find(game.selected_map))
	_row(gs, "ARENA", map_sel)
	var vol := _slider(0, 100, 1, p.volume)
	_row(gs, "MASTER VOLUME", vol)
	var vol_v := lbl("%d%%" % int(p.volume), 12, LIME, 700)
	gs.add_child(vol_v)
	vol.value_changed.connect(func(v: float) -> void:
		vol_v.text = "%d%%" % int(v)
		game.set_volume_live(v))
	vol.drag_ended.connect(func(_c: bool) -> void: game.persist_profile())
	var q_names := []
	for q in Defs.QUALITIES:
		q_names.append(q.to_upper())
	var qual := _select(q_names, Defs.QUALITIES.find(p.quality))
	_row(gs, "QUALITY", qual)
	var fps_names := []
	var fps_idx := 0
	for i in Defs.FPS_OPTIONS.size():
		fps_names.append(Defs.FPS_OPTIONS[i][1])
		if int(Defs.FPS_OPTIONS[i][0]) == int(p.fpsLimit):
			fps_idx = i
	var fps := _select(fps_names, fps_idx)
	_row(gs, "FPS LIMIT", fps)
	var show_fps := CheckButton.new()
	show_fps.text = "F3"
	show_fps.button_pressed = bool(p.get("showFps", false))
	_row(gs, "SHOW FPS", show_fps)
	var apply := btn("APPLY SETTINGS", true)
	apply.pressed.connect(func() -> void:
		game.apply_settings({"map": Defs.MAPS[map_sel.selected], "sensitivity": sens.value, "sniperSensitivity": snip.value,
			"volume": vol.value, "quality": Defs.QUALITIES[qual.selected], "fpsLimit": Defs.FPS_OPTIONS[fps.selected][0], "showFps": show_fps.button_pressed}))
	gs.add_child(apply)


func _build_hud() -> void:
	overlay = Overlay.new()
	root.add_child(overlay)
	hud = full(Control.new())
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.visible = false
	root.add_child(hud)
	var box_style := sb(Color(0.03, 0.07, 0.13, 0.85), Color(0.4, 0.92, 1.0, 0.24), 1, Vector4(14, 10, 14, 10))
	# Vitals
	var vit := panel(box_style)
	var vv := vbox(2)
	vit.add_child(vv)
	vv.add_child(lbl("VITALS", 9, Color("#8aa9bd"), 700, true))
	var hp_row := hbox(2)
	hp = lbl("100", 23, Color.WHITE, 800, true)
	hp_row.add_child(hp)
	hp_max = lbl(" / 100", 12, Color("#7f9ab0"), 700, true)
	hp_max.size_flags_vertical = Control.SIZE_SHRINK_END
	hp_row.add_child(hp_max)
	vv.add_child(hp_row)
	var bar_bg := ColorRect.new()
	bar_bg.color = Color(1, 1, 1, 0.09)
	bar_bg.custom_minimum_size = Vector2(160, 5)
	vv.add_child(bar_bg)
	hpbar = ColorRect.new()
	hpbar.color = Color("#6dffa0")
	hpbar.size = Vector2(160, 5)
	bar_bg.add_child(hpbar)
	hud.add_child(vit)
	_place(vit, Control.PRESET_TOP_LEFT, Vector2(18, 18))
	# Timer / mode
	var mid := vbox(1)
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	timer = lbl("04:00", 19, Color.WHITE, 700, true)
	timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mid.add_child(timer)
	mode_label = lbl("BOT ARENA", 9, CYAN, 700, true)
	mode_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mid.add_child(mode_label)
	room_label = lbl("", 9, Color("#d5ff75"), 700, true)
	room_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mid.add_child(room_label)
	hud.add_child(mid)
	_pin(mid, Control.PRESET_CENTER_TOP, Vector2(0, 18))
	# Eliminations / ping
	var right := hbox(8)
	for pair in [["ELIMINATIONS", "00", true], ["PING", "--", false]]:
		var b := panel(box_style)
		var bv := vbox(2)
		b.add_child(bv)
		bv.add_child(lbl(pair[0], 9, Color("#8aa9bd"), 700, true))
		var v := lbl(pair[1], 23, CYAN if pair[2] else Color.WHITE, 800, true)
		bv.add_child(v)
		right.add_child(b)
		if pair[2]:
			kills = v
		else:
			ping = v
	hud.add_child(right)
	_pin(right, Control.PRESET_TOP_RIGHT, Vector2(-18, 18))
	# FPS counter (Settings > SHOW FPS, or F3)
	fps_label = lbl("-- FPS", 11, LIME, 700, true)
	fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	fps_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	fps_label.add_theme_constant_override("shadow_outline_size", 4)
	fps_label.visible = false
	hud.add_child(fps_label)
	_pin(fps_label, Control.PRESET_TOP_RIGHT, Vector2(-20, 84))
	# Scoreboard
	var sc := panel(sb(Color(0.016, 0.04, 0.086, 0.78), Color(0.41, 0.94, 1.0, 0.2), 1, Vector4(10, 8, 10, 8)))
	sc.custom_minimum_size.x = 320
	var scv := vbox(2)
	sc.add_child(scv)
	var head := hbox(4)
	var ht := lbl("ARENA ROSTER", 9, Color("#75eaff"), 700, true)
	ht.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(ht)
	player_count = lbl("1/6", 9, Color("#d5ff75"), 700, true)
	head.add_child(player_count)
	scv.add_child(head)
	player_rows = vbox(0)
	scv.add_child(player_rows)
	hud.add_child(sc)
	_pin(sc, Control.PRESET_CENTER, Vector2.ZERO)  # centred overlay while Tab is held
	scoreboard_panel = sc
	sc.visible = false  # shown only while Tab is held
	# Emote status chip (bottom centre)
	var es := sb(Color(0.07, 0.035, 0.12, 0.94), Color(210 / 255.0, 110 / 255.0, 1.0, 0.7), 1, Vector4(16, 9, 16, 9))
	es.shadow_color = Color(178 / 255.0, 75 / 255.0, 1.0, 0.25)
	es.shadow_size = 12
	emote_status = panel(es)
	var eh := hbox(12)
	emote_dancer = lbl("乁( ･ω･ )ㄏ", 24, Color("#f1c5ff"), 900)
	emote_dancer.add_theme_color_override("font_shadow_color", Color("#bf65ff"))
	emote_dancer.add_theme_constant_override("shadow_outline_size", 8)
	eh.add_child(emote_dancer)
	var ev := vbox(4)
	ev.add_child(lbl("GOBLIN DANCE", 10, Color("#f3d9ff"), 800, true))
	ev.add_child(lbl("MOVE OR FIRE TO CANCEL", 8, Color("#b8a0c9"), 600))
	eh.add_child(ev)
	emote_status.add_child(eh)
	emote_status.visible = false
	hud.add_child(emote_status)
	_pin(emote_status, Control.PRESET_CENTER_BOTTOM, Vector2(0, -142))
	# Kill feed
	feed_box = vbox(6)
	feed_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	hud.add_child(feed_box)
	_pin(feed_box, Control.PRESET_TOP_RIGHT, Vector2(-20, 100))
	# Bottom-left stat pills
	var pills := hbox(6)
	var pill_style := sb(Color(0.027, 0.067, 0.114, 0.8), Color(0.42, 0.94, 1.0, 0.21), 1, Vector4(12, 6, 12, 6))
	for pair in [["STREAK", "0"], ["DAMAGE", "0"], ["CROUCH", "OFF"], ["SPEED", "1.5X"]]:
		var p := panel(pill_style)
		var r := hbox(6)
		var l := lbl(pair[0], 10, Color.WHITE, 700, true)
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		r.add_child(l)
		var v := lbl(pair[1], 15, LIME, 800, true)
		r.add_child(v)
		p.add_child(r)
		pills.add_child(p)
		match pair[0]:
			"STREAK":
				streak = v
			"DAMAGE":
				damage_stat = v
			"CROUCH":
				crouch_state = v
			_:
				speed_state = v
				speed_pill = p
				p.visible = false
	hud.add_child(pills)
	_pin(pills, Control.PRESET_BOTTOM_LEFT, Vector2(24, -24))
	# Ammo
	ammo_box = vbox(4)
	ammo_box.alignment = BoxContainer.ALIGNMENT_END
	weapon_name = lbl("VULCAN HYPER-MG", 10, CYAN, 700, true)
	weapon_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ammo_box.add_child(weapon_name)
	var am := hbox(4)
	am.alignment = BoxContainer.ALIGNMENT_END
	mag = lbl("160", 58, Color.WHITE, 900, true)
	am.add_child(mag)
	var slash := lbl(" /", 20, Color("#7891aa"), 700, true)
	slash.size_flags_vertical = Control.SIZE_SHRINK_END
	am.add_child(slash)
	reserve = lbl("640", 20, Color("#7891aa"), 700, true)
	reserve.size_flags_vertical = Control.SIZE_SHRINK_END
	am.add_child(reserve)
	ammo_box.add_child(am)
	ammo_sub = lbl("AUTO FIRE // 960 RPM", 12, Color("#9ab0c8"), 700, true)
	ammo_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ammo_box.add_child(ammo_sub)
	for l in [weapon_name, mag, reserve, ammo_sub]:
		l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
		l.add_theme_constant_override("shadow_offset_y", 2)
	hud.add_child(ammo_box)
	_pin(ammo_box, Control.PRESET_BOTTOM_RIGHT, Vector2(-24, -24))
	# Abilities
	ability_hud = hbox(7)
	for pair in [["Q SHIELD", "shield"], ["F SHOCKWAVE", "shock"], ["E AIR BRAKE", "brake"]]:
		var p := panel(sb(Color(0.027, 0.067, 0.114, 0.87), Color(0.4, 0.92, 1.0, 0.33), 1, Vector4(10, 7, 10, 7)))
		var r := hbox(5)
		r.add_child(lbl(pair[0], 9, WHITE, 700, true))
		var st := lbl("READY", 9, LIME, 700, true)
		r.add_child(st)
		p.add_child(r)
		ability_hud.add_child(p)
		match pair[1]:
			"shield":
				shield_ab = p
				shield_state = st
			"shock":
				shock_ab = p
				shock_state = st
				p.mouse_filter = Control.MOUSE_FILTER_STOP
				p.gui_input.connect(func(e: InputEvent) -> void:
					if (e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT) or (e is InputEventScreenTouch and e.pressed):
						game.sfx.audio()
						game.activate_shockwave())
			_:
				brake_ab = p
				brake_state = st
	hud.add_child(ability_hud)
	_pin(ability_hud, Control.PRESET_CENTER_BOTTOM, Vector2(0, -22))
	# Reload bar
	reload_bar = ColorRect.new()
	(reload_bar as ColorRect).color = Color(1, 1, 1, 0.1)
	reload_bar.custom_minimum_size = Vector2(190, 4)
	reload_bar.modulate.a = 0.0
	hud.add_child(reload_bar)
	reload_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	reload_bar.offset_left = -95
	reload_bar.offset_right = 95
	reload_bar.offset_top = -62
	reload_bar.offset_bottom = -58
	reload_fill = ColorRect.new()
	reload_fill.color = LIME
	reload_fill.size = Vector2(0, 4)
	reload_bar.add_child(reload_fill)
	# Toast
	toast = panel(sb(Color(0.027, 0.067, 0.114, 0.91), Color(0.36, 0.94, 1.0, 0.42), 1, Vector4(18, 10, 18, 10)))
	toast_label = lbl("", 12, Color.WHITE, 600)
	toast.add_child(toast_label)
	toast.modulate.a = 0.0
	hud.add_child(toast)
	# Kill banner
	kill_banner = panel(sb(Color(0.02, 0.047, 0.106, 0.9), Color(0, 0, 0, 0), 0, Vector4(28, 13, 28, 13)))
	var kb := vbox(6)
	kill_banner.add_child(kb)
	var top_line := ColorRect.new()
	top_line.color = Color("#ff5baf")
	top_line.custom_minimum_size.y = 1
	kb.add_child(top_line)
	kill_title = lbl("ELIMINATION", 42, Color.WHITE, 900, true)
	kill_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	kill_title.add_theme_color_override("font_shadow_color", Color(1, 0.24, 0.62, 0.7))
	kill_title.add_theme_constant_override("shadow_outline_size", 8)
	kb.add_child(kill_title)
	kill_sub = lbl("CONFIRMED", 10, LIME, 800, true)
	kill_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	kb.add_child(kill_sub)
	var bot_line := ColorRect.new()
	bot_line.color = Color("#56efff")
	bot_line.custom_minimum_size.y = 1
	kb.add_child(bot_line)
	kill_banner.custom_minimum_size.x = 250
	kill_banner.modulate.a = 0.0
	hud.add_child(kill_banner)
	# Headshot banner
	headshot_banner = panel(sb(Color(0.08, 0.02, 0.04, 0.82), Color(1, 0.84, 0.4, 0.6), 1, Vector4(30, 10, 30, 12)))
	var hb := vbox(2)
	headshot_banner.add_child(hb)
	for item in [["PRECISION HIT", 10, Color("#ffe27a"), 800], ["HEADSHOT", 54, Color("#ffe27a"), 900], ["CRITICAL DAMAGE", 9, Color.WHITE, 700]]:
		var l := lbl(item[0], item[1], item[2], item[3], true)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hb.add_child(l)
	headshot_banner.modulate.a = 0.0
	hud.add_child(headshot_banner)
	# Death overlay
	death_overlay = full(ColorRect.new())
	(death_overlay as ColorRect).color = Color(0.03, 0.01, 0.04, 0.55)
	death_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	death_overlay.visible = false
	var dc := full(CenterContainer.new())
	dc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	death_overlay.add_child(dc)
	var dv := vbox(12)
	var dl := lbl("ELIMINATED", 64, Color("#ff477e"), 900, true)
	dl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dl.add_theme_color_override("font_shadow_color", Color(1, 0.15, 0.42, 0.6))
	dl.add_theme_constant_override("shadow_outline_size", 14)
	dv.add_child(dl)
	var ds := lbl("KILLCAM // 再出撃準備中...", 12, Color("#e9d6e4"), 600)
	ds.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dv.add_child(ds)
	death_status = ds
	dc.add_child(dv)
	hud.add_child(death_overlay)


func _build_pause() -> void:
	pause = full(ColorRect.new())
	(pause as ColorRect).color = Color(0.01, 0.02, 0.05, 0.6)
	pause.visible = false
	root.add_child(pause)
	var c := full(CenterContainer.new())
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pause.add_child(c)
	var box := panel(sb(Color("#0b1425"), Color(0.36, 0.93, 1.0, 0.4), 1, Vector4(28, 28, 28, 28)))
	box.custom_minimum_size.x = 360
	box.mouse_filter = Control.MOUSE_FILTER_STOP
	c.add_child(box)
	var v := vbox(10)
	box.add_child(v)
	var t := lbl("PAUSED", 24, CYAN, 800, true)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var s := lbl("ESCで再開できます", 12, Color("#8ba4bc"))
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(s)
	for pair in [["RESUME", func() -> void: game.resume()], ["SETTINGS / COMMAND CENTER", func() -> void: game.open_hub("settings")], ["EXIT TO MENU", func() -> void: game.exit_to_menu()]]:
		var b := btn(pair[0], pair[0] == "RESUME")
		b.pressed.connect(pair[1])
		v.add_child(b)


func _build_match_end() -> void:
	match_end = full(ColorRect.new())
	(match_end as ColorRect).color = Color(0.01, 0.02, 0.05, 0.55)
	match_end.visible = false
	root.add_child(match_end)
	var c := full(CenterContainer.new())
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	match_end.add_child(c)
	var card := panel(sb(Color(0.067, 0.11, 0.19, 0.96), Color(0.4, 0.93, 1.0, 0.54), 1, Vector4(30, 30, 30, 30)))
	card.custom_minimum_size.x = minf(460, root.get_viewport_rect().size.x * 0.92)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	c.add_child(card)
	var v := vbox(8)
	card.add_child(v)
	var kick := lbl("SLOPSHOOTER // ROUND COMPLETE", 10, LIME, 700, true)
	kick.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(kick)
	match_title = lbl("MATCH COMPLETE", 44, Color.WHITE, 900, true)
	match_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(match_title)
	match_sub = lbl("RESULT CONFIRMED", 11, CYAN, 700, true)
	match_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(match_sub)
	match_message = lbl("次のラウンドを開始できます。", 12, Color("#9db1c8"))
	match_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	match_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	match_message.custom_minimum_size.x = 300
	v.add_child(match_message)
	rematch_btn = btn("PLAY AGAIN", true)
	rematch_btn.pressed.connect(func() -> void: game.start_next_round())
	v.add_child(rematch_btn)
	var ex := btn("EXIT TO MENU")
	ex.pressed.connect(func() -> void: game.exit_to_menu())
	v.add_child(ex)


func _build_touch() -> void:
	touch = full(Control.new())
	touch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	touch.visible = false
	root.add_child(touch)
	joy = TouchJoystick.new()
	touch.add_child(joy)
	joy.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	joy.offset_left = 28
	joy.offset_top = -158
	joy.offset_right = 158
	joy.offset_bottom = -28
	var specs := [
		["FIRE", Vector2(-112, -150), Vector2(92, 92), "fire"], ["JUMP", Vector2(-214, -110), Vector2(72, 72), "jump"],
		["R", Vector2(-110, -238), Vector2(56, 56), "reload"], ["Q", Vector2(-201, -196), Vector2(56, 56), "shield"],
		["SHOCK", Vector2(-151, -311), Vector2(56, 56), "shock"], ["CROUCH", Vector2(-300, -96), Vector2(70, 46), "crouch"],
		["KNIFE", Vector2(-300, -152), Vector2(70, 46), "knife"], ["AIM", Vector2(-214, -262), Vector2(64, 46), "aim"],
	]
	for s in specs:
		var b := TouchPad.new()
		b.text = s[0]
		touch.add_child(b)
		b.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		b.offset_left = s[1].x
		b.offset_top = s[1].y
		b.offset_right = s[1].x + s[2].x
		b.offset_bottom = s[1].y + s[2].y
		var id: String = s[3]
		b.pressed.connect(func() -> void: game.touch_button(id, true))
		b.released.connect(func() -> void: game.touch_button(id, false))
		match id:
			"crouch":
				crouch_btn = b
			"aim":
				sniper_btn = b
			"knife":
				knife_btn = b


# ---------------------------------------------------------------- runtime helpers

func show_toast(text: String) -> void:
	toast_label.text = text
	_toast_t = 1.7


func feed(text: String, own_name: String) -> void:
	var parts := text.split("›")
	var line := panel(sb(Color(0.03, 0.067, 0.114, 0.8), Color(0, 0, 0, 0), 0, Vector4(9, 6, 11, 6)))
	var border := PINK
	var r := hbox(8)
	if parts.size() >= 2:
		var killer := parts[0].strip_edges()
		parts.remove_at(0)
		var victim := " › ".join(parts).strip_edges()
		var own := own_name.strip_edges().to_lower()
		var self_kill := killer.to_lower() == "you" or (own != "" and killer.to_lower() == own)
		var self_death := victim.to_lower() == "you" or (own != "" and victim.to_lower() == own)
		if self_kill:
			border = Color("#caff68")
		if self_death:
			border = Color("#ff526d")
		r.add_child(lbl(killer, 11, Color("#d9ff8e") if self_kill else WHITE, 700))
		var verb := panel(sb(Color(0.79, 1, 0.41, 0.08) if self_kill else Color(1, 1, 1, 0.05), Color(0.79, 1, 0.41, 0.27) if self_kill else Color(1, 1, 1, 0.12), 1, Vector4(5, 0, 5, 0)))
		verb.add_child(lbl("ELIM", 9, Color("#d9ff8e") if self_kill else Color("#9db1c8"), 800, true))
		r.add_child(verb)
		r.add_child(lbl(victim, 11, Color("#ff7890") if self_death else Color("#ffcedd"), 700))
	else:
		r.add_child(lbl(text, 11, WHITE, 600))
	line.add_child(r)
	# Coloured right edge (border-right: 2px) via the panel's own stylebox.
	var st := (line.get_theme_stylebox("panel") as StyleBoxFlat).duplicate() as StyleBoxFlat
	st.border_color = border
	st.border_width_left = 0
	st.border_width_top = 0
	st.border_width_bottom = 0
	st.border_width_right = 2
	line.add_theme_stylebox_override("panel", st)
	line.size_flags_horizontal = Control.SIZE_SHRINK_END
	feed_box.add_child(line)
	feed_box.move_child(line, 0)
	_feed_lines.push_front({"node": line, "t": 4.3})
	while _feed_lines.size() > 5:
		var old: Dictionary = _feed_lines.pop_back()
		(old.node as Node).queue_free()


## White line-art icon rendered from the original's 40x20 SVG; tinted per weapon via modulate.
static func _weapon_icon(i: int) -> Texture2D:
	if not _weapon_icons.has(i):
		var svg := '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 40 20" width="40" height="20"><g fill="none" stroke="#ffffff" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">%s</g></svg>' % FEED_WEAPON_META[i].svg
		var img := Image.new()
		img.load_svg_from_string(svg, 2.0)
		_weapon_icons[i] = ImageTexture.create_from_image(img)
	return _weapon_icons[i]


## Large kill-feed row: killer, weapon badge, elimination marker, victim.
func feed_kill(killer: String, victim: String, weapon_id: int, own_name: String) -> void:
	var meta: Dictionary = FEED_WEAPON_META[clampi(weapon_id, 0, FEED_WEAPON_META.size() - 1)]
	var own := own_name.strip_edges().to_lower()
	var self_kill := killer.to_lower() == "you" or (own != "" and killer.to_lower() == own)
	var self_death := victim.to_lower() == "you" or (own != "" and victim.to_lower() == own)
	var bg := Color(0.03, 0.065, 0.125, 0.95)
	var edge := Color(114 / 255.0, 222 / 255.0, 1.0, 0.34)
	var right_edge := Color("#ff4f91")
	if self_kill:
		edge = Color(202 / 255.0, 1.0, 104 / 255.0, 0.52)
		right_edge = Color("#caff68")
	if self_death:
		edge = Color(1.0, 82 / 255.0, 109 / 255.0, 0.55)
		right_edge = Color("#ff526d")
		bg = Color(0.16, 0.035, 0.09, 0.96)
	# Outer panel: background + 4px coloured right edge; inner panel: 1px outline and padding
	# (a PanelContainer stretches its children, so the edge cannot be a separate ColorRect).
	var outer := sb(bg, right_edge, 0, Vector4(0, 0, 0, 0))
	outer.border_width_right = 4
	var line := panel(outer)
	var inner := panel(sb(Color(0, 0, 0, 0), edge, 1, Vector4(13, 10, 13, 10)))
	line.add_child(inner)
	line.custom_minimum_size = Vector2(430, 54)
	var r := hbox(9)
	r.alignment = BoxContainer.ALIGNMENT_CENTER
	var k := lbl(killer, 12, Color("#d9ff8e") if self_kill else Color("#f2f9ff"), 800)
	k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	k.clip_text = true
	k.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	r.add_child(k)
	var badge := panel(sb(meta.bg, meta.border, 1, Vector4(6, 5, 6, 5), 4))
	badge.custom_minimum_size.x = 78
	var bh := hbox(4)
	bh.alignment = BoxContainer.ALIGNMENT_CENTER
	var icon := TextureRect.new()
	icon.texture = _weapon_icon(clampi(weapon_id, 0, FEED_WEAPON_META.size() - 1))
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(30, 18)
	icon.modulate = meta.color
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bh.add_child(icon)
	bh.add_child(lbl(meta.label, 7, meta.color, 800, true))
	badge.add_child(bh)
	r.add_child(badge)
	var marker := lbl("×", 17, Color("#d9ff8e") if self_kill else Color("#ff8db5"), 900, true)
	marker.custom_minimum_size.x = 22
	marker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	marker.add_theme_color_override("font_shadow_color", Color(1, 72 / 255.0, 137 / 255.0, 0.45))
	marker.add_theme_constant_override("shadow_outline_size", 6)
	r.add_child(marker)
	var v := lbl(victim, 12, Color("#ffc6d8"), 800)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.clip_text = true
	v.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	r.add_child(v)
	inner.add_child(r)
	line.size_flags_horizontal = Control.SIZE_SHRINK_END
	feed_box.add_child(line)
	feed_box.move_child(line, 0)
	_feed_lines.push_front({"node": line, "t": 5.2})
	while _feed_lines.size() > 5:
		var old: Dictionary = _feed_lines.pop_back()
		(old.node as Node).queue_free()


func clear_feed() -> void:
	for l in _feed_lines:
		(l.node as Node).queue_free()
	_feed_lines.clear()


func kill_pop(title: String, sub: String, flash: bool = true) -> void:
	kill_title.text = title
	kill_sub.text = sub
	_kill_t = 0.95
	if flash:
		_kill_flash_t = 0.52


func headshot_pop() -> void:
	_headshot_t = 0.92


func jetpack_flash(active: bool) -> void:
	_jet_flash_t = 0.68 if active else 0.0


func set_ability(p: PanelContainer, state: Label, text: String, active: bool, cool: bool) -> void:
	state.text = text
	state.add_theme_color_override("font_color", Color("#c8ff59") if active else (Color("#ff789f") if cool else LIME))
	var s: StyleBoxFlat = p.get_theme_stylebox("panel")
	s.border_color = Color("#c8ff59") if active else Color(0.4, 0.92, 1.0, 0.33)


func render_scoreboard(rows: Array, count_text: String) -> void:
	player_count.text = count_text
	for c in player_rows.get_children():
		c.queue_free()
	for row in rows:
		var r := hbox(7)
		r.modulate.a = 0.45 if row.dead else 1.0
		var dot := ColorRect.new()
		dot.color = row.color
		dot.custom_minimum_size = Vector2(7, 7)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		r.add_child(dot)
		var n := lbl(row.name, 10, Color("#c8d9e9"), 600, true)
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		n.clip_text = true
		r.add_child(n)
		r.add_child(lbl(row.score, 10, Color("#d5ff75"), 700, true))
		player_rows.add_child(r)


static func _pop_curve(t: float, total: float) -> Array:
	# kill-pop keyframes: 0% a0 s.55, 13% a1 s1.08, 24% s1, 75% a1, 100% a0 s1.04 y-8%
	var p := 1.0 - t / total
	var a := 1.0
	var s := 1.0
	if p < 0.13:
		a = p / 0.13
		s = lerpf(0.55, 1.08, p / 0.13)
	elif p < 0.24:
		s = lerpf(1.08, 1.0, (p - 0.13) / 0.11)
	elif p > 0.75:
		a = 1.0 - (p - 0.75) / 0.25
		s = lerpf(1.0, 1.04, (p - 0.75) / 0.25)
	return [a, s, maxf(0.0, (p - 0.75) / 0.25)]


func tick(dt: float, damage_flash: float, low_health: bool, shield_on: bool) -> void:
	var vp := root.get_viewport_rect().size
	if _toast_t > 0.0:
		_toast_t -= dt
	toast.modulate.a = move_toward(toast.modulate.a, 1.0 if _toast_t > 0.0 else 0.0, dt / 0.2)
	toast.reset_size()
	toast.position = Vector2((vp.x - toast.size.x) * 0.5, vp.y * 0.16)
	kill_banner.reset_size()
	if _kill_t > 0.0:
		_kill_t = maxf(0.0, _kill_t - dt)
		var c := _pop_curve(_kill_t, 0.95)
		kill_banner.modulate.a = c[0]
		kill_banner.scale = Vector2.ONE * c[1]
		kill_banner.pivot_offset = kill_banner.size * 0.5
		kill_banner.position = Vector2(vp.x * 0.5, vp.y * 0.31 - kill_banner.size.y * 0.08 * c[2]) - kill_banner.size * 0.5
	else:
		kill_banner.modulate.a = 0.0
	headshot_banner.reset_size()
	if _headshot_t > 0.0:
		_headshot_t = maxf(0.0, _headshot_t - dt)
		var c := _pop_curve(_headshot_t, 0.92)
		headshot_banner.modulate.a = c[0]
		headshot_banner.scale = Vector2.ONE * c[1]
		headshot_banner.pivot_offset = headshot_banner.size * 0.5
		headshot_banner.position = Vector2(vp.x * 0.5 - headshot_banner.size.x * 0.5, vp.y * 0.5 - 92 - headshot_banner.size.y * 0.5)
	else:
		headshot_banner.modulate.a = 0.0
	var kf := 0.0
	if _kill_flash_t > 0.0:
		_kill_flash_t = maxf(0.0, _kill_flash_t - dt)
		var p := 1.0 - _kill_flash_t / 0.52
		kf = p / 0.12 if p < 0.12 else (lerpf(1.0, 0.78, (p - 0.12) / 0.2) if p < 0.32 else lerpf(0.78, 0.0, (p - 0.32) / 0.68))
	var jf := 0.0
	if _jet_flash_t > 0.0:
		_jet_flash_t = maxf(0.0, _jet_flash_t - dt)
		var p := 1.0 - _jet_flash_t / 0.68
		jf = p / 0.12 if p < 0.12 else (lerpf(1.0, 0.72, (p - 0.12) / 0.23) if p < 0.35 else lerpf(0.72, 0.0, (p - 0.35) / 0.65))
	var low := 0.0
	if low_health:
		low = 0.7 + 0.7 * (0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * PI))
	overlay.set_layers(damage_flash, low, kf, jf, 1.0 if shield_on else 0.0)
	overlay.tick(dt)
	for i in range(_feed_lines.size() - 1, -1, -1):
		var l: Dictionary = _feed_lines[i]
		l.t -= dt
		var n: Control = l.node
		if l.t <= 0.0:
			n.modulate.a = maxf(0.0, 1.0 + l.t / 0.22)
			if l.t <= -0.22:
				n.queue_free()
				_feed_lines.remove_at(i)


# ---------------------------------------------------------------- touch widgets

class TouchPad extends Control:
	signal pressed
	signal released
	var text := ""
	var active := false
	var highlighted := false
	var _touches := {}

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventScreenTouch:
			if e.pressed:
				if _touches.is_empty():
					pressed.emit()
				_touches[e.index] = true
			else:
				_touches.erase(e.index)
				if _touches.is_empty():
					released.emit()
			accept_event()
			queue_redraw()

	func _draw() -> void:
		var on := highlighted or not _touches.is_empty()
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.04, 0.2, 0.28, 0.72) if on else Color(0.03, 0.07, 0.13, 0.62))
		draw_rect(Rect2(Vector2.ZERO, size), Color("#c8ff59") if on else Color(0.4, 0.92, 1.0, 0.5), false, 1.5)
		var f := Kit.font(800)
		var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		draw_string(f, Vector2((size.x - w) * 0.5, size.y * 0.5 + 5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)


class TouchJoystick extends Control:
	var value := Vector2.ZERO
	var _index := -1

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventScreenTouch:
			if e.pressed and _index < 0:
				_index = e.index
				_move(e.position)
			elif not e.pressed and e.index == _index:
				_index = -1
				value = Vector2.ZERO
			accept_event()
			queue_redraw()
		elif e is InputEventScreenDrag and e.index == _index:
			_move(e.position)
			accept_event()
			queue_redraw()

	func _move(p: Vector2) -> void:
		var d := p - size * 0.5
		var m := minf(1.0, d.length() / 42.0)
		var ang := d.angle()
		value = Vector2(cos(ang) * m, -sin(ang) * m)

	func _draw() -> void:
		var c := size * 0.5
		draw_circle(c, size.x * 0.5, Color(0.03, 0.07, 0.13, 0.5))
		draw_arc(c, size.x * 0.5, 0, TAU, 48, Color(0.4, 0.92, 1.0, 0.45), 1.5, true)
		draw_circle(c + Vector2(value.x, -value.y) * 35.0, 24.0, Color(0.33, 0.95, 1.0, 0.55))
