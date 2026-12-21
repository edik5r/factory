# Technical Specification v1.0

## A. Runtime and repository
Default: Godot 4.8 stable, GDScript 2 (typed), Compatibility renderer, Windows x64; Linux headless for tests if available. Confirm actual version with `godot --version`; pin in PROGRESS. No dependency on Steam, paid assets, cloud APIs, internet access for tests. Use only authoritative official APIs; adapt CLI executable name to installed binary.
Official references: https://docs.godotengine.org/en/stable/tutorials/networking/high_level_multiplayer.html ; https://docs.godotengine.org/en/stable/classes/class_enetmultiplayerpeer.html ; https://docs.godotengine.org/en/stable/tutorials/editor/command_line_tutorial.html ; https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_dedicated_servers.html . ENet transport uses UDP; internet hosting may require reachable port or separate private VPN.

### Target file layout (grow only as needed)
```text
project.godot
AGENTS.md
README.md
PROGRESS.md
docs/
design_data/                  # design input, not runtime source
game/
  app/                        # boot, routing/menu, session coordinator
  net/                        # ENet transport, RPC gateway, replication
  domain/                     # world state, command bus, result, catalog
  sim/                        # tick, economy, power, network, thermal, recipes
  persistence/                # versioned save, migrations
  world/                      # build grid, visual entity projection
  player/                     # input, character, interaction, avatar
  ui/                         # panels, menu, build HUD, diagnostics
  data/                       # actual validated runtime catalog
  assets/                     # original scenes, textures, sounds
tests/                        # custom headless runner; unit + integration
tools/                        # repeatable dev/test/export scripts
dist/                         # generated builds, ignored by git
```
M0 exact paths in M0 plan (override the high-level layout when finer-grained). `.godot/`, generated `dist/`, local saves/logs and OS artifacts ignored. Commit source, tests, catalog, export config with no secrets.

## B. Dependency boundaries
Domain types are pure data (RefCounted or simple structures), no scene tree dependence. State mutations only through Domain CommandService invoked by host or solo coordinator. Sim services operate against world state through controlled APIs. View controllers reflect authoritative state and request commands; they never grant item/cash directly. Persistence serializes DTOs, not Nodes or Resources by arbitrary path. Transport is protocol adapter, not game logic. Catalog is immutable while a save is loaded; store IDs, not copied definitions.

Explicit core interfaces (names may be refined in detailed milestone plans without changing semantics):
- `WorldState`: entities indexed by entity_id, players by player_id, grids by plot_id, balances/residuals, time/tick, research, inventories/locations, machines, contracts, topology links.
- `CommandService.execute(command: Dictionary, context: Dictionary) -> Dictionary`: validate, plan, commit, record result; no partial apply. context created by host, not accepted from client. Result `{ok, code, message_key, revision, changes}`. Command envelope versioned.
- `Simulation.step(state, dt_s: float)`: deterministic fixed order; only host calls. M0 increments tick and state revision only on actual state mutations, not every frame.
- `Catalog.get_def(id: String) -> Dictionary`: returns read-only/copy, unknown ID yields explicit error. Runtime loaded from validated JSON or a single source derived from it.
- `SnapshotCodec.encode(state) -> Dictionary`, `decode(dto) -> result`: validate version and numeric ranges; no arbitrary object deserialization.
- `SaveService.save_world(state, slot: String) -> result`, `load_world(slot: String) -> result`; M0 plan concrete signature may serialize DTO instead of object.
- `Replication`: host emits deltas with revision; client apply_snapshot/apply_delta strictly ordered. Presentation subscribed to local authoritative projection.

