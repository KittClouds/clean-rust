# PHAROS-NATIVE-CONTRACT · Amendment 01 (append-only)

**Amends:** `PHAROS-NATIVE-CONTRACT-V01.md` (frozen, registered Library artifact `research:artifact:sha256:e2569f3b…`). The frozen contract is not edited. Where this amendment and the contract differ, this amendment governs.
**Also records:** `PH00-OWNER-DECISIONS-V01.md` (O-5), which is not superseded.
**Owner:** decisions below are the owner's, recorded verbatim in substance on the date of PH-01 GO.

## A1 · O-1, authority-local identity resolution

Neither registry folds nor coordinator decisions receive universal precedence.

1. Phoenix registry folds govern identities within their registry authority.
2. Coordinator decisions govern only within the authority they explicitly establish.
3. Pharos consumes every authority through an independent, read-only interface.
4. Conflicting authority assertions remain explicit conflicts. Pharos does not reconcile them silently.
5. Identity references carry the authority instance, the namespace and the local identifier. A bare integer is never an identity.
6. Pharos is not an identity adjudicator.

This replaces contract §2 (Authority D as a merge path with implicit precedence) and resolves F2.

## A2 · O-2, initial operating envelope

Adopted as initial operating contracts, not permanent architectural restrictions. They may change when evidence justifies it.

| Limit | Value | Source |
|---|---|---|
| Lexical key length | 256 bytes | Dragonfly envelope (`MAX_SURFACE_BYTES`) |
| Live keys per Chrysalis store | 200,000 | Chrysalis consumer obligation |
| Keys per bulk batch | 4,096 | Chrysalis consumer obligation |
| Aliases per entity | 64 (initial policy) | Owner decision |

Rules that apply to all four:

- No silent truncation. No silent discard of aliases.
- Every refusal is reported with its reason in the build or mutation report.
- A profile may raise a limit only with recorded evidence and a semantic change ledger entry.

The four-token phrase restriction is a property of the historical Alex reference profile. It is not part of the Pharos profile by default. See A6 for how PH-01 handles it under the qualified machinery.

## A3 · O-3, persistent identity lifecycle extensions

Deferred. Pharos establishes a read-only authority interface (A1) and consumes only the lifecycle states the interface exposes: `Live`, `Folded { into }`, and absent (withdrawn). No store relation kinds for merge or withdrawal are added to Memory Ascent in this phase.

## A4 · O-4, Phoenix-specific fold and withdrawal behaviour

Left to future application integration. Pharos does not implement or test Phoenix fold and withdrawal semantics. The F1 finding stays recorded against the Phoenix repository.

## A5 · O-6, occurrence views

Begin with bounded, derived occurrence views computed per request from a generation and a source set. Persistent reverse indexing is deferred.

## A6 · Inherited component constraint (PH-01 engineering decision)

The Chrysalis store admits surfaces through the qualified Alex admission function, which enforces the four-token limit. The owner's decision permits a Pharos profile without that limit, but changing it requires an additive change to the qualified `dragonfly-alex` admission path. PH-01 does not reopen predecessor qualification, so:

- PH-01 keeps the four-token limit as an **inherited component constraint**, reported explicitly on every refusal (reason `TooManyTokens`).
- The constraint is recorded as semantic change candidate S-9 in the PH-01 ledger, to be lifted in PH-02 through a parameterised admission function with the Alex profile retaining four tokens.

## A7 · Preservation

- The PH-00 contract, cartography, inventory and owner-decisions records are unchanged.
- Their registered Library hashes remain valid.
- This amendment and the PH-01 records are new files.
