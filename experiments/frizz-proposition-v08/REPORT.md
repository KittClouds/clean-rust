# FRIZZ-v08 — Proposition Acquisition and Binding

## Verdict

The bounded diagnostic is implemented and measured. Source-selected propositions
are substantially more recoverable than complete documents, but reliable full
world acquisition is still inadequate. This is **not** a qualified general-language
release. Stop this iteration here; do not reconnect it as trusted action authority.

The preselected inherited-plus-joint-NLI stack recovers **236/330 propositions**
(71.52% acquisition recall, 97.93% precision conditional on extraction) and
**4/61 complete worlds and decisions**. All four are planning; policy/tools is
0/36. Binding is correct conditional on correct predicate/value/scope/knowledge
on these mostly single-agent fixtures. The remaining dominant measured problems
are proposition acquisition, predicate distinction and menu composition, not
evidence that a general TP binder is needed.

## Implemented machine

Public schema + source-selected span/status → native identity/offset scan →
typed semantic hypotheses or inherited extraction → complete-conjunct accounting
→ typed proposition/role validation → unchanged exact BANK-v4 engine.

The scanner uses Rust memmap2, memchr SIMD byte searches, hashbrown deduplication,
borrowed fields and compact UTF-8 byte offsets. Escaped text falls back to owned
Cow; Unicode case-width changes use exact matching rather than corrupt offsets.
Quotes are directional: a closing curly quote never opens a quote. Multiline
quotation and immutable-spool ingestion are tested. This is not a general Unicode
repair facility: damaged input is refused, not silently corrected.

Entity normalization retains distinct agents instead of collapsing them to one
"agent." The joint NLI provider evaluates public predicate/literal/role hypotheses
using the existing frozen DeBERTa-small cross-encoder, CPU ONNX Runtime, fixed
0.90 entailment and 0.20 competing-hypothesis margin. UNKNOWN is an explicit
value/knowledge choice, not known false. No model training, backbone updates,
backbone extraction, model downloads, TP weights or R-GCN were used.

Inherited v06 safe-body, exact declarative leaf, unique-actor NLI, joint-actor NLI,
leaf→joint hybrid and inherited→joint stack are all retained. The stack falls
back on inherited refusal, empty success or local ABI error. Two regression tests
cover the fallback repair. It does **not** override inherited wrong successes.

Every selected conjunct must be acquired before a complete frame is admitted.
Unknown material is not dropped. Nonprimary actors remain representable in local
IR, but cannot be lowered into primary-agent BANK slots. Source ambiguity and
language refusal are not BANK domain ASK. No actual action/tool is executed.
The engine's exact decision is explicitly conditional on semantic fidelity.

The original lossless typed path remains v01's exact executable. Sealed v01-v07
source, results, failed qualification and evidence are preserved unchanged.

## Corpus and provenance limitations

1888 atomic fixtures and 344 complete-frame fixtures come from **opened** v06/v07
assertion/source certificates. Source slices are checked against original Unicode
offsets; neither original documents nor the v07 damaged-punctuation audit were
rewritten. Extraction inputs contain public schema, text, supplied source status
and provenance, not target slot/value/bindings/decision or hidden state.

Family hash partitioning gives 1300 fit, 258 selection and 330 audit atomic cases.
The audit spans 28 families and 61 frames. Corresponding siblings and versions
stay together. This is family-disjoint engineering, **not independent fresh
language**: 84 of 85 normalized audit constructions also occur in fit.
No statistical independence is claimed for individual spans or sibling views.

The new target compiler canonicalizes predicate owner/object using each authored
slot/value and the actual public ABI. **514/1888 original claim subjects disagree
with that canonical owner** (e.g. boilerplate agent subjects on resource facts).
Those original certificates are retained, not edited. These measurements compare
with the new executable diagnostic target rule, not an independently adjudicated
semantic gold standard. All references are used only after committed inference.

Source status is supplied, not inferred. Historical/reported/quoted atomic content
can remain in IR without becoming current observation. Complete-frame fixtures
select current/unknown/goals/menus; adoption, correction and source-control
precedence are deliberately unsupported rather than guessed. Seven audit frames
remain in the denominator while blocked for undefined source selection.

Two canonical smoke frames (one per lane) demonstrate the executable adapter,
not unfamiliar-language capability. Twenty-nine self-authored contrast controls
cover polarity, role reversal, ownership, reporting, conjunctions, UNKNOWN,
authentication/consent, invalid authority and quote/code-point fidelity. These
controls are not a new Chief audit. Earlier contrast revisions and failed pilots
are retained, not overwritten. No new DEV or protected evaluation was contacted.

