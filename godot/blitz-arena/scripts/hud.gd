extends CanvasLayer
## Anzeige im Spiel: Fadenkreuz, Leben, Munition, Punkte, Abschuss-Liste, Punktetabelle.

const Defs := preload("res://scripts/defs.gd")

var hp_bar: ProgressBar
var hp_label: Label
var ammo_label: Label
var weapon_label: Label
var slots_label: Label
var score_label: Label
var timer_label: Label
var center_label: Label
var sub_label: Label
var feed: VBoxContainer
var hitmark: Label
var dmg_flash: ColorRect
var board: PanelContainer
var board_grid: GridContainer
var board_title: Label
var cross: Control
var w_box: VBoxContainer
var room_label: Label
var _hp_shown := -1.0
var _weapon_key := -1
var _touch := false
var _hit_t := 0.0
var _dmg_t := 0.0
var _center_t := 0.0


func _ready() -> void:
	layer = 5
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	dmg_flash = ColorRect.new()
	dmg_flash.color = Color(1, 0, 0, 0)
	dmg_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	dmg_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(dmg_flash)

	# Fadenkreuz
	cross = Control.new()
	cross.set_anchors_preset(Control.PRESET_CENTER)
	cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(cross)
	for r in [Rect2(-12, -1, 7, 2), Rect2(5, -1, 7, 2), Rect2(-1, -12, 2, 7), Rect2(-1, 5, 2, 7), Rect2(-1, -1, 2, 2)]:
		var c := ColorRect.new()
		c.color = Color(1, 1, 1, 0.9)
		c.position = r.position
		c.size = r.size
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cross.add_child(c)
	hitmark = _label(root, "X", 30, Color(1, 1, 1, 0))
	hitmark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hitmark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_place(hitmark, Control.PRESET_CENTER, -30, -30, 30, 30)

	# Leben unten links
	var hp_box := VBoxContainer.new()
	_place(hp_box, Control.PRESET_BOTTOM_LEFT, 28, -100, 300, -24)
	hp_box.alignment = BoxContainer.ALIGNMENT_END
	hp_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(hp_box)
	hp_label = _label(hp_box, "100", 34, Color.WHITE)
	hp_bar = ProgressBar.new()
	hp_bar.custom_minimum_size = Vector2(260, 16)
	hp_bar.max_value = 100
	hp_bar.value = 100
	hp_bar.show_percentage = false
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.5)
	bg.set_corner_radius_all(4)
	var fg := StyleBoxFlat.new()
	fg.bg_color = Color(0.3, 1.0, 0.5)
	fg.set_corner_radius_all(4)
	hp_bar.add_theme_stylebox_override("background", bg)
	hp_bar.add_theme_stylebox_override("fill", fg)
	hp_box.add_child(hp_bar)

	# Waffe unten rechts
	w_box = VBoxContainer.new()
	_place(w_box, Control.PRESET_BOTTOM_RIGHT, -420, -140, -28, -24)
	w_box.alignment = BoxContainer.ALIGNMENT_END
	w_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(w_box)
	weapon_label = _label(w_box, "Blaster", 22, Color(0.8, 0.9, 1.0))
	weapon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ammo_label = _label(w_box, "30 / 30", 38, Color.WHITE)
	ammo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	slots_label = _label(w_box, "", 15, Color(1, 1, 1, 0.7))
	slots_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	# Raum-Code und Ping oben links (immer sichtbar)
	room_label = _label(root, "", 20, Color(1.0, 0.85, 0.3))
	_place(room_label, Control.PRESET_TOP_LEFT, 100, 10, 520, 40)

	# Punkte oben
	var top := VBoxContainer.new()
	_place(top, Control.PRESET_CENTER_TOP, -300, 14, 300, 90)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top)
	score_label = _label(top, "", 26, Color.WHITE)
	score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer_label = _label(top, "", 18, Color(1, 1, 1, 0.8))
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# Abschuss-Liste oben rechts
	feed = VBoxContainer.new()
	_place(feed, Control.PRESET_TOP_RIGHT, -440, 16, -20, 240)
	feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(feed)

	# Große Mitteilung
	var mid := VBoxContainer.new()
	_place(mid, Control.PRESET_CENTER, -400, -180, 400, -60)
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(mid)
	center_label = _label(mid, "", 44, Color.WHITE)
	center_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_label = _label(mid, "", 22, Color(1, 1, 1, 0.85))
	sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# Punktetabelle (Tab)
	board = PanelContainer.new()
	_place(board, Control.PRESET_CENTER, -280, -210, 280, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.12, 0.88)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(18)
	board.add_theme_stylebox_override("panel", sb)
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	board.visible = false
	root.add_child(board)
	var bv := VBoxContainer.new()
	board.add_child(bv)
	board_title = _label(bv, "Punkte", 26, Color.WHITE)
	board_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	board_grid = GridContainer.new()
	board_grid.columns = 4
	board_grid.add_theme_constant_override("h_separation", 26)
	bv.add_child(board_grid)


