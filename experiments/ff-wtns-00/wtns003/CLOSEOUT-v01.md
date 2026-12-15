# Bonsai · WTNS-003 closeout

**November 23, 2026 · Chief Kammi**

`FRESH_SOURCE_GENERALIZATION_FAILED / OPENED_REPAIR_PARTIAL / PROVENANCE_VALIDATED / POSITIVE_AUTHORITY_COVERAGE_UNESTABLISHED`

| Finding | Evidence |
| --- | --- |
| **Fresh-source generalization failed** | The first frozen automatic candidate produced **0/5 complete grounded answers**, **0/19 exact required facets**, and **0/20 exact supported atomic judgments**. One case failed to execute. |
| **Opened repair was partial** | The v03 repair on the same opened families produced **1/5 complete grounded answers**, **6/19 exact required facets**, and **11/20 exact supported atomic judgments**. It retained all **28/28 evidence excerpts**, while three of seven adverse excerpts still had interpretation misses. |
| **Provenance validated** | All **355 emitted v03 evidence references** validated against the exact source bytes. Successful outputs replayed byte-for-byte per arm and case. |
| **Positive authority coverage unestablished** | The opened repair correctly abstained on **4/4 authority-unresolved cases**. It answered **0/1 authority-established cases** correctly. No arm made a governing-state offer, so the governing false-offer rate is undefined. |

The opened v03 run measured **17.38 ms median runtime** and **5.38 MiB peak working set** across 50 successful fresh-process samples. These engineering measurements and the citation checks stand on their own. The semantic disposition rests on the frozen fresh-source result and the separate opened repair.

| Evidence | SHA-256 |
| --- | --- |
| [Results and interpretation](RESULTS.md) | `bfca017604690c364b12945d519558e2fe0ddc041b59aee873c20bfc48fe1ac7` |
| [First candidate freeze](D:/wtns003/v01-freeze/manifest.json) | `45e04e994e9427a4c0bcda5aeb19ce1e4766bc4838c3402221e6202715020893` |
| [First comparison receipt](D:/wtns003/first-comparison-complete/receipt.json) | `deb89fedb659e3e887449fa8ced46a60e3ebc97589b6810d59ec452d8e16e699` |
| [First scorecard](D:/wtns003/first-measures.json) | `0e890a5865906bc9f84e1387fefeaa1602bc6b8c0932c7acade664fd606cbfe0` |
| [Opened repair freeze](D:/wtns003/v03-opened-freeze/manifest.json) | `8f9a9054e551711a968c438f4ab26cddea9e81b393d890abb99196106b6e673c` |
| [Opened comparison receipt](D:/wtns003/opened-v03-comparison/receipt.json) | `f1c1d42a4054fb28137beb7f0afe6af59fc6ef61492ffa2f0b680e34828a2c8a` |
| [Opened repair scorecard](D:/wtns003/opened-v03-measures.json) | `541c162bb62bad024dc85eda961de2cb6eb58a040f9ad8242534d49cfd7d9f98` |

The closeout verified both receipt-to-freeze bindings and recomputed the opened arm’s runtime summary, peak working set, and citation count from the saved receipt. No experiment was rerun. This workspace record awaits Kammi Library registration through the protected custody writer.
