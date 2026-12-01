extends CharacterBody3D
## Computer-Gegner. Läuft nur beim Host; die Clients sehen Bots als normale Figuren.

const Avatar := preload("res://scripts/avatar.gd")

var actor_id := ""
var kind := "std"           # std = Arena-Bot, grunt = Koop-Roboter, brute = großer Koop-Roboter
var game = null
var av = null
var agent: NavigationAgent3D
var pitch := 0.0
var speed := 6.0
var dmg := 9.0
var fire_rate := 3.0
var accuracy := 0.5
var view_range := 45.0
var weapon := 0

var _cool := 1.0
var _retarget := 0.0
var _target_id := ""
var _strafe := 1.0
var _strafe_t := 0.0
var _path_t := 0.0
var _roam := Vector3.ZERO
var _stuck_t := 0.0
var _last_pos := Vector3.ZERO
var _los_t := 0.0
var _sees := false


func setup(g, id: String, nm: String, col: Color, k: String) -> void:
	game = g
	actor_id = id
	kind = k
	set_meta("actor_id", id)
	collision_layer = 2
	collision_mask = 1
	floor_max_angle = deg_to_rad(46.0)
	var s := 1.45 if kind == "brute" else 1.0
	var cs := CollisionShape3D.new()
	var sh := CapsuleShape3D.new()
	sh.radius = 0.42 * s
	sh.height = 1.85 * s
	cs.shape = sh
	cs.position.y = 0.925 * s
	add_child(cs)
	av = Avatar.new()
	add_child(av)
	av.setup(nm, col, kind)
	agent = NavigationAgent3D.new()
	agent.radius = 0.5
	agent.height = 1.8
	agent.path_desired_distance = 0.9
	agent.target_desired_distance = 1.2
	add_child(agent)
	match kind:
		"grunt":
			speed = 5.2
			dmg = 6.0
			fire_rate = 2.2
			accuracy = 0.42
		"brute":
			speed = 3.8
			dmg = 18.0
			fire_rate = 0.9
			accuracy = 0.6
			weapon = 1
		_:
			speed = 6.2
			dmg = 9.0
			fire_rate = 4.0
			accuracy = 0.48
	_strafe = 1.0 if randf() < 0.5 else -1.0


func set_alive(v: bool) -> void:
	visible = v
	for c in get_children():
		if c is CollisionShape3D:
			c.disabled = not v


func _physics_process(delta: float) -> void:
	if game == null or not game.playing or not game.is_alive(actor_id):
		velocity = Vector3.ZERO
		return
	velocity.y -= 17.0 * delta
	_retarget -= delta
	if _retarget <= 0.0:
		_retarget = 0.6
		_target_id = game.bot_pick_target(self)
	var eye := global_position + Vector3(0, 1.55 * (1.45 if kind == "brute" else 1.0), 0)
	var move := Vector3.ZERO
	if _target_id != "" and game.is_alive(_target_id):
		var tp: Vector3 = game.actor_pos(_target_id)
		var aim := tp + Vector3(0, 1.2, 0)
		var to_t := aim - eye
		var dist := to_t.length()
		_los_t -= delta
		if _los_t <= 0.0:
			_los_t = 0.15
			_sees = dist < view_range and game.line_of_sight(eye, aim)
		var sees := _sees
		_face(to_t, delta)
		if sees:
			_strafe_t -= delta
			if _strafe_t <= 0.0:
				_strafe_t = randf_range(0.6, 1.8)
				_strafe = -_strafe
			var flat := Vector3(to_t.x, 0, to_t.z).normalized()
			var side := Vector3(-flat.z, 0, flat.x) * _strafe
			var want := 13.0 if weapon == 0 else 5.0
			if kind == "grunt":
				want = 9.0
			var fwd := 0.0
			if dist > want + 4.0:
				fwd = 1.0
			elif dist < want - 4.0:
				fwd = -0.7
			move = (flat * fwd + side * 0.8).normalized()
			_cool -= delta
			if _cool <= 0.0:
				_cool = randf_range(0.75, 1.35) / fire_rate
				game.bot_shoot(self, _target_id, aim, eye)
		else:
			move = _path_dir(tp, delta)
	else:
		if _roam == Vector3.ZERO or global_position.distance_to(_roam) < 2.0:
			_roam = game.random_point()
		move = _path_dir(_roam, delta)
		if move.length() > 0.1:
			_face(move, delta)
	velocity.x = move.x * speed
	velocity.z = move.z * speed
	move_and_slide()
	# Festgefahren? Kurz springen.
	if is_on_floor() and move.length() > 0.5:
		if global_position.distance_to(_last_pos) < speed * delta * 0.2:
			_stuck_t += delta
			if _stuck_t > 0.5:
				velocity.y = 6.0
				_stuck_t = 0.0
				_strafe = -_strafe
		else:
			_stuck_t = 0.0
	_last_pos = global_position
	if global_position.y < -15.0:
		game.bot_fell(actor_id)


func _path_dir(target: Vector3, delta: float) -> Vector3:
	_path_t -= delta
	if _path_t <= 0.0:
		_path_t = 0.5
		agent.target_position = target
	var nxt := agent.get_next_path_position()
	var d := nxt - global_position
	d.y = 0.0
	if d.length() < 0.05:
		d = target - global_position
		d.y = 0.0
	return d.normalized()


func _face(dir: Vector3, delta: float) -> void:
	var y := atan2(-dir.x, -dir.z)
	rotation.y = lerp_angle(rotation.y, y, minf(1.0, delta * 8.0))
	var flat := Vector2(dir.x, dir.z).length()
	pitch = lerpf(pitch, atan2(dir.y, maxf(flat, 0.01)), minf(1.0, delta * 8.0))
	if av:
		av.set_look(pitch)
