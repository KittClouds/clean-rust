# ROB-01B-N Integrity Receipts v01

## Freeze

`receipts/ROB01BN-FREEZE-RECORD.json` records sha256 hashes for the frozen verifier, preregistration, reference ledger, candidate lines, JIRA source, runner, packets, run outputs and analysis. The frozen verifier was checked against `b1368a41…` at the start of the run and matched. The run was executed once. No attempt was superseded, and no output was overwritten.

Order of work, which is recorded in the receipt:

1. Frozen verifier identity confirmed.
2. Candidate lines frozen by rule (family A) and JIRA source recorded (family B).
3. Reference ledger written, before any verifier arm, typed witness or budget run.
4. Preregistration written, with the typed mapping, exclusions and controls, before the run.
5. Runner executed once. Packets were written before any arm was run.

## Disclosures

- **Corpus clone.** `git clone` of `kubernetes/enhancements` exited with code 128 at checkout. The working tree is partial: `git status` reports 2,173 `keps/` entries that differ from HEAD, which are non-README files that were not extracted. The 689 README files on disk match the commit tree exactly (689 of 689, none missing). Only those files were used.
- **Exclusions after viewing.** The candidate rule and exclusion categories were applied after the candidate list was viewed. The rule does not refer to any verifier phrase. Exclusion reasons are recorded in the source manifest.
- **Single adjudicator.** One AI adjudicator labelled the reference, and the same agent authored the verifier and the ROB-01B instrument. The reference has no independent check. Labels are `review: ai_only`.
- **Duplicate statement.** Line 7 duplicates line 6 across two documents. It is counted once (D02).
- **Typed mapping chosen in advance.** The mapping in the preregistration was fixed before the run. T carries relation kind and polarity only. No identity label is supplied.
- **R and B not separate arms.** On this panel they equal V3 by construction (candidate first, operands located). They are recorded as observations, not as separately run arms.
- **Runner is new code.** `analysis/rob01bn_run.py` builds packets, calls the frozen verifier and scores. It contains no verifier logic. The verifier was not modified.
- **No vocabulary or authority added.** No specification sentence, relation template or synthetic markup was added to the natural packets.
- **Controls kept separate.** The eight-control instrument is reported apart from the transfer panel. C4 is a known gap in the frozen mechanism, not a runner defect.
- **Source quoting.** Source text is limited to short phrases in the deliverables. Full lines stay in the local packet files, which are not registered.
- **Search-summary citation.** The ISO/IEC 22275 statement in the source manifest comes from a search summary. It is not verified source text and is not part of the panel.

## Native isolation

Offline. No engine built, no native route used. This flight makes no native parity claim.

## Library

Registration is in the next section of the findings and in the Library receipt files.
