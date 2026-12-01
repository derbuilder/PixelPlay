extends CanvasLayer
## Touch-Steuerung (iPad, Handy, Touch-Laptop):
## Linke Bildschirmseite = Joystick zum Laufen, rechte Seite = wischen zum Zielen,
## dazu Knöpfe für Feuer, Springen, Nachladen, Waffe, Zoom, Punkte und Pause.

const JOY_R := 85.0

var game = null
var move := Vector2.ZERO
var fire_held := false
var zoom_on := false
var score_held := false
var pause_req := false
var active := false

var _jump_req := false
var _touches := {}          # Finger-Nummer -> {"role": String, "start": Vector2}
var _root: Control
var _joy_base: Panel
var _joy_knob: Panel
var _buttons := {}          # Name -> Panel
var _zoom_btn: Panel


func _ready() -> void:
	layer = 6
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_joy_base = _circle(JOY_R * 2.0, Color(1, 1, 1, 0.10), Color(1, 1, 1, 0.35))
	_joy_knob = _circle(78.0, Color(1, 1, 1, 0.35), Color(1, 1, 1, 0.6))
	_joy_base.visible = false
	_joy_knob.visible = false
	# Knöpfe rechts unten (Abstand vom rechten / unteren Rand)
	_button("fire", "FEUER", 150, Vector2(-190, -200), Color(1.0, 0.35, 0.3))
	_button("jump", "SPRUNG", 104, Vector2(-330, -140), Color(0.35, 0.8, 1.0))
	_button("reload", "LADEN", 92, Vector2(-310, -280), Color(1.0, 0.8, 0.3))
	_button("weapon", "WAFFE", 92, Vector2(-170, -340), Color(0.6, 0.9, 0.4))
	_button("zoom", "ZOOM", 92, Vector2(-60, -400), Color(1.0, 0.45, 0.9))
	_zoom_btn = _buttons["zoom"]
	# Oben
	_button("pause", "II", 70, Vector2(0, 0), Color(1, 1, 1), true)
	_button("score", "PUNKTE", 84, Vector2(0, 0), Color(1, 1, 1), false, true)
	set_active(false)


func _circle(size: float, fill: Color, border: Color) -> Panel:
	var p := Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = border
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(int(size / 2.0))
	p.add_theme_stylebox_override("panel", sb)
	p.size = Vector2(size, size)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(p)
	return p


func _button(id: String, text: String, size: float, offset: Vector2, tint: Color, top_left := false, top_right := false) -> void:
	var p := _circle(size, Color(tint.r, tint.g, tint.b, 0.22), Color(tint.r, tint.g, tint.b, 0.7))
	if top_left:
		p.set_anchors_preset(Control.PRESET_TOP_LEFT)
		p.offset_left = 18
		p.offset_top = 18
	elif top_right:
		p.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		p.offset_left = -size - 18
		p.offset_top = 250
	else:
		p.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		p.offset_left = offset.x - size / 2.0
		p.offset_top = offset.y - size / 2.0
	p.offset_right = p.offset_left + size
	p.offset_bottom = p.offset_top + size
	var l := Label.new()
	l.text = text
	l.set_anchors_preset(Control.PRESET_FULL_RECT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 26 if size >= 140 else 17)
	l.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	l.add_theme_constant_override("outline_size", 4)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(l)
	_buttons[id] = p


## Ein- oder ausblenden. Beim Ausblenden wird alles losgelassen.
func set_active(v: bool) -> void:
	if v == active and v == visible:
		return
	active = v
	visible = v
	if not v:
		_touches.clear()
		move = Vector2.ZERO
		fire_held = false
		score_held = false
		_jump_req = false
		_joy_base.visible = false
		_joy_knob.visible = false
		for n in _buttons:
			_buttons[n].modulate = Color.WHITE


func take_jump() -> bool:
	var j := _jump_req
	_jump_req = false
	return j


func _process(_delta: float) -> void:
	if not active or game == null or game.player == null:
		return
	var w: int = game.player.weapon
	_zoom_btn.visible = w == 2
	if w != 2:
		zoom_on = false
	_zoom_btn.modulate = Color(1.6, 1.6, 1.6) if zoom_on else Color.WHITE


func _input(e: InputEvent) -> void:
	if not active:
		return
	if e is InputEventScreenTouch:
		if e.pressed:
			_begin(e.index, e.position)
		else:
			_end(e.index)
	elif e is InputEventScreenDrag:
		_drag(e.index, e.position, e.relative)


func _begin(i: int, pos: Vector2) -> void:
	for n in _buttons:
		var b: Panel = _buttons[n]
		if b.visible and b.get_global_rect().grow(14).has_point(pos):
			_touches[i] = {"role": n, "start": pos}
			b.modulate = Color(1.7, 1.7, 1.7)
			_press(n, true)
			return
	var w := _root.get_rect().size.x
	if pos.x < w * 0.42 and not _has_role("move"):
		_touches[i] = {"role": "move", "start": pos}
		_joy_base.position = pos - _joy_base.size / 2.0
		_joy_knob.position = pos - _joy_knob.size / 2.0
		_joy_base.visible = true
		_joy_knob.visible = true
	else:
		_touches[i] = {"role": "look", "start": pos}


func _drag(i: int, pos: Vector2, rel: Vector2) -> void:
	if not _touches.has(i):
		return
	var role: String = _touches[i]["role"]
	if role == "move":
		var v: Vector2 = (pos - _touches[i]["start"]).limit_length(JOY_R)
		move = v / JOY_R
		_joy_knob.position = _touches[i]["start"] + v - _joy_knob.size / 2.0
	elif role == "look" or role == "fire":
		if game and game.player:
			game.player.add_look(rel * game.sens * 2.2)


func _end(i: int) -> void:
	if not _touches.has(i):
		return
	var role: String = _touches[i]["role"]
	_touches.erase(i)
	if role == "move":
		move = Vector2.ZERO
		_joy_base.visible = false
		_joy_knob.visible = false
	elif _buttons.has(role):
		_buttons[role].modulate = Color.WHITE
		_press(role, false)


func _has_role(r: String) -> bool:
	for k in _touches:
		if _touches[k]["role"] == r:
			return true
	return false


func _press(n: String, down: bool) -> void:
	match n:
		"fire":
			fire_held = down
		"score":
			score_held = down
		"jump":
			if down:
				_jump_req = true
		"pause":
			if down:
				pause_req = true
		"zoom":
			if down:
				zoom_on = not zoom_on
		"reload":
			if down and game and game.player:
				game.player.start_reload()
		"weapon":
			if down and game and game.player:
				game.player.next_weapon()
