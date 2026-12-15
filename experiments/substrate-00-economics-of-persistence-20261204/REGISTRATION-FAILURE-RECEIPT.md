# Library registration attempt failure · 2026-12-04

**Attempt:** `persistence-economics-20261204-final`  
**Result:** Client rejected the manifest before registration.  
**Error:** `INVALID_ARGUMENT: unknown variant report; expected receipt, log, design, summary, artifact`.  
**Read-back:** `library receipt research:run:substrate-00:persistence-economics-20261204-final` returned `NOT_FOUND`; no run record was created for this invalid manifest.  
**Cause:** `PROBE-REPORT.md` was assigned unsupported artifact class `report`.  
**Repair:** Preserve this manifest and receipt; use supported `summary` under a new registration attempt identity.

No benchmark data or payloads were involved in the failed registration.
