# Round-3 Library registration · reconciliation record V01

Campaign: `genesis-gen-04-rob-04`. Run slug: `20261203-v03-applicability-flight-v01`.

## Final registered state
- Run key: `research:run:genesis-gen-04-rob-04:20261203-v03-applicability-flight-v01:a001` (single attempt; `attempts_in_series` lists only a001; `retry_of` empty).
- Request id: `local-b5b6c5e2e4444b5a97bd62a67dd547fd` (matches sidecar and receipt submission id).
- Identity sha256 (readback): `8a633d0f8c80593fffaee9a05c56c740fdfb183bc63c9e2a9e7c0f3d732635f2`.
- Validated manifest: `LIBRARY-REGISTRATION-MANIFEST-ROUND3-V01.json`, sha256 `8787d8953d191b12f203347609d5681dda7643ff81333636259bf5e4071f9261`, 26 artifacts. Unchanged by this reconciliation.
- Artifact receipts from the single controlled retry: 26, all `durable: true`.
- Read-back: 26 linked artifacts. Every linked sha256 matches the local file hash of its manifest path (26 of 26; 0 mismatches; 0 missing).
- Run status: set by `research_set_run_status` in the retry (graph revision 5455). Run content sha256 `02b62946bc21b2e95f57ecad4eff9abe1d371d8fdbad4c8b807d70e35b704058`.

## Reconciliation of the two timed-out submissions
1. **First attempt (`register`, response timed out):** the server had already created run a001 and linked 4 of 26 artifacts (CONTROLS_ISOLATION_RECEIPT_V03, V03_CANDIDATE_EVAL, V03_APPLICABILITY_PREREG_V01, CANDIDATE_FREEZE_V03; all 4 hashes matched local files). A timeout therefore did not mean nothing was created. Pre-retry receipt: `library-reconciliation/PRE_RETRY_RECEIPT_a001.json`. Pre-retry sidecar: `library-reconciliation/PRE_RETRY_SIDECAR.json`.
2. **Second attempt (retry, response timed out, pipe closed):** no separate attempt was created. The receipt lists only a001, and the sidecar lists only one request.
3. **Controlled retry (this reconciliation, `register --manifest`, no `--new-attempt`):** completed in one call with exit 0. It targeted the existing run a001 with the same request identity, and it linked the 22 missing artifacts. No duplicate run or attempt was created.

Output of the retry: `library-reconciliation/RETRY_OUTPUT.txt`. Full read-back: `library-reconciliation/READBACK_AFTER_RETRY.json`.

## Bounds respected
- One controlled retry only. No automatic retry loop.
- No daemon restart, termination or replacement.
- No legacy Worker route used.
- No modification of the previously validated manifest.
