# AE-02 Information Authority & Addressing Contract

1. **Zero Operational Leakage of `evaluator_only`:** Operational paths (`observe`, `bind`, `acquire_function`, `retrieve_function`, `execute`, `compose`, `continue_acquisition`) MUST NEVER read `evaluator_only` (`hidden_mapping`, `hidden_composite_def`, `expected_world_states`, `expected_relational_label`, `multiworld_probes`).
2. **Episode-Local Lexical Identity (`L0..L2`):**
   - Unseen nonce verbs may be assigned an **episode-local deterministic lexical handle** derived solely from observable `nonce_verbs` order or deterministic occurrence order in observable prompts (e.g. `V0, V1, V2, V3`), OR hash-collision-free episode-local slots!
   - Handles MUST NEVER encode hidden primitive labels (`COPY`, `MOVE`, `SWAP`, `CLEAR`, `COMPOSITE`) and MUST prevent cross-bucket hash collisions across distinct words within an episode AND cross-episode key leakage!
3. **Diagnostic vs Operational Attribution (`D1..D4` / `FX0..FX4`):**
   - Exact inference (`C1`, `C6`, `ExactS0v2`) receives full credit when it performs constraint elimination or denotation search.
   - A learned module evaluated downstream of an exact inference front-end measures execution/continuation (`FX2`), NOT learned correspondence discovery (`FX1`/`FX3`).
   - Paired modality controls match input interfaces strictly so prompt-structure changes cannot confound representation comparisons.
4. **Statistical Denominator Separation:**
   - World-only exactness, pairwise contrasting correspondence (`C_pair`), exact denotation-set agreement, relational tri-state accuracy, conflict handling, selective risk/coverage, and proper NLL MUST use explicit, non-overlapping estimands and denominators (no AE-01 mixed `1,193`/`1,200` confusion).
5. **Capsule Integrity:**
   - All `AE_CAPSULE_V1` capsules preserve reconciled `HMAC-SHA256(key, payload_sha256)` (`payload_sha256 = SHA256(bytes[0..len-64])`) + zero-enforced `[72..120]`. Any `AE_CAPSULE_V2` extension preserves explicit version & ASCII domain separation (`b"AECAPV02-PAYLOAD-V1\0"`).
