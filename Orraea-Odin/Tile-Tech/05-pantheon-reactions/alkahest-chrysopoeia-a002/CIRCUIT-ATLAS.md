# CHRYSOPOEIA-a002 · Circuit Atlas

Canonical executable form over single-word `u64` inputs (`n <= 64`):
`f(x) = c0 ^ popcount(l_res & x) ^ XOR_{t=0}^{r-1} (popcount(p_t & x) & popcount(q_t & x))`
- **AND gates:** exactly `r = rank(B) / 2`.
- **Parity/XOR ops:** `1 + 2r` `u64` `popcnt` instructions (independent of dense ANF monomial count!).
- **Representation bytes:** `16 * (r + 1)` B (vs `8 * n` B packed row-mask table).
