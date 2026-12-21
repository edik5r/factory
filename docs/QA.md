# QA and acceptance
PASS is a recorded observation, not an expectation. Record command, actual output, date, Godot version, platform, test IDs, result; FAIL includes reproduction, BLOCKED reason, NOT RUN explicitly. Mandatory unit/integration suite per stage and regression of completed milestones. Manual UI checks are separate. No credentials in logs, no public network assumption.

## Universal
- U01 Import project headless with actual Godot editor and fail on script/parse errors from logs; run tests with non-zero exit on assertion.
- U02 Deterministic two identical world fixtures + commands/ticks produce equal canonical domains (exclude ephemeral session/position smoothing).
- U03 Runtime no negative quantities/cash/J, nonfinite values, invalid IDs or unattached duplicate items; assert invariants after randomized bounded operations (fixed seed).
- U04 Unrecognized action, invalid type/range, malicious claimed player_id/cost/state, out-of-range interaction, wrong session, replay: deny without mutating domain; no crash.
- U05 Save valid→load→canonical equivalent (excluding transient, simulation paused for compare); corrupted primary fallback offered, unknown future schema rejected, failed writes preserve valid previous. Sanitize slots, don't touch existing user saves.
- U06 Two independent localhost clients (one host one remote) use unique test port and save sandbox; ensure actual messages cross process boundary. Confirm host authoritative. Third remote fails gracefully. Timeout and cleanup each process.
- U07 Changes visible in second client's snapshot; duplicate/resync/reconnect; UI state consistent with actual state. Do not auto-retry ambiguous mutations after reconnect.
- U08 Visual inspect 1080p and 720p, controls and interaction prompts, mouse capture and keyboard focus, no broken buttons or overlapping panels; clear status. Record images for human review if environment supports.
- U09 No unexpected runtime error with 10 min representative play. Combat/other games not included.
- U10 Windows build can be started without editor, game data included and save path writable; test at least two fresh launches (if export available).

## M0
| ID | Scenario and expected result |
|---|---|
| F00 | Headless boot does not assume GPU or existing save. Main scene load; menu has actual Solo/Host/Join, leave, continue where save exists. |
| F01 | Move on floor, collide with wall, sprint/jump, stop, interact <=3m; cannot move through pause menu locally. |
| F02 | Switch starts false revision 0; valid toggle → true revision 1. Same session & command ID repeated → prior result/no second toggle. Sequence stale → reject. Wrong type rejected. |
| F03 | Lease claim by actor A succeeds, B denied BUSY; release A → B can claim; disconnect A releases. Each change increments revision, failure doesn't. Can't spoof actor_id. |
| F04 | Same pipeline for solo and host. Client sends command in range; host and client report same revision/value. Out-of-range command denied. Client cannot set authoritative state directly. |
| F05 | Host+remote avatars move; host verifies input bounds/speed; reject client position injection. 2 remote attempt max slot=1 denied. Failed connect gives error then retry possible. |
| F06 | A leaves, B host stays; reconnect session token gets same profile, new snapshot; remote leaves and old session rejected. |
| F07 | Save false→toggle true→save→close host→load true; backup prior valid state; corrupted primary/error preserves backup and reports. Test slots not actual user saves. |
| F08 | UI disconnect and host exit return to menu; remote sees lost connection; no hung test process. |
| F09 | Protocol mismatch rejected before spawn; same peer cannot bind twice, handshake timeout releases slot. |
| F10 | Imported clean, tests pass, actual GUI/manual checked if available; Windows debug export run if templates installed, otherwise report blocker. |