## C. Fixed tick order and units
- Simulation 10Hz (`dt=0.1s`), rendering independent; movement physics default 60Hz, send snapshots 10–20Hz (target 10Hz M0). Time increments only when authoritative session is active, not developer editor preview. Use accumulator and max 5 sim steps/frame; clamp backlog/report overload rather than simulate enormous catch-up. Do not silently drop economic time: sim time advances only executed ticks.
- Power, network allocation and temperature at 10Hz initially; cache topology by dirty generation. Rebuild only affected connected components on link/port/entity change. Contracts/economy aggregate per 1 simulated second with residuals; UI 4Hz. Manufacturing progress based on executed time and allocated capacity. Inventory moves at fixed tick with token budgets; don't use physics bodies as actual items.
- Tick order: (1) drain bounded validated command queue or synchronous atomic commands at tick boundary, (2) dirty graph rebuild, (3) sample workload/machines requested power and source supply, (4) allocate power, (5) allocate cooling based on powered cooling equipment, (6) thermal/throttle, (7) network/work allocation, (8) machines/production/logistics, (9) contract settlements/economy/research, (10) wear/alerts and update dirty state. Store prior state where needed to avoid recursive dependency cycles. For power, grid source financial check and reservation occur in phase 4; final cost settlement phase 9, not retroactively grant unpaid capacity.
- Units: W, J, s, GB decimal, MB/s, Mbps, °C, units, cents. Game hardware stats dimensionally consistent but intentionally simplified. Do not interpret as real engineering recommendations.
- Validate finite values; clamp capacity/temperature/status to supported ranges. Stable sorted entity IDs for ties; deterministic seeded RNG only, persist seed/counter. Keep pure calculations testable without renderer.

## D. Data and invariants
### Definition vs instance
`ItemDef` from catalog: string id, kind, tier, title_key, buy_cents, sellable, stack_limit, stats. Immutable ID format snake_case. Do not encode price in UI. Definitions can gain fields with catalog_version changes, not delete ID without migration.
Unique instance: `{id:"e000001", def_id:"...", health:1.0, quality:"normal", location:{kind:...,id:...,slot:...}, attachments:[instance_id...]}`. Stackable material quantities per owner/container. Every instance exists in exactly one location, attachments point to child location. Separate object transforms/grid anchor and occupied cells are derived from definition + rotation. ID allocator counter persisted; never reuse IDs after demolition. No NodePath, RID or scene reference in save.
- Bounds: max 24 player slots, 48 base storage slots, 99 per material stack, hardware items 1. Max entity count for initial target 1500 placed objects (benchmark 500); dynamic capacity can be raised only after profiling.
- US cents int64 >=0, escrow/residuals separate. Limit client quantity to 1..99, price/capacity host-derived, total capped below safe int64 bounds (recommend 10^12 cents).
- Player profile stable host-issued ID distinct from changing peer_id; reconnection token private, opaque, scoped to world and session, persisted with host profile mapping. Client stores only token and settings; no other player's private inventory data exposed except shared views. Game is for trusted friends; no public security guarantee.

### Command envelope
```json
{"protocol":1,"command_id":1,"kind":"place_entity","payload":{"instance_id":"e000001","plot_id":"garage","cell":[3,2],"rotation":90}}
```
Context on host includes authenticated player_id, session_id, peer_id, is_host; never take these from a claimed client identity. Deduplicate (session_id, command_id) and cache prior result; maintain bounded replay control using monotonic sequence or recent-window plus highest accepted sequence, not forget old IDs in a way that permits replay. Use monotonically increasing positive integer command_id scoped to connected session; future wire changes require protocol version bump.
Commands should be reliable + ordered. Validate kind, primitive types, finite numeric values, string limits (IDs <=80 chars, name <=24 chars), bounded containers, dimensions, access permissions, current revision/preconditions and distance (default 3m interaction; 8m building), occupancy, inventory, funds; plan all changes, then commit once and increment revision. Enqueue or run serially on host main thread; never await during check→commit. Commands failing validation do not mutate state (except replay/rate-limit metadata).
- M0: set shared test switch state (toggle command), claim/release test interaction lease, read-only snapshot, movement input.
- M1: buy, move_item, place_entity, remove_entity, connect_ports.
- M2: install_part, remove_part, start_test, accept_contract, deliver_pc.
- M3+: assign_workload, start/stop, research, recipe, extraction and rules. Reject unknown action.
- Error codes consistent: OK, INVALID, UNAUTHORIZED, OUT_OF_RANGE, OCCUPIED, INSUFFICIENT_FUNDS, NO_SPACE, WRONG_TYPE, INCOMPATIBLE, NOT_READY, BUSY, DISCONNECTED, VERSION_MISMATCH, RATE_LIMIT, STALE, UNKNOWN_ENTITY, REPLAY. RU/EN message_key translations.

