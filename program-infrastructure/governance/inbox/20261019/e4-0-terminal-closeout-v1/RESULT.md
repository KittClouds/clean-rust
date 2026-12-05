# E4-0 original scoring and independent replay

**Disposition:** `PASS_SIMULTANEOUS_FRESH_BUNDLE_QUALIFICATION`.

The one authorized primary-panel exposure was followed by one CPU scoring execution,
seven registered original outputs, released fencing, and successful independent replay.

| Endpoint | Balanced accuracy | Simultaneous lower bound | Pass |
|---|---:|---:|---|
| context_identity | 0.9987470068107124 | 0.9983882813856213 | True |
| entity_identity | 0.9990043628414291 | 0.9986798565231279 | True |
| exact_target_both_novel | 0.9972222222222222 | 0.9925925925925926 | True |
| exact_target_context_novel | 0.9989056832506629 | 0.998292416697658 | True |
| exact_target_entity_novel | 0.9990520614886097 | 0.9985042284851929 | True |
| exact_target_in_domain | 0.9999601847427934 | 0.9998407389711738 | True |
| observed_state | 0.9999186197916666 | 0.999755859375 | True |
| relation | 1 | 1 | True |

The floor is 0.90; the frozen whole-quartet bootstrap uses 10,000 draws and alpha 0.00625 per endpoint.
The result covers the registered fresh primary population with seen templates. Template and joint truth remain escrowed.
No refit, threshold change, new population, re-extraction, or GPU model execution was performed in this stage.

## Disclosed nonnumerical amendments

The owner approved a separate auditor to check actual Ledger gateway/materialized-read receipts,
and runner v02 to declare the Windows memory-query argument/return types correctly.
The original frozen files and failed full-size synthetic rehearsal remain preserved.
The new full-size scorer-to-fresh-process-replay synthetic rehearsal passed before protected contact.

Original result seal: `sha256:77f621574c5b36cf11866e0937e891dc4d3d492f541432b46e9c22a1c97cad19`.
Independent replay seal: `sha256:470af2f85767c2d1fddbf565ad2ba9c2e371801e5c64eea5d5b63e115b0e2700`.
Terminal seal: `sha256:1bd7909765c045ddf2a2e33c527aefb2db403ee79f59e2b85f0e26f5e055f9dc`.

E4-01 remains closed. This result grants no operational promotion or additional flight.
Native generic executor MODEL markers are conservative launch telemetry; this stage performs cached CPU readout arithmetic.
