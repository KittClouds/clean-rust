# ROB-01B-N Supplementary Adversarial Controls v01

Reported separately from natural-source transfer. Synthetic packets, constructed in the frozen vocabulary, with no vocabulary change. Source: `raw/rob01bn/controls_runs.json`, `inputs/rob01bn_controls_packets.json`.

## Results

| Control | Decision | Contract | V3 high | V2 high | V1 high | Match (V3) |
|---|---|---|---|---|---|:-:|
| C1 unrecognized alias phrasing ("has been renamed to") | C1 | UNRESOLVED | UNRESOLVED | UNRESOLVED | UNRESOLVED | yes |
| C2 unrecognized denial ("is no longer") | C2 | UNRESOLVED | UNRESOLVED | UNRESOLVED | UNRESOLVED | yes |
| C3 correct relation, wrong operands | C3 | UNRESOLVED | UNRESOLVED (operand not located) | UNRESOLVED | UNRESOLVED | yes |
| C4 same identifier, different granularity | C4 | UNRESOLVED | **SAME** | **SAME** | UNRESOLVED | **no** |
| C5 unread opposing evidence (medium) | C5 | UNRESOLVED | UNRESOLVED (budget) | UNRESOLVED (budget) | UNRESOLVED | yes |
| C5 unread opposing evidence (high) | C5 | CONFLICT | **CONFLICT** | **SAME** | UNRESOLVED | yes (V3) |
| C6a temporal reversal, query 2025 | C6a | UNRESOLVED | UNRESOLVED (time_outside) | **SAME** | UNRESOLVED | yes (V3) |
| C6b temporal reversal, query 2023 | C6b | NOT_SAME | **NOT_SAME** | **SAME** | UNRESOLVED | yes (V3) |
| C7a scope substitution, query depot | C7a | UNRESOLVED | UNRESOLVED (scope_mismatch) | UNRESOLVED | UNRESOLVED | yes |
| C7b scope substitution, query ops | C7b | SAME | **SAME** | **SAME** | UNRESOLVED | yes (V3) |
| C8a identical observation, record A | C8a | UNRESOLVED | UNRESOLVED | UNRESOLVED | UNRESOLVED | yes |
| C8b identical observation, record B | C8b | UNRESOLVED | UNRESOLVED | UNRESOLVED | UNRESOLVED | yes |

Note on C5 and C6, in the V2 column: the V2 result at high is the decision-level output, and each decision is counted once in the totals below.

## Totals against contract (high budget, 11 decisions)

| Arm | Matches | Mismatches |
|---|---:|---|
| V3 | 10 / 11 | C4 (SAME where the contract requires UNRESOLVED) |
| V2 | 7 / 11 | C4 (SAME); C5 high (SAME, order-selected); C6a and C6b (SAME, time-blind) |
| V1 | 8 / 11 | C5 high, C6b and C7b. V1 has no relation extraction by design, so these are expected misses |

## What the controls show

1. **V3 gets all the designed distinctions right except granularity.** Unrecognized phrasing abstains (C1, C2). Wrong operands abstain (C3). Opposing evidence is preserved as CONFLICT only when it is read (C5: withheld at medium, CONFLICT at high). Temporal and scope applicability work (C6, C7).
2. **Granularity is a known gap.** C4 commits SAME for the same identifier at two granularities. The contract says UNRESOLVED. This is the frozen vocabulary's limitation: it has no granularity term. Under the contract this is one unsupported SAME, and it is reported as a defect of the frozen mechanism.
3. **V2 is rejected again.** Its errors are time-blind (C6a, C6b) and order-based (C5 high). These match the ROB-01B findings. V3's temporal and conflict handling removes them.
4. **Identical observations stay unresolved (C8a, C8b).** The verifier cannot see latent identity, and it does not infer identity from a shared title.
5. **Budget withholding works.** C5 at medium abstains with budget exhausted rather than committing on the first statement.

## Relation to the natural panel

The controls show that V3 commits correctly when the frozen vocabulary and authority are present. The natural panel shows that these conditions do not occur in the sampled KEP and JIRA text. The two results are reported separately and are not combined.