### Networking
Transport ENetMultiplayerPeer; default UDP 24567 (editable, 1024..65535); host create_server(port, 1) including local host separately, client create_client(address, port). Host authority per peer. Offline uses same domain logic without networking. Direct IP join with timeout <=10s and friendly error; close failed peer and allow retry. No automatic router change.
- Protocol version in handshake; build/catalog schema hash or version; incompatible client rejected before world mutations. Extra client rejected (1 remote slot). Host sends snapshot with world revision, session ID, entity data and local profile. Client doesn't apply deltas until snapshot baseline.
- Authoritative player movement: client sends bounded input axes/buttons/yaw/pitch and sequence, not accepted transform. Host runs kinematic motion/collision; client interpolates remote states and camera; prediction/reconciliation optional after M0. Clamp input vector, speed, yaw/pitch, sequence age, rate. Inputs unreliable ordered on separate channel. Never accept client-set player position/velocity.
- Reliable commands and structural changes; unreliable ordered movement/telemetry (different channels). RPC at stable node paths, authority checks, `get_remote_sender_id()` for remote input. Host local calls invoke same internal validator.
- Complete snapshot on join/reconnect, deltas ordered by revision, ignore duplicates, request resnapshot on gap. Serialize only bounded DTO. Split oversized snapshots into bounded chunks when necessary with explicit begin/count/end and max total size; M0 snapshot <32KiB. No unbounded decompression. For M0 one reliable full snapshot (<=32KiB) on join and after test command is enough; later replace with delta.
- Rate-limit per remote: max 20 game commands/s (burst 20), max 30 input messages/s; handshake and resnapshot lower limits. Distinguish stale response from actual game mutation.
- Client leaves: release lease, retain profile/inventory; clean RPC/snapshot state, host continues. A new accepted handshake issues a fresh session_id and sends authoritative state, including prior committed transactions. Never automatically resubmit an unacknowledged mutation from a closed session; reconcile world state then allow a new deliberate command. Reject old-session messages; during live session duplicates return cached result or REPLAY with no effects. Host leaves: send disconnect if possible, save and return menu; client exits to menu with error, no local authoritative save. No host migration.
- User-facing networking doc must distinguish loopback, LAN and WAN. Localhost test proves basic protocol, not NAT. Verify on two physical PCs before claiming real-world online compatibility.

## E. Persistence
Save path `user://saves/<slot>/world.json` + `world.bak.json` (slot sanitized by regex/allowlist; tests use unique temp path). World file contains `schema_version`, `catalog_version`, `world_id`, `tick`, `revision`, next_id, RNG state, players/profile token mapping, wallet/residual/ledger, grid/plots, inventories, all instance/attachment/link state, contracts/research, machine reserved inputs/progress, battery energy, temperatures, extraction stock and cooldowns. No connection IDs, no transient movement packets, no lease locks carried across restart (interactions released).
- JSON parsed with strict schema validation. Reject unknown future version without overwrite. Migrations sequential pure vN→vN+1 with tests; warn/check catalog changes. Invalid primary: offer valid backup explicitly; never silently start empty world or overwrite corrupted data.
- Atomic-ish write: serialize validated DTO to same dir temp; close/flush; verify temp read and schema; preserve previous valid primary as backup via safe rename/copy; install temp, check errors; on failure leave/recover previous primary. File-system replacement behavior differs Windows/Linux; test both before claim. Avoid deleting only valid copy. Limit save size before parse (initial 32 MiB), validate deeply and reject traversal.
- Autosave every 60 simulated s if dirty at host boundary; manual save and on graceful host exit. Client cannot write world; settings and reconnect tokens only local. Save snapshot of consistent state, disk writer never mutates live state. Offline time does not advance.
- M0 save fields subset includes world_id/revision/tick, toggled object, players/profile state, position (safe validated spawn), next_id and future-compatible schema. Migration hooks before new fields.

## F. Physical/engineering models (game abstractions)
All below are design baselines. Constants in typed config, not visual scenes. M2 simple bench fixtures; M3 default implicit power/cooling service so first server loop works; M4 shifts to real game graph. Migration of M3 saves grants free starter service devices + links (or on load restores safe ready state with clear manual reconnect quest); no invisible permanent supply.

