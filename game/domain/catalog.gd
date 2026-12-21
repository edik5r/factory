extends RefCounted

const PATH := "res://game/data/catalog.json"
const VERSION := "factory-1"
const KINDS := ["cable_infra","case","cooler","cooling","cpu","extractor","fixture","gpu","logistics","machine","material","motherboard","network","power","psu","rack","ram","storage","tool"]
const DC_ITEMS := ["rack_12u","switch_1g","gateway_100","server_case_2u","cpu_server_c16","nic_10g","cable_tray","cable_clip","junction_power","junction_net","pipe_manifold"]
static var _profiles := {}
static var _recipes := {}
static var _deposits := {}
static var _tiers := []
static var _awards := {}

static func profiles() -> Dictionary:
	return _profiles.duplicate(true) if ready() else {}

static func recipes() -> Dictionary:
	return _recipes.duplicate(true) if ready() else {}

static func recipe(id: String) -> Dictionary:
	return _recipes.get(id,{}).duplicate(true) if ready() else {}

static func deposits() -> Dictionary:
	return _deposits.duplicate(true) if ready() else {}

static func tiers() -> Array:
	return _tiers.duplicate(true) if ready() else []

static func rp_awards() -> Dictionary:
	return _awards.duplicate(true) if ready() else {}

static func available_tier(id: String, max_tier: int) -> bool:
	return ready() and _items.has(id) and _items[id].tier<=max_tier

static func all_ids() -> Array:
	return _items.keys() if ready() else []

static func known(id: String) -> bool:
	return ready() and _items.has(id)

static var _orders := {}

static func orders() -> Dictionary:
	return _orders.duplicate(true) if ready() else {}

static var _items := {}
static var _constants := {}

static func whole(value: Variant, low: int, high: int) -> bool:
	return (value is int or value is float) and is_finite(value) and value>=low and value<=high and int(value)==value

static func valid(data: Dictionary) -> bool:
	if not whole(data.get("schema_version"),1,1) or not data.get("catalog_version") is String or data.catalog_version!=VERSION:
		return false
	var constants: Variant = data.get("game_constants")
	if not constants is Dictionary or not whole(constants.get("starting_cash_cents"),1,1000000000) or not whole(constants.get("crate_slots"),48,48) or not whole(constants.get("player_inventory_slots"),24,24):
		return false
	if not whole(constants.get("dc_unlock_cents"),50000,50000):
		return false
	if not whole(constants.get("bench_test_duration_s"),10,10) or not whole(constants.get("repair_fee_cents"),1,100000000):
		return false
	if not data.get("research_tiers") is Array or data.research_tiers.size()!=5:
		return false
	for i in 5:
		var tier: Variant = data.research_tiers[i]
		if not tier is Dictionary or not whole(tier.get("tier"),i+1,i+1) or not whole(tier.get("cash_cost_cents"),0,1000000000) or not whole(tier.get("rp_threshold"),0,1000000):
			return false
	var index := {}
	var pattern := RegEx.create_from_string("^[a-z][a-z0-9_]{0,79}$")
	for group: String in ["items","recipes","pc_contracts","deposits","workloads"]:
		if not data.get(group) is Array or data[group].is_empty():
			return false
		var seen := {}
		for row: Variant in data[group]:
			if not row is Dictionary or not row.get("id") is String or row.id.length()>80 or row.id.strip_edges()!=row.id or not pattern.search(row.id) or seen.has(row.id):
				return false
			if not whole(row.get("tier"),1,5):
				return false
			seen[row.id] = true
			match group:
				"items":
					if not valid_item(row):
						return false
					index[row.id] = row
				"recipes":
					if not valid_recipe(row,index):
						return false
				"pc_contracts":
					if not whole(row.get("reward_cents"),1,100000000) or not whole(row.get("first_rp"),0,2) or not row.get("requirements") is Dictionary:
						return false
					for key: String in ["cpu_score_min","gpu_score_min","ram_gb_min","storage_gb_min"]:
						if not whole(row.requirements.get(key),0,1000000):
							return false
					if not row.get("reference_build") is Array or row.reference_build.is_empty():
						return false
					for id: Variant in row.reference_build:
						if not index.has(id) or index[id].tier>row.tier:
							return false
				"workloads":
					if not row.get("required") is Dictionary or not whole(row.get("rate_cents_unit"),1,100000) or not whole(row.get("max_latency_ms"),1,1000) or not whole(row.get("nominal_units_s"),1,10000) or not whole(row.get("priority"),1,10):
						return false
					for k: String in ["cpu_score","gpu_score","ram_gb","vram_gb","storage_gb","iops","network_mbps"]:
						if not whole(row.required.get(k),1 if k=="network_mbps" else 0,100000000):
							return false
					if not row.required.network_mbps:
						return false
				"deposits":
					if not index.has(row.get("resource_id")) or index[row.resource_id].kind!="material" or not whole(row.get("reserve_units"),1,1000000000):
						return false
	return index.has_all(DC_ITEMS) and index.has_all(["fasteners","rack_frame","case_arc_s","workbench_basic","storage_crate"])

