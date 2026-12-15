# FOB-01 Package 04 Erratum 01 — Append-Only Accounting & Pointer Reconciliation

**Date:** `2026-11-27`  
**Parent Receipt (Preserved Unmodified on Disk):** [`PACKAGE_04_EXECUTION_RECEIPT.json`](file:///C:/code%20land/clean-rust/docs/fob-01/PACKAGE_04_EXECUTION_RECEIPT.json)  
**Authoritative Candidate Manifest:** `gen-0004-p4-c2` (`%LOCALAPPDATA%\KammiHybridRuntime\fob01-p4\generations\gen-0004-p4-c2\manifest.json`, `manifest_sha256: 9497d05c5c12d902b849492c350914c5c3395826cb8bd5e2a3664fbc033b923a`)

> [!NOTE]
> `PACKAGE_04_EXECUTION_RECEIPT.json` is preserved byte-for-byte unmodified on disk. This erratum reconciles two accounting/serialization discrepancies identified during Package 04 review.

---

## 1. Two-Span Embedding Lifecycle Accounting Reconciliation (`5,163` vs `5,165` of `5,182`)

In [`PACKAGE_04_EXECUTION_RECEIPT.json`](file:///C:/code%20land/clean-rust/docs/fob-01/PACKAGE_04_EXECUTION_RECEIPT.json) (`p4_4_generation_and_mcp_readiness`), `span_count` is `5182` while `reused_vectors_from_b3` was manually recorded as `5163`, whereas the generation manifest `gen-0004-p4-c2/manifest.json` (`embed_lifecycle`) reports:

- `total_spans`: `5182`
- `reused_spans`: `5165`
- `newly_embedded_spans`: `17`
- `reuse_ratio`: `0.9967194133539174`

### Empirical Disk Verification (`fob01-b3` vs `fob01-p4`)

Direct comparison between `fob01-b3/generations/gen-0003-b3-revfix` and `fob01-p4/generations/gen-0004-p4-c2` confirms exact conservation with zero missing or dropped spans:

1. **Corpus delta:** `gen-0003-b3-revfix` contains `402` documents and `5,163` total spans (`4,994` unique `content_sha256` hashes). `gen-0004-p4-c2` contains `403` documents (`0` removed, `+1` added) and `5,182` total spans (`5,011` unique `content_sha256` hashes).
2. **Added document:** `experiments/phoenix-ingest-01/reports/PHOENIX_INGEST_01_REPORT.md` (`doc_id: doc:9bf463306071cb36`, `artifact_id: art_c66d0bf316e4aa48`) contributed **`19` AST spans** (`5,163 + 19 = 5,182`).
3. **Exact `2`-span reuse-pool match:** Two of those `19` newly indexed spans — `span:fcb8e24f1a1fdb48` (under section `1. Component & Dataflow Audit`) and `span:12a71ec424e4e77a` (under section `4. Key Scientific & Negative Findings`) — consist solely of the Markdown horizontal rule `"---\n\n"` (`content_sha256: fb9f586eb6a7d7113a63492f0f563b1b46c410e47f561c4fd527ca2e35f232fe`), which already existed in `gen-0003-b3-revfix` (`span:e6ff4b64eb2a2011` in `experiments/bonsai-05-osg/experiments/osg-01/OSG-01-CLOSEOUT-REPORT.md`).
4. **Reconciled arithmetic:**
   - Source `b3` spans carried over: `5,163`
   - Newly indexed `p4` spans resolved via existing content-addressed embed reuse pool: `+ 2` (`= 5,165` `reused_spans`)
   - Newly embedded unique spans: `+ 17` (`4,994 + 17 = 5,011` unique content hashes; `5,165 + 17 = 5,182` `total_spans`)

**Disposition:** `reused_vectors_from_b3: 5163` in the Package 04 receipt reflects the `b3` generation's prior span cardinality; the authoritative lifecycle figure for `gen-0004-p4-c2` is `reused_spans = 5,165` (`5,163` inherited + `2` content-hash matches in `PHOENIX_INGEST_01_REPORT.md`) and `newly_embedded_spans = 17`.

---

## 2. Empty `b2_pointer: {}` Placeholder Reconciliation

In [`PACKAGE_04_EXECUTION_RECEIPT.json`](file:///C:/code%20land/clean-rust/docs/fob-01/PACKAGE_04_EXECUTION_RECEIPT.json#L22-L24), `preserved_references.b2_pointer` serialized as `{}` due to an inline PowerShell hashtable pipeline typo during receipt emission, immediately adjacent to the intact `preserved_references.b2_generation` block (`L8-L14`).

**Authoritative B2 Pointer Identity (Verified Unmodified on Disk at `%LOCALAPPDATA%\KammiHybridRuntime\fob01-b2\CURRENT.json`):**

```json
{
  "schema": "kammi-hybrid-runtime.pointer/v1",
  "generation_id": "gen-0002-b2-binary",
  "manifest_sha256": "d26087ea776c2a62ee2dbcafb0b84d50209d7dcb4654a73217524f2aa587319a",
  "policy_revision": "fob01-b1-access-policy-v1",
  "updated_utc": "2026-11-27T13:33:52.042746900+00:00"
}
```

**Disposition:** `fob01-b2` (`gen-0002-b2-binary`) remained untouched and valid throughout Package 04; this erratum supplies the missing pointer record append-only without mutating the archived Package 04 receipt.
