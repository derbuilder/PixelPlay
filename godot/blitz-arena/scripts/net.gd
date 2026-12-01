extends Node
## Netzwerk für Blitz Arena.
## Im Browser: PeerJS (WebRTC, Raum-Code wie bei den anderen PixelPlay-Spielen).
## Am PC (Godot-Editor): ENet über localhost, damit man mit mehreren Fenstern testen kann.
## Alle Nachrichten sind Dictionaries, die als JSON-Text verschickt werden.
## Peer-IDs sind Strings; der Host heißt für Clients immer "host".

signal hosted(code: String)
signal joined_host
signal failed(reason: String)
signal peer_joined(pid: String)
signal peer_left(pid: String)
signal message(pid: String, data: Dictionary)
signal host_lost

const PORT := 27450

var active := false
var is_host := false
var code := ""
var web := OS.has_feature("web")
var _gnet = null

const JS_BRIDGE := """
(function(){
  if (window.GNet) return;
  // conns = zuverlässige Verbindungen (Lobby, Treffer, Kills),
  // fast  = schnelle Verbindungen ohne Warten auf verlorene Pakete (Positionen, Schüsse, Ping)
  var q = [], peer = null, conns = {}, fast = {}, tries = 0, timer = null;
  function push(o){ q.push(o); }
  function clearT(){ if (timer) { clearTimeout(timer); timer = null; } }
  function lib(cb){
    if (window.Peer) { cb(true); return; }
    var s = document.createElement('script');
    s.src = 'https://cdn.jsdelivr.net/npm/peerjs@1.5.4/dist/peerjs.min.js';
    s.onload = function(){ cb(!!window.Peer); };
    s.onerror = function(){ cb(false); };
    document.head.appendChild(s);
  }
  function data(key){ return function(d){ push({e:'msg', p:key, d:(typeof d === 'string' ? d : JSON.stringify(d))}); }; }
  function wire(c, key){
    c.on('data', data(key));
    c.on('close', function(){ if (conns[key] === c) { delete conns[key]; push({e:'left', p:key}); } });
    c.on('error', function(){});
  }
  function wireFast(c, key){
    c.on('data', data(key));
    c.on('close', function(){ if (fast[key] === c) delete fast[key]; });
    c.on('error', function(){});
  }
  function out(p){ var c = fast[p]; if (c && c.open) return c; c = conns[p]; return (c && c.open) ? c : null; }
  function fail(r){ GNet.close(); push({e:'fail', r:r}); }

  // Hintergrund-Takt: Browser halten Spiele in versteckten Tabs an. Damit das Spiel
  // (besonders beim Host) für die anderen weiterläuft, übernimmt dann ein Worker den Takt.
  // Jedes Bild wird normal angefordert; bleibt es länger als 50 ms aus (Tab im Hintergrund,
  // Fenster verdeckt), startet der Worker es stattdessen. So läuft es mit ca. 20 Bildern/s weiter.
  (function(){
    var raf = window.requestAnimationFrame.bind(window), pending = [];
    function run(it, ts){ if (it.done) return; it.done = true; try { it.cb(ts); } catch (e) { setTimeout(function(){ throw e; }); } }
    try {
      var w = new Worker(URL.createObjectURL(new Blob(['setInterval(function(){postMessage(0)},16)'], {type:'text/javascript'})));
      w.onmessage = function(){
        if (!pending.length) return;
        var now = performance.now(), keep = [], due = [];
        for (var i = 0; i < pending.length; i++) {
          var it = pending[i];
          if (it.done) continue;
          if (now - it.t > 50) due.push(it); else keep.push(it);
        }
        pending = keep;
        for (var j = 0; j < due.length; j++) run(due[j], now);
      };
      window.requestAnimationFrame = function(cb){
        if (!window.__live) return raf(cb);
        var it = {cb: cb, done: false, t: performance.now()};
        pending.push(it);
        raf(function(ts){ run(it, ts); });
        return 0;
      };
    } catch (x) {}
  })();

  window.GNet = {
    host: function(){
      lib(function(ok){
        if (!ok) { fail('lib'); return; }
        var code = String(10000 + Math.floor(Math.random() * 90000));
        peer = new Peer('ppgd-' + code);
        clearT(); timer = setTimeout(function(){ fail('timeout'); }, 15000);
        peer.on('open', function(){ clearT(); push({e:'hosted', code:code}); });
        peer.on('connection', function(c){
          if (c.label === 'fast') {
            c.on('open', function(){ fast[c.peer] = c; });
            wireFast(c, c.peer);
            return;
          }
          c.on('open', function(){ conns[c.peer] = c; push({e:'join', p:c.peer}); });
          wire(c, c.peer);
        });
        peer.on('disconnected', function(){ try { peer.reconnect(); } catch (x) {} });
        peer.on('error', function(err){
          if (err.type === 'unavailable-id' && tries < 6) { tries++; clearT(); try { peer.destroy(); } catch (x) {} peer = null; GNet.host(); return; }
          if (err.type === 'peer-unavailable' || err.type === 'network' && Object.keys(conns).length) return;
          fail(err.type);
        });
      });
    },
    join: function(code){
      lib(function(ok){
        if (!ok) { fail('lib'); return; }
        peer = new Peer();
        clearT(); timer = setTimeout(function(){ fail('timeout'); }, 15000);
        peer.on('open', function(){
          var c = peer.connect('ppgd-' + code, {reliable:true, serialization:'json'});
          c.on('open', function(){
            clearT(); conns['host'] = c; push({e:'joined'});
            var f = peer.connect('ppgd-' + code, {reliable:false, serialization:'json', label:'fast'});
            f.on('open', function(){ fast['host'] = f; });
            wireFast(f, 'host');
          });
          wire(c, 'host');
        });
        peer.on('disconnected', function(){ try { peer.reconnect(); } catch (x) {} });
        peer.on('error', function(err){ if (conns['host'] && (err.type === 'network' || err.type === 'peer-unavailable')) return; fail(err.type); });
      });
    },
    send: function(p, s){ var c = conns[p]; if (c && c.open) { try { c.send(s); } catch (x) {} } },
    bcast: function(s){ for (var k in conns) { var c = conns[k]; if (c.open) { try { c.send(s); } catch (x) {} } } },
    sendFast: function(p, s){ var c = out(p); if (c) { try { c.send(s); } catch (x) {} } },
    bcastFast: function(s){ for (var k in conns) { var c = out(k); if (c) { try { c.send(s); } catch (x) {} } } },
    kick: function(p){
      var c = conns[p]; if (c) { try { c.close(); } catch (x) {} delete conns[p]; }
      var f = fast[p]; if (f) { try { f.close(); } catch (x) {} delete fast[p]; }
    },
    poll: function(){ if (!q.length) return ''; var r = JSON.stringify(q); q = []; return r; },
    close: function(){
      clearT();
      for (var k in conns) { try { conns[k].close(); } catch (x) {} }
      for (var j in fast) { try { fast[j].close(); } catch (x) {} }
      conns = {}; fast = {};
      if (peer) { try { peer.destroy(); } catch (x) {} }
      peer = null; tries = 0;
    },
    setting: function(k){ try { return localStorage.getItem(k) || ''; } catch (x) { return ''; } }
  };
  // PixelPlay-Seite: Escape, Backspace und P nicht abfangen (Shooter-Modus)
  window.__shoot = true;
  // Mehrspieler: beim Klick außerhalb des Spiels nicht anhalten
  window.__live = true;
})();
"""


