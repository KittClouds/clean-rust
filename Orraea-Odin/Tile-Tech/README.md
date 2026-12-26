# Tile-Tech — Centralized Non-Destructive Odin Tile Hub

Centralized directory-junction hub for all **Orraea-Odin** tiles from `glasswing-tempest` onward, keeping every original directory untouched so relative `import` paths, `build*.ps1` scripts, sealed donor SHA-256 checks, and ORRÆNIX Workbench R02 `source_uri` paths remain intact.

## Layout

- `01-tiles/` — `76` chronological junctions (`001-glasswing-tempest` .. `076-lst-qst-vk`)
- `02-eye-tiles/` — `11` standalone Eye tile wrappers
- `03-seeker-tiles/` — `12` Seeker ability & Jester Echo tile wrappers
- `04-search-tiles/` — `4` search tile wrappers (`a002/` holds `3` fixed `-a002` wrappers)
- `05-pantheon-reactions/` — `33` Pantheon reaction directories
- [INDEX.md](INDEX.md) — full chronological catalog with math/function descriptors
- [tiles.json](tiles.json) — machine-readable manifest

> **Safety note:** Entries inside `01-tiles/`..`05-pantheon-reactions/` are NTFS directory junctions pointing to the live directories under `Orraea-Odin/`. To unlink a junction without touching the target, use `rmdir <link>` or `[System.IO.Directory]::Delete('<link>', $false)` — do **not** run recursive deletes through junctions.
