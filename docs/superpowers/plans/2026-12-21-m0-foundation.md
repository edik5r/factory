# Silicon Factory — M0 Foundation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: use superpowers:subagent-driven-development or superpowers:executing-plans if available in the Codex environment; otherwise execute the same tasks sequentially, test-first. Steps use checkbox (`- [ ]`) syntax. Do not start M1 until M0 review.

**Goal:** A real, small first-person Godot project with shared authoritative state, two cooperating players, persistent world and reproducible basic tests.

**Architecture:** Domain state and serial command execution independent of UI/network; ENet host authoritative; scene views mirror snapshots. Network actions and local solo actions call the same validator.

**Tech Stack:** Godot 4.8 stable default, typed GDScript, Compatibility, ENet UDP, JSON saves, built-in test runner, Python stdlib script for two-process orchestration (or equivalent platform-native script if Python unavailable).

**Spec:** `../specs/2026-12-21-silicon-factory-design.md`, `../../TECH_SPEC.md`, `../../QA.md`.

## Global constraints
- Original art and name; plain primitive-based prototype; no external dependencies, Steam, public relay, MMO, real payment.
- 2 players total, host+1 remote; same world domain in Solo.
- UDP 24567 default, editable; tests isolated ephemeral/high available UDP port, timeout and process cleanup.
- Host authoritative, no client-submitted transform/cash/state. Command IDs monotonic positive int per authenticated session; stale/duplicate never mutate.
- Sim 10Hz once host active; movement host physics 60Hz; snapshots ~10Hz, M0 structural snapshots on mutations; no gameplay progress when host closed. Local menus disable local input, no global pause.
- JSON save schema v1, no peer IDs, temp+valid previous backup, only host writes. Reject path traversal and future schemas, don't overwrite corrupted user save.
- M0 does NOT implement money/shop/build/inventory/PC assembly/energy/industrial machines. Fixture switch and lease demonstrate shared mutation and concurrency only.
- Russian UI default, localization keys RU/EN where M0 controls exist; tested original geometry.
- Capture actual commands/results, not imagined ones. Git commits only if repo available/created in designated project. Don't use git push.

## Review focus and tests
1. Replay/old-session command after reconnect → no second application (T2/T4).
2. Invalid peer impersonation/position injection, NaN or huge inputs → deny/clamp, no mutation (T2/T3/T4).
3. Disconnect while holding interaction → lease released, profile persists; reconnect sees state (T2/T4).
4. Corrupt primary, future schema, path traversal and write failure → preserve valid files, offer recovery (T5).
5. Failed host bind/handshake/second remote, timeouts and cleanup → user sees actionable error; later retry works (T3/T6).

## Exact file map
```text
project.godot
.gitignore
game/app/main.tscn
game/app/main.gd
game/app/session.gd
game/domain/world_state.gd
game/domain/command_service.gd
game/net/transport.gd
game/net/replication.gd
game/player/player.tscn
game/player/player_controller.gd
game/player/remote_avatar.tscn
game/world/workshop.tscn
game/world/workshop_view.gd
game/persistence/save_service.gd
game/ui/main_menu.tscn
game/ui/main_menu.gd
game/ui/hud.tscn
game/ui/hud.gd
game/data/strings.json
tests/run_tests.gd
tests/test_world.gd
tests/test_commands.gd
tests/test_movement.gd
tests/test_save.gd
tests/net_probe.gd
tools/run_network_smoke.py
tools/test_all.py
docs/RUN_GAME.md
```
Create only needed files as tasks proceed. If adding helper scripts, keep boundaries and document. Scene paths lower-case snake_case. M0 plan pins domain APIs; no future gameplay classes.
CLI examples assume executable `godot`; on Windows use actual installed Godot console executable (e.g. pass path to tools/test_all.py --godot). Use absolute project path when needed.
```sh
godot --version
godot --headless --path . --editor --import --quit
godot --headless --path . -s res://tests/run_tests.gd
python3 tools/run_network_smoke.py --godot godot
```
Check actual version supports CLI options; if --import unavailable use editor headless quit-after with logs and explicit scene load. Test harness should propagate nonzero on any failed check, scan process output for SCRIPT ERROR/Parse Error, no sleep-only test.

