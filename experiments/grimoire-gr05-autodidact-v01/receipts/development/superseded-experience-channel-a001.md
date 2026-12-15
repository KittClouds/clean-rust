# Superseded attempt: experience channel, first version (a001)

**Status:** superseded. Not evidence. Kept so that the change is visible in the ledger.

## What the first version did

The first developmental loop built experience pairs as (target, the learner's own normalised answer). Its
acquisition then passed each pair to the rule learner with the redex guard on (the guard that is correct for
census enumeration). The redex guard drops any proposal whose left side contains a reducible subterm.

## What went wrong

- A learner's own answer is a normal form of its own rules. The target therefore contains a redex, and the
  guard discarded every experience pair.
- Observed in the smoke run on exposed seed 1001 (screen data, not a freeze-protected seed):
  `experience_added` = 0 at checkpoints 24, 96 and 192. The experience family was empty by construction.
- Before checkpoint 24 the normaliser had no rules, so every pair was trivial (target, target).

## What was changed (commit bd51a98f, before the freeze)

- Experience pairs are now (target, exact answer) only where the normaliser's answer is larger than the exact
  search answer. These are the learner's own gap experiences.
- The redex guard is applied to census enumeration only. Experience proposals are admitted with a reducible
  left side. Soundness is unchanged: every rule is checked over all worlds by the independent evaluator.

## Effect on outcomes (honest)

On exposed seed 1001 the normaliser's minimal rate was identical before and after the change: 171/192 over the
stream, and 0.9722 over tasks 25–96 and 0.9896 over tasks 97–192 in both versions. The defect did not change any
answer on that stream. The fixed
version is what the frozen development used. Later, on the frozen evaluation, the experience family fired 3 times
in 3,840 targets (see `rule-firing-audit-stage3-a001.json`).

## Where the change sits in history

The first version was never committed and its output was printed only, not written to a receipt. This note is
the record of it. The fix is in commit `bd51a98f`.
