# Pack format

A folder contains pal-playermodels.json and self-contained GLB/VRM files:

    {"schemaVersion":1,"name":"Example","models":[{"id":"example","name":"Example","file":"models/example.glb"}]}

Paths stay within the pack. Up to 32 entries are accepted; runtime budgets include 20,000 prepared vertices, bounded image data and 32 sections. Pack data cannot load scripts, external resources or cooked binaries.

VRM supplies humanoid metadata. GLB may declare extras.palPlayerModels.humanoid node indices. poseProfile selects humanoid, mechanical or carton; faceOverlays maps materials/contexts to embedded images. influenceRemap and bounded rigidRegions adapt authored weights. Generated caches survive pack removal.

Create packs with tools/package-model.py. Retain applicable asset permissions and attribution.
