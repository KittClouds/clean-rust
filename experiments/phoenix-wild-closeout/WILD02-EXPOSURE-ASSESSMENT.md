# Phoenix WILD-02: Terminal Exposure Assessment

**Determination Classification:** **`Terminal exposure confirmed before later changes`**  
**Supporting Timeline & Machine Record:** [`WILD02-EXECUTION-TIMELINE.md`](WILD02-EXECUTION-TIMELINE.md) | [`wild02-execution-timeline.json`](wild02-execution-timeline.json)

---

## 1. Determination

**Terminal exposure confirmed before later changes.**

Surviving session records (`transcript_full.jsonl` Steps `286–631`) and background execution logs (`tasks/task-298.log` through `tasks/task-605.log`) establish with high confidence that `TERMINAL_WILD02` scoring outputs became directly visible in the execution context **twice** prior to subsequent source modifications and additional terminal evaluations:

1. **First Terminal Evaluation & Exposure (`Run 1` -> `Exposure 1`):**
   - `task-470` (`2026-11-17T22:33:18Z–22:34:18.391209Z`, exit `0`) executed the first complete `TERMINAL_WILD02` evaluation across all six systems (`B0_QPS_V2`, `B2_Runtime_Rules`, `W1_Full_Omega`, `PCW_Menu32_v2`, `PCW_Omega_v2`, `V5_LearnedEdgeVerifier`).
   - At **`2026-11-17T22:34:24Z–22:34:25Z` (Steps `474, 475, 478`)**, `read_file` loaded Run 1 `REPORT.md` (`14,358` B, `sha256:da2b1103...`), `graph_edge_audit.json` (`5,293` B, `sha256:14a794cc...`), and `pareto.json` lines `1–800` (`22,881` B slice), exposing terminal aggregate scores, depth `24` vs `32` summaries, per-regime breakdowns across all 14 regimes, and terminal graph-edge counts.
   - **Later edits after `Exposure 1` (`Batch 1`, `22:36:53Z–22:39:09Z`, Steps `507–535`):** Eight file-edit transactions modified `src/discourse.rs`, `src/proof_graph.rs`, `src/lib.rs`, and `src/hunter_v2.rs`.

2. **Second Terminal Evaluation & Exposure (`Run 2` -> `Exposure 2`):**
   - `task-545` (`2026-11-17T22:39:48Z–22:40:47.228988Z`, exit `0`) rebuilt `phoenix-wild-02` and re-evaluated `TERMINAL_WILD02`.
   - At **`2026-11-17T22:41:09Z` (Step `553`)**, `read_file` loaded Run 2 `REPORT.md` (`14,345` B, `sha256:446ac5cc...`), exposing the updated terminal aggregate and per-regime results.
   - **Later edits after `Exposure 2` (`Batch 2`, `22:47:22Z–22:47:42Z`, Steps `590–594`):** Six file-edit transactions further modified `src/discourse.rs`, `src/proof_graph.rs`, and `src/hunter_v2.rs`.
   - `task-605` (`2026-11-17T22:48:24Z–22:49:24.613771Z`, exit `0`) then executed the **third** and final terminal evaluation (`Run 3`), writing the artifacts later captured into the Library preservation archive.

---

## 2. Exact Exposure Boundary: What Was Visible vs. What Stayed Closed

A rigorous forensic distinction separates **aggregate/regime-level terminal outcome visibility** from **case-level terminal fixture inspection**:

### What Became Visible on `TERMINAL_WILD02` Before Final Freeze

