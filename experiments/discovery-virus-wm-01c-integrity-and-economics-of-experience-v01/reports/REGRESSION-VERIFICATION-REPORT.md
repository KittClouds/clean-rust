# DV-WM-01C Stage C7 Regression & Independent Verification Report

- **Campaign:** `discovery-virus-wm-01c-integrity-and-economics-of-experience-v01`
- **Pinned Generation:** `DVRVGEN2` (`877,755` B, SHA-256 `91723528479ca78a3586fc4469040ba76a8e37992d7f40d82a34833a368462bb`)
- **Authorized Natural Population Exercised:** `326` `DA-REG` + `160` clean `DA-SELECT` (`486` docs, `245,935` P6 candidates; `4` tainted CRAFT excluded; `1,285` Re2 M1 edges stripped)
- **Negative Controls Verdict:** **`46/46` PASS** (`0` FAIL) in `4.56 s`
- **Test Sweep:** `cargo test --lib`: **`97/97` PASS**; `cargo test --test wm01c_negative_controls`: **`8/8` PASS**
- **Static Source Audit:** `19` operational modules scanned (`0` leakage hits), `65` total `src/**/*.rs` files scanned (`0` forbidden path open hits), `WM-01B` untouched (`130` files verified).

## 1. Mandatory Negative Controls (`WC-NC01..WC-NC46`)

