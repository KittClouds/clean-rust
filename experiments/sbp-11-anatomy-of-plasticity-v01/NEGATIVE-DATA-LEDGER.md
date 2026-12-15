# NEGATIVE & NULL RESULTS LEDGER (`SBP-11` — Preserved Unaltered)

| Experiment / Cell | Outcome | Exact Empirical Numbers | Scientific Meaning |
|---|---|---|---|
| `Stage C d8_K16_corrupt4` | Unflagged Corruption Failure | `RLS MSE=1.0687`, `LMS=1.2100` (`C5=False`) | Without corruption flagging, even exact recursive least squares diverges cleanly |
| `Stage C d<=16 low K` (`K < d`) | Underdetermined Linear | `d16_K8 RLS=0.4265` (`C5=False`) | Below rank boundary `K < d`, residual energy remains unreachable |
| `Stage D2 lambda=1.0` | Symmetry Collapse | `D10=D01=D11=0.5000` vs `last_event=1.0000` | Zero decay erases temporal block ordering mathematically |
| `Stage D3 signed_binding` | Sign Loss | `D10/D01/D11 ~ 0.49–0.51` vs `signed_FW/LMS=1.0000` | Unlabeled outer product $z z^\top$ cannot represent target sign $y=tx$ |
| `Stage E2 real-valued LMS/RLS/SGD/SFW` | Linear Non-Separability | `norm_LMS=0.4837`, `rls=0.4659` | Linear real rules cannot learn GF(2) XOR parity (`P2` reachability wall) |
| `Stage E2 Gate D vs exact bank` | Exact Ceiling Tie | `incremental_gf2_p 1.0000` vs `fixed_bank 1.0000` (`Gate D=False`) | Plastic update shows byte economy (`1120 vs 3696 B`), not higher accuracy than exact bank |
| `Stage E2 Gate D vs mistake_flip` | Structure-Dependent CI | Mean `+0.2429`, `df=4 CI -0.034353..0.520225` | `F2` increasing Hamming weight yields rank-1 basis where naive flip ties at `1.0000` |
| `Stage E5_1_public_twins` | Identifiability Limit | `BA=0.5000` (`min_ep=0.0000`) | Rank-2 support cannot separate twins disagreeing outside subspace |
| `Stage E5_3_corrupt4` | Unflagged Corrupted Bits | `incremental_gf2_p BA=0.4355` | Inconsistent GF(2) rows break consistent linear solve without consistency filtering |
