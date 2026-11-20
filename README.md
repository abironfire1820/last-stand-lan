# Last Stand LAN

Original low-end **Android LAN Team Deathmatch** shooter. Two teams, first to
**40 kills**, no timer, no accounts, no internet — just phones on the same Wi-Fi
or one phone's hotspot.

Built with **Godot 4.3 / GDScript**, Compatibility (OpenGL ES 3) renderer.

Current build: **0.3.0-m10** (see [PLAN.md](PLAN.md)). You can move, sprint,
crouch, jump, switch TPP/FPP, aim down sights, fire/reload six data-driven
weapons, throw cooked frag grenades, fight Medium bots, discover players on the
LAN, form a party, host or join a room, play a host-authoritative networked match
with prediction and lag compensation, edit the HUD, and see a result screen with
per-player stats and MVP. The build also ships its own synthesized sound bank,
blob character shadows, a cached arena navmesh and a first-match tutorial banner.

## Requirements

- Godot **4.3** (standard build; `--headless` supported)
- For Android export: Android SDK + JDK through Godot's export settings
- Target device: Android 8+, ~2 GB RAM

## Run

```bash
godot --path .
```

Desktop fallback controls (touch is the primary input):

| Action | Key |
|---|---|
| Move | W A S D |
| Jump / crouch | Space / Ctrl |
| Reload | R |
| Throw grenade | G |
| Toggle TPP/FPP | V |
| Pause | Esc |

All touch buttons (fire, ADS, jump, crouch, reload, swap, grenade, sprint, pause)
are visible and clickable with a mouse, so the whole loop can be exercised on desktop.

## Tests

```bash
# Pure logic: names, weapons, damage, grenade blast, aim assist, bot tuning,
# HUD layouts, wire codec, lag comp, room rules, capacity math
godot --headless --path . --script res://Tests/run_tests.gd

# Network: real UDP loopback presence/party/room notices + real ENet host and
# client with simulated 120 ms latency / 3-5 % loss, full match replication
godot --headless --path . res://Tests/net_tests.tscn

# Scene smoke test: lobby (incl. room panel), match with bots, navmesh bake and
# cache hit, bot fire, hitscan kill, bot respawn, grenade blast, SFX bank,
# blob shadow, tutorial overlay
godot --headless --path . res://Tests/smoke_scenes.tscn
```

All three print `0 failures` and exit 0 when green. Headless runs use Godot's dummy
renderer, so they prove logic, replication and scene construction — **not** frame
rate, draw calls or touch behaviour on a phone.

## Project layout

```
App/        Bootstrap, scene flow, splash, game config
Lobby/      Lobby UI, 8-seat 3D party table, invite panel, room panel
Match/      Match controller (offline/host/client), procedural arena, navigation bake
Character/  Player, Medium bot FSM, camera rig, shared low-poly character visual
Combat/     Weapon data/runtime, grenade, aim assist, damage model, pooled FX
HUD/        In-match HUD, touch controls, HUD layouts store and editor
Settings/   Settings store + application
Profile/    Profile store and name rules
Net/        LAN presence/protocol, party, ENet session, codec, lag comp, room rules,
            capacity monitor/model
UI/         Profile/inventory panel, loadout panel, settings panel, UI kit
Data/       weapons, grenades, aim assist, bots, network, capacity, HUD layouts,
            avatars, outfits, maps
Tests/      Headless logic, network and scene smoke suites
```

## Data-driven tuning

All balance numbers live in `Data/`:

- `weapons.json` — the 6 weapons, reload/fire behaviour, recoil patterns, loadouts
- `grenades.json` — frag cook/fuse, blast radii, self-damage multiplier, carry count
- `aim_assist.json` — radius, slowdown, cone, snap speed
- `bots_medium.json` — reaction, aim error, FOV, bursts, retreat, hearing
- `network.json` — discovery port, heartbeat, invite timeout, snapshot/input Hz,
  interpolation, lag-comp window, slot hold
- `hud_layouts.json` — element ids, defaults, safe margins, presets
- `capacity.json` — host capacity cost model and thresholds
- `avatars.json`, `outfits.json`, `maps.json` — cosmetics and map metadata

## LAN testing

See [docs/LAN_TESTING.md](docs/LAN_TESTING.md) for the same-Wi-Fi vs hotspot
procedure, the router client-isolation symptom and the manual-IP fallback.

## Status and known gaps

- Frame rate / RAM / APK size targets are **unverified** — no low-end Android
  device or Android SDK in the build environment.
- LAN discovery, invites, rooms and networked matches are verified on **UDP/ENet
  loopback**, not on real Wi-Fi or a hotspot; router client isolation and Android
  multicast locks still need device testing.
- Grenade feel, aim assist feel, HUD drag/resize and bot balance are verified
  headless/logically only.
- The HUD editor omits the "fire-mode toggle" element because fire modes are fixed
  per weapon in the data files.
- Built-in sounds are not present yet; audio buses and volume settings are wired.
- M10 (audio, tutorial, blob shadows, navmesh cache, APK trim) is pending.
