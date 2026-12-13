# Multiplayer behavior and setup

Multiplayer appearances are experimental. No real two-client Palworld session has been verified. Automated relay and mocked engine tests cannot confirm current game reflection, remote animation, equipment, expressions, or performance.

Palworld replicates gameplay and animated player actors. Each modded client renders its own cosmetic replacement on those actors. The optional authenticated HTTPS relay exchanges model hashes only. It does not replicate meshes, install models, or inject gameplay RPCs. Each participant needs the core mod and exactly matching model files in their local cache. Unmodded clients retain normal appearances. A game server does not need this cosmetic renderer; the appearance relay is a separate service.

UE documents that PlayerState replicates to clients and remote owning controllers may be absent. Remote discovery therefore uses pawn PlayerState, rather than depending on remote PlayerControllers. The local identity bridge reads the local controller's PlayerState even while its pawn is absent, which accommodates death and respawn. Local rendering prefers the real player character when mount possession changes the controller pawn.

## Preferred identity mode

Palworld's reflected PlayerUId is read as a 128-bit GUID. Its representation and availability on remote clients still need confirmation in the current game. GUID mode fails closed if that identity is missing or ambiguous. It never silently downgrades to numeric matching.

While in a world, local-player.txt and local-uid.txt in the private runtime directory contain your current numeric ID and GUID. Have each participant privately provide their own GUID to the relay operator. Do not publish these runtime files. Create a private bindings.json mapping distinct credential slots to GUID strings, for example:

```json
{"1":"11111111111111111111111111111111","2":"22222222222222222222222222222222"}
```

These are synthetic examples. Slots are host-assigned labels in GUID mode, not the game's current numeric IDs.

```console
python tools/multiplayer.py setup --players 1 2 --hostname relay.example.com --uid-bindings bindings.json
python tools/multiplayer.py serve --bind 0.0.0.0
```

Setup needs OpenSSL on PATH or standard Git for Windows. It creates private per-player client directories under runtime/multiplayer. Privately give each participant only their own network.json and relay-cert.pem, and place those two files in that client's active RuntimeRoot. Keep the relay private key exclusively on the relay host. Use a reachable endpoint and allow its configured TCP port. The default serve binding is localhost; an explicit external binding is needed for other machines. Do not disable TLS verification. Preserve registry-state.json when restarting the same relay session so revision checks survive restarts. Setup deliberately refuses to overwrite an existing session.

The relay binds each credential to a host-approved GUID. Clients resolve that GUID to the live replicated numeric ID. Reconnects can change numeric IDs without changing credentials. Host approval protects against accidental identity claims; this is not a cryptographic attestation of a player's Steam account or game-server membership. Use a separate relay session for each game group/world; do not reuse one across unrelated worlds.

Without --uid-bindings, setup retains numeric compatibility mode: --players must be actual current game PlayerIds. Numeric IDs may change or be reused after reconnects. Rebind credentials for changed IDs; this mode cannot provide the identity guarantees of GUID mode.

## Recovery and limits

The bridge publishes a once-per-second roster and a local identity context. The helper polls independently of rendering. TLS handshakes run in bounded relay workers, so one unfinished handshake cannot block other accepts. Helper startup detects changes to imported networking modules and restarts the old worker when needed. Context changes invalidate old leases. Heartbeats and rosters expire after 15 seconds. Successful synchronization issues a 10-second lease scoped to the identity context and authorized peer IDs. The renderer checks the lease and any bound GUID before applying an appearance. A dead helper cannot leave peer selections active indefinitely.

Transient transport outages preserve an existing lease for at most its original lifetime; they never renew it. Authentication and TLS trust errors, malformed snapshots, identity mismatches, expired heartbeats, and context changes clear managed appearances immediately. Before publishing a slow response, the helper rechecks configuration, heartbeat freshness, roster contents, and the acknowledged local selection. Outage grace requires the same live state to remain valid. Missing cached models leave the normal appearance visible and recover on later successful polling. Failed renderer attachment/update attempts retry after five seconds. The existing avatar cap favors the local player and limits remote rendering cost.

```console
python tools/multiplayer.py status --runtime runtime
```

This reports connection state, heartbeat freshness, missing-model counts, and lease validity without tokens, GUIDs, player names, or endpoint addresses. Paths are relative to the directory where you run the command. The installed copy of this tool is under Service/tools; pass the actual RuntimeRoot when inspecting an installed mod.

## World and object lifecycle

The identity context includes the owning world and PlayerState object identity. A world change invalidates the previous lease even when seamless travel preserves the PlayerState. When the local world is available through the documented UE4SS GetWorld API, roster and pawn discovery exclude other worlds and actors whose world cannot be resolved. A controller whose UPlayer now references a replacement controller is ignored. A known controller/PlayerState world mismatch suppresses the heartbeat until the transition settles.

World queries are protected against unavailable APIs. If the local world cannot be resolved, the prior compatibility discovery remains available; world isolation is not guaranteed in that fallback. Actual runtime world resolution still needs confirmation in the game. Object names alone are not treated as proof that an existing renderer remains bound to the current pawn: a changed pawn or Mesh component rebuilds the presentation and restores the old component state through normal cleanup.

Mocked engine tests cover persisted PlayerState travel, stale-world roster/pawn exclusion, transitional world mismatches, retired controller ownership, same-name pawn replacement, and mesh replacement. These are regression checks, not evidence that multiplayer travel has been exercised inside Palworld.

References: [UE4SS UObject GetWorld and pointer equality](https://docs.ue4ss.com/v4.0.0/lua-api/classes/uobject.html), [Epic UPlayer ownership](https://dev.epicgames.com/documentation/en-us/unreal-engine/API/Runtime/Engine/Engine/UPlayer?application_version=5.5), and [Epic multiplayer travel](https://dev.epicgames.com/documentation/en-us/unreal-engine/travelling-in-multiplayer-in-unreal-engine).

## Validation still required

Automated tests cover two HTTPS clients, certificate/authentication failures, model switching and withdrawal, missing assets, stable identity mapping across changed numeric IDs, replay protection, helper restart cleanup, transient outages, heartbeat expiry, in-flight configuration/roster changes, rejected selection acknowledgements, stalled TLS handshakes, real TLS hostname rejection, and mocked engine discovery/lease enforcement including remote actor removal and recreation. They do not replace an in-game test.

When two clients are available, verify listen-host and dedicated-server play; join/rejoin, death/respawn and travel; model changes in both directions; leaving the server; mismatched/missing models; relay interruption; clothing and held items; expressions and remote animation; and performance near the avatar cap. A separate Steam account/client is required for meaningful game-network validation.

Sources: [Epic PlayerState reference](https://dev.epicgames.com/documentation/en-us/unreal-engine/API/Runtime/Engine/GameFramework/APlayerState?application_version=5.5), [Epic multiplayer travel](https://dev.epicgames.com/documentation/en-us/unreal-engine/travelling-in-multiplayer-in-unreal-engine), [Palworld UE4SS hook guidance](https://pwmodding.wiki/docs/developers/ue4ss-modding/lua-mods/ue4ss-functions), [UE4SS Lua API](https://docs.ue4ss.com/release/lua-api.html). Documentation supports the design; current Palworld reflection and multiplayer rendering remain unverified.

Additional sources: [Python threaded HTTP server behavior](https://docs.python.org/3.12/library/http.server.html), [Epic actor relevancy and priority](https://dev.epicgames.com/documentation/en-us/unreal-engine/actor-relevancy-and-priority-in-unreal-engine?application_version=5.2). Remote actors may be absent from a client; the renderer must release and recreate their cosmetic components as those actors disappear and return.
