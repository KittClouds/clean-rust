# ORRÆA Temporal Contract

## 1. Four Independent Temporal Axes

Database insertion time MUST never be substituted for unknown event or disclosure times. `temporal_coordinate` records up to four distinct axes (`TemporalAxis`) per record revision:

1. **`event_valid`**: When the modeled event or state holds in the domain (or fictional world).
2. **`observation`**: When a human, instrument, or computational organ observed or extracted the signal.
3. **`recorded`**: Transaction / commit time (`commit_log.committed_unix_ms` + explicit recorded coordinate if cited from an external system).
4. **`disclosure`**: Domain-specific progressive disclosure coordinate (e.g., Foxglove reader chapter / scene ordinal).

## 2. Precision, Uncertainty, and Explicit Unknowns

Supported `TemporalPrecision` variants:
`unknown`, `year`, `month`, `day`, `second`, `millisecond`, `chapter`, `ordinal`, `interval`, `custom`.

Enforced schema invariants (`extension_schema.sql` CHECKs & `validate_record`):
- When `precision = 'unknown'`, `unknown_reason` MUST be non-null and non-empty.
- When interval bounds are supplied (`lower_bound`, `upper_bound`), `lower_bound <= upper_bound`.
- Every coordinate carries an explicit `calendar_id` (e.g. `"gregorian"`, `"chapter-index"`, `"fictional-calendar-v1"`), avoiding mandatory Gregorian assumptions.
- Coordinates may be qualified by `branch_id` so alternate narrative or investigative timelines never collide on chronological queries (`temporal_lookup` index on `(axis, calendar_id, branch_id, lower_bound, upper_bound)`).
