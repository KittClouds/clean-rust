# Library registration request-ID conflict · 2026-12-04

**Attempt:** `persistence-economics-20261204-final-v02`  
**Result:** Client returned `CONFLICT: record already exists and is create-only`; the request ID associated with the reused manifest path had already been used with different normalized input.  
**Read-back:** Receipt lookup for `research:run:substrate-00:persistence-economics-20261204-final-v02:a001` returned `NOT_FOUND`; no run record was created under this identity.  
**Cause:** The corrected manifest was submitted again at the same path, reusing the route's request identity.  
**Repair:** Preserve both inputs and this receipt; the final submission uses a fresh manifest path and run identity.

No benchmark data or payloads were involved in the failed registration.