- **Overall & Track Metrics (`d=32` & `d=24`):** Exact `All Complete`, `Ord Complete`, `Adv Complete`, `All Offer Rate`, `All False Offers`, `Adv False Offers`, `d=24 Menu Avail`, latency stats, and `pareto.json` optimality flags for `terminal_wild` (`all` and `ordinary` tracks in Step `478`).
- **Per-Regime Breakdowns on `TERMINAL_WILD02` (`d=32`):** Full per-regime `Complete (False Offers)` counts for `Ord1..Ord8` and `Adv1..Adv6`. Crucially:
  - `Exposure 1` (`Step 474`) showed `PCW_Omega_v2` achieving `75.3%` All / `91.4%` Ord / `55.3%` Adv (`37` total FO, `28` Adv FO), with `Adv2_CodeFree_Alias_Paraphrase` at `0/25 (14 FO)`, `Adv1` `4/10 (6)`, `Adv4` `10/15 (5)`, `Adv5` `8/10 (3)`, `Ord3` `10/15 (5)`, and `Ord4` `11/15 (4)`.
  - `Exposure 2` (`Step 553`) showed `Ordinary` rising to `100.0%` (`0` FO) and `Adv1`, `Adv4`, `Adv5` reaching `10/10 (0)`, `15/15 (0)`, `10/10 (0)`, while making clear that **`Adv2_CodeFree_Alias_Paraphrase` remained stuck at `0/25 (15 FO)` on terminal**.
- **Terminal Graph Edge Audit:** Exact `terminal_wild02` valid edge acceptance (`150/175 = 85.7%` in Run 1; `175/175 = 100.0%` in Run 2) and spurious rejection (`70/95 = 73.7%`, breaking out `25/50` namespace collisions vs `10/10`, `10/10`, `25/25` on the remaining categories).

### What Was Never Inspected on `TERMINAL_WILD02`

- `experiments/phoenix-wild-02/artifacts/terminal_workload.json` (zero reads or commands in Steps `286–631`).
- `experiments/phoenix-wild-02/artifacts/terminal_witnesses.json` (zero reads or commands in Steps `286–631`).
- `experiments/phoenix-wild-02/error_anatomy.json["terminal"]` (Step `480` read lines `1–150` inside `["dev"]`; Steps `486, 492, 556` filtered explicitly to `["dev"]`).

### Interaction Between Terminal Reports and DEV Case Diagnostics

Case-level and subcase-level debugging explicitly targeted `DEV` (`error_anatomy.json['dev']` in Steps `486, 492, 556`, and `dev_workload.json`/`dev_witnesses.json` in Steps `584, 586`). However, the workflow did not enforce a firewall preventing terminal summary metrics from reaching the developer/model between iterations: **`run-campaign` evaluated `TERMINAL_WILD02` cleanly on every run, and the session read `REPORT.md` after Run 1 and Run 2 prior to writing Edit Batch 1 and Edit Batch 2.** Consequently:
- Every edit in `Batch 1` and `Batch 2` occurred **with prior knowledge of `TERMINAL_WILD02` aggregate scores, regime-level failure counts, and terminal edge-audit pass rates**, followed by re-scoring `TERMINAL_WILD02` on the updated binary (`Run 2` and `Run 3`).
- Even though individual terminal text passages were never opened, iteratively reading `TERMINAL_WILD02` regime results (e.g., observing `Adv2 = 0/25` on terminal at Step `553`) before modifying `discourse.rs`, `proof_graph.rs`, and `hunter_v2.rs` precludes classifying `Run 3` as a single-shot blinded terminal run.

---

## 3. Why Matching Terminal Input Hashes Do Not Prove a Single Untouched Pass

On disk and inside `ARCHIVE-MANIFEST.json`, the terminal inputs (`artifacts/terminal_workload.json`, `sha256:5547597b...`; `artifacts/terminal_witnesses.json`, `sha256:196d4c1f...`) carry final mtimes from `Run 3` (`2026-11-17T22:49:10Z`), matching deterministic re-generation:
1. `src/benchmark.rs` was frozen at **Step `395` (`2026-11-17T22:28:28Z`, `sha256:a297ca5e...`)** — *before* `Run 0` (`task-453`), `Run 1` (`task-470`), `Run 2` (`task-545`), and `Run 3` (`task-605`).
2. `split_manifest.json` fixes deterministic split seeds (`terminal_wild` seed `6289642209574846467`). Because `benchmark.rs` never changed across `Runs 0–3`, all four `run-campaign` invocations regenerated byte-identical `terminal_workload.json` and `terminal_witnesses.json` files on disk.
3. Simultaneously, three distinct compiled release binaries evaluated `TERMINAL_WILD02` across `Run 1`, `Run 2`, and `Run 3`, with `PCW_Omega_v2` `TERMINAL_WILD02` (`d=32`) complete delivery progressing `75.3% -> 86.8% -> 92.1%` (and adversarial complete delivery progressing `55.3% -> 70.6% -> 82.4%`, false offers `37 -> 15 -> 15`).