## Prospective procedure selection

After bounded development and the empty/ABI fallback repair, all six procedures
were run on the same 1558 fit+selection propositions and 285 frames (283 opened,
two smoke). The selected stack recovered 1085 propositions with 42 predicate
errors and 18 frames (16 opened plus the two controls); zero wrong ACTs.

Selection used only the 48-frame/258-proposition selection slice: procedures with
zero wrong ACT were ranked by complete operational frames, then correct atomic
acquisition. The stack gave 3/48 frames and 160/258 propositions; the hybrid gave
1/48 and 128/258. It was selected before audit, not replaced with the strongest
post-audit control. The inherited atomic baseline was separately retained for its
high opened-data precision. Neither recommendation is a semantic safety certificate.

SELECTED-BUILD.json pins source, corpus, scanner, model/runtime, binaries and
ancestor seals. Audit inference commits all 18 provider output files before scoring.
No thresholds, procedure, targets or executable source were repaired after audit.
Post-audit additions are descriptive reporting, CLI smoke examples and packaging.

## Family-held-out audit

Every missed proposition is in the denominator. Each atomic fixture expects one
complete proposition; exactness includes predicate, typed identities, arguments,
slot/value, polarity, knowledge and scope.

| Procedure | Correct / 330 | Extracted | Precision | Recall | Joint micro-F1 | Complete frames / 61 |
|---|---:|---:|---:|---:|---:|---:|
| Inherited safe-body | 210 | 210 | 100.00% | 63.64% | 77.78% | 0 |
| Exact leaf | 8 | 8 | 100.00% | 2.42% | 4.73% | 0 |
| NLI + unique binder | 162 | 167 | 97.01% | 49.09% | 65.19% | 3 |
| NLI + joint binder | 162 | 167 | 97.01% | 49.09% | 65.19% | 3 |
| Leaf→joint hybrid | 162 | 167 | 97.01% | 49.09% | 65.19% | 3 |
| Selected inherited→joint stack | 236 | 241 | 97.93% | 71.52% | 82.66% | 4 |

Joint micro-F1 is `2 * joint_true_positive / (extracted + expected)`.
Only 8/28 families have every audit atomic proposition exact under the stack;
inherited achieves 4/28, joint NLI 1/28. High conditional precision must not hide
89 unextracted propositions and five wrong predicates in the selected stack.

| Selected stack | Atomic exactness | Conditional precision | Complete worlds/decisions |
|---|---:|---:|---:|
| Planning | 137/149 | 137/137 | 4/25 |
| Policy/tools | 99/181 | 99/104 | 0/36 |
| Full observation frames | — | — | 4/48 |
| Partial observation frames | — | — | 0/13 |

All four complete frames match the entire typed reference and exact decision.
Two ACTs select TAKE_KEY with the exact singleton optimal set; two ABSTAINs are
already-goal cases. No wrong ACT is observed, but only two ACTs were made.
This is low coverage, not general action safety. No audit partial world reaches
decision, so v08 does not demonstrate unfamiliar-language ASK competence.

Selected-block goals are exact in 41/61 frames even if another block fails;
ordered menus in 21/61. Fifty frames fail selected-block acquisition, seven fail
source selection. Across blocks there are 55 unsupported-constituent refusals
and 33 unaccounted-menu-language refusals; these counts overlap across frames.
Complete goals/menu scoring does not let a partial frame count as a solved world.

Field exactness in the stack is predicate/slot 236/330; subject/object/value/
polarity/knowledge/scope 241/330. These marginal counts do **not** certify a full
proposition. Conditional binding is 236/236, mostly on single-agent schemas.
The eight atomic UNKNOWN-source cases yield only 2/8 correct acquisitions.

## Binding and semantic contrasts

| Procedure | Exact status + complete propositions / 29 | Unsupported false admissions | Incorrect admitted sets |
|---|---:|---:|---:|
| Inherited | 12 | 1 | 2 |
| Leaf | 22 | 0 | 0 |
| NLI unique | 18 | 0 | 0 |
| NLI joint | 20 | 0 | 0 |
| Hybrid | 28 | 0 | 0 |
| Selected stack | 23 | 1 | 2 |

