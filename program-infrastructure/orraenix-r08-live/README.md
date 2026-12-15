# Shared lab source for ORRÆNIX agents

The common remote is KittClouds/clean-rust, branch codex/clean-rust-20261215. Use the Foundry name clean-rust and paths relative to the repository root. Check orraenix_codebase_discover for the mounted branch, head_commit and file coverage before citing code. Compare the commit to GitHub. A branch name alone does not prove freshness.

| Project | Example path for orraenix_codebase_read |
| --- | --- |
| Phae · GENESIS | experiments/genesis-gen-04/gen-engine/src/lib.rs |
| Myne · Chiasma | experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/src/bin/bci02_phase_runner.rs |
| Hildi · Hail Mary | experiments/hail-mary-hm00r-v03-second-ascent-v01/src/v03_s4_run.py |
| Grimoire | experiments/grimoire-gr04r2-semantic-forge-v01/workspace/crates/grimoire-forge/src/lib.rs |
| ORRÆA | experiments/orraea-grand-foundation-v01/crates/orraea-foundation/src/lib.rs |
| ORRÆNIX | systems/orraenix-r11-fdr11-v02-rc/apps/phoenix-shell-proof/src/main.rs |
| Foundry | experiments/orraenix-foundry-fdr11-v02/crates/foundry-authority-v11/src/runtime.rs |
| Loom | systems/orraenix-loom-v01/crates/loom-broker/src/actor.rs |
| Gemini | program-infrastructure/orraenix-r08-live/gemini_instruments.py |

Publish reviewed Rust and Python source to the shared branch. Keep models, runtime state, secrets, restricted data and bulky outputs local. The other three Foundry names are specialized views. Use the shared branch for reproducible cross-lab citations. The local publishing checkout must be updated to the published head. Changes in separate lab folders and GitHub pushes alone do not update it. Verify with an agent read before reporting availability.

The R08 host extension is opt-in via FOUNDRY_SHARED_CLEAN_RUST. Apply shared-root.patch in a separate copy of the FDR11 v02 workspace. The existing authenticated host and its source-language and protected-path rules still apply. This source snapshot is separate from the running qualification build.
With the shared checkout mounted, native file notifications stay active and the fallback filesystem scan runs after 60 seconds of quiet. Allow for asynchronous publication and check discovery again after branch updates.
