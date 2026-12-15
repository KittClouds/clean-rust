# Resource-bound atlas

> Campaign `alpine-ettin-es-00-scale-observatory-v01` · authority **proposed** · qualification **HOLD** · review: AI-only, single agent; nothing here is human-adjudicated or independently reviewed. Timing is provisional (shared desktop host). Tables below the narrative are generated from raw data by `runs/es00_report.py`.

**Valid bounds.** The only admitted resource relaxation is the AE-04R Lagrangian upper bound for additive shared budgets (C1), with the
frontier allocation as incumbent lower bound L. Across 12 (B, m) points it gave **0 false certificates**: L ≤ V ≤ U wherever an exact V
exists (V9 independently recomputes this from stored Fractions). The certified gap U − L is ≤ 0.1 and is 0 at 8 of 12 points.

**Economics.** The bound costs 4–73 s against 0.01–0.33 s for the incumbent, and the incumbent was exact at every point with a reference. A valid
bound is therefore **not** an economically beneficial stopping rule anywhere in the measured range. It becomes informative only at
m = 64 (B2) and m ≥ 16 (B3), where no exact reference completed. There it certifies the frontier allocation within ≤ 0.05.
That is its one positive contribution: a certificate where exactness is unaffordable.

**Stops are not falsifications.** The resource-stop ledger lists every TIMEOUT, RESOURCE_STOP and host-headroom refusal. The cap-restored
follow-up shows that the memory stops at reduced caps become deadline stops at the contracted cap, with one exception (H R = 16384 completes).
