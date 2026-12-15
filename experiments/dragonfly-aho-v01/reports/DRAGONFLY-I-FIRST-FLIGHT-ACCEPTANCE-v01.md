# DRAGONFLY-I-FIRST-FLIGHT-ACCEPTANCE-v01

**Campaign:** dragonfly-aho-v01 · **Directive:** DRAGONFLY-I-DA-01-V01 · **Phase:** DA-06 terminal acceptance
**Accepted disposition:** `DRAGONFLY_I_PRODUCTION_QUALIFIED_SCOPED`
**Prepared by:** Claude Haiku 5.5 (Claude Code session), DRAGONFLY-I builder
**Status of this record:** documentary. It records the owner's acceptance, the decisions it resolves and the limitations it keeps. It adds no measurement, experiment or decision of its own. It is the single acceptance record the owner authorized.
**Review label:** the qualification evidence is AI-only and exploratory. The owner's acceptance is recorded as the owner's decision. No independent human adjudication of any measurement is claimed.

## 1. Owner acceptance

The owner accepted `DRAGONFLY_I_PRODUCTION_QUALIFIED_SCOPED`, preserved the release identities in section 2, resolved the four open decisions in section 3, and closed the first flight with the words "DRAGONFLY I · FIRST FLIGHT CLOSED."

## 2. Identities preserved

| Item | Identity |
|---|---|
| Release commit | `4906b5a56aea0cbe99c1bc709138aad7d74a823b` |
| Local tag | `dragonfly-i-v0.1.0` (annotated; tag object `876f3ddc65565a14bb0e04157624eef339e5dd74`); local only, never pushed |
| Records commit | `d30f36f19c0282b6fbaa4d39bb66184130c73188` (`d30f36f1`) |
| `dragonfly-aho-0.1.0.crate` | SHA-256 `a203aa2dcc7d97e1a25d7f9c96d09c96b9708150984b03e12c340dd3b23e9386`; 15,320 bytes |
| `dragonfly-i-v0.1.0-source.tar` (package of record for the unpublished adapter crates) | SHA-256 `bdd6fa853b5a3eb796f17b9878817f26bfacdaa2b8a75f47d2aa78b92978e16c`; 665,600 bytes |
| `DRAGONFLY-I-SOURCE-MANIFEST.sha256` | SHA-256 `3a45fc2c51bd8846a6b9b8661b74e92f78ffc45c48bf6e0811b03835d81dc643`; 8,074 bytes |
| Superseded candidate crate (candidate `f4b3574c`) | SHA-256 `7c43765c72d00ddacc14d499cdac7d2a391748d5385f49be718117d06ce30883`; 15,365 bytes; kept for traceability, not the package of record |

Those four files were re-hashed on the day of this record, and each hash and byte length matches the value above.

**Gate outcome (final, from `DRAGONFLY-I-RELEASE-MANIFEST.json`):** 14 PASS, 6 PASS_SCOPED, 1 PARTIAL, 1 NOT_APPLICABLE, 0 NOT_EXECUTED; 22 gates in total. DA-G19 (clean-checkout reproduction, attempt 02, exit 0) and DA-G21 (package and source hashes matched) are PASS in the release manifest. `DRAGONFLY-I-GATE-MATRIX.json` still shows them as NOT_EXECUTED, because it was committed before those runs and its update rule points to the release manifest. The matrix was not edited.

## 3. Owner decisions resolved

