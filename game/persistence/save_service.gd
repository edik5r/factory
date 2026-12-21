extends RefCounted

var root: String
var recovery := {}
const MAX_BYTES := 8388608

func _init(base_dir: String = "user://saves") -> void:
	root = ProjectSettings.globalize_path(base_dir)

func valid_slot(slot: String) -> bool:
	if slot.length()<1 or slot.length()>40 or not slot.is_valid_filename():
		return false
	for c: String in slot.to_lower():
		if not c in "abcdefghijklmnopqrstuvwxyz0123456789_-":
			return false
	var upper := slot.to_upper()
	return not upper in ["CON","PRN","AUX","NUL"] and not (upper.length()==4 and upper.left(3) in ["COM","LPT"] and upper[3].is_valid_int())

func error(code: String) -> Dictionary:
	return {"ok":false,"code":code,"backup_available":false}

func read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return error("NO_SAVE")
	var f := FileAccess.open(path,FileAccess.READ)
	if not f:
		return error("IO")
	if f.get_length()>MAX_BYTES:
		return error("CORRUPT")
	var json := JSON.new()
	if json.parse(f.get_as_text())!=OK or not json.data is Dictionary:
		return error("CORRUPT")
	var decoded := WorldState.from_dto(json.data)
	if decoded.ok and not WorldState.valid_token(decoded.state.world_id):
		return error("CORRUPT")
	if decoded.ok and decoded.state.players.has("p1"):
		return decoded
	return error(decoded.code if not decoded.ok else "CORRUPT")

func load_world(slot: String, allow_backup: bool = false) -> Dictionary:
	if not valid_slot(slot):
		return error("INVALID")
	var dir := root.path_join(slot)
	var path := dir+"/world.json"
	var current := read(path)
	if current.ok or current.code in ["VERSION_MISMATCH","IO"]:
		return current
	var backup := read(dir+"/world.bak.json")
	if backup.ok:
		if allow_backup:
			recovery[slot] = backup.state.world_id
			return backup
		current.backup_available = true
		current.code = "CORRUPT"
	elif current.code=="NO_SAVE" and backup.code!="NO_SAVE":
		return error("CORRUPT")
	return current

func save_world(state: WorldState, slot: String) -> Dictionary:
	if not valid_slot(slot) or not state.players.has("p1") or not WorldState.from_dto(state.to_dto()).ok:
		return error("INVALID")
	var dir := root.path_join(slot)
	if DirAccess.make_dir_recursive_absolute(dir)!=OK:
		return error("IO")
	var path := dir+"/world.json"
	var backup := dir+"/world.bak.json"
	var current := load_world(slot)
	if current.ok and current.state.world_id!=state.world_id:
		return error("EXISTS")
	if not current.ok and current.code!="NO_SAVE":
		if not current.backup_available or recovery.get(slot)!=state.world_id:
			return current
	var tmp := path+".tmp"
	var data := JSON.stringify(state.to_dto(),"",true,true)
	if data.to_utf8_buffer().size()>MAX_BYTES:
		return error("INVALID")
	var f := FileAccess.open(tmp,FileAccess.WRITE)
	if not f:
		return error("IO")
	f.store_string(data)
	f.flush()
	f.close()
	var result := install(current.ok,path,tmp,backup,data)
	if result.ok:
		recovery.erase(slot)
	elif FileAccess.file_exists(tmp):
		DirAccess.remove_absolute(tmp)
	return result

func install(valid: bool, path: String, tmp: String, backup: String, data: String) -> Dictionary:
	if not read(tmp).ok or FileAccess.get_file_as_string(tmp)!=data:
		return error("IO")
	if valid:
		var copy := backup+".tmp"
		if DirAccess.copy_absolute(path,copy)!=OK or not read(copy).ok or DirAccess.rename_absolute(copy,backup)!=OK:
			if FileAccess.file_exists(copy):
				DirAccess.remove_absolute(copy)
			return error("IO")
	elif FileAccess.file_exists(path):
		if DirAccess.copy_absolute(path,path+".corrupt-"+WorldState.token())!=OK:
			return error("IO")
	if DirAccess.rename_absolute(tmp,path)!=OK:
		return error("IO")
	return {"ok":true,"code":"SAVED"}

