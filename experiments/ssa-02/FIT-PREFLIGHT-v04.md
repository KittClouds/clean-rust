# SSA-02 matched development fit boundary

Chief review-v03 approves the Amendment 2 semantic contract, with direct-negative
proposals remaining diagnostic only. `graph_v04.py` adds the requested negation
event-time validator without changing reviewed graph_v03 bytes.

Selected implementation: dag_readout_v04, train_v04, score_v04 and pairs_v04.
Both heads receive the same full DAG targets and explicit public reference clock.
R1 pools an entire constituent; R2 localizes nodes with learned evidence attention.
Tensor dimensions, initialized parameter values, optimizer, seeds, row order,
contrast examples, coordinate losses and training dose are matched.

Development-v04 has 621 controlled cases, 414 fit and 207 family-disjoint val.
Original 540 cases and all intermediate corpus versions remain unchanged.
Additional cases expose scoped conjunction, reporting/content time distinctions,
source annotations, knowledge holders, relation contrasts and role reversal.
These are Frizz-authored development controls, not independently novel language.
The renderer now names the source/holder attached to each individual operator;
the earlier development-v02 attempt is retained rather than overwritten.

The prospectively fixed dose is 16 epochs for each of R1/R2 at seeds 101/211,
CPU fp32, four threads, AdamW .001, weight decay .01, gradient clip 1. Checks
at epochs 4/8/12/16 describe adequacy; they do not expand the dose. Journals
flush durably every epoch and retain individual loss numerators/denominators.
Content invariance and operator sensitivity contrasts use explicit TRAIN-fit
pairs only; relation/role negatives use matching public registries.

Model identities are pinned LFM2.5-Encoder-230M revision
0b649ad0c684378b03d4d8304f7577a662ab89bc, loaded through the masked-LM wrapper's
lfm2 trunk with strict loading-info assertions. No inherited head weights.
Frozen features cache only public text and explicit public reference time;
targets, family IDs, split labels and decisions are not encoder inputs.

prefit_v04 writes a create-only full source/test/runtime/model/corpus inventory,
all prospective row orders and test output before tokenizer/model execution.
train_v04 revalidates all bound bytes before creating the new run identity.
Real tokenizer capacity is checked before backbone extraction. Overflow refuses
the attempt and requires a versioned engineering repair, never truncation.

The first development report will show flat R1 noncurrent and goal fidelity
separately, then matched R2-minus-R1. Historical SSA-01-to-SSA-02 raw comparison
does not isolate supervision correction because the target ABI/data also changed.
No repaired development score is fresh qualification.

Remaining limitations: 12 nodes per constituent, one evidence interval per node,
8-character boundary residuals; no partially acquired constituent paired with an
unresolved source-identity link. Such cases refuse explicitly rather than lose
material. No learned output has action authority. Fresh qualification remains
under Chief's independent custody and separate freeze/contact/release gates.
