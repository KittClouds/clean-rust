# Fly Chief independent review result v01

**Scope:** WILD-01/02 chronology review and decision-replay readiness only  
**Disposition:** `TERMINAL_EXPOSURE_CONFIRMED_BEFORE_LATER_CHANGES`  
**Replay status:** `PENDING_VERIFIED_REPLAY_ENTRY_POINT_AND_RELEASED_DECISION_REFERENCE`  
**Scientific interpretation:** outside this review; the originating lab retains it.

## Independence

I have not authored, tuned, or executed WILD-01/02 in this review. I did not inspect terminal case text, terminal gold judgments, protected transcript bodies, model/scorer outputs, or run a replay. The review began from Chief's sealed scope and the six named evidence files. No source or experiment file was changed.

## Evidence verified

The six scoped files matched the hashes in the sealed scope:

| File | SHA-256 | Result |
| --- | --- | --- |
| `WILD02-EXPOSURE-ASSESSMENT.md` | `8902c202db258de052f10b66badc292c79970f8cc71c12fd1a11fae20f57157c` | PASS |
| `WILD02-EXECUTION-TIMELINE.md` | `71296ba70e1533a419e75fab7bb970f6f63fdc80ea21f9a6ad7682d81aa02315` | PASS |
| `wild02-execution-timeline.json` | `b84e0ebd9fba1b66bb7edefd6b518b89bc06f1205abfffdec276e8913ee94a5d` | PASS |
| `WILD02-CHRONOLOGY-INTAKE-RECEIPT-v01.json` | `3cd3da475c2e67ed79f1bfc8f70681503151b0661a54cb6abb61a33f35a437c0` | PASS |
| `ARCHIVE-MANIFEST.json` | `89cd5c9d5c3516565ad7c78515dc543288c688b1983cce41050d3195eb0440a9` | PASS |
| `SCIENTIFIC-REVIEW-HANDOFF-v01.md` | `1f3832bff1a87a18e5f11bb08dc6c2ec71d26232cc170167b00bd2b13b8955b4` | PASS |

I also checked only the permitted byte size and SHA-256 of the 12 task logs named by `source_spotcheck.matched_task_logs`. All 12 matched the intake receipt, including `task-453`, `task-470`, `task-545`, and `task-605`. I did not read their bodies. No terminal cases, witnesses, or raw transcript bodies were opened.

## Documentary chronology

The record supports this sequence:

1. `Run 0` generated terminal files but aborted during DEV evaluation before terminal scoring.
2. `Run 1` completed terminal scoring at `22:33:18Z–22:34:18.391209Z`.
3. Terminal aggregate and regime results were read at `22:34:24Z–22:34:25Z`.
4. Source edits followed at `22:36:53Z–22:39:09Z`.
5. `Run 2` re-scored terminal at `22:39:48Z–22:40:47.228988Z`.
6. The updated terminal results were read at `22:41:09Z`.
7. Additional source edits followed at `22:47:22Z–22:47:42Z`.
8. `Run 3` performed the final terminal scoring at `22:48:24Z–22:49:24.613771Z`.

Therefore terminal-derived summary information was available before both later edit batches and before the final scored run. Matching final workload and witness hashes do not establish a single untouched pass because the generator was deterministic and the campaign rewrote those files on each invocation.

## Exposure and causal boundary

The correct exposure verdict is:

> Terminal summary exposure was confirmed before later source changes. A blind single-shot qualification claim is unsupported.

The chronology establishes temporal availability of terminal aggregate, regime, and graph-edge results. It does **not** establish which particular edit was caused by which terminal result, or that any edit was made with a specific terminal case in mind. Case-level terminal text and gold judgments were not inspected, so no case-level causal conclusion is supported.

## Aggregate reconciliation

The final aggregate handoff reconciles the preserved report as follows at depth 32:

| System | Overall complete | Adversarial complete | False offers / query | False offers / issued offer |
| --- | ---: | ---: | ---: | ---: |
| `W1_Full_Omega` | `110/190 (57.9%)` | `5/85 (5.9%)` | `100/270 (37.04%)` | `100/195 (51.28%)` |
| `PCW_Omega_v2` | `175/190 (92.1%)` | `70/85 (82.4%)` | `15/270 (5.56%)` | `15/190 (7.89%)` |
| `V5_LearnedEdgeVerifier` | `175/190 (92.1%)` | `70/85 (82.4%)` | `15/270 (5.56%)` | `15/190 (7.89%)` |

These counts reconcile the aggregate report and its denominators. They do not establish per-query decision equality, historical baseline parity, or latency parity.

## Unresolved or unsupported items

