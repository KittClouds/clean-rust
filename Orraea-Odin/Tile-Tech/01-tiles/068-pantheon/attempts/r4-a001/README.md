# PANTHEON-R4-a001 (`paladin × palindromia × lst-a003`)

**Three-Tier Self-Healing Memory: Channel Faults vs. Heavy Burst/Bypass vs. True Rule Drift** — composing frozen `paladin`, `palindromia`, and `liquid_transducer-a003` (plus transitive `chronocyte`) with zero edits to any donor (`0/22` files changed).

- **Tier 1 (`r4_bch_codec.odin`):** systematic 51-bit BCH64 codec built over `paladin.Bch64_Tables.rref_rows` (`5 × 51 + 1 + 50` zero-pad check bits → `6 × 64` = `48 B` packet, `1.5×` overhead).
- **Tier 2 (`r4_compound.odin`):** `palindromia` `FEISTEL2X2` `T = 16` reverse-origin verifier (fast path `ISO_C_3TIER_DROP`) plus caller-owned `402 KiB` codebook radius-`40` decoder (`ISO_D_3TIER_HEAL`).
- **Tier 3 (`r4_deliver_to_lst`):** `lst-a003` Cryostasis cell (`640 B`, selective plasticity). Dropped packets pass `Lst_Label.NONE`.
- **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`
- **Hygiene (`src/*.odin`):** `float=0`, `do=0`, `src_divmod=0`, `0` warm heap allocs across `10,000` hot calls, `0` leaks.
- **Outputs:** `C:\orraea-odin-target\pantheon\runs\r4-a001\`
