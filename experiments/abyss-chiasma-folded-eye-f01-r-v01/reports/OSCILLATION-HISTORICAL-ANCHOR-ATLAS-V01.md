# Oscillation and historical-anchor atlas

The endpoint identity is exact only when the latent historical anchor is admitted. `endpoint_factorized_interval` therefore takes `Option<b_anchor>` and returns `RefusedAnchorUnavailable` when the caller has only an exact score anchor. It encloses `(a_t-a_a) M b_a + a_t M (b_t-b_a)` using the supplied interval for `b_t-b_a`; negative sensitivity reverses the endpoint products before forming the enclosure.

On the oscillation control a:0->1->0, the naive path sum is 2 while the live endpoint allowance is 0 when the admitted historical b-anchor is zero. When that latent anchor is unknown, the native primitive refuses. A bounded exhaustive native check covered 58,310 direct integer endpoint outcomes with zero containment failures.

This is a limited scalar bilinear primitive. It does not implement the full two-eye asynchronous bound, multiple mixed-regime anchors, branch lineage, or historical permission and revocation. The previous homogeneous max-prefix result remains within its original contract only.