func _place(c: Control, preset: int, l: float, t: float, r: float, b: float) -> void:
	c.set_anchors_preset(preset)
	c.offset_left = l
	c.offset_top = t
	c.offset_right = r
	c.offset_bottom = b


func _label(parent: Node, t: String, size: int, c: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", c)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func set_hp(v: float) -> void:
	if is_equal_approx(v, _hp_shown):
		return
	_hp_shown = v
	hp_bar.value = v
	hp_label.text = str(int(ceil(maxf(v, 0.0))))
	var fg := hp_bar.get_theme_stylebox("fill") as StyleBoxFlat
	if fg:
		fg.bg_color = Color(0.3, 1.0, 0.5) if v > 50 else (Color(1.0, 0.8, 0.25) if v > 25 else Color(1.0, 0.3, 0.3))


func set_weapon(w: int, ammo: int, reloading: bool) -> void:
	var key := w * 1000 + ammo * 2 + (1 if reloading else 0)
	if key == _weapon_key:
		return
	_weapon_key = key
	var d: Dictionary = Defs.WEAPONS[w]
	weapon_label.text = str(d["name"])
	ammo_label.text = "Nachladen …" if reloading else "%d / %d" % [ammo, int(d["mag"])]
	var parts := []
	for i in Defs.WEAPONS.size():
		var n := "%d %s" % [i + 1, Defs.WEAPONS[i]["name"]]
		parts.append("[" + n + "]" if i == w else n)
	slots_label.text = "   ".join(parts)


## Auf Touch-Geräten liegen rechts unten die Knöpfe, deshalb Munition in die Mitte unten.
func set_touch(v: bool) -> void:
	if v == _touch:
		return
	_touch = v
	slots_label.visible = not v
	var al := HORIZONTAL_ALIGNMENT_CENTER if v else HORIZONTAL_ALIGNMENT_RIGHT
	weapon_label.horizontal_alignment = al
	ammo_label.horizontal_alignment = al
	if v:
		_place(w_box, Control.PRESET_CENTER_BOTTOM, -160, -110, 160, -16)
	else:
		_place(w_box, Control.PRESET_BOTTOM_RIGHT, -420, -140, -28, -24)


func hit_marker(head: bool, kill: bool) -> void:
	_hit_t = 0.25
	var c := Color(1, 0.3, 0.3) if kill else (Color(1, 0.85, 0.2) if head else Color.WHITE)
	hitmark.add_theme_color_override("font_color", c)
	hitmark.modulate.a = 1.0


func damage_flash() -> void:
	_dmg_t = 0.35


func add_feed(t: String, c: Color) -> void:
	var l := _label(feed, t, 18, c)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.set_meta("t", 6.0)
	while feed.get_child_count() > 6:
		var old := feed.get_child(0)
		feed.remove_child(old)
		old.queue_free()


func show_center(t: String, sub := "", time := 2.5) -> void:
	center_label.text = t
	sub_label.text = sub
	_center_t = time


func set_crosshair(v: bool) -> void:
	cross.visible = v


func show_board(v: bool, title: String, rows: Array) -> void:
	board.visible = v
	if not v:
		return
	board_title.text = title
	for c in board_grid.get_children():
		c.queue_free()
	for h in ["Name", "Team", "Kills", "Tode"]:
		_label(board_grid, h, 16, Color(1, 1, 1, 0.6))
	for r in rows:
		_label(board_grid, str(r[0]), 20, r[4])
		_label(board_grid, str(r[1]), 20, r[4])
		_label(board_grid, str(r[2]), 20, Color.WHITE)
		_label(board_grid, str(r[3]), 20, Color.WHITE)


func _process(delta: float) -> void:
	if _hit_t > 0.0:
		_hit_t -= delta
		hitmark.modulate.a = clampf(_hit_t / 0.25, 0.0, 1.0)
	if _dmg_t > 0.0:
		_dmg_t -= delta
		dmg_flash.color.a = clampf(_dmg_t, 0.0, 0.35)
	elif dmg_flash.color.a > 0.0:
		dmg_flash.color.a = 0.0
	if _center_t > 0.0:
		_center_t -= delta
		if _center_t <= 0.0:
			center_label.text = ""
			sub_label.text = ""
	for l in feed.get_children():
		var t: float = l.get_meta("t", 0.0) - delta
		l.set_meta("t", t)
		if t < 1.0:
			l.modulate.a = maxf(t, 0.0)
		if t <= 0.0:
			l.queue_free()
