# lst-a003 · Selective plasticity ("Cryostasis")

Descendant of `lst-a002`. Both earlier versions stay sealed, and the build checks all 28 of their files before and after. Phases, sizes and the cold store are described in the [lst-a001 README](../liquid_transducer/README.md), the envelope and the slow alarm in the [lst-a002 README](../liquid_transducer-a002/README.md). This file covers what is new.

It is still not a drop-in for `kitsune-fst`: a cell gives one bit for a 6-bit address and has no arcs, weights, output strings or composition.

## The question and the answer
When one answer of a frozen rule changes, lst-a002 melts the whole rule, and then the shelter often wakes the old one, which is still 15/16 right. **Can the cell relearn only the changed answer?**

**Yes, up to 10% wrong labels. At 20% there is no gain.** One answer of 16 changes, 400 held-out streams per row:

| Wrong labels | New rule learned, a002 → a003 | Right at the changed address | Right at the other 15 | Whole-rule melts |
|---|---|---|---|---|
| 0% | 30 → **400** | 4.3% → 95.0% | 99.72% → 100.00% | 195 → 0 |
| 5% | 197 → **400** | 32.2% → 94.4% | 99.76% → 100.00% | 788 → 32 |
| 10% | 293 → **390** | 50.9% → 93.2% | 99.35% → 99.81% | 1,082 → 431 |
| 20% | 320 → 317 | 83.9% → 84.5% | 98.16% → 98.15% | 922 → 916 |

More in [RESULTS.md](RESULTS.md). What did not work, and what got worse, is in [NEGATIVE-RESULTS.md](NEGATIVE-RESULTS.md).

## How it works
In a crystal, each address has a 4-bit counter. lst-a002 already stored it there but did not use it, so the cell is still 640 bytes.

1. **Suspect.** A wrong label adds 1, a right one takes 1 away, never below 0. An address that is not seen keeps its count.
2. **Melt one address.** At 4, only that address melts. The rule as it was goes into the shelter unchanged, and the answer flips as a first guess.
3. **Relearn.** The address freezes again once fresh labels lead by 4 one way. Until then its answers are flagged as unwitnessed.
4. **Melt everything** only when an alarm goes off and at least 4 addresses are in doubt. If fewer are, the alarm is held just below its limit.
5. **Quarantine.** If the whole rule melts anyway, addresses with a count of 2 or more are remembered. A rule that wakes from the shelter does not get its old answers back there. If 4 or more are in doubt, the rule itself is wrong and nothing is quarantined.

An address under suspicion does not move the normal error rate that the slow alarm compares against.

`Lst_Plasticity` selects the mode: `OFF` (same receipts as lst-a002, byte for byte), `RELEARN` (steps 1–4) or `SELECTIVE` (all five, the default).

## Folders
| Folder | Contents |
|---|---|
| `src/` | the cell and its 34 tests |
| `gates/`, `cold/`, `cli/` | the earlier gates, cold store and command line, adapted |
| `controls/` | sealed lst-a001 and lst-a002 sources with only the package name and import depth changed; the build checks that |
| `experiment/` | six arms on the same streams, and the script that writes [RESULTS-TABLES.md](RESULTS-TABLES.md) |
| `oracles/` | independent Python model of the cell, the gates and the experiment |
| `trials/` | the ablations, and the comparison behind the settings ([SETTINGS.md](SETTINGS.md)) |
| `fixtures/` | a cold store written by lst-a002, which this version must load |

## Run it
```powershell
.\build-lst.ps1
```

It takes under two minutes and writes `RESULTS-TABLES.md`, `LST-A003-RECEIPT.json` and `LST-A003-MANIFEST.sha256`. Build output goes to `C:\orraea-odin-target\liquid_transducer-a003`. `trials/settings.py` is run separately and takes about two minutes.

Status: proposed, HOLD. AI-only review: the tile, its tests and the oracle were written by the same AI.
