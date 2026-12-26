# PANTHEON — Canonical Multi-Agent Workspace

Single canonical home for **PANTHEON · ORGANOGENESIS** reactions, charters, sealed attempts, and the Reaction Atlas so all agents work from one place.

## Canonical Paths

- **Source, charters, Atlas & sealed docs:** `C:\code land\clean-rust\Orraea-Odin\pantheon\`
- **Binaries, run ledgers, fixtures, capsules & R02 receipts:** `C:\orraea-odin-target\pantheon\`
  - `runs\<reaction-id>-<attempt>\` — compiled binaries, `.bin` ledgers, `*-SUMMARY.json`, `*-ORACLE-REPORT.json`
  - `capsules\<reaction-id>-<attempt>\` — `Cold-H 0x00020500` capsule packs
  - `fixtures\<reaction-id>\` — sealed external fixtures & SHA-256 manifests
  - `receipts\` — ORRÆNIX Workbench R02 verification receipts

## Folder Layout

- `REACTION-ATLAS.md` — master status table of all reactions (`R1`..`R5`+)
- `reactions\<rN-slug>\` — reaction design cards, Python crucible notes, isomers, and red-marker boundaries
- `attempts\<rN-aNNN>\` — sealed Odin execution reports, `NEGATIVE-RESULTS.md`, manifests (append-only; never overwrite a prior attempt)
- `charters\` — owner-issued `OWNER GO` charters and addenda
- `shared\` — shared custody / oracle / ABI helpers
- `src\` — shared Pantheon Odin code (if/when extracted)

## Operating Rules for All Agents

1. **Work inside `pantheon/` only** for new Pantheon reactions and compounds. Do not scatter files across top-level `Orraea-Odin/` or `C:\orraea-odin-target\`.
2. **Never mutate frozen donor trees** (`echomantia/`, `walshveil/`, `yggdrasil/`, `ferryman/`, `prismatic/`, `paladin/`, `palindromia/`, `ntt/`, `symphonia/`, `ophione-r1/`, `tenaea-r1/`, `zenia-r1/`, `arithmetica-*`, `cbwa-v2/`, `mnemosyne-bc01/`, etc.). Import or read them read-only.
3. **Append-only attempts:** give each attempt its own `attempts\<rN-aNNN>\` folder and matching `C:\orraea-odin-target\pantheon\runs\<rN-aNNN>\`. Never overwrite earlier results or hide failures.
4. **Honest evidence labels:** keep `authority: proposed`, `scientific_qualification: HOLD`, and label review honestly (`python_crucible_read_only`, `ai_only_self_audit`, etc.).
5. **Register terminal runs in ORRÆNIX Workbench R02** (`website-agent.json` only; never Kammi V3 or `local-owner.json`), saving the receipt under `C:\orraea-odin-target\pantheon\receipts\`.
6. **Zero writes to `G:`** and no git commits/pushes unless the owner explicitly asks.