- Run 1 and Run 2 release binaries were overwritten by Run 3; their exact executable bytes are unavailable.
- Several intermediate Run 1/Run 2 output files were overwritten before preservation.
- The exact historical compiler/linker attribution is not bound to the intermediate binaries; the captured toolchain identity is marked unverified for this purpose.
- Historical per-query decision records are not evidenced in the reviewed closure. In particular, a frozen ledger mapping each query to offer/abstain, selected witnesses, packed witnesses, completeness, false-offer category, and graph-edge decisions is not available for comparison.
- The preserved aggregate outcomes do not prove that the learned verifier and symbolic system made identical decisions per query.
- The chronology and aggregate outputs support exposure and reconciliation only. They do not support a causal claim that terminal feedback produced any particular later edit.

## Smallest frozen replay binding

The minimum input binding for a decision-level WILD-02 comparison is:

| Role | Manifest path | Bytes | SHA-256 |
| --- | --- | ---: | --- |
| Workload | `experiments/phoenix-wild-02/artifacts/terminal_workload.json` | 1,970,672 | `5547597bb25892191627023263c7112f5fc10be8735a109e84799429b0566d77` |
| Witnesses | `experiments/phoenix-wild-02/artifacts/terminal_witnesses.json` | 114,022 | `196d4c1f32d60b603b01a4315a0448eec12ea871112d3eb844c2fd0d9f66ba44` |
| Split identity | `experiments/phoenix-wild-02/artifacts/split_manifest.json` | 1,460 | `0c1173884183967584a54f55e960bed78f8588b81f35a40b41a64f6a8dccecc7` |
| Frozen configuration | `experiments/phoenix-wild-02/artifacts/frozen_wild02_config.json` | 502 | `de7ced9f7bbd3d5cb123aa38c0c931590d845fb712dea3cab1abd52d4c42eece` |
| Verifier weights | `experiments/phoenix-wild-02/artifacts/edge_verifier_weights.json` | 271 | `23cd51ac7a2e2a0e16a8b7e409bbdc37ee735be403125ea255cc0b55cb8269a0` |

For recorded aggregate comparison, bind the final preserved outcomes as applicable:

- `experiments/phoenix-wild-02/REPORT.md` — `14,355` bytes, SHA-256 `e41fdff41ef0d8892417db1ca0e2e1eddecb6d6975435c41000d8762afccf0e6`.
- `experiments/phoenix-wild-02/graph_edge_audit.json` — `5,232` bytes, SHA-256 `bec972a5df091519e9577114cfbdc6244c4d91fd929fbd832d650805005e6498`.
- Final `leaderboard.json`, `pareto.json`, and `error_anatomy.json` are preserved in the archive manifest, but their decision-level fields must be explicitly inspected and released before being treated as a historical per-query reference.

The final executable is `target/release/phoenix-wild-02.exe`, SHA-256 `6c54aba54485d974679cb1bce360b58413b96f7cfbefcc1623445a61d3a00453`. It is not sufficient by itself for replay because the historical `run-campaign` path regenerates inputs and rewrites outputs. The exact source/dependency closure or a separately verified replay adapter must therefore be bound as the execution implementation.

## Replay-only invocation shape

No replay was run. Before protected replay, Chief must bind an entry point with these properties:

1. Read the five frozen input members above in read-only mode.
2. Refuse split generation, input rewriting, model/scorer mutation, and writes anywhere under the preserved source tree.
3. Write only to a new, empty destination.
4. Emit per-query records keyed by split, system, depth, and query identity, including offer/abstain, selected and packed witnesses, completeness, false-offer category, and graph decisions where the runtime exposes them.
5. Emit a final receipt binding all input hashes, runtime identity, output hash, and counts.

Conceptually:

```text
replay-decisions \
  --workload <frozen terminal_workload.json> \
  --witnesses <frozen terminal_witnesses.json> \
  --split-manifest <frozen split_manifest.json> \
  --config <frozen frozen_wild02_config.json> \
  --weights <frozen edge_verifier_weights.json> \
  --output <new empty replay directory>
```

The command above is a required shape, not an executed or yet-verified command. The historical `run-campaign` command must not be used for decision replay.

## Final disposition

The documentary record is sufficient to classify WILD-02 as terminal-exposed before later changes. It is insufficient for a blind qualification claim or a causal claim about the edits. The next exact dependency is a Chief-bound, replay-only entry point plus a released historical per-query decision reference, or an explicit receipt stating that those historical fields were never saved and therefore cannot be compared. Protected archive extraction, terminal case access, replay execution, WILD-03, and scientific judgment remain outside this review.
