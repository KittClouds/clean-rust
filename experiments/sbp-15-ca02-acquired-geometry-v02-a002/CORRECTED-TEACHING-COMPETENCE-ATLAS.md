# Corrected Teaching Competence Atlas (Stage R3)

- **Metric Repaired:** Donor execution competence evaluates standalone factor `H[i-1]` vs `M[i-1]` (`||H[i-1] - M[i-1]||_F / sqrt(d) <= 0.10`), across all `2,880` noisy adjacent links (`8` primary noisy cells x `120` x `3` stages).

- **Donor Exec OK & Recipient Full OK:** `1332`
- **Donor Exec OK & Recipient Full FAIL:** `816`
- **Donor Exec FAIL & Recipient Full OK:** `0`
- **Donor Exec FAIL & Recipient Full FAIL:** `732`
- **Oracle Attribution (`R3.2`):** Of `1548` incompetent recipient acquisitions, `826` (`53.4%`) already failed under the exact predecessor oracle `M[i-1]`.
