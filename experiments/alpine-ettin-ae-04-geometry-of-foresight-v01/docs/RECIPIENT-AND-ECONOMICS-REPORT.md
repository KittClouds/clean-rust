# Recipient observatory and acquisition economics (AE-04F, partial)
Status: F1 witness **executed**. F2–F5 and the economic half of G10 are **not executed**.

## F1 decision-sufficiency witness (executed, exact)
Recipient A: p(00) = 3/4, p(01) = 1/4. Recipient B: p(00) = 3/4, p(10) = 1/4. Identical MAP confidence (3/4) and entropy (h(1/4) ≈ 0.811 bits). Their informative coordinates differ.

One bit observation, then guess the most probable hypothesis consistent with the observation:
- Profile-aware (observes the informative coordinate): expected error **0**.
- Profile-blind (fixed coordinate, either one): expected error **1/8** under equal profile probability.

Verified exactly (`ANALYTICAL-WITNESS-VERIFICATION.json`, F1 checks). This shows that MAP and entropy do not determine the decision for this pair. It does **not** show that a decision-sufficient summary exists for arbitrary future decisions.

## Not executed
- **F2:** representations φ(b) preserving acquisition decisions, exact and approximate.
- **F3:** recipient specimens T0–T8 (generic prior, posterior, answer+confidence, typed summary, elicited profile, active probes, shuffled profile, equally informed learner, direct transfer).
- **F4:** knowledge asymmetry between heads (no asymmetry was declared or charged).
- **F5:** elicitation economics. No probe, self-report, transmission or verification costs were measured. AE-03's historical gross saving of 1.32 observations (2.62 generic against 1.30 recipient-sensitive) is inherited as an illustrative boundary only, not re-measured.

Consequence: AE-03's observation that a wrong profile is far worse than none is inherited and not re-verified here. Any economic claim for recipient elicitation is absent from this expedition.