## T0. Verify environment and project scaffold
**Files:** project.godot, .gitignore, tests/run_tests.gd, game/app/main.tscn, game/app/main.gd, PROGRESS.md.
**Consumes:** empty project directory or existing documented scaffold; docs.
**Produces:** project runs/imports; runner supports individual case filter via user arg e.g. `-- --filter world`; returns 0 if all selected pass, 1 otherwise. Test registry explicit; zero selected tests is failure.

- [ ] Run pwd, list files and Git status, verify docs. Run godot --version, confirm engine 4.8 or report available compatible 4.x; never replace user's engine without consent. Check export templates separately; record actual version and commands in PROGRESS.
- [ ] Create Git repo if not already present and safe; preserve docs. Ignore .godot/, dist/, logs, test artifacts and local save/test directories. Do not ignore runtime data.
- [ ] Create project.godot with Compatibility rendering, main scene, input actions move_forward/back/left/right, jump, sprint, interact, pause. Set physics ticks 60 and reasonable window size; no autoload beyond actual need.
- [ ] Write test runner and initial failing assertion: main scene PackedScene loads and can instantiate with Main node. Before wiring main scene test should fail (missing resource or no root).
- [ ] Implement minimal main scene/script. Runner logs case names and actual failure messages, exits nonzero. Run headless import and test; expect main scene PASS.
- [ ] Repeat with deliberate failure fixture (or filter nonexistent); verify exit code !=0 then restore. Commit scaffold/tests only after green.

## T1. Workshop and first-person interaction shell
**Files:** game/world/workshop.tscn + workshop_view.gd, player scenes/controller, UI HUD/menu, app/main.gd, game/data/strings.json, tests/test_movement.gd.
**Interfaces:** `PlayerController.set_input_intent(move:Vector2, jump:bool, sprint:bool, yaw:float, pitch:float) -> void`, `simulate_motion(dt:float)->void`, `interaction_target(max_distance:float=3.0)->Node`. View shall expose `set_switch_visual(value:bool)->void`. Domain position authority wired T3.
**Design defaults:** 16m×16m garage floor, four walls incl entry/door gap, bench and colored shared switch at (0,1.1,-3) spawn at (0,1,0) facing -Z, second spawn (2,1,0). Player movement 4m/s, sprint 6m/s, jump 4m/s initial, gravity 9.8m/s², max pitch ±85deg. Camera at eye height, body collider, original simple avatar. No jump in menus. Names safe display.
- [ ] Add failing tests `test_movement_intent_bounded`: move=(1,1) maximum normalized magnitude 1; input with non-finite fields returns false/rejected; `test_pitch_limit`: set pitch above limit, actual <=85deg; `test_menu_suppresses_input`: local input disabled -> no outgoing movement input. Separate pure helper if physics can't be tested headless.
- [ ] Build garage floor collider, walls, lighting, switch marker + collision, own original geometric view; implement player CharacterBody3D, camera, inputs, movement and raycast. Switch uses visible material/label, not domain mutation in view. Implement remote avatar placeholder with no active camera.
- [ ] Implement local visual interaction prompt and main menu shell, UI capture/release; actual buttons not hooked until functional tasks. Disable/hide incomplete actions. Add RU/EN strings for prompts and menu keys.
- [ ] Run unit tests and import; manually launch if GUI available: WASD, sprint, jump, mouse, wall collision, switch within reach, ESC opens/closes menu and input disabled. Screenshot/test record. Commit.

