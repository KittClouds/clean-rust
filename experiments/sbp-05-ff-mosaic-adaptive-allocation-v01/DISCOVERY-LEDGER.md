# Discovery Ledger (`SBP-05`)

1. **`M4q` minimal safe migration bridge (`448 B`):** Adding a `48 B` write-back quality gate to `M4` (`400 B`) eliminates `100%` of write-back corruptions (`0.0000`) while costing `168 B` less than `M3` (`616 B`) and `204 B` less than `M6` (`652 B`).
2. **Exact separation of all 7 migration safeguards in live Stage B lifecycle traces:** Unlike `SBP-04` aggregate zeros, all `Abl_1..Abl_7` + joint ablations now register crisp empirical hazards.
3. **Cost-aware `H* = C/g` regulator (`C08`) clears practical `>= 10%` net-utility gain at `H=500` (`+27.74%` on `W05` `T=1,000`), beats fixed (`+3.77%`) on `W06` `H=200` while isolating causal detection lag (`CE2`), and eliminates thrashing on `W07`.**
