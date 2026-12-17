# TR01 · Greenfield VII · R06-P Pathfinder · terminal handoff

Disposition: campaign complete. **Qualification HOLD.** Proposed evidence, AI-only, not independently verified,
nothing promoted or deployed. GPT-6.2 High (Sol) was not available and was not consulted (packet:
`docs/ESCALATION-PACKET-SOL.md`). R07 and any successor are not started.

## Results

1. Every search organ is exact. There were 0 mismatches against the exhaustive arm on 448 development queries,
   and 0 over 12,990 arm runs on fresh confirmation seeds. Floors were valid throughout.
2. The regime is set by rho = U_k/(ecc e). The single competitive ball wins below about 0.75 and loses above 1.
   The real GF02 span queries sit in the weak regime (median ball share 89 %).
3. The relaxed scan's cost does not depend on the number of wells; the exhaustive arm's grows about 18× from
   32 to 1,024 wells. A one-constant planner (cap 25 %, chosen on development cells) has a median regret of
   0.98 on confirmation.
4. Actual First Breath 4-bit codec: a per-row angle interval held on 1,017,456 confirmation row checks. The
   live FOX payloads are bit-identical to GF07's re-encoding. The frontier pays only in the middle regime
   (0.42× relaxed at bin8191 e = 0.05) and loses on FOX (1.23–1.34×). The kernel has no scope pushdown;
   post-filtering selective scopes loses most of the top-10.
5. Typed search: A* settles 9–72 % of Dijkstra's product states with identical distances. Letting similarity
   decide admission loses 84–97 % of bridge targets.
6. Real tasks (24 GF02 development queries): structural anchors add almost nothing (document recall@10 0.938 →
   0.958). Occurrences crowd (median 7 distinct documents in an occurrence top-10).
7. Persistence: the outsider-frontier engine is exact with skipped readers. It is 1.0–29× faster than
   immunity alone where edits reach rankings, and 0.75–0.96× where immunity already serves almost everything.
   The stale-outsider sequence reproduces; both broken engines are caught.
8. Query-motion reuse is sound but useless at these densities. Post hoc, 0 of 1,950 one-edge moves kept the
   certificate, because f − U is a median 2–13 % of an edge. Claim C16 is rejected.
9. GF06 reconciliation: 9–50× is a per-edit serve ratio (lifecycle 5–8×). The 444 refused spans are valid
   depth-0 spans. 1.22e-4 is a GF03 f64 frame-distance error.
10. Confirmation passed all seven frozen criteria. Reproduction: every non-timing field is identical after a
    clean rebuild. Claims: 20 of 21 held.

Full account: `docs/REPORT.md`. Claims: `docs/CLAIMS.md`. Failures: `docs/ATTEMPTS.md`. Reconciliation:
`docs/RECONCILIATION-GF06.md`. Bound: `docs/FB-BOUND.md`.

## Custody

- Branch `thist-tr01-gf07-snapshot-2026-12-13` (local only, not pushed or merged); base `f0a3a27779a8801ceecf2e558d26d30c49c64903` (GF06 preservation tip).
- Scientific commit `4f8d4e9b291596c57c0a5709e96f1036afaf15a1`, tree `e96efedba95c9e0552b152f923c5faa30cf9423d`, 110 files.
- Preservation manifest SHA-256 `b012c47a24ca81ce9a67f36139171283340a4220addb84dbfe5fcb45115e2167`.
- Commit 2 adds this file, the registration and preservation receipts, and the two closeout scripts.
- External data stays local on D: (`manifests/EXTERNAL-DATA-CUSTODY.json`), including the inherited Notebook
  record copies (`D:/thist-tr01-gf-07-data/inheritance`, digest-verified against `inheritance/notebook/pins.json`).
  Library records are metadata only.

## Library records (all verified; receipts in `receipts/REGISTRATION-GF07.json`)

| attempt | notebook local_id | digest | library key |
|---|---|---|---|
| a001 | research-run-thist-tr01-gf-07-pathfinder-v01-development-a001 | `2bdd36bc14734215…` | `research:run:thist-tr01-gf-07-pathfinder-v01:a001:8fa9e09505c64ab8cd50` |
| a002 | research-run-thist-tr01-gf-07-pathfinder-v01-fb-bound-a002 | `4981b6aa4fb86c4c…` | `research:run:thist-tr01-gf-07-pathfinder-v01:a002:db0b917f7fab06daf91e` |
| a003 | research-run-thist-tr01-gf-07-pathfinder-v01-motion-slack-a003 | `92451788d4a067be…` | `research:run:thist-tr01-gf-07-pathfinder-v01:a003:a25ec023a3e6ab970b88` |
| a004 | research-run-thist-tr01-gf-07-pathfinder-v01-planner-probe-a004 | `c341463dfafe1d09…` | `research:run:thist-tr01-gf-07-pathfinder-v01:a004:04a06108d800d254a398` |
| a005 | research-run-thist-tr01-gf-07-pathfinder-v01-companion-replay-a005 | `d8909883ef137ef8…` | `research:run:thist-tr01-gf-07-pathfinder-v01:a005:71b78a2a133d35ed8b1e` |
| a006 | research-run-thist-tr01-gf-07-pathfinder-v01-confirmation-a006 | `2bbe0f1e467423ae…` | `research:run:thist-tr01-gf-07-pathfinder-v01:a006:9e0df5ccfdc850c46caa` |
| a007 | research-run-thist-tr01-gf-07-pathfinder-v01-reproduction-a007 | `1f8137538e224787…` | `research:run:thist-tr01-gf-07-pathfinder-v01:a007:7776850a5bde453df808` |
| a008 | research-run-thist-tr01-gf-07-pathfinder-v01-motion-followup-a008 | `ed0a363b29c770cb…` | `research:run:thist-tr01-gf-07-pathfinder-v01:a008:b805fa626d678620eb18` |
| a009 | research-run-thist-tr01-gf-07-pathfinder-v01-closeout-a009 | `1bc9056f36153dd1…` | `research:run:thist-tr01-gf-07-pathfinder-v01:a009:1cb9689dea47c5547505` |

## Unresolved obligations

- The Search Study I, original Search Study II and Frolic camp00 archives were not on this machine; their replay is still owed.
- Independent review and Sol consultation.
- Scope-aware First Breath kernel; planner using the incremental ball; real edit logs for persistence.
- Task quality beyond 24 development queries needs independently labelled data; no held-out or H1 data was used.
- The First Breath bound is audited, not hardware-certified. Timings come from one shared machine.
