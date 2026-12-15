# ORRÆA · Observation Correspondence Specification

**Implementation:** [consolidate.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-mind/src/consolidate.rs)

---

## 1. Typed Correspondence Key (`ObservationCorrespondenceKey`)

Exact text equality does not establish identity or state equivalence. Correspondence is keyed explicitly over:

```rust
pub struct ObservationCorrespondenceKey {
    pub scope: String,
    pub identity_label: String,
    pub role: String,
    pub predicate: String,
    pub value: String,
    pub polarity: AssertionPolarity,      // Positive | ExplicitDenial
    pub modality: AssertionModality,      // Established | Hypothetical | Quoted
    pub branch_id: Option<String>,
    pub holder_id: Option<String>,
    pub disclosure_ordinal: Option<u64>,
}
```

## 2. Temporal Ordering & Separation Rules

- **Slot matching (`same_subject_slot`)**: Requires matching `scope`, `identity_label`, `role`, `predicate`, `branch_id`, and `holder_id`.
- **Interval overlap vs sequence**: Disjoint `event_valid` windows distinguish longitudinal state progression from simultaneous contradiction (`conflicts_with`).
- **Late historical protection (`is_strictly_later_valid`)**: An incoming historical report (`[50, 100]`) referencing an entity whose current head covers `[400, 500]` is preserved historically under `preserved_historical_refs` and `corrects_historical`, leaving `[400, 500]` intact at head.
- **Modality boundaries**: `Quoted` or underspecified observations never trigger premature slot merges or identity conflation (`ConsolidationOutcome::Unresolved`).
