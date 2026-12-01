extends Node
## Start des Spiels: baut die Arena, das Menü und die Lobby. Eine Spielsitzung läuft in game.gd.

const TouchScript := preload("res://scripts/touch.gd")
const WorldScript := preload("res://scripts/world.gd")
const GameScript := preload("res://scripts/game.gd")
const Defs := preload("res://scripts/defs.gd")

var world = null
var game = null
var menu_cam: Camera3D
var ui: CanvasLayer
var screens := {}
var status_label: Label
var name_edit: LineEdit
var code_edit: LineEdit
var lobby_code: Label
var lobby_list: VBoxContainer
var mode_opt: OptionButton
var bots_row: HBoxContainer
var bots_opt: OptionButton
var start_btn: Button
var lobby_hint: Label
var pause_title: Label
var sens_slider: HSlider
var vol_slider: HSlider
var result_title: Label
var result_grid: GridContainer
var join_code := ""
var sens := 0.0025
var fov := 78.0
var touch = null
var touch_mode := false
var paused := true
var pause_hint: Label
var code_help: Label
var pause_code: Label
var quality := 1
var quality_opt: OptionButton
var show_fps := false
var fps_label: Label
var _fps_t := 0.0
var _typing := false
var _was_captured := false
var _last_touch_ms := -100000
var _orbit := 0.0
var _baked := false
var _cfg := ConfigFile.new()
const CFG_PATH := "user://blitz-arena.cfg"


func _ready() -> void:
	randomize()
	_cfg.load(CFG_PATH)
	sens = float(_cfg.get_value("s", "sens", 0.0025))
	Sfx.volume = float(_cfg.get_value("s", "vol", 0.8))
	world = WorldScript.new()
	add_child(world)
	world.build()
	menu_cam = Camera3D.new()
	menu_cam.fov = 60
	menu_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(menu_cam)
	menu_cam.current = true
	_build_ui()
	touch = TouchScript.new()
	add_child(touch)
	touch_mode = DisplayServer.is_touchscreen_available()
	# Grafik: auf Touch-Geräten (iPad) standardmäßig Niedrig, sonst Mittel
	quality = clampi(int(_cfg.get_value("s", "quality", 0 if touch_mode else 1)), 0, 2)
	quality_opt.select(quality)
	world.apply_quality(quality)
	show_fps = bool(_cfg.get_value("s", "fps", false))
	fps_label.visible = show_fps
	name_edit.text = _default_name()
	_show("menu")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("autotest=") and ResourceLoader.exists("res://tests/autotest.gd"):
			var tn = load("res://tests/autotest.gd").new()
			tn.main = self
			add_child(tn)


func _default_name() -> String:
	var n := str(_cfg.get_value("s", "name", ""))
	if n == "":
		var raw := Net.site_setting("pp-name")
		if raw != "":
			var v = JSON.parse_string(raw)
			n = str(v) if v != null else raw
	if n == "":
		n = "Spieler%d" % (10 + randi() % 90)
	return n.left(14)


func _save() -> void:
	_cfg.set_value("s", "name", name_edit.text.strip_edges().left(14))
	_cfg.set_value("s", "sens", sens)
	_cfg.set_value("s", "vol", Sfx.volume)
	_cfg.set_value("s", "quality", quality)
	_cfg.set_value("s", "fps", show_fps)
	_cfg.save(CFG_PATH)


# =====================================================================
# Oberfläche
# =====================================================================

