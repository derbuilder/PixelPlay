extends Node3D
## Eine Spielsitzung: Lobby, Runde und alle Netzwerk-Nachrichten.
## Der Host entscheidet über Leben, Punkte, Spawns und Bots.
## Jeder Spieler bewegt seine eigene Figur selbst und meldet seine Treffer an den Host.

signal lobby_changed
signal match_started
signal match_ended(title: String, rows: Array)
signal back_to_lobby
signal session_failed(reason: String)
signal session_hosted(code: String)

const Defs := preload("res://scripts/defs.gd")
const PlayerScript := preload("res://scripts/player.gd")
const PuppetScript := preload("res://scripts/puppet.gd")
const BotScript := preload("res://scripts/bot.gd")
const HudScript := preload("res://scripts/hud.gd")

var world = null
var hud = null
var player = null
var is_host := false
var offline := false
var my_id := ""
var my_name := ""
var state := "connecting"      # connecting, lobby, play, end
var playing := false
var mode := Defs.MODE_FFA
var bot_count := 3
var roster := {}               # id -> {n, t, c, k, d, b, hp, mh, al, kd}
var order: Array = []          # Host: Menschen in Beitritts-Reihenfolge
var puppets := {}
var bots := {}
var states := {}               # Host: letzte Position der Clients
var pid_of := {}
var id_of := {}
var next_num := 2
var team_score := [0, 0]
var time_left := Defs.TIME_LIMIT
var wave := 0
var wave_left := 0
var wave_break := 0.0
var enemies_alive := 0
var enemies_shown := 0
var packs_on: Array = []
var pack_timers: Array = []
var respawn_q := {}
var end_t := 0.0
var sens := 0.0025
var fov := 78.0
var input_active := false     # false, solange das Pause-Menü offen ist
var touch_mode := false       # true auf iPad / Touch-Geräten
var touch = null              # touch.gd (gesetzt von main.gd)

var _snap_t := 0.0
var _send_t := 0.0
var _spawn_t := 0.0
var _bot_seq := 0
var _last_hp := 100.0
var _pick_cd := 0.0
var _fell_sent := false
var _roster_dirty := false
var _board_t := 0.0
var room_code := ""            # wird von main.gd gesetzt und im Spiel angezeigt
var ping_ms := -1
var _last_seen := {}           # Host: id -> Zeit der letzten Nachricht
var _last_host_ms := 0
var _ping_sent := 0
var _snap_out := 0
var _snap_in := 0
var _s_out := 0
var _tracer_pool: Array = []
var _tracer_mats: Array = []
var _tracer_i := 0
var _spark_pool: Array = []
var _spark_i := 0


func setup(w, nm: String, s: float, f: float) -> void:
	world = w
	my_name = nm
	sens = s
	fov = f
	hud = HudScript.new()
	add_child(hud)
	hud.visible = false
	_make_fx_pools()
	for i in world.pack_points.size():
		packs_on.append(true)
		pack_timers.append(0.0)
	Net.message.connect(_on_net_msg)
	Net.peer_left.connect(_on_peer_left)
	Net.hosted.connect(_on_hosted)
	Net.joined_host.connect(_on_joined_host)
	Net.failed.connect(_on_failed)
	Net.host_lost.connect(_on_host_lost)


func host(offline_mode: bool) -> void:
	is_host = true
	offline = offline_mode
	my_id = "host"
	roster = {"host": _new_entry(my_name, false)}
	order = ["host"]
	if offline:
		state = "lobby"
		session_hosted.emit.call_deferred("")
	else:
		state = "connecting"
		Net.host_game()


func join(code: String) -> void:
	is_host = false
	state = "connecting"
	Net.join_game(code)


func leave() -> void:
	Net.close()
	playing = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


# =====================================================================
# Hilfsfunktionen
# =====================================================================

func _new_entry(n: String, bot: bool) -> Dictionary:
	return {"n": n, "t": 0, "c": 0, "k": 0, "d": 0, "b": bot, "hp": 100.0, "mh": 100.0, "al": false, "kd": "std"}


func _v2a(v: Vector3) -> Array:
	return [snappedf(v.x, 0.01), snappedf(v.y, 0.01), snappedf(v.z, 0.01)]


func _a2v(a) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


func _bcast(d: Dictionary) -> void:
	if is_host:
		if Net.active:
			Net.broadcast(d)
		_client_msg(d)


## Wie _bcast, aber über den schnellen Kanal (Positionen, Schüsse).
func _bcast_fast(d: Dictionary) -> void:
	if is_host:
		if Net.active:
			Net.broadcast(d, true)
		_client_msg(d)


func _bcast_roster() -> void:
	_roster_dirty = true


func _flush_roster() -> void:
	if _roster_dirty and is_host:
		_roster_dirty = false
		_bcast({"t": "roster", "r": roster})


func name_of(id: String) -> String:
	if roster.has(id):
		return str(roster[id]["n"])
	return "?"


