# Plan

Build order is fixed by the blueprint (section 14): M1 → M10, each milestone
verified before moving on. This file tracks what actually exists.

Legend: **done (tested)** · **done (not tested on real device)** · **in progress** ·
**pending** · **blocked: reason**

Automated evidence for the latest build:

- Logic suite: `godot --headless --path . --script res://Tests/run_tests.gd` → **194 checks, 0 failures**
- Network suite: `godot --headless --path . res://Tests/net_tests.tscn` → **0 failures**
  (real UDP loopback + real ENet host/client with simulated 120 ms latency and 3-5 % loss)
- Scene smoke test: `godot --headless --path . res://Tests/smoke_scenes.tscn` → **0 failures**
  (now also covers the SFX bank, blob shadows, navmesh cache round-trip and tutorial overlay)

Headless runs use the dummy renderer, so they prove logic, replication and scene
construction — **not** frame rate, draw calls, touch feel or real Wi-Fi behaviour.

## M1 — Core feel (offline)

| Item | Status |
|---|---|
| Project scaffold, autoloads, JSON persistence | done (tested) |
| Touch controls: joystick, look pad, fire/ADS/jump/crouch/reload/swap/sprint/pause | done (not tested on real device) |
| Walk, sprint, crouch, jump | done (tested) |
| TPP default + FPP toggle | done (tested) |
| Weapon fire / ADS / reload / recoil (6 data-driven weapons, 3 slots incl. sidearm) | done (tested) |
| Test map (80×80 m, three lanes, symmetric cover, team spawns) | done (tested) |
| Stable 30 FPS on a real low-end device | **blocked: no Android device or SDK here** |
| HUD readouts, crosshair, hit marker, kill feed | done (tested) |

## M2 — Combat set

| Item | Status |
|---|---|
| 6 weapons + switching + data schema | done (tested) |
| Hitscan damage, hit zones, falloff, headshots | done (tested) |
| Health + delayed regen | done (tested) |
| Respawn (3 s + 2 s protection, cancelled on fire) | done (tested) |
| Frag grenade (cook, arc, bounce, LOS blast, 2 carried, refill) | done (tested) |
| Loadout selection screen (4 presets with live stats) | done (tested) |

## M3 — Bots

| Item | Status |
|---|---|
| Runtime-baked NavigationMesh for the procedural arena, cached in `user://navcache` | done (tested, headless bake + cache round-trip) |
| Medium bot FSM: hunt/engage/strafe/cover/reload/retreat/dead | done (tested) |
| FOV + raycast LOS perception, action-based hearing (shot/footstep/sprint) | done (tested) |
| Reaction delay, turn-rate aim, distance/accuracy spread, bursts, reload | done (tested) |
| Bot grenades, target selection throttled at 10 Hz, per-bot AI cost EMA | done (tested) |
| Normal TDM: party on Blue (+bot teammates), Red bots, first to 40 | done (tested) |
| Bot navigation quality and CPU cost on a low-end phone | **blocked: no Android device** |

Measured headless: **0.02–0.05 ms per bot** AI cost in the smoke/network matches.

## M4 — Profile & cosmetics

Name (3-16 chars, uniqueness helper), avatar grid (12), skin tone, 10 outfits, local save:
**done (tested)**. 3D preview in the lobby party table: **done (tested)**.

## M5 — LAN presence & party

| Item | Status |
|---|---|
| UDP presence broadcast every 1 s, 4 s timeout, stale pruning | done (tested over loopback) |
| Presence record `{playerId, name, avatarId, appearance, state, partyId, room, port}` | done (tested) |
| Invite panel rows with + button, disabled while in party/match/full | done (tested) |
| Invite popup Accept/Decline with 15 s timeout | done (tested) |
| 8-seat party, leader kick, leader transfer on leave, party state sync | done (tested) |
| Manual IP fallback when broadcast is blocked | done (tested) |
| Real router/hotspot discovery, multicast lock | **blocked: no second device / Android SDK** |

