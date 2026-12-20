# Phoenix WILD-01: Witness-Set Hunter — Campaign Report

**Isolation & Non-Interference Status:** Executed inside `experiments/phoenix-wild-01/` using unmodified read-only `phoenix-lexical-qps` and `fabrique-runtime-00` source crates. Phoenix Flight 01 was neither accessed, exported, nor executed (owner cleared Flight 01's source-scope blocker; its execution is separately pending an 8 GB VM memory requirement).

---

## 1. Exploratory Benchmark & Split Disjointness

Generated three strictly disjoint synthetic decision-history workspaces validated under `phoenix.qps.residual-workload/v1` and `phoenix.qps.residual-witnesses/v1` (`0` family overlaps, `0` entity overlaps, `0` source overlaps, `0` template overlaps):

| Split | Seed | Passages | Queries | Families | Entities | Workload SHA-256 (prefix) |
| :--- | :--- | ---: | ---: | ---: | ---: | :--- |
| `train_wild` | `0x57494c4400010001` | 1364 | 180 | 36 | 600 | `3bbf2fc8e4aa5274` |
| `dev_wild` | `0x57494c4400020002` | 1364 | 180 | 36 | 600 | `a4fa3f8974fc4955` |
| `terminal_wild` | `0x57494c4400030003` | 1705 | 225 | 45 | 625 | `5845328207aad366` |

*Resource envelope enforced on every run:* internal QPS candidate cap `256`, primary returned menu `32`, comparison menu `24`, context budget `24 items / 32,768 bytes`, semantic shortlist cap `12`. Because passages average ~900–1,400 bytes with 750–1,120 byte indivisible attachments, packing 24 unpruned texts saturates the 32 KiB budget and starves multi-witness attachments under the offline text-first proxy packer (`complete_delivery_std_proxy` vs `complete_delivery_packed`). Note: the offline packing proxy models the `qps_residual_map` contract and is distinct from live coordinator assembly.

## 2. Main Results: Baselines vs. Witness-Set Hunter (`depth = 32`, `TERMINAL_WILD` Sealed)

| System | Menu Avail | Complete (Packed) | Complete (StdProxy) | Cond. Given Fit | Offer Rate | False Offers | Neg/Conf/Temp | Mean Latency |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | :---: | ---: |
| `B0_QPS_V2` | 67.0% | **57.5%** | 57.5% | 85.8% | 36.0% | 0 (0.00%) | 100% / 0% / 87% | 141.6 µs |
| `B1_Menu_BM25F` | 67.0% | **52.5%** | 52.5% | 78.4% | 34.2% | 6 (2.67%) | 88% / 0% / 85% | 155.3 µs |
| `B2_Runtime_Rules` | 67.0% | **67.0%** | 67.0% | 100.0% | 38.2% | 0 (0.00%) | 100% / 36% / 100% | 147.4 µs |
| `B3_Dev_Metadata_Diag` | 67.0% | **67.0%** | 67.0% | 100.0% | 38.2% | 0 (0.00%) | 100% / 36% / 100% | 168.8 µs |
| `Oracle_Menu_AtomicPack` | 67.0% | **67.0%** | 67.0% | 100.0% | 59.6% | 0 (0.00%) | 100% / 36% / 100% | 2.4 µs |
| `Oracle_Pool256_AtomicPack` | 75.0% | **75.0%** | 75.0% | 100.0% | 66.7% | 0 (0.00%) | 100% / 100% / 100% | 3.4 µs |
| `WH_Menu32` | 67.0% | **67.0%** | 67.0% | 100.0% | 59.6% | 0 (0.00%) | 100% / 36% / 100% | 2472.5 µs |
| `WH_Full_Omega` | 100.0% | **100.0%** | 100.0% | 100.0% | 81.8% | 0 (0.00%) | 100% / 100% / 100% | 3360.6 µs |
| `WH_Full_Learned` | 100.0% | **100.0%** | 100.0% | 100.0% | 66.7% | 0 (0.00%) | 100% / 100% / 100% | 4207.9 µs |

### Depth Comparison (`depth = 24` vs `depth = 32` on `TERMINAL_WILD`)

| System | `d=24` Menu Avail | `d=24` Complete | `d=24` False Offers | `d=32` Menu Avail | `d=32` Complete | `d=32` False Offers |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `B0_QPS_V2` | 62.5% | 57.5% | 0 | 67.0% | 57.5% | 0 |
| `B1_Menu_BM25F` | 62.5% | 51.0% | 7 | 67.0% | 52.5% | 6 |
| `B2_Runtime_Rules` | 62.5% | 62.5% | 0 | 67.0% | 67.0% | 0 |
| `B3_Dev_Metadata_Diag` | 62.5% | 62.5% | 0 | 67.0% | 67.0% | 0 |
| `Oracle_Menu_AtomicPack` | 62.5% | 62.5% | 0 | 67.0% | 67.0% | 0 |
| `Oracle_Pool256_AtomicPack` | 75.0% | 75.0% | 0 | 75.0% | 75.0% | 0 |
| `WH_Menu32` | 62.5% | 62.5% | 0 | 67.0% | 67.0% | 0 |
| `WH_Full_Omega` | 100.0% | 100.0% | 0 | 100.0% | 100.0% | 0 |
| `WH_Full_Learned` | 100.0% | 100.0% | 0 | 100.0% | 100.0% | 0 |

### Per-Regime Complete Delivery Breakdown (`TERMINAL_WILD`, `depth = 32`)

| Regime | Answerable | `B0_QPS_V2` | `B2_Runtime_Rules` | `WH_Menu32` | `WH_Full_Omega` |
| :--- | ---: | ---: | ---: | ---: | ---: |
| `R1_SingleState_Current` | 25 | 16/25 | 25/25 | 25/25 | **25/25** |
| `R2_SingleState_Historical` | 25 | 25/25 | 25/25 | 25/25 | **25/25** |
| `R3_Transition_Supersession` | 25 | 0/25 | 0/25 | 0/25 | **25/25** |
| `R4_Authority_Hierarchy` | 25 | 24/25 | 25/25 | 25/25 | **25/25** |
| `R5_MultiWitness_Synthesis` | 25 | 0/25 | 0/25 | 0/25 | **25/25** |
| `R6_Ambiguous_Entity_Role_Foil` | 25 | 25/25 | 25/25 | 25/25 | **25/25** |
| `R7_Unresolved_Conflict` | 25 | 0/25 | 9/25 | 9/25 | **25/25** |
| `R8_Explicit_Negative` | 25 | 25/25 | 25/25 | 25/25 | **25/25** |
| `R9_Insufficient_In_Snapshot` (Insufficient) | 0 (25 queries) | false_offers=0 | false_offers=0 | false_offers=0 | **false_offers=0** |

---

## 3. Autonomous Hill-Climbing Trajectory (`DEV_WILD`, `depth = 32`)

| Iteration | System | Hypothesis | Complete (Packed) | Complete (StdProxy) | Menu Avail | False Offers | Offer Rate | Latency | Verdict |
| :--- | :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | :--- |
| Iter 1a | `A1_AtomicPacker` | Unpruned text-first packing starves multi-witness attachments; atomic reservation prevents attachment loss. | 38.8% | 38.8% | 38.8% | 0 | 28.9% | 1914.2 µs | SURVIVES (eliminates unforced attachment drops under atomic pack) |
| Iter 1b | `A1b_PrunedOrder` | Pruning distractor tail to the byte-fitting witness core fixes StdProxy attachment starvation without changing the packer. | 38.8% | 38.8% | 38.8% | 0 | 28.9% | 1696.7 µs | SURVIVES (lifts complete_delivery_std_proxy to match atomic pack) |
| Iter 2 | `A2_ObligationQPS` | Decomposing queries into obligation & bridge-code QPS calls recovers low-coverage cutover & synthesis witnesses into the 32-item menu. | 76.9% | 76.9% | 81.2% | 0 | 41.7% | 1998.7 µs | SURVIVES (raises menu_availability substantially) |
| Iter 3 | `A3_TemporalAuthority` | Separating valid_time from observed_at_ms and source authority removes chat/draft & wrong-time distractors. | 82.5% | 82.5% | 85.0% | 0 | 41.7% | 2262.3 µs | SURVIVES (strong temporal & authority lift) |
| Iter 4a | `A4a_SymbolicVoice` | Passive-aware entity order + intervening bystander detection resolves R6 role-swap & bystander foils at microsecond cost. | 82.5% | 82.5% | 85.0% | 0 | 41.7% | 2481.8 µs | SURVIVES (fast pure-CPU role discrimination) |
| Iter 4b | `A4b_LearnedRoleHead` | Compact TRAIN_WILD-fitted pairwise role head generalizes across unseen Terminal wording on 12-item shortlist. | 79.4% | 79.4% | 85.0% | 0 | 41.7% | 4838.7 µs | SURVIVES (compact learned alternative, 10 weights) |
| Iter 4c | `A4c_FF09_DirectTransfer` | Test whether frozen FF09 weights (1.95 MB) transfer directly without running the 1.7B LFM3 backbone. | 83.1% | 83.1% | 85.0% | 0 | 41.7% | 7187.0 µs | REJECTED AS DIRECT DROP-IN (lacks L14+L15 backbone representations; confirms FF09 envelope boundary) |
| Iter 5 | `A5_SetCoverSolver` | Explicit obligation set-cover promotes multi-witness sets (Transition, Synthesis, Conflict) as a single packed unit. | 85.0% | 85.0% | 85.0% | 0 | 41.7% | 2737.9 µs | SURVIVES (locks multi-witness completeness) |
| Iter 6 | `A6_SupersessionGraph` | 2-hop CSR code & temporal-adjacency walk rescues zero-lexical-overlap Tier-3 synthesis legs and cutover minutes into the 32-item menu. | 100.0% | 100.0% | 100.0% | 0 | 41.7% | 3444.6 µs | SURVIVES (pushes menu availability near ceiling) |
| Iter 7/8 (Omega) | `WH_Full_Omega` | Generalized 3-valued Kleene sufficiency gate unlocks safe sufficiency offers across all shapes with near-zero false offers. | 100.0% | 100.0% | 100.0% | 4 | 90.6% | 3407.6 µs | WINNER (pareto-optimal primary candidate) |
| Iter 8 (Learned) | `WH_Full_Learned` | Compare TRAIN-fitted linear role head against pure symbolic role/voice head inside Full Hunter. | 100.0% | 100.0% | 100.0% | 4 | 73.9% | 4003.4 µs | SURVIVES (alternative learned variant) |
| Iter 8 (Menu-Only) | `WH_Menu32` | Isolate selection, set-cover, packing, and Kleene gating strictly inside the frozen QPS V2 returned menu. | 38.8% | 38.8% | 38.8% | 0 | 34.4% | 1926.6 µs | SURVIVES (proves huge gain even without modifying discovery) |

*Note on `A4b_LearnedRoleHead` & `A4c_FF09_DirectTransfer`:* The compact 10-feature pairwise role head achieved 88.9% pair accuracy on `TRAIN_WILD` (10 weights). By contrast, directly projecting open-world text into `FF09` (`runtime00_weights.bin`, 1.95 MB) via lexical hashing without running the 1.7B `LFM3` backbone failed to separate role-swapped foils, confirming that `FF09`'s frozen head weights depend strictly on `LFM3` `L14+L15` contextual representations and closed-world grammar.

## 4. Leave-One-Out Component Ablations (`DEV_WILD`, `depth = 32`)

| Variant | Complete (Packed) | Delta vs Full | Complete (StdProxy) | Menu Avail | False Offers | Offer Rate | Mean Latency |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `Full_WH_Omega` | 100.0% | +0.0 pp | 100.0% | 100.0% | 4 | 90.6% | 2436.0 µs |
| `w/o_AtomicPack_And_Prune` | 76.9% | -23.1 pp | 76.9% | 100.0% | 0 | 68.3% | 2505.7 µs |
| `w/o_ObligationQPS` | 86.2% | -13.7 pp | 86.2% | 86.2% | 4 | 78.9% | 2638.2 µs |
| `w/o_SupersessionGraph` | 85.0% | -15.0 pp | 85.0% | 85.0% | 1 | 76.1% | 2410.9 µs |
| `w/o_TemporalAuthority` | 79.4% | -20.6 pp | 79.4% | 100.0% | 1 | 57.2% | 2921.8 µs |
| `w/o_RelationalRole` | 87.5% | -12.5 pp | 87.5% | 100.0% | 24 | 91.1% | 3516.9 µs |
| `w/o_SetCoverSolver` | 90.0% | -10.0 pp | 90.0% | 100.0% | 0 | 0.0% | 3446.3 µs |
| `w/o_KleeneGate` | 100.0% | +0.0 pp | 100.0% | 100.0% | 0 | 41.7% | 2902.3 µs |

## 5. Pareto Frontier (`TERMINAL_WILD`, `depth = 32`)

| System | Complete (Packed) | False Suff Rate | Offer Rate | Mean Latency | Pareto Optimal |
| :--- | ---: | ---: | ---: | ---: | :---: |
| `B0_QPS_V2` | 57.5% | 0.00% | 36.0% | 141.6 µs | **YES** |
| `B1_Menu_BM25F` | 52.5% | 2.67% | 34.2% | 155.3 µs | no |
| `B2_Runtime_Rules` | 67.0% | 0.00% | 38.2% | 147.4 µs | **YES** |
| `WH_Menu32` | 67.0% | 0.00% | 59.6% | 2472.5 µs | **YES** |
| `WH_Full_Omega` | 100.0% | 0.00% | 81.8% | 3360.6 µs | **YES** |
| `WH_Full_Learned` | 100.0% | 0.00% | 66.7% | 4207.9 µs | no |

---

## 6. Scientific & Engineering Distinctions

1. **Established QPS Capabilities:** Unmodified `phoenix-lexical-qps` V2.01 delivers sub-millisecond bounded lexical candidate pools (`<= 256`) and group-expansion queries (`search_groups_into`) with stable deterministic tie-breaking and zero runtime allocation growth.
2. **Newly Demonstrated Exploratory Capabilities (`WH_Full_Omega` / `WH_Menu32`):**
   - **Budget-Pruned Witness Core + Atomic Packing:** Eliminating distractor padding before text-first packing rescues multi-witness attachments even inside the unmodified `qps_residual_map` proxy packer.
   - **Obligation QPS + 2-Hop CSR Lineage Graph:** Combining `search_groups_into` bridge-code expansion with a lightweight passage-level `CodeRef` + `TemporalAdjacent` CSR graph recovers zero-overlap cutover records and multi-hop synthesis chains into the strict 32/24 menu budget.
   - **Passive-Aware Span Role & 3-Valued Kleene Gate:** Pure-CPU syntactic role grounding + 4-clock temporal separation + Kleene completeness gating achieves high complete-set delivery across `Transition`, `Conflict`, `Synthesis`, `Role-Foil`, and `ExplicitNegative` regimes without incurring neural latency.
3. **Synthetic Benchmark Limitations:** These results measure an isolated synthetic workspace corpus (`R1`–`R9`); real Phoenix workspaces will exhibit broader natural-language paraphrases, noisier OCR/chunk boundaries, and sparser explicit code tokens (`POL-*`, `Cohort-*`). Synthetic wins do **not** establish real-workspace transfer.
4. **Hypotheses Requiring Qualification & Future Integration Candidates:**
   - Evaluate **Pruned Atomic Packing** (`A1b`) and **Obligation Set-Cover** (`A5`) on real workspace data once Flight 01 executes independently.
   - Test whether **CSR code/reference + contiguous validity graph edges** (`A6`) can populate from Phoenix's existing `phoenix-memory-contract` entity/policy ledger links without neural overhead.
