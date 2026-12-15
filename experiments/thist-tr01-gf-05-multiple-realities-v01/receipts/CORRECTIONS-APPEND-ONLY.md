# Corrections and after-the-fact notes · append only

## 2026-12-13

1. **Isolation build, run after commit 1.** The `native/` folders of GF03, GF04 and GF05 were exported from `6fe464309c052201c6d6a8ed9eba28c23397c743` into an empty directory.
   `cargo test --release --offline` passed 24 controls there, the binaries built, and `r04d` reproduced the stored conditioning and localisation results.
2. **The handoff changed after commit 1** by appending the preservation and obligation sections. The copy that the preservation manifest and record a006
   hash is the one in commit 1. The reports and results are unchanged.
