# OSG-E0 v03r1: observed_at excluded from identity

Status: discovery, not qualification or promotion. v01, v02, and v03 are preserved unchanged. The OSG engine is unchanged. Nothing here authorises production use.

## What this is

v03r1 applies one owner ruling to v03: **"Exclude observed_at (recommended)"**. The owner chose this in reply to the open question that v03 raised (finding 3 in `../v03/README.md`). v03 stays as registered, with its own receipts. v03r1 is a new versioned step, so the v03 record is not rewritten.

## Where things are

- `contract/IDENTITY_CONTRACT_v03r1.md`: the amended contract. It has a change log from v03 (§7).
- `fixtures/osg_e0_v03r1_fixtures_v01.json`: 28 pre-registered fixtures. The 23 v03 fixtures are carried over unchanged, and five re-observation fixtures (`V3R1-O01` to `O05`) are added.
- `checker/`: standalone crate. It depends on `osg_engine` by path, read-only. Build and run: `cargo run --release --offline` in `checker/`.
- `receipts/OSG-E0-V03R1-RUN-RECEIPT-v01.json` and `.md`, plus `RENDER-V03-TEST-VECTORS.json` (the rendering contract is unchanged from v03).

## The change

| | v03 | v03r1 |
|---|---|---|
| `observed_at` in identity | included | **excluded** |
| `observed_at` in audit | not kept | **distinct values kept per replay group** |
| Same claim re-observed under one ID, later time | collision (both quarantined) | **idempotent replay** (one admitted; timestamps kept) |
| Everything else | as v03 | unchanged |

Any other difference still makes a collision. Re-observation with different punctuation (`V3R1-O03`) or a different origin (`O04`) is still a collision. The ruling removes only the timestamp.

## Result

- Fixtures: **28 of 28 pass**. Checks: 252 total, 252 pass. Engine parity breaks: 0.
- The 23 carried-over v03 fixtures all still pass.
- **Control (before/after):** the checker has a control switch, `OSG_E0_CONTROL_IDENTITY_WITH_OBSERVED_AT=1`, which restores `observed_at` to the identity key. It is off by default. With the switch on, `O01`, `O02`, and `O05` fail as collisions. `O03` and `O04` still pass. So the ruling changes exactly the outcomes it should, and no others.
- **Audit:** the gate keeps every distinct `observed_at` value and raw digest per replay group. The receipt records their counts. `O01` has two distinct observed times and one raw digest. `O02` has three observed times. `O05` has two observed times and two raw digests. The receipt does not list the values themselves, so an integrity review needs the gate's audit set, not the receipt, to see the exact timestamps.
- v03 regression: the frozen v03 checker reproduces its committed receipt byte for byte.
- Engine source hashes match v01.

## Limitations

- The ruling is recorded from the user's reply in this session. It is not verified against a separate owner record.
- The control switch is a reproducibility aid for the before/after comparison. It is off by default, and the committed receipt is produced with it off.
- Excluding `observed_at` means two observations of the same claim with different timestamps are one piece of evidence in the outcome. The audit is the only place the timestamps survive. An integrity review has to read the audit to see them.
- The two open questions from v03 (quarantine escalation and single-level supersession) are unchanged and still open.
