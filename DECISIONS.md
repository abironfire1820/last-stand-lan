# Decisions

Defaults marked "decided" in `LAN_TDM_GAME_BLUEPRINT.md` section 16 are applied
as given. Anything added here is a project-level decision taken while building,
so the work never stalls on an open question.

## Locked by the blueprint

| # | Decision | Value |
|---|---|---|
| 1 | Engine | Godot 4.x (4.3 used for this work), GDScript |
| 2 | Room size | Flexible split, total decided by host-phone capacity (section 8.5); only protocol ceiling is 32 peer IDs |
| 3 | Normal TDM teams | Party (1-4 humans, >4 blocked) on Blue, bots on Red |
| 4 | Match end | First team to **40 kills**, **no timer anywhere** |
| 5 | Friendly fire | Off by default (host toggle in room, not in v1 UI yet) |
| 6 | Respawn | 3 s delay, 2 s spawn protection, cancelled on firing |
| 7 | Room host | Host also plays |
| 8 | Voice chat | Not in v1 |
| 9 | Cosmetics | Free built-in only, no shop/currency |
| 10 | Minimum target | Android 8+, ~2 GB RAM, Cortex-A53 class |
| 11 | Renderer | Compatibility (OpenGL ES 3) by default |

## Decisions taken during implementation

| Decision | Choice | Why |
|---|---|---|
| Project name | "Last Stand LAN" (working title) | Original, not tied to any existing IP |
| Profile id | 16 random bytes hex from `Crypto` | Stable per install, LAN-unique without accounts |
| UI construction | UI built in code via `UI/ui_kit.gd` | No theme/art assets yet; keeps M1 reviewable and diff-friendly |
| Save format | `user://profile.json`, `settings.json` | Blueprint 12; JSON is trivial to inspect on device |
| Data files | `res://Data/*.json`, read with `FileAccess` | Data-driven tuning; Android export must include `Data/*.json` (see export preset include filter) |
| Stats ownership | Match controller tracks score/kills/damage | Single source of truth now, becomes host-authoritative in M6 |
| Bots (M3) | Medium FSM bots on the Red team, 4 per match from match config | Replaces the M1 practice targets; Normal TDM is human vs bots per blueprint |
| Bot perception | FOV + line-of-sight raycast, 10 Hz think tick, reaction/aim-turn from data | Cheap enough for a 30 FPS phone budget; all numbers tunable in `bots_medium.json` |
| Bot navigation | NavigationMesh baked at match start from scene geometry, direct-steering fallback | Map is procedural, so there is no authored navmesh; fallback keeps bots moving if a bake fails |
| Grenade | RigidBody3D with fuse, radial damage with linear falloff and LOS check | Reuses the shared `apply_damage` path so bots and future clients see one damage rule |
| Grenade ammo | 2 per life, refilled on respawn | Blueprint 4.4 keeps combat self-contained, no looting or pickups |
| Loadout | Preset selection (4 presets) saved in `settings.json` | Blueprint asks for a loadout screen; presets keep primary/sidearm pairings valid |
| Aim assist | Slowdown + small fire snap, only on visible enemies, setting-gated | Touch aiming needs help without wall-hack information; all knobs in `aim_assist.json` |
| Grenade cook | Fuse counts from cook start; overcooking explodes in hand | Gives a risk/reward throw; the host resolves the explosion for clients |
| Bot teammates | Normal TDM fills Blue up to the party size with bots | Blue must not start a human vs bot match outnumbered by design |
| HUD layouts | Three slots in `user://hud_layouts.json`, normalized coordinates | Survives restarts and aspect-ratio changes; captured layout is clamped into the safe area |
| LAN discovery retries | Presence every 1 s plus 3 unicast copies for invites/notices, message-id dedupe | Broadcast is lossy on Wi-Fi; dedupe keeps retries harmless |
| Netcode transport | Raw `ENetMultiplayerPeer` polled by `NetSession`, no SceneTree MultiplayerAPI | Several sessions can run in one headless process; one code path for host/client tests |
| Snapshots | 18 Hz, quantized binary, unreliable; 30 Hz inputs | Fits the per-client bandwidth budget on a low-end phone |
| Room teams | Any human/bot split, at least one entity per team, capacity from host phone | Matches the blueprint's flexible rooms and never hard-codes a player count |
| Room start | Host broadcasts a start notice, clients build the client config themselves | One authoritative roster/team map, no per-client drift before the match |
| Shadows | Directional shadows disabled, flat lighting, one blob quad per character | Low-end default per section 1/13; the blob shadow is far cheaper than a shadow map |
| Audio assets | SFX synthesized by `Tools/gen_sfx.py` into WAV, imported as QOA | Original assets, reproducible, no licensing; QOA cuts the bank to 43.5 KB at negligible decode cost |
| Audio playback | Fixed pools (16 positional + 6 UI), round-robin, per-sound min gap and pitch jitter | No node allocation while firing on a low-end phone, and repeated shots do not stack into clipping |
| Networked gunfire audio | Host broadcasts an unreliable `shot` event (entity id + weapon) and resolves remote shots locally | Shots are frequent and loss-tolerant; reliable events would queue up on a bad link. The host copy also feeds bot hearing |
| Blob shadow | Shared `QuadMesh` + `GradientTexture2D`, per-instance material, ground raycast at 12.5 Hz | One draw call per character, no per-frame allocation, follows slopes and jumps, respects the settings toggle |
| Navmesh cache | `user://navcache/<map>_g<geometry>_n<version>.res`, rebuilt when either version changes | The procedural bake costs ~20 ms at spawn; the cache removes it on later matches without risking stale geometry |
| Tutorial | Four one-line hints driven by a pure state machine, persisted in `settings.json` | Teaches touch basics without a modal or a timer; host/client matches skip it |
| Export trim | Exclude tests/tools/docs/markdown, QOA audio, ETC2/ASTC, binary script tokens | Keeps the APK focused on runtime resources; actual APK size still needs an SDK export |
| Physics tick | 30 Hz | Matches the simulation tick target in section 8.2 |
| ADS | Hold by default, toggle available in settings | Blueprint 10 lists both; hold is the PUBG-like default |
| Perspective | TPP default, FPP toggle from HUD | Blueprint 5 |
| Ammo | Refill on respawn, generous reserve | Blueprint 4.4 (no looting) |
| Kill limit | `40`, from match config/`Game.KILL_LIMIT` | Never a timer |
| Match end when player leaves | Leaving via pause returns to lobby and unpauses | Full "every human left" handling arrives with netcode (M6) |
| Host capacity probe | `Net/capacity_monitor.gd` runs in the lobby and in the match host; capacity limits room joins and never auto-kicks | Capacity follows the host phone, as blueprint 8.5 requires |
