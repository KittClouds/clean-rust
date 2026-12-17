# GR05 AD-DF-04: two-step chasm search under the AC matcher (exposed only)

Status: proposed evidence, AI-only, no reviewers. Exposed seeds, no fresh seed, no freeze, nothing pushed. Run under the owner's
"Run the search" (2026-12-16). Receipt: `receipts4/chasm-search-ac-exposed-a001.json`. Code: `sidecar/ad4/chasm_search4.py`,
`sidecar/ad4/exhaustive_check4.py`.

## 1. Result

**One genuine two-step chasm exists under the AC matcher, and it is rare.** Among 1,500 targets that census7 and Local8 both leave
unchanged, exactly one is unlocked by a single candidate parent law:

- Target (21 nodes): `(a&(!(a&b)&((c&(d|!a))|(!b&(a|!e)))))`
- Parent (learned, census7-irreducible, sound on all 256 worlds): `(a&(b|(c&(a|d)))) -> (a&(b|c))`
- After the parent: 16 nodes. Local8 then reaches `(a&!(b&(a|!c)))`, 9 nodes, saving 12.
- Target and output agree on all 1,024 worlds.

Rate: 1 in 69,882 generated terms; 1 in 1,500 barrier targets; 1 candidate parent in 16.

## 2. Funnel

| Stage | Count |
|---|---|
| Random AC-canonical terms, size 13-24, 6 atoms | 69,882 |
| Reduced by census7 | 68,189 |
| Reduced by Local8 over operand regions | 193 |
| Barrier targets (neither reduces) | 1,500 |
| Candidate parents (learned, census7-irreducible, all sound) | 16 |
| Single-step shrinks by a parent alone | 69 |
| **Two-step hits (parent, then Local8 saves more)** | **1** |

The candidate parents are the laws the AC learner verified from its own Local8 gaps on 1,500 random tasks. All 16 are exact
identities on every world, checked exhaustively.

## 3. A bug I made and fixed

The first run reported two hits, and one was unsound. The cause was in my search, not the learner. I renamed each candidate's left
and right sides separately, so the two sides no longer shared atom names. The learner's own laws were sound, as its verifier
requires. The fix canonicalises the left side and applies the same renaming to the right. Every hit is now checked over all worlds,
not sampled. The first run's receipt was overwritten by the corrected one, so only this note records its figures.

## 4. What this does and does not show

- **It shows existence.** The AC matcher, with its Local8 improver, does admit a two-step chasm: a barrier that one learned,
  census-blind law removes. The earlier Family U and V null results were about those families, not about all chasms.
- **It does not give a family.** One instance is not enough for statistics. At 1 in 1,500 barrier targets, a sweep of Family V
  size would need tens of thousands of proposals per usable shape.
- **The candidate set is narrow.** Only the learner's own 16 laws were tried. A wider parent set could raise the rate or lower it.
- **No descendant test yet.** Whether a second, derived law sits behind this hit, as P_9 did, is untested. The hit is a single
  two-step case.
- **Acquisition is not tested here.** The parent is a learned law, so the learner did acquire it from its own gaps, but this search
  did not run a Tier-1 preflight on it.

## 5. For review

1. Decide whether to broaden the parent set (more background tasks, larger laws) before a family is designed.
2. If a family is wanted, the new gate should be a rate, not a single instance: a fixed minimum share of barrier targets unlocked by
   a learned law, measured on exposed seeds before any fresh seed.
