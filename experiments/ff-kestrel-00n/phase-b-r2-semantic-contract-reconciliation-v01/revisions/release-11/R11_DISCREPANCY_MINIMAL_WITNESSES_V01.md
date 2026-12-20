# R11 Minimal Discrepancy Witnesses v1

These synthetic examples isolate the mechanisms found in the R11 English-first review. They are not copied from the blind panel and do not expose its texts or identifiers.

## A. Annotation-policy boundary: integrated versus supplementary relation

Ambiguous R11 pattern:

> The token, inside the case, was itself inside the archive.

The comma-delimited locative can be read as a supplementary clause outside the core noun phrase, while policy v8 also says an integrated relational modifier belongs to the outer mention. The review and target therefore used different defensible mention boundaries. The relationship itself is independently expressed and remains annotatable.

Disambiguated integrated construction for the next release:

> The token that was inside the case was itself inside the archive.

The next policy version will state whether the relative-clause modifier is included and whether comma-delimited supplements are excluded from the mention span. The generator will use the integrated form for this B1 item.

## B. Validator error: role-plus-alias appositive and minimal antecedent evidence

> Lio Vale, a courier also known as L. Vale, met Nera Vale. Later, she carried the map.

The referential appositive `a courier also known as L. Vale` and the nested alias are separate mentions linked to Lio. The carry record's antecedent evidence needs the shortest sufficient span identifying Lio plus the later clause containing `she`; the entire meeting sentence is not minimal.

## C. Validator error: namesake apposition and unresolved candidates

> The pilot Rowan met a different person, a curator Rowan. A note says the namesake Rowan signed the chart, but does not identify whether this was the pilot or curator.

`A different person` is the object of `met` and is apposed by `a curator Rowan`; it does not refer to the pilot. In the signing sentence, `this`, `the pilot`, and `curator` are text-grounded mentions. The signer remains unresolved between the two role entities.

## D. Validator error: temporal state follows each clause

> Lio and Nera work as colleagues. They exchange letters in both directions. Lio handed Nera the map yesterday.

The colleague and communication relationships are current because they are expressed in the unqualified present. The handover event is past. A later past-tense event does not make preceding present-tense relations past.

## E. Validator error: minimal supersession evidence

> In an earlier bulletin, Nera described the beacon as active. A later bulletin from Lio explicitly replaces that status: the beacon is inactive.

The earlier state needs evidence for the earlier assertion and the explicit replacement cue. The current-status clause is not needed to establish that the earlier claim was superseded. The current state has its own evidence set in the second sentence.

## Classification boundary

The R11 panel contained 120 documents with raw field differences. English-first adjudication classified 16 B1 documents as annotation-policy ambiguity and 104 documents as validator errors. No R11 discrepancy was adjudicated as a generator defect, schema limitation, scoring/alignment defect, or genuine linguistic ambiguity. The difference counts cascade from mention or temporal/evidence disagreements and are not independent failures.
