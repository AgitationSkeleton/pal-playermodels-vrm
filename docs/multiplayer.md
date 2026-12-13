# Optional appearance relay

Palworld handles gameplay replication. The relay exchanges authenticated player-to-model hashes, not meshes or game commands. Modded clients need matching local models; stock clients keep normal appearances.

`python tools/multiplayer.py setup --players 1 2 --hostname localhost` creates a local test session and per-player TLS credentials. Use actual authenticated player identifiers for a real session. `python tools/multiplayer.py serve` starts the relay. Setup requires OpenSSL on PATH or standard Git for Windows.

Give each player only their own client directory privately. Keep network.json, keys, certificates, tokens and runtime directories out of repositories. Use a reachable HTTPS endpoint and explicit certificate trust; retain identity/TLS checks. Local transport tests pass; real two-client game validation is pending.
