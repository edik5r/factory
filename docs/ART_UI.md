# Art direction and UX — original style

## Look
First-person stylized industrial 3D: geometric meshes with modest bevel (not a voxel world), smooth clean material surfaces, readable shapes and labels, warm workbench light versus cool server hall. Use original fictional equipment and silhouettes; no traced screenshots, exact commercial product or game UI, logos, meshes or textures. No photorealistic assets required. Start with primitives, later replace while preserving collision and port anchors.

Palette (proposed): warm concrete #D2C9BC, graphite #323B43, industrial blue #526B80, dark enamel #19252E, teal #2DBCA6 (active/normal), amber #E4A54B (warning), red #D95757 (fault). Physical cables use shape/labels as well as color: power thick ribbed, network thin, coolant paired tubes. Status light + text, accessibility not color only.
- Garaж: wall panels, concrete floor, pegboard, static benches, shelves, delivery boxes, diffuse warm light.
- Server room: clean original racks, detachable side panels, distinct components, blue/green status lights, visible cable trays and vents. Use different architecture and layout from inspirations.
- Factory: readable input arrow, output port arrows, distinctive motor/press shapes, slight motion, audible machine hum. Industrial safety is aesthetic, not real instruction.
- Lighting: simple baked/static lights when feasible, limited dynamic shadow casting, emissive materials (do not depend on expensive post-processing), light quality options. Never force heavy shader features in M0.

## Asset pipeline
Godot built-in primitives for M0–M3 prototype; create original modular meshes via Blender (optional) or Godot. GLB/glTF, meters scale 1, Y up after import, origins logically anchored. Names lowercase_snake_case. Equipment mesh/collider separate from marker nodes for ports/interactions. Unique stable scene IDs reference catalog IDs. Prefer tileable 256–1024 textures, atlas for small labels, LOD for large repeated equipment only when profiling warrants. Keep source/license manifest `game/assets/ASSET_SOURCES.md` (author, origin URL if external, license, attribution, modifications). Use original or redistributable CC0/appropriately licensed assets; no ripped games.
- Model budget proposal: early small components 100–800 triangles; machine/rack 1–8k depending distance. Batch repeated objects; stick to simple geometry.
- SFX: 3D positional hum/fan loops, click, delivery/interaction; volume sliders, master/music/SFX. Original/rights-cleared assets.

## Camera and control
WASD move, mouse look, Shift sprint (no stamina for now), Space jump, E interact, Esc menu, Tab inventory, 1–6 hotbar, B build, R rotate, Q cancel/close, F inspect. M0 implements WASD, look, Shift, Space, E, Esc only; avoid inert UI. UI releases mouse, closing restores capture, no background movement through menu. FOV 75, selectable 60–100; sensitivity control default 0.0025 rad/pixel with actual units in code, inversion optional. Reach 3 m, build range 8 m. Camera no head bob by default (motion sensitivity).

## HUD
Default uncluttered first-person. Top-left small company balance and timeline; bottom hotbar; central interaction prompt appears contextually; alerts edge panel (click for diagnostics). No fake buttons or empty panels before implemented. Use original industrial dashboard with typography readable 1080p and scaled: default body >=16px, headings 22–26px; UI scale 85–150% target M8.
- Main menu: New Company (solo), Host (port), Join (address/port/name), Continue (save slot), Settings, Exit. M0 only functional controls, settings only actual ones.
- Build: category browser, item cards with cost and footprint, ghost, placement reason, rotate cancel hints. Show actual affordability.
- Workbench: large 3D/slot view with arrows and labels, right inspect panel: compatibility, benchmark, power estimate, bill of materials, condition, test/run. Drag-drop and keyboard fallback.
- Terminal: buy list with stock, prices, order, delivery crate status; contracts board (requirements, reward, remaining work, blockers); research tree (cost, prereq).
- Server panel: bars CPU/GPU/RAM/storage/network/power/temperature, explicit limiting reason and throughput, revenue vs energy, start/stop/assign.
- Power overlay: graph or topological port tracing, tier/bottleneck, delivered vs requested, loss/backup.
- Factory panel: buffer counts, recipe, duration, power, product quality, pause/blocked reason.
- Economy: ledger, metrics windows, income vs expense, balance, commitments.
- Co-op: peer status, ping, owner if workbench locked, friend name above avatar (hide at distance); network errors with retry. Both have same UI affordances, actions validated by host.
All text translatable (RU/EN dictionaries). Numbers localizable, units explicit. Interaction tooltips state actions and consequences, confirmation for irreversible removal/reset, no compulsory lengthy tutorials.

## Visual QA
At 1920×1080 and 1280×720, inspect main menu, pause, inventory, workbench, diagnostics, build preview, 2-player avatars, long Russian labels; no overlap/clipping, labels visible on both light/dark surfaces. Check keyboard interaction, focus, ESC, closed UI mouse lock, errors and color-independent warnings. Record screenshots of actual game per milestone, not concept art.
