# FF-UB-53 Native R/Q/N Policy Contract (recovered)

**Date:** 2026-12-03  
**Status:** source-recovered; no policy replay or scoring performed by this rescue pass.  
**Scope:** FF-UB-53 v02 initial-state policies only. This is an implementation transcription, not a new qualification.

## Frozen score substrate

For a rendered packet (p=(	ext{fact},	ext{question})), the frozen encoder produces a 1536-dimensional vector

\[
x(p)=\left[\operatorname{mean}(h_t:t\in Q),\;\operatorname{mean}(h_t:t\in F)\right],
\]

where (Q) is the question span, (F) is the premise/fact span, padding and special tokens are excluded, and the encoder's last hidden state is cast to FP32. The two 768-dimensional means are concatenated in question-then-fact order. Features are standardized with the frozen selector scaler, (z=(x-\mu)/\sigma).

The frozen selector is `Linear(1536,64) -> GELU -> Dropout(0.1) -> Linear(64,1)`, plus an independent scalar `stop_bias`. It has 98,434 parameters; inference calls `eval()`, disables gradients, and does not update the encoder or head. Thus dropout is inactive. For candidate (i), write its scalar output (s_i=f_\theta(z_i)), and STOP score (s_\bot=\operatorname{FP32}(\texttt{stop\_bias})).

## Native policies

For an ordered premise menu (i=0,\ldots,n-1):

**R — actual-goal absolute arbitration**

\[
R=\operatorname*{argmax}_{i\in\{0,\ldots,n-1,\bot\}}\{s_i(c,g),s_\bot\}.
\]

The STOP entry is appended at index (n). NumPy `argmax` returns the first maximum, so premise order breaks candidate ties and a candidate wins an exact tie with STOP because STOP is last.

**Q — actual-goal relative arbitration**

For a premise containing the current entity (c), let (o_i) be its other entity. `alternate()` preserves the fact and actual goal (g), and changes only the question's current-entity alias from (c) to (o_i). Then

\[
d_i^Q=s_i(c,g)-s_i(o_i,g),\qquad Q=\operatorname{choose}(d^Q).
\]

If the premise does not contain (c), it is incidence-ineligible and its contrast is `None`.

**N — neutral-goal relative arbitration**

The same incidence and alternate-current construction is used, but both sides receive the same selected neutral goal alias (g_N):

\[
d_i^N=s_i(c,g_N)-s_i(o_i,g_N),\qquad N=\operatorname{choose}(d^N).
\]

The alias is selected without labels. The deterministic scan starts at `stable([NAMESPACE, "neutral-goal", family_id, surface]) mod 126` over Entity2..Entity127, wrapping until it finds an alias outside the menu's occupied aliases and reserved current/neighbor aliases; Entity0 and Entity1 are reserved. `stable(v)` converts the first 16 hexadecimal characters of SHA-256 over `str(v)` to an integer.

For Q and N, `choose()` initializes STOP at index (n) and best contrast at zero, then replaces the choice only for a strictly positive contrast. Therefore all nonpositive values, `None`, and zero ties resolve to STOP; a positive tie resolves to the earlier premise. STOP is a separate sentinel, not a premise occurrence.

## Surface and identity rules

The frozen grammar renders original, contains, and passive forms; `mixed` uses the public per-premise form inventory. The public join preserves semantic Current/Goal IDs and the original question root separately from each rendered surface. Premise identity is `(domain, case_id, premise_id)` plus the exact premise-text SHA-256 and menu order. Candidate arrays are aligned to the native `premise_id` order; the STOP index is (n). R vectors contain (n+1) values (premises then STOP); Q and N vectors contain (n) contrasts.

## Source and artifact identity

Authoritative release: `C:\phoenix-target-overgraph\ff-ub-53-20261018-v02`; RUN-MANIFEST SHA-256 `bd2c9779f162efd8ded1b38261a105bc0799d9a9bd29e05817e38c5dfc1c04b7`.

| Artifact | Bytes | SHA-256 |
|---|---:|---|
| `source/common.py` | 4,017 | `899495738bd548b43e92e1bcd8d74a26b70926b073065886946a8b7b2089e340` |
| `source/catalog.py` | 6,707 | `d59a6e81316939cd77fc610d28cac5246266e1fb3a00ec87d2e227ef3b14aeee` |
| `source/population.py` | 5,157 | `56c282bdda4ae6126f70d0b5e4c6b34f90d08c6ac052150370b1bc762609124a` |
| `source/extract.py` | 245 | `5a953869285940b07208c039e9ec2f49f14a0ef6320d94c88de16f13cc0f5c71` |
| `source/engine.py` | 5,848 | `1a6665fe67be24448824d1dd02c50dec7a3d1902bc41e229d5f726235fafa9fe` |
| `source/contrast.py` | 1,075 | `872b86af1dd7e8665e36e66c9037717bc8cdca08d132aa6928cda7b2342cc285` |
| `source/surfaces.py` | 5,469 | `fbc72ac3b33aa3f5892209e4d6bd786c02619145c2f69161b70882fb777740b2` |
| `source/features.py` | 3,746 | `a7b0f64a9db7cdd20f32e480ce64878b902c0a3c33ded52dbc61c39c19f46077` |
| `source/infer.py` | 4,210 | `4b8ecae8f2ab2f52596165e26074ec843314bce102f09c42ef8872cd703577f9` |
| `source/score.py` (historical scoring implementation reference; not run in rescue) | 18,455 | `a1cde1e4954328c33e004ecf4b33d39bd6bb7f0132c69461cced78fbd9fe99b0` |
| inherited `UB-26/source/predict.py` | 2,868 | `9a774543b116d23c20f2b28f590024caf2551c88a18961c304b2e332d1b0bbd4` |
| inherited `UB-25/source/executor.py` | 2,726 | `9e2a58d3bb25993d09a4ddae223b34a468c19880bb244d8e4eb4172f03f330f7` |
| `MOVING-head.pt` | 396,185 | `221713a6e0ea5c4109980d0124669ee2cb5ef90cb00dadfe09323c39a370ed9b` |
| `SELECTOR-SCALER.npz` | 12,788 | `eaec6e806b074ed2b970a893204f14c0ac38f5bd692e25fd276c27de6acdcf95` |

`common.py` binds encoder revision `f821af159246ab4ac84669d42533281366bc55ab`, and verifies parent FF-UB-51, UB-25 and UB-26 manifest identities before loading their frozen source. The above paths are historical references; this rescue did not load the tokenizer/model, initialize CUDA, fit a head, replay policy outputs, or open a truth artifact for analysis.

## Evidence limits

The R/Q/N public identity join is complete for 21,120 initial menus, but does not calculate correctness, policy accuracy, oracle union, or full-execution success. `LOCAL-DECISION-LEDGER.jsonl` was inadvertently read at one row before the join work; the incident is recorded in `R1-PRETRUTH-ACCESS-INCIDENT-v01.json`. Consequently the originally intended clean pretruth status is invalidated, and R1 remains blocked pending incident disposition plus explicit row-level truth authority.
