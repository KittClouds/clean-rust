# Complete Runtime Bundle Serialization & Validator Restoration (`Gate 22` & `Gate 24`)

Evaluates lossless round-trip serialization (`serialize_seam02_complete_bundle` / `deserialize_seam02_complete_bundle`) of complete online operational state mid-episode (`step 4` before suffix steps `5..8`): `(e, d)` float32 vectors + SHA-bound metadata, `ExternalEventValidator` (`seen_seq_ids` + `public_obs_map`), `36 B` canonical GF(3) affine coordinate frame `(anchor_t, B, B_inv)`, `schedule_cursor`, and `pending_obs`.

## 1. Empirical Round-Trip Restoration Across Seeds & Architectures (`Gate 22`)

| Specimen | Total Bundle (Step 4) | Base `(e, d)` + Validator | Tensor Payload (`e, d` + Header) | Validator Blob | `36 B` Frame | Cursor + Pending | Max Continuation Prob Diff | Invalid Events (`WITHHELD` / `CONTRADICTORY` / Label Flip) | Gate 22 Status |
|---|---:|---:|---:|---:|---:|---:|---:|---|---|
| `F-KP_s20261204_u600` | `242 B` | `186 B` | `126 B` (`104 B` raw) | `52 B` | `36 B` | `12 B` | `0.0` | Zero state mutation | `PASS` |
| `F-KP_s20261205_u600` | `242 B` | `186 B` | `126 B` (`104 B` raw) | `52 B` | `36 B` | `12 B` | `0.0` | Zero state mutation | `PASS` |
| `F0-KP_s20261204_u600` | `178 B` | `122 B` | `62 B` (`40 B` raw) | `52 B` | `36 B` | `12 B` | `0.0` | Zero state mutation | `PASS` |
| `F0-KP_s20261205_u600` | `178 B` | `122 B` | `62 B` (`40 B` raw) | `52 B` | `36 B` | `12 B` | `0.0` | Zero state mutation | `PASS` |
| `F-P_s20261204_u600` | `242 B` | `186 B` | `126 B` (`104 B` raw) | `52 B` | `36 B` | `12 B` | `0.0` | Zero state mutation | `PASS` |
| `F0-P_s20261204_u600` | `178 B` | `122 B` | `62 B` (`40 B` raw) | `52 B` | `36 B` | `12 B` | `0.0` | Zero state mutation | `PASS` |

## 2. Fail-Closed Integrity Audit & Honest Framing Boundary (`Gate 24` Defect 6)

- **Verified fail-closed checks:** Flipping a byte inside `base_pkt` (`byte[20]`), truncating the payload (`bundle[:-3]`), or passing a mismatched `expected_op_sha256` raises immediately upon deserialization.
- **Authority/validator boundary (`Defect 5`):** `WITHHELD` (`AUTHORITY_DENIED:WITHHELD`), `CONTRADICTORY` (`MARKED_CONTRADICTORY_DEFER`), duplicate `event_seq_id` (`REPLAY_IDEMPOTENT_SKIP`), and conflicting label pairs (`PUBLIC_CONTRADICTION_DETECTED`) are blocked with zero mutation.
- **Honest Codec Limitation Discovered:** In `Gate 24` defect injection testing, flipping the trailing byte inside `pend_blob` was *not* rejected because `serialize_seam02_complete_bundle` checks total byte length and binds `base_pkt` via checksum/`op_sha256` without an outer full-bundle HMAC covering `frame_36b + pend_blob`. Before any deployment qualification, an outer SHA-256 trailer over the entire bundle (`+32 B` or truncated `8 B` tag) should be added.
