# TR01-R00-SOURCE-EXCAVATION-V01

**What was recovered, from where, and how it was pinned**

Campaign `thist-tr01-gf-02-growing-trees-v01` · authority **proposed** · qualification **HOLD** · AI-only, not independently reviewed.

## Inherited records (ORRÆNIX Workbench R02, read and digest-checked)

| record | revision | bytes | payload SHA-256 matches |
|---|---|---|---|
| thist-research-docket-rescue-first-v01 | `r-orraenix-5bf068984e1f23dbe5549ba7279d85ce21c0e54398e3a1657f8eca75a452d006` | 3642 | True |
| thist-tr01-study-i-code-math-v01 | `r-orraenix-90a6942163d4c4a274c17f39f18b2d6d822648851ec82e2ead18681079b495ff` | 3909 | True |
| thist-tr01-mathematical-pass-ii-v01 | `r-orraenix-bccd9b2812eb8fc629fdacf1ce02dc914ce867b9725dc55a4cdbf5906c833582` | 3967 | True |
| nb-note_f805e9bb3d484d5d | `r-nb-note_f805e9bb3d484d5d-v1` | 4127 | True |
| nb-note_8a6af93f75ae486b | `r-nb-note_8a6af93f75ae486b-v1` | 3508 | True |
| thist-gf01-scientist-review-v01 | `r-orraenix-e852555f1121283e901db22375d69ca0012ee481068ed87e2b12b3c1572cef82` | 2553 | True |
| research-run-thist-living-atlas-gf-01-v01-closeout-a005 | `r-orraenix-ef1171065e966cfca101e3ad9cb0b4863307c77e89bbe6268fc95fba6bed35df` | 3396 | True |

## Geometry sources: pinned commit `aeb190211a56f5e214672e559cd3f679ba56d631` against the current checkout

Checkout HEAD at generation time: `f307b8d4e780568a1b9c48a97723da12ff8633cf` on `lab-snapshot-2026-12-06`. `git diff` of both `phoenix-hyperbolic` trees against the pin is empty.

| file | blob at pin | current checkout |
|---|---|---|
| `rust-native/phoenix/crates/phoenix-hyperbolic/src/hybrid_space.rs` | de33e1124643 | identical |
| `rust-native/phoenix/crates/phoenix-hyperbolic/src/poincare.rs` | bea65242b327 | identical |
| `rust-native/phoenix/crates/phoenix-hyperbolic/src/sphere.rs` | c994c3043f8c | identical |
| `rust-native/phoenix/crates/phoenix-hyperbolic/src/ann_metric.rs` | a7bcfbed7eb9 | identical |
| `rust-native/phoenix/crates/phoenix-hyperbolic/src/ann/metric.rs` | 5091ca2ed3e7 | identical |
| `rust-native/phoenix/crates/phoenix-hyperbolic/src/lorentz_tree/geometry.rs` | 58e83aa31350 | identical |
| `rust-native/phoenix/crates/phoenix-hyperbolic/src/lorentz_tree/score.rs` | 35e60cfc93d4 | identical |
| `rust-native/phoenix/crates/phoenix-hyperbolic/src/lorentz_tree/forest.rs` | 5f77e84c39ad | identical |
| `rust-native/phoenix/crates/phoenix-hyperbolic/src/graph_adapter.rs` | 300504392aa5 | identical |
| `rust-native/phoenix/crates/phoenix-hyperbolic/src/graph_hardening.rs` | 351d34b0bdf1 | identical |
| `rust-native/phoenix/crates/phoenix-hyperbolic/src/manifold_v2.rs` | c8df31174963 | identical |
| `rust/phoenix/crates/phoenix-hyperbolic/src/product_manifold.rs` | 28ea8dd2ac62 | identical |
| `rust/phoenix/crates/phoenix-hyperbolic/src/product_manifold_math.rs` | 2a5fa8268121 | identical |

No frozen predecessor file was modified. The campaign links the two crates read-only as path dependencies.

## The historical adapter was found

