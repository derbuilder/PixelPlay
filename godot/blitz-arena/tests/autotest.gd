extends Node
## Automatischer Test (nur für die Entwicklung).
## Start: Godot --headless --path . -- autotest=solo   (oder host / client)

var main = null
var role := ""
var t := 0.0
var step := 0
var _log_t := 0.0
var _fire_t := 0.0
var _mode := 0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("autotest="):
			role = a.substr(9)
		if a.begins_with("mode="):
			_mode = int(a.substr(5))
		if a.begins_with("q="):
			main._on_quality(int(a.substr(2)))
	Engine.time_scale = 3.0 if role == "solo" else 1.0
	if "perf" in OS.get_cmdline_user_args():
		Engine.time_scale = 1.0
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	print("[test] Rolle: ", role, " Modus: ", _mode)


func g():
	return main.game


func _process(delta: float) -> void:
	t += delta / Engine.time_scale * Engine.time_scale
	match role:
		"solo":
			_solo(delta)
		"touch":
			_touch_test()
			return
		"host":
			_host(delta)
		"client":
			_client(delta)
	_log_t -= delta
	if _log_t <= 0.0 and g() != null and g().state == "play":
		_log_t = 3.0
		_report()
	if g() != null and g().state == "play" and g().player and g().player.alive:
		_fire_t -= delta
		_aim_and_fire()


func _solo(_d: float) -> void:
	if step == 0 and t > 0.5:
		step = 1
		main.name_edit.text = "Tester"
		main._on_solo()
	elif step == 1 and t > 1.0:
		step = 2
		g().host_set_mode(_mode)
		g().host_set_bots(4)
		g().start_match()
		print("[test] Runde gestartet, Modus ", _mode)
	elif step == 2 and t > 60.0:
		step = 3
		_report()
		print("[test] FERTIG")
		get_tree().quit()


var _ammo0 := 0
var _pos0 := Vector3.ZERO
var _yaw0 := 0.0


