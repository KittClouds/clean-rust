# ABYSS · Wild Body II · The Inhabited Space

Campaign: `abyss-wild-body-02-v01`  
Execution authority: owner GO, bounded to the supplied charter.  
Scientific qualification: **HOLD**.  
Terminal state: stop for independent scientific review after WB-II-06.

This standalone Rust/Python research workspace compares current-generation structural candidate closure, exact numerical ranking, inherited TQ4 candidate acquisition, revision-text survival and the economics that can be measured from the admitted shared research bundle. It does not alter Wild Body I or production systems.

## Reproduce

Run from this directory in PowerShell:

```powershell
python -B scripts\freeze_w2_tasks.py
cargo test
cargo run --release
python -B scripts\independent_reference.py
python -B scripts\build_terminal_atlas.py
cargo bench --bench rank
```

Cargo writes build artifacts to `D:\abyss-wild-body-02-target`; the G: drive is not used. The task freezer reads object identities, typed relations and the W1 query manifest only. It does not read vector bodies, W1 observations, or candidate scores. Do not rerun it after scoring and call that a preregistration; the sealed task manifest and hash are the original freeze.

## Evidence boundary

The admitted population is 865 shared Notebook/Library current records from the supplied cross-bound snapshot, split 405/221/239 DEV/SELECT/STRESS. It is not a complete ORRÆNIX archive census. The supplied 12 numerical query vectors and all W1 observations have already been exposed; they remain diagnostics. The three frozen W2 tasks are new typed-path compositions over those known queries: one DEV and two STRESS. No qualifying SELECT graph group exists, so SELECT ranking evidence is unavailable.

The snapshot is copied, source-hash checked data. Its hash manifest proves consistency with the supplied manifest; no externally trusted signature or authenticated source root was admitted. The source directory gained an empty WAL and 32 KiB SHM sidecar during SQLite inspection; both unmanifested files were left untouched and excluded from this workspace. The W0 telemetry path was not read. The historical binary mathematical archive was not recovered, so new instruments must not be described as historical replay.

## Output meanings

Rust exact scores are binary64 accumulation of stored binary32 products, ordered by score descending and UTF-8 canonical `resource_id` ascending. The Python reference independently uses `math.fsum`. TQ4 top-64 candidate recall and exact reranking are separate from exact full-population results. Typed connectivity is only an admitted candidate scope; it does not assert semantic entailment. No selected-record authenticity or whole-payload integrity claim is made.

The output reports logical vector bytes and 4 KiB page-footprint estimates. It does not claim device traffic or measured cold-I/O savings. Qualification, production admission and successor work remain outside this run.
