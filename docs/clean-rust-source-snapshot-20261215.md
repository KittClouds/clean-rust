# Source snapshot · 2026-12-15

This branch collects the local clean-rust work and source-only imports of the ORRÆA native workspace, ORRÆNIX R11 v02 and ORRÆNIX Loom.

The snapshot is based on the published `incremental-fst-2026-12-05` ancestor (`aeb190211a56f5e214672e559cd3f679ba56d631`). The original local clean-rust HEAD was `42842fca3cd3be556bb798a579b81195fbc4e8b5`. Its full commit history remains on the original local branch. The snapshot avoids transferring that history's model and binary objects.

Imported workspaces under `systems/` include per-file source inventories. The ORRÆA import covers the native Rust workspace, Phoenix native sources and documentation. The ORRÆNIX R11 v02 and Loom imports preserve their workspace layouts. The existing repository copies of Kammi Link and Live Library remain under `program-infrastructure/`.

Models, compiled outputs, dependency caches, scratch media, large generated data, nested prior-attempt copies and credential-shaped material are excluded. A credential-shaped test literal in the Kammi MCP test was replaced with an explicitly synthetic fixture. The source imports are working-tree snapshots and may include uncommitted changes. Full local artifacts remain on disk.

This is a source and evidence publication. No build or scientific qualification is implied by the snapshot.
