extends CharacterBody3D
## Der eigene Spieler: Ego-Perspektive, Laufen, Springen, Schießen.
## Treffer werden hier per Strahl berechnet und an den Host gemeldet.

const Defs := preload("res://scripts/defs.gd")
const SPEED := 7.0
const SPRINT := 10.0
const JUMP := 6.4
const GRAVITY := 17.0
const GUN_POS := Vector3(0.2, -0.17, -0.36)

var game = null
var actor_id := ""
var cam: Camera3D
var gun_pivot: Node3D
var gun_models: Array[Node3D] = []
var muzzle: Node3D
var flash_mesh: MeshInstance3D
var _cam_h := 1.6
var yaw := 0.0
var pitch := 0.0
var sens := 0.0025
var fov := 78.0
var alive := false
var weapon := 0
var ammo: Array[int] = []
var cool := 0.0
var reload_t := 0.0
var recoil := 0.0
var zoom_k := 0.0
var _trigger_was := false
var _bob := 0.0
var _flash_t := 0.0
var _pick_cd := 0.0


func setup(g, id: String) -> void:
	game = g
	actor_id = id
	set_meta("actor_id", id)
	collision_layer = 2
	collision_mask = 1
	floor_max_angle = deg_to_rad(46.0)
	var cs := CollisionShape3D.new()
	var sh := CapsuleShape3D.new()
	sh.radius = 0.4
	sh.height = 1.8
	cs.shape = sh
	cs.position.y = 0.9
	add_child(cs)

	# Die Kamera wird in jedem Bild selbst gesetzt (flüssiger Mausblick auch auf 120/144-Hz-Bildschirmen)
	cam = Camera3D.new()
	cam.top_level = true
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cam.fov = fov
	cam.near = 0.04
	cam.far = 300.0
	add_child(cam)
	cam.current = true

	gun_pivot = Node3D.new()
	gun_pivot.position = GUN_POS
	gun_pivot.scale = Vector3(0.5, 0.5, 0.5)
	cam.add_child(gun_pivot)
	_build_guns()
	muzzle = Node3D.new()
	muzzle.position = Vector3(0, 0.03, -0.62)
	gun_pivot.add_child(muzzle)
	flash_mesh = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.09
	sm.height = 0.18
	sm.radial_segments = 8
	sm.rings = 4
	flash_mesh.mesh = sm
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.albedo_color = Color(1.0, 0.9, 0.55)
	flash_mesh.material_override = fm
	flash_mesh.visible = false
	muzzle.add_child(flash_mesh)

	for w in Defs.WEAPONS:
		ammo.append(int(w["mag"]))
	_select(0, true)


func _build_guns() -> void:
	var dark := _mat(Color(0.13, 0.14, 0.18))
	for i in Defs.WEAPONS.size():
		var root := Node3D.new()
		var accent := _mat(Defs.WEAPONS[i]["color"], true)
		match i:
			0:
				_part(root, Vector3(0.09, 0.12, 0.55), Vector3(0, 0, -0.2), dark)
				_part(root, Vector3(0.1, 0.03, 0.4), Vector3(0, 0.07, -0.22), accent)
				_part(root, Vector3(0.07, 0.16, 0.08), Vector3(0, -0.12, -0.05), dark)
			1:
				_part(root, Vector3(0.14, 0.14, 0.62), Vector3(0, 0, -0.22), _mat(Color(0.35, 0.22, 0.14)))
				_part(root, Vector3(0.05, 0.05, 0.3), Vector3(-0.03, 0.05, -0.62), dark)
				_part(root, Vector3(0.05, 0.05, 0.3), Vector3(0.03, 0.05, -0.62), dark)
				_part(root, Vector3(0.15, 0.03, 0.2), Vector3(0, -0.08, -0.3), accent)
			2:
				_part(root, Vector3(0.08, 0.1, 0.85), Vector3(0, 0, -0.3), dark)
				for k in 3:
					_part(root, Vector3(0.12, 0.12, 0.05), Vector3(0, 0, -0.25 - k * 0.15), accent)
				_part(root, Vector3(0.05, 0.08, 0.2), Vector3(0, 0.1, -0.1), dark)
		gun_pivot.add_child(root)
		gun_models.append(root)


