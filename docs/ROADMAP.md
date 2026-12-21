# Roadmap — playable milestones M0–M8
Этот файл — порядок реализации и gates. План каждого последующего milestone Codex пишет перед реализацией на основе текущих файлов и API; не выдумывать точные пути будущих систем до M0. Не переходить самовольно на следующий этап. Для каждого этапа новая игровая возможность, тесты, проверка всего предыдущего, обновление PROGRESS и проверенный commit. Все числа/контент читают дизайн и seed, не хардкодятся в UI.

## M0 — Foundation / сетевой 3D прототип
**Scope:** Godot проект, сцена оригинальной тестовой мастерской, first-person движение, два аватара, solo/host/join, авторитетное движение, общий switch/lease через CommandService, snapshot, save/load, тесты. Подробный план: `superpowers/plans/2026-12-21-m0-foundation.md`.
1. Boot, сцена и input, меню; headless runner.
2. DTO, command validation, shared switch and lease; atomic state; replay.
3. ENet transport, handshake, authoritative movement, snapshot и reconnect.
4. Save/load, graceful leave, autosave subset, backup/recovery.
5. Два реальных процесса локально, UI smoke, попытка Windows export.
**Gate:** два процесса видят друг друга и общий цвет/состояние switch, два повторных запроса не удваивают изменения, отказ неверной версии и второго remote, disconnect/reconnect восстанавливает состояние, выключение/загрузка хоста сохраняет switch. Все M0 QA scenarios PASS, ручная проверка/экспорт честно NOT RUN если невозможны. M0 не game loop.

## M1 — Inventory, catalog, economy foundation, build
**Depends M0.**
- M1.1 Catalog loader/validator: перенести seed в game/data, загрузить kind/fields, IDs/refs, tier, числа, schema. Поздние определения могут быть скрыты (не доступны до этапа); отсутствие runtime системы не означает показать пустую кнопку. Include string localization key/fallback.
- M1.2 Wallet/ledger, shop & delivery. Начальный $1 500, контейнер, стеки/unique items, shared storage, player inventory, hotbar. Purchase transaction atomic and host-authoritative. 
- M1.3 1m build grid, occupancy, rotation footprints, snap/preview, place/remove from inventory, distance validation, asset projection. Basic cable port link representation with type validation (no electrical simulation yet). Recompute occupied cells from saved placements, migration.
- M1.4 UI buy, delivery, inventory, build mode; all controls functional. Add minimal content: bench, shelf/storage, PC chassis, first server rack; don't display unavailable future systems. Tooltips errors RU/EN.
**Gate:** start balance; buy 2 material units/1 hardware with correct debit; invalid/negative quantity rejected; full container doesn't debit; simultaneous buys with funds for only one accept at most one; move stack/hardware conserves resources; two players can't place same occupied cell; rotation/out-of-bounds/distance validated; demolish with no space denied; save+load reproduces grid, wallet, inventory, connections. Regression M0.
**Playable:** both players build a shared workshop and buy/store objects.

## M2 — PC Assembly and contracts
**Depends M1.**
- M2.1 Bench lease + unique PC assembly domain. Motherboard socket, form factor, RAM gen, capacity/slots, PSU headroom, GPU/iGPU, storage bay count, cooling; original models placeholders.
- M2.2 Installed parts ownership, install/remove, stage POST/benchmark; calculated scores and explicit reasons. Test duration 10 simulated s, server-side progress. Bench temp/power fixture documented.
- M2.3 Contracts: 3 computable PC classes via expanded catalog/seed; fixed reward and unique milestone RP, accept, cancel, validate deliver (transfer item tree), transaction ledger, order UI.
- M2.4 Repair job with condition stat, one specific failing component diagnosis, replacement test. Guaranteed profitable first office loop, first repair rescue path documented.
**Gate:** C_OFFICE_BASIC costs $455 and pays $585 using all 7 required seed parts; starting $1500 → $1630, no duplicate sale; mismatch socket, RAM gen, missing cooler, PSU under capacity fail without item disappearance. Tested PC with removed part invalidates test. Simultaneous bench lease one owner, disconnect releases; save persists installed parts and contract status. Three distinct PC classes award 2+2+1 RP once. No M3 unlock before its system exists.
**Playable:** real garage business with 3 orders and repair.

