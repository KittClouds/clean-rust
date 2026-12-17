# REALITY V-A · R05 GRAPH CORRESPONDENCE ATLAS

**Corpus Anchor:** `C:/code land/clean-rust/docs/shortrun.md` (`159,398 B`, SHA-256 `46e0435a6946baa60b00ba15ea30d222e78c04078cab02095477695bdb3fa7e3`)  
**Registry Anchor:** `C:/phoenix-data/phoenix-library-shell-integrated-20261203-r05/entity-registry-v1.json` (`86` entities; SHA-256 `d8f8fde2f019a98d34646cd9954015091db2fdf4df4bf08e60d130735ef0c9b7`; seeded as `87` entries with `1` hidden custody control `local_id=9999` `"Chronos"` in Reality V)  
**Machine-Readable Companion:** [REALITY-V-GRAPH-CENSUS.json](file:///C:/mafp/experiments/memory-ascent-ii-06-the-joining-v01/docs/REALITY-V-GRAPH-CENSUS.json) · Tour Receipt: [REALITY-V-TOUR-RECEIPT-V01.json](file:///C:/mafp/experiments/memory-ascent-ii-06-the-joining-v01/receipts/REALITY-V-TOUR-RECEIPT-V01.json)

---

## 1. Master Comparison Matrix Across Arms A–E

### 1.1 Historical R05 References (Arms A, B0, B1)

| Metric / Responsibility | Arm A: Frozen R05 Hybrid (`run-002`) | Arm B0: R05 w/o NER & w/o `user_entities` | Arm B1: R05 Deterministic w/ 86 Registry Entities |
| :--- | :--- | :--- | :--- |
| **Geometry** | `10` ch / `1,014` para / `2,361` sent / `394` chunks | Same (`394` chunks) | Same (`394` chunks) |
| **Structural Graph Edges** | `3,779` (`ch=10, para=1,014, sent=2,361, chunk=394`) | `3,779` | `3,779` |
| **Entities / Distinct w/ Hits** | `86` / `86` (`ner_entities=86`) | `0` / `0` | `86` / `55` (`14` w/ Speaker) |
| **Mentions** | `1,115` (`ner=1,115`, `registry_name=0`, `accepted_evidence=4`) | `0` (note: `entity-registry-v1.json` has `user_tagged=false`, so R05 drops all Alex/speaker hits) | `1,158` unique capitalized Alex hits (`1,364` raw hits, `100` surfaces) |
| **Evidence Population** | `1,115` (`Other=1,115`, `Speaker=0`) | `0` | `1,616` (`Other=1,158`, `Speaker=458`) |
| **Quote Attributions** | Not materialized as speaker evidence in A (`Speaker=0`) | `0` | `917` quotes (`Direct=235, ActionBeat=214, CarryForward=9, Unresolved=459` -> `458` speaker hits) |
| **Events / Episodes** | `232` events / `41` episodes (`87` memberships) | `0` / `0` | `300` events / `59` episodes (`134` memberships) |
| **Relationships / Temporal / Causal / MemoryState** | `73` / `76` / `7` / `41` | `0` / `0` / `0` / `0` | `82` / `113` / `11` / `40` |
| **Contextual Evidence** | `45` (`same_sentence=41`, `same_paragraph_g2=12`) | `0` | `0` *(omitted in standalone probe: `contextual_selection` lives in private `phoenix-app-core`)* |
| **NLI** | `59` candidates / `59` adjudications (`0` promotions) | N/A | Omitted |
| **Scene Graph Output** | `5,497` nodes / `6,855` edges (`603` overlay) | `3,780` nodes / `3,779` edges (`0` overlay) | `6,087` nodes / `7,996` edges (`739` overlay) |

### 1.2 Memory Ascent Reality Arms (C, D, E) Under `pharos_activate(profile="v3", structural=true)`

| Metric | Arm C (Native Exact) | Arm C (Native Composed) | Arm D (R05 Exact) | Arm D (R05 Composed) | Arm E (Dual Composed) |
| :--- | ---: | ---: | ---: | ---: | ---: |
| **Provider ID** | `native.reality.structural/v1` | `native.reality.structural/v1` | `phoenix.r05.structural/v1` | `phoenix.r05.structural/v1` | `dual.reality+r05.structural/v1` |
| **Chapters / Paragraphs** | `10` / `1,014` | `10` / `1,014` | `10` / `1,014` | `10` / `1,014` | `10` / `1,014` |
| **Sentences** | `2,455` | `2,455` | **`2,361`** | **`2,361`** | `2,455` |
| **Structural Regions** | `404` | `404` | **`394`** | **`394`** | **`798`** (`404+394`) |
| **Quotes / Attributions** | `917` / `917` | `917` / `917` | `917` / `917` | `917` / `917` | `917` / `917` |
| **Identities (Active / w/ Occurrences)** | `86` / `82` | `86` / `82` | `86` / `82` | `86` / `82` | `86` / `82` |
| **Occurrence Nodes (Exact ALEX)** | `2,117` | `2,117` | `2,117` | `2,117` | `2,117` *(zero dup)* |
| **Structural Witnesses (NFA)** | `0` | `231` | `0` | `231` | `231` |
| **Approximate Proposals (LEV)** | `0` | `4` | `0` | `4` | `4` |
| **Zipper Observations** | `2,117` | `2,352` | `2,117` | `2,352` | `2,352` *(zero dup)* |
| **Cross-Layer Observations** | `0` | `0` | `0` | `0` | `2,352` |
| **Multi-Region Observations (Crossings)** | `380` | `414` | `297` | `340` | `2,352` |
| **Capture <-> Obs Links** | `0` | `159` | `0` | `159` | `159` |
| **Competing Interpretation Spans** | `809` | `809` | `809` | `809` | `809` |
| **Event Nodes / Role Bindings** | `358` / `1,631` | `396` / `1,760` | `361` / `1,639` | `398` / `1,768` | `396` / `1,760` |
| **Episode Nodes (Anti-Chain Prevented)** | `95` (`0`) | `112` (`6`) | `93` (`1`) | `111` (`6`) | `97` (`0`) |
| **Relationships / Temporal / Causal / Contextual** | `109`/`131`/`12`/`76` | `109`/`118`/`12`/`76` | `110`/`130`/`12`/`76` | `110`/`118`/`12`/`76` | `109`/`118`/`12`/`76` |
| **Implicit Structural Edges Avoided (CSR)** | `7,762` | `7,762` | `7,554` | `7,554` | `8,550` |
| **Materialized Graph Nodes / Explicit Edges** | `4,023` / `5,673` | `4,313` / `5,840` | `4,015` / `5,678` | `4,305` / `5,848` | `4,692` / `5,799` |
| **Neural Candidate Nodes** | `0` | `0` | `0` | `0` | `0` |

*Attribution breakdown across Reality Arms C/D/E (sample inspected in census): same `917` quote spans with `Direct`, `ActionBeat`, `CarryForward`, and `Unresolved` classifications (`Ambiguous` explicitly tracked rather than collapsed into single speaker edge).*  
*Reality Tour Wall Clock (warm gateway roundtrip on release build): Native Exact `151,479 us`, Native Composed `363,888 us`, R05 Exact `318,033 us`, R05 Composed `372,480 us`, Dual Composed `259,820 us`.*

---

## 2. Fixed-Observation Geometry Isolation (`REALITY V-A` §5)

Using `execute_projection_from_fixed_acquisition` in [reality_v.rs](file:///C:/mafp/experiments/memory-ascent-ii-06-the-joining-v01/organ/crates/pharos-reality/tests/reality_v.rs), we held the Three-Eyes `PartitionedAcquisition` fixed (`1,625` zipper observations: `1,535` exact occurrences + `90` structural witnesses across `86` identities) and varied **only** `StructuralGeometryProvider`:

| Fixed-Acquisition Metric | Native (`FIXED_ACQ_ISO_C`) | Phoenix R05 (`FIXED_ACQ_ISO_D`) | Dual Exploratory (`FIXED_ACQ_ISO_E`) |
| :--- | ---: | ---: | ---: |
| **Sentences / Regions** | `2,455` / `404` | `2,361` / `394` (`-94` / `-10`) | `2,455` / `798` (`404+394`) |
| **Multi-Region Observations** | `284` | `223` (`-61`) | `1,625` (dual layer membership) |
| **Zipper Obs / Occurrences / Witnesses / Quotes / Attributions** | `1,625`/`1,535`/`90`/`917`/`917` | `1,625`/`1,535`/`90`/`917`/`917` (**identical**) | `1,625`/`1,535`/`90`/`917`/`917` (**identical**) |
| **Events / Role Bindings** | `379` / `1,612` | `381` (`+2`) / `1,620` (`+8`) | `379` / `1,612` |
| **Episodes (Anti-Chaining Prevented)** | `102` (`1`) | `101` (`2`) | `91` (`0`) |
| **Relationships / Temporal / Causal / Contextual** | `106`/`123`/`12`/`72` | `107` (`+1`)/`123`/`12`/`72` | `106`/`123`/`12`/`72` (**identical `G²`!**) |
| **Nodes / Explicit Edges** | `3,558` / `3,912` | `3,550` / `3,918` | `3,941` / `3,881` |
| **Implicit Structural Edges Avoided** | `7,762` | `7,554` | `8,550` |

**Causal Attribution of Differences (Geometry Only):**
1. **Occurrence & Identity Invariance:** Changing geometry between Native (`404`) and R05 (`394`) changes **zero** exact occurrences (`2,117` in composed, `1,535` in fixed-acq) and **zero** identity manifestations (`82` distinct entities matched out of `86`) because recognition executes on original document UTF-8 bytes inside `65,536 B` `PartitionPlan` windows.
2. **Events, Roles & Relationships (+2 Events, +1 Relationship under R05):** R05 merges `94` dialogue/abbreviation-adjacent sentence breaks (`2,361` vs `2,455` sentences), bringing two clause pairs inside the same R05 sentence window that Native split across adjacent sentences. That adds `2` local event cue firings (`396 -> 398` composed; `379 -> 381` fixed-acq), `+8` role bindings, and `+1` explicit sentence-local relationship (`109 -> 110` composed; `106 -> 107` fixed-acq).
3. **Contextual Population Stability (`76` Composed / `72` Fixed-Acq):** Because both geometries share exact `1,014` paragraphs and only alter `94` sentence boundaries, paragraph-level `G²` log-likelihood denominators (`same_paragraph_g2`) remain completely invariant, while `DualGeometryProvider` explicitly deduplicates `contextual_links` (`76` composed / `72` fixed-acq — zero statistical double counting).
4. **Episode Continuity Difference in Arm E (`97` vs `112` / `111`):** In Arm E, observations belong to regions from both layers, which alters primary/multi-region continuity predicates between consecutive events. This shows why **Arm E should remain exploratory and disabled by default** unless an application explicitly studies cross-layer boundary disagreement.

---

## 3. Historical R05 vs. Reality Architecture Correspondence Summary

| Territory | R05 Mechanism | Reality V Equivalent & Difference |
| :--- | :--- | :--- |
| **Raw Structural Observations** | Explicit `StructuralEdge` rows in `.pgg2` (`3,779` edges + `2,833` chunk memberships) | Compact CSR / interval derivation avoids `7,554`–`8,550` explicit edges while preserving lossless structural queries |
| **Recognition Authority** | R05 Arm A relied exclusively on NER (`1,115` mentions) when `user_tagged=false`; Arm B1 required `user_entities` override | Pharos Three-Eyes (`2,117` ALEX exact + `231` NFA structural captures + `4` LEV proposals = `2,352` conserved observations) runs deterministically without NER |
| **Candidate vs. Truth** | `EntityMention` flags mixed `ner`, `registry_name`, `accepted_evidence`; `59` NLI candidates w/ `0` promotions | Explicit `AuthorityIdentity` (`(authority, namespace, local_id)`) vs `Occurrence` / `StructuralWitness` / `ApproximateProposal` / `NeuralCandidate` (`DerivedCandidate`, never self-promoted) |
| **Attribution & Ambiguity** | Single speaker link or `Unresolved` (`459`); `0` ambiguous candidate lists | Preserves `Direct`, `ActionBeat`, `CarryForward`, `Unresolved`, and **`Ambiguous`** candidate sets (`917` total) |
| **Semantic Richness vs. Count Inflation** | R05 scene graph (`5,497`/`6,087` nodes, `6,855`/`7,996` edges) includes every structural/scene projection node & overlay edge | Reality materializes semantic core cleanly (`4,305`–`4,692` nodes, `5,799`–`5,848` edges) and avoids `7,554`–`8,550` redundant structural containment edges |
| **Unmatched R05 Responsibilities** | ModernBERT NLI adjudication (`59` pairs); `contextual_selection` score thresholds | NLI intentionally omitted in V-A (deferred to V-B policy decision); contextual co-occurrence uses parameter-free `G²` + same-sentence linkage |
