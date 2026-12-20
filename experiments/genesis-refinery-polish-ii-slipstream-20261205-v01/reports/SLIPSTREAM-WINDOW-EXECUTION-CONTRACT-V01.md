# Slipstream window execution contract V01

## Status and scope

This is an isolated, opt-in query-execution profile for the inherited raw-exact C0, W1-H / IDX-P1 engine. It does not change the persistent GNRF v1 representation, scoring rules, query configuration, or default dense workspace. The feature is enabled as `slipstream`; the existing dense implementation remains the reference and fallback.

## Execution sequence

1. Build the ordinary query groups and global statistics once.
2. Resolve the incumbent pool limit before visiting postings. Refuse unsupported configurations before traversal when the request uses V3 inventory, the competitive scheduler, a pool above its configured cap, or a pool larger than the window.
3. Keep a monotone cursor for each query-group expansion posting list. Visit postings in existing list order while advancing across disjoint internal-document ranges.
4. For each window, initialize and reuse local winner rows, coverage values, and document stamps. Advance the stamp epoch when reusing the local slots across windows.
5. Apply the existing document-local winner arithmetic in the original group and expansion order. Count each eligible tier and feed exact candidates into bounded global survivor state.
6. Finalize the global pool using the existing score ordering and document-id tie order, then continue through the existing structural scoring, menu, packing, and evidence stages.

The algorithm preserves one logical population and global relevance statistics. It does not rank windows independently and concatenate local menus. The incomplete final window is processed by the same half-open internal-document range logic.

## Observable contract

- Dense and Slipstream query outputs are compared exactly, including score bits, ordering and result digests, on the exercised synthetic controls.
- Posting cursors are monotone and persist across windows within one query; each query starts with fresh cursors.
- Window-local stamps use a distinct epoch per window. A prior window cannot make a later document appear initialized.
- Ordinary Slipstream observations report that the population-wide touched-document inventory and winner inventory are incomplete. Complete touched-inventory capture is opt-in and uses population-proportional buffers.
- The profile is qualified for the tested raw-exact W1-H / IDX-P1 configurations and the separately tested A1-P feature combination only. This does not qualify every feature combination.

## Limits

The implementation bounds the winner rows and document-stamp slots by the configured window. Other state, including document-level score and coverage arrays and general workspace state, remains population-sized. The observed workspace is therefore not O(window) overall. No persistent format, source identity or external host contract changed.
