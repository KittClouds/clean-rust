# NEON-STANDALONE · S02-A Negative-Data Ledger Additions

**Stage:** `NEON-S02-A`  
**Parent Ledger:** [NEON-NEGATIVE-DATA-LEDGER.md](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-NEGATIVE-DATA-LEDGER.md) (`12` S00 entries) + [NEON-S01-NEGATIVE-DATA-ADDITIONS.md](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S01-NEGATIVE-DATA-ADDITIONS.md) (`3` S01 entries)  
**New Entries Added:** `ND-S02A-01` through `ND-S02A-05`

---

## ND-S02A-01 · Untrained Frozen Mean-Pooled `UltraBERT-150M` Fails Matched Random-Weight Control Marginally Beyond `E`
- **Observation:** Under `Cell D` (`L0 + A123 + UltraBERT_150M_Frozen`, `HardIdentity_NoOrigCov`), normalized candidate-pool oracle DCG@10 reached `88.17%` (`k_add = 10`) and `88.54%` (`k_add = 20`) — **below** its own matched random-weight control `UltraBERT_150M_RandomInit` (`89.72%` at `k_add = 10`, `89.93%` at `k_add = 20`; paired bootstrap difference `-1.56 pp [-5.98, +1.08]` at `k_add = 10`, `-1.39 pp [-5.98, +1.66]` at `k_add = 20`).
- **Mechanism:** Although pretrained `UltraBERT-150M` outperforms random weights standalone (`76.03%` vs `53.49%` at `B = 20` GuardOff) and ranks short controlled paraphrases high (`Q01/DOC-081` #3, `Q06/DOC-089` #1), its untrained MLM mean-pooled embeddings suffer severe length/anisotropy bias on longer authentic workspace excerpts (`DOC-001..080`: `64.90%` vs random `67.36%` at `k_add = 20`; e.g. `Q05/DOC-009` ranked `#133`, `Q37/DOC-049` ranked `#134`) and missed the key posting-unreachable gold hit `Q04/DOC-085` (`#31`).
- **Consequence:** Do not deploy untrained mean-pooled `UltraBERT-150M` as a dense bi-encoder discovery channel.

## ND-S02A-02 · Untrained Frozen Dual-Depth `LFM3-1.7B-Base` (`L14_conv + L15_global`) Fails to Separate Statistically from Random Weights Marginally Beyond `E` and Loses Significantly to Pure-CPU `CharNgram`
- **Observation:** Under `Cell D` (`HardIdentity_NoOrigCov`), `LFM3_1.7B_Frozen` achieved `89.75%` (`k_add = 10` and `k_add = 20`) vs `LFM3_1.7B_RandomInit` `87.78%` / `88.08%` (`+1.97 pp [-0.49, +6.38]` at `k_add = 10`, CI crosses zero), recovered **`0` unique relevant hits** not already found by `CharNgram` or `UltraBERT`, scored worse than random init on authentic `80` workspace excerpts (`59.03%` vs `61.31%` at `k_add = 20`), and lost statistically significantly to pure-CPU `CharNgram_3_5_TFIDF` (`-1.79 pp [-3.35, -0.52]` at `k_add = 10`; `-2.24 pp [-4.00, -0.73]` at `k_add = 20`) at `~181×` higher query latency (`90.30 ms` GPU vs `0.50 ms` CPU) and `3,556.72 MiB` peak VRAM.
- **Single-Layer Controls:** `L14_Mean` (`89.75%`), `L15_Mean` (`90.14%`), and causal `L15_LastTok` (`87.88%`) all trailed `CharNgram_3_5_TFIDF` (`91.99%`).
- **Consequence:** Do not use untrained causal-hybrid mean/last-token pooling from `LFM3-1.7B-Base` as a bi-encoder candidate generator.

## ND-S02A-03 · `RevC` `OrigCov` (`RewriteCredit`) Is Structurally Incompatible with Non-Lexical Discovery Channels (`Cell C` Collapse)
- **Observation:** Applying frozen `RevC` admission (`StrictRevB + OrigCovMode::RewriteCredit`) uniformly to `CharNgram`, `UltraBERT_150M_Frozen`, or `LFM3_1.7B_Frozen` (`Cell C`) reduced discovery gain to **`+0.16 pp`** (`81.68%` vs `81.52%`, `+1` relevant hit across all 40 queries) regardless of channel or `k_add`.
- **Mechanism:** Requiring `>= 20%` verbatim original query tokens blocks low-lexical-overlap paraphrases by construction, nullifying the entire purpose of alternative discovery channels.
- **Consequence:** `OrigCov` cannot be applied as a universal admission gate across non-lexical channels.

## ND-S02A-04 · Removing `OrigCov` Blindly from `A2` Lexical Shortening Re-Exposes Plain-English Drift (`it3_cov_*` & BEIR `quora`)
- **Observation:** While lifting `OrigCov` recovered both Grade-3 excluded paraphrases (`Q01/DOC-081`, `Q06/DOC-089`) with `0` explicit identity violations on `96/104` safety cases, removing `OrigCov` from `A2` shortened lexical queries immediately admitted `5/8` plain-English shortening-drift negatives (`it3_cov_01, 02, 04, 05, 06`) and admitted `+1,713,958` extra unjudged lexical candidates on BEIR `quora` for `+103` known-qrel hits (`~0.006%` known-qrel marginal yield).
- **Consequence:** `OrigCov` must remain channel-scoped to `A2` lexical shortening, while non-shortening channels (`CharNgram`) use hard identity protection without `OrigCov`.

## ND-S02A-05 · Candidate Discovery Alone Does Not Solve Complementary Multi-Document Sufficiency (`Q37`) or Semantic Distractor Rejection
- **Observation:** Across all channels and policies at `k_add <= 20`, complementary evidence joint sufficiency (`Q37–Q40`) remained stuck at `3/4` (`Q37`'s missing component `DOC-143` ranked `#72` in `CharNgram`, `#40` in `UltraBERT`, `#71` in `LFM3`), while `scope_difference` distractors inside the admitted pool rose from `13` (`Cell A`) to `20` (`CharNgram + HardIdentity`) / `25` (`CharNgram + MultiEntity`) alongside `10` `contradiction` and `6` `role_reversal` distractors.
- **Consequence:** Never extrapolate candidate-pool recall to semantic discrimination or multi-document sufficiency; those remain dedicated `S02-C` / `S02-D` research targets.
