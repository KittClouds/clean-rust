# AE-04 recommendation (not an authorization)

## Is the evidence enough for an Architect/Learner cooperation experiment?
**Not as posed.** Two things such an experiment would have to show are not yet separable here:

1. Choosing for a recipient using the recipient's own posterior is ordinary active system identification (1.30 observations). An Architect with the same posterior would be the same algorithm under another name.
2. Learned selection has not yet beaten exact scoring anywhere, so there is no learned competence for an Architect to pass on.

## What would make it a real question
A setting where the Architect holds something the Learner cannot compute for itself, and where transferring it costs something:
- a hypothesis family the Learner's exact inference cannot enumerate, with an Architect that has a prior over it learned from other tasks;
- or multi-step designs where one-step EIG is provably suboptimal;
- with the profile **elicited** through charged probes, not read.

## Proposed order
1. **Find where greedy EIG is suboptimal.** Construct families (guarded, composed, delayed-outcome) and compare with exact multi-step planning on small cases. Without a gap there is nothing to teach.
2. **Elicitation.** Measure the cost of estimating a recipient's posterior from its answers. Gate: below the saving.
3. Only then an Architect/Learner trial with four arms: self-directed exact, Architect with elicited profile, Architect with sham profile, fixed design.
4. In parallel, small and cheap: provenance as a first-class input (capture and source identity), since AE-03 shows it is necessary for both corroboration and continuity.

## Conditions to set before any of it
An independent reviewer, a custodian for one confirmation population, and a quiet host for economics.
