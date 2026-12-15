# Greenfield I Negative Data Ledger

Append-only record of implementation defects, failed attempts, null results and scientific negatives. This is distinct from qualification evidence.

| Date | Identity | Observation | Disposition |
|---|---|---|---|
| 2026-12-04 | Preseal source-map draft | The recorded `tokenizer_config.json` digest did not match the pinned file. | Corrected before sealing. No tokenizer or model was loaded. The corrected source map and hash audit are bound by contract seal `22ddb16ab66e1a604d38797b216d515c16a1469a5a66a720ca1038d36cb99454`. |
| 2026-12-04 | Preseal host-memory helper | The first PowerShell interop structure had an invalid size/parameter layout and failed before returning valid memory values. | Preserved in `PROJECT-HISTORY-v01.md`; replaced with a 64-byte `MEMORYSTATUSEX` structure. No research artifact was read or changed by the failed helper. |
| 2026-12-04 | Synthetic test development v01 | Initial parser fixtures exposed a reversed `contains` fixture and a public alias normalization mismatch (`EntityN` versus numeric node IDs). | Corrected in source before any population or model contact. All nine synthetic test methods pass in `SYNTHETIC-TEST-RESULTS-v01.json`. |
| 2026-12-04 | Population launcher v01 | The campaign-root path resolved to `src/`, so the sealed-contract verifier was not found. | Preserved as `POPULATION-ATTEMPT-v01.json`; output directory was confirmed absent and zero rows were written. Corrected as versioned population launcher v02. No tokenizer/model/CUDA contact occurred. |

No performance result is present in this ledger yet. All Greenfield I results remain nonblind developmental evidence; historical R1 truth and P0 escrow remain excluded.
## 2026-12-04 — observer input test import path

- Attempt: `engine-input-tests-v01-attempt-01`
- Result: stopped before test execution; the test module could not import `observer_inputs` because its directory was not on `sys.path`.
- Scope: model-free synthetic test harness only. No model, tokenizer, CUDA, escrow, or evaluator truth access.
- Repair: added the explicit `src/engine_v01` import path to the test harness; rerun under the same synthetic development scope.
- Classification: test harness plumbing defect, not a scientific or model result.

## 2026-12-04 — model-free run-plan launcher import stop

- Attempt: `greenfield-run-plan-v01-attempt-01`
- Preserved source: `src/engine_v01/attempts/prepare_run-attempt-v01.py`
- Source SHA-256: `E9F654F19A3423840782D64125004C503D5EDC1AD9A9C415941C4602151420CF`
- Result: stopped before plan creation because the launcher omitted the frozen `src/v02` import path for `policy_core`.
- Scope: model-free preparation only. No model, tokenizer, CUDA, truth, or escrow access.
- Repair: explicit campaign-relative imports in the versioned run-plan launcher; repeat the model-free plan build.
- Classification: launcher plumbing defect; no population or scientific result changed.

## 2026-12-04 — synthetic R/Q/N evaluator control

- Observation: the first synthetic test expectation incorrectly assumed the eight-pattern oracle union was 100% despite an explicit `000` shared-failure row. The evaluator returned 7/8.
- Disposition: corrected the test expectation to 0.875 union and 0.375 headroom over a 0.5 strongest individual policy. Production metric logic was unchanged.
- Scope: synthetic evaluator logic only. No fresh truth or model artifacts were accessed.

## 2026-12-04 — pre-model verifier plan-field mismatch

- Attempt: `premodel-verification-v01-attempt-01`.
- Result: stopped before tests and before model contact because the verifier expected a `dev_c_performance_opened` field absent from the frozen run plan; the frozen field is `truth_scoring_opened`.
- Disposition: corrected the verifier to check the actual sealed plan fields for truth, model, tokenizer and CUDA contact. No receipt was written and no model, tokenizer, CUDA or truth artifact was accessed.

## 2026-12-04 — pre-model asset-hash hex-case stop

- Attempt: `greenfield-i-v01-admission-attempt-01`.
- Preserved receipt: `D:/phoenix-target-overgraph/ff-greenfield-i-target/greenfield-i-v01/preflight-attempt-01/PREMODEL-ADMISSION-STOP-v01.json`, SHA-256 `f6d767a424d596cc225f15bb7665ee22bceaeded6afbea7f5658d3f2673638ac`.
- Observation: the pinned `configuration_ultrabert.py` digest literal contains uppercase `B`, while Python's `hexdigest()` rendered the same 256-bit digest with lowercase `b`. Exact text comparison rejected it although case-folded hex values match.
- Disposition: close and preserve this admission attempt. Do not change the sealed source map or asset. Normalize only valid SHA-256 hex letter case in a versioned verifier and use a new premodel receipt, source manifest, and execution attempt identity. No model, tokenizer, CUDA, or truth access occurred; resource snapshots were not taken.