## M3 — Racks, networks and recurring contracts (v0.1 demo)
**Depends M2.**
- M3.1 Rack U slots with placement, server chassis and server assembly reuse, assigned topology ports, server start/stop.
- M3.2 Network path, gateway, switch, capacities, priority/fair-share, telemetry, isolated/fault statuses.
- M3.3 Workload scheduler CPU/cloud, storage, GPU/AI; constraints and real recurring settlement; up to 2 concurrent jobs per server initially. M3 test service deliberately supplies power/cooling until M4 with UI notice; no invisible final free supply. 
- M3.4 Demo/tutorial, host two-client playtest, save migration and Windows export. If available, two physical PCs with LAN or private VPN/IP; report not tested if unavailable.
**Gate:** one rack/server/network earns workload income only connected/running; shared edge splits capacities, network cut zeroes income; gateway throughput and latency diagnostics; 2 identical priority 80Mbps jobs on 100Mbps link receive 50 each; no offline earnings on host close. Client sees same stats and can assign workload. Complete one garage-to-server loop.
**Playable:** first vertical slice worth testing with friend.

## M3.5 — Physical 3D Cabling & Communications
**Depends M3.**
- Universal 3D routing system for `power`, `network`, and `liquid` links with player-placed waypoints across floor, walls, and ceiling.
- Visual preview, smoothed bends, cable length limits, port compatibility checks, cable trays, organizers/clips, junction boxes, and manifolds.
- Disconnect/reroute commands, persistence of routes in save schema, and co-op synchronization.

## M4 — Power, cooling and wear (Extended Electrical Engineering & Physical Repair)
**Depends M3.5.**
- M4.1 Electrical model with V, A, Ohm, W, J/kWh, conductor resistance by length & cross-section, voltage drop (dU=IR), line losses (I^2R), cable heating, overload protection (fuses & breakers), relays, contactors, meters, converters, UPS, series/parallel aggregation.
- M4.2 Battery, solar, generator, charging/discharging energy conservation and restart state. W/J billing residual and budget checks.
- M4.3 Thermal zone/device, fan/cooler/A/C, throttling/shutdown, liquid closed-loop (pump, reservoir, radiator, cold plate).
- M4.4 Physical repair: service panels, multimeter/diagnostic inspection, faulty component replacement from real inventory, post-repair verification. Migrate M3 saves with starter grid source + bus + AC + power links.
**Gate:** full devices draw billable power; no links no income; insufficient power allocates priority; incompatible tier or directed cycle rejected; losses/battery conservation and source caps exact; benchmark thermal examples; overheating throttles then shutdown, reset below threshold; cooling consumes power, absent pump invalidates liquid loop. Bill 1kWh at 20c exactly 20c; cash cannot go below 0. No offline sim. QA M0–4.
**Playable:** actual engineering trade-offs between compute, power, heat and cost.

## M5 — Production and recipe economy
**Depends M4.**
- M5.1 Recipe definition/catalog validation, no missing IDs, recipe graph reachability from purchased input; reserve inputs/output atomically; machine state and energy/progress.
- M5.2 At least 5 eligible T2 recipes: copper concentrate, ingot, wire, ferrous plate, PCB; purchase initial machines/input, prove T3 unlock gate not circular. Additional steel, polymer, electronic modules, PSU and RAM lines per seed. Recipe output unique parts use instances, materials stack.
- M5.3 Manual input/output UI, queue, quality, health, energy and shortages; raw vs purchased finished unit economics; cancel/resume; persistence migration.
- M5.4 Add research access checks and one-time RP milestones; actual T2/T3 unlock once relevant systems exist, migrated early awards retained. Do not promise T4+ before M7.
**Gate:** 2 ore→2 concentrate→2 ingot→4 wires, bounded conservation; no power pauses, output full blocks, save mid-recipe resumes without dupes, cancellation returns reservations once, duplicate completion impossible. Player can reach 5 unique products using T2 only. Produced component can be installed into server; supplier goods remain obtainable.
**Playable:** manual factory with useful components.