| Control | Name | Status | Verified Evidence Summary |
|---|---|---|---|
| `WC-NC01` | Frozen generation integrity | **PASS** | DVRVGEN2=877755 B, SHA-256 verified, RV_E2==RV_E3 0/30587 candidate diffs across 11 docs |
| `WC-NC02` | Source and executable identity | **PASS** | 19 operational modules hashed, verifier exe hashed (2182144 B), WM-01B untouched (130 files checked) |
| `WC-NC03` | Protected population isolation | **PASS** | 0 operational gold/protected leakage hits across 19 modules, 0 forbidden path opens across 65 src files, 4 CRAFT quarantined, 1285 M1 edges stripped |
| `WC-NC04` | Cross-bank authority | **PASS** | DA-REG=326, DA-SELECT=160 clean (4 CRAFT blocked, 14 LA02 guarded, GUM_court_mental blocked), SHA-256 verified |
| `WC-NC05` | Transition-unit reconciliation | **PASS** | DA-SELECT 94 vs 89 (+5), DA-REG 315 vs 340 (-25), 0 unexplained |
| `WC-NC06` | Original unrestricted reference behavior | **PASS** | Manifest 0 decision diffs on 486 natural docs & 48 synthetic above-cap diffs; live CRAFT_clean(6)=0 diffs, synthetic above-cap 24x25=1 decision diffs |
| `WC-NC07` | Cap-48 boundary semantics | **PASS** | Exact 0 diffs at M=47,48 and deterministic pruning divergence at M=49,64 |
| `WC-NC08` | Cap-576 boundary semantics | **PASS** | Exact 0 diffs at prod=575,576 and deterministic pruning divergence at prod=577,600 |
| `WC-NC09` | Quality and benchmark implementation identity | **PASS** | Zero-copy bench engine == quality demand & Phase B ref on W1_shortrun (1233 cands, disp_diffs=0, prob_diffs=0, op_dd_diffs=0, fast_disp_diffs=0); manifest 24x10x90 verified |
| `WC-NC10` | Exact lazy relationship equivalence | **PASS** | Live 486/486 docs (245935 cands): Offline 0/0 diffs, Causal 0/0 diffs vs Phase B DR7_SP7_RG3 |
| `WC-NC11` | Witness ordering | **PASS** | Forward vs reversed edge load produced 0/25 witness ordering diffs on atlas:document:gum:GUM_academic_art |
| `WC-NC12` | Competing-binding preservation | **PASS** | CompetingPreserving under R=2 retained 2 distinct classes across 2 slots |
| `WC-NC13` | Unicode coordinates | **PASS** | 7 UTF-8 candidates valid on char boundaries, interior byte rejected, 0 parity diffs |
| `WC-NC14` | Span-handle overflow protection | **PASS** | WitnessHandle rejects u32::MAX/usize::MAX; checked_u32 rejects > u32::MAX cleanly |
| `WC-NC15` | Encoded key collisions | **PASS** | 503 distinct keys interned with 0 false merges and 100% exact byte-equality roundtrip |
| `WC-NC16` | Empty-index early exit | **PASS** | AT1 triggered 378 empty-bucket exits across 20 DA-REG docs with 0 semantic diffs vs AT0 |
| `WC-NC17` | Disabled-memory fallback | **PASS** | DR0_FROZEN_BASELINE matched frozen RV_E3 on 23798 cands with 0 interventions |
| `WC-NC18` | No-witness zero correction | **PASS** | Singleton document with zero eligible witnesses yielded Delta s == 0.0 and 0 disp changes |
| `WC-NC19` | Strict prefix invariance | **PASS** | 10 natural docs midpoint-truncated: 0/118 memory-layer diffs, 0/2001 horizon-safe (sid<=k_P-3) E2E diffs |
| `WC-NC20` | Suffix-induced regime perturbation | **PASS** | Global OOO shifted by 0.932, yet PrefixRegimeAccumulator had 0 telemetry diffs & RG-C7 causal had 0 prefix diffs |
| `WC-NC21` | Future alias exclusion | **PASS** | Offline saw 1 future alias witness for CERN; Causal DD3_CAP3 & AttentionController read 0 future aliases |
| `WC-NC22` | Future cardinality leakage | **PASS** | +55 future 'Meridian' mentions caused 0 diffs on strict causal DD3_CAP2 and 0 diffs on target c2 under DD3_CAP3 causal |
| `WC-NC23` | Target self-evidence exclusion | **PASS** | 0/1726 bundles across 25 natural docs contained self or overlapping spans |
| `WC-NC24` | Cross-class overlap dependence | **PASS** | 3 overlapping cross-class hypotheses collapsed to 1 physical group with total weight 0.8550 <= 1.0 |
| `WC-NC25` | Legitimate nested entity preservation | **PASS** | 'New York' inside 'New York Times' preserved as 2 separate groups (genuine_nested=1) |
| `WC-NC26` | Duplicate witness amplification | **PASS** | 4 identical-span witnesses deduplicated into 1 physical group (N_eff=1, dup_pairs=6) |
| `WC-NC27` | Incorrect high-confidence anchor | **PASS** | SP7 preserved confident target (g=0.0); opposed anchor triggered abstained_conflict (g=0.0); 20% IncorrectValues corruption ran cleanly (0 disp changes) |
| `WC-NC28` | Conflicting same-surface identities | **PASS** | Homonymous 'Jordan' abstained_conflict=true; unambiguous 'Paris' rescued to Place=true |
| `WC-NC29` | No corrected-output feedback | **PASS** | c2 read strictly frozen Pass-1 witness count=1 (0 Pass-2 feedback cascade, g=0.0) |
| `WC-NC30` | Long-gap retention | **PASS** | Witness retained across 66-sentence gap: read=1, g=0.2198, post=EntityTyped(Org) |
| `WC-NC31` | Unrelated intervening writes | **PASS** | Anchor survived 120 unrelated entity writes: read=1, g=0.1238 |
| `WC-NC32` | Competing scope behavior | **PASS** | CompetingBindingRetention rescued across sec 0->2 (g=0.8591) while GlobalResetOnSection reset (1 resets, g=0.0) |
| `WC-NC33` | Repeated-read non-mutation | **PASS** | 50 consecutive reads left register SHA-256 (90fc3e41d69d) & byte accounting invariant |
| `WC-NC34` | Deterministic capacity and eviction | **PASS** | Bounded capacity (R=2, max_keys=8) evicted 48 entries deterministically (active_keys=8, SHA-256 identical) |
| `WC-NC35` | Document reset | **PASS** | Arena reset cleared 20 keys -> 0; reused vs fresh arena on atlas:document:craft-v5:11897010 produced 0/138 diffs |
| `WC-NC36` | Generation-change isolation | **PASS** | All 4 operational entrypoints failed loudly with GenerationMismatch on wrong ID or SHA-256 |
| `WC-NC37` | Independent gate exercise | **PASS** | G1(adm=212,reg_rej=30), G2(at2=143,ambig=33), G3(stage1=1), G4(pres=64,inter=7), RG-C0..C7 exercised |
| `WC-NC38` | High-confidence error recruitment | **PASS** | 5/5 fixtures passed; lossless AT2 made 0 overrides; AT5 fired 2 contradiction overrides; WC_NC38_RISK_05 honestly verified |
| `WC-NC39` | Exact stopping correctness | **PASS** | AT1+AT2 vs AT0 on 30 real docs: 0 diffs, postings reduced 32285 -> 3268 (1256 AT2 exits) |
| `WC-NC40` | Policy stopping opportunity accounting | **PASS** | Regret fields verified across 9 DA-REG / 8 DA-SELECT arms, EXPOSED_DEVELOPMENTAL_SELECT tagged, live AT3 skips=30, AT6 budget skips=28 |
| `WC-NC41` | Evaluator perturbation invariance | **PASS** | Perturbing doc_id across 10 real docs produced 0 diffs in DD3_CAP3, DD4, and AT7 |
| `WC-NC42` | Partial-annotation integrity | **PASS** | Re-DocRED P_cons=37.45% vs P_ver=38.84% & UNK=97 reported separately; operational JSONL has 0 partial-annotation fields |
| `WC-NC43` | Complete physical accounting | **PASS** | 240 cells (24x10) x 90 obs verified, 240 steady-state alloc & peak WS records, net_TP=25 (774.14 B/net_TP), both files <= 2 MiB |
| `WC-NC44` | Scaling and resource-bound behavior | **PASS** | 10/10 FastDoc+Reset < 2.0ms; 0 extra steady allocs on DD4 (24/24) & W1_shortrun DD3 (live 0 alloc/0 realloc); max peak arena=1078056 B (<=1.1 MB); DD3 >8-witness overflow on 2 extreme stress workloads |
| `WC-NC45` | Final deterministic replay | **PASS** | 2 independent fresh-engine replays across 4 arms (10 natural docs + W1_shortrun) matched bit-for-bit |
| `WC-NC46` | Registration and lineage pre-flight readiness | **PASS** | 20 existing deliverables present, 20 JSONs valid & <=2MiB, max 14/dir (<=40), 0 filename/secret violations, WM-01B untouched |

