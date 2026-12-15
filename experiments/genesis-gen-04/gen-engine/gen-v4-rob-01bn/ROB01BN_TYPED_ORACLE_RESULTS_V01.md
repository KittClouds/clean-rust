# ROB-01B-N Typed-Witness and Oracle Results v01

## T: typed-witness oracle

Declared mapping (preregistration section 6). Typed witnesses carry relation kind and polarity only, with no identity label. Relations outside the frozen vocabulary are not encodable, and no encoding was invented.

| Natural relation | Encodable? | Frozen kind | Count in panel |
|---|---|---|---:|
| split into | yes, as fork | fork | 1 (D02) |
| merged into | no | none | 1 (D16), 1 (D19) |
| depends on, enhances, adopts, excludes, builds on, references, table relation | no | none | the rest |
| explicit alias, rename, identity, distinctness | none present | same / neg | 0 |

Result: T equals raw V3 on all 28 decisions except D02, which gains a fork relation kind with no polarity. The fork kind carries no identity polarity, so D02 is still UNRESOLVED (`disjoint_unauthorized`).

- Y_typed = 0 / 28. G = 0.
- The typed oracle did not supply the missing identity evidence for D16 or D19, because the vocabulary has no merge or document-conflict kind. Both remain missed.
- T therefore does not test the validator on natural evidence. The validator is tested on controlled evidence instead (supplementary controls).

## R: region oracle

Not run as a separate arm. The frozen read plan already places the candidate passage first, and the candidate was found in 28 of 28 decisions. R would therefore equal V3, so it is recorded here as a check.

## B: operand-binding oracle

Not run as a separate arm. Both operands were located in all 28 candidates (`operand_not_located` = 0 in every arm). B would equal V3 for this panel.

## Intervention summary

| Oracle | Result | Interpretation |
|---|---|---|
| R | = V3 | candidate region is not the bottleneck |
| B | = V3 | operand binding succeeds on these lines; relation extraction is the bottleneck |
| T | 0 commits, G = 0 | typed evidence in the frozen vocabulary does not cover the panel's relations |

Conditional validation capability, on the controlled set: the V3 validator makes 10 of 11 controlled decisions match their contract (see the supplementary controls). This is the only evidence in this flight that the validator commits correctly, and it is not natural evidence.
