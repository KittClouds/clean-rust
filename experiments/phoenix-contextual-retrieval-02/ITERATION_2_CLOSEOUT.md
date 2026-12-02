# Phoenix contextual retrieval · Iteration 2 closeout

**November 23, 2026 · Chief Kammi**  
**Disposition** `POSITIVE_VALIDATION_REPLICATION / PRODUCTION_NOT_QUALIFIED`

| Finding | Evidence and disposition |
| --- | --- |
| **Retrieval improvement replicated** | The frozen RevB Strict arm passed all five preregistered criteria on the single 3,554-query validation flight. Against QPS V2.01 literal search, it gained **+74 net relevant @10** (80 recovered, 6 displaced), **+111 net relevant @100** (118 recovered, 7 displaced), and **+1.55 percentage points Hit@10**. Quora supplied 72 of the 74 top-ten gains. The other corpora combined contributed +2 at @10 and +10 at @100, with flat Hit@10. |
| **Existing safety regression check passed** | On the existing development suite, RevB Strict recovered all 8 positive cases, made 0 new pulls on 28 negative cases, and admitted 0 of 12 targeted negative counterexamples. These previously used cases support regression coverage only. Unseen safety remains unmeasured. |
| **Long-document performance gate failed** | SciDocs median end-to-end latency rose from **1.19 ms to 5.30 ms (4.44×)**. Its triggered guard-and-merge stage took **3.63 ms median and 7.43 ms p99**. Repeated tokenization of full abstracts was the reported bottleneck. This blocks production qualification. |

## Original V1 retained as negative evidence

- **Numeric biomedical aliases.** Bare `2`, `19`, and `2019` could activate or satisfy disease-alias matching outside biomedical expressions, weakening exact version, year, and numeric matching.
- **Original-query coverage floor.** Shortening a query could reduce the required match count, admitting a document that failed the coverage floor under the original query. The development counterexamples include queries without protected identifiers.

The original V1 manifest and counterexample results retain the failed candidate and its lineage. RevB Strict is the preregistered primary arm. RevB Bio remains diagnostic. QPS V2.01 remains the production incumbent, and the held-out partition remains unopened under the recorded stop rule.

## Evidence

| Artifact | SHA-256 |
| --- | --- |
| [Original V1 manifest](FROZEN_CANDIDATE_MANIFEST.json) | `317c25501bd65652e30d808bd12f2fa3e66f86297a16891c1927e07845c21bdf` |
| [RevB manifest](FROZEN_CANDIDATE_REVB_MANIFEST.json) | `372564b51074dd0b7c493bea6bcebbb383a66021113e5314e104298b1c0d67b7` |
| [V1 counterexamples and RevB development comparison](results/rev_b_dev_comparison.json) | `05a19e3a6f7a5118d70525fb660958993febd836b12c9d22d414b6c3f4a4637d` |
| [Validation preregistration](VALIDATION_PREREGISTRATION.json) | `a6302d3e694d55a7c14aaa1f2e69ae42dd7371b10838c52329f46d830be1c551` |
| [Single-shot validation receipt](VALIDATION_EXECUTION_RECEIPT.json) | `240830480dd2bad0eabdb769259dad84e6b855b9adea7fc266e87697437b91e2` |
| [Raw validation results](results/rev_b_validation_eval.json) | `7bc16eb3cc01d0887fe8e9e4e6499f6bc4ccebc6953a6636b1cbde95edd1eadb` |

The ten archived artifact hashes and sizes matched the execution receipt at closeout. No experiment was rerun. This workspace record awaits Kammi Library registration through the protected custody writer.