func _build_ui() -> void:
	ui = CanvasLayer.new()
	ui.layer = 10
	add_child(ui)
	var theme := Theme.new()
	theme.default_font_size = 20
	theme.set_stylebox("normal", "Button", _box(Color(0.17, 0.22, 0.38), 10))
	theme.set_stylebox("hover", "Button", _box(Color(0.24, 0.31, 0.52), 10))
	theme.set_stylebox("pressed", "Button", _box(Color(0.12, 0.16, 0.3), 10))
	theme.set_stylebox("disabled", "Button", _box(Color(0.15, 0.16, 0.2), 10))
	theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	theme.set_stylebox("normal", "LineEdit", _box(Color(0.08, 0.1, 0.18), 8))
	theme.set_stylebox("focus", "LineEdit", _box(Color(0.1, 0.13, 0.24), 8))
	theme.set_stylebox("normal", "OptionButton", _box(Color(0.17, 0.22, 0.38), 8))
	theme.set_stylebox("hover", "OptionButton", _box(Color(0.24, 0.31, 0.52), 8))
	theme.set_stylebox("pressed", "OptionButton", _box(Color(0.12, 0.16, 0.3), 8))
	theme.set_stylebox("disabled", "OptionButton", _box(Color(0.15, 0.16, 0.2), 8))

	# ---- Hauptmenü ----
	var menu := _panel(theme, 520)
	var mv: VBoxContainer = menu.get_child(0)
	_title(mv, "BLITZ ARENA", 54, Color(0.35, 0.92, 1.0))
	_text(mv, "3D-Multiplayer-Shooter für bis zu %d Spieler" % Defs.MAX_PLAYERS, 18, Color(1, 1, 1, 0.75))
	_gap(mv, 8)
	_text(mv, "Dein Name", 16, Color(1, 1, 1, 0.7))
	name_edit = LineEdit.new()
	name_edit.max_length = 14
	mv.add_child(name_edit)
	_gap(mv, 6)
	_button(mv, "Raum erstellen", _on_create, Color(0.15, 0.55, 0.4))
	var jr := HBoxContainer.new()
	jr.add_theme_constant_override("separation", 10)
	mv.add_child(jr)
	code_edit = LineEdit.new()
	code_edit.placeholder_text = "Raum-Code (5 Ziffern)"
	code_edit.max_length = 15
	code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	code_edit.text_submitted.connect(func(_t): _on_join())
	jr.add_child(code_edit)
	var jb := Button.new()
	jb.text = "Beitreten"
	jb.pressed.connect(_on_join)
	jr.add_child(jb)
	_button(mv, "Alleine gegen Bots", _on_solo)
	status_label = _text(mv, "", 17, Color(1, 0.55, 0.5))
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gap(mv, 4)
	var help := _text(mv, "PC: WASD laufen · Maus zielen · Linksklick schießen · Rechtsklick Zoom (Railgun) · Leertaste springen · Shift sprinten · 1 / 2 / 3 Waffe · R nachladen · Tab Punkte · Esc Pause\niPad: linker Daumen laufen · rechts wischen zum Zielen · FEUER halten zum Schießen", 14, Color(1, 1, 1, 0.55))
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	screens["menu"] = menu

	# ---- Lobby ----
	var lobby := _panel(theme, 560)
	var lv: VBoxContainer = lobby.get_child(0)
	_text(lv, "Raum-Code", 16, Color(1, 1, 1, 0.7))
	lobby_code = _title(lv, "-----", 50, Color(1.0, 0.85, 0.3))
	code_help = _text(lv, "Gib diesen Code deinen Freunden. Sie wählen „Beitreten“ und tippen ihn ein.", 15, Color(1, 1, 1, 0.6))
	code_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gap(lv, 6)
	var mr := HBoxContainer.new()
	lv.add_child(mr)
	var ml := _text(mr, "Modus", 18, Color.WHITE)
	ml.custom_minimum_size.x = 90
	mode_opt = OptionButton.new()
	for m in Defs.MODE_NAMES:
		mode_opt.add_item(m)
	mode_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mode_opt.item_selected.connect(_on_mode_selected)
	mr.add_child(mode_opt)
	bots_row = HBoxContainer.new()
	lv.add_child(bots_row)
	var bl := _text(bots_row, "Bots", 18, Color.WHITE)
	bl.custom_minimum_size.x = 90
	bots_opt = OptionButton.new()
	for i in 8:
		bots_opt.add_item("Keine Bots" if i == 0 else "%d Bots" % i)
	bots_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bots_opt.item_selected.connect(_on_bots_selected)
	bots_row.add_child(bots_opt)
	_gap(lv, 4)
	_text(lv, "Spieler", 16, Color(1, 1, 1, 0.7))
	lobby_list = VBoxContainer.new()
	lv.add_child(lobby_list)
	_gap(lv, 6)
	start_btn = _button(lv, "Spiel starten", _on_start, Color(0.15, 0.55, 0.4))
	lobby_hint = _text(lv, "", 16, Color(1, 1, 1, 0.65))
	lobby_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_button(lv, "Raum verlassen", _on_leave)
	screens["lobby"] = lobby

	# ---- Pause (im Spiel, wenn die Maus frei ist) ----
	var pause := ColorRect.new()
	pause.color = Color(0.02, 0.03, 0.08, 0.82)
	pause.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause.theme = theme
	pause.gui_input.connect(_on_pause_input)
	ui.add_child(pause)
	var pc := VBoxContainer.new()
	pc.set_anchors_preset(Control.PRESET_CENTER)
	pc.offset_left = -230
	pc.offset_right = 230
	pc.offset_top = -230
	pc.offset_bottom = 230
	pc.add_theme_constant_override("separation", 12)
	pause.add_child(pc)
	pause_title = _title(pc, "Bereit?", 32, Color.WHITE)
	pause_code = _title(pc, "", 22, Color(1.0, 0.85, 0.3))
	pause_hint = _title(pc, "", 16, Color(1, 1, 1, 0.65))
	pause_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_button(pc, "Spielen", _resume, Color(0.15, 0.55, 0.4))
	_text(pc, "Maus-Empfindlichkeit", 16, Color(1, 1, 1, 0.8))
	sens_slider = HSlider.new()
	sens_slider.min_value = 0.0006
	sens_slider.max_value = 0.006
	sens_slider.step = 0.0001
	sens_slider.value = sens
	sens_slider.value_changed.connect(_on_sens)
	pc.add_child(sens_slider)
	_text(pc, "Lautstärke", 16, Color(1, 1, 1, 0.8))
	vol_slider = HSlider.new()
	vol_slider.min_value = 0.0
	vol_slider.max_value = 1.0
	vol_slider.step = 0.05
	vol_slider.value = Sfx.volume
	vol_slider.value_changed.connect(_on_vol)
	pc.add_child(vol_slider)
	var qr := HBoxContainer.new()
	qr.add_theme_constant_override("separation", 12)
	pc.add_child(qr)
	var ql := _text(qr, "Grafik", 16, Color(1, 1, 1, 0.8))
	ql.custom_minimum_size.x = 70
	quality_opt = OptionButton.new()
	quality_opt.add_item("Niedrig (am schnellsten)")
	quality_opt.add_item("Mittel")
	quality_opt.add_item("Hoch")
	quality_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quality_opt.item_selected.connect(_on_quality)
	qr.add_child(quality_opt)
	var fps_cb := CheckBox.new()
	fps_cb.text = "FPS anzeigen"
	fps_cb.button_pressed = bool(_cfg.get_value("s", "fps", false))
	fps_cb.toggled.connect(_on_fps_toggled)
	pc.add_child(fps_cb)
	_button(pc, "Spiel verlassen", _on_leave)
	screens["pause"] = pause

	# FPS-Anzeige (oben links, neben dem Pause-Knopf)
	fps_label = Label.new()
	fps_label.position = Vector2(100, 40)
	fps_label.add_theme_font_size_override("font_size", 16)
	fps_label.add_theme_color_override("font_color", Color(0.6, 1.0, 0.6))
	fps_label.add_theme_color_override("font_outline_color", Color.BLACK)
	fps_label.add_theme_constant_override("outline_size", 4)
	fps_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fps_layer := CanvasLayer.new()
	fps_layer.layer = 20
	add_child(fps_layer)
	fps_layer.add_child(fps_label)

	# ---- Ergebnis ----
	var res := _panel(theme, 560)
	var rv: VBoxContainer = res.get_child(0)
	result_title = _title(rv, "", 40, Color(1.0, 0.85, 0.3))
	result_grid = GridContainer.new()
	result_grid.columns = 4
	result_grid.add_theme_constant_override("h_separation", 28)
	rv.add_child(result_grid)
	_gap(rv, 6)
	_text(rv, "Gleich geht es zurück in die Lobby …", 16, Color(1, 1, 1, 0.6))
	screens["results"] = res


