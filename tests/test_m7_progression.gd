extends "res://tests/test_m5_production.gd"

func run(t: SceneTree) -> bool:
	# R01-R04: Verify full T1 -> T5 progression, rescue grant, no sell arbitrage, plot expansion, finite extraction, and final contract
	if not setup():
		return false
	# R04: Sell arbitrage impossible (sell_item pays 50% of buy_cents)
	t.check(take_mat("ore_copper", 2), "buy 2 ore_copper at 300c each")
	var cash_before: int = w.shop.cash
	t.check(send("sell_item", {"def_id": "ore_copper", "qty": 2}).ok, "sell 2 ore_copper")
	t.check(w.shop.cash - cash_before == 300 and w.shop.cash - cash_before < 600, "R04 sell price 50% prevents arbitrage")

	# R04: Rescue grant works once when cash < $100, never twice
	w.shop.cash = 5000
	t.check(send("claim_rescue", {}).ok and w.shop.cash == 25000, "R04 rescue grant $200")
	w.shop.cash = 5000
	t.check(not send("claim_rescue", {}).ok, "R04 rescue grant one-time only")

	# T2 -> T3 -> T4 -> T5 gate reachability check (cumulative RP: 5 -> 25 -> 60 -> 150 -> 175)
	w.shop.cash = 10000000
	# T2 already open via unlock_dc; simulate T2 milestones (first_server +5, first_net +5, 5 products +10 => 25 RP)
	w.shop.dc.started = true
	w.shop.dc.routed = true
	w.shop.prod.milestone_5prod = true
	w.shop.biz.rp = 25
	t.check(send("unlock_tier", {"tier": 3}).ok and w.shop.prog.tier == 3 and w.shop.biz.rp == 25, "T3 unlocked, RP retained")

	# Buy workshop_yard expansion plot -> expands buildable bounds beyond x=14
	t.check(send("buy_plot", {"plot": "workshop_yard"}).ok and "workshop_yard" in w.shop.prog.plots, "plot expansion bought")
	var bounds: Rect2i = WorldState.Shop.Research.max_bounds(w.shop)
	t.check(bounds.size.x == 22, "buildable bounds expanded")

	# T4 gate requires 4 servers SLA 1800s (+35 RP -> 60 RP)
	t.check(not send("unlock_tier", {"tier": 4}).ok, "T4 locked before SLA milestone")
	w.shop.prog.milestones["four_servers_sla_1800s"] = true
	w.shop.biz.rp = 60
	t.check(send("unlock_tier", {"tier": 4}).ok and w.shop.prog.tier == 4, "T4 unlocked at 60 RP")

	# T5 gate requires stable automation (+40 RP) + advanced contract (+50 RP) => 150 RP
	t.check(not send("unlock_tier", {"tier": 5}).ok, "T5 locked before automation + advanced contract")
	w.shop.auto.milestone_auto = true
	w.shop.prog.milestones["advanced_contract"] = true
	w.shop.biz.rp = 150
	t.check(send("unlock_tier", {"tier": 5}).ok and w.shop.prog.tier == 5, "T5 unlocked at 150 RP")

	# R02: Finite deposit extraction (reserve=3, full buffer -> 0 emitted, free buffer -> 3 emitted and reserve=0, +25 RP once)
	t.check(send("buy_deposit", {"deposit": "deposit_copper_01"}).ok, "buy copper deposit")
	w.shop.prog.deposits.deposit_copper_01.reserve = 3
	var ext := place_item("extractor_basic", 2, 11)
	var wh := place_item("auto_warehouse", 4, 11)
	t.check(ext != "" and wh != "", "placed extractor and warehouse")
	var p_grid: Vector3 = WorldState.Shop.Cabling.endpoint_pos(w.shop, grid_src)
	var p_ext: Vector3 = WorldState.Shop.Cabling.endpoint_pos(w.shop, ext)
	t.check(send("route_cable", {"kind": "power", "a": grid_src, "ap": 2, "b": ext, "bp": 1, "gauge": 4.0, "points": WorldState.Shop.Cabling.default_points(p_grid, p_ext)}).ok, "power extractor")
	t.check(send("bind_extractor", {"extractor": ext, "deposit": "deposit_copper_01", "dst": wh}).ok, "bind extractor")
	# Fill warehouse to cap -> 0 emitted, reserve unchanged
	w.shop.auto.buffers[wh] = {"ore_copper": 999}
	ticks(30)
	t.check(w.shop.prog.deposits.deposit_copper_01.reserve == 3, "R02 full buffer leaves reserve unchanged")
	# Empty warehouse -> emits exactly 3, reserve reaches 0 (never negative), awards +25 RP once
	w.shop.auto.buffers[wh] = {}
	ticks(80)
	t.check(w.shop.prog.deposits.deposit_copper_01.reserve == 0 and w.shop.auto.buffers[wh].get("ore_copper", 0) == 3, "R02 exact finite depletion")
	t.check(w.shop.prog.milestones.get("first_extraction", false) and w.shop.biz.rp == 175, "first_extraction awards +25 RP once")

	# Final T5 multi-system contract check
	t.check(send("start_final_contract", {}).ok and w.shop.prog.final_contract.active, "start T5 final contract")
	# Save & reload preserves M7 progression, deposits, plots, and final contract
	var dto := w.to_dto()
	var loaded := WorldState.from_dto(JSON.parse_string(JSON.stringify(dto)))
	t.check(loaded.ok and loaded.state.shop.prog.tier == 5 and loaded.state.shop.prog.deposits.deposit_copper_01.reserve == 0, "M7 save/load roundtrip")
	return true