func _ready() -> void:
	if web:
		JavaScriptBridge.eval(JS_BRIDGE, true)
		_gnet = JavaScriptBridge.get_interface("GNet")
	multiplayer.peer_connected.connect(_on_enet_peer_connected)
	multiplayer.peer_disconnected.connect(_on_enet_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_enet_connected)
	multiplayer.connection_failed.connect(_on_enet_failed)
	multiplayer.server_disconnected.connect(_on_enet_server_gone)


## Der PixelPlay-Seite sagen, ob gerade in ein Eingabefeld getippt wird.
## Dann fängt sie die 0 nicht als Panic-Taste ab (Panic geht dann mit Strg + 0).
func set_typing(on: bool) -> void:
	if web:
		JavaScriptBridge.eval("window.__nobs = " + ("true" if on else "false") + ";")


## Gespeicherten Wert der PixelPlay-Seite lesen (z. B. den Spielernamen).
func site_setting(key: String) -> String:
	if not web or _gnet == null:
		return ""
	var v = _gnet.setting(key)
	return str(v) if v != null else ""


func host_game() -> void:
	close()
	is_host = true
	active = true
	if web:
		_gnet.host()
		return
	var p := ENetMultiplayerPeer.new()
	var err := p.create_server(PORT, 8)
	if err != OK:
		active = false
		is_host = false
		failed.emit.call_deferred("Port belegt. Läuft schon ein Spiel auf diesem PC?")
		return
	multiplayer.multiplayer_peer = p
	code = "LOKAL"
	hosted.emit.call_deferred(code)


