# ROB-03C Fresh-Audit Draw History v01

Purpose: record every fresh-audit draw made during C1, what each draw was, what was visible when it was made, and whether admission-count measurements influenced the selection. Required by the operator continuation (preserve draw history; document whether admission counts influenced the second selection).

Reproducible: `analysis/rob03c_build_instrument.py` with `C1_MODE` = `draftA` | `draftB` | `final`. Each draft is regenerated under `superseded/<mode>/` and its admission-count probe is saved as `superseded/<mode>/admission_probe_v01.json`.

## 1. Draws

| Draw | Controlled generator (fresh roots) | Dev controlled | Fresh-audit natural (4 of 10 unused Fresh roots) | Status |
|---|---|---|---|---|
| draft A | ROB-03A `controlled_root` (no partial passages) | ROB-03A roots reused | `cargo-specifying-dependencies`, `pep0518`, `rfc3986`, `whatsnew312-deprecated` | superseded |
| draft B | C1 generator (+30 partial-term passages) | ROB-03A roots reused | `pep0518`, `pep0621`, `python-whatsnew311`, `rfc3986` | superseded |
| final | C1 generator | regenerated under C1 generator (seed 20261204) | `pep0518`, `pep0621`, `python-whatsnew311`, `rfc3986` | frozen |

Final natural draw equals draft B natural draw. The final dev controlled roots differ from draft B (dev roots regenerated), and that change does not touch the fresh-audit RNG stream.

## 2. What was visible when each draw was made

- **Draft A.** Built with the ROB-03A generator. The admission probe (`acquire_score` only, observe-on build; counts only, no grades or outcomes) then ran on all draft A roots.
  - Controlled roots: K_R=24 bound in only 0–1 of 51 queries per root.
  - Natural fresh roots: all four bound (42–52 of 52 queries with more than 24 admitted).
- **Change decision.** The generator was changed because the controlled roots did not bind K_R. The controlled-root counts were the stated reason. The natural counts were visible in the same output but were not the reason for the change.
- **Draft B.** Built with the C1 generator. The natural draw changed as a side effect of the RNG stream. The probe ran again. Natural counts were visible.
- **Final.** Dev controlled roots were regenerated because they had not bound K_R. The fresh-audit RNG stream was unchanged, so the natural draw did not change again.

## 3. Did admission counts influence the second selection?

Answer: the second selection (draft B) was not chosen by reference to admission counts. No selection rule referred to any count. The second natural draw was a consequence of changing the controlled generator. That change was motivated by controlled-root binding, which is a property of the controlled roots, not of the natural roots.

Two qualifications are recorded:
1. The draft A natural counts were visible before the generator change. A reviewer may reasonably consider the change to have been made while those counts were on screen. The change was not made to alter the natural set, and the natural set did not change in any way that favours binding: all four draft A roots already bound and all four draft B roots also bind.
2. The probe is an admission-stage measurement only. It recorded no grade, no outcome and no delivered set, so no outcome information about fresh-audit roots was used.

No fresh-audit native outcome has been inspected. Fresh-audit outcomes are reported only after the developmental gates are evaluated (see `ROB03C_C2_C3_PREREGISTRATION_V01.md`).

## 4. Other exposure

- The ten unused Fresh roots were not referenced by any prior engine track (see `instrument/rob03c_exposure_v01.json`).
- B1 grades exist for all 16 Fresh roots (declared limitation).

## 5. Files

- `superseded/draftA/*`, `superseded/draftB/*`: regenerated drafts with their instrument files and admission probes.
- `instrument/*`: frozen final instrument.
- `receipts/ROB03C_CONTEXT_PASSAGE_CHECK_V01.json`: independent structural check of the partial-term passages (see `ROB03C_CONTEXT_PASSAGE_ASSESSMENT_V01.md`).
