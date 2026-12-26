# Search tiles a002

Kitsune FST, Dragonfly X and Dragonfly Spanner tiles on the fixed `-a002` packages. The a001 tiles still wrap the originals and still record their bugs. Syve had no bugs and keeps its a001 tile.

The random tests now include the shapes a001 had to leave out. Run against the original packages, all three tiles fail (the Spanner one does not finish).

| Tile | Comparisons | Mismatches | Old bugs seen | Result |
|---|---|---|---|---|
| st_00_kitsune_fst | 265,583 | 0 | 0 of 4 | all_ok |
| st_01_dragonfly_x | 32,741 | 0 | 0 of 2 | all_ok |
| st_02_dragonfly_spanner | 10,193 | 0 | 0 of 2 | all_ok |

Build all: `powershell -File build-all-search-tiles.ps1`. Status: proposed, HOLD. AI-only review. Not registered.