`experiments/phoenix-hybrid-01/` is present on this machine, including `src/geometry.rs`. The earlier source study reported that file as absent at the pinned ref; its first commit is the later lab snapshot `7a1c22fe` (2026-12-05), which collected untracked files.

| adapter file | bytes | SHA-256 (now) |
|---|---|---|
| `experiments/phoenix-hybrid-01/src/geometry.rs` | 35029 | 31f0b68e1434fc67e70b5be523c251a1a59b90eddc8f8b979413ca3e57896cc7 |
| `experiments/phoenix-hybrid-01/src/corpus.rs` | 5751 | 0a49d3bf8743e8a029168d006b0415a1eacd7be5063804a3043ea28bb24bf54b |
| `experiments/phoenix-hybrid-01/src/embed.rs` | 26954 | 17b78420ed03c1db4aa2b8ca7f2ef9795af33f97c0da023487b55dbf14d83c38 |
| `experiments/phoenix-hybrid-01/src/eval.rs` | 14367 | b59d2885be3561e706205ba0e96c419eb52d240bc54b9986b65d45e559089f5e |
| `experiments/phoenix-hybrid-01/src/hybrid.rs` | 47828 | c07221d2e594bfc02d49542bbd14e3231b3da265a4c556f49ef0c635c82fd767 |
| `experiments/phoenix-hybrid-01/src/main.rs` | 19281 | 6a50d4a4a200c2c4439980f0e9ec066d22254b8e0656a5cd30c47fdeaec1eedf |

The H0-SCALE receipt does not hash the Rust sources, so these files are **not** proven to be the exact bytes that ran. The evidence that they match is behavioural: every recorded per-query metric reproduces (see the reproduction receipt). The corpora, queries and result files do match the receipt and erratum hashes.

## Data used

| input (under experiments/phoenix-hybrid-01/) | SHA-256 |
|---|---|
| `corpus/authorized_corpus.json` | 8c74f65593085e6c3016a5be0d0696af4f8c2c4ba6ccca843661650119ea9aef |
| `queries/dev_queries_h0.json` | ed6b9271e778f3425ad68063038e1dceac648abf2e45fc4374c104af77d74a71 |
| `indexes/phxe1/gemma300_q4.spans.phxe1` | e25530d88766167cbd6bf6e9936c2ead667eb78f2d09fa00fef0440ab1393573 |
| `indexes/phxe1/gemma300_q4.queries.phxe1` | 5b1c40debfbf462e395933a05bbec58d0f93b243a8c0f247ca6bf19ddbc9db18 |
| `corpus/h0_scale_corpus.json` | 768f4dc3a354191c8029f0d2fa0d5082dfea278ff1717f089d8dd03793d15fd1 |
| `queries/dev_queries_h0_scale.json` | 056e704dadd96835c2a70cafb1b3ed218e1ee1ba88288772d5873d2a02b07aae |
| `indexes/h0_scale/phxe1/gemma300_q4.spans.phxe1` | eeef4ae8fd7515054a97686e7326eeaa55aedb90cf01b236fb846b147ca0f984 |
| `indexes/h0_scale/phxe1/gemma300_q4.queries.phxe1` | 6436faecb518c7e2550367400b361d4959751101468af1d6c51c36edcdb1835b |

The `.phxe1` embedding pages are read through the source's own verified reader (header and section hashes checked) and again by an independent Python reader. No new embeddings were produced.

## Not recovered or not opened

- The GO lists artifacts `art_3e2ae9c4fc9741b3`, `art_9d5dd8b5e6f5ec43`, `art_ced422d8cbd7b393`, `art_0857e2cbd3baf5c4`. Their IDs were **not** mapped to on-disk files; the on-disk H0 / H0-SCALE reports and raw results were used instead.
- H1 protocol documents and the H1 / fresh-dev query files were not opened, executed or consumed. Only `dev_queries_h0.json` and `dev_queries_h0_scale.json` were read.
- Lorentz H4/H768 and Hopf/cone methods of Workstream F were not reproduced: they are not part of the hybrid manifold under repair.
