# MONOLITH Convergence · Workbench Registration Addendum V01

**Campaign:** `MONOLITH-IV-G3C-CONVERGENCE-V01`  
**Classification:** Developmental scientific research; proposed evidence  
**Purpose:** Append the current ORRÆNIX Workbench registration receipts without modifying earlier closeouts or historical attempts.

## Current route and retention

Registration was completed through the ORRÆNIX Workbench R02 Library registrar using shared Notebook metadata records. The authenticated Notebook writer was `orraenix-website-agent`; Library records were created by `orraenix-library-registrar-v1`. Retention was metadata-only: no source text, parsed payload, logs, or binary artifact contents were uploaded. Each Notebook body lists client-computed artifact paths, byte lengths, and SHA-256 values. Each Library registration is proposed evidence only; the registrar returned `scientific_qualification: HOLD`.

The earlier Kammi V3 manifest drafts remain local historical staging files and are not the current write route. The first V3 registration attempt was rejected before Library run creation because its protocol digest field had 65 hex characters. That failed submission is separately represented below. The corrected timing-protocol hash is a post-run reconciliation and does not create a valid pre-run binding retroactively.

## Registered attempts

### Primary CV0–CV3 factorial — completed

- Notebook source: `notebook:research-run-genesis-camp-iv-convergence-principal-a002`
- Notebook revision: `r-orraenix-16836c848a6af943af75595ecba20415d3c5083b6d8a11ca1fd9ec304582555f`
- Notebook payload SHA-256: `6a775c399b7f79afc4612643a4a49a90098ee03a2ff600658de183ef5dd4ca6e` (source read-back matched exactly)
- Library run: `research:run:genesis-camp-iv-monolith-convergence:convergence-primary-20261205-a002:5c14bcec698be58361ae`
- Library run revision: `r-lib-5c14bcec698be58361aee0c8943cffa0eafab16d9fff854d0079defa4debaa19-0`
- Library artifact metadata record: `research:artifact:5c14bcec698be58361aee0c8943cffa0eafab16d9fff854d0079defa4debaa19-1`
- Library commit: `c-lib-5c14bcec698be58361aee0c8943cffa0eafab16d9fff854d0079defa4debaa19`
- Returned record digests: run `3a2ce8d26df50c72d7fdce8cd7e459a1ab04728cab47500814e18ef87dd2833`; artifact metadata `94c725990b70e38e443c90be2e31436f0f384ea4471b0bcf89e363631afa73f3`.
- Registrar receipt: `verified: true`; read-back of both Library records matched the returned revision IDs, commit and digests.
- Attempt: `convergence-primary-20261205-a002`; status `completed`.

### Initial invalid registration — failed

- Notebook source: `notebook:research-run-genesis-camp-iv-convergence-registration-fail-a001`
- Current Notebook revision: `r-orraenix-db62f91726ee7c9b88b25725bad353501d812f9d30fa7b349f67faa381caa84c`
- Current Notebook payload SHA-256: `05e9a40fbc7b33a2b51a153aab5be93a4207f3a1821a94ad44ef48602882caab` (source read-back matched exactly; earlier revision preserved)
- Library run: `research:run:genesis-camp-iv-monolith-convergence:convergence-regfail-20261205-a001:a92ba4dad5554b96ae03`
- Library run revision: `r-lib-a92ba4dad5554b96ae03f5a1343615263f487800c3d0c55a5c92dd926ee59fc5-0`
- Library artifact metadata record: `research:artifact:a92ba4dad5554b96ae03f5a1343615263f487800c3d0c55a5c92dd926ee59fc5-1`
- Library commit: `c-lib-a92ba4dad5554b96ae03f5a1343615263f487800c3d0c55a5c92dd926ee59fc5`
- Returned record digests: run `6914ea7d19596723f59ce9d20e208cd3f63fca95761e61d1d04e44cb02a290b0`; artifact metadata `d14ca10b6b7af4513357bb71aba403bc04690041192ae657d9c6f62bc4a463e0`.
- Registrar receipt: `verified: true`; read-back of both Library records matched the returned revision IDs, commit and digests.
- Attempt: `convergence-regfail-20261205-a001`; status `failed`. The failed attempt created no Library record at first; this explicit record preserves that rejected submission and its local request ID.

### CV-03 and CV0-S rescue stop — aborted before build

- Notebook source: `notebook:research-run-genesis-camp-iv-convergence-cv03-stop-a001`
- Notebook revision: `r-orraenix-5f13455dfdbb6449339aef70ba1a8e89b68127cbb1308c4ee8b86b49e36d818a`
- Notebook payload SHA-256: `10d0ea43f9e6c19eea5e2649a507069743841d8da530095f639b5cf347122666` (source read-back matched exactly)
- Library run: `research:run:genesis-camp-iv-monolith-convergence:cv03-stop-20261205-a001:1e1269edb19cc977559c`
- Library run revision: `r-lib-1e1269edb19cc977559c3e626746abced7be79a72b719a3653a92172c926ac3c-0`
- Library artifact metadata record: `research:artifact:1e1269edb19cc977559c3e626746abced7be79a72b719a3653a92172c926ac3c-1`
- Library commit: `c-lib-1e1269edb19cc977559c3e626746abced7be79a72b719a3653a92172c926ac3c`
- Returned record digests: run `23b48998301bec530226ecaf1866f7f9833d56af9557e56d7a3e91fc284d693c`; artifact metadata `2df17bd9c379dded1b17950d062914b17a0eca347b187f0726e860333ad95767`.
- Registrar receipt: `verified: true`; read-back of both Library records matched the returned revision IDs, commit and digests.
- Attempt: `cv03-stop-20261205-a001`; status `aborted`. The separate rescue source remains unbuilt, unqualified and unmeasured; this is a resource stop, not mechanism evidence.

## Scientific limits retained

- Primary result: exact CV0–CV3 composition and additive compacted-memory savings on the frozen SCALE100K representation; the compressed arms have material workload-specific latency costs.
- Timing cells remain descriptive because the historical pre-run receipt's protocol digest was malformed; the valid file hash and reconciliation are recorded in Closeout V02.
- The aggregate diagnostic-output ceiling was exceeded by `391,418,949` bytes. No further builds, tests, or measurements were launched after the stop.
- No CV0-S layout effect, bounded-pair reconstruction effect, or execution-rescue claim is established.
- No promotion, qualification, production integration, or authority change is implied by registration.
