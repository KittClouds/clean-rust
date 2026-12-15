# WILD-01/02 closeout disposition

**RUNWAY_BLOCKED**

## Authoritative evidence

The original preservation bundle holds 95 files. The live Library verified each seal closure through the replay candidate, and the current custody files and original candidate binary matched the recorded SHA-256 and size. The flight gate was open under acceptance `sha256:e979e06d29b8d0412561fafea452c6349b046253152337b27e6a96f674c21fc7`. That service status confirms infrastructure acceptance. Each protected stage still requires its own bindings.

| Evidence | Library seal | Verified closure |
| --- | --- | ---: |
| WILD-01/02 preservation archive and manifest | `sha256:0ff2705c1578cd0d92e4f93fa4fa20532e4e057e05e809c3154ff98f07a9b260` | 2 |
| Scientific reviewer handoff | `sha256:e7ebb661f575355b76b25f440cb939fe55d2cf1a38f57a2b9e6123e530a5f441` | 3 |
| Argon chronology and exposure reconstruction | `sha256:72bea28f71da4a38ff1c0ed3520fec9a60d86758e55ebd1f5e733117d982dd4d` | 6 |
| Fly Chief documentary review | `sha256:0014c8be9dc630cbd85ca130fa76cbfb9ea45fcf82a0283c032a489d911c5080` | 8 |
| Replay-v01 source, binary and synthetic verification | `sha256:09cf70e848bb28424581488fb19d55964948840b62092d0f30a18ce028baea47` | 16 |

The final intake receipt links this disposition and the new reviewed files to the replay-candidate seal. The historical roots and receipts remain intact.

## Independent replay verification

Fly Chief returned **PASS WITH LIMITS** for the replay-only *candidate*. The independent Windows build used `cargo build --locked --offline -j 1`. The rebuilt binary `sha256:9bf6e32cb7555197ab60fa8c935f284c7c828c672a4b0c53815b76925f2dd066` passed the invented-data smoke. It has its own identity distinct from the original tested debug binary. The independent result `sha256:fdc27969b68aaa42395d0fa2088d8907701a01c5653f7d137be4cc4d8f374bf9` confirms hash and overwrite refusals, repeat decision parity, and the detection of a deliberately changed saved decision. [Independent verification](replay-v01/FLY-REPLAY-VERIFICATION-v01.md)

Protected deployment still requires external binding of the exact file list and binding document, source/dependency and build identities, runtime isolation, and handling of partial outputs. The replay executable checks supplied input digests and cross-file identities. It relies on custody to approve the input binding itself. Historical compiler and linker attribution remains incomplete.

## Protected replay

**REPLAY_BLOCKED.** No WILD replay run or stage grant for this candidate was verified. Both prospective replay identities queried in the live Library returned unknown run. The Fly Chief chat review establishes evidence of an independent code review. It does not establish an authenticated worker principal, an eligible protected CPU executor, or a protected result path. The previously existing E4 scorer and E012/JEV workers are scoped to different operations. No protected data was opened or delivered in this operation, and no historical replay or partial scoring attempt was run.

The exact five-member request is ready. Chief must bind an independently controlled execution principal, eligible CPU worker and destination, then register the accepted run policy, exact panel scopes and one mediated execution. Enforce Fly's external binding conditions before any opening. The approving Library authority issues the actor- and stage-scoped grants under the owner's direction. [Grant request](WILD02-PROTECTED-REPLAY-BINDING-v01.md)

If that run is authorized, check actual saved primary-depth record coverage at intake. Compare only saved per-query fields of the symbolic arm and independently reconcile the aggregates. Historic selected and packed witness order, per-query graph decisions, and non-primary-depth decisions cannot be verified from the known historical schema. New observations in those categories should be labeled as such. Aggregate equality cannot substitute for a saved-field comparison.

## Scientific record and runway

`TERMINAL_EXPOSURE_CONFIRMED_BEFORE_LATER_CHANGES` remains the governing classification. Terminal summary feedback was visible before later changes. The independent chronology verified the temporal ordering. Causal influence on specific changes remains unresolved. WILD-02 is terminal-exposed exploratory evidence, including if a future replay matches.

The [originating-lab claims handoff](ORIGINATING-LAB-CLOSEOUT-HANDOFF-v01.md) records the original results and denominators, exposure limits, and questions still open for the originating lab's interpretation. The protected [failure index](WILD-01-02-FAILURE-INDEX-v01.md) binds the surviving autopsy, regression and counterexample sources. Case-level indexing remains subject to protected access. This operation did not receive originating-lab claim approval.

The [WILD-03 starting boundary](WILD-03-STARTING-BOUNDARY-v01.md) defines historical inheritance, separate grants, and evaluator-only terminal feedback through attempt closure. It carries no launch grant. The missing protected replay binding and originating-lab scientific closure keep the runway blocked. Flight 01, Fly F4/R1, and off-host restore remain independent.