## T2. Domain command and lease
**Files:** game/domain/world_state.gd, command_service.gd, tests/test_world.gd, tests/test_commands.gd, app/session.gd, workshop_view.gd.
**Consumes:** switch view and local player (T1).
**Produces:**
- `WorldState.create_new(world_id:String)->WorldState` (static); fields `schema_version:int=1, revision:int=0, tick:int=0, world_id:String, switch_on:bool=false, lease_owner:String="", players:Dictionary, next_id:int=1`; `to_dto()->Dictionary`, `from_dto(dto:Dictionary)->Dictionary` (static returns `{ok, state, code}`); snapshot excludes secret token mapping for clients, save uses trusted full DTO. Player profile with stable ID, display_name, position [x,y,z], reconnect secret stored only host save. `lease_owner` transient cleared on load.
- `CommandService.execute(command:Dictionary, ctx:Dictionary)->Dictionary` fields exact: command `{protocol:1,command_id:int,kind:String,payload:Dictionary}`, context verified from host `{player_id:String, session_id:String, position:Vector3, authenticated:bool}`. Reject absent protocol, unknown/extra payload, malformed types, non-finite, invalid ID, disconnected player, range>3m from switch (distance from validated player origin to switch marker). Result `{ok:bool,code:String,revision:int,switch_on:bool,lease_owner:String}`. Context fields not accepted from remote body. Replay per session: same highest command ID+same payload returns cached result; same ID different payload -> REPLAY/INVALID, older ID -> REPLAY; new accepted or rejected valid envelope advances high-water so retry must use new ID after definite rejection. Cache bounded one or recent N replies. Domain revision changes only on mutation, not failed command.
- Kinds `toggle_switch`, `claim_lease`, `release_lease` (all empty payload). Claim if no owner or same owner (same owner no new revision); release only owner; toggle allowed when lease empty or caller owns. Different owner BUSY. On `release_disconnected(player_id:String)->void`, clear lease and increment revision iff owner.
- `SessionCoordinator.step(dt)`: fixed tick only active; host/solo call service, local view receives authoritative result. Network adapter later.
- [ ] Add tests before implementation (runner registry):
  - world.new initial false/rev0/tick0, roundtrip DTO retains switch and rev, ephemeral lease cleared on load.
  - context A at (0,1,0) switch distance about3.002m if marker y=1.1; fixture uses position (0,1.1,-1) for valid, (0,1.1,10) invalid. Toggle id1 →true/rev1; identical id1 →true/rev1; id1 changed kind →reject/no mutation; id0 →INVALID; out of order old id after id2 →REPLAY. Use explicit fixed fixture positions.
  - A claim id1 →owner A/rev1, B claim same own id1 →BUSY/rev1; B toggle id2 denied; A release id2 →empty/rev2; B claim id3→owner B/rev3. Run disconnect of B →empty/rev4; second disconnect no revision change.
  - invalid payload {player_id:"other"}, auth=false, wrong protocol/unknown command, position Vector3.INF/out of range, unknown player, malformed command ID (float/string) all no mutation. Missing fields handled without throw. State invariants validated.
- [ ] Run tests expected FAIL until world/service exist; runner must catch missing class errors clearly.
- [ ] Implement world/codec, command pipeline and session coordinator; use safe typed access/type checks before field reads; do not mutate dictionary by references from request. Add local solo with generated player+session ID; trigger E calls domain command, apply switch_view only from result. Sim tick independent of frame/time.
- [ ] Test all; test invalid replay with new payload and disconnect during lease. Manual Solo E near switch changes color; far away rejected; leave/re-enter menu only local action. Commit T2.

