# paladin-a001

Error detection and repair for small packed values, in integer-only Odin. Every answer comes with a 64-byte receipt that says whether the word was clean, repaired, refused, or still needs something.

The guiding rule: a wrong word must not be called clean or repaired. Where that cannot be guaranteed, the limit is measured below.

| Organ | Repairs | Refuses |
|---|---|---|
| `bch64` | any 1 or 2 flipped bits in 64 | all 3-bit damage |
| `bb72` | up to 2 data errors plus 1 misread check | the rest, apart from the limits below |
| `lattice` | noise smaller than the lattice's certain radius | a point that another lattice point could claim |
| `stream` | any damage to one of seven neighbouring words | two explanations that fit equally well |
| `morph` | 1 flipped bit, before moving to a new code | moving damaged data; settling a promoted bit without evidence |

## Using it
- **BB72 takes two steps.** Call `bb72_decode_2layer_guarded`, read the checks in `recheck_mask_u64` again, and pass them to `bb72_resolve_recheck`. The second step trusts the new readings.
- **Moving RM16 from its first gauge to its second** always returns `UNRESOLVED_GAUGE_PROMOTED`, because bit 6 was free until then. Settle it with `morph_discharge_witness` (someone saw the true value) or `morph_discharge_ledger` (the drift was recorded). Both take plain values: they are not wired to the FORAGE or MNEMOSYNE packages.
- **`lattice_stabilize_8d` returns the input unchanged when it refuses.** Call `decode_e8_scaled` or `decode_z8_pow2` for the nearest point regardless.

## Known limits
- **`bch64`, 4 flipped bits:** 302,400 of 635,376 patterns are "repaired" to a wrong word. That is the limit of a distance-6 code.
- **`bb72`, 3 misread checks:** 72 of 7,140 patterns look exactly like one data error, and are accepted.
- **`lattice`:** noise larger than the radius can land close to another lattice point. No decoder can see that.
- **`stream`:** three or more damaged words can, in rare cases, agree on a wrong answer. None did in 10,000 random trials.
- The receipt chain finds accidents, not attackers. The cold store adds SHA-256, but nothing is signed.
- This is ordinary computation using codes known from quantum error correction. It makes no claim about protecting quantum states.

## What was wrong in the delivered package
- The command-line program did not compile (unused import; a file error treated as true/false).
- `stream` called a wrong word `CERTIFIED_CLEAN` when all three checks disagreed.
- `lattice` said "within radius" at any distance.
- `morph_migrate_16_to_64` said "clean" after a repair.
- There was no discharge step, no BB72 reread, no cold store, and no test for the 16 to 64 migration.
- The oracle compared the output with fixed numbers instead of working them out.

## Beyond the charter
- **BB72 rereads a check it blames.** One extra reading cuts silent errors past its limit from 18,432 to 72 of 52,500.
- `stream` is tested on all 100,128 pairs of single-bit faults: none gives a wrong word that is accepted.
- The cold store is tested by damaging each of its 1,516 bytes. The Mnemosyne format leaves 24 of them unchecked, so loading also rebuilds both files and compares them.

## Running it
`.\build-paladin.ps1` runs every gate and takes about 30 seconds. It writes `PALADIN-A001-RECEIPT.json` (results and timings) and `PALADIN-A001-MANIFEST.sha256`. Build output goes to `C:\orraea-odin-target\paladin`.

`src` has no dependencies. `cold` and `cli` read `mnemosyne-bc01`, which brings in `cbwa-v2` and its own dependencies.

Status: proposed, HOLD. AI-only review.