Thus, deterministic hash invariance holds only for the **synthetic benchmark generator inputs**, not for the **evaluated system or single-evaluation sanctity**.

---

## 4. Surviving Record Coverage, Unrecoverable Gaps, and Preservation Binding

- **High-Confidence Surviving Audit Chain:**
  - Every `edit_file` and `write_file` event in `Steps 286–631` replays bit-for-bit from `transcript_full.jsonl` to all `14` source/config files plus `verify_wild02.py` in `ARCHIVE-MANIFEST.json`.
  - All `12` WILD-02 background task logs (`task-298.log` through `task-605.log`) survive with exact timestamps and SHA-256 hashes, including `task-453.log` (Run 0 panic), `task-470.log` (Run 1), `task-545.log` (Run 2), and `task-605.log` (Run 3).
  - Exact bytes and SHA-256 hashes of Run 1 `REPORT.md` (`da2b1103...`) and `graph_edge_audit.json` (`14a794cc...`) plus Run 2 `REPORT.md` (`446ac5cc...`) were reconstructed cleanly from `transcript_full.jsonl` `read_file` tool responses (verified by confirming the same reconstruction yields bit-for-bit matches on Run 3 `REPORT.md` `e41fdff4...`, `graph_edge_audit.json` `bec972a5...`, `ablation_report.json` `d44e104d...`, `wild01_regression.json` `f8504f51...`, `frozen_wild02_config.json` `de7ced9f...`, `edge_verifier_weights.json` `23cd51ac...`, and `split_manifest.json` `0c117388...`).
- **Explicit Unrecoverable Gaps (Not Used to Minimize Exposure):**
  - Intermediate compiled `target/release/phoenix-wild-02.exe` binaries from `Runs 0, 1, 2` were overwritten in place by `Run 3` (`sha256:6c54aba5...`, `22:49:08.355775Z`).
  - Intermediate full `leaderboard.json`, `error_anatomy.json`, `frozen_wild02_config.json`, `edge_verifier_weights.json`, and `Run 2` `graph_edge_audit.json` / `pareto.json` were overwritten before preservation.
  - Synchronous `cargo clippy` invocations (`Steps 435, 446, 538, 598`) exist only as transcript tool records without `tasks/*.log` files.
- **Preservation Relationship & Review Status:**
  - All `95` manifest members in [`ARCHIVE-MANIFEST.json`](ARCHIVE-MANIFEST.json) (`sha256:89cd5c9d...`, `git_head: 5954cb8604af44b94ac88e2e59035679e22ee4b4`, captured `2026-11-18T01:14:13.441862+00:00`) and [`PHOENIX-WILD-01-02-RESTRICTED-v01.zip`](PHOENIX-WILD-01-02-RESTRICTED-v01.zip) (`sha256:7bdb6ee5...`) correspond exclusively to the post-Run-3 state produced at `22:49:24Z–22:50:16Z`.
  - Under Library seal `sha256:0ff2705c1578cd0d92e4f93fa4fa20532e4e057e05e809c3154ff98f07a9b260` and review handoff seal root `sha256:e7ebb661f575355b76b25f440cb939fe55d2cf1a38f57a2b9e6123e530a5f441`, this investigation resolves the previously unresolved `terminal_chronology` status as **`Terminal exposure confirmed before later changes`**, leaving any scientific admissibility or qualification decision to the Library / scientific review panel.