func _part(root: Node3D, size: Vector3, pos: Vector3, m: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)


func _mat(c: Color, glow := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	if glow:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


func _unhandled_input(e: InputEvent) -> void:
	if game == null or not game.playing or not game.input_active:
		return
	# Maus-Ereignisse, die nur aus Touch nachgemacht werden, ignorieren (Touch hat eigene Steuerung)
	var real_mouse: bool = not game.touch_mode and e.device != InputEvent.DEVICE_ID_EMULATION
	if e is InputEventMouseMotion and real_mouse:
		add_look(e.relative * sens)
	elif e is InputEventMouseButton and e.pressed and real_mouse:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP:
			_select((weapon + Defs.WEAPONS.size() - 1) % Defs.WEAPONS.size())
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_select((weapon + 1) % Defs.WEAPONS.size())
	elif e is InputEventKey and e.pressed and not e.echo:
		match e.physical_keycode:
			KEY_1:
				_select(0)
			KEY_2:
				_select(1)
			KEY_3:
				_select(2)
			KEY_R:
				start_reload()


func _physics_process(delta: float) -> void:
	rotation.y = yaw
	if not alive:
		velocity = Vector3.ZERO
		return
	var active: bool = game.input_active
	var touch = game.touch if game.touch_mode else null
	var iv := Vector2.ZERO
	if active:
		if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
			iv.y -= 1.0
		if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
			iv.y += 1.0
		if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
			iv.x -= 1.0
		if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
			iv.x += 1.0
		if touch:
			iv += touch.move
	iv = iv.limit_length(1.0)
	var wish := Basis(Vector3.UP, yaw) * Vector3(iv.x, 0.0, iv.y)
	wish.y = 0.0
	var sprint: bool = active and zoom_k < 0.5 and iv.y < 0.0 and (Input.is_physical_key_pressed(KEY_SHIFT) or (touch != null and iv.length() > 0.95 and iv.y < -0.75))
	var spd := SPRINT if sprint else SPEED
	if zoom_k > 0.5:
		spd *= 0.55
	var accel := 70.0 if is_on_floor() else 16.0
	var hv := Vector2(velocity.x, velocity.z).move_toward(Vector2(wish.x, wish.z) * spd, accel * delta)
	velocity.x = hv.x
	velocity.z = hv.y
	velocity.y -= GRAVITY * delta
	var jump: bool = active and (Input.is_physical_key_pressed(KEY_SPACE) or (touch != null and touch.take_jump()))
	if is_on_floor() and jump:
		velocity.y = JUMP
		Sfx.play("jump")
	move_and_slide()
	if is_on_floor():
		_bob += hv.length() * delta
	if global_position.y < -15.0:
		game.local_fell()
	_pick_cd -= delta
	if _pick_cd <= 0.0:
		_pick_cd = 0.25
		game.check_pickups(global_position)


func _process(delta: float) -> void:
	_update_camera(delta)
	cool -= delta
	if reload_t > 0.0:
		reload_t -= delta
		if reload_t <= 0.0:
			ammo[weapon] = int(Defs.WEAPONS[weapon]["mag"])
	var w: Dictionary = Defs.WEAPONS[weapon]
	var active: bool = game != null and game.playing and game.input_active and alive
	var touch_mode: bool = game != null and game.touch_mode and game.touch != null
	var trig := false
	var zoom_btn := false
	if active:
		if touch_mode:
			trig = game.touch.fire_held
			zoom_btn = game.touch.zoom_on
		else:
			trig = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
			zoom_btn = Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	if trig and (bool(w["auto"]) or not _trigger_was):
		_try_fire()
	_trigger_was = trig
	var want_zoom := active and bool(w["zoom"]) and reload_t <= 0.0 and zoom_btn
	zoom_k = move_toward(zoom_k, 1.0 if want_zoom else 0.0, delta * 7.0)
	cam.fov = lerpf(fov, 26.0, zoom_k)
	gun_pivot.visible = alive and zoom_k < 0.6
	recoil = move_toward(recoil, 0.0, delta * 7.0)
	var bob := sin(_bob * 1.7) * 0.012
	var down := -0.18 if reload_t > 0.0 else 0.0
	gun_pivot.position = gun_pivot.position.lerp(GUN_POS + Vector3(0, bob + down, recoil * 0.05), minf(1.0, delta * 18.0))
	gun_pivot.rotation.x = recoil * 0.15
	if _flash_t > 0.0:
		_flash_t -= delta
	flash_mesh.visible = _flash_t > 0.0


## Kamera an die (zwischen Physik-Schritten geglättete) Position setzen und Blickrichtung anwenden.
func _update_camera(delta: float) -> void:
	_cam_h = lerpf(_cam_h, 1.6 if alive else 4.5, minf(1.0, delta * 4.0))
	var origin := get_global_transform_interpolated().origin
	cam.global_transform = Transform3D(Basis.from_euler(Vector3(pitch, yaw, 0.0)), origin + Vector3(0.0, _cam_h, 0.0))


func _try_fire() -> void:
	if cool > 0.0 or reload_t > 0.0:
		return
	var w: Dictionary = Defs.WEAPONS[weapon]
	if ammo[weapon] <= 0:
		start_reload()
		return
	ammo[weapon] -= 1
	cool = 1.0 / float(w["rate"])
	recoil = 1.0
	_flash_t = 0.05
	Sfx.play(str(w["snd"]))
	var spread: float = w["spread"]
	if weapon == 2 and zoom_k > 0.9:
		spread = 0.0
	if Vector2(velocity.x, velocity.z).length() > 1.5 or not is_on_floor():
		spread += float(w["move_spread"])
	var from := cam.global_position
	var b := cam.global_transform.basis
	var space := get_world_3d().direct_space_state
	var ends: Array = []
	var hits := {}
	for i in int(w["pellets"]):
		var ox := (randf() - randf()) * spread
		var oy := (randf() - randf()) * spread
		var dir := (-b.z + b.x * ox + b.y * oy).normalized()
		var to := from + dir * float(w["range"])
		var q := PhysicsRayQueryParameters3D.create(from, to, 3, [get_rid()])
		var r := space.intersect_ray(q)
		var end := to
		if not r.is_empty():
			end = r["position"]
			var col = r["collider"]
			if col != null and col.has_meta("actor_id"):
				var vid := str(col.get_meta("actor_id"))
				var hs: bool = (end.y - col.global_position.y) > game.head_y(vid)
				var d := float(w["dmg"]) * (1.6 if hs else 1.0)
				if not hits.has(vid):
					hits[vid] = [0.0, false]
				hits[vid][0] += d
				hits[vid][1] = hits[vid][1] or hs
			else:
				game.spark(end, r["normal"])
		ends.append(end)
	pitch = clampf(pitch + float(w["kick"]), -1.5, 1.5)
	game.local_shot(muzzle.global_position, ends, weapon)
	for vid in hits:
		game.local_hit(vid, hits[vid][0], weapon, hits[vid][1])
	if ammo[weapon] == 0:
		start_reload()


func add_look(d: Vector2) -> void:
	var k := 0.4 if zoom_k > 0.5 else 1.0
	yaw -= d.x * k
	pitch = clampf(pitch - d.y * k, -1.5, 1.5)


func next_weapon() -> void:
	_select((weapon + 1) % Defs.WEAPONS.size())


func start_reload() -> void:
	var w: Dictionary = Defs.WEAPONS[weapon]
	if reload_t > 0.0 or ammo[weapon] >= int(w["mag"]) or not alive:
		return
	reload_t = float(w["reload"])
	Sfx.play("reload")


func _select(i: int, force := false) -> void:
	if i == weapon and not force:
		return
	weapon = i
	reload_t = 0.0
	cool = maxf(cool, 0.2)
	for k in gun_models.size():
		gun_models[k].visible = k == i
	gun_pivot.position.y = -0.45


func respawn(pos: Vector3, y: float) -> void:
	global_position = pos
	reset_physics_interpolation()
	velocity = Vector3.ZERO
	yaw = y
	pitch = 0.0
	alive = true
	reload_t = 0.0
	for k in Defs.WEAPONS.size():
		ammo[k] = int(Defs.WEAPONS[k]["mag"])
	_cam_h = 1.6


func die() -> void:
	alive = false
	zoom_k = 0.0
	reload_t = 0.0