## 2026-12-04 — v02 model-contact resource-monitor stop

- Attempt: `predict-dev-ab-v02-attempt-01`, preserved at `D:/phoenix-target-overgraph/ff-greenfield-i-target/greenfield-i-v01/attempt-02/ATTEMPT-STOP-v01.json` (SHA-256 `b8448c24829db414087e195a881ebda8feb46b914b6765be6e0c81af2b1166ce`).
- Result: pinned tokenizer/model loading and CUDA initialization occurred, then the process stopped on its first resource-monitor check. No feature row, prediction, parity result, cache, or truth access was produced.
- Measured before stop: 36.248186 seconds monitor wall time; 10.109375 seconds process CPU; PyTorch allocator peaks 656,408,576 reserved bytes and 604,526,592 allocated bytes. Working-set sampling failed before a valid sample. Resource ledger conservatively charges the 300-second precontact CPU reserve plus observed CPU, and the full monitored wall interval.
- Cause: the Windows `GetProcessMemoryInfo` call passed an untyped pseudo-process handle, so the 64-bit API call failed. This is a monitor implementation defect, not a model, feature, or research result.
- Repair: version the process monitor, give Win32 APIs explicit handle/signature types, add CPU-only monitor smoke tests, retain v02 unchanged, and retry only under a new attempt and source-manifest identity. Historical R1 and P0 escrow remain untouched.

## 2026-12-04 — v03 host-memory admission stop

- Attempt: `predict-dev-ab-v03-attempt-01`, preserved at `D:/phoenix-target-overgraph/ff-greenfield-i-target/greenfield-i-v01/attempt-03/ATTEMPT-STOP-v01.json` (SHA-256 `6668fea1673618955e4a051521e035ac26e111eff6ed33c97de9fa0951d46d58`).
- Result: stopped before model, tokenizer, or CUDA contact because available physical memory was below the frozen 8 GiB admission gate. Two read-only snapshots were 8,195,616,768 and 8,297,897,984 bytes available; the required floor is 8,589,934,592. Total memory passed at 34,239,672,320 bytes. Disk and source-hash checks had already passed; the GPU check was not reached.
- Disposition: no retry under v03 identity and no attempt to free memory by interfering with other processes. The conservative 300-second precontact CPU reserve and zero GPU/encoder/head usage are in the append-only resource ledger. Wait for naturally available host capacity, then version the attempt identity forward.

## 2026-12-04 — v04 host-memory admission stop

- Attempt: `predict-dev-ab-v04-attempt-01`, preserved at `D:/phoenix-target-overgraph/ff-greenfield-i-target/greenfield-i-v01/attempt-04/ATTEMPT-STOP-v01.json` (SHA-256 `b64a59e4241ee122683867fb4d8467c8cdb29229b1f522fced01e46098a1edff`).
- Result: the frozen v04 source manifest and public artifacts passed identity verification, then available memory fell below the 8 GiB gate before tokenizer/model/CUDA contact. The attempt is a distinct precontact stop with no cache or truth access. Post-stop diagnostic snapshots were 8,958,779,392 and 8,957,308,928 bytes available; the 8,589,934,592-byte floor passed in these later snapshots, so they do not replace the failing admission readings.
- Disposition: no process was modified. The attempt has a conservative 300-second CPU reserve and zero GPU/model rows in the resource ledger. Capacity was again observed above threshold after the stop; future retries use distinct execution identities and must pass live admission themselves.

## 2026-12-04 — v05 retry-01 host-memory admission stop

- Attempt: `predict-dev-ab-v05-attempt-01`, preserved at `D:/phoenix-target-overgraph/ff-greenfield-i-target/greenfield-i-v01/attempt-05-r01/ATTEMPT-STOP-v01.json` (SHA-256 `6ddef77df53f9f96afbfdd8cfd8e3a16c316c30c32b42b0bf760d0750cdfa848`).
- Result: fresh available-memory admission failed at the frozen 8 GiB floor, before GPU query, tokenizer/model load or CUDA initialization. The two post-failure diagnostic readings were 8,058,527,744 and 8,046,366,720 bytes; both are explicitly diagnostic and do not substitute for the failed admission snapshots.
- Disposition: preserve and wait. Charge the 300-second precontact CPU reserve; GPU, encoder and head rows are zero. The v05 runner supports distinct retry IDs under the same immutable source identity, so a later attempt does not require another implementation rewrite.

