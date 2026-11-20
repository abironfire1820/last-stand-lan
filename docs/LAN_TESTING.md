# LAN testing guide

The game is LAN-only: no internet servers, no accounts. All phones must be able to
reach each other directly.

## Option A — same Wi-Fi router

1. Connect every phone to the **same** Wi-Fi SSID (2.4 GHz is usually more reliable
   for older phones; 5 GHz is fine if all devices support it).
2. Start the game on the host phone, then on the others.
3. Players should appear in the invite panel within ~4 seconds and rooms in the
   Room panel.
4. If nobody appears, the router is probably blocking device-to-device traffic.

### Symptom: router blocks device-to-device traffic (client isolation)

Many guest networks and some ISP routers enable "AP isolation" / "client isolation".
Devices can reach the internet but not each other. Move to Option B — it always works
because the hotspot owner is the host. As a stopgap, the invite panel accepts a
**manual IP**: type the host's address and the discovery port to send presence
directly.

## Option B — phone hotspot (recommended fallback)

1. On the host phone: enable **Portable hotspot**.
2. Connect the other phones to that hotspot's Wi-Fi.
3. Start the game on the host first, then the others.

Notes:

- Mobile data can stay off; the hotspot still provides a local network.
- Hotspots may drop clients that idle too long. Keep the game in the foreground and
  enable "keep screen awake" (the setting exists in `Network`).
- Host battery drain is highest; the host phone should be charging.

## Ports

| Purpose | Port | Transport |
|---|---|---|
| Discovery broadcasts | 45871 (default, configurable) | UDP broadcast + unicast retries |
| Match session | discovery port + 1 (chosen at room creation) | UDP (ENet) |

Android permissions required at export: `INTERNET`, `ACCESS_NETWORK_STATE`,
`ACCESS_WIFI_STATE`, `CHANGE_WIFI_MULTICAST_STATE`. Some devices additionally need a
`MulticastLock`; no plugin is bundled, so if broadcast discovery fails on a device
use the manual-IP fallback and report the model. This is **not yet verified on real
hardware**.

## What is already automated

`Tests/net_tests.tscn` runs, in one headless process:

- two `LanPresence` nodes on 127.0.0.1 (ports 47201/47202 and 47221/47222) exchanging
  real UDP presence, invites, replies, party notices and room notices;
- a stale peer expiring after its 4 s timeout;
- a real ENet server + client (port 47111) with 120 ms simulated latency and 3-5 %
  packet loss: welcome, prediction, fire input, death/respawn, score and match-end
  replication;
- the room flow: join, accept, team move, kick, start notice and match config.

That proves the protocol, not Wi-Fi behaviour. The following still need two or more
real phones:

1. Discovery on a router **and** on a hotspot (watch for client isolation).
2. Invite → accept → party roster on every phone; leader kick and leader leave.
3. Room create/list/join, uneven teams, bots, friendly fire, start.
4. Full match: movement/prediction feel, hit registration, respawns, result screen.
5. Host leaves mid-match → every client returns to the lobby with the message.
6. Host phone at capacity → joins are refused with a clear warning, no auto-kick.

## Status

Discovery, invites, party, rooms and networked matches are implemented and covered
by the loopback suite. Real-device Wi-Fi/hotspot testing is **pending**: this
environment has no second device, no Android SDK and no Wi-Fi adapter it can use.
