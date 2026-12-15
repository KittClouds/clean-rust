# Applicability design: comparison and feasibility clarification v01

**Disposition:** desk-based addendum for reviewer decision; no execution authority.  
**Parent:** [minimal design](<C:/code land/clean-rust/docs/frozen-fabrique-applicability-minimal-design-20261112.md>), SHA-256 `5c585d054339a6a3a901f2e67e6c4f150f210c1f99f369840bc61d56f484e42a`. The parent remains unchanged. This clarification governs any later protocol only if accepted and incorporated before construction; it does not itself seal a protocol.

## Comparison regions and decisions

Before terminal exposure, freeze the exact implementations, family membership, parser grammar, costs and region definitions. **N-all** comprises all 60 held-out construction families and their three core states. An arm gets a family success only when all three labels are correct; abstention, parse failure, invalid output or timeout on any state is a family failure and counts against the applicable per-class denominator. The lexical and small task-trained references always enter the two prespecified superiority tests, irrespective of their reliability or cost.

For the economic decision, an arm is **eligible cheaper** only if its fully specified end-to-end cold median latency on a fixed, input-only DEV timing set is lower than the frozen arm's, including its own parsing, execution and output. Freeze this eligibility before terminal contact. Record acquisition, memory and amortization separately; a cost tie is not cheaper. Repeat held-out timing as confirmation; if it reverses the cost ordering, mark the economic result inconclusive, without changing eligibility or selecting another arm. No measured performance label selects eligible arms or regions.

**N-parser** is the parser-supported subset, determined from the prospectively frozen grammar and public inputs by a label-blind parser before prediction commitment. A family is included only if all three core states parse; require at least 59/60 families (98.33%) and therefore 59 examples per core class. The parser uses its actual parsed output, not oracle tuples; a parsed but wrong result remains an error. If fewer than 59 families qualify, report its coverage and descriptive subset outcomes, but do not apply the 5% reliability gate or declare a subset stop. In N-all, every parse failure is a failed decision and contributes to the denominator of 60 for each class. Parser coverage does not remove cases for other arms. The symbolic S region is diagnostic and uses all 60 typed families, with no claim of end-to-end language performance.

For N-all, apply the following order, separately from any N-parser disposition:

1. **NOT EVALUABLE:** integrity, sealed split, blinded scoring, timing eligibility, family independence, or required implementation fails. Do not compute a promotion verdict.
2. **FROZEN RELIABILITY FAIL:** the frozen arm fails any parent reliability gate. Stop the neural engineering path for this identity; retain scientific observations.
3. **CHEAPER-METHOD STOP:** any eligible cheaper arm passes the parent reliability gates and its family-success rate is within 5 percentage points of or exceeds the frozen rate. Stop engineering for that region. This is the preregistered practical stop rule, not a statistical equivalence finding. If no reference was cheaper, this rule is not applicable and no comparative cost advantage is implied.
4. **GO FOR SEPARATE FOLLOW-UP:** frozen reliability passes, step 3 does not apply, and frozen family success exceeds **each** lexical and small reference by at least 10 percentage points with both Holm-adjusted one-sided tests significant at familywise 0.05. This permits only a separately authorized follow-up; it does not establish pretrained-source causation or callable qualification.
5. **INCONCLUSIVE / NO AUTOMATIC FOLLOW-UP:** all other outcomes, including a 5–10 point quality gap, a ≥10 point gap without both significant tests, and cost-ranking instability. If an eligible cheaper arm passes reliability but falls just over 5 points behind, no equivalence is claimed.

For N-parser, repeat the same parent reliability thresholds on its own fixed family count `n` (at least 59), with each class denominator `n`; 90% gates use `ceil(0.9 n)`, BLOCKED/UNKNOWN confusion allows at most `floor(0.05 n)` per direction, and zero false-APPLICABLE families are allowed. A cheaper parser satisfying these gates and the 5-point stop closes neural engineering for N-parser only. A failed subset gate is not an N-all failure for another arm. S has no operational superiority claim.

## Exact uncertainty and sensitivity