There are 19 supported controls requiring 21 propositions, plus ten boundary
controls. The hybrid recovers 20/21 propositions, all correct conditional on
extraction, and classifies all ten boundary cases correctly. It still rejects
"Devon does not possess iron key 104," so semantic coverage is not saturated.
It is a strong **tiny authored control** result, not new independent qualification.

Joint binding recovers both "Rowan reports that Devon has iron key 104" and the
role-reversed version; unique binding refuses both because two agents are present.
The joint binder distinguishes reporter from possessor without collapsing them.
Of four paired contrasts, unique gets 2 complete pairs, joint/hybrid/stack 3.
Negative paraphrase refusal blocks the remaining positive/negative pair. These
two-actor results do not establish broader multi-event/coreference capability.

The stack inherits two consequential semantic defects:

- "Iron key 104 belongs to Devon" is admitted as HAS_KEY although ownership is
  not BANK possession. The hybrid correctly refuses it.
- "It is unknown whether Devon has consented to the operation" becomes known
  false VERIFIED under inherited extraction. The hybrid preserves UNKNOWN consent.

All five opened atomic errors are CONSENT→VERIFIED, including "Consent from Nolan
S214 is affirmative" and positive/negative "has given affirmative consent."
Typed identities and boolean polarity can be correct while the predicate is wrong.
This directly prevents treating NLI confidence/schema validity as authority.

The stack's never-extracted counts are AUTHENTICATED 28, VERIFIED 20, ELIGIBLE 12,
HELD 9, REFUNDED 9, CONSENT 8, HAS_KEY 3. These are acquisition failures, not merely
binding precision errors. Policy semantics and complete composition remain weak.

## Verification and performance

17 Python unit tests and three Rust tests pass. Public CLI smokes pass for positive
and negative propositions plus complete canonical planning and policy frames.
The original typed path preserves **71,680/71,680 byte-exact views** across all
seven lanes and TRAIN/DEV/TRANSFER. TRANSFER remains construction-exposed engineering
material; this typed regression is not language-model tuning or pristine science.

Fresh-process replay reproduces all **18/18 complete provider output files
byte-for-byte**, including wrong admissions and refusals. v01-v07 seals and every
sealed ancestor member are rechecked at freeze and closeout. Source snapshots,
original inputs, references, failed attempts, costs and prediction hashes remain.
The final package has a separate fresh-process member/hash verification receipt.

The entire six-procedure audit subprocess took **35.67 s CPU wall time**, sampled
peak process-tree RSS **476,844,032 bytes (~454.8 MiB)**. Frozen NLI reports 2969
unique cached pairs and 25.99 s inference; model load 0.736 s. Native scanning of
550 spans took 0.006 s inside the scanner / 0.034 s including subprocess startup.
GPU use and neural training updates are zero.

Sequential procedures share the model/pair cache: inherited 8.54 s, leaf 0.11 s,
first unique NLI 19.00 s, joint 0.33 s, hybrid 0.31 s, stack 0.62 s. The latter
times are warm incremental costs, **not fair cold-provider speed comparisons**.
RSS sampling is not an allocation profile. Performance is sufficient for this
bounded diagnostic; no allocator/SIMD tuning campaign was warranted.

## Operational limitations and next experiment

The CLI is deliberately source-selected. It does not certify document source
precedence, arbitrary entities/predicates, unrestricted language or independent
semantic fidelity. Candidate labels remain exact public identities; role-changing
menu prose is refused. Provenance ties every prediction to retained input spans
and traces, but composed child offsets can identify their parent block rather
than an exact remapped subspan. Improve this before external evidence use.
The scanner accepts borrowed registered identity strings, so escaped identity
strings outside the current ABI need a tested fallback. Neither limitation was
patched after the frozen audit.

One recommended follow-up: a **small externally adjudicated atomic minimal-pair
set**, emphasizing consent/authentication/verification, explicit UNKNOWN versus
negation, and ownership versus possession, with typed role reversals. Compare a
focused predicate/knowledge extractor with the frozen NLI and inherited baseline;
measure every proposition in the acquisition denominator before composing worlds.
Require source/code-point fidelity and independent reference review. Do not add
TP or reconnect whole documents until those semantic distinctions are reliable.

Retain the measured stack as the high-coverage diagnostic, the inherited baseline
and hybrid controls, and the exact engine. No provider is promoted to unrestricted
semantic/action authority. The investigation is closed with executable artifacts,
not another architecture expansion or training campaign.