func _box(c: Color, r: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(r)
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.content_margin_top = 9
	s.content_margin_bottom = 9
	return s


func _panel(theme: Theme, width: float) -> PanelContainer:
	var p := PanelContainer.new()
	p.theme = theme
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.05, 0.11, 0.88)
	sb.set_corner_radius_all(18)
	sb.set_content_margin_all(28)
	sb.border_color = Color(0.35, 0.92, 1.0, 0.35)
	sb.set_border_width_all(2)
	p.add_theme_stylebox_override("panel", sb)
	p.set_anchors_preset(Control.PRESET_CENTER)
	p.offset_left = -width / 2
	p.offset_right = width / 2
	p.offset_top = -280
	p.offset_bottom = 280
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_BOTH
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	p.add_child(v)
	ui.add_child(p)
	return p


func _title(parent: Node, t: String, size: int, c: Color) -> Label:
	var l := _text(parent, t, size, c)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


func _text(parent: Node, t: String, size: int, c: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", c)
	parent.add_child(l)
	return l


func _gap(parent: Node, h: int) -> void:
	var c := Control.new()
	c.custom_minimum_size.y = h
	parent.add_child(c)


func _button(parent: Node, t: String, cb: Callable, tint := Color(0, 0, 0, 0)) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size.y = 46
	if tint.a > 0.0:
		b.add_theme_stylebox_override("normal", _box(tint, 10))
		b.add_theme_stylebox_override("hover", _box(tint.lightened(0.15), 10))
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _show(which: String) -> void:
	for k in screens:
		screens[k].visible = k == which
	if which != "pause" and which != "play":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if which == "menu" or which == "lobby" or which == "results":
		menu_cam.current = true


# =====================================================================
# Menü-Aktionen
# =====================================================================

func _new_game() -> void:
	_end_game()
	_save()
	game = GameScript.new()
	add_child(game)
	game.setup(world, name_edit.text.strip_edges().left(14), sens, fov)
	game.touch = touch
	game.touch_mode = touch_mode
	touch.game = game
	game.session_hosted.connect(_on_session_hosted)
	game.session_failed.connect(_on_session_failed)
	game.lobby_changed.connect(_refresh_lobby)
	game.match_started.connect(_on_match_started)
	game.match_ended.connect(_on_match_ended)
	game.back_to_lobby.connect(_on_back_to_lobby)


func _end_game() -> void:
	if game:
		game.leave()
		game.queue_free()
		game = null
	Net.close()
	menu_cam.current = true


func _bake() -> void:
	if not _baked:
		_baked = true
		world.bake_nav()


func _on_create() -> void:
	if name_edit.text.strip_edges() == "":
		status_label.text = "Bitte gib zuerst einen Namen ein."
		return
	status_label.text = "Raum wird erstellt …"
	_bake()
	_new_game()
	game.host(false)


func _on_join() -> void:
	if name_edit.text.strip_edges() == "":
		status_label.text = "Bitte gib zuerst einen Namen ein."
		return
	var c := code_edit.text.strip_edges()
	if Net.web and not c.is_valid_int() or Net.web and c.length() != 5:
		status_label.text = "Bitte einen 5-stelligen Raum-Code eingeben."
		return
	status_label.text = "Verbinde …"
	join_code = c
	_new_game()
	game.join(c)


func _on_solo() -> void:
	status_label.text = ""
	_bake()
	_new_game()
	game.host(true)


func _on_start() -> void:
	if game:
		game.start_match()


func _on_leave() -> void:
	_end_game()
	status_label.text = ""
	_show("menu")


func _on_session_hosted(code: String) -> void:
	status_label.text = ""
	if game.is_host:
		join_code = code
	game.room_code = join_code
	_show("lobby")
	_refresh_lobby()


func _on_session_failed(reason: String) -> void:
	_end_game()
	_show("menu")
	status_label.text = reason


func _on_match_started() -> void:
	_show("pause")
	_pause("Bereit?")
	if touch_mode or not Net.web:
		_resume()


func _on_match_ended(title: String, rows: Array) -> void:
	result_title.text = title
	for c in result_grid.get_children():
		c.queue_free()
	for h in ["Name", "Team", "Kills", "Tode"]:
		_text(result_grid, h, 16, Color(1, 1, 1, 0.6))
	for r in rows:
		_text(result_grid, str(r[0]), 20, r[4])
		_text(result_grid, str(r[1]), 20, r[4])
		_text(result_grid, str(r[2]), 20, Color.WHITE)
		_text(result_grid, str(r[3]), 20, Color.WHITE)
	_show("results")


func _refresh_lobby() -> void:
	if game == null:
		return
	code_help.visible = not game.offline
	if game.offline:
		lobby_code.text = "Offline"
	else:
		lobby_code.text = join_code if join_code != "" else "…"
	mode_opt.select(game.mode)
	mode_opt.disabled = not game.is_host
	bots_opt.select(clampi(game.bot_count, 0, 7))
	bots_opt.disabled = not game.is_host
	bots_row.visible = game.mode != Defs.MODE_COOP
	start_btn.visible = game.is_host
	if game.is_host:
		lobby_hint.text = "Du bist der Host. Wähle den Modus und starte, wenn alle da sind." if not game.offline else "Wähle Modus und Anzahl Bots und starte."
	else:
		lobby_hint.text = "Warte, bis der Host das Spiel startet …"
	if game.state == "play":
		lobby_hint.text = "Die Runde läuft gerade …"
	for c in lobby_list.get_children():
		c.queue_free()
	for id in game.roster:
		var e: Dictionary = game.roster[id]
		if bool(e["b"]):
			continue
		var txt := str(e["n"])
		if id == "host":
			txt += "   (Host)"
		if id == game.my_id:
			txt += "   (du)"
		_text(lobby_list, txt, 19, Defs.COLORS[int(e["c"]) % Defs.COLORS.size()])


# =====================================================================
# Maus und Pause
# =====================================================================

## Weiterspielen. Am PC wird zusätzlich die Maus eingefangen – klappt das nicht
## (z. B. weil der Browser es nicht erlaubt), kann man trotzdem spielen.
func _resume() -> void:
	paused = false
	if not touch_mode:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _pause(title := "Pause") -> void:
	paused = true
	pause_title.text = title
	pause_code.text = game.room_info() if game else ""
	if touch_mode:
		pause_hint.text = "Tippe auf „Spielen“. Das Spiel läuft für die anderen weiter."
	else:
		pause_hint.text = "Klicke auf „Spielen“ oder ins Bild. Mit Esc kommst du wieder hierher.\nDas Spiel läuft für die anderen weiter."
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _on_pause_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		_resume()


func _on_mode_selected(i: int) -> void:
	if game:
		game.host_set_mode(i)


func _on_bots_selected(i: int) -> void:
	if game:
		game.host_set_bots(i)


func _on_quality(i: int) -> void:
	quality = i
	world.apply_quality(i)
	_save()


func _on_fps_toggled(on: bool) -> void:
	show_fps = on
	fps_label.visible = on
	_save()


func _on_vol(v: float) -> void:
	Sfx.volume = v
	_save()


func _on_back_to_lobby() -> void:
	_show("lobby")
	_refresh_lobby()


func _on_sens(v: float) -> void:
	sens = v
	if game:
		game.sens = v
		if game.player:
			game.player.sens = v
	_save()


func _input(e: InputEvent) -> void:
	# Klick neben ein Eingabefeld verlässt es (danach ist 0 wieder die Panic-Taste)
	if e is InputEventMouseButton and e.pressed:
		var f := get_viewport().gui_get_focus_owner()
		if f is LineEdit and not f.get_global_rect().has_point(e.position):
			f.release_focus()
	# Erkennen, ob gerade mit Touch oder mit Maus gespielt wird
	if e is InputEventScreenTouch or e is InputEventScreenDrag:
		_last_touch_ms = Time.get_ticks_msec()
		if not touch_mode:
			_set_touch_mode(true)
	elif e is InputEventMouseMotion and touch_mode and e.device != InputEvent.DEVICE_ID_EMULATION:
		if Time.get_ticks_msec() - _last_touch_ms > 1500 and e.relative.length() > 3.0:
			_set_touch_mode(false)


func _set_touch_mode(v: bool) -> void:
	touch_mode = v
	if game:
		game.touch_mode = v


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and e.physical_keycode == KEY_ESCAPE:
		if game != null and game.state == "play" and not paused:
			_pause()


func _process(delta: float) -> void:
	# Tippt man gerade in Name oder Raum-Code? Dann darf die Seite die 0 nicht als Panic abfangen.
	var typing := get_viewport().gui_get_focus_owner() is LineEdit
	if typing != _typing:
		_typing = typing
		Net.set_typing(typing)
	if show_fps:
		_fps_t -= delta
		if _fps_t <= 0.0:
			_fps_t = 0.5
			fps_label.text = "%d FPS" % Engine.get_frames_per_second()
	var in_play: bool = game != null and game.state == "play"
	if in_play:
		var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
		# Browser hat die Maus freigegeben (Esc) -> Pause-Menü zeigen
		if not touch_mode and _was_captured and not captured and not paused:
			_pause()
		_was_captured = captured
		if touch.pause_req:
			touch.pause_req = false
			_pause()
		screens["pause"].visible = paused
		game.input_active = not paused
		touch.set_active(touch_mode and not paused and game.player != null)
	else:
		_was_captured = false
		touch.set_active(false)
		_orbit += delta * 0.08
		menu_cam.position = Vector3(sin(_orbit) * 34.0, 15.0, cos(_orbit) * 34.0)
		menu_cam.look_at(Vector3(0, 1, 0))
