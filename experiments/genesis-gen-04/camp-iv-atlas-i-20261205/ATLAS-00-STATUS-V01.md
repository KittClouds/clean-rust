# ATLAS-00 Status V01 · Instrument qualification (partial)

**Directive:** MONOLITH-IV-ATLAS-I-V01 · **Stage:** ATLAS-00 · **Status:** partially complete. The supervisor is synthetically qualified. Scaled construction has **not** been authorised.

## Completed

1. **Aggregate supervisor** (`scripts/atlas_supervisor.py`). Corrects the per-invocation output check in the Convergence supervisor:
   - one campaign-wide output baseline, fixed in a ledger header on first use;
   - cumulative output with a high-water mark, so deletion does not reset the charge;
   - failed, refused and supervisor-fault invocations are appended to the ledger;
   - admission refused before launch when the output ceiling, disk limit or time budget is already reached;
   - PATH=HEX64 digest binding recomputed from file bytes and refused on malformed or mismatched values;
   - relocated output root or nonempty output root at creation refused.
2. **Synthetic qualification** (`qualification/qualify_atlas_supervisor.py`): 12 of 12 passed. Receipt: [ATLAS-00-SUPERVISOR-QUALIFICATION-V01.json](receipts/ATLAS-00-SUPERVISOR-QUALIFICATION-V01.json).
   - The first run failed T1 because of a supervisor bug (a duplicated keyword argument recorded every successful child as a supervisor fault). That failure was caught, fixed, and the full suite was rerun. The fault path still charged the output, as intended.
3. **Ceiling semantics** are recorded as sampled early-stop safeguards, not hard quotas. Overshoot is measured per invocation. The commit limit is a Job Object limit with a readback check.

## Not completed (ATLAS-00 gaps)

- Independent verification tooling with bounded memory and attributable cost (directive §3, last row). Not built.
- Native-harness protocol binding. The protocol and execution-binding check has been exercised only against synthetic children.
- Streaming posting and occurrence comparison without duplicated sidecars. Not built.
- Exactness controls from Convergence still outstanding: external identity mapping, channel boundaries, empty and singleton populations, ties, refusal, malformed representations.

## Host admission (ATLAS-01 gate)

- Free physical memory: about 5.5–5.7 GB of 31.9 GB at 2026-12-05 (checked twice).
- Directive reserve screen: leave at least max(4 GiB, 25% of available). This leaves about 1.4 GB usable, below the 4 GiB supervised-commit tier.
- Competing workloads running: `kammi-link-gateway-live` about 1.07 GB, `phoenix-shell` processes, `kammid`, and several `kammi-mcp*` processes.
- Modelled 100K bridge demand (about 0.5 GB of CV0 and CV3 construction) would fit in the remaining headroom. The larger tiers do not.

## Decision

**The 100K bridge is not started.** Reasons: the ATLAS-00 gaps above are open; the Convergence exactness controls are open; the native harness has not been bound under the corrected supervisor; and host headroom is below the directive's reserve screen for the 4 GiB tier.

No experiment, build or diagnostic output was produced in this stage beyond the 12 synthetic qualification runs, whose outputs are at most a few megabytes under `qualification/work/`.