## M6 — Networked match

| Item | Status |
|---|---|
| ENet listen server, reliable events + unreliable 18 Hz snapshots, 30 Hz inputs | done (tested) |
| Quantized binary snapshot/input codec | done (tested) |
| Client prediction + reconciliation, 100 ms interpolation for proxies | done (tested; 0.10–0.22 m drift at 120 ms simulated latency) |
| Host hit validation with 200 ms hitbox history (lag compensation) | done (tested at 120 ms simulated latency) |
| Replicated players, bots, grenades, score, kills, respawns, match end + stats | done (tested) |
| Capacity probe + live warnings, never auto-kicks humans | done (tested; capacity math + monitor) |
| Disconnect: 30 s slot hold for rejoin; host drop returns clients to lobby | done (tested for notice; host-drop return exercised only in code) |
| Real two-phone match, Wi-Fi latency/loss, 3+ peers | **blocked: no devices** |

Bandwidth check: 12-entity snapshots at 18 Hz stay under the 15 kB/s per-client budget.

## M7 — Room mode

| Item | Status |
|---|---|
| Room create, LAN room list, join request/accept/deny | done (tested over loopback) |
| Flexible Red/Blue sizes, one bot or human per team required to start | done (tested) |
| Host kick, move between teams, add/remove bots, balance with bots | done (tested) |
| Friendly fire toggle, capacity warnings block joins | done (tested) |
| Host start broadcasts the match config; clients join the host | done (tested for config/notice; not on real Wi-Fi) |
| Result screen stats/MVP computed by host and sent to all | done (tested) |

## M8 — Result screen

Kills/deaths/damage totals, MVP with damage tie-break, return to lobby/rematch:
**done (tested)** for offline, host and client matches.

## M9 — Settings & Custom HUD editor

| Item | Status |
|---|---|
| Settings tabs, instant apply, per-tab reset | done (tested) |
| HUD editor: drag/resize/opacity/grid/visibility/reset | done (not tested on real device) |
| 3 saved layouts in `user://hud_layouts.json`, survive restart | done (tested) |
| 2/3/4-finger presets, clamping on 16:9, 19.5:9, 4:3, ≥44 px touch targets | done (tested) |

Known gap: the editor does not expose a "fire-mode toggle" element because fire modes
are fixed per weapon in `Data/weapons.json`; every other blueprint element is present.

## M10 — Polish & optimization

| Item | Status |
|---|---|
| Synthesized SFX bank: 16 sounds (shots per weapon, reload, empty, hit, headshot, explosion, bounce, death, spawn, footstep, UI), pooled 3D/UI players, per-sound throttle and pitch jitter | done (tested headless; not listened to on a device) |
| Network gunfire audio: host relays every shot as an unreliable `shot` event; clients hear host, bot and other-client fire at the shooter's avatar | done (tested: host relayed client fire, client received host fire, net suite 0 failures) |
| Sound settings: Master / Music / SFX / UI buses applied instantly | done (bus routing tested by the settings path; no music track ships yet) |
| Blob shadows for the player and every bot, one shared quad + radial gradient, settings toggle, height fade | done (tested: node exists and is visible on flat ground; not viewed on a device) |
| Navmesh bake cache keyed by map id + geometry version, explicit invalidation, `user://navcache` | done (tested: 238 polys, 20.1 ms first bake, second build is a cache hit with identical polygons) |
| First-match tutorial hints (move 10 m → fire → ADS → grenade), skip button, saved in settings | done (tested: state machine + overlay builds with the first hint) |
| APK size trim: export excludes Tests/Tools/docs/markdown, QOA audio import, ETC2/ASTC texture import, binary script tokens | configured; **APK size not measured = blocked: no Android SDK** |
| Frame rate, RAM, draw calls, thermal soak on a phone | **blocked: no Android device** |
| Music / ambience | not shipped (no music assets; the Music bus is wired and ready) |

