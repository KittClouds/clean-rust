# LIBRARY-REGISTRATION-V01

Run: `research:run:lexicon-chrysalis-v02:chrysalis-v02-verify-20261205t231232z`

## Current record

| Field | Value |
|---|---|
| Attempt | `…:a002` (retry of `…:a001`), status `succeeded`, authority `proposed` |
| Request id | `local-da3d82844446435fbde26321d6bc39a8` |
| Artifacts linked | 16 (all manifest artifacts) |
| Read-back | every manifest artifact's local SHA-256 matches a linked server hash |
| Manifest | `manifest.json`, SHA-256 `38256416de0074c3a84d505f908c6a10b6f941f31e30a1346dbe47a4e6aa06d2` |
| Review | `ai_only`, no reviewers; exploratory evidence, not human-adjudicated |
| Retention | `metadata_only` (no source text or payloads stored) |
| Authority | none granted; no custody or Phoenix writes |

Registration route: `kammi.exe library register --manifest manifest.json --new-attempt --retry-of <a001>`, then `library receipt`.

## Earlier attempts (kept, not overwritten)

| Attempt | Outcome |
|---|---|
| Register, artifact class `doc` | `INVALID_ARGUMENT`: class must be one of `receipt`, `log`, `design`, `summary`, `artifact`. Nothing written. |
| Register, first accepted request (`…:a001`, request `local-f0eea6f7c79f43be84ba87da1579fc0f`) | Created the run and linked 9 receipt artifacts. The 7 `v02/` documents were not linked. Run left without a terminal status. Superseded by `…:a002`, which lists it as `retried_by`. |
| Register, same request id with corrected manifest | `CONFLICT`: create-only request id reused with different input. Nothing written. |

## Superseded artifact

`receipts/v02-source-manifest.sha256.txt` as first registered (content SHA-256 `861cfdbf1865f855466af689a01ef6aaa785d86270e8a68f3789519ab1958164`) listed 21 hashes and omitted `Cargo.lock`. It was regenerated with 22 entries, and the superseded file is kept as `receipts/v02-source-manifest.sha256.superseded-a001.txt`. The corrected file is what `…:a002` links.

## Files not committed

The Library receipt dumps `receipts/library-receipt-a001.json`, `receipts/library-receipt-a001-recheck.json`, `receipts/library-receipt-a002.json` and `receipts/library-register-a002.txt` contain the principal SID and installation identifiers. They stay on disk and are excluded from the commit. The run key and request ids above are sufficient to re-query them.
