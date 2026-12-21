# Seed data — prototype balance
`catalog_seed.json` is a design input, **not an implementation of the game's database** and not a fully balanced catalog. Codex M1 copies into the canonical runtime location after validating and mapping schema. Do not have two editable runtime sources. Later stages add fields and variations with migrations.

## Contract
root keys: schema_version (integer), catalog_version (string), game_constants (dictionary), items (array), recipes (array), pc_contracts (array), workloads (array), research_tiers (array), unique_rp_awards (dictionary), deposits (array).
- item: id unique immutable snake_case, kind, tier 1..5, title_key, name_ru/name_en, buy_cents >=0 integer, sellable boolean, stack_limit 1..99, stats kind-specific object. Basic materials are stackable; unique equipment never stacks. All buy prices locked reference prices and separate from contract rewards. Sell value normally floor(buy_cents*0.5*health) for eligible owned inventory. Do not implement as real-world pricing.
- recipe: id unique, machine_id of kind machine, tier; duration_s>0, power_w<=machine peak; inputs/outputs mapping item id to positive integer amount. Unlock tiers must not depend on unavailable earlier production. Buying complete goods is always allowed if their tier unlocked. For unique items create exact number instances on completion.
- pc_contract: requirements and reference_build list of item IDs (duplicates valid for two separate RAM DIMMs), reward_cents, first_rp awarded once per contract class. Validate all three reference builds against future Domain assembly. No contract if not unlocked. Reference build is recommendation only; other valid parts accepted.
- workload: required resource per nominal category, minimum capacities, rate_cents_unit (can tune during balance). Use TECH_SPEC math; units game metrics.
- research_tier: cumulative RP threshold (not spent), money cost consumed once, milestone ID requirements. `three_unique_pc_orders` is a derived condition, not a second award. T4 SLA = continuous 1800s. Actual mission scheduler & once-award table M7.
- deposits: limited stocks, unlock tier, plot cost, resource_id.

## Known design assumptions
Storage throughput in MB/s, network in Mbps, GHz/MT/s, W/J, cents. The baseline prototype seed contains placeholder names and stats, not real brand names. All prices/rewards and contract rates are tuning hypotheses. Starter office reference build costs 45500c, pays 58500c; starting 150000c -> 163000c. Other two reference builds are intentionally profitable and affordable after preceding orders; no guarantees for all possible user spending.
T2 recipes exist before T3; purchased material/finished parts provide fallback. M1 validates shape/IDs and implements only relevant kinds; do not expose locked or unimplemented equipment. M2 must check 3 reference assemblies. M4 power spec evolves actual port definitions, M5–M7 expand recipe schema and extraction metadata. Seed does not yet include all building pieces, detailed port anchors, PC repair quests, advanced SLA contracts, controller actions or final contract data; implement those per design on relevant stage, not as M0 stubs.

## Validation in this package
Generator checked item/recipe IDs unique, machine/input/output references and tier availability, recipe power caps, positive quantities, reference BOM prices and sequential affordability, first PC milestone RP sum. This is data-only validation, not executable Godot gameplay tests; Codex must implement deeper catalog validation, compatibility/production tests and perform playtest.

Повторная проверка: `python3 design_data/validate_seed.py` из корня папки. При подготовке пакета успешно проверены все три эталонные PC-сборки, 73 ID предметов, 14 рецептов, 4 workload и пороги RP.