Measured here: imported SFX audio is **43.5 KB** (QOA) from 184.6 KB of generated WAV
source; the whole shipped resource payload (excluding tests, tools, docs and markdown)
is **≈379 KB**. The real APK also contains the Godot template and the ETC2 textures,
so its size still needs a device/export measurement.

Tutorial is intentionally minimal: four one-line hints in the top banner, no modal
blocking, skipped automatically for host/client matches and remembered in
`settings.json` (`display.tutorial_done`).

## A–G delivery summary

| Item | State | Main files | Evidence |
|---|---|---|---|
| A Grenade | done (tested) | `Combat/grenade*.gd`, `Combat/grenade_data.gd`, `Combat/explosion_fx.gd`, `Combat/trajectory_preview.gd`, `Data/grenades.json` | cook/fuse/arc/damage curve/self damage/wall LOS checks; smoke grenade kill |
| B Aim assist | done (not tested on real device) | `Combat/aim_assist.gd`, `Data/aim_assist.json`, `Character/player.gd`, `Character/player_camera.gd` | LOS rejection, disabled state, strength scaling, scripted hit-rate gain, live snap 4.41°→3.36° |
| C Bots | done (tested) | `Character/bot.gd`, `Match/match.gd`, `Data/bots_medium.json` | team counts 4/3, bot damage, kill/score, respawn, grenade kill, AI cost 0.02 ms/bot |
| D HUD editor | done (not tested on real device) | `HUD/hud_layouts.gd`, `HUD/hud_editor*.gd`, `Data/hud_layouts.json` | 3 slots, restart round-trip, clamping, 44 px, presets, reset |
| E LAN discovery/invite | done (tested over loopback) | `Net/lan_presence.gd`, `Net/lan_protocol.gd`, `Net/party_state.gd`, `Lobby/invite_*.gd` | discovery, expiry, invite/accept/decline/timeout, full party, leader leave, manual IP |
| F Netcode | done (tested over loopback) | `Net/net_session.gd`, `Net/net_protocol.gd`, `Net/lag_comp.gd`, `Net/capacity_monitor.gd`, `Match/match.gd` | real ENet host+client, prediction drift 0.10 m @120 ms, fire/death/respawn/score/end sync |
| G Room mode | done (tested over loopback) | `Net/room_state.gd`, `Lobby/room_panel.gd`, `Lobby/lobby.gd`, `App/game.gd` | uneven teams, empty-team start block, kick/move replication, capacity, room config |

## Manual checks that still need devices

1. Two or more Android phones on one Wi-Fi: discovery, invite, party, room list, join,
   start, full match; then repeat on a phone hotspot.
2. Grenade cook/throw feel, blast size and self-damage on touch.
3. Aim assist feel and the strength slider on touch (never through walls or on teammates).
4. HUD editor drag/resize on a notched phone; all layouts visible at 30 FPS.
5. Host drop mid-match returns every client to the lobby with the message.
6. Capacity warnings on a real low-end host phone; confirm no human is auto-kicked.
7. Frame rate, RAM, draw calls, APK size, thermal soak.
8. Sound mix: weapon/grenade loudness balance, hits and headshot ticks, footstep level,
   UI clicks; confirm the SFX/UI sliders and mute behave on device speakers.
9. Blob shadows under players/bots: no z-fighting on slopes, no visible popping while
   jumping, and the off switch in Settings → Graphics.
10. Navmesh cache: second launch of the same map should skip the ~20 ms bake; bumping
    `TestMap.GEOMETRY_VERSION` or `NavSetup.CACHE_VERSION` must rebuild it.
11. Tutorial banner: readable on a notched phone in both TPP and FPP, Skip is reachable,
    and it never appears again after finishing.

## Immediate next steps

1. Run the manual checklist on two reference low-end Android phones (play, audio,
   shadows, tutorial, host drop, capacity).
2. Tune bot accuracy, grenade blast, aim-assist strength and the SFX mix from those
   sessions.
3. Measure the exported APK/AAB size and confirm the export excludes; decide whether
   a music track is worth the extra size.
