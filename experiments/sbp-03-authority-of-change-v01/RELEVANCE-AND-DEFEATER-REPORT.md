# Relevance, Coherence & Late Defeater Report (`Stage B`)

1. **Coherent Irrelevant Distractors (`01_coherent_irrelevant`):**
   - `E01_raw_additive` acc = `0.0000`, `E03_coherence_only` acc = `0.0000` (`harm = 1.0000`).
   - `E04_addr_relevance` & `E09_calibrated_chain` acc = **`1.0000`** (`harm = 0.0000`).
2. **Orthogonal Valid Evidence (`02_orthogonal_valid`):**
   - `E03_coherence_only` suppresses valid orthogonal evidence (`acc = 0.0000`), whereas `E09_calibrated_chain` retains **`1.0000`**.
3. **Late Defeater Withdrawal (`12_late_defeater`):**
   - `E01_raw_additive` (`harm = 1.0000`) & `E05_event_dedup` (`harm = 1.0000`) ignore retraction after +3 supports; `E09_calibrated_chain` drops harm to **`0.0000`** (`acc = 1.0000`).
4. **Scoped Learning Check (`E10_lightweight_learned` vs `E09_calibrated_chain`):**
   - `A_public_full` `E09` (`harm = 0.0000`, `acc = 1.0000`) vs `E10` (`harm = 0.0833`, `acc = 0.9167`).
