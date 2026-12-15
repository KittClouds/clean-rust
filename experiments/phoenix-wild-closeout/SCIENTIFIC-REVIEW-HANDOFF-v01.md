# WILD-01/02 scientific closeout handoff

Read-only custody review for the originating lab and an independent reviewer. The [preservation manifest](ARCHIVE-MANIFEST.json) identifies the exact captured bytes. It is bound by the verified Library seal `sha256:0ff2705c1578cd0d92e4f93fa4fa20532e4e057e05e809c3154ff98f07a9b260`. This handoff carries aggregate observations and references. It carries no terminal rows, gold judgments, or grant.

## Evaluation integrity

**Disposition: terminal exposure unresolved.** No independent blind qualification claim is supported by the available chronology.

The sealed `experiments/phoenix-wild-02/src/campaign.rs` generates all three splits inside the campaign, writes the terminal workload and witnesses, performs development work, writes the frozen configuration, then builds the terminal workspace and evaluates it. This shows the ordering prescribed for one invocation. Running the campaign again can regenerate splits and rewrite the configuration and output files. Matching terminal bytes therefore do not identify a single first run.

| Captured item | Last modification on November 17, 2026 (EST) |
| --- | --- |
| `src/campaign.rs` | 17:28:45.651 |
| `src/hunter_v2.rs` | 17:47:55.911 |
| Release executable | 17:49:08.355 |
| Terminal workload | 17:49:10.413 |
| Split manifest | 17:49:10.414 |
| Frozen configuration | 17:49:21.588 |
| Machine-readable leaderboard | 17:49:24.543 |
| Report | 17:49:24.552 |

Source and output identities for these files are in the seal-bound manifest. The timestamps describe the captured files' last writes. They cannot establish first execution, first view, which interim reports Argon saw, or total terminal runs. To resolve this, obtain Argon's original command and build receipts, first terminal generation and inspection evidence, and source diffs across each invocation. Bind the receipts to the executable, config, and split hashes. If those records show feedback before later changes, classify the affected result as terminal-exposed exploratory evidence. If they remain incomplete, retain the unresolved classification.

## Compiler and dependency evidence

Both current Cargo target directories contain byte-identical `.rustc_info.json` metadata `sha256:488a5f644f796ffe407e539dc0f5adc051f1b0070e6f1adf688d910f64afbd57`. It reports Rust 1.96.0, commit `ac68faa20c58cbccd01ee7208bf3b6e93a7d7f96`, host `x86_64-pc-windows-msvc`, consistent with the capture host. This cache metadata sits outside the original preservation seal. It does not bind the historical compiler or exact linker to either captured executable. The two Cargo locks, local dependency sources and runtime weights are already covered by the manifest. Compilation receipts or a reproducible binary comparison are still needed for stronger compiler attribution.

## Aggregate reconciliation

The sealed leaderboard names the split `terminal_wild`. The report calls it `TERMINAL_WILD02`. At depth 32 there are 270 queries, of which 190 are answerable. The adversarial subset has 150 queries with 85 answerable. Complete delivery is measured over answerable queries. False offers have separate query and offer denominators.

| Configuration | Complete, overall | Complete, adversarial | False offers per query | False offers per issued offer |
| --- | ---: | ---: | ---: | ---: |
| `W1_Full_Omega` | 110/190 (57.9%) | 5/85 (5.9%) | 100/270 (37.04%) | 100/195 (51.28%) |
| `PCW_Omega_v2` | 175/190 (92.1%) | 70/85 (82.4%) | 15/270 (5.56%) | 15/190 (7.89%) |
| `V5_LearnedEdgeVerifier` | 175/190 (92.1%) | 70/85 (82.4%) | 15/270 (5.56%) | 15/190 (7.89%) |

These counts reconcile the sealed report and aggregate rates. Decision-level equality and historical baseline parity still require a reviewer replay. The learned verifier matched the symbolic system on these aggregate quality measures. Latency comparisons need separate measurement conditions.

## Failure index and scientific boundaries

| Finding | Evidence to request for an authorized case-level review |
| --- | --- |
| WILD-01 reported four DEV false offers and a three-passage chimera | WILD-02 `artifacts/wild01_four_false_offers_autopsy.json`; historical `artifacts/wild01_regression.json` |
| WILD-02 reports all 15 terminal false offers in `Adv2_CodeFree_Alias_Paraphrase` | WILD-02 `error_anatomy.json` and the corresponding workload/witness identities |
| Typed graph reports 70/95 spurious edges rejected, leaving 25 accepted; the report attributes all 25 to the namespace-collision category | WILD-02 `graph_edge_audit.json` and the registered terminal graph inputs |
| Removing atomic packing on DEV increased adversarial complete delivery from 82.4% to 97.1% (+14.7 pp), with recorded false offers falling from 12 to 2 | WILD-02 `artifacts/ablation_report.json`; preserve the capacity and packing contract in the reproduction |
| Removing alias/concept expansion on DEV reduced adversarial complete delivery from 82.4% to 70.6% (−11.8 pp), with recorded false offers falling from 12 to 0 | Same ablation report and configuration |

The 25 audited edges and the 15 false offers are distinct units. A common cause requires case-level evidence. The dev ablations describe switches in one combined system. They motivate testing whether traversal and sufficiency need different edge rules. That remains a hypothesis. The captured results leave transfer to a real Phoenix workspace, live packing parity, and production claims open.

## Independent reviewer handoff

Start with this summary plus sealed source and dependency bytes approved for review. The main WILD-02 executable routes directly into a full campaign that writes artifacts. Before replay, identify or provide an isolated inspection entry point that consumes the exact preserved workload, witnesses, configuration, and weights. Use a create-only output directory and make original inputs read-only. Any adapter should change only input/output plumbing and be reviewed for decision parity. Bind the exact role, input objects and runtime before protected delivery.

The reviewer should return per-query exact comparisons keyed by split, system, depth and query. Compare offer/abstain, selected and packed witnesses, completeness, false-offer category, and the relevant accepted/rejected graph edges. Record which fields have no historical per-query counterpart. Recompute counts and denominators independently, preserving both new results and old outputs. Complete the restricted case index with original IDs and fixture hashes inside the authorized scope. Keep case text and gold out of the shareable report.

**Next executable action:** Collect Argon's original run, inspection and edit receipts for the chronology. The independent replay still needs an appointed reviewer, exact terminal-member access and a verified replay path. No candidate rerun, source optimization, Flight 01 run or WILD-03 operation was performed. Any fresh WILD-03 evaluation needs a new independently controlled population, frozen candidates and predictions before reference release. Off-host restore and Flight 01 proceed on their own paths.
