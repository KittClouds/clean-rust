# Public Access & Resource Accounting Contract (`SBP-06`)

## 1. Public Observation Boundary
Ordinary mechanisms receive strictly public objects (`PublicObs` with fixed `__slots__`) and raise `AttributeError` on ALL 10 forbidden latent/evaluator fields:
`latent_bit`, `true_state`, `hidden_epoch`, `latent_flag_a`, `oracle_quotient`, `oracle_reward`, `K_clean`, `M_full`, `future_queries`, `superseded_oracle_mask`.

## 2. Full Implementation Resource Contract
- Theoretical state lower bound ($\lceil \log_2 N \rceil$ bits, shared decoder/transition assumed) is reported **separately** from actual implementation memory (`persistent_state_bytes`, `decoder_lut_bytes`, `transition_table_bytes`, `basis_and_scale_bytes`, `metadata_authority_bytes`, `temp_scratch_bytes`, `all_in_peak_bytes`).
- All arrays are verified directly via runtime `arr.nbytes` and operative `dtype` in `Stage 0` (`float64` = `8 B/elem`, `float32` = `4 B/elem`, `int8`/`uint8` = `1 B/elem`, `uint16` = `2 B/elem`, `uint32` = `4 B/elem`).
- Compute environment: CPU-only, `CUDA_VISIBLE_DEVICES="-1"`, max 2 threads, Windows `0x4000`, `<= 2 GiB` tree RSS, `>= 2 GiB` host free RAM, append-only JSONL ledgers (`RESOURCE-LEDGER.jsonl`, `EXPOSURE-LEDGER.jsonl`, `DEVELOPMENT-ITERATIONS.jsonl`).