func color_of(id: String) -> Color:
	if not roster.has(id):
		return Color.WHITE
	var e: Dictionary = roster[id]
	if mode == Defs.MODE_TEAMS:
		return Defs.TEAM_COLORS[int(e["t"]) % 2]
	if mode == Defs.MODE_COOP and bool(e["b"]):
		return Defs.ENEMY_COLOR if str(e["kd"]) != "brute" else Color(0.45, 0.12, 0.3)
	return Defs.COLORS[int(e["c"]) % Defs.COLORS.size()]


func is_alive(id: String) -> bool:
	return roster.has(id) and bool(roster[id]["al"])


func is_enemy(a: String, b: String) -> bool:
	if a == b or not roster.has(a) or not roster.has(b):
		return false
	match mode:
		Defs.MODE_TEAMS:
			return int(roster[a]["t"]) != int(roster[b]["t"])
		Defs.MODE_COOP:
			return bool(roster[a]["b"]) != bool(roster[b]["b"])
	return true


func head_y(id: String) -> float:
	if roster.has(id) and str(roster[id]["kd"]) == "brute":
		return 1.32 * 1.45
	return 1.32


func actor_pos(id: String) -> Vector3:
	if id == my_id and player:
		return player.global_position
	if bots.has(id):
		return bots[id].global_position
	if is_host and states.has(id):
		return states[id]["p"]
	if puppets.has(id):
		return puppets[id].target_pos
	return Vector3.ZERO


