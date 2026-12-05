# SSA-02 initial implementation decision

SSA-01 development-only inspection completed before any successor fitting.
The verified receipt is `diagnosis-v01/RECEIPT.json` in the independent SSA-02 package.
The closed SSA-01 qualification inputs and references were not opened.

TRAIN-fit has 137 claims: 131 CURRENT, two each REPORTED/HISTORICAL/QUOTED,
three GOAL, eight EXPLICIT_UNKNOWN and four NOT_STATED. Nested source attachment
is not expressible in Graph 0.1. Maximum reference claim count is two; the decoder
cap of 16 therefore cannot explain missing constituents in these records.
SSA-01 rejects overlength text rather than truncating it. Its original journals
record only total loss; component loss trajectories cannot be retrospectively claimed.

Validation misses include both unseen combinations and seen combinations (A2:
six unseen and three/four seen across the two seeds). Seen support is not proof
of adequate contrast supervision or of representation failure. No isolated
representation diagnosis is justified by this inspection.

Decision: correct supervision in BOTH matched frozen-backbone heads. R1 is a
flat per-claim readout; R2 explicitly acquires content/operator spans and ordered
attachment. Both must express the full Graph 0.2 target, including nested denial
of reports, without giving R2 exclusive access to target semantics. Retain the
same backbone, exposure and seeds; log each task numerator/denominator. No
adapter is authorized by a training-score increase alone.

The first graph implementation is a draft pending Chief semantic review.
Structural tests do not constitute learned acquisition or independent qualification.
