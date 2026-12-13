# Installation

Use a compatible Palworld UE4SS native-loader installation; do not run duplicate importer instances. The Lua source is mod/PalPlayerModels; no native diagnostic host is needed.

Install Python 3.11+ and requirements.txt for development. `python tools/build-release.py` creates dist/PalPlayerModels. For an isolated Windows runtime, run tools/prepare-portable-python.py first; retain all dependency licenses when redistributing it.

Copy the built folder into UE4SS Mods. State lives under `%LOCALAPPDATA%/PalPlayerModels`. The helper discovers Workshop through PalModSettings.ini or Steam. Local packs go under `%LOCALAPPDATA%/PalPlayerModels/models/packs/`. Use Pause > Options > Player Models; F9 restores the original appearance. Close the game before changing installations. Building does not install files or alter Steam subscriptions.