## 2026-12-04 — v05 retry-02 feature-store stop

- Attempt: `predict-dev-ab-v05-attempt-02`, preserved at `D:/phoenix-target-overgraph/ff-greenfield-i-target/greenfield-i-v01/attempt-05-r02/ATTEMPT-STOP-v01.json` (SHA-256 `1a81dd63161f495e262c5be3e626f124a5f73f6025dabb26295d9dee0b76279d`).
- Result: model/tokenizer/CUDA loaded under a passing admission. The registered 256-row parity panel passed exact byte parity (`max_abs_deviation=0`, 768 encoder input rows including repeat). First Light stopped before prediction output because `FeatureStore.add_packets()` attempted to assign to read-only property `next_id` after inserting 36 identity rows.
- Preservation: an 8,053,063,680-byte partial memory-mapped cache was preserved at `attempt-05-r02/FEATURES-v01.f32` (SHA-256 `6436ee95000d2078aeb4ba12df0194825d68898e455c1c2a3a56f07cc3211b62`). It is not a valid feature cache and must not be reused. No prediction commit, evaluator access or truth access occurred.
- Resource charge: 20.4363985 seconds monitored wall; 18 process CPU seconds plus 300-second precontact reserve; 768 encoder rows/192 four-sequence batches; zero head-scoring rows. Working-set peak 1,528,360,960 OS bytes; PyTorch allocator peaks 681,574,400 reserved and 617,977,344 allocated bytes.
- Repair: fix append-only feature-store assignment in a new implementation identity, add CPU-only synthetic store tests, preserve the partial cache and v05 source/attempt, then retry under the same declared resource limits.

## 2026-12-04 — synthetic feature-store fixture stop

- Test attempt: `feature-store-synthetic-test-v01`.
- Result: both new CPU-only tests initially stopped because the fake runtime fixture omitted the `encoder` key read by the feature-store call boundary. The production code path was not reached beyond fixture lookup; no model, tokenizer, CUDA, population, or truth artifact was accessed.
- Repair: add a dummy encoder object to the test fixture and rerun the synthetic tests before freezing v06.

## 2026-12-04 — synthetic suite import-order stop

- Test attempt: `feature-store-synthetic-test-v02` within `premodel-verification-v06-attempt-01`.
- Result: the isolated feature-store tests passed, but the full suite imported `native_adapter` from engine_v01 earlier, so the new tests reused the cached old module and reproduced the `next_id` setter failure.
- Disposition: make the v06 synthetic test load its bound adapter by explicit file path under a distinct module name. This is test isolation only; no model, CUDA, population or truth access occurred.

## 2026-12-04 — model-loader diagnostic warning

- During `predict-dev-ab-v05-attempt-02`, Transformers printed: `You are using a model of type 'ultrabert' to instantiate a model of type ''.` The pinned loader then completed all 221 weight shards; its source asserts no missing or mismatched weight keys, and the encoder parameter-count/frozen checks and 256-row exact parity passed.
- This was not an execution stop or evidence of incorrect features, but the warning was not copied into a structured receipt in v05. Preserve it as an unresolved runtime diagnostic. The v06 runner will record the actual encoder class, config model type, parameter count, frozen status, and loader `loading_info` after each successful load; it will not change the pinned model or loader.


## 2026-12-04 — v06 premodel duplicate-receipt guard

- Check attempt: premodel-verification-v06-recheck-01.
- Result: the verifier stopped because PREMODEL-VERIFICATION-RECEIPT-v06.json already existed. This was the intended preserve-and-version-forward guard, not a source or test failure.
- Contact: no model, tokenizer, CUDA, population truth or protected artifact was accessed; no files were changed.

## 2026-12-04 — independent history-audit v02 schema-assumption stop

- Audit attempt: execution-history-audit-v02-attempt-01, preserved at EXECUTION-HISTORY-AUDIT-ATTEMPT-v02-01.json (SHA-256 7643150045b211d6884a2846ecf46c4943ce77d0e9c14563c2368da21a3ea490).
- Result: the auditor expected a partial_cache.must_not_reuse field that the preserved v05-r02 stop receipt does not define. The checker halted without writing an audit result. It had already verified source snapshot lineage and reached the v05-r02 receipt; this is an auditor schema assumption, not a new experiment result.
- Contact: the check was read-only; no model, tokenizer, CUDA or truth access occurred. The prior history audit v01 remains stale after v05-r02 and v07 evidence. A corrected history audit is deferred while the campaign is paused.
