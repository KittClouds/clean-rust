# ROB-03C Findings v01 (terminal)

Status: terminal research packet. Exploratory. Developmental gates decided the disposition. No canonical promotion. NAMR is not implemented in any canonical or candidate parent. Review: AI-only; no human adjudication was performed.

## 1. Disposition

**Close without implementing NAMR.** The preregistered development gate at C2 failed. C3 was evaluated and also failed on development roots. C4 was not run, as the preregistration requires.

| Stage | Result | Evidence |
|---|---|---|
| C0 pre-depth observation | PASS | `ROB03C_C0_INTEGRITY_RESULTS_V01.md` |
| C1 instrument | Built and frozen, with declared deviations | `ROB03C_PREREGISTRATION_V01.md`, `ROB03C_AUDIT_DRAW_HISTORY_V01.md`, `ROB03C_CONTEXT_PASSAGE_ASSESSMENT_V01.md` |
| C2 headroom and oracle (development) | **FAIL**: 1 of 2 required roots recovery- and headroom-positive | `receipts/ROB03C_C2_C3_GATE_DEVELOPMENT_V01.json` |
| C3 observation gate (development) | **FAIL**: 0 of 2 required roots | same receipt |
| C4 NAMR and controls | Not run (stop condition) | |
| C5 packet | Completed | this file |

## 2. Negative findings (kept)

1. **Headroom is absent on five of six development roots.** On the four controlled development roots, native delivery already equals the bound U = min(K_R, |R ∩ P|): 135 of 135 strong passages delivered. On `nat-development-rfc2000-const-generics`, native delivery equals U (65 of 65). Oracle recovery is therefore zero on these roots by construction, not by search failure. The failure of the C2 gate is structural, not a search-budget artefact.
2. **Only `nat-development-arxiv-2409.15472v1` has both headroom and recovery.** Native delivered 89 strong passages against U = 143 (headroom 54), and the oracle reached 128 (recovery 39).
3. **The label-free reserve does not change strong delivery on development.** The 18-anchor + 6-greedy-reserve plan changed the delivered strong count in 2 of 216 development queries (one up, one down). Net marginal contribution is zero. The reserve was built from pre-depth observables only.
4. **Observation collisions are high on the one root with headroom.** On `arxiv-2409.15472v1`, 21 of 39 strong beyond-cut candidates share an observation signature (mask, quantised coverage) with at least one non-strong beyond-cut candidate. The pre-depth observables cannot separate them.
5. **The controlled instrument has no headroom.** Its strong set per query is four passages, and native delivery already reaches them. A controlled instrument with more strong passages per query would be needed to test headroom on controlled roots.

## 3. Fresh-audit descriptive results (not gate-eligible; post hoc)

The development gate was evaluated first. The fresh-audit roots were then run once, for reporting only (`receipts/ROB03C_C2_C3_FRESH_REPORT_ONLY_V01.json`). They did not change the disposition and must not be read as confirmation.

| Root | Native G | Oracle G_L | Bound U | Proxy G (18+6) | Random median |
|---|---|---|---|---|---|
| nat-fresh-audit-pep0518 | 324 | 531 | 531 | 360 | 278 |
| nat-fresh-audit-pep0621 | 388 | 699 | 1060 | 395 | 394 |
| nat-fresh-audit-python-whatsnew311 | 171 | 206 | 206 | 164 | 147 |
| nat-fresh-audit-rfc3986 | 375 | 534 | 949 | 395 | 378 |

Controlled fresh-audit roots show no headroom, as on development.

What these results do and do not say:
- Four natural fresh roots show headroom and oracle recovery, which the development roots did not. The development set was too small and too saturated to test the question, which is a finding about the instrument, not evidence for NAMR.
- The label-free proxy is above native on three of four natural fresh roots (pep0518 +36 total, rfc3986 +20, pep0621 +7) and below native on python-whatsnew311 (−3), which still beats its random median. Against the random median the proxy is ahead on all four, by small margins. Three of four pass the C3 observation criterion (pep0518, pep0621, rfc3986). These are unreplicated, post hoc, on roots whose outcomes are now seen.
- **The four natural fresh roots are consumed.** Any confirmatory test of this effect needs new fresh roots and a new preregistration with its own gates. This flight does not authorise NAMR.

## 4. What was built (kept for the next flight)

- A feature-gated pre-depth observation (`namr_observe`) and a plan hook at the K_R cut (`namr_alloc`), both inert when unset. Golden 7,120/0 and ROB-03A traces byte-identical on the hook build.
- A C2/C3 harness (`namr_c2`) with native-prefix parity (0 failures on 668 development and fresh queries) and the U bound (0 violations).
- An instrument (676 queries) with documented draw history and a context-passage structural check.

## 5. Limits

- Development natural roots: two, one of which is saturated. The development gate was built on a sample that could not pass for structural reasons.
- Oracle search: 300 evaluations per query, hill climbing with a fixed entrant set. The result is a lower bound on recovery, not the true optimum. It cannot raise the verdict above what the bound and saturation allow.
- Fresh natural roots: grades exist for all Fresh roots (declared exposure).
- No human review of judgments. All grades are the B1 curator/AI labels as frozen.
- The fixed NAMR-proxy uses 18 anchors and 6 reserve picks. Other allocations were not tested, by design.

## 6. Recommended next step (not authorised here)

A new preregistered flight that (a) uses development roots with enough strong passages to have headroom, and (b) draws new fresh natural roots, with the C2 and C3 definitions in `ROB03C_C2_C3_PREREGISTRATION_V01.md` reused unchanged. It needs owner approval.

## 7. Library registration

- Run: `research:run:genesis-gen-04-rob-03c:20261203-rob03c-terminal-packet-v02:a001`. Status `succeeded` (run completed; disposition negative). Authority status `proposed`. 33 artifacts linked, 33 distinct sha256. Readback: `receipts/LIBRARY-READBACK-ROB03C-TERMINAL-PACKET-V02-A001.json`. Every readback hash matches the file on disk.
- Manifest: `receipts/LIBRARY-REGISTRATION-MANIFEST-ROB03C-TERMINAL-PACKET-V02.json`. Metadata-only registration (server-side hashing of allowlisted paths; no source text stored by the manifest).
- **Partial earlier attempt, kept.** Run `…-terminal-packet-v01:a001` was created by a first submission that aborted after 12 of 33 artifacts (at an invalid artifact class `raw_output`). It is live in the Library with 12 artifacts. The Library is create-only, so it cannot be removed or overwritten by this agent. Its readback is `receipts/LIBRARY-READBACK-ROB03C-TERMINAL-PACKET-V01-A001.json`. It is incomplete and must not be cited as the packet. v02 is the complete packet.
- Review: AI-only, no reviewers. No human adjudication.
