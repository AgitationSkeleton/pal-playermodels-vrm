# Pal Player Models

Experimental VRM 0/1 and self-contained skinned GLB player models for Windows Palworld, using UE4SS Lua and a bounded Python preparation helper.

- Player Models below Link Discord in the pause menu, live switching and rendered portraits.
- Source-length FK and dual-quaternion skinning, optional source sizing and default-hidden original clothing.
- Data-only local/Workshop packs, authored expression-image contexts and an optional authenticated shared-cache appearance relay.

CPU skinning and procedural meshes are experimental. Full MToon, spring physics, 3D facial morphs, automatic multiplayer asset transfer and real two-client validation are unfinished. Performance and attachment compatibility vary.

## Development

    python -m pip install -e .
    python -m unittest discover -s tests
    python tools/make-demo.py

See docs/install.md, docs/pack-format.md and docs/multiplayer.md. Source and synthetic tests only: no game assets, loader binaries, private runtime data or bundled dependencies.

Related: https://github.com/AgitationSkeleton/8tv-palworld-models and https://github.com/AgitationSkeleton/votv-to-pal . Software is MIT-licensed; dependencies retain their licenses.