## M6 — Logistics, automation, observers
**Depends M5.**
- M6.1 Shared inventory port interfaces, conveyor transfer two-phase tick, filters, splitters, repeatable round-robin, backpressure, storage routes.
- M6.2 UI topology and metrics, recipe auto-repeat, queue, controller with limits + hysteresis + safe actions.
- M6.3 Maintenance robot abstraction, repair queue; telemetry/alerts; automation milestone RP 40, retained until T4 unlock if early.
**Gate:** end-to-end ore feed→wire output unattended 10 simulated minutes, exact conservation; full output and blocked branch no deletion/dupe; loop no infinite same-tick transfer; controller triggers once with hysteresis; one robot can't repair same part twice; load resumes queues; co-op concurrent edits validated. Monitor source/destination/SLA and metrics.
**Playable:** first autonomously running production loop.

## M7 — Research, extraction and advanced company
**Depends M6.**
- M7.1 Five tier gate research with cumulative RP and money, unlock accessible machines/plots/recipes, one-time award IDs persisted; all reachable before gate. No soft locks.
- M7.2 Extractor on plot, finite reserve, game W yield, automated delivery, exhausted handling, cost; supplier remains fallback.
- M7.3 Extend silicon/lithium/gold/advanced part recipes and quality, tiered CPU/GPU variants, final chip-fab abstraction, sell surplus and quotas.
- M7.4 Advanced contracts (AI, cloud, storage, hosting), min SLA and penalties capped by earned revenue, stable timer and T5; final contract 15 simulated minutes with own production. Sandbox continuation.
**Gate:** full T1→T5 reachable using balanced data (compile a progression route and automated short fixture + human playthrough); exact unique RP, no circular preconditions; extraction finite no depletion underflow; sell/purchase no instant arbitrage; final contract correctly fails on broken required chain and succeeds when all stable; no duplicate rewards. Rescue path one-time.
**Playable:** complete progression with endgame.

## M7.5 — Tech Corporation Economy & Company Dashboard
**Depends M7.**
- Competitive datacenter revenue streams: Cloud Services (compute, hosting, storage, cloud gaming, enterprise SLA), Fictional In-Game Mining (virtual coins, dynamic difficulty/rates, power-aware profitability), AI Platforms (simulated training, architectures, token throughput, subscribers), Digital Products (development, QA, release, maintenance, compute-dependent revenue).
- Unified Company Management Dashboard showing live simulation metrics across economy, servers, power grid, cooling, industry, mining, AI, digital products, research, and statistics.

## M8 — Content, UX, visual, performance, release
**Depends M7.**
- M8.1 Expand original models/catalog to GDD minimums, unique names/license manifest, lighting/audio; keep stable IDs. Tutorial/guide UI with blockers, prototype geometry replaced only where valid.
- M8.2 Russian+English localization, remaps, settings, scalable UI, accessibility; gamepad optional later. Export Window x64, packaging, versioning, instructions.
- M8.3 Profile 500 entities, stress tick, network, large save; optimize dirty graphs/mesh pooling; verify no functionality regression.
- M8.4 Balance playthrough, 2 physical PCs LAN+WAN if available, reconnect, malicious/malformed commands, hundreds of simulated ticks, 30 min+ engineering session. Record measured FPS/hardware and known limits.
**Gate:** all mandatory QA pass; full game playable end-to-end; no orphan items/deadlock/negative money; backups; no crashes in target soak tests; real export runs without installed Godot; documented limits; zip verified, screenshots from actual game. Honest if a physical/WAN test remains blocked.
**Release:** tag v1.0 or choose lower pre-release version based on remaining limitations; no automatic publishing.

## Requirement trace
GDD world/build → M0/M1/M7; inventory/economy → M1/M2/M3/M4/M7; PC hardware/repair → M2/M4/M8; racks/net/workload → M3; engineering power/cooling/wear → M4; manufacture → M5; routing/automation → M6; research/mining/final contract → M7; co-op/persistence → M0 and every later milestone; art/accessibility/export/performance → all stages + M8. QA contains specific checks.
