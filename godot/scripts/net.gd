class_name Net
extends Node
## PeerJS (WebRTC data channels) bridge for the web export. PeerJS is loaded from the CDN in
## the HTML head (same build as the original, 1.5.5) and signalling uses PeerJS Cloud.
## JS pushes events into a queue that this node drains every frame.

signal event(e: Dictionary)

const GLUE := """
(function(){
  if (window.slopNet) return;
  const N = window.slopNet = {peer:null, conns:{}, events:[]};
  const push = e => N.events.push(e);
  N.available = () => !!window.Peer;
  N.drain = () => { const out = JSON.stringify(N.events); N.events = []; return out; };
  const wire = c => {
    N.conns[c.peer] = c;
    c.on('open', () => push({e:'conn_open', id:c.peer}));
    c.on('data', d => push({e:'data', id:c.peer, d}));
    c.on('close', () => { delete N.conns[c.peer]; push({e:'conn_close', id:c.peer}); });
    c.on('error', err => push({e:'conn_error', id:c.peer, err:String(err)}));
  };
  N.host = code => {
    N.destroy();
    N.peer = new Peer('slopshooter-' + code, {debug:0});
    N.peer.on('open', () => push({e:'open'}));
    N.peer.on('connection', c => { push({e:'incoming', id:c.peer}); wire(c); });
    N.peer.on('error', e => push({e:'error', type:String(e.type || e)}));
  };
  N.join = code => {
    N.destroy();
    N.peer = new Peer(undefined, {debug:0});
    N.peer.on('open', () => { push({e:'open'}); wire(N.peer.connect('slopshooter-' + code, {reliable:true, serialization:'json'})); });
    N.peer.on('error', e => push({e:'error', type:String(e.type || e)}));
  };
  N.send = (id, json, lossy) => { const c = N.conns[id]; if (c && c.open) { if (lossy && c.dataChannel && c.dataChannel.bufferedAmount > 16384) return; try { c.send(JSON.parse(json)); } catch (e) {} } };
  N.isOpen = id => { const c = N.conns[id]; return !!(c && c.open); };
  N.close = id => { const c = N.conns[id]; if (c) try { c.close(); } catch (e) {} };
  N.destroy = () => {
    try { for (const id in N.conns) N.conns[id].close(); } catch (e) {}
    N.conns = {};
    try { if (N.peer) N.peer.destroy(); } catch (e) {}
    N.peer = null;
  };
})();
"""

var web := false


func _ready() -> void:
	web = OS.has_feature("web")
	if web:
		JavaScriptBridge.eval(GLUE, true)


func available() -> bool:
	return web and bool(JavaScriptBridge.eval("slopNet.available()", true))


func host(code: String) -> void:
	if web:
		JavaScriptBridge.eval("slopNet.host(%s)" % JSON.stringify(code), true)


func join(code: String) -> void:
	if web:
		JavaScriptBridge.eval("slopNet.join(%s)" % JSON.stringify(code), true)


## lossy: drop the packet while the data channel is backed up (snapshots superseded by the next one).
func send(id: String, packet: Dictionary, lossy: bool = false) -> void:
	if web:
		JavaScriptBridge.eval("slopNet.send(%s,%s,%s)" % [JSON.stringify(id), JSON.stringify(JSON.stringify(packet)), "true" if lossy else "false"], true)


func is_open(id: String) -> bool:
	return web and bool(JavaScriptBridge.eval("slopNet.isOpen(%s)" % JSON.stringify(id), true))


func close(id: String) -> void:
	if web:
		JavaScriptBridge.eval("slopNet.close(%s)" % JSON.stringify(id), true)


func destroy() -> void:
	if web:
		JavaScriptBridge.eval("slopNet.destroy()", true)


func _process(_dt: float) -> void:
	if not web:
		return
	var raw: Variant = JavaScriptBridge.eval("slopNet.drain()", true)
	if raw == null or str(raw) == "[]":
		return
	var list: Variant = JSON.parse_string(str(raw))
	if list is Array:
		for e in list:
			if e is Dictionary:
				event.emit(e)
