# SSA-01 first-round development plan (not a release freeze)

Source-selected assertions/small compositions -> typed semantic graph -> deterministic
projection -> existing requirements/engine, no autonomous execution. Preserve sealed
FRIZZ-v01 through v09. Operational labels are never semantic fitting targets.

Prospective primary substrate: pinned local LFM2.5-Encoder-230M, revision
0b649ad0c684378b03d4d8304f7577a662ab89bc, subject to Chief asset clearance. Load the
MLM wrapper and take .lfm2; inspect missing/unexpected weights and verify fresh forward
repeat. Do not reuse BANK-v1 feature caches or their targets. Causal/NLI previous
results are historical guidance, not proof this model supports SSA semantics.

A1: frozen encoder + token BIO claim-boundary head + shared span/mention-conditioned
relation, polarity, knowledge, source/time/speech and argument-pointer heads.
A2: same initialization/encoder/head with rank-8 low-rank representation updates in
the last two attention blocks' query/value projections only. No whole-backbone update.
Matched seeds, exposures, batching, splits, head losses and decoding. A lexical/shallow
supervised control uses the same targets. B0/B1 are unchanged v09 explicit/stacked
providers, mapped descriptively into the new graph; missing non-BANK meanings count
as misses, not successful refusals. Ordered menus measured separately, not a core gate.

Entity inventory, IDs/types/names/aliases are public. Registered-name mention proposals
can be deterministic; claim roles and entity-pointer choices must be learned and
measured separately. Head input excludes operational slots/mechanics/candidate labels,
primary-agent annotations, family IDs, source scope labels and expected decisions.
Claims may reference entities not operationally representable. Source is selected,
not supplied as a gold semantic role. All offsets are Unicode codepoint intervals.

Initial feasibility: <=64 development examples, <=100 gradient steps, batch <=8,
length <=192 tokens with explicit overlength refusal, no silent truncation.
Full first comparison prospectively capped at 16 epochs per arm/seed, two matched
seeds, <=800 semantic families; select on family-disjoint development only. Stop scaling
if adaptation does not improve held-out joint meaning, or if control failures show
positional/template/action leakage. Rules will be finalized before full fitting.
GPU feasibility capped at 2.5 GiB allocated per process and existing jobs preserved;
CPU fallback or smaller batch is an engineering change with recorded receipt, not
permission to consume all VRAM. Record tokens/exposures/steps/peak RAM/VRAM/time.

Graph v0.1 stores entities, claims, sources, evidence spans and explicit role/source/
goal edges. Relation identity is an attribute; redundant relation nodes are omitted.
No learned proposal or text-support edge is a world-truth certificate. Known polarity,
explicit UNKNOWN, explicitly not-stated, absent claim, noncurrent source, time, goal
and contradictory assertions remain distinct. Typed validation is not semantic proof.

Joint scoring compares whole claim tuples and complete graph/constituent coverage;
coordinate accuracies secondary. Matched pairs require both meanings correct and
compare canonical graph coordinates actually present, not missing fields. Confusion
diagnostics align incorrect claims instead of cross-pairing correct conjuncts.
Oracle/predicted graph use the same deterministic projection/obligation path.

Independent Chief population requested early; metadata-only ABI agreement precedes
input contact. Model/head/projection/scorer/source identities freeze before new inputs.
One committed comparison then references, fixed scoring and authorized replay. No
audit-directed repair. Agent-authored/adjudicated is not human qualification.
