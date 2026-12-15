# OWNER-GO · CLAUDIA-GF Authorization & Hard Prohibitions

> **Header Reference:** `OWNER:GO | CLAUDIA-GF`  
> **Active Stage:** `Stage 1 — Greenfield Scaffold, Historical Recovery & Read-Only Reproduction Verification`  
> **Verbatim Header Status:** The literal `OWNER:GO | CLAUDIA-GF` block from the coordinating session prompt was not separately stored on disk or transmitted verbatim to the Stage 1 subagent; all authorization flags and hard prohibitions below reflect the explicit directives received in `<Agent System Instructions>` and the Stage 1 task dispatch (`2026-12-01T12:06:46Z`). Any additional verbatim lines from `OWNER:GO | CLAUDIA-GF` should be pasted into this document before Stage 2 execution if required by the coordinator.

---

## 1. Verified Authorization Flags

- `CLAUDIA_GF_GREENFIELD_ACTIVE`: `true` (isolated new experiment directory `C:\code land\clean-rust\experiments\claudia-gf-v01\`)
- `STAGE_1_AUTHORIZED`: `true` — greenfield directory scaffold, historical file/manifest recovery, read-only `test_all.py` execution via `CLAUDIA_SMOKE_OUT`, read-only DEV reproduction of historical checkpoints (`runs/{tp,graph,recurrent,recurrent-cond,ruler}/model.pt`), and initialization of §16 continuity files & ledgers.
- `HEAVY_OUTPUTS_REDIRECTED`: `true` — all checkpoints, caches, runs, logs, and smoke outputs MUST be written ONLY inside `D:\codex-runs\claudia-gf-v01\`.
- `READ_ONLY_HISTORICAL_REPRODUCTION`: `true` — `C:\code land\clean-rust\experiments\Claudia\world-state-architectures-20261003-v01\source` may be imported read-only (`python -B`, `CLAUDIA_SMOKE_OUT=D:\codex-runs\claudia-gf-v01\repro_smoke`), and `cache/tensors-DEV.pkl` / `cache/synth-DEV.pkl` / `runs/*/model.pt` may be read-only loaded.
- `STAGE_2_NEW_TRAINING_IN_STAGE_1`: `false` — Stage 1 performs zero model training and zero model selection.

---

## 2. Hard Prohibitions (Non-Negotiable Boundaries)

1. **Read-Only Immutability on Historical Claudia:** NEVER write, modify, delete, or generate `__pycache__` / `.pyc` / smoke files inside `C:\code land\clean-rust\experiments\Claudia\`. Always run Python with `-B` (`sys.dont_write_bytecode = True`) and set `CLAUDIA_SMOKE_OUT=D:\codex-runs\claudia-gf-v01\repro_smoke`.
2. **Forbidden Sealed & Transfer Splits:** NEVER open, inspect, copy, cache, train on, or evaluate on:
   - `BANK-v3-expanded` protected evaluation (unopened)
   - `BANK-v4` `TRANSFER` split (`corpus/TRANSFER/`)
   - `BANK-v5` `MECHANISM_TRANSFER` and `JOINT_TRANSFER` splits (`corpus/MECHANISM_TRANSFER/`, `corpus/JOINT_TRANSFER/`) and `diagnostic_views/JOINT_TRANSFER_FAMILIAR/`
   - Any `sealed`, `confirmatory`, `holdout`, `stage-b`, `r3-*`, `128-jev`, or custody-protected split.
3. **Forbidden Pretrained Backbones:** NEVER touch, load, probe, fine-tune, or extract embeddings from pretrained `LFM`, `Qwen`, or `DeBERTa` models.
4. **Strict Write Partitioning:**
   - Code, documentation, manifests, and compact ledgers/receipts ONLY in `C:\code land\clean-rust\experiments\claudia-gf-v01\`.
   - Heavy artifacts, checkpoints, tensor caches, run directories, logs, and smoke outputs ONLY in `D:\codex-runs\claudia-gf-v01\`.
5. **No Custody/Authority Self-Promotion:** All Kammi Library records stay strictly under `namespace: "research"` (or `agent` pain signals) with `authority_status: "proposed"`. Never write to `custody:` or `phoenix:`. Never print, log, or paste credentials/tokens.
6. **Verify Before Reporting:** Every numerical metric, test count, and SHA-256 hash reported must come directly from observed disk artifacts and executed `-B` outputs.
