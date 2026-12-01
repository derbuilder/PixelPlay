extends Node3D
## Die Arena: wird komplett per Code gebaut (Boden, Wände, Plattformen, Rampen, Deckung).
## Alle Spieler bauen exakt dieselbe Arena, deshalb muss nichts übertragen werden.
##
## Leistung: Alle Blöcke mit demselben Material werden zu EINEM Modell zusammengefasst
## (wenige Zeichenaufrufe), die Kollision bleibt getrennt. Keine Lampen außer der Sonne.

const HALF := 32.0

var nav: NavigationRegion3D
var sun: DirectionalLight3D
var env: Environment
var spawns: Array[Vector3] = []
var team_spawns := [[], []]          # 0 = Rot (Westen), 1 = Blau (Osten)
var pack_points: Array[Vector3] = []
var pack_nodes: Array[Node3D] = []

var _mats := {}
var _batches := {}                   # Material-Name -> Array von [Transform3D, Vector3 Größe]


func build() -> void:
	_make_env()
	_make_materials()
	nav = NavigationRegion3D.new()
	var nm := NavigationMesh.new()
	nm.agent_radius = 0.5
	nm.agent_height = 2.0
	nm.agent_max_climb = 0.5
	nm.agent_max_slope = 40.0
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1
	nav.navigation_mesh = nm
	add_child(nav)

	# Boden und Außenwände
	_box(Vector3(0, -0.5, 0), Vector3(HALF * 2 + 2, 1, HALF * 2 + 2), "floor")
	_box(Vector3(0, 4, -HALF - 0.5), Vector3(HALF * 2 + 2, 8, 1), "wall")
	_box(Vector3(0, 4, HALF + 0.5), Vector3(HALF * 2 + 2, 8, 1), "wall")
	_box(Vector3(-HALF - 0.5, 4, 0), Vector3(1, 8, HALF * 2 + 2), "wall")
	_box(Vector3(HALF + 0.5, 4, 0), Vector3(1, 8, HALF * 2 + 2), "wall")
	for z in [-HALF, HALF]:
		_strip(Vector3(0, 0.15, z - sign(z) * 0.02), Vector3(HALF * 2, 0.12, 0.06), "neon_a")
	for x in [-HALF, HALF]:
		_strip(Vector3(x - sign(x) * 0.02, 0.15, 0), Vector3(0.06, 0.12, HALF * 2), "neon_b")

	# Zentrale Plattform mit vier Rampen
	_box(Vector3(0, 1, 0), Vector3(12, 2, 12), "plat")
	_strip(Vector3(0, 2.02, 0), Vector3(3, 0.04, 3), "neon_a")
	for d in [Vector3(0, 0, 1), Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(-1, 0, 0)]:
		_ramp(d * 6.0, d, 4.0, 5.0, 2.0)

	# Laufstege an Nord- und Südwand (Höhe 3) mit Rampen
	for zs in [-1.0, 1.0]:
		_box(Vector3(0, 1.5, zs * 28.5), Vector3(28, 3, 5), "plat")
		_strip(Vector3(0, 3.02, zs * 26.05), Vector3(28, 0.04, 0.1), "neon_b")
		for xs in [-1.0, 1.0]:
			_ramp(Vector3(xs * 14.0, 0, zs * 28.5), Vector3(xs, 0, 0), 4.0, 7.0, 3.0)

	# Deckung: Kisten, Säulen, Mauern (symmetrisch)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(Vector3(sx * 14, 1, sz * 13), Vector3(2, 2, 2), "crate")
			_box(Vector3(sx * 15.6, 0.6, sz * 11.8), Vector3(1.2, 1.2, 1.2), "crate")
			_box(Vector3(sx * 22, 1.5, sz * 6), Vector3(1.2, 3, 7), "wall")
			_box(Vector3(sx * 8, 2.5, sz * 19), Vector3(1.4, 5, 1.4), "pillar")
			_box(Vector3(sx * 25, 1, sz * 18), Vector3(4, 2, 1), "crate")
			_box(Vector3(sx * 4, 0.75, sz * 12), Vector3(5, 1.5, 0.8), "wall")
		_box(Vector3(sx * 29.8, 1, 0), Vector3(2, 2, 3), "crate")
		_box(Vector3(sx * 12, 2.5, 0), Vector3(1.4, 5, 1.4), "pillar")

	_commit_batches()

	# Spawnpunkte
	for p in [Vector3(-27, 0, -20), Vector3(-27, 0, 0), Vector3(-27, 0, 20), Vector3(-18, 0, -8),
			Vector3(-18, 0, 8), Vector3(-10, 0, -22), Vector3(-10, 0, 22)]:
		spawns.append(p)
		team_spawns[0].append(p)
		var q := Vector3(-p.x, 0, -p.z)
		spawns.append(q)
		team_spawns[1].append(q)
	spawns.append(Vector3(0, 2, 0))

	# Lebens-Pakete
	pack_points.assign([Vector3(0, 2.0, 0), Vector3(0, 3.0, -28.5), Vector3(0, 3.0, 28.5),
		Vector3(-29, 0, -29), Vector3(29, 0, 29)])
	for p in pack_points:
		var n := _make_pack()
		n.position = p
		add_child(n)
		pack_nodes.append(n)


func bake_nav() -> void:
	if nav and nav.navigation_mesh:
		nav.bake_navigation_mesh(false)


func set_pack(i: int, on: bool) -> void:
	if i >= 0 and i < pack_nodes.size():
		pack_nodes[i].visible = on


