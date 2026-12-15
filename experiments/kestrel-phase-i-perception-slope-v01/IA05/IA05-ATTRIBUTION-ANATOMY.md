# IA05 attribution and evidence anatomy

## Attribution and fields

The D4–D6 panel contains 64 documents, 16 roots, 120 gold records, and four unresolved-participant records. Only 116 records have fully resolved participant anchors. D4 is compound: it supplies unordered participant-node sets and predicate anchors; 43 anchors below the native predicate threshold are forced through, and four unresolved anchors are unmapped.

Among the D4 anchored outputs, field accuracy was 94/120 (78.3%) for attribution entity, 108/120 (90.0%) for attribution/source kind, 110/120 (91.7%) for directionality, 106/120 (88.3%) for polarity, 111/120 (92.5%) for modality, 95/120 (79.2%) for temporal state, and 112/120 (93.3%) for temporal scope. Role accuracy was 235/256 (91.8%). D5 gold role substitution makes role accuracy 256/256. These are conditional scores under supplied record anchors, not native rates over all gold obligations.

Each D6 field file starts from D5, then substitutes one field for compatible one-to-one anchors. D6 attribution produced 30 correct records, 107 false emissions, and 90 misses; D6 evidence produced 55 correct records, 82 false emissions, and 65 misses. D6 polarity produced 20/120 correct records; modality, temporal-state, and temporal-scope variants each produced 18/120. Since D6 inherits both D4 anchors and D5 roles, record-F1 changes cannot be credited to the substituted field alone. Field accuracies after substitution are 120/120 for the substituted field by construction.

## Evidence candidate ranking

The frozen decoder did not retain complete evidence ranks, so an additional, separately locked conditional ranking probe used the 64-document continuity subset, seed 101, and D4-style record anchoring. Gold evidence coordinates were withheld from candidate scoring. It enumerated 184,769 candidate spans for 116/120 anchorable records; all accepted exact or normalized evidence alternatives were present, and no slot overflow occurred. There were 136 gold span obligations and 116 accepted alternatives.

At least one accepted alternative appeared in the top 1 / 3 / 5 / 10 for 42 / 67 / 78 / 93 of 116 records. The frozen decoder's native top-count set was accepted for 41/116; predicted evidence count matched a gold alternative on 114/116. Thus candidate coverage was complete in this conditional probe, while ranking and association remain limiting. This does not isolate evidence ranking under native record selection: record anchoring is supplied, and the evidence panel is small and previously inspected.

## Interpretation

Attribution resolution and evidence ranking are plausible specialized development routes. The current evidence supports candidate availability more strongly than reliable record-to-evidence selection. Four unresolved participants remain a small but explicit population; the historical continuity subset must not be treated as representative of all unresolved cases.
