extends Node

signal joined
signal join_failed(reason: String)
signal remote_connected(id: int)
signal remote_disconnected(id: int)

var peer: ENetMultiplayerPeer
var deadline := 0
var pending := 0
var server := false

func _ready() -> void:
	multiplayer.connected_to_server.connect(func() -> void: joined.emit())
	multiplayer.connection_failed.connect(func() -> void: join_failed.emit("TIMEOUT"))
	multiplayer.server_disconnected.connect(func() -> void: join_failed.emit("DISCONNECTED"))
	multiplayer.peer_connected.connect(on_peer)
	multiplayer.peer_disconnected.connect(on_drop)

func host(port: int, loopback: bool = false) -> Error:
	if port < 1024 or port > 65535:
		return ERR_INVALID_PARAMETER
	peer = ENetMultiplayerPeer.new()
	if loopback:
		peer.set_bind_ip("127.0.0.1")
	var err := peer.create_server(port,1)
	if err == OK:
		server = true
		multiplayer.multiplayer_peer = peer
	return err

func join(address: String, port: int) -> Error:
	if not address.is_valid_ip_address() or port < 1024 or port > 65535:
		return ERR_INVALID_PARAMETER
	peer = ENetMultiplayerPeer.new()
	var err := peer.create_client(address,port)
	if err == OK:
		deadline = Time.get_ticks_msec()+8500
		multiplayer.multiplayer_peer = peer
	return err

func on_peer(id: int) -> void:
	if server:
		pending = id
		deadline = Time.get_ticks_msec()+5000
		peer.get_peer(id).set_timeout(8,1500,4500)
		remote_connected.emit(id)

func on_drop(id: int) -> void:
	if server:
		if id == pending:
			pending = 0
			deadline = 0
		remote_disconnected.emit(id)

func _process(_dt: float) -> void:
	if deadline and Time.get_ticks_msec() >= deadline:
		deadline = 0
		if server:
			peer.disconnect_peer(pending,true)
			on_drop(pending)
		else:
			join_failed.emit("TIMEOUT")

func close() -> void:
	deadline = 0
	if peer:
		peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
		peer = null