func _touch_ev(idx: int, pos: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = idx
	e.position = get_viewport().get_final_transform() * pos
	e.pressed = pressed
	Input.parse_input_event(e)


func _touch_drag(idx: int, pos: Vector2, rel: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = idx
	var ft := get_viewport().get_final_transform()
	e.position = ft * pos
	e.relative = ft.basis_xform(rel)
	Input.parse_input_event(e)


func _touch_test() -> void:
	if step == 0 and t > 0.5:
		step = 1
		main.name_edit.text = "Touch"
		main._on_solo()
	elif step == 1 and t > 1.0:
		step = 2
		g().host_set_bots(0)
		g().start_match()
	elif step == 2 and g().player and g().player.alive and t > 2.5:
		step = 21
		# Erste Berührung schaltet in den Touch-Modus
		_touch_ev(9, Vector2(640, 100), true)
		_touch_ev(9, Vector2(640, 100), false)
	elif step == 21 and t > 3.0:
		step = 3
		var fire: Panel = main.touch._buttons["fire"]
		print("[test] touch_mode=", main.touch_mode, " touch aktiv=", main.touch.active, " paused=", main.paused)
		_ammo0 = g().player.ammo[0]
		_pos0 = g().player.global_position
		_touch_ev(0, fire.get_global_rect().get_center(), true)
		_touch_ev(1, Vector2(150, 450), true)
		_touch_drag(1, Vector2(150, 370), Vector2(0, -80))
		print("[test] Feuer + Joystick gedrückt, Munition vorher ", _ammo0)
	elif step == 3 and t > 4.0:
		step = 4
		_touch_ev(0, Vector2.ZERO, false)
		_touch_ev(1, Vector2.ZERO, false)
		var moved: float = g().player.global_position.distance_to(_pos0)
		print("[test] Munition nachher ", g().player.ammo[0], " (", _ammo0 - g().player.ammo[0], " Schüsse in 1 s), gelaufen ", snappedf(moved, 0.1), " m")
		_yaw0 = g().player.yaw
		_touch_ev(2, Vector2(900, 300), true)
		_touch_drag(2, Vector2(1000, 300), Vector2(100, 0))
		_touch_ev(2, Vector2(1000, 300), false)
	elif step == 4 and t > 4.5:
		step = 5
		print("[test] Blick gedreht um ", snappedf(g().player.yaw - _yaw0, 0.01), " rad (erwartet etwa -0.55)")
		print("[test] FERTIG")
		get_tree().quit()


func _host(_d: float) -> void:
	if step == 0 and t > 0.5:
		step = 1
		main.name_edit.text = "HostSpieler"
		main._on_create()
	elif step == 1 and g() != null and g().roster.size() >= 2:
		step = 2
		print("[test] Client ist da: ", g().roster.keys())
		g().host_set_mode(_mode)
		g().host_set_bots(2)
		g().start_match()
	elif step == 2 and t > 40.0:
		step = 3
		_report()
		print("[test] FERTIG")
		get_tree().quit()
	elif step == 1 and t > 20.0:
		print("[test] FEHLER: kein Client gekommen")
		get_tree().quit()


func _client(_d: float) -> void:
	if step == 0 and t > 2.0:
		step = 1
		main.name_edit.text = "ClientSpieler"
		main.code_edit.text = "LOKAL"
		main._on_join()
	elif step == 1 and g() != null and g().state == "play":
		step = 2
		print("[test] Client: Runde läuft, meine ID ", g().my_id)
	elif t > 38.0 and step < 9:
		step = 9
		_report()
		print("[test] FERTIG")
		get_tree().quit()


func _aim_and_fire() -> void:
	var gm = g()
	var p = gm.player
	var best := ""
	var bd := 1e9
	for id in gm.roster:
		if id != gm.my_id and gm.is_alive(id) and gm.is_enemy(gm.my_id, id):
			var d: float = p.global_position.distance_to(gm.actor_pos(id))
			if d < bd:
				bd = d
				best = id
	if best == "":
		return
	var tp: Vector3 = gm.actor_pos(best) + Vector3(0, 1.0, 0)
	var dir: Vector3 = tp - p.cam.global_position
	p.yaw = atan2(-dir.x, -dir.z)
	p.pitch = atan2(dir.y, Vector2(dir.x, dir.z).length())
	if _fire_t <= 0.0 and bd < 40.0 and gm.line_of_sight(p.cam.global_position, tp):
		_fire_t = 0.15
		p._try_fire()


func _report() -> void:
	var gm = g()
	if gm == null:
		print("[test] kein Spiel")
		return
	var parts := []
	for id in gm.roster:
		var e: Dictionary = gm.roster[id]
		parts.append("%s(%s hp=%d al=%s k=%d d=%d)" % [id, e["n"], int(e["hp"]), str(e["al"]), int(e["k"]), int(e["d"])])
	print("[test] t=%.0f state=%s mode=%d welle=%d gegner=%d puppets=%d bots=%d | %s" % [t, gm.state, gm.mode, gm.wave, gm.enemies_shown, gm.puppets.size(), gm.bots.size(), " ".join(parts)])
	print("[perf] fps=%d  draw_calls=%d  objekte=%d  primitive=%d  process_ms=%.2f  physics_ms=%.2f" % [Engine.get_frames_per_second(),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0])
	if gm.player:
		print("[test]   ich: pos=%s alive=%s waffe=%d munition=%s" % [str(gm.player.global_position.snapped(Vector3(0.1, 0.1, 0.1))), str(gm.player.alive), gm.player.weapon, str(gm.player.ammo)])
	for id in gm.bots:
		var b = gm.bots[id]
		print("[test]   bot %s pos=%s" % [id, str(b.global_position.snapped(Vector3(0.1, 0.1, 0.1)))])
		break