func join_game(c: String) -> void:
	close()
	is_host = false
	active = true
	if web:
		_gnet.join(c)
		return
	var ip := "127.0.0.1"
	if c.count(".") == 3:
		ip = c
	var p := ENetMultiplayerPeer.new()
	var err := p.create_client(ip, PORT)
	if err != OK:
		active = false
		failed.emit.call_deferred("Verbindung nicht möglich.")
		return
	multiplayer.multiplayer_peer = p


## fast = true: schneller Kanal ohne Warten auf verlorene Pakete (für Positionen, Schüsse, Ping).
func send(pid: String, data: Dictionary, fast := false) -> void:
	if not active:
		return
	var s := JSON.stringify(data)
	if web:
		if fast:
			_gnet.sendFast(pid, s)
		else:
			_gnet.send(pid, s)
	else:
		var id := 1 if pid == "host" else int(pid)
		if fast:
			_rxu.rpc_id(id, s)
		else:
			_rx.rpc_id(id, s)


## Nur für den Host: an alle verbundenen Spieler schicken.
func broadcast(data: Dictionary, fast := false) -> void:
	if not active:
		return
	var s := JSON.stringify(data)
	if web:
		if fast:
			_gnet.bcastFast(s)
		else:
			_gnet.bcast(s)
	elif fast:
		_rxu.rpc(s)
	else:
		_rx.rpc(s)


func kick(pid: String) -> void:
	if web:
		_gnet.kick(pid)
	elif multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		(multiplayer.multiplayer_peer as ENetMultiplayerPeer).disconnect_peer(int(pid))


func close() -> void:
	if web and _gnet != null:
		_gnet.close()
	var mp := multiplayer.multiplayer_peer
	if mp != null and not (mp is OfflineMultiplayerPeer):
		mp.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	active = false
	is_host = false
	code = ""


@rpc("any_peer", "call_remote", "reliable")
func _rx(s: String) -> void:
	_deliver(s)


@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _rxu(s: String) -> void:
	_deliver(s)


func _deliver(s: String) -> void:
	var from := multiplayer.get_remote_sender_id()
	var pid := "host" if from == 1 else str(from)
	var d = JSON.parse_string(s)
	if d is Dictionary:
		message.emit(pid, d)


func _process(_delta: float) -> void:
	if not web or _gnet == null:
		return
	var raw = _gnet.poll()
	if raw == null or typeof(raw) != TYPE_STRING or raw == "":
		return
	var arr = JSON.parse_string(raw)
	if not (arr is Array):
		return
	for e in arr:
		if not (e is Dictionary):
			continue
		match str(e.get("e", "")):
			"hosted":
				code = str(e.get("code", ""))
				hosted.emit(code)
			"join":
				peer_joined.emit(str(e.get("p", "")))
			"left":
				var p := str(e.get("p", ""))
				if p == "host":
					host_lost.emit()
				else:
					peer_left.emit(p)
			"joined":
				joined_host.emit()
			"msg":
				var d = JSON.parse_string(str(e.get("d", "")))
				if d is Dictionary:
					message.emit(str(e.get("p", "")), d)
			"fail":
				active = false
				failed.emit(_err_text(str(e.get("r", ""))))


func _err_text(r: String) -> String:
	match r:
		"peer-unavailable":
			return "Kein Raum mit diesem Code gefunden."
		"unavailable-id":
			return "Code schon vergeben. Bitte nochmal versuchen."
		"network", "server-error", "socket-error", "socket-closed":
			return "Der Vermittlungsserver ist nicht erreichbar. Bist du online?"
		"browser-incompatible":
			return "Dein Browser unterstützt keine Direktverbindungen (WebRTC)."
		"timeout":
			return "Keine Verbindung möglich. Falscher Code, oder das Netzwerk blockiert Direktverbindungen."
		"lib":
			return "Die Mehrspieler-Bibliothek konnte nicht geladen werden."
	return "Verbindungsfehler: " + r


# ---- ENet (nur am PC zum Testen) ----
func _on_enet_peer_connected(id: int) -> void:
	if is_host:
		peer_joined.emit(str(id))


func _on_enet_peer_disconnected(id: int) -> void:
	if is_host:
		peer_left.emit(str(id))


func _on_enet_connected() -> void:
	joined_host.emit()


func _on_enet_failed() -> void:
	active = false
	failed.emit("Verbindung zum Host fehlgeschlagen.")


func _on_enet_server_gone() -> void:
	host_lost.emit()