Replace the parent's bootstrap significance and confidence-bound language with a **one-sided exact paired sign/McNemar test**. For each of the two fixed references, across N-all families let `w` count frozen-only successes and `l` reference-only successes. Ties are excluded from the test, not the rate difference. Under the null of exchangeable paired successes, `p = P[Binomial(w+l, 0.5) ≥ w]`; if `w+l=0`, set `p=1`. Test the two p-values by Holm at familywise one-sided 0.05: sort ascending; the smaller must be ≤0.025 and the larger ≤0.05 for both comparisons to pass. In addition require `(w−l)/60 ≥ 0.10` against each reference. Report raw p-values, Holm-adjusted p-values, family counts and point differences. No confidence-bound gate is claimed. An exploratory family bootstrap interval may be reported as descriptive only and cannot change the verdict.

Hypothetical sensitivity against **one** comparator below assumes 60 families, and gives raw p; the smallest Holm cutoff is 0.025. The other comparison must also pass Holm. These are calculations, not pilot data or a power estimate.

| Frozen-only `w` | Reference-only `l` | Net difference | Exact one-sided p | Clears 0.025? |
|---:|---:|---:|---:|---|
| 6 | 0 | +10.0 pp | 0.015625 | Yes |
| 7 | 1 | +10.0 pp | 0.035156 | No |
| 8 | 2 | +10.0 pp | 0.054688 | No |
| 9 | 3 | +10.0 pp | 0.072998 | No |
| 12 | 6 | +10.0 pp | 0.118942 | No |

The separate 0/60 false-APPLICABLE result has one-sided exact upper bound 4.87% for a randomly sampled family having any such error, **conditional on independent, identically distributed families from the defined sampling frame**. It says nothing about superiority power or unobserved constructions outside that frame. If families are deliberately fixed or stratified without a representative sampling model, report 0/60 descriptively and do not present that bound as a population guarantee. Feasibility review must specify the sampling frame and independent family selection before construction.

## Paper-only family allocation and staffing

The following categories are prospective structural slots, not authored examples or evidence that 210 independent families exist. A construction family includes every paraphrase, matched state and role variant; categories are assigned before splitting by construction mechanism, not by label or observed model behavior.

| Independent construction category | FIT | DEV | Held-out | Total |
|---|---:|---:|---:|---:|
| Multiple unary participant/property requirements | 40 | 10 | 20 | 70 |
| Mixed participant and typed two-role relations | 40 | 10 | 20 | 70 |
| Cross-participant requirements with role and condition binding | 40 | 10 | 20 | 70 |
| **Total** | **120** | **30** | **60** | **210** |

Within each category and split, allocate half of the families to two preconditions and half to three. Every family supplies the parent's three matched core states and one BLOCKED-with-another-condition-missing variant; systematically counterbalance the changed-condition location and include role-reversed and irrelevant-evidence renderings without treating them as independent families. Construction templates and paraphrase clusters cannot cross splits. If the taxonomy or actual language makes these categories non-independent, construction does not start until a revised design receives approval.

The parent caps **authoring at 16 person-hours** and **independent review at 16 person-hours**, not 16 total. Proposed accounting: author 2 hours taxonomy/split specification, 10 oracle-first construction and rendering, 4 internal consistency checks; reviewer 3 hours independent validator setup/checks, 10 blinded natural-language annotation (before seeing author labels), 3 reconciliation and written assessment. Allocate a **third, independent adjudicator up to 4 additional person-hours**, charged separately; neither author nor initial annotator may adjudicate disputed labels. Total proposed human ceiling is 36 person-hours. Reconciliation may expose labels to the reviewer only after their annotations are locked. No label-dependent substitutions after split freeze or model exposure.

These figures are planning ceilings, not demonstrated throughput: 210 families × four states means 840 states per S/N rendering, with 180 held-out core states and 60 additional held-out variants per region. Independent reviewer and adjudicator identities, availability, rate, annotation throughput, genuinely distinct construction count, and grammar/parser coverage are **unbound**. If they cannot be bound within the cap, the construction decision is **NOT READY**; preserve the proposed family counts and seek a separately approved revision rather than silently reducing independence or enlarging the budget.

## Reviewer decision

**Recommendation: conditional design acceptance only; construction is NOT READY.** Chief and the owner should decide whether to accept the proposed sample frame, numerical gates, fixed comparison regions, baseline-cost policy and added adjudicator budget, and bind independent staff and the exact trigger. Until then there is no population, fitted model, panel exposure, or execution. Gate A remains unresolved; E4-01 remains closed; RP02 restricted evidence remains outside the work. Generated-answer comparison and pretraining attribution remain separate prospective questions.