static func valid_item(row: Dictionary) -> bool:
	for field: String in ["name_ru","name_en","kind","title_key"]:
		if not row.get(field) is String or row[field].strip_edges().is_empty():
			return false
	if row.kind not in KINDS or not row.get("stats") is Dictionary or not row.get("sellable") is bool:
		return false
	if not whole(row.get("tier"),1,5) or not whole(row.get("buy_cents"),0,1000000000) or not whole(row.get("stack_limit"),1,99 if row.kind=="material" else 1):
		return false
	for value: Variant in row.stats.values():
		if (value is float or value is int) and (not is_finite(value) or value<0):
			return false
	if row.tier==1 and row.kind in ["fixture","rack","case"] and not row.has("port"):
		return false
	if row.has("port"):
		var size: Variant = row.stats.get("footprint")
		if not size is Array or size.size()!=2 or not whole(size[0],1,16) or not whole(size[1],1,16) or row.port not in ["power","network","liquid","logistics"]:
			return false
	return true

static func valid_recipe(row: Dictionary, index: Dictionary) -> bool:
	var machine: Dictionary = index.get(row.get("machine_id"),{})
	if machine.get("kind")!="machine" or not whole(row.get("tier"),1,5) or machine.tier>row.tier:
		return false
	for field: String in ["duration_s","power_w"]:
		var n: Variant = row.get(field)
		if not (n is float or n is int) or not is_finite(n) or n<=0:
			return false
	if not whole(machine.stats.get("peak_w"),1,1000000000) or row.power_w>machine.stats.peak_w:
		return false
	for field: String in ["inputs","outputs"]:
		if not row.get(field) is Dictionary or row[field].is_empty():
			return false
		for id: Variant in row[field]:
			if not index.has(id) or index[id].tier>row.tier or not whole(row[field][id],1,1000000):
				return false
	return true

static func ready() -> bool:
	if not _items.is_empty():
		return true
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if not data is Dictionary or not valid(data):
		return false
	_constants = data.game_constants
	_tiers = data.research_tiers.duplicate(true)
	_awards = data.get("unique_rp_awards",{}).duplicate(true)
	for row: Dictionary in data.workloads:
		_profiles[row.id] = row
	for row: Dictionary in data.recipes:
		_recipes[row.id] = row
	for row: Dictionary in data.deposits:
		_deposits[row.id] = row
	for row: Dictionary in data.pc_contracts:
		row.reward_cents = int(row.reward_cents)
		row.first_rp = int(row.first_rp)
		_orders[row.id] = row
	for row: Dictionary in data.items:
		for key: String in ["tier","stack_limit","buy_cents"]:
			row[key] = int(row[key])
		_items[row.id] = row
	return true

static func setting(key: String) -> int:
	return int(_constants[key]) if ready() else 0

static func get_def(id: String) -> Dictionary:
	return _items.get(id,{}).duplicate(true) if ready() else {}

static func available(id: String) -> bool:
	return ready() and _items.has(id) and _items[id].tier==1

static func sale_ids() -> Array:
	return _items.keys().filter(available) if ready() else []

static func sale_ids_tier(max_tier: int) -> Array:
	return _items.keys().filter(func(id: String) -> bool: return _items[id].tier <= max_tier) if ready() else []

static func title(id: String, lang: int) -> String:
	return get_def(id).get("name_ru" if lang==0 else "name_en",id)
