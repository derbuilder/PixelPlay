extends StaticBody3D
## Anzeige eines anderen Spielers (oder eines Bots beim Client). Wird über Netzwerk-Schnappschüsse bewegt.
## Zwischen zwei Schnappschüssen gleitet die Figur gleichmäßig von der alten zur neuen Position
## (im gemessenen Takt der ankommenden Pakete), statt zu springen oder hinterherzuziehen.

const Avatar := preload("res://scripts/avatar.gd")

var actor_id := ""
var av = null
var target_pos := Vector3.ZERO
var alive := false
var _cs: CollisionShape3D
var _has_state := false
var _from_pos := Vector3.ZERO
var _from_yaw := 0.0
var _from_pitch := 0.0
var _to_yaw := 0.0
var _to_pitch := 0.0
var _vel := Vector3.ZERO
var _t := 1.0
var _interval := 0.05
var _last_ms := 0


func setup(id: String, nm: String, col: Color, kind := "std") -> void:
	actor_id = id
	set_meta("actor_id", id)
	collision_layer = 2
	collision_mask = 0
	# Wird im _process bewegt, nicht im Physik-Takt
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var s := 1.45 if kind == "brute" else 1.0
	_cs = CollisionShape3D.new()
	var sh := CapsuleShape3D.new()
	sh.radius = 0.42 * s
	sh.height = 1.85 * s
	_cs.shape = sh
	_cs.position.y = 0.925 * s
	add_child(_cs)
	av = Avatar.new()
	add_child(av)
	av.setup(nm, col, kind)
	set_alive(false)


func apply_state(p: Vector3, yaw: float, pitch: float, is_alive: bool) -> void:
	var now := Time.get_ticks_msec()
	var jump := not _has_state or p.distance_to(position) > 6.0 or (is_alive and not alive)
	if _has_state and not jump:
		# Takt der Pakete messen (geglättet), damit die Bewegung genau so lange dauert
		var dt := clampf((now - _last_ms) / 1000.0, 0.02, 0.25)
		_interval = lerpf(_interval, dt, 0.25)
		_vel = (p - target_pos) / maxf(_interval, 0.02)
	else:
		_vel = Vector3.ZERO
	_last_ms = now
	_has_state = true
	if jump:
		position = p
		rotation.y = yaw
		av.set_look(pitch)
		_from_pos = p
		_from_yaw = yaw
		_from_pitch = pitch
	else:
		_from_pos = position
		_from_yaw = rotation.y
		_from_pitch = av.head.rotation.x
	target_pos = p
	_to_yaw = yaw
	_to_pitch = pitch
	_t = 0.0
	if is_alive != alive:
		set_alive(is_alive)


func set_alive(v: bool) -> void:
	alive = v
	visible = v
	_cs.disabled = not v


func _process(delta: float) -> void:
	if not _has_state:
		return
	_t += delta / _interval
	if _t <= 1.0:
		position = _from_pos.lerp(target_pos, _t)
		rotation.y = lerp_angle(_from_yaw, _to_yaw, _t)
		av.set_look(lerpf(_from_pitch, _to_pitch, _t))
	else:
		# Paket kommt zu spät: kurz in Laufrichtung weiterbewegen (höchstens 0,15 s), dann stehen bleiben
		var extra := minf((_t - 1.0) * _interval, 0.15)
		position = target_pos + _vel * extra
		rotation.y = _to_yaw
		av.set_look(_to_pitch)
