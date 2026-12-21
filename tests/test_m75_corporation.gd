extends "res://tests/test_dc.gd"

func run(t: SceneTree) -> bool:
	if not setup() or not mount(1):
		return false
	t.check(link(server, 1, hub, 1) and link(hub, 2, gate, 1), "net connected")
	t.check(send("start_server", {"server": server}).ok, "server started")
	w.shop.prog.tier = 4
	w.shop.cash = 500000

	# Direction 2: Fictional Mining
	t.check(send("assign_mining", {"server": server, "coin": "silcoin"}).ok, "assign SilCoin mining")
	ticks(100)
	var mined: float = float(w.shop.corp.coins.silcoin)
	t.check(mined > 0.0, "fictional SilCoin mined")
	var cash_pre: int = w.shop.cash
	t.check(send("sell_coin", {"coin": "silcoin", "amount": mined}).ok and w.shop.cash > cash_pre and w.shop.corp.earned_mining > 0, "sold virtual coin for game cash")

	# Direction 3: Simulated AI Platform (train -> deploy -> serve tokens & earn -> upgrade)
	t.check(send("start_ai_model", {"arch": "ai_nano_v1", "name": "NanoLM"}).ok, "start AI model")
	t.check(send("assign_ai_server", {"model_id": "ai1", "server": server}).ok, "assign server to AI")
	ticks(30) # training progresses using real GPU score (60)
	t.check(float(w.shop.corp.ai_models.ai1.progress) >= 1.0, "AI model finished training")
	t.check(send("deploy_ai_model", {"model_id": "ai1"}).ok, "deploy AI model")
	ticks(50)
	t.check(float(w.shop.corp.ai_models.ai1.tokens_s) > 0.0 and int(w.shop.corp.earned_ai) > 0, "AI model serves tokens and earns")
	t.check(send("upgrade_ai_model", {"model_id": "ai1"}).ok and float(w.shop.corp.ai_models.ai1.quality) > 0.7, "AI model upgraded")

	# Direction 4: Digital Products (dev -> QA -> release -> compute-dependent revenue!)
	t.check(send("start_product", {"category": "saas_suite", "name": "CloudERP"}).ok, "start digital product")
	t.check(send("assign_product_server", {"product_id": "pr1", "server": server}).ok, "assign server to product")
	ticks(200) # dev + QA completes
	t.check(float(w.shop.corp.products.pr1.progress) >= 1.0 and float(w.shop.corp.products.pr1.qa) >= 0.8, "product dev & QA complete")
	t.check(send("release_product", {"product_id": "pr1"}).ok, "release digital product")
	ticks(50)
	var earned_live: int = int(w.shop.corp.earned_products)
	t.check(earned_live > 0, "live product earns with active compute")
	# Stop server -> product MUST NOT earn infinite revenue without compute!
	t.check(send("stop_server", {"server": server}).ok, "stop server")
	var interest_before: float = float(w.shop.corp.products.pr1.interest)
	ticks(50)
	t.check(int(w.shop.corp.earned_products) == earned_live and float(w.shop.corp.products.pr1.interest) < interest_before, "no free product income without server")

	# Save & reload preserves full M7.5 corp state
	var dto := w.to_dto()
	var loaded := WorldState.from_dto(JSON.parse_string(JSON.stringify(dto)))
	t.check(loaded.ok and loaded.state.shop.corp == w.shop.corp, "M7.5 corp state persists cleanly")
	return true
