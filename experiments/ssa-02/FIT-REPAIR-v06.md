# Receipt serialization repair; no fit in failed attempt

matched-development-v02 remains untouched. All 621 public development inputs
passed real tokenizer capacity (max 68 tokens). Frozen-model loading checks
passed, extraction completed and FROZEN-FEATURES.pt was saved. FEATURE-RECEIPT.json
is partial/invalid: transformers loading metadata includes a set, causing JSON
serialization failure. RECEIPT.json records FAIL; no arm directory, optimizer
step, or fitted checkpoint exists.

train_v06 differs from train_v05 only in converting loader metadata sets to
deterministically sorted JSON arrays, recursively; it does not change inputs,
targets, model arithmetic, seeds, dose, scoring or authorization checks.
The regression exercises empty/nonempty/nested sets without model execution.

prefit-v06 is a new frozen binding requiring independent Chief clearance and a
new exact-binding authorization. Proposed output is matched-development-v03;
do not reuse or overwrite failed outputs. No prior cache is consumed by v06.
If authorized, it repeats the same bounded public feature extraction. No fit
or further model contact is permitted until Chief issues the replacement receipt.
