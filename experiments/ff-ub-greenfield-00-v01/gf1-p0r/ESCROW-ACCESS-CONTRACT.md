# GF1-P0R Escrow Access Contract · Draft

**Status:** design only; implementation and boundary not yet verified.  
**Truth access:** closed.  
**Purpose:** prevent population truth from reaching public audit or prediction before a verified prediction commit.

## Roles and permitted information

| Role | Permitted input | Permitted output | Must not receive |
|---|---|---|---|
| Population builder | Frozen generator contract and new namespace | Public rows; one-way truth submission; public manifest | Historical/R1 truth; truth from another attempt; predictor outputs |
| Truth custodian | Builder's truth stream and paired population commitment | Custody receipt; later, one authorized postcommit read-only release | Model parameters or authority to alter predictions |
| Public auditor | Public manifest/rows, public source identity, signed non-row-level custody attestation | Public-integrity receipt | Escrow path/content, truth digest sidecar that enables row matching, graph labels, prediction outcomes before commit |
| Predictor | Public rows/menu, pinned frozen model/tokenizer/scaler, observer outputs | Prediction ledger | Any escrow location, key, truth field, cell label, family label, valid-action label, graph edge, custodian interface that returns truth |
| Commit verifier | Public rows/manifest, prediction ledger, frozen schema/source identities | Signed commit receipt or denial | Escrow path, key, truth data, evaluator output |
| Postcommit evaluator | Verified commit and custodian's one-time read-only release | Descriptive developmental analysis and receipt | Write access to public predictions, model parameters, or permission to change committed output |

The builder is a trusted construction role because it creates the paired examples. After the builder transfers the truth stream and receives a custody acknowledgment, its run identity is closed. It must not be reused as auditor, predictor, commit verifier, or evaluator.

## Required enforceable boundary

The proposed local implementation must use a dedicated Windows service identity (distinct SID) for the custodian, an NTFS ACL that denies the predictor/auditor/commit-verifier identities access to escrow files and encryption keys, and a custodian-owned key not readable by the operator account. The custodian API exposes only: `accept_population_bundle`, `attest_bundle`, and `release_after_verified_commit`. The first two return opaque receipts/aggregate status only. `release_after_verified_commit` validates the signed commit root, run identity, population root, and one-time grant before streaming truth read-only to the evaluator. Every request and result is append-only logged.

The custodian must store escrow encrypted at rest, reject overwrite, bind ciphertext/plaintext digests to the population root, enforce a one-time release counter, and refuse release for an absent, invalid, stale, or already-consumed commit. The auditor and predictor receive no filesystem path, handle, token, decryption key, or generic file-reading endpoint for escrow.

**Boundary limitation:** these controls do not currently exist merely because this contract describes them. Same-user processes, separate Python modules, hidden directories, chmod-like conventions under the same Windows account, and code review are not an enforceable access boundary. Before OWNER:GO, an independent access test must demonstrate the predictor/auditor identities receive OS-level access denied and cannot read the custodian key. If this is unavailable, request an independently administered custodian appointed by the owner. Chief Kammi may serve only if explicitly appointed and able to enforce the controls; Library metadata registration is not escrow custody. No local fallback is permitted.

## Release sequence

1. Builder creates the new 32-state population under the new namespace and streams truth directly to the custodian; no historical truth is opened.
2. Custodian accepts and seals truth, then returns a signed opaque bundle attestation bound to the public manifest root. No row-level labels or strata are returned.
3. Public auditor validates public rows and attestation only. Predictor runs from public rows only.
4. Independent commit verifier validates and signs the closed prediction commit without truth access.
5. Only after the verifier receipt is committed does the custodian verify the run grant and allow the one-time evaluator release.

## Failure behavior

On ACL failure, key visibility, missing custody acknowledgment, unlogged read, unexpected field, unauthorized API method, premature release, or a second release attempt, deny access and preserve the event. Do not inspect the original escrow to test this contract. Use synthetic sentinel labels and synthetic protected paths for all boundary tests.
