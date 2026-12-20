# ROB-03C Pruning Ledger v01

| Direction | Decision | Reason |
|---|---|---|
| NAMR implementation in a parent or candidate engine | Not implemented | C2 development gate failed (1 of 2 required roots); C4 stop condition. |
| Label-free 18+6 reserve as a native mode | Not implemented | C3 development gate failed (0 of 2 roots). Reserve changed delivered strong count in 2 of 216 development queries. |
| Exhaustive subset optimisation | Not run | Not required by the operator continuation. Oracle used a fixed budget (300 evaluations per query), so recovery is a lower bound. |
| Tuning oracle budget, anchor count (18), reserve size (6), or the entrant rule after seeing fresh outcomes | Pruned | Fresh-audit outcomes must not tune the gates (operator continuation). No change made. |
| Using fresh-audit results to re-open the development gate | Pruned | Fresh results are descriptive and post hoc. Recorded in the findings, not used for disposition. |
| Controlled instrument with more strong passages per query to test headroom | Not run in ROB-03C | It would be a new instrument, outside the frozen C1. Recommended for any follow-up flight. |
| Larger development natural sample (beyond D1/D2) | Pruned in this flight | None exists in ROB-02B B1. |
| Changing the controlled generator again after C1 freeze | Pruned | Would alter the frozen instrument. The partial-term convention is documented, not corrected. |
| Correcting the `main_constraint` context convention (ROB-03A inherited) | Not corrected | Changing it alters the frozen ledger. Documented as a convention affecting context grades only. |
| Native delivery changes (K_A, K_R, admission, scoring, packing) | Not made | Excluded by the directive. Only the isolated subset-selection hook was added, inert when unset. |
| Wider MAX_GROUPS (C128) | Not used | Outside this flight. The isolated crate is the W1-H 32-group parent. |
| Canonical promotion | Not made | Excluded by the directive. |
| Pre-depth observation cost (decode count) | Not measured | Contract deferred cost reporting to C4. C4 was not run. Recorded as an open measurement. |
| Resource ledger (C4) | Not produced | C4 not run. |
| Unit tests on the isolated crate | Not re-run | Golden, replay and probes are the integrity checks used. Recorded as an open check. |
| ROB-04 | Not started | Excluded by the directive. |