### Assembly and benchmark
- Validate required slots, socket/gen/form factor/clearance, RAM max capacity/slot count, expansion slots, cooler socket, storage bays; iGPU or dedicated GPU required for desktop POST; headless server may omit display GPU. PSU peak requirement `rated_w >= 1.2*sum(component_peak_w)` (parts list excludes PSU). Draw at PSU input `device_w / psu_efficiency`.
- CPU metric `cpu_score = cores * ghz * ipc * (1 + 0.15 * max(0, threads/cores - 1))`. GPU metric supplied as `gpu_score` (game units, no real benchmark claim). Memory latency ns `2000*CAS/speed_mtps`. Memory bandwidth GB/s `channels_in_use * speed_mtps * 8 / 1000` (64-bit game channel). `channels_in_use=min(board.channels, installed_DIMMs)`, speed=min(DIMM speed, board max, CPU max), capacity=sum. Mixed modules use slowest MT/s and largest CAS. Storage throughput sum only if separate workload parallelism supported, otherwise selected drive metric. No hidden real-brand benchmarks.
- A PC order passes all individual constraints, not score average. Failure returns list of violated rules.
- Peak target test example CPU(4,8,3.0,1.0)=13.8 score; RAM 2×8, 3200 MT/s, CAS 16, 2 channels →16GB, 51.2GB/s, 10ns. PSU 360W for sum 300W, 90% efficient gives 333.333W input at 300W output.

### Work allocation
A workload has useful delivered units per s, with resource vector per unit (CPU score, GPU score, GB RAM per active job, minimum VRAM, Mbps, IOPS etc.) and contract rate cents per unit. For a selected profile compute resource capacities, `ratio_i = min(1, available_i / requested_i)` for positive requests; mandatory capacity gates (RAM/VRAM/storage size) fail if below minimum; `work_rate = nominal_units_s * min(ratio_i, power_fraction, throttle, network_fraction)`. Ignore resource fields with requested_i=0. No load or blocked → 0 work. Avoid double-penalizing: if CPU/GPU score already throttled, do not multiply throttle again. Baseline compute capacities unthrottled.
- Multiple workloads on a server: allocate finite resource budget in priority then stable ID order. Shared network/link bottleneck pro-rata by request after priority bands. Heavy GPU jobs and storage jobs differ.
- Revenue per dt: `work_rate * dt * rate_cents_per_unit`. Accumulate fractions per contract, convert to integer cents by floor; retain residual [0,1). Fixed-fee PC orders atomic once.
- Example: nominal 10 units/s, network ratio 0.6 all else 1 → 6 units/s. Rate 5 cents/unit yields 300 cents in 10 simulated s. Work zero if network or power zero.

### Power graph
- Port link type power, V1/V2/V3 tier; edges positive capacity W, length m, loss per m. Stage M4 use rooted forest per directed distribution island; disallow powered cycles with explicit error. Multiple sources allowed on root BUS only (sum capped outputs), batteries operate either charging or discharging, transformers directed; no parallel cyclic path. Build BUS with source ports and downstream branches. For each tick: calculate reachable requests, path capacity and cumulative efficiency for each consumer. In priority then stable ID order reserve path/source W from input side, delivered=min(need, bottleneck*loss). Loss factor `edge_eff = clamp(1-loss_per_m*length_m, 0.8, 1.0)`; path delivered product, record supply and loss. Source output consumed includes line losses. No power created, delivered <= input and edge respective limits.
- If total request exceeds source/branch, allocate partial by priority; consumers below min_start_fraction (configurable e.g. 0.5) don't run. Avoid wasted allocation by refunding reserved W if consumer below startup and recalculate later consumers. On breaker trip use explicit trigger overload_request > rated*1.1 for 2s consecutive, not automatically every undersupply; M4 breaker follows overload rule above (if overload_request > rated*1.1 continuously for 2s, trip and require acknowledgement after demand falls).
- Tiers use game labels, no real electrical voltages.
- Bill `energy_j = source_draw_w * dt_s`; `cost_cents = energy_j / 3600000 * tariff_cents_per_kwh`. Example 1000 W×3600 s at 20 cents/kWh →20 cents. Carry integer residual (in fixed-point or high precision) and floor only at transaction windows with epsilon handling.
- Battery capacity J, charge `min(input_w*dt*eff_c, capacity-stored)` (actual consumed input J = stored_add/eff_c), discharge delivered `min(request_w*dt, stored*eff_d, max_discharge_w*dt)`, stored decreases delivered/eff_d. Cannot charge+discharge same step. No output when empty. Solar input deterministic time-of-day curve; generator consumes game fuel proportional to delivered energy and respects caps.

