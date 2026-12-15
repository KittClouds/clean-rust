# Accessibility Residual Atlas (`AR-A2`)

**Campaign:** `discovery-virus-dv-00a-03a-accessibility-ridge-v01`  
**Receipt:** `artifacts/receipts/STAGE-A-ACCESSIBILITY-ANATOMY.json`

## 1. Taxonomy Breakdown on `R5_EXPOSED` (`320` Gold Entities, `192` Inaccessible)

| Residual Taxonomy Category | Entity Inaccessibility Only (`192` misses) | End-to-End Pipeline Residuals (`P0 + Frozen A3`) | Observable Mechanism |
|---|---:|---:|---|
| `ABSENT_ANCHOR` | **`112`** | **`112`** | Required `A1` literal contextual trigger absent (`FC01`, `FC02`, `FC03`, `FC04`) |
| `START_MISSING` | **`64`** | **`64`** | Partial/overlapping `A1` candidate matches right boundary without true left start (`FC05` negation prefix intrusion) |
| `END_MISSING` | **`16`** | **`16`** | Overlapping `A1` match begins at start token without right boundary (`FC01` appositive comma gap) |
| `PARTIAL_ACCESS` (primary) | `0` | `0` | Recorded as secondary cause on all `80` (`64 + 16`) `START_MISSING`/`END_MISSING` misses |
| `PAIR_MISSING` | `0` | `0` | — |
| `GEOMETRY_BARRIER` | `0` | `0` | — |
| `LENGTH_LIMIT` | `0` | `0` | `0` entities `> 6` tokens on R5 (`80` explicit `>6` entities tested in `AR_FRESH` `AR09`) |
| `LEXICAL_FILTER` | `0` | `0` | — |
| `BUDGET_DEFERRED` | `0` | `0` | No budget truncation in Stage A (`Stage D` tracks explicit `B01..B04` deferrals separately) |
| `DOWNSTREAM_REJECTION` | `0` | `0` | All `128` accessible R5 entities were admitted by frozen `A3_LOGISTIC` (`P(D|A)=1.0000`) |
| `TYPE_ERROR` | `0` | **`64`** | Accessible & admitted entities assigned wrong entity type under out-of-distribution markers (`P(T|D,A)=0.5000`) |
| `UNRESOLVED` | `0` | `0` | All failures causally attributed |

## 2. Recoverable Partial Spans

Of the `192` inaccessible gold entities on `R5_EXPOSED`, **`80` (`41.67%` of misses)** (`64` `START_MISSING` + `16` `END_MISSING`) possessed at least one overlapping `P0` span (`secondary: PARTIAL_ACCESS`), while **`112` (`58.33%`)** had zero overlapping `P0` candidates (`ABSENT_ANCHOR`) — proving boundary repair alone cannot rescue `R5` without an independent boundary scout.