## M1–M8 domain vectors (in addition to ROADMAP gates)
| ID | Input / expected |
|---|---|
| I01 | buy priced 100c, qty 2, starting 500c →300c and exactly 2 units; qty -1 or capacity fail → unchanged. |
| I02 | two actors buy one item when total funds only one; one successful transaction, nonnegative balance. |
| I03 | stack=99 + 1 in full container → rejected (or allocate free slot if present); move partial obeys sizes. Unique instance cannot be both inventory & grid. |
| I04 | Place 2×1 footprint, rotate 90° →1×2 occupied; conflicting/build outside plot fails; remove only if safe destination. |
| P01 | CPU 4c/8t,3.0GHz,IPC1 →13.8; RAM 2×8,3200 CAS16 →16 GB,51.2 GB/s,10ns; mismatched gen/socket reject. |
| P02 | 300 W peak, PSU capacity 359 W fails 20% reserve rule,360 W passes. Efficiency .90→333.333 W input. |
| P03 | Assemble required office PC, cost 45500c, payout 58500c; initial 150000→163000c; second deliver rejects and no duplicated parts/payment. |
| P04 | Remove required cooler after benchmark → readiness invalidated; duplicate install cannot reuse instance. |
| N01 | Proportional network example 80+80 over100Mbps →50 each,ratio .625; disconnect route →0; latency limit gate. |
| N02 | 10 work units/s nominal, network fraction .6, rate 5c/unit,10s→300c; no power or net →0; two disjoint islands independent. |
| E01 | 1000W×3600s at20c/kWh→20c, fractional settlement independent of tick partition within error tolerance. |
| E02 | 100W source, edge .9 efficiency, one load asks100W→90W delivered, 10W loss. Wrong tier/cycle denied. |
| E03 | Battery stored100J, eff_d=.8, asks100J, max permits →80J outputs,0 stored. Charge capacity clamp does not consume extra energy; prohibit simultaneous charge-discharge. |
| H01 | Ambient20°C,T40°C,heat200W,k5,C100,dt1→41°C; no cooling rises; throttle 90°C=.5; shutdown≥100; reset<75 only after acknowledgement. |
| H02 | Missing powered pump/return link →0 liquid removal; fully valid loop respects cap and no double heat removal. |
| F11 | 2 ore_copper→2 concentrate→2 ingot→4 wire; progress fixed duration and input reserve; cancel returns at most once. |
| F12 | Output full/machine stopped: no duplicate output/consumption; save mid-batch and reload identical completion. |
| L01 | Two phase transfer chain A→B→C, initially item in A, after tick item in B only, next tick in C; loop finite. |
| L02 | Splitter fairness across available routes; blocked branch doesn't swallow item; controller threshold crossing once with hold/cooldown and hysteresis. |
| R01 | Three unique PC awards total5 RP; repeat adds0; reaching T2 costs500 dollars but RP retained. T2 five recipe products accessible before T3. |
| R02 | Extract reserve3, request5 with capacity: output3 and reserve0; full buffer output0, reserve unchanged. |
| R03 | All gates reachable using resources available in earlier tier; T4 continuous SLA timer resets on outage; one-time awards, fresh save and migrated save. |
| R04 | Market buy then sell no margin loop; rescue assistance once and only permitted condition; funds/ledger recover and don't double grant. |

Test tolerances: integer comparisons exact; floating comparisons abs <=1e-6 for simple formula tests (or documented scale-aware tolerance), energy and item conservation exact under integer accounting and <=1e-6 numerical error for simple energy fixtures. Use virtual time in headless tests (don't wait an hour); for manual SLA, use actual configured simulation time and label any accelerated dev fixture.

## Load/stress/release
- S1 500 placed/active entities, graphs and representative workloads, 10 min virtual/headless (report ms/tick p50/p95/p99, machine specs, memory growth). Target p95<8ms on actual recorded machine; stretch 1000. Never claim FPS based on headless.
- S2 2x avatars, 500 entities, 1080p game; record 1 min moving/interacting FPS/resolution/settings/hardware. Target 60 FPS average; flag lows.
- S3 disconnect mid-buy/place/test/recipe, reconnect and inspect authoritative state. Kill during save and recover last good primary/backup without inventing state. Max snapshot/save size rejects cleanly. Test profile reconnect, no auto replay.
- S4 actual two Windows PCs (different LAN and optionally WAN/private VPN), host+join, 30 min co-op, save and reopen. Network limitations clearly documented. If accessible only one device, NOT RUN WAN/physical.
- S5 release zip integrity, fresh extract and run without Godot, save/continue; scan licenses, original meshes and visual QA, changelog, no secrets. No automatic publishing.

## M3 · Windows v0.1.0

See [commands](../README.md), [player walkthrough](RUN_GAME.md) and [evidence](m3/). Use independent profiles and copies of legacy worlds.

- Rack. Install a tested 2U chassis at U11. Reject overlap and U12 as a starting position. Inspect the 3D rack, port markers and cable ends. Confirm a connected or occupied rack cannot be dismantled. Remove the stopped, disconnected server after releasing its jobs and check the same assembly returns.
- Metering. Verify a cloud job earns 10 cents/s at 80 Mbps. Add storage and check 50 + 50 Mbps, 5 + 3 cents/s, 3.5 ms through switch and gateway. Disconnect the uplink, let the last payment settle and check that earnings stop. Reconnect and verify recovery. Check the actual route, bottleneck and totals on both peers.
- Migration. Run --legacy and --pair against the archived versions. Resume the partially assembled PC, complete the sale and assign jobs from the client. Verify both windows agree. Record localhost and physical LAN separately.
- Capacity. Run --capacity and verify six mounted servers with 480 Mbps demand share 100 Mbps. Include pending payments when comparing revenue. Each contribution rounds to the nearest millionth of a cent, so 3600 contributions allow 0.0018 cents total rounding error.
- Endurance. Run --soak against the final ZIP. Require 600 real seconds, at least 5900 ticks, ten cuts and ten reloads. Read output through process exit, including the last frame with an open monitor. Any script error after the PASS marker fails the run. Verify package hashes before and after.
