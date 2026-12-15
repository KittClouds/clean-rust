# SSA-02 v05 prefit correction

Preserve prefit-v04/BINDING.json (a20fa177ebeab6538bf11d9b9aab90d5a8cff5fcdc788f13aa9120f3f1dd1797)
and all v04 source unchanged. No model/tokenizer contact or fits occurred.

Selected trainer is train_v05.py; prefit_v05.py emits status
FROZEN_PREFIT_AWAITING_CHIEF and model_contact_authorized=false. Program-owner
authorization is conditional context only. The trainer must receive a separate
Chief-issued authorization file below the existing Chief handoff root, plus its
SHA-256 supplied in Chief's trusted review message. It rejects missing receipts,
wrong location/digest, stale binding, broader scope and incompatible output root
before any runtime/model loading or run-directory creation.

Chief receipt fields:

- issuer_thread_id: 01a0de04-f3a7-7bb0-9dbe-e7e1a38bb339
- status: APPROVED_MATCHED_DEVELOPMENT_CONTACT
- scope: SSA02_R1_R2_DEVELOPMENT_ONLY
- binding_sha256: exact new BINDING.json file digest
- protocol_sha256: common.digest(binding.protocol), canonical sorted compact UTF-8 JSON
- output_root: exact binding.output_root
- qualification_authorized: false
- execution_authorized: false
- library_workspace_id: ssa-02-chief-20261011-v01
- library_seal_sha256: Chief's independently recorded Library seal digest

This is procedural receipt/provenance enforcement, not a signature or OS escrow
claim. Frizz does not issue the receipt or write Chief's workspace. Chief owns
independent verification and issuance. Old v04 flag is not execution authority.

Scoring slice is now has_current_proposal, defined exactly as
bool(graph_v04.current_proposals(reference)). It includes mixed frames containing
an approved current proposal; it does not claim their other content is current.
Present direct negatives enter only through the approved assertion/negation/time
structure. Reports, historical/future/unspecified proposition time, nonpresent
ASSERT time and negation of a conjunction do not count merely by appearance.

Training conditions and development cases are unchanged. New proposed output
root is matched-development-v02. Stop at the replacement prefit for Chief review.
