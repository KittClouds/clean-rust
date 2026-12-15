# IG-01 Physical Anatomy V01

## Measurement boundary

Historical IDX-COLD-01 retained-allocation figures are the available quantitative reference for the 100K mixed corpus. They are not current checkout measurements, serialized bytes, RSS, private committed memory, or construction peak. The observed current source selection is bounded by the RG01 manifest; historical binary identity was not recovered. No new diagnostic allocation census was persisted in this attempt.

## Historical P2 100K mixed anatomy

| Component | Logical/capacity bytes | Interpretation |
|---|---:|---|
| Logical posting payload | 49,157,552 | Payload length; not allocation capacity. |
| Posting allocated capacity | 70,282,112 | Includes 21,124,560 bytes capacity slack in posting vectors. |
| Positional representation | 40,115,086 | Layout representation; not a serialized size. |
| Dictionaries and DF | 4,737,588 | Combined historical category. |
| Document metadata and helpers | 9,800,000 | Combined category; individual structures are not reconciled by this table. |
| Total modeled capacity | 124,934,786 | Sum of modeled component capacities. |
| Measured engine live bytes | 124,934,874 | Historical retained engine allocation at the report boundary. |
| Capacity slack, all categories | 22,572,520 | Historical aggregate capacity slack. |
| Model residual | 88 | Measured live minus modeled capacity; unexplained at this granularity. |

The 88-byte residual must remain visible. The 22,572,520-byte aggregate slack is an exact capacity opportunity in that historical accounting, not a demonstrated reclaimable reduction for the current tree. The posting slack alone is 21,124,560 bytes. Do not add those figures together; the posting slack is included in aggregate slack.

## Other historical layouts

For the historical 100K mixed benchmark, retained engine allocation: R0 nested 249.74 MB; P0 flat 211.65 MB; P1 span codec 179.58 MB; P2 document stream 124.93 MB. These measurements passed the tested golden population; P2 had a resolved LONGPROSE slowdown and P0–P2 a narrower supported domain. Historical conversion peaks while the nested representation remained live were R0 375.97 MB, P0 442.25 MB, P1 475.81 MB, P2 445.48 MB. Those peaks are lifecycle measurements, not steady-state footprint.

## Current physical structures observed in source

`DenseIndex` includes external IDs; per-document text, token and attachment sizes; stale flags; lexical dictionary/DF/posting vectors; selected positional layout; alias and morphology dictionaries/postings; helper and temporal data; revision-group count and stale marker; ACQ/V3/entropy state; stem and compound channels; and footprint accounting. `DensePosting` carries `doc:u32` and `impact:f32`; `DensePos` carries `field:u16`, `pos:u32`, `seg:u16`.

The current representation separates term-major acquisition postings from positional structures used for structural scoring. These data structures overlap in the document/term relationship but do not have identical payloads or access order. `PosLayout` is an interface over different physical layouts, not evidence that all structures can be merged without access cost.

## Allocation classes and what remains unknown

| Class | Status |
|---|---|
| Vector logical length versus reserved capacity | Historical aggregate census exists; current diagnostic observation absent. |
| Allocator metadata, fragmentation and alignment | Not isolated by the historical model; the 88-byte residual remains unexplained. |
| Serialized generation size | Not measured by this evidence. |
| Resident/private pages and OS mapping | Not measured as part of historical retained-allocation figures. |
| Query-local scratch | Historical mixed counters report 128 bytes for P1/P2 and 0 for R0/P0; these are old telemetry values and not whole-query allocator counts. |
| Source dependencies | External/source text and mappings remain required for source-bound output and exact reconstruction unless a retained binding is demonstrated. |
| Index construction peak | Historical conversion peak includes simultaneous nested and successor forms; no direct-build alternative tested here. |

## Disposition

The clearest grounded opportunity is to test exact-capacity construction against historical slack, with separate measurement of build peak and serving footprint. This is not authorized as part of IG-01 and is not claimed as a current saving. No hypothetical codec or incidence savings should be summed with it.