## T3. Transport, handshake and authoritative player movement
**Files:** game/net/transport.gd, replication.gd, game/app/session.gd + UI main_menu, player_controller.gd, remote_avatar.tscn, tests/test_movement.gd, tests/net_probe.gd.
**Consumes:** T2 WorldState/CommandService, T1 player/view.
**Produces:**
- `Transport.host(port:int)->Error`, `join(address:String,port:int)->Error`, `close()->void`, signals joined, join_failed(reason), remote_connected(peer_id), remote_disconnected(peer_id). ENet server max_clients=1. Default port 24567, validate 1024..65535. Actual handshake connection timeout <=10s.
- RPC node path stable all peers (same scene name). Handshake protocol=1, compatible build version="m0-v1", name <=24 chars, optional reconnect token. Host creates player_id for new profile; issue opaque random token (Crypto.generate_random_bytes if available), session ID unique, send only own reconnect token to corresponding peer; profile slots max 2 for M0 (owner+one friend; if friend slot already reserved require token or explicit local replacement later; don't silently assign prior inventory/profile); auth state held host-side. Wrong protocol rejected then disconnect. Event signals never process game commands before auth.
- Client `submit_command(kind:String,payload:Dictionary)->void` auto next ID; RPC sends envelope + authenticated session ID; host derives player identity from peer map not supplied payload; validated command executes once then replies and emits state snapshot. Offline local invokes same service. Structural snapshot fields world_id/tick/rev/switch/lease, safe player public info, own session/token separately; no host secret. M0 snapshot <=32KiB, bounded validate.
- Input packet `{seq:int, move:[x,y],jump:bool,sprint:bool,yaw:float,pitch:float}`; unreliable ordered, max 30/s; host ignores stale/invalid, normalizes axes, clamps pitch, applies valid host-side motion. No transform field accepted. Clear movement input after 0.5s no update / disconnect. Host transform output positions/yaw at 10Hz; client interpolate visuals; local camera responsive, no prediction required. Client render positions never authorize interaction.
- [ ] Add test vectors `test_packet_bounds` valid axes (1,1) normalize, floats finite; invalid NaN, 99999, missing, position injection, old seq rejected or sanitized as explicit rule. Clamp view angles; simulation speed<=6 m/s on flat ground for valid input.
- [ ] Design net probe entrypoint (headless `-s res://tests/net_probe.gd -- --role host/client --port N --scenario basic --run-id ID`), structured stdout lines prefixed `SF_EVENT` JSON: ready, connected, command_result code/revision/value, snapshot revision/value, disconnected, failed(reason). Use timeout and exit.
- [ ] Implement Transport, signals, RPC handshake, session/peer mapping, movement authority, avatar projection (spawn on confirmed join, remove on disconnect), snapshots and command result; host's menu stays functional. Local player identity determined by coordinator; remote client not permitted host command results RPC. Add port/address/name input, retry, lost-connection UI.
- [ ] Run headless test and import; launch two actual instances, host and remote on localhost. Probe waits condition > sends command from client with validated in-range position (move through normal input or test player spawned at in-range server-defined location; never spoof authoritative position). Observe both report revision/value. Invalid protocol and extra-client rejected, can retry valid after failure. Confirm unauthorized mutation/transform injection rejected. Record results. Commit.

## T4. Co-op integrity and reconnect
**Files:** game/net/replication.gd, game/app/session.gd, tests/net_probe.gd, tools/run_network_smoke.py.
**Consumes:** T3 transport/network; T2 replay/leases.
**Produces:** two-process executable test harness; reconnect token and snapshot reconciliation.
- [ ] Write integration scenarios before fixes:
  - remote toggle id1 with ACK true, resend same envelope and old session after disconnect → no double toggle, old session refused. Host and remote snapshot true.
  - lease remote owner, abrupt remote close → host sees empty lease. Reconnect same token -> stable player ID/public state, new session ID; absent/wrong token denied if slot reserved. Unknown previous command result not auto retried.
  - stale revision ignored; if gap detected request safe full snapshot (M0 snapshots complete and can replace newer revisions; do not require all intermediate snapshots).
  - second remote over capacity; failed bind on used port; wrong handshake; timeout. Every test process exits or is terminated in finally, no port leak.
- [ ] Implement reconnect profile mapping, snapshot-only M0 revision logic, lease cleanup and timeout, reject repeated handshake and unauthenticated commands. Main menu Join can reuse locally stored token for same world endpoint (do not log token). Host checks current live mapping and doesn't trust stored peer IDs.
- [ ] Implement Python stdlib harness: choose available localhost UDP port (race handled by bind retry only on known setup failure), launch unique temp directory/session args, read SF_EVENT with deadline (e.g. 15s per handshake; whole case <=45s), assert host/client events and expected values, terminate children on timeout, return nonzero for failure; capture logs. Avoid external network, port forwarding or real user save. Include real separate client process, third only as rejection scenario.
- [ ] Run all unit+network tests. Re-run smoke twice to prove cleanup, not same process fake transport. If actual Godot network unsupported in environment report BLOCKED. Commit.

## T5. Save service and genuine Continue
**Files:** game/persistence/save_service.gd, app/session.gd, main_menu, tests/test_save.gd.
**Consumes:** WorldState DTO, session profile+lease. No compiled assets loaded from file.
**Produces:** `SaveService.new(base_dir:String="user://saves")`, `save_world(state:WorldState,slot:String)->Dictionary`, `load_world(slot:String,allow_backup:bool=false)->Dictionary`; results `{ok,code,state?,backup_available?}`. Regex slot ^[a-zA-Z0-9_-]{1,40}$ (or equivalent), save size <=1MiB M0, version=1. Use DTO from T2 incl stable profiles, world_id, revision, tick, switch and next_id. Transient lease/peer/input state not persisted, token host-only. Write temp in same directory then verified replacement, last valid backup. Autosave when dirty 60 simulated secs; graceful host leave saves before closing if possible; manual save. Client no save_world access.
- [ ] Write failing tests with unique temp test dir: save false then toggle true then save; load current true, backup false if allow_backup on corrupt primary; corrupted primary returns {ok:false,backup_available:true} unless explicitly allow; future schema reject without overwriting; invalid slot '../escape' rejected; missing save distinct NO_SAVE code; invalid fields (string bool, negative revision, unknown schema) fail; injected I/O failure preserves last valid primary or backup (use dependency seam or temp permission/path fixture not user's data). Round-trip profiles, next_id, tick; lease reset. Assert temp and backup semantics.
- [ ] Implement JSON strict validator, safe slot directory creation, temp write/verify, preserving valid previous backup and checking rename/replace errors. Use `FileAccess`/`DirAccess` not arbitrary Variant object decoding; explicit recovery; no saving to a corrupt slot without user action. Integrate Continue/New/Save/Leave, host+solo only. New world must not overwrite save unless explicit confirmation. Save dialog exposes safe slot names, failure visible.
- [ ] Run tests all and repeat network smoke; add host stop/load scenario in two-process harness (same isolated slot) and verify switch/tick/player identity via reconnect. Sim offline gap no increment. Manual Continue, invalid save warning. Commit.

## T6. Final M0 validation and handoff
**Files:** tools/test_all.py, docs/RUN_GAME.md, PROGRESS.md, README.md, optional export_presets.cfg and local dist.
**Consumes:** T0–T5.
**Produces:** documented repeatable commands and actual test report; optional verified Windows debug build if template available.
- [ ] Implement orchestration `python3 tools/test_all.py --godot <binary>`: import + unit tests + network smoke, fail on nonzero/errors or no tests. If logs are emitted, save under ignored logs/test_runs with timestamps; no tokens.
- [ ] Run tests on clean import and run again (skip destructive cleaning of user project); inspect output and current source. Perform QA F00–F10 and U01–U10 applicable to M0. Save exact summary PASS/FAIL/BLOCKED/NOT RUN. Address failures before marking DONE.
- [ ] If GUI, open two windows and manually verify movement, avatars, switch, menu, reconnect, save/load; screenshots actual prototype. Check 1080p and 720p. If headless only, clearly mark GUI NOT RUN.
- [ ] Check Windows x64 export templates and platform. If available, produce `dist/SiliconFactory_M0_Windows_x64/` with all resources; validate file existence, zip integrity, fresh launch without editor where Windows runtime available. Do not install templates or claim verified Windows launch if not possible. No public publish.
- [ ] Write RUN_GAME with prerequisites/commands: Solo, Host default UDP24567, Join localhost or LAN address, WAN prerequisites private VPN/direct UDP forwarding; no NAT traversal promise. Explain host save location, reconnect profile, safe restart.
- [ ] Update README and PROGRESS, tests, current version, known limitations, actual commands, final commit if Git. Request player review; stop M0, propose detailed M1 plan only after acceptance. No fake future system stubs.

## Plan self-review
- Every M0 scope point appears T0–T6; QA F02/F03 via T2, F05/F09 T3–4, F07 T5, F10 T6; T1 UI manually.
- M1 inventory/economy/build explicitly excluded; M0 IDs/ownership/snapshot/save architecture supports them.
- API and test values consistent with TECH_SPEC. T2 position fixture moved closer than 3m (default scene spawn is slightly beyond).
- The actual implementation may choose helper files but must preserve core behavior and record any signature deviation. Deferred save/network concerns documented rather than pretending M0 is full release.
