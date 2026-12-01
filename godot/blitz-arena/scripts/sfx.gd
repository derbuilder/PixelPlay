extends Node
## Soundeffekte, die beim Start per Code erzeugt werden (keine Audio-Dateien nötig).

const RATE := 22050

var _sounds := {}
var _p2d: Array[AudioStreamPlayer] = []
var _p3d: Array[AudioStreamPlayer3D] = []
var _i2 := 0
var _i3 := 0
var volume := 0.8


func _ready() -> void:
	for k in ["blaster:0.12", "shotgun:0.35", "rail:0.45", "hit:0.06", "head:0.1", "kill:0.3",
			"reload:0.32", "hurt:0.18", "pickup:0.25", "jump:0.08", "wave:0.8"]:
		var parts: PackedStringArray = k.split(":")
		_sounds[parts[0]] = _gen(float(parts[1]), parts[0])
	for i in 6:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_p2d.append(p)
	for i in 10:
		var p := AudioStreamPlayer3D.new()
		p.unit_size = 8.0
		p.max_distance = 70.0
		add_child(p)
		_p3d.append(p)


func play(kind: String, pitch := 1.0) -> void:
	if not _sounds.has(kind):
		return
	var p := _p2d[_i2]
	_i2 = (_i2 + 1) % _p2d.size()
	p.stream = _sounds[kind]
	p.pitch_scale = pitch * randf_range(0.95, 1.05)
	p.volume_db = linear_to_db(volume)
	p.play()


func play_at(kind: String, pos: Vector3) -> void:
	if not _sounds.has(kind):
		return
	var p := _p3d[_i3]
	_i3 = (_i3 + 1) % _p3d.size()
	if not p.is_inside_tree():
		return
	p.global_position = pos
	p.stream = _sounds[kind]
	p.pitch_scale = randf_range(0.92, 1.06)
	p.volume_db = linear_to_db(volume)
	p.play()


func _wave(kind: String, t: float) -> float:
	var noise := randf() * 2.0 - 1.0
	match kind:
		"blaster":
			return noise * 0.5 * exp(-t * 40.0) + sin(TAU * (900.0 - t * 4000.0) * t) * 0.5 * exp(-t * 30.0)
		"shotgun":
			return noise * exp(-t * 11.0) * 0.9 + sin(TAU * 70.0 * t) * exp(-t * 14.0) * 0.6
		"rail":
			return sin(TAU * (1800.0 - t * 3200.0) * t) * exp(-t * 6.0) * 0.55 + noise * exp(-t * 25.0) * 0.4
		"hit":
			return sin(TAU * 1500.0 * t) * exp(-t * 60.0) * 0.6
		"head":
			return sin(TAU * 2200.0 * t) * exp(-t * 35.0) * 0.6
		"kill":
			var f := 880.0 if t < 0.1 else 1320.0
			return sin(TAU * f * t) * exp(-fmod(t, 0.1) * 12.0) * 0.45
		"reload":
			var a := exp(-t * 80.0)
			if t > 0.22:
				a += exp(-(t - 0.22) * 80.0)
			return noise * a * 0.5
		"hurt":
			return sin(TAU * 110.0 * t) * exp(-t * 18.0) * 0.8
		"pickup":
			return sin(TAU * (500.0 + t * 2400.0) * t) * exp(-t * 8.0) * 0.45
		"jump":
			return noise * exp(-t * 50.0) * 0.25
		"wave":
			return (sin(TAU * 220.0 * t) + sin(TAU * 330.0 * t) * 0.6) * exp(-t * 3.0) * 0.35
	return 0.0


func _gen(length: float, kind: String) -> AudioStreamWAV:
	var n := int(length * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var v: float = _wave(kind, float(i) / RATE)
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	return w
