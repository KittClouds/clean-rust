# Pre-freeze generation corrections

- The first structural audit found four TRAIN/DEV B6 strings whose mention-normalized surface skeletons overlapped in the uncertainty construction. The DEV B6 uncertainty surface was rewritten with a distinct dispatch-ledger construction, retaining the same event participants and uncertainty labels. TRAIN and DEV were regenerated before any model contact or Phase B freeze.
- The staged 64-item blind-review packet was checked against the regenerated DEV packet by opaque document identity; all 64 texts were unchanged by that correction.
- An earlier output-path mistake created scratch copies at the experiment root. Their resolved paths were verified to be direct children of this run directory and those scratch directories were removed. Canonical datasets are under `data/train` and `data/dev` only.
- No QUAL material was generated, opened, or copied. No model forward pass, feature extraction, head fitting, or backbone adaptation occurred.
