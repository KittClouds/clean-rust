# IA05 binding and predicate anatomy

## Population and native starting point

The primary panel contains 640 DEV documents from 160 counterfactual roots and eight families, with 3,620 distinct gold mentions and 1,200 gold semantic records per seed evaluation. Seeds 101, 202, and 303 are repeated views of those same roots, not independent samples.

On native IA04 V2, directed-relation F1 by seed was 0.083, 0.083, and 0.087; event F1 was 0.013, 0.019, and 0.023; complete-record F1 was 0.0059, 0.0066, and 0.0045. Symmetric and reciprocal relation recovery remained zero. Complete-document exactness was 0/640, 6/640, and 2/640; complete-root exactness was zero in all three seeds. The boundary-verifier gain in mentions did not remove downstream loss.

## Controlled upstream ladder

With gold boundaries (D1), exact boundary F1 was 1.0, but predicted type accuracy remained 94.6–95.0%. Exact complete-record F1 was 0.039–0.065, with 1,147–4,323 false record emissions across seeds. Supplying gold types (D2) changed every mention type to correct, yet D1 and D2 produced byte-equivalent semantic-record lists for all 640 documents in each seed. The decoder's node representation and relation heads do not consume mention type in this path; improving type alone therefore did not repair records.

Supplying the gold resolved entity partition (D3/D3U) was the largest upstream change. Across seeds, directed-relation F1 rose to 0.638–0.709 and event F1 to 0.697–0.761. Complete-record F1 rose to 0.082, 0.173, and 0.180; exact documents were 21, 58, and 59 of 640. False record emissions nevertheless remained 852, 821, and 966. D3 and D3U record payloads were identical in 1,917 of 1,920 comparisons; D3U's unresolved candidate sets changed only three documents in seed 202. This indicates little measured use of those sets in the current record decoder, not that unresolved identity is generally irrelevant.

Root-cluster bootstrap intervals use 5,000 paired draws and are reported per seed. The D0→D3U complete-record F1 changes were +0.079 [0.060, 0.098], +0.169 [0.133, 0.208], and +0.180 [0.144, 0.218]. These are developmental intervals on repeatedly inspected DEV, not qualification intervals. Exact-root intervals are coarse because the rates are near zero.

## Candidate and role mechanism

The source map shows relation candidates are combinations of one to four entity nodes in a deterministic order, not all operand permutations. Predicate scores are thresholded at 0.5; one or two records are then expanded and capped. Each tuple member receives an independent role argmax conditioned on tuple slot. The decoder does not enforce distinct roles, so structurally incompatible role assignments can survive. This makes identity quality, candidate tuple availability, predicate admission, and role binding separate failure seams.

On the small 64-document continuity panel, D4 supplied unordered resolved-participant sets and predicate anchors for 116/120 gold records; 43 valid anchors were below the native threshold and forced through, and four unresolved records could not be mapped. Because D4 is a compound anchor oracle, it is not an isolated predicate test. D5 substituted roles for compatible records and raised role accuracy from 235/256 (91.8%) to 256/256 by construction. Record F1 remained 0.140 with 119 false emissions, so correct roles do not solve record existence, fields, evidence, or overgeneration.

The all-gold instrument ceiling produced exact documents on 64/64 continuity cases. Deliberate merge, split, wrong-role, extra-mention, and wrong-evidence perturbations reduced the expected metrics; identity renaming and no-op hooks preserved them. These controls validate scoring sensitivity and deterministic assembly, not model ability.

## Family boundaries

Native IA04 mention F1 was strongest in B3 (about 0.79–0.81) and weakest in B4 (about 0.31–0.40). B4 coreference B³ F1 was only about 0.38–0.50, while B2 was generally stronger. With D3U, B2/B3 often recovered relation/event structure; B4 remained variable, while B5 and B8 frequently had near-zero complete-record F1 despite some strong directed-relation scores. A universal single bottleneck is not supported.