## Grafik-Qualität: 0 = Niedrig, 1 = Mittel, 2 = Hoch
func apply_quality(q: int) -> void:
	sun.shadow_enabled = q >= 1
	if q == 1:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		sun.directional_shadow_max_distance = 45.0
	else:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		sun.directional_shadow_max_distance = 70.0
	env.glow_enabled = q >= 2
	RenderingServer.directional_shadow_atlas_set_size(4096 if q >= 2 else 2048, true)
	var vp := get_viewport()
	vp.msaa_3d = Viewport.MSAA_2X if q >= 2 else Viewport.MSAA_DISABLED
	# Keine Auflösungs-Skalierung: im Browser-Renderer kostet das Hochrechnen mehr, als es spart
	vp.scaling_3d_scale = 1.0


func _process(delta: float) -> void:
	for n in pack_nodes:
		if n.visible:
			n.rotate_y(delta * 1.6)


# ---------- Bausteine ----------

## Nur Kollision anlegen; das Aussehen wird gesammelt und später zusammengefasst.
func _box(pos: Vector3, size: Vector3, mat: String) -> void:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	b.collision_mask = 0
	b.position = pos
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	b.add_child(cs)
	nav.add_child(b)
	_add_batch(mat, Transform3D(Basis(), pos), size)


func _ramp(top: Vector3, dir: Vector3, width: float, length: float, height: float) -> void:
	var ang := atan2(height, length)
	var slope_len := sqrt(length * length + height * height)
	var thick := 0.3
	var mid := top + dir * (length * 0.5)
	var pos := Vector3(mid.x, height * 0.5 - thick * 0.5 / cos(ang), mid.z)
	var basis := Basis.from_euler(Vector3(ang, atan2(dir.x, dir.z), 0))
	var size := Vector3(width, thick, slope_len)
	var b := StaticBody3D.new()
	b.collision_layer = 1
	b.collision_mask = 0
	b.transform = Transform3D(basis, pos)
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	b.add_child(cs)
	nav.add_child(b)
	_add_batch("ramp", Transform3D(basis, pos), size)


func _strip(pos: Vector3, size: Vector3, mat: String) -> void:
	_add_batch(mat, Transform3D(Basis(), pos), size)


func _add_batch(mat: String, xf: Transform3D, size: Vector3) -> void:
	if not _batches.has(mat):
		_batches[mat] = []
	_batches[mat].append([xf, size])


## Alle gesammelten Blöcke eines Materials zu einem Modell verschmelzen.
func _commit_batches() -> void:
	for mat in _batches:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for item in _batches[mat]:
			var bm := BoxMesh.new()
			bm.size = item[1]
			st.append_from(bm, 0, item[0])
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = _mats[mat]
		if str(mat).begins_with("neon"):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	_batches.clear()


func _make_pack() -> Node3D:
	var root := Node3D.new()
	root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.25, 1.0, 0.5)
	var white := StandardMaterial3D.new()
	white.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	white.albedo_color = Color(1, 1, 1)
	var base := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.7, 0.7, 0.7)
	base.mesh = bm
	base.material_override = mat
	base.position.y = 0.6
	base.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(base)
	for s in [Vector3(0.75, 0.18, 0.18), Vector3(0.18, 0.75, 0.18)]:
		var c := MeshInstance3D.new()
		var cm := BoxMesh.new()
		cm.size = s
		c.mesh = cm
		c.material_override = white
		c.position = Vector3(0, 0.6, 0.36)
		c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(c)
	return root


func _make_env() -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.10, 0.16, 0.38)
	sm.sky_horizon_color = Color(0.55, 0.45, 0.75)
	sm.ground_bottom_color = Color(0.05, 0.05, 0.1)
	sm.ground_horizon_color = Color(0.4, 0.35, 0.6)
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = false
	env.glow_intensity = 0.6
	we.environment = env
	add_child(we)

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.light_energy = 1.1
	sun.light_color = Color(1.0, 0.95, 0.88)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 45.0
	add_child(sun)


func _make_materials() -> void:
	_mats["floor"] = _tex_mat(Color(0.20, 0.23, 0.32), Color(0.26, 0.30, 0.42), 0.25)
	_mats["wall"] = _tex_mat(Color(0.16, 0.17, 0.24), Color(0.20, 0.21, 0.30), 0.5)
	_mats["plat"] = _tex_mat(Color(0.18, 0.36, 0.42), Color(0.22, 0.44, 0.50), 0.5)
	_mats["ramp"] = _tex_mat(Color(0.22, 0.40, 0.46), Color(0.28, 0.50, 0.56), 0.5)
	_mats["crate"] = _tex_mat(Color(0.75, 0.42, 0.16), Color(0.85, 0.52, 0.22), 0.5)
	_mats["pillar"] = _tex_mat(Color(0.42, 0.24, 0.55), Color(0.50, 0.30, 0.64), 0.5)
	_mats["neon_a"] = _neon(Color(0.2, 0.9, 1.0))
	_mats["neon_b"] = _neon(Color(1.0, 0.3, 0.8))


func _tex_mat(a: Color, b: Color, scale: float) -> StandardMaterial3D:
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	img.fill(a)
	img.fill_rect(Rect2i(0, 0, 32, 32), b)
	img.fill_rect(Rect2i(32, 32, 32, 32), b)
	var edge := a.darkened(0.25)
	img.fill_rect(Rect2i(0, 0, 64, 2), edge)
	img.fill_rect(Rect2i(0, 0, 2, 64), edge)
	img.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(scale, scale, scale)
	m.roughness = 0.85
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return m


func _neon(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	return m
