extends Node3D
## Aussehen einer Spielfigur (für andere Spieler und Bots): Körper, Kopf mit Visier, Waffe, Namensschild.

var body_mat: StandardMaterial3D
var head: Node3D
var label: Label3D
var _base_color := Color.WHITE
var _flash := 0.0


func setup(name_text: String, color: Color, kind := "std") -> void:
	_base_color = color
	body_mat = StandardMaterial3D.new()
	body_mat.albedo_color = color
	body_mat.roughness = 0.6

	var body := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.38
	cap.height = 1.35
	cap.radial_segments = 12
	cap.rings = 2
	body.mesh = cap
	body.position = Vector3(0, 0.72, 0)
	body.material_override = body_mat
	add_child(body)

	var belt := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.4
	bm.bottom_radius = 0.4
	bm.height = 0.12
	bm.radial_segments = 12
	bm.rings = 1
	belt.mesh = bm
	belt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	belt.position = Vector3(0, 0.75, 0)
	belt.material_override = _plain(color.darkened(0.55))
	add_child(belt)

	head = Node3D.new()
	head.position = Vector3(0, 1.52, 0)
	add_child(head)
	var hm := MeshInstance3D.new()
	var hb := BoxMesh.new()
	hb.size = Vector3(0.48, 0.42, 0.48)
	hm.mesh = hb
	hm.material_override = body_mat
	head.add_child(hm)

	var visor := MeshInstance3D.new()
	var vb := BoxMesh.new()
	vb.size = Vector3(0.4, 0.13, 0.05)
	visor.mesh = vb
	visor.position = Vector3(0, 0.04, -0.25)
	visor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var vm := StandardMaterial3D.new()
	vm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	vm.albedo_color = Color(1.0, 0.35, 0.3) if kind != "std" else Color(0.35, 0.95, 1.0)
	visor.material_override = vm
	head.add_child(visor)

	var gun := MeshInstance3D.new()
	var gb := BoxMesh.new()
	gb.size = Vector3(0.1, 0.13, 0.65)
	gun.mesh = gb
	gun.position = Vector3(0.28, -0.32, -0.35)
	gun.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gun.material_override = _plain(Color(0.12, 0.12, 0.15))
	head.add_child(gun)

	label = Label3D.new()
	label.text = name_text
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = Vector3(0, 2.15, 0)
	label.font_size = 40
	label.pixel_size = 0.006
	label.outline_size = 10
	label.modulate = color.lightened(0.35)
	label.no_depth_test = false
	add_child(label)

	if kind == "brute":
		scale = Vector3(1.45, 1.45, 1.45)


func set_look(pitch: float) -> void:
	if head:
		head.rotation.x = pitch


func set_label(t: String, c: Color) -> void:
	if label:
		label.text = t
		label.modulate = c.lightened(0.35)


func flash() -> void:
	_flash = 0.09
	if body_mat:
		body_mat.albedo_color = Color(1, 1, 1)


func _process(delta: float) -> void:
	if _flash > 0.0:
		_flash -= delta
		if _flash <= 0.0 and body_mat:
			body_mat.albedo_color = _base_color


func _plain(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	return m
