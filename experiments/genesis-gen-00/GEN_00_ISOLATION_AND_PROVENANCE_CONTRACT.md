# GEN-00 · Isolation and Provenance Contract (DESIGN ONLY)

**Contract ID:** `GEN-00-ISOLATION-PROVENANCE-V01`  
**Status:** `DESIGN_ONLY`  
**Target Disposition:** `GEN_00_BASELINE_ATLAS_DESIGNED_READY_FOR_OWNER_REVIEW`

---

## 1. Strict Workspace & Codebase Isolation

1. **Workspace Quarantine:** All `GENESIS-GEN` code, generators, fixtures, scripts, and reports reside exclusively under `experiments/genesis-gen-00/` (and preserved output mirrors under `D:\kammi-preservation\genesis-gen-00\`).
2. **Zero Dependency on `phoenix-native/`:** Future Rust harness crates under `experiments/genesis-gen-00/crates/` MUST compile in a standalone offline workspace (`--offline`, matching `experiments/neon-standalone/Cargo.toml`) linking **`../neon-standalone/crates/neon_lexical_substrate`** only — zero `[dependencies]` path into `phoenix-native/`, zero edits to `phoenix-native/Cargo.toml`, and zero edits to `phoenix-lexical-qps/`.
3. **Full Substrate, Lockfile, and Build Identity Verification (`R5`):** Before executing any query, `gen_00_atlas` verifies SHA-256 of ALL `15` canonical `phoenix-lexical-qps` files (`Cargo.toml` + all `14` `src/*.rs` modules against HEAD `4daf48d04c9930255f2df05139f97343cc0c0f04`), [experiments/neon-standalone/Cargo.toml](file:///C:/code%20land/clean-rust/experiments/neon-standalone/Cargo.toml) (`284` B, `895e04281216b071d243af6ed4c3db4925449000d1e68fbf50d1afc6ee65936e`), [neon_lexical_substrate/Cargo.toml](file:///C:/code%20land/clean-rust/experiments/neon-standalone/crates/neon_lexical_substrate/Cargo.toml) (`548` B, `4475d5dff91700eb23a545b93689e4900524070681ac0a1434c895f5478d8588`), [experiments/neon-standalone/Cargo.lock](file:///C:/code%20land/clean-rust/experiments/neon-standalone/Cargo.lock) (`10,188` B, `fbff883022fe5527dc480363ea62f40231293fb978f9020673842cf444d5fa52`), `experiments/genesis-gen-00/Cargo.lock`, plus `rustc --version`, target triple, `--offline --release` flags, and compiled executable SHA-256. Variable runtime telemetry (`SearchStageNanos`, `p50/p95/p99`, `PeakRSSBytes`) is excluded from deterministic result hashes (`deterministic_result_sha256`).
4. **No Neural / Hybrid Contamination:** Cargo manifests and Python harnesses under `experiments/genesis-gen-00/` forbid `ort`, `torch`, `kammi-embed`, `phoenix-wild-*`, `phoenix-hybrid-space`, and any HTTP calls to external LLM or operational embedding daemons inside evaluated retrieval arms.

---

## 2. Explicit Authorized-Source Allowlists & Protected-Identity Isolation (`R5`)

Rather than broad substring keyword guards (`"witness"`, `"validation"`, `"sealed"`) that would falsely reject legitimate `GEN-00` files (`witnesses.json`, `tier1_validation_receipt.json`, or `prospective_sealed_manifest.json` under an authorized grant), isolation uses **two complementary mechanisms**:

1. **Primary Mechanism — Explicit Authorized-Source Allowlist Manifest (`packet_allowlist.json`):** Every `GEN-00` run accepts ONLY input packets whose exact path and `SHA-256` appear inside the run's pre-bound authorized manifest (`OPEN_DEV`, `TRANSFER_DEV`, or `GEN_00_DIAGNOSTIC`), failing closed on any unmanifested path.
2. **Secondary Specific Protected-Identity Deny-List:** Blocks exact protected campaigns, custody dirs, and secret extensions:
   - `fob01-p4`, `gen-0004-p4-c2`, `fob01-operational`, `gen-0005-ops`, `gen-0006-ops`, `h1-qual`, `h1_qual`, `h1-qual-v04`, `72-query-packet`
   - `custody-v01`, `custody-v02`, `phase1-5-custody`, `custody_admission`, `ProgramData\KammiV3`, `AppData\Local\KammiV3`
   - `128-jev`, `synthetic-sealed-panel`, `beir_val`, `beir_held_out`, `beir-heldout`, `ff-wtns-`, `ff-ub-`
   - `secrets\`, `worker.token`, `antigravity.token`, `custody.token`, `scorer.token`, `reader.token`, `.pem`, `.key`, `.dpapi`

### Operational System Integrity Rules
- **`QPS RevC`:** `experiments/phoenix-qps-revc-integration/` (`Gate C: NO-GO`, `DisabledIncumbentL0`) remains untouched.
- **Operational Phoenix & Kammi Library:** Zero operational SQLite/index writes, zero daemon restarts, and **strictly no using Kammi Lab Library (`127.0.0.1:4196` or `127.0.0.1:4193`) as a runtime lookup/retrieval backend** during any `GENESIS-GEN` search evaluation. Only post-run research provenance registration (when an authorized run completes) records experiment metadata.
- **`H1-QUAL-v04`:** Remains `ON_HOLD_UNCONSUMED_72_QUERY_PACKET`.

---

## 3. Mandatory Generator, Family, Seed & Witness Provenance Schema

Every environment packet (`Workload` + `Witnesses`) generated or frozen for `GEN-00` MUST carry complete record-level and packet-level provenance so downstream slices, leakage checks, and future `OPT-DEV` vs `OPT-GEN` forks remain auditable:

```json
{
  "packet_provenance": {
    "packet_id": "gen00-t1-ordinary-dev-v01",
    "tier": "Tier_1_Procedural",
    "novelty_tiers_included": ["G-A", "G-B"],
    "exposure_status": "OPEN_DEV",
    "generator_id": "gen00_proc_worlds_primary",
    "generator_source_sha256": "<64-hex>",
    "author_origin": "TEAM_A_PRIMARY",
    "workload_sha256": "<64-hex>",
    "witnesses_sha256": "<64-hex>",
    "corpus_leakage_audit_sha256": "<64-hex>"
  },
  "per_query_provenance": {
    "query_id": "g2_rev_0042",
    "axis": "G2",
    "novelty_tier": "G-D",
    "family_id": "fam_g2_role_reversal_rpc_v1",
    "seed": 42019,
    "generator_params": { "doc_tokens": 256, "distractor_ratio": 4, "byte_budget": 32768 },
    "intended_property": "SENSITIVITY",
    "pair_group_id": "pair_g2_rev_0021",
    "witness_alternatives": [
      [{ "passage_id": 104, "start_byte": 312, "end_byte": 448, "requires_attachment": false }]
    ],
    "semantic_foils": [
      { "passage_id": 105, "foil_reason": "matched_token_role_reversal" }
    ],
    "human_audit_status": "SAMPLED_VERIFIED"
  }
}
```

### Additional Provenance & Leakage Rules
1. **Family & Document-Level Disjointness Check:** An automated leakage validator asserts `set(families[ORDINARY_DEV]) ∩ set(families[TRANSFER_DEV]) == ∅` AND `(set(families[ORDINARY_DEV]) ∪ set(families[TRANSFER_DEV]) ∪ set(families[GEN_00_DIAGNOSTIC])) ∩ set(families[PROSPECTIVE_QUAL_FROZEN]) == ∅`, plus exact/5-gram n-gram overlap audit (`s02d3a_v2_leakage_audit` pattern).
2. **Distinction of `GEN-00` vs. Prospective `G-E`/`G-F` (`R3`):** `GEN-00` diagnostic `G-E`/`G-F` packets become `GEN_00_DIAGNOSTIC_EXPOSED` once viewed and are permanently barred from qualifying post-00 mechanisms influenced by `GEN-00`. Future prospective qualification MUST execute frozen QPS V2.01, `OPT-DEV` winner, and `OPT-GEN` winner on identical **fresh** `PROSPECTIVE_QUAL_FROZEN` packets.
3. **Prospective Single-Use Lifecycle State Machine:**
   `DRAFT_UNSEALED` -> `HUMAN_ADJUDICATED_VALIDATED` -> `PROSPECTIVE_QUAL_FROZEN` (SHA-256 bound prior to any candidate scoring) -> `CONSUMED_ONCE_RETIRED` (irreversibly barred from subsequent tuning or re-qualification).
