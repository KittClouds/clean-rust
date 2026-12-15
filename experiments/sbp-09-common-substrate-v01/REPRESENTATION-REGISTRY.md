# REPRESENTATION-REGISTRY · FIREFLY XI (`SBP-09`)

Frozen prior to `Stage B–F` evaluation. All byte totals bill **state + metadata + codebooks + readouts + update operators + sparse indices + authority ledger + recovery/checksum + peak scratch workspace**.

| ID | Family | Factorization | Persistent Allocation Components | Peak Cap Contract | Role Read/Write Support |
| --- | --- | --- | --- | --- | --- |
| `R0_separate` | Separate disjoint per-role | None | `K` disjoint buffers + headers + per-role readouts/ops | `<= 2x` persist | Clean write isolation; duplicates shared factors `K`x |
| `R1_dup_cache` | Duplicated common+private caches | Replicated `g` | `K` copies of `g` + private slots + sync/version meta | `<= 2x` persist | Fast local read; sync cost + `K`x shared-field waste |
| `R2_shared_record` | Normalized shared record + private | Explicit 1 copy `g` | `1` `g` + `K` private + scope/version header + COW overlay | `<= 2x` persist | Exact storage economy when `g` agrees & valid |
| `R3_compact_unified` | Compact bit-packed unified | Exact joint packing | Minimal bit-packed `(g, priv_k, auth_meta)` + single decoder | `<= 2x` persist | Strongest deployable comparator; ties factorized quotient |
| `R4_ortho_sp` | Orthogonal shared-private | `z = U_c c + U_p p` | Shared `d_c` + orthogonal private `d_p` + bases + nullspace proj | `<= 2x` persist | Preserves protected nullspace `P` when `rank(R_t P)` holds |
| `R5_superpos` | Fixed random linear superposition | Dense `M @ x` (`d < m`) | Dense buffer + codebook `R` + ridge solver + sparse recovery | `<= 2x` persist | Fails under dense activity or high `rho >= 0.9` overlap |
| `R6_sparse_exact` | Sparse exact indexed | Top-`s` coordinates | `s` values + `s` public indices + exact key hash table | `<= 2x` persist | Exact when sparse active & key valid; support recovery billed |
| `R7_quant_full` | Quantized (`int8`) full dense | Scalar quantized | `int8` buffer + scale table + quantized codebook | `<= 2x` persist | Cuts dense storage 4x at quantization noise floor |
| `R8_task_lowrank` | Task-aware SVD/nullspace proj | Protected-preserving | Low-rank `U_k`, `Y = M U_k`, protected residual guard | `<= 2x` persist | Protects declared readouts; loses energy outside `U_k` |
| `R9_fsp_candidate` | **FSP (Factorized Shared-Private)** | 1 common + sparse/ortho priv | Immutable/versioned `g` + private residual + scoped `(ent,gen,scope)` + checksum | `<= 2x` persist | Research candidate; compared strictly against `R3_compact_unified` & `R1` |
