# SSA-02 qualification preparation, not release

The completed SSA-02 sources/runs and all failed attempts remain unchanged.
New code lives in this separate preparation directory. No training or architecture
changes. `infer_dag_v02.py` imports the same `dag_readout_v04` and `graph_v04`
used by the completed fits; obsolete chain-head `infer.py` is never used.

The v01 runner remains preserved as the initial preparation draft. V02 adds an
exact two-arm/checkpoint allowlist, complete member-inventory equality, all
precontact gate checks, fixed output identities, and writes the attempt receipt
before opening fresh input bytes. Its smoke tests cover strict UTF-8 and duplicate
keys, Unicode fidelity, input-only token records, hidden-field rejection, absent
grant, and unresolved-gate refusal.
The character-tokenizer fixture is not a real tokenizer or model qualification.
No trained weights, backbone, independent inputs or references were opened.

## Required before release

1. Chief independently audits/replays development and resolves comparison under
   original prospective planv01. Four-head preference is not an amendment.
2. Chief reviews the input-only implementation and complete transitive freeze,
   runtime, model/tokenizer files, exact checkpoint selection and scorer separately.
3. Independently authored/adjudicated fresh corpus under the Library-approved ABI, family
   custody and explicit Unicode/source-fidelity contract.
4. Chief issues exact manifest-bound input-only grant. No local preparation file
   grants fresh access, model contact or reference release.

## Intended CLI, do not execute yet

python -B infer_dag_v02.py FROZEN-MANIFEST.json CHIEF-GRANT.json CHIEF-GRANT-SHA256

Grant: Chief existing handoff root, issuer existing Chief thread,
status AUTHORIZED_INPUT_ONLY_INFERENCE, scope
SSA02_FROZEN_QUALIFICATION_INPUT_ONLY, exact manifest_sha256 and output_root,
reference_access_authorized=false, action_execution_authorized=false.
The SHA must come from Chief's trusted message, not a locally generated value.
This is procedural custody enforcement, not cryptographic signatures/OS escrow.

Manifest: status FROZEN_INPUT_ONLY_QUALIFICATION, independently confirmed
comparison_resolved=true and development_replay_passed=true; input path/hash;
model_path; explicit named arms {name,kind:R1|R2,checkpoint,checkpoint_sha256};
members [{path,sha256}] covering this runner, every transitive helper/assembler,
model/tokenizer assets, runtime and schema; output_root; procedure exactly
{device:cpu,threads:4,dtype:float32,attention:eager,batch_size:1,retries:0}.
Do not include references or operational targets in inference manifests/inputs.
Chief binds scoring separately, not as a model input or inference import.

Inference loads only public text/reference clock into the encoder; registry is
used for public role pointers. No template recognition admission gate. Oversize
inputs produce explicit OVER_CAPACITY rather than truncation; all other failures
terminate with a retained failed receipt. No retries or postcontact repair.
All named arms see the same freshly computed features. Outputs are separate
original ordered files—not an ensemble. ALL_NAMED_ARMS_COMMITTED hashes every
raw prediction before any external scorer/reference-release step. No action
projection or operational admission is implemented in the runner.

## Open issues for Chief review

Offline fixtures do not establish trained decoding parity; independent
development replay must check input-only runner parity with completed predictions
and exact feature arithmetic before fresh release. Runtime/model inventory in
prefit-v06 is historical; revalidate exact bytes for final inference freeze.
Manifest membership completeness needs independent review, not just passing
individual file hashes. The comparison/selected seeds remain deliberately unset.
Unresolved identity links and conjunction behavior remain known model limits.

Cross-chat delivery to Chief still returns thread not found. User may paste the
directive/handoff into the existing chat; no substitute reviewer or new chat is
created. This communication issue is not a failed research result or custody seal.