### Thermal model
- Treat device as lumped heat capacity C J/°C (positive), input electrical device W approximated heat (PSU losses in room, not double count). `q_removed=clamp(k*(T_device-T_ambient), 0, cooler_cap_w) + liquid_removed_w`; limited by powered equipment and coolant loop. `T_next=max(T_ambient, T + (heat_in_w-q_removed)*dt/C)`. Clamp removal to available energy to prevent oscillation below ambient, use substeps or analytic relaxation if needed. Ambient zone changes similarly with sum of device rejected heat + PSU/fan losses - zone cooling.
- Example T=40, ambient=20, heat=200W, k=5W/°C, C=100 J/°C, dt=1 →41°C (other effects disabled). k=0 and no cooling: temp rises. Device thresholds default throttle_start=80°C, shutdown=100°C; `throttle=clamp(1-(T-80)/20,0,1)` above 80, 1 below; cutoff 100, reset when <75 after acknowledgement. These are game values.
- M4 liquid circuit abstraction: closed loop path pump→cold plates→radiator→reservoir→pump, matching loop ID; all required parts present and powered. Cap shared removal by min(pump_flow*fluid_heat_capacity*allowed_delta, radiator_cap, total_request); allocate proportionally. No cooling in broken or unpowered loop. Limit removal to device available heat. Radiator exhaust enters zone unless marked outdoors.

### Network
- Edges full-duplex simplified separately for upstream workload flows, capacity Mbps, latency ms. Path to gateway per active device: choose min latency feasible route (tie stable link IDs); topology loops allowed, route traverses each node at most once.
- Reserve per shared bottleneck capacity; prioritize contract class then proportionally split remaining among equal requests (iterative water-fill); all devices with nonzero request compute ratio. Isolated nodes 0. No network free capacity from duplicate cycles.
- Example equal 80 Mbps demands sharing 100 Mbps uplink → each 50 Mbps, network_fraction=0.625. Device needs 100Mbps but reachable link 100 and upstream 50 →50 allocated. Diagnostic highlights highest utilization edge. SLA contribution may depend latency threshold; no real packeting.

### Production
- Recipe input reservation atomic; start only if complete inputs/output space capacity reservation, required research, valid machine. Item units integer. `progress_s+=dt*power_fraction` if enabled and required power fraction met; complete when progress >= duration; subtract resources exactly once from internal reserved buffer and emit outputs atomically, deterministic quality. At most bounded batch completions per tick; keep progress/residual. If output space disappears despite reservation, stay READY with original reserved state, no consumption twice.
- Recipe, machine_id, required tier, input/output lists with integer counts, duration_s, W; data seed. Manufacturing cost is material acquisition + billed energy + maintenance, not arbitrary money debit per item.
- Condition decay `health=max(0,health - base_wear_per_active_s*dt*(1 + max(0,T-safe_temp)/20))`. Prototype constant 0.000002 per simulated active sec, configurable. Health below 0.2 triggers warning, 0 shuts device; repair restores 1 if validation/supplies met.

### Logistics, extraction, controller
- Integer item transfer via two phases per tick: snapshot eligible source items, reserve free destination capacity and select first/splitter route; commit successful moves only once. Token budget `credits += rate_items_s*dt`, consume whole credits per moved item; cap credits to one second rate +1 to avoid giant burst; blocked output retains bounded credits. No item advances more than one edge per tick.
- Extraction node fixed reserve count, fractional rate, W draw; on available capacity and power increment progress, emit floor accumulated units bounded by reserve/free storage; consume reserve exactly emitted. Stop exhausted; never negative. Can buy new plot or vendor resources.
- Rule controller bounded e.g. max 8 rules per controller, evaluate once/sec; hysteresis return threshold, hold duration and cooldown; commands route to same checked action API, no shell or arbitrary scripts.

## G. Performance and safety of implementation
Initial targets, measure rather than claim: 1080p low/medium 60FPS on reasonable gaming PC (e.g. user class RTX 3060 Ti; CPU unspecified); headless simulation 500 placed entities under 8ms per 0.1s tick on recorded test machine, 1000 as stretch. Avoid full graph search every frame, draw item streams via MultiMesh/instances, pooled visual indicators, light count limits, culling, chunk visibility; offscreen simulation stays logical. Profile with Godot profiler stats, record CPU/GPU, scene and entity counts. Large saves/network snapshots bounded; telemetry dirty only.