func line_of_sight(a: Vector3, b: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(a, b, 1)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func random_point() -> Vector3:
	var p: Vector3 = world.spawns.pick_random()
	return p + Vector3(randf_range(-4, 4), 0, randf_range(-4, 4))


func _humans() -> Array:
	var r := []
	for id in roster:
		if not bool(roster[id]["b"]):
			r.append(id)
	return r


func _smaller_team() -> int:
	var c := [0, 0]
	for id in roster:
		c[int(roster[id]["t"]) % 2] += 1
	return 0 if c[0] <= c[1] else 1


func _free_color() -> int:
	var used := {}
	for id in roster:
		if not bool(roster[id]["b"]):
			used[int(roster[id]["c"])] = true
	for i in Defs.COLORS.size():
		if not used.has(i):
			return i
	return randi() % Defs.COLORS.size()


func _unique_name(n: String) -> String:
	n = n.strip_edges().left(14)
	if n == "":
		n = "Gast"
	var base := n
	var k := 2
	var taken := true
	while taken:
		taken = false
		for id in roster:
			if str(roster[id]["n"]) == n:
				taken = true
				n = "%s %d" % [base, k]
				k += 1
				break
	return n


# =====================================================================
# Netzwerk-Ereignisse
# =====================================================================

func _on_hosted(code: String) -> void:
	state = "lobby"
	session_hosted.emit(code)
	lobby_changed.emit()


func _on_joined_host() -> void:
	Net.send("host", {"t": "hello", "n": my_name})


func _on_failed(reason: String) -> void:
	session_failed.emit(reason)


func _on_host_lost() -> void:
	session_failed.emit("Der Host hat das Spiel verlassen.")


func _on_peer_left(pid: String) -> void:
	if not is_host or not id_of.has(pid):
		return
	var id: String = id_of[pid]
	var nm := name_of(id)
	id_of.erase(pid)
	pid_of.erase(id)
	_last_seen.erase(id)
	roster.erase(id)
	order.erase(id)
	states.erase(id)
	respawn_q.erase(id)
	_bcast({"t": "note", "x": nm + " hat das Spiel verlassen"})
	_bcast_roster()
	lobby_changed.emit()


func _on_net_msg(pid: String, d: Dictionary) -> void:
	var now := Time.get_ticks_msec()
	if is_host:
		if str(d.get("t", "")) == "hello":
			_host_hello(pid, d)
			return
		if not id_of.has(pid):
			return
		_last_seen[id_of[pid]] = now
		_host_msg(id_of[pid], d)
	else:
		_last_host_ms = now
		if str(d.get("t", "")) == "pong":
			ping_ms = clampi(now - int(d.get("c", now)), 0, 9999)
			return
		_client_msg(d)


## Verbindungs-Prüfung: Clients pingen den Host jede Sekunde. Wer 10 Sekunden lang
## nichts mehr hört (Tab geschlossen, WLAN weg), gilt als getrennt.
func _check_connection() -> void:
	if offline or not Net.active:
		return
	var now := Time.get_ticks_msec()
	if is_host:
		for id in _last_seen.keys():
			if now - int(_last_seen[id]) > 10000 and pid_of.has(id):
				var pid: String = pid_of[id]
				_last_seen.erase(id)
				Net.kick(pid)
				_on_peer_left(pid)
	elif state != "connecting":
		if now - _ping_sent > 1000:
			_ping_sent = now
			Net.send("host", {"t": "ping", "c": now}, true)
		if _last_host_ms > 0 and now - _last_host_ms > 10000:
			_last_host_ms = 0
			session_failed.emit("Die Verbindung zum Host ist abgebrochen.")


# =====================================================================
# Host: Nachrichten von Clients
# =====================================================================

func _host_hello(pid: String, d: Dictionary) -> void:
	if id_of.has(pid):
		return
	if _humans().size() >= Defs.MAX_PLAYERS:
		Net.send(pid, {"t": "full"})
		get_tree().create_timer(0.6).timeout.connect(Net.kick.bind(pid))
		return
	var id := "p%d" % next_num
	next_num += 1
	id_of[pid] = id
	pid_of[id] = pid
	_last_seen[id] = Time.get_ticks_msec()
	order.append(id)
	var e := _new_entry(_unique_name(str(d.get("n", "Gast"))), false)
	e["c"] = _free_color()
	if state == "play" or state == "end":
		if mode == Defs.MODE_TEAMS:
			e["t"] = _smaller_team()
	roster[id] = e
	Net.send(pid, {"t": "welcome", "id": id, "m": mode, "bots": bot_count})
	_roster_dirty = false
	_bcast({"t": "roster", "r": roster})
	_bcast({"t": "note", "x": str(e["n"]) + " ist beigetreten"})
	if state == "play":
		Net.send(pid, _start_msg())
		respawn_q[id] = 1.0
	lobby_changed.emit()


func _host_msg(id: String, d: Dictionary) -> void:
	match str(d.get("t", "")):
		"s":
			# Ältere Pakete (kamen über den schnellen Kanal zu spät an) ignorieren
			var sq := int(d.get("q", 0))
			if states.has(id) and sq <= int(states[id].get("q", 0)):
				return
			states[id] = {"p": _a2v(d["p"]), "y": float(d["y"]), "x": float(d["x"]), "w": int(d["w"]), "q": sq}
		"ping":
			Net.send(pid_of.get(id, ""), {"t": "pong", "c": d.get("c", 0)}, true)
		"hit":
			_host_hit(id, str(d["v"]), float(d["d"]), int(d["w"]), bool(d["hs"]))
		"fx":
			d["id"] = id
			_bcast_fast(d)
		"pick":
			_host_pick(id, int(d["i"]))
		"fell":
			if is_alive(id):
				_host_kill(id, id, -1, false)


func _host_hit(shooter: String, victim: String, dmg: float, w: int, hs: bool) -> void:
	if state != "play" or not is_alive(victim) or not roster.has(shooter):
		return
	if not is_enemy(shooter, victim):
		return
	var v: Dictionary = roster[victim]
	v["hp"] = float(v["hp"]) - clampf(dmg, 0.0, 250.0)
	if float(v["hp"]) <= 0.0:
		_host_kill(shooter, victim, w, hs)


func _host_kill(k: String, v: String, w: int, hs: bool) -> void:
	if not is_alive(v):
		return
	var ve: Dictionary = roster[v]
	ve["al"] = false
	ve["hp"] = 0.0
	ve["d"] = int(ve["d"]) + 1
	if k != v and roster.has(k) and is_enemy(k, v):
		var ke: Dictionary = roster[k]
		ke["k"] = int(ke["k"]) + 1
		if mode == Defs.MODE_TEAMS:
			team_score[int(ke["t"]) % 2] += 1
	_bcast({"t": "kill", "k": k, "v": v, "w": w, "hs": hs})
	if mode == Defs.MODE_COOP:
		if bool(ve["b"]):
			enemies_alive -= 1
			get_tree().create_timer(1.0).timeout.connect(_remove_bot.bind(v))
		else:
			respawn_q[v] = 12.0
	else:
		respawn_q[v] = 3.0
	_bcast_roster()
	_check_win()


func _host_pick(id: String, i: int) -> void:
	if i < 0 or i >= packs_on.size() or not packs_on[i] or not is_alive(id):
		return
	var e: Dictionary = roster[id]
	if float(e["hp"]) >= float(e["mh"]):
		return
	e["hp"] = minf(float(e["mh"]), float(e["hp"]) + 50.0)
	packs_on[i] = false
	pack_timers[i] = 20.0
	_bcast({"t": "pk", "i": i, "on": false, "by": id})


func _host_spawn(id: String) -> void:
	respawn_q.erase(id)
	if not roster.has(id) or state != "play":
		return
	var e: Dictionary = roster[id]
	e["hp"] = float(e["mh"])
	e["al"] = true
	var p := _pick_spawn(id)
	_bcast({"t": "spawn", "id": id, "p": _v2a(p), "y": snappedf(atan2(p.x, p.z), 0.01)})


func _pick_spawn(id: String) -> Vector3:
	var e: Dictionary = roster[id]
	var cands: Array = world.spawns
	if mode == Defs.MODE_TEAMS:
		cands = world.team_spawns[int(e["t"]) % 2]
	var best: Vector3 = cands[0]
	var best_s := -1.0
	for c in cands:
		var md := 80.0
		for oid in roster:
			if oid != id and is_alive(oid) and is_enemy(id, oid):
				md = minf(md, actor_pos(oid).distance_to(c))
		var s := md + randf() * 8.0
		if s > best_s:
			best_s = s
			best = c
	return best + Vector3(randf_range(-1.0, 1.0), 0.15, randf_range(-1.0, 1.0))


func _add_bot(kind: String) -> String:
	_bot_seq += 1
	var id := "b%d" % _bot_seq
	var nm: String = "Bot " + str(Defs.BOT_NAMES[(_bot_seq - 1) % Defs.BOT_NAMES.size()])
	if kind == "grunt":
		nm = "Roboter"
	elif kind == "brute":
		nm = "KOLOSS"
	var e := _new_entry(nm, true)
	e["kd"] = kind
	e["c"] = (_bot_seq + 2) % Defs.COLORS.size()
	var mh := 100.0
	if kind == "grunt":
		mh = 55.0
	elif kind == "brute":
		mh = 420.0
	e["mh"] = mh
	e["hp"] = mh
	if mode == Defs.MODE_TEAMS:
		e["t"] = _smaller_team()
	elif mode == Defs.MODE_COOP:
		e["t"] = 1
	roster[id] = e
	respawn_q[id] = 0.05
	_bcast_roster()
	return id


func _remove_bot(id: String) -> void:
	if roster.has(id) and bool(roster[id]["b"]):
		roster.erase(id)
		respawn_q.erase(id)
		_bcast_roster()


func bot_pick_target(bot) -> String:
	var best := ""
	var bd := 1e9
	var bp: Vector3 = bot.global_position
	for id in roster:
		if not is_alive(id) or not is_enemy(bot.actor_id, id):
			continue
		var d := bp.distance_to(actor_pos(id))
		if d < bd:
			bd = d
			best = id
	return best


func bot_shoot(bot, tid: String, aim: Vector3, eye: Vector3) -> void:
	var dist := eye.distance_to(aim)
	var chance: float = bot.accuracy * clampf(1.25 - dist / 45.0, 0.2, 1.0)
	var hit := randf() < chance
	var dir := (aim - eye).normalized()
	var muzzle: Vector3 = eye + dir * 0.6 + bot.global_transform.basis.x * 0.28 - Vector3(0, 0.3, 0)
	var ends := []
	var n := 5 if bot.weapon == 1 else 1
	for i in n:
		var end := aim
		if not hit or i > 0:
			var miss := aim + Vector3(randf_range(-1.6, 1.6), randf_range(-0.6, 1.4), randf_range(-1.6, 1.6))
			var far := eye + (miss - eye).normalized() * 70.0
			var q := PhysicsRayQueryParameters3D.create(eye, far, 1)
			var r := get_world_3d().direct_space_state.intersect_ray(q)
			end = r["position"] if not r.is_empty() else far
		ends.append(_v2a(end))
	_bcast_fast({"t": "fx", "id": bot.actor_id, "a": _v2a(muzzle), "b": ends, "w": bot.weapon})
	if hit:
		_host_hit(bot.actor_id, tid, bot.dmg, bot.weapon, false)


func bot_fell(id: String) -> void:
	if is_alive(id):
		_host_kill(id, id, -1, false)


# =====================================================================
# Host: Lobby und Rundenablauf
# =====================================================================

func host_set_mode(m: int) -> void:
	if is_host and state == "lobby":
		mode = m
		_bcast({"t": "lset", "m": mode, "bots": bot_count})


func host_set_bots(n: int) -> void:
	if is_host and state == "lobby":
		bot_count = n
		_bcast({"t": "lset", "m": mode, "bots": bot_count})


func start_match() -> void:
	if not is_host or state != "lobby":
		return
	for id in roster.keys():
		if bool(roster[id]["b"]):
			roster.erase(id)
	var hs := _humans()
	for i in hs.size():
		var e: Dictionary = roster[hs[i]]
		e["k"] = 0
		e["d"] = 0
		e["al"] = false
		e["hp"] = 100.0
		e["t"] = i % 2 if mode == Defs.MODE_TEAMS else 0
	_bot_seq = 0
	respawn_q = {}
	if mode != Defs.MODE_COOP:
		for i in bot_count:
			_add_bot("std")
	for id in roster:
		respawn_q[id] = 0.3 + randf() * 0.6
	team_score = [0, 0]
	time_left = Defs.TIME_LIMIT
	wave = 0
	wave_left = 0
	enemies_alive = 0
	wave_break = 5.0
	for i in packs_on.size():
		packs_on[i] = true
		pack_timers[i] = 0.0
	_roster_dirty = false
	_bcast(_start_msg())


func _start_msg() -> Dictionary:
	return {"t": "start", "m": mode, "r": roster, "pk": packs_on, "tm": time_left, "ts": team_score}


func _check_win() -> void:
	if state != "play":
		return
	match mode:
		Defs.MODE_FFA:
			for id in roster:
				if int(roster[id]["k"]) >= Defs.KILL_LIMIT:
					_end_match(name_of(id) + " gewinnt!")
					return
		Defs.MODE_TEAMS:
			for t in 2:
				if int(team_score[t]) >= Defs.TEAM_LIMIT:
					_end_match("Team " + Defs.TEAM_NAMES[t] + " gewinnt!")
					return
		Defs.MODE_COOP:
			var any_alive := false
			for id in _humans():
				if is_alive(id):
					any_alive = true
			if not any_alive:
				_end_match("Niederlage in Welle %d" % wave)


func _time_up() -> void:
	if mode == Defs.MODE_TEAMS:
		if team_score[0] == team_score[1]:
			_end_match("Unentschieden!")
		else:
			_end_match("Team " + Defs.TEAM_NAMES[0 if team_score[0] > team_score[1] else 1] + " gewinnt!")
		return
	var best := ""
	var bk := -1
	for id in roster:
		if int(roster[id]["k"]) > bk:
			bk = int(roster[id]["k"])
			best = id
	_end_match("Zeit um! " + name_of(best) + " gewinnt!")


func _end_match(title: String) -> void:
	if state != "play":
		return
	_flush_roster()
	end_t = 10.0
	_bcast({"t": "end", "x": title})


func _back_to_lobby_host() -> void:
	for id in roster.keys():
		if bool(roster[id]["b"]):
			roster.erase(id)
		else:
			roster[id]["al"] = false
	respawn_q = {}
	_bcast({"t": "lobby"})
	_roster_dirty = false
	_bcast({"t": "roster", "r": roster})


func _start_wave(n: int) -> void:
	wave = n
	wave_left = 3 + n * 2 + (_humans().size() - 1) * 2
	_spawn_t = 0.0
	_bcast({"t": "wave", "n": n})


func _host_process(delta: float) -> void:
	if state == "end":
		end_t -= delta
		if end_t <= 0.0:
			_back_to_lobby_host()
		return
	if state != "play":
		return
	for id in respawn_q.keys():
		respawn_q[id] = float(respawn_q[id]) - delta
		if float(respawn_q[id]) <= 0.0:
			_host_spawn(id)
	for i in pack_timers.size():
		if not packs_on[i]:
			pack_timers[i] -= delta
			if pack_timers[i] <= 0.0:
				packs_on[i] = true
				_bcast({"t": "pk", "i": i, "on": true})
	if mode == Defs.MODE_COOP:
		if wave_break > 0.0:
			wave_break -= delta
			if wave_break <= 0.0:
				_start_wave(wave + 1)
		else:
			_spawn_t -= delta
			if wave_left > 0 and _spawn_t <= 0.0 and enemies_alive < 12:
				_spawn_t = 0.7
				wave_left -= 1
				var kind := "grunt"
				if wave >= 3 and (wave_left == 0 and wave % 3 == 0 or randf() < 0.04 * wave):
					kind = "brute"
				_add_bot(kind)
				enemies_alive += 1
			if wave_left == 0 and enemies_alive <= 0 and wave > 0:
				if wave >= Defs.COOP_WAVES:
					_end_match("Gewonnen! Alle %d Wellen geschafft!" % Defs.COOP_WAVES)
				else:
					wave_break = 7.0
					for id in _humans():
						if not is_alive(id):
							respawn_q[id] = 0.5
					_bcast({"t": "wave", "n": wave + 1, "in": 7})
	else:
		time_left -= delta
		if time_left <= 0.0:
			_time_up()
			return
	_snap_t -= delta
	if _snap_t <= 0.0:
		_snap_t = 0.05
		_flush_roster()
		_send_snap()


func _send_snap() -> void:
	var ps := {}
	for id in roster:
		var e: Dictionary = roster[id]
		var pos := Vector3.ZERO
		var y := 0.0
		var x := 0.0
		var w := 0
		if id == my_id and player:
			pos = player.global_position
			y = player.yaw
			x = player.pitch
			w = player.weapon
		elif bots.has(id):
			var b = bots[id]
			pos = b.global_position
			y = b.rotation.y
			x = b.pitch
			w = b.weapon
		elif states.has(id):
			var s: Dictionary = states[id]
			pos = s["p"]
			y = s["y"]
			x = s["x"]
			w = s["w"]
		ps[id] = [snappedf(pos.x, 0.01), snappedf(pos.y, 0.01), snappedf(pos.z, 0.01), snappedf(y, 0.01),
			snappedf(x, 0.01), roundi(float(e["hp"])), 1 if bool(e["al"]) else 0, w]
	var en := enemies_alive + wave_left
	_snap_out += 1
	_bcast_fast({"t": "snap", "q": _snap_out, "ps": ps, "tm": roundi(time_left), "ts": team_score, "wv": wave, "en": en})


# =====================================================================
# Alle: Nachrichten vom Host (der Host schickt sie sich auch selbst)
# =====================================================================

func _client_msg(d: Dictionary) -> void:
	match str(d.get("t", "")):
		"welcome":
			my_id = str(d["id"])
			mode = int(d["m"])
			bot_count = int(d["bots"])
			state = "lobby"
			session_hosted.emit(Net.code)
			lobby_changed.emit()
		"full":
			session_failed.emit("Der Raum ist voll (höchstens %d Spieler)." % Defs.MAX_PLAYERS)
		"roster":
			if not is_host:
				roster = d["r"]
			_sync_actors()
			lobby_changed.emit()
		"lset":
			mode = int(d["m"])
			bot_count = int(d["bots"])
			lobby_changed.emit()
		"start":
			mode = int(d["m"])
			if not is_host:
				roster = d["r"]
				packs_on = d["pk"]
				time_left = float(d["tm"])
				team_score = d["ts"]
			_begin_match()
		"spawn":
			_on_spawn(d)
		"snap":
			var sq := int(d.get("q", 0))
			if sq <= _snap_in:
				return
			_snap_in = sq
			_apply_snap(d)
		"kill":
			_on_kill(d)
		"fx":
			if str(d.get("id", "")) != my_id:
				var from := _a2v(d["a"])
				var ends := []
				for e in d["b"]:
					ends.append(_a2v(e))
				var w := clampi(int(d["w"]), 0, Defs.WEAPONS.size() - 1)
				_draw_tracers(from, ends, w)
				Sfx.play_at(str(Defs.WEAPONS[w]["snd"]), from)
		"pk":
			var i := int(d["i"])
			if i >= 0 and i < packs_on.size():
				packs_on[i] = bool(d["on"])
				world.set_pack(i, bool(d["on"]))
			if str(d.get("by", "")) == my_id:
				Sfx.play("pickup")
		"wave":
			Sfx.play("wave")
			if d.has("in"):
				hud.show_center("Welle %d geschafft!" % (int(d["n"]) - 1), "Nächste Welle in %d Sekunden" % int(d["in"]), 4.0)
			else:
				hud.show_center("Welle %d" % int(d["n"]), "Die Roboter kommen!", 2.5)
		"note":
			if hud:
				hud.add_feed(str(d["x"]), Color(0.8, 0.85, 1.0))
		"end":
			state = "end"
			playing = false
			if player:
				player.die()
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			hud.visible = false
			match_ended.emit(str(d["x"]), board_rows())
		"lobby":
			_to_lobby()


func _begin_match() -> void:
	state = "play"
	playing = true
	_clear_actors()
	player = PlayerScript.new()
	player.setup(self, my_id)
	player.sens = sens
	player.fov = fov
	player.position = Vector3(0, 0.2, 0)
	add_child(player)
	player.alive = false
	_last_hp = 100.0
	_fell_sent = false
	for i in packs_on.size():
		world.set_pack(i, bool(packs_on[i]))
	_sync_actors()
	hud.visible = true
	if mode == Defs.MODE_COOP:
		hud.show_center("Koop gegen Roboter", "Haltet %d Wellen durch!" % Defs.COOP_WAVES, 4.0)
	elif mode == Defs.MODE_TEAMS and roster.has(my_id):
		var t := int(roster[my_id]["t"]) % 2
		hud.show_center("Du bist Team " + Defs.TEAM_NAMES[t], "Erstes Team mit %d Punkten gewinnt" % Defs.TEAM_LIMIT, 3.5)
	else:
		hud.show_center("Jeder gegen jeden", "Wer zuerst %d Kills hat, gewinnt" % Defs.KILL_LIMIT, 3.5)
	match_started.emit()


func _to_lobby() -> void:
	state = "lobby"
	playing = false
	_clear_actors()
	hud.visible = false
	hud.show_board(false, "", [])
	for i in packs_on.size():
		world.set_pack(i, true)
	back_to_lobby.emit()
	lobby_changed.emit()


func _clear_actors() -> void:
	for id in puppets:
		puppets[id].queue_free()
	puppets.clear()
	for id in bots:
		bots[id].queue_free()
	bots.clear()
	if player:
		player.queue_free()
		player = null


func _sync_actors() -> void:
	if state != "play" and state != "end":
		return
	for id in roster:
		if id == my_id:
			continue
		var e: Dictionary = roster[id]
		var col := color_of(id)
		if is_host and bool(e["b"]):
			if not bots.has(id):
				var b = BotScript.new()
				b.setup(self, id, str(e["n"]), col, str(e["kd"]))
				b.position = Vector3(0, -60, 0)
				add_child(b)
				b.set_alive(bool(e["al"]))
				bots[id] = b
		elif not puppets.has(id):
			var p = PuppetScript.new()
			p.setup(id, str(e["n"]), col, str(e["kd"]))
			add_child(p)
			puppets[id] = p
		else:
			puppets[id].av.set_label(str(e["n"]), col)
	for id in puppets.keys():
		if not roster.has(id):
			puppets[id].queue_free()
			puppets.erase(id)
	for id in bots.keys():
		if not roster.has(id):
			bots[id].queue_free()
			bots.erase(id)


func _on_spawn(d: Dictionary) -> void:
	var id := str(d["id"])
	var p := _a2v(d["p"])
	var y := float(d["y"])
	if roster.has(id) and not is_host:
		roster[id]["al"] = true
		roster[id]["hp"] = roster[id]["mh"]
	if id == my_id:
		if player:
			player.respawn(p, y)
		_last_hp = 100.0
		_fell_sent = false
	elif bots.has(id):
		var b = bots[id]
		b.global_position = p
		b.velocity = Vector3.ZERO
		b.rotation.y = y
		b.reset_physics_interpolation()
		b.set_alive(true)
	elif puppets.has(id):
		puppets[id].apply_state(p, y, 0.0, true)


func _apply_snap(d: Dictionary) -> void:
	var ps: Dictionary = d["ps"]
	for id in ps:
		var a: Array = ps[id]
		if not is_host and roster.has(id):
			roster[id]["hp"] = float(a[5])
			if id != my_id:
				roster[id]["al"] = int(a[6]) == 1
		if id == my_id:
			continue
		if puppets.has(id):
			puppets[id].apply_state(Vector3(float(a[0]), float(a[1]), float(a[2])), float(a[3]), float(a[4]), int(a[6]) == 1)
	if not is_host:
		time_left = float(d["tm"])
		team_score = d["ts"]
		wave = int(d["wv"])
	enemies_shown = int(d["en"])


func _on_kill(d: Dictionary) -> void:
	var k := str(d["k"])
	var v := str(d["v"])
	var w := int(d["w"])
	var hs := bool(d["hs"])
	if roster.has(v) and not is_host:
		roster[v]["al"] = false
	if puppets.has(v):
		puppets[v].set_alive(false)
	if bots.has(v):
		bots[v].set_alive(false)
	var txt := ""
	if w < 0 or k == v:
		txt = name_of(v) + " ist aus der Arena gefallen"
	else:
		txt = "%s  [%s%s]  %s" % [name_of(k), Defs.WEAPONS[clampi(w, 0, 2)]["name"], " · Kopf" if hs else "", name_of(v)]
	if not (mode == Defs.MODE_COOP and roster.has(v) and bool(roster[v]["b"]) and k != my_id):
		hud.add_feed(txt, color_of(k) if k != v else Color(0.8, 0.8, 0.8))
	if v == my_id:
		if player:
			player.die()
		Sfx.play("hurt")
		if k != v and w >= 0:
			hud.show_center("Besiegt", "von " + name_of(k), 3.0)
		else:
			hud.show_center("Abgestürzt", "", 3.0)
	elif k == my_id:
		Sfx.play("kill")
		hud.hit_marker(hs, true)


# =====================================================================
# Aufrufe vom eigenen Spieler
# =====================================================================

func local_shot(from: Vector3, ends: Array, w: int) -> void:
	_draw_tracers(from, ends, w)
	var b := []
	for e in ends:
		b.append(_v2a(e))
	var msg := {"t": "fx", "id": my_id, "a": _v2a(from), "b": b, "w": w}
	if is_host:
		if Net.active:
			Net.broadcast(msg, true)
	else:
		Net.send("host", msg, true)


func local_hit(vid: String, dmg: float, w: int, hs: bool) -> void:
	if not roster.has(vid) or not is_enemy(my_id, vid) or not is_alive(vid):
		return
	hud.hit_marker(hs, false)
	Sfx.play("head" if hs else "hit")
	if puppets.has(vid):
		puppets[vid].av.flash()
	elif bots.has(vid):
		bots[vid].av.flash()
	if is_host:
		_host_hit(my_id, vid, dmg, w, hs)
	else:
		Net.send("host", {"t": "hit", "v": vid, "d": snappedf(dmg, 0.1), "w": w, "hs": hs})


func local_fell() -> void:
	if _fell_sent or not player or not player.alive:
		return
	_fell_sent = true
	if is_host:
		_host_kill(my_id, my_id, -1, false)
	else:
		Net.send("host", {"t": "fell"})


func check_pickups(pos: Vector3) -> void:
	if _pick_cd > 0.0 or not roster.has(my_id):
		return
	if float(roster[my_id]["hp"]) >= float(roster[my_id]["mh"]):
		return
	for i in packs_on.size():
		if bool(packs_on[i]) and pos.distance_to(world.pack_points[i]) < 1.7:
			_pick_cd = 0.8
			if is_host:
				_host_pick(my_id, i)
			else:
				Net.send("host", {"t": "pick", "i": i})
			return


## Effekte kommen aus einem festen Vorrat und werden wiederverwendet (keine neuen Objekte pro Schuss).
func _fx_node(pool: Array, mesh: Mesh) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	mi.visible = false
	mi.set_meta("t", 0.0)
	add_child(mi)
	pool.append(mi)
	return mi


func _make_fx_pools() -> void:
	for w in Defs.WEAPONS:
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = w["color"]
		_tracer_mats.append(m)
	var unit := BoxMesh.new()
	unit.size = Vector3.ONE
	for i in 48:
		_fx_node(_tracer_pool, unit)
	var sm := SphereMesh.new()
	sm.radius = 0.06
	sm.height = 0.12
	sm.radial_segments = 6
	sm.rings = 3
	var smat := StandardMaterial3D.new()
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.albedo_color = Color(1.0, 0.9, 0.5)
	sm.material = smat
	for i in 16:
		_fx_node(_spark_pool, sm)


func _update_fx(delta: float) -> void:
	for pool in [_tracer_pool, _spark_pool]:
		for mi in pool:
			if mi.visible:
				var t: float = mi.get_meta("t") - delta
				mi.set_meta("t", t)
				if t <= 0.0:
					mi.visible = false


func spark(pos: Vector3, normal: Vector3) -> void:
	if _spark_pool.is_empty():
		return
	var mi: MeshInstance3D = _spark_pool[_spark_i]
	_spark_i = (_spark_i + 1) % _spark_pool.size()
	mi.global_position = pos + normal * 0.03
	mi.set_meta("t", 0.1)
	mi.visible = true


func _draw_tracers(from: Vector3, ends: Array, w: int) -> void:
	if _tracer_pool.is_empty():
		return
	var thick := 0.06 if w == 2 else 0.025
	var life := 0.3 if w == 2 else 0.06
	for e in ends:
		var to: Vector3 = e
		var dir := to - from
		var length := dir.length()
		if length < 0.2:
			continue
		var mi: MeshInstance3D = _tracer_pool[_tracer_i]
		_tracer_i = (_tracer_i + 1) % _tracer_pool.size()
		mi.material_override = _tracer_mats[w]
		var up := Vector3.UP if absf(dir.y / length) < 0.98 else Vector3.RIGHT
		var b := Basis.looking_at(dir, up) * Basis.from_scale(Vector3(thick, thick, length))
		mi.global_transform = Transform3D(b, from + dir * 0.5)
		mi.set_meta("t", life)
		mi.visible = true


func board_rows() -> Array:
	var rows := []
	for id in roster:
		var e: Dictionary = roster[id]
		if mode == Defs.MODE_COOP and bool(e["b"]):
			continue
		var team := "-"
		if mode == Defs.MODE_TEAMS:
			team = Defs.TEAM_NAMES[int(e["t"]) % 2]
		elif bool(e["b"]):
			team = "Bot"
		rows.append([str(e["n"]) + (" (du)" if id == my_id else ""), team, int(e["k"]), int(e["d"]), color_of(id)])
	rows.sort_custom(func(a, b): return a[2] > b[2])
	return rows


## Text für die Raum-Anzeige oben links, z. B. „Raum 54589 · Ping 35 ms“.
func room_info() -> String:
	if offline:
		return "Offline-Spiel"
	var t := "Raum " + (room_code if room_code != "" else "…")
	if is_host:
		t += "  ·  Du bist Host"
	elif ping_ms >= 0:
		t += "  ·  Ping %d ms" % ping_ms
	return t


func board_title() -> String:
	match mode:
		Defs.MODE_TEAMS:
			return "Rot %d : %d Blau" % [int(team_score[0]), int(team_score[1])]
		Defs.MODE_COOP:
			return "Koop – Welle %d / %d" % [wave, Defs.COOP_WAVES]
	return "Jeder gegen jeden – Ziel: %d Kills" % Defs.KILL_LIMIT


# =====================================================================
# Jedes Bild
# =====================================================================

func _process(delta: float) -> void:
	_pick_cd -= delta
	_update_fx(delta)
	_check_connection()
	if is_host:
		_host_process(delta)
	if state != "play" or player == null:
		return
	if not is_host:
		_send_t -= delta
		if _send_t <= 0.0:
			_send_t = 0.05
			_s_out += 1
			Net.send("host", {"t": "s", "q": _s_out, "p": _v2a(player.global_position), "y": snappedf(player.yaw, 0.01),
				"x": snappedf(player.pitch, 0.01), "w": player.weapon}, true)
	_update_hud()


func _update_hud() -> void:
	var hp := 0.0
	if roster.has(my_id):
		hp = float(roster[my_id]["hp"]) if player.alive else 0.0
	if hp < _last_hp - 0.5 and player.alive:
		hud.damage_flash()
		Sfx.play("hurt", 1.3)
	_last_hp = hp
	hud.set_hp(hp)
	hud.room_label.text = room_info()
	hud.set_weapon(player.weapon, player.ammo[player.weapon], player.reload_t > 0.0)
	hud.set_crosshair(player.alive and player.zoom_k < 0.5)
	var my_k := int(roster[my_id]["k"]) if roster.has(my_id) else 0
	match mode:
		Defs.MODE_TEAMS:
			hud.score_label.text = "Rot  %d  :  %d  Blau" % [int(team_score[0]), int(team_score[1])]
		Defs.MODE_COOP:
			hud.score_label.text = "Welle %d / %d   ·   Roboter übrig: %d" % [wave, Defs.COOP_WAVES, enemies_shown]
		_:
			var lead := ""
			var lk := -1
			for id in roster:
				if int(roster[id]["k"]) > lk:
					lk = int(roster[id]["k"])
					lead = name_of(id)
			hud.score_label.text = "Deine Kills: %d   ·   Führung: %s (%d)   ·   Ziel: %d" % [my_k, lead, lk, Defs.KILL_LIMIT]
	if mode == Defs.MODE_COOP:
		hud.timer_label.text = "" if player.alive else "Du bist ausgeschaltet – du kommst nach der Welle oder in ein paar Sekunden zurück"
	else:
		var t := maxi(0, int(time_left))
		hud.timer_label.text = "%d:%02d" % [t / 60, t % 60]
	var tab: bool = Input.is_physical_key_pressed(KEY_TAB) or (touch_mode and touch != null and touch.score_held)
	hud.set_touch(touch_mode)
	_board_t -= get_process_delta_time()
	if tab != hud.board.visible or (tab and _board_t <= 0.0):
		_board_t = 0.3
		hud.show_board(tab, board_title(), board_rows() if tab else [])
