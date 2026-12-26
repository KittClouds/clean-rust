# SPECTRE · `spectre-a001` Hill-Climb Log

Authority: `proposed` · Qualification: `HOLD` · Review: `ai_only`.

| Step | Action | Outcome / Repair |
| ---: | --- | --- |
| 1 | Scaffold `Orraea-Odin/spectre/` (`src/`, `cli_a001/`, `oracles/`, `v2/`) with `#assert` zero-padding ABI (`Spectre_State_64 = 64 B`, `Spectre_Op_16 = 16 B`, `Spectre_Receipt_64 = 64 B`, `core = 11,584 B <= 16 KiB`) and zero new `ocellus_abi_v2` slots | Clean compile layout; `float_hits = 0`, `do_hits = 0`, `bright_eye_hits = 0` |
| 2 | Run `odin test` on `src/` | First failure at `sp_test.odin:67` asserting `n=2` `all_max_d <= 3` |
| 3 | Independent clean-room Python BFS on `M_2` (`24` states) | Confirmed exact truth: `BASE = (all=1312, all_max=5, src0=60, src0_max=5)`, `BEST = (all=1169, all_max=4, src0=49, src0_max=3)`. Updated assertion in `sp_test.odin` and `verify_sp.py` to check `all_max_d == 4` and `src0_max_d == 3` directly (Lock #1 vindicated!) |
| 4 | Build `cli_a001/main.odin` | Fixed array literal length mismatch on `ops4 := [4]sp.Spectre_Op_16{...}` (added `{}, {}`) |
| 5 | Execute `build-a001.ps1` | EXIT `0`: `4/4` `odin test` PASS (`572.725 ms`), `spectre_a001.exe` (`521,728 B`), byte-identical `RUN-01 == RUN-02`, `Cold-H` `H0/H1/H32` + tamper + byte-flip refused (`exit=4`), predecessor custody verified unchanged, `verify_sp.py` `13/13` PASS (`0` mismatches) |
| 6 | Build & run isolated `v2/build-v2.ps1` (`Spectre-Ω`) | Added transitive collection flags (`-collection:kitsune`, `-collection:cbwa`, `-collection:mn`) due to `src/sp_cold_h.odin` -> `cbwa-v2`. Re-ran: EXIT `0`, byte-identical `SP-V2-RECEIPT.json`, `verify_v2.py` `5/5` PASS (`0` mismatches) |
| 7 | Closeout verification & R02 registration | Re-verified `Cold-H` flags (`--cold-verify` / `--cold-tamper`), cleaned accidental empty CLI probe dirs created during manual flag check (`0`, `1`, `32` never matched `GATE-RECEIPT.json`; `cold-h-verify`, `cold-h-tamper` removed), verified exact SHA-256 hashes & predecessor trees, wrote reports + manifests, registered in ORRÆNIX Workbench R02 |
