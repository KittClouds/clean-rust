# PALINDROMIA-a001

A 16x16 wrap-around grid of cells that can be run forwards and exactly backwards. The grid is four `u64` words, so one tick updates all 64 blocks at once. `src/` is integer only, uses no heap, no division, and imports only `core:math/bits`.

Status: proposed, HOLD. Review: AI only, by the author.

## Build and check

```powershell
.\build-palindromia.ps1
```

It runs every gate (PAL-G0 to PAL-G5), stops at the first failure, and writes the result documents, `PAL-A001-RECEIPT.json` and `PAL-A001-MANIFEST.sha256`. Output goes to `C:\orraea-odin-target\palindromia`.

To check one store file (exit 0 if sound, 4 if damaged):

```powershell
C:\orraea-odin-target\palindromia\palindromia_a001.exe --verify C:\orraea-odin-target\palindromia\run1\pal_store.bin
```

To repeat the deliberate breakages (about five minutes):

```powershell
python -I -B oracles\mutants.py
```

## What is in it

| File | Contents |
| --- | --- |
| `src/pal_types.odin` | the 128-byte cell, the 64-byte receipt, rule contracts, numbering of the 12,870 origins |
| `src/pal_engine.odin` | five rules forwards and backwards, momentum and parity, and a separate one-byte-per-cell reference |
| `src/pal_logic.odin` | BBM collision gate and mirror |
| `src/pal_codec.odin` | origin check, bounded-distance decoder, exact distance census, two linear codes for comparison |
| `src/pal_retrodict.odin` | possible origins when up to 14 cells were not seen, and the best next cell to read |
| `src/pal_store.odin` | store file, SHA-256, journal check and replay |
| `tests/`, `cli/`, `oracles/` | unit tests, experiments, Python verifier and breakage runner |

## Use

```odin
cell: pal.Palindromia_Cell_128
pal.cell_init(&cell, planes, pal.VAULT_4X4, .FEISTEL2X2)
pal.cell_evolve(&cell, 16)
receipt := pal.cell_reverse(&cell, 16)   // OK_REVERSED

origin, r := pal.pal_decode_bounded(word, .FEISTEL2X2, 16, pal.FEISTEL_T16_RADIUS)
```

- Pass a codebook from `build_codebook` as the last argument to decode faster. It is 402 KiB and belongs to the caller.
- `UNSET` means the call made no sense, such as running back past tick 0. The cell is then unchanged.
- A bit index such as `best_query_bit` is `plane * 64 + bit`.
- Momentum is recorded for every rule, but only HPP promises to keep it. Read `contract_mask`.

## Before relying on it

Read `NEGATIVE-RESULTS.md`. In short: an ordinary linear code corrects more errors, the decoder can return a wrong origin after more than 40 flipped bits, and receipts detect damage but are not signatures.

## Choices made beyond the charter

- An undamaged word is decoded by one reverse run instead of a search.
- The vault is tied into the receipt chain. Without that, a stored vault could be edited and re-checksummed unnoticed.
- `journal_replay` rebuilds the whole history from the final cell and compares every receipt.
- Added comparisons: a BCH code, 64 random codebooks, every horizon from 1 to 256, random questions limited to useful cells, and the best possible question strategy.
