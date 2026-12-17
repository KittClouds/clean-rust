# JEV-L1 Stage B native v03 handoff

November 22, 2026

**Status** `CONTROL_SUCCESSOR_SYNTHETICALLY_VERIFIED / STAGE_B_ADMISSION_WITHHELD`

The v03 launcher requires a custody-published phase grant before starting work, fixes the flight and phase paths, and verifies the executing Windows SID. It reserves resources in a locked journal before launching each child and preserves an interrupted reservation for reconciliation. Both GPU workers apply the 8 GiB PyTorch allocator cap, and the scorer records the original scoring grant digest. V01 and v02 sources and receipts remain unchanged.

## Tested source

| Artifact | SHA-256 |
| --- | --- |
| [Launcher](../experiments/jev-l1-stage-b-prep-v01/package3_executable_instrument/run_stage_b_native_v03.py) | `9b59604e238405772a0d60a063812fbdf200b2746323458afadeb27c5a994036` |
| [Custody and journal controls](../experiments/jev-l1-stage-b-prep-v01/package3_executable_instrument/stage_b_controls_v03.py) | `20508789691c217236f33675c87dabc35551254e703f2023508f01521c5a1707` |
| [Windows Job Object runner](../experiments/jev-l1-stage-b-prep-v01/package3_executable_instrument/stage_b_job_v03.py) | `2b038888e7598447db19e0fb5fd115f845fc11ac7b9098dff40dc00cf72961ea` |
| [GPU and scoring worker](../experiments/jev-l1-stage-b-prep-v01/package3_executable_instrument/stage_b_worker_v03.py) | `bf16cdd7059293003f016df2639cbe76fe919f3301001426bcc1e6e51f1c2589` |
| [Synthetic tests](../experiments/jev-l1-stage-b-prep-v01/package3_executable_instrument/test_stage_b_native_v03_controls.py) | `999ef4385d902e3f7e3b050d85541ad61881ff3a1381937dcb7e11c6e5dafa15` |

**Eight tests passed**. They cover pinned grants and phase checks, Windows ACL denial on an existing file, two-process exclusion on the flight lock, restart after an incomplete reservation, aggregate budget accounting, mocked CUDA limit setting, scoring receipt attribution, and real Job Object process-tree teardown. A separate invocation of the successor refused with `STAGE_B_CUSTODY_BINDING_UNAVAILABLE` before the first production phase. The tests used zero head vectors and opened no protected inputs. The fixture ledger remains **1,068 / 4,096**, with **3,028** reserved.

## Custody activation

An authorized operator delivers the already-verified Library grants. The launcher takes only the phase name. It reads a custody-managed 64-bit HKLM registry binding at `SOFTWARE\Kammi\JEV-L1-StageB`, value `Binding`, containing `policy_path` and `policy_sha256`. This narrowly publishes the verified grant identity to the launcher. The event reference in a grant does not independently authenticate it with the Library. Registry write access and policy publication must stay with the authorized custody principal.

The `jev-l1-stage-b-custody-policy-v03` document supplies one canonical `flight_root`, one `flight_id`, a per-phase `actor_sids` map, `custody_canary_sha256`, and `grants` entries indexed by phase. Each available entry supplies the verified grant's `path`, `sha256`, and `library_event`. The first authorized BuildDevPanel policy may set `allow_initialize` to true. Later phase grants can be published as their prerequisites mature. Keep the flight, principal, and canary binding fixed.

The operator verifies effective permissions before installing the binding. The deployed interpreter, code, dependencies and grant files must be protected from modification by noncustodians. Make the protected journal available to the registered phase launchers only. The design trusts those launchers and their pinned children to operate the shared journal. Neither compute identity may read the custody directory or its existing canary and target files. Configure the fixed output layout in the launcher under `state`, `inputs`, `runs`, `public`, and `custody`. In particular, preserve custody's control over `custody/panel` and scoring's private `custody/ScoreAndReplay`.

| Phase | Existing authority and material to bind |
| --- | --- |
| BuildDevPanel | Prep grant, protected canary digest, and custody-prepared five-field exclusion payload SHA-256 at `inputs/l1-field-exclusion-domain-hashes-v01.json`. The development launcher has no R3 source-manifest command. |
| ExtractFeatures | Prep grant scoped to this phase, exact development panel seal digest, applicable custody denials, and 8,704 MiB free VRAM. |
| PredictOnly | Prediction grant with panel, feature-cache, repeat, checkpoint, and blind-receipt digests. Place the scoped blind receipt under `inputs`. Require applicable custody denials and 8,704 MiB free VRAM. |
| ScoreAndReplay | Separate post-seal grant with the prediction root, join digest, and approved development target digest. Preserve the original grant's digest in the scoring receipt. |

Each grant binds the flight ID, exact phase, actor SID, Library event, expiry, canary digest and full code digest map returned by the launcher's `code_files()`. Use the appropriate phase schema in `stage_b_controls_v03.py`. Verify the preflight and the effective identities on the deployment host using benign files before admitting the development flight.

The CPU watchdog samples user plus kernel time, and Windows separately enforces its job user-time limit. A sampled overrun stops the flight and is retained in the journal. The GPU allocator cap applies to PyTorch, and the GPU wall meter covers both extraction and prediction. Scratch is measured after each phase. Framework offline flags apply within the children. Exact grants must acknowledge the controls actually available on the deployed host. An unresolved reservation keeps the next phase closed until custody reconciles it.

The custody binding has not been installed and no Stage B grant was issued. The last read-only query showed **6,627 MiB** free, **2,077 MiB** below the required floor. The 128 held-out histories remain closed.