## 2. Deterministic Replay Digests (`WC-NC45`)

| Arm | Run 1 SHA-256 | Run 2 SHA-256 | Match |
|---|---|---|---|
| `AT7_COMPOSITE_OFFLINE` | `6244ec53973066dfa5195553` | `6244ec53973066dfa5195553` | EXACT |
| `DD3_CAP3_AT1_AT2_CAUSAL` | `46675d32990eda27809f60ee` | `46675d32990eda27809f60ee` | EXACT |
| `DD3_CAP3_AT1_AT2_OFFLINE` | `e4d2f2e4045a64de0a30c5c8` | `e4d2f2e4045a64de0a30c5c8` | EXACT |
| `DD4_AQ027_OFFLINE` | `76b7ae048208ca95bb6e0d76` | `76b7ae048208ca95bb6e0d76` | EXACT |

## 3. Stage C7 Artifact Hashes

- `receipts/NEGATIVE-CONTROL-RECEIPT.json`: `21383` B, SHA-256 `4b7fe4df895ba2b616249bf8df0db36e57b504d2800f7b2718d05fbcfdb92a90`
- `receipts/INDEPENDENT-VERIFICATION-RECEIPT.json`: `5234` B, SHA-256 `16be701f97bcfb682ede1d5f823eed942a3a279ad5e06bc2f75b615206446a94`