| Open item | Owner decision | Measured figures preserved |
|---|---|---|
| R-DA04-03, T-REUSE digest expenditure | Accept the 4.59% ratio-of-medians measurement for scoped T-REUSE acceptance. | Ratio of medians 4.59% over four post-change runs (range 4.44% to 4.92%). Observed individual maximum 5.53%, preserved. |
| R-DA06-MEM-01, memory | Accept the incremental kernel construction heap peak of 177 MB above baseline as the scoped construction metric. Retain the 1.66 GiB process working-set observation, and its exceedance of the original 1.5 GiB reading, as an explicit operational limitation. | Heap peak 177,099,050 bytes (177 MB) above baseline. Process working set 1,696 to 1,704 MiB (1.66 GiB) after renewals in the four accounting runs. |
| R-DA06-R05-01, R05 compatibility | Defer the additional adapter to Pharos. Do not claim complete R05 drop-in compatibility. | No R05-compatible adapter is built. Consumer-side filters are required for R05 behaviour. |
| R-DA04-02, bulk loading | Accept the reported bulk-load time of about 18 seconds at 200,000 surfaces. Retain batch-oriented mutation guidance. Defer catalog optimization. | About 18 s. The residual ledger records 18.7 s at 200,000 (0.43 s, 4.2 s and 18.7 s at 25,000, 100,000 and 200,000). Not gated by the release. |

## 4. Limitations kept, not relabelled

- **W2 dense leftmost scan (T-SCAN): 3.105×, against the 2.0× bound.** Status PARTIAL. Accepted by the owner as a scoped limitation (R-01). It is not relabelled PASS. W0 leftmost, 1.645×, passes.
- **Process working set: 1.66 GiB,** above the original 1.5 GiB construction-memory reading. Recorded as an operational limitation. The figure includes bulk-load residue.
- **Digest single-round maximum: 5.53%,** above the 5% reading. Recorded, not hidden.
- **Catalog copy-on-write cost (D-02).** The owner's decision text gives about 640 ms for a metadata-only upsert at 200,000 surfaces. The agent measured 440 to 484 ms and did not reproduce the 640 ms figure. Both are kept. The recognition-relevant upsert is about 518 ms. Batch mutation is recommended.
- **No complete R05 drop-in compatibility is claimed.**
- **Adapter crates are unpublished.** `dragonfly-alex` and `dragonfly-chrysalis` are not packaged by cargo while the `dragonfly-aho` path dependency is unpublished.

## 5. Package of record

The owner accepted the existing source archive, `dragonfly-i-v0.1.0-source.tar`, as the package of record for the unpublished `dragonfly-alex` and `dragonfly-chrysalis` crates. No crate package has been published.

## 6. Library history preserved

Registrations are metadata-only and AI-only. Run keys follow the form `research:run:dragonfly-aho-v01:<slug>:<attempt>`.

| Run | Status | Note |
|---|---|---|
| `da06-clean-checkout-attempt-01-failed:a001` | failed | Candidate `f4b3574c`. Transcripts had CRLF line endings. Kept, not replaced. |
| `da06-clean-checkout-v01:a001` | succeeded | Attempt 02 on `4906b5a`, exit 0. |
| `da06-qualification-record-v01:a001` | planned | The first submission was refused and never completed. Not altered. |
| `da06-qualification-record-v01:a002` | succeeded | Linked retry of `a001`. 11 of 11 artifact hashes matched. |
| `da06-release-package-v01:a001` | succeeded | Metadata-only. `artifacts: []`. |

- **Refusals stand.** The Library refused to open the crate, the source archive and the source manifest, with `ACCESS_DENIED` (artifact allowlist violation, os error 5). They were not admitted, no admission restriction was bypassed, and their hashes are recorded as metadata only.
- **Release manifest `library` block** still reads "pending". It was committed before registration and was not edited, because the registered qualification record refers to its hash.
- **Historical registered files were not modified.** That includes `reports/DRAGONFLY-OWNER-ACCEPTANCE-DA06-V01.md`, which lists the four open items. Section 3 of this record resolves them by reference.

## 7. Scope and what this record does not authorize

- This record is documentary only, as the owner authorized.
- No further qualification experiments, benchmarking, representation redesign, or R3 admission.
- No remote push, publication or deployment. The tag `dragonfly-i-v0.1.0` is local.
- Protected paths are unchanged: the protected Alex and Chrysalis production source, and `rust/incremental-fst`.
- DF II and DF III are not started.
- Double Wing, including the independent double-array implementation, is deferred until all three Dragonfly eyes have been completed.
- The owner keeps final adoption and deployment authority.

## 8. Record state

Written after records commit `d30f36f1`. Not committed at the time of writing.
