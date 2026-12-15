# Provenance geometry atlas (AE-04E, partial)
Status: exact verification under a declared model. Proposed evidence. Qualification HOLD.

Source: `runs/run_provenance.py` → `manifests/EVIDENCE-DEPENDENCE-VERIFICATION.json` (9 checks, 0 mismatches).

## Three layers
- **Identity.** Whether two records come from the same capture (capture_id).
- **Dependence.** Whether distinct captures share an error source (declared group_id).
- **Authority.** Whether a record may update committed empirical belief. Derived consequences of a capture (derived_from) are excluded.

A unique identifier does not prove independence. Identical content does not prove replay.

## Scenarios (binary H, reliability 9/10, likelihood ratio 9)
| Scenario | Naive | Content dedup | Capture identity | Dependence groups | Authority | Correct |
|---|---|---|---|---|---|---|
| S1 four replays of one capture | 6561/6562 | 9/10 | 9/10 | 9/10 | 9/10 | 9/10 |
| S2 four independent captures, identical content | 6561/6562 | **9/10 (undercount)** | 6561/6562 | 6561/6562 | 6561/6562 | 6561/6562 |
| S3 four captures sharing one latent error | 6561/6562 | 9/10 | 6561/6562 | 9/10 | 9/10 | 9/10 |
| S4 one capture plus three derived consequences | 6561/6562 | 9/10 | 6561/6562 | 6561/6562 | 9/10 | 9/10 |

Reading: content-only deduplication undercounts genuinely independent identical captures (S2). Capture identity alone overcounts shared latent error (S3) and derived consequences (S4). Dependence groups fix S3 and authority fixes S4. A minimal provenance representation for these three responsibilities is identity, dependence group and derivation ancestry.

## Retraction (static independent model)
From S2 (four independent captures, posterior 6561/6562), retracting one capture: exact recomputation from the three retained captures (posterior 729/730) and incremental log-odds division from the full set agree exactly. Retracting the ancestral capture in S4 invalidates the derived support and returns the posterior to 1/2.

## Caveats and not executed
- The scenarios are deterministic accounting under the declared model. They show what the representation must record, **not** that a learner recovers dependence from data.
- Markov-switching retraction was **not** re-run. AE-03 found that likelihood division is not exact under regime switching; that result is inherited, not re-verified here.
- E5 (adaptive continuity with pending feedback, CR0–CR3 with fresh-process restoration) was **not** re-executed in this expedition; the AE-03 continuity receipts remain the only evidence.
- A per-run test key is not independent custody. No custody material was created or used.
